(* The terminal the agent sees.

   Two halves:
   - a pty "slave" side with Linux termios semantics (canonical/raw mode,
     echo, ICRNL/ONLCR), which the guest drives with ioctls, reads and writes;
   - a VT100/xterm screen model fed by everything the guest writes.  It keeps
     a text grid (so a driver can read the screen, as herdr does with
     `pane read`) and answers the terminal queries that TUIs block on at
     startup (cursor position, device attributes, colours, window size).
     Real terminals answer these on stdin; solo5's console is output-only, so
     the unikernel must answer them itself.

   Input comes from a driver (scripted keys, or a network session). *)

module Screen = Tty_screen_adapter
module Stream = Tty_stream_adapter
module Policy = Tty_policy_adapter

type screen = Screen.screen = {
  mutable rows : int;
  mutable cols : int;
  mutable grid : string array array;
  mutable alt : string array array option;
  mutable cr : int;
  mutable cc : int;
  mutable saved : int * int;
  mutable wrap_pending : bool;
  mutable top : int;
  mutable bot : int;
}

type pstate = Stream.pstate =
  | Ground
  | Esc
  | Csi of Buffer.t
  | Osc of Buffer.t * bool (* saw ESC *)
  | Str of bool (* DCS/APC/PM/SOS, saw ESC *)
  | Charset (* ESC ( x *)

type t = Stream.t = {
  termios : Bytes.t; (* 36-byte kernel struct termios *)
  mutable ws_rows : int;
  mutable ws_cols : int;
  input : Buffer.t; (* bytes ready for read() *)
  line : Buffer.t; (* canonical-mode line being edited *)
  scr : screen;
  mutable ps : pstate;
  mutable utf8 : Buffer.t;
  mutable utf8_need : int;
  mutable on_output : string -> unit; (* raw output sink (console/network) *)
  mutable on_change : unit -> unit; (* readiness changed *)
  mutable pgrp : int;
  mutable total_out : int;
  mutable in_gen : int; (* input events, for EPOLLET *)
}

let blank = Screen.blank

let default_termios = Policy.default_termios
let create = Policy.create
let flag = Policy.flag
let icanon = Policy.icanon
let echo = Policy.echo
let icrnl = Policy.icrnl
let onlcr = Policy.onlcr

(* ---------------- screen model ---------------- *)

let scroll_up = Screen.scroll_up
let scroll_down = Screen.scroll_down
let clamp = Screen.clamp
let linefeed = Screen.linefeed
let put_glyph = Screen.put_glyph
let erase_line = Screen.erase_line
let resize t rows cols = Screen.resize t.scr rows cols (fun rows cols -> t.ws_rows <- rows; t.ws_cols <- cols)

(* Bytes the terminal "types back" in answer to a query. *)
let reply = Stream.reply
let params = Screen.params
let csi t b final = Screen.csi t.scr (reply t) b final
let osc t b = Screen.osc (reply t) b
let feed_byte = Stream.feed_byte

let screen_text = Policy.screen_text
let screen_contains = Policy.screen_contains

(* ---------------- slave side ---------------- *)

(* Output from the guest (write(2) on the tty). *)
let write = Stream.write
let type_ = Stream.type_
let readable = Policy.readable
let read = Stream.read
