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

type pstate =
  | Ground
  | Esc
  | Csi of Buffer.t
  | Osc of Buffer.t * bool (* saw ESC *)
  | Str of bool (* DCS/APC/PM/SOS, saw ESC *)
  | Charset (* ESC ( x *)

type t = {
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

let default_termios () =
  let b = Bytes.make 36 '\000' in
  Bytes.set_int32_le b 0 0x500l; (* ICRNL|IXON *)
  Bytes.set_int32_le b 4 0x5l; (* OPOST|ONLCR *)
  Bytes.set_int32_le b 8 0xbfl; (* B38400|CS8|CREAD *)
  Bytes.set_int32_le b 12 0x8a3bl; (* ISIG|ICANON|ECHO|ECHOE|ECHOK|IEXTEN|ECHOCTL|ECHOKE *)
  let cc = [| 3; 0x1c; 0x7f; 0x15; 4; 0; 1; 0; 0x11; 0x13; 0x1a; 0; 0x12; 0x0f; 0x17; 0x16; 0 |] in
  Array.iteri (fun i v -> Bytes.set_uint8 b (17 + i) v) cc;
  b

let create ?(rows = 40) ?(cols = 120) () =
  {
    termios = default_termios ();
    ws_rows = rows;
    ws_cols = cols;
    input = Buffer.create 256;
    line = Buffer.create 256;
    scr =
      { rows; cols; grid = blank rows cols; alt = None; cr = 0; cc = 0; saved = (0, 0);
        wrap_pending = false; top = 0; bot = rows - 1 };
    ps = Ground;
    utf8 = Buffer.create 4;
    utf8_need = 0;
    on_output = (fun _ -> ());
    on_change = (fun () -> ());
    pgrp = 1;
    total_out = 0;
    in_gen = 0;
  }

let flag t off bit = Int32.to_int (Bytes.get_int32_le t.termios off) land bit <> 0
let icanon t = flag t 12 0o2
let echo t = flag t 12 0o10
let icrnl t = flag t 0 0o400
let onlcr t = flag t 4 0o1 && flag t 4 0o4

(* ---------------- screen model ---------------- *)

let scroll_up = Screen.scroll_up
let scroll_down = Screen.scroll_down
let clamp = Screen.clamp
let linefeed = Screen.linefeed
let put_glyph = Screen.put_glyph
let erase_line = Screen.erase_line
let resize t rows cols = Screen.resize t.scr rows cols (fun rows cols -> t.ws_rows <- rows; t.ws_cols <- cols)

(* Bytes the terminal "types back" in answer to a query. *)
let reply t s =
  Buffer.add_string t.input s;
  t.in_gen <- t.in_gen + 1;
  t.on_change ()

let params = Screen.params
let csi t b final = Screen.csi t.scr (reply t) b final
let osc t b = Screen.osc (reply t) b

let feed_byte t c =
  let s = t.scr in
  match t.ps with
  | Ground -> (
      match c with
      | '\027' -> t.ps <- Esc
      | '\r' -> s.cc <- 0; s.wrap_pending <- false
      | '\n' | '\011' | '\012' -> s.wrap_pending <- false; linefeed s
      | '\b' -> if s.cc > 0 then s.cc <- s.cc - 1; s.wrap_pending <- false
      | '\t' -> s.cc <- min (s.cols - 1) ((s.cc / 8 + 1) * 8)
      | '\007' | '\000' | '\014' | '\015' -> ()
      | c when Char.code c < 0x20 -> ()
      | c when Char.code c < 0x80 -> put_glyph s (String.make 1 c)
      | c ->
          let b = Char.code c in
          if b land 0xc0 = 0x80 then begin
            if t.utf8_need > 0 then begin
              Buffer.add_char t.utf8 c;
              t.utf8_need <- t.utf8_need - 1;
              if t.utf8_need = 0 then (put_glyph s (Buffer.contents t.utf8); Buffer.clear t.utf8)
            end
          end
          else begin
            Buffer.clear t.utf8;
            Buffer.add_char t.utf8 c;
            t.utf8_need <- (if b >= 0xf0 then 3 else if b >= 0xe0 then 2 else 1)
          end)
  | Esc -> (
      t.ps <- Ground;
      match c with
      | '[' -> t.ps <- Csi (Buffer.create 16)
      | ']' -> t.ps <- Osc (Buffer.create 32, false)
      | 'P' | '_' | '^' | 'X' -> t.ps <- Str false
      | '(' | ')' | '*' | '+' -> t.ps <- Charset
      | '7' -> s.saved <- (s.cr, s.cc)
      | '8' -> let r, cc = s.saved in s.cr <- r; s.cc <- cc
      | 'D' -> linefeed s
      | 'E' -> s.cc <- 0; linefeed s
      | 'M' -> if s.cr = s.top then scroll_down s 1 else if s.cr > 0 then s.cr <- s.cr - 1
      | 'c' -> s.grid <- blank s.rows s.cols; s.cr <- 0; s.cc <- 0; s.top <- 0; s.bot <- s.rows - 1
      | _ -> ())
  | Charset -> t.ps <- Ground
  | Csi b ->
      if c >= '@' && c <= '~' then (t.ps <- Ground; csi t b c) else Buffer.add_char b c
  | Osc (b, esc) ->
      if c = '\007' || (esc && c = '\\') then (t.ps <- Ground; osc t b)
      else if c = '\027' then t.ps <- Osc (b, true)
      else Buffer.add_char b c
  | Str esc -> if c = '\007' || (esc && c = '\\') then t.ps <- Ground else t.ps <- Str (c = '\027')

let screen_text t =
  let s = t.scr in
  let b = Buffer.create (s.rows * (s.cols + 1)) in
  Array.iter
    (fun row ->
      let line = String.concat "" (Array.to_list row) in
      (* rtrim *)
      let n = ref (String.length line) in
      while !n > 0 && line.[!n - 1] = ' ' do decr n done;
      Buffer.add_string b (String.sub line 0 !n);
      Buffer.add_char b '\n')
    s.grid;
  Buffer.contents b

let screen_contains t needle =
  let hay = screen_text t in
  let n = String.length needle and h = String.length hay in
  let rec go i = i + n <= h && (String.sub hay i n = needle || go (i + 1)) in
  n = 0 || go 0

(* ---------------- slave side ---------------- *)

(* Output from the guest (write(2) on the tty). *)
let write t (s : string) =
  let s =
    if onlcr t && String.contains s '\n' then begin
      let b = Buffer.create (String.length s + 16) in
      String.iteri
        (fun i c ->
          if c = '\n' && not (i > 0 && s.[i - 1] = '\r') then Buffer.add_string b "\r\n"
          else Buffer.add_char b c)
        s;
      Buffer.contents b
    end
    else s
  in
  t.total_out <- t.total_out + String.length s;
  String.iter (feed_byte t) s;
  t.on_output s

(* Input from the driver ("keyboard"). *)
let type_ t (s : string) =
  String.iter
    (fun c ->
      let c = if c = '\r' && icrnl t then '\n' else c in
      if icanon t then begin
        match c with
        | '\n' ->
            Buffer.add_buffer t.input t.line;
            Buffer.add_char t.input '\n';
            Buffer.clear t.line;
            if echo t then write t "\n"
        | '\127' | '\b' ->
            let n = Buffer.length t.line in
            if n > 0 then begin
              Buffer.truncate t.line (n - 1);
              if echo t then write t "\b \b"
            end
        | '\004' -> Buffer.add_buffer t.input t.line; Buffer.clear t.line
        | c ->
            Buffer.add_char t.line c;
            if echo t then write t (String.make 1 c)
      end
      else begin
        Buffer.add_char t.input c;
        if echo t then write t (String.make 1 c)
      end)
    s;
  t.in_gen <- t.in_gen + 1;
  t.on_change ()

let readable t = Buffer.length t.input > 0

let read t n =
  let avail = Buffer.length t.input in
  let n = min n avail in
  let s = Buffer.sub t.input 0 n in
  let rest = Buffer.sub t.input n (avail - n) in
  Buffer.clear t.input;
  Buffer.add_string t.input rest;
  s
