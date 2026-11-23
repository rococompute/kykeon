(* Original tty.ml from 0c649b9; only lexical primitive wrappers and the
   marked already-checked screen boundary aliases are added. *)
exception Fault
let events = ref []
let failure = ref None
let ordinal = ref 0
let inside_screen = ref false
let buffers = ref []
let buffer_id b = if !inside_screen then "_" else match List.find_opt(fun(other,_)->other==b)!buffers with Some(_,id)->string_of_int id|None->let id=List.length !buffers in buffers:=(b,id):: !buffers;string_of_int id
let reset ?fault () = events:=[];ordinal:=0;failure:=fault;inside_screen:=false;buffers:=[]
let emit name values = events:=(name,values):: !events;let current= !ordinal in incr ordinal;if Some current= !failure then raise Fault
let buffer_event name values=if not !inside_screen then emit name values
module Buffer=struct
 include Stdlib.Buffer
 let create n=buffer_event "create"[string_of_int n];let b=create n in ignore(buffer_id b);b
 let add_char b c=buffer_event "add_char"[buffer_id b;String.make 1 c];add_char b c
 let add_string b text=buffer_event "add_string"[buffer_id b;text];add_string b text
 let add_buffer a b=buffer_event "add_buffer"[buffer_id a;buffer_id b];add_buffer a b
 let clear b=buffer_event "clear"[buffer_id b];clear b
 let truncate b n=buffer_event "truncate"[buffer_id b;string_of_int n];truncate b n
 let contents b=buffer_event "contents"[buffer_id b];contents b
 let length b=buffer_event "length"[buffer_id b];length b
 let sub b first count=buffer_event "sub"[buffer_id b;string_of_int first;string_of_int count];sub b first count
end
module Bytes=struct
 include Stdlib.Bytes
 let get_int32_le b offset=emit "termios"[string_of_int offset];get_int32_le b offset
end
let screen name values f=emit name values;let previous= !inside_screen in inside_screen:=true;
 Fun.protect ~finally:(fun()->inside_screen:=previous)f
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

type screen = {
  mutable rows : int;
  mutable cols : int;
  mutable grid : string array array;
  mutable alt : string array array option; (* saved primary while on alt screen *)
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

let blank rows cols = Array.init rows (fun _ -> Array.make cols " ")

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

let scroll_up s n =
  for _ = 1 to n do
    for r = s.top to s.bot - 1 do
      s.grid.(r) <- s.grid.(r + 1)
    done;
    s.grid.(s.bot) <- Array.make s.cols " "
  done

let scroll_down s n =
  for _ = 1 to n do
    for r = s.bot downto s.top + 1 do
      s.grid.(r) <- s.grid.(r - 1)
    done;
    s.grid.(s.top) <- Array.make s.cols " "
  done

let clamp s =
  s.cr <- max 0 (min (s.rows - 1) s.cr);
  s.cc <- max 0 (min (s.cols - 1) s.cc)

let linefeed s =
  if s.cr = s.bot then scroll_up s 1 else if s.cr < s.rows - 1 then s.cr <- s.cr + 1

let put_glyph s g =
  if s.wrap_pending then begin
    s.wrap_pending <- false;
    s.cc <- 0;
    linefeed s
  end;
  s.grid.(s.cr).(s.cc) <- g;
  if s.cc = s.cols - 1 then s.wrap_pending <- true else s.cc <- s.cc + 1

let erase_line s r a b =
  for c = max 0 a to min (s.cols - 1) b do
    s.grid.(r).(c) <- " "
  done

let resize t rows cols =
  let s = t.scr in
  let g = blank rows cols in
  for r = 0 to min rows s.rows - 1 do
    for c = 0 to min cols s.cols - 1 do
      g.(r).(c) <- s.grid.(r).(c)
    done
  done;
  s.grid <- g;
  s.rows <- rows;
  s.cols <- cols;
  s.top <- 0;
  s.bot <- rows - 1;
  t.ws_rows <- rows;
  t.ws_cols <- cols;
  clamp s

(* Bytes the terminal "types back" in answer to a query. *)
let reply t s =
  Buffer.add_string t.input s;
  t.in_gen <- t.in_gen + 1;
  t.on_change ()

let params b =
  let s = Buffer.contents b in
  let n = String.length s in
  let priv = if n > 0 && (s.[0] = '?' || s.[0] = '>' || s.[0] = '<' || s.[0] = '=') then Some s.[0] else None in
  let body = match priv with Some _ -> String.sub s 1 (n - 1) | None -> s in
  (* strip intermediate bytes *)
  let inter = Buffer.create 2 in
  let body =
    String.concat ""
      (List.map (fun c -> String.make 1 c)
         (List.filter
            (fun c -> if c = ' ' || c = '$' || c = '"' || c = '\'' then (Buffer.add_char inter c; false) else true)
            (List.init (String.length body) (String.get body))))
  in
  let ps =
    List.map
      (fun x -> match int_of_string_opt (List.hd (String.split_on_char ':' x)) with Some v -> v | None -> 0)
      (if body = "" then [] else String.split_on_char ';' body)
  in
  (priv, ps, Buffer.contents inter)

let csi t b final =
  let s = t.scr in
  let priv, ps, inter = params b in
  let p i d = match List.nth_opt ps i with Some 0 | None -> d | Some v -> v in
  s.wrap_pending <- false;
  match (priv, final) with
  | None, 'A' -> s.cr <- max s.top (s.cr - p 0 1)
  | None, 'B' -> s.cr <- min s.bot (s.cr + p 0 1)
  | None, 'C' -> s.cc <- s.cc + p 0 1; clamp s
  | None, 'D' -> s.cc <- s.cc - p 0 1; clamp s
  | None, 'E' -> s.cr <- s.cr + p 0 1; s.cc <- 0; clamp s
  | None, 'F' -> s.cr <- s.cr - p 0 1; s.cc <- 0; clamp s
  | None, 'G' -> s.cc <- p 0 1 - 1; clamp s
  | None, 'd' -> s.cr <- p 0 1 - 1; clamp s
  | None, ('H' | 'f') -> s.cr <- p 0 1 - 1; s.cc <- p 1 1 - 1; clamp s
  | None, 'J' -> (
      match p 0 0 with
      | 0 -> erase_line s s.cr s.cc (s.cols - 1); for r = s.cr + 1 to s.rows - 1 do erase_line s r 0 (s.cols - 1) done
      | 1 -> erase_line s s.cr 0 s.cc; for r = 0 to s.cr - 1 do erase_line s r 0 (s.cols - 1) done
      | _ -> for r = 0 to s.rows - 1 do erase_line s r 0 (s.cols - 1) done)
  | None, 'K' -> (
      match p 0 0 with
      | 0 -> erase_line s s.cr s.cc (s.cols - 1)
      | 1 -> erase_line s s.cr 0 s.cc
      | _ -> erase_line s s.cr 0 (s.cols - 1))
  | None, 'X' -> erase_line s s.cr s.cc (s.cc + p 0 1 - 1)
  | None, 'P' ->
      let n = p 0 1 and row = s.grid.(s.cr) in
      for c = s.cc to s.cols - 1 do
        row.(c) <- (if c + n < s.cols then row.(c + n) else " ")
      done
  | None, '@' ->
      let n = p 0 1 and row = s.grid.(s.cr) in
      for c = s.cols - 1 downto s.cc do
        row.(c) <- (if c - n >= s.cc then row.(c - n) else " ")
      done
  | None, 'L' -> if s.cr >= s.top && s.cr <= s.bot then (let t0 = s.top in s.top <- s.cr; scroll_down s (p 0 1); s.top <- t0)
  | None, 'M' -> if s.cr >= s.top && s.cr <= s.bot then (let t0 = s.top in s.top <- s.cr; scroll_up s (p 0 1); s.top <- t0)
  | None, 'S' -> scroll_up s (p 0 1)
  | None, 'T' -> scroll_down s (p 0 1)
  | None, 'r' ->
      s.top <- p 0 1 - 1;
      s.bot <- p 1 s.rows - 1;
      if s.top >= s.bot || s.bot >= s.rows then (s.top <- 0; s.bot <- s.rows - 1);
      s.cr <- 0; s.cc <- 0
  | None, 's' -> s.saved <- (s.cr, s.cc)
  | None, 'u' -> let r, c = s.saved in s.cr <- r; s.cc <- c
  (* queries *)
  | None, 'n' when p 0 0 = 6 -> reply t (Printf.sprintf "\027[%d;%dR" (s.cr + 1) (s.cc + 1))
  | None, 'n' when p 0 0 = 5 -> reply t "\027[0n"
  | Some '?', 'n' when p 0 0 = 6 -> reply t (Printf.sprintf "\027[?%d;%dR" (s.cr + 1) (s.cc + 1))
  | None, 'c' -> reply t "\027[?62;22c"
  | Some '>', 'c' -> reply t "\027[>0;10;1c"
  | Some '>', 'q' -> reply t "\027P>|mirage-vt(0.1)\027\\"
  | None, 't' when p 0 0 = 18 -> reply t (Printf.sprintf "\027[8;%d;%dt" s.rows s.cols)
  | None, 't' when p 0 0 = 14 -> reply t (Printf.sprintf "\027[4;%d;%dt" (s.rows * 16) (s.cols * 8))
  | None, 't' when p 0 0 = 16 -> reply t "\027[6;16;8t"
  | Some '?', 'p' when inter = "$" -> reply t (Printf.sprintf "\027[?%d;2$y" (p 0 0))
  | Some '?', 'u' -> () (* kitty keyboard query: unsupported; the DA1 reply that follows says so *)
  (* modes *)
  | Some '?', ('h' | 'l') ->
      let on = final = 'h' in
      List.iter
        (fun m ->
          if m = 1049 || m = 1047 || m = 47 then begin
            if on && s.alt = None then begin
              s.alt <- Some s.grid;
              if m = 1049 then s.saved <- (s.cr, s.cc);
              s.grid <- blank s.rows s.cols
            end
            else if (not on) then
              match s.alt with
              | Some g ->
                  s.grid <- g;
                  s.alt <- None;
                  if m = 1049 then (let r, c = s.saved in s.cr <- r; s.cc <- c)
              | None -> ()
          end)
        ps
  | _ -> () (* SGR and everything else: no visual attributes are kept *)

let osc t b =
  let s = Buffer.contents b in
  match String.split_on_char ';' s with
  | ("10" | "11" | "12") :: "?" :: _ as l ->
      let code = List.hd l in
      let rgb = if code = "11" then "0000/0000/0000" else "ffff/ffff/ffff" in
      reply t (Printf.sprintf "\027]%s;rgb:%s\027\\" code rgb)
  | "4" :: idx :: "?" :: _ -> reply t (Printf.sprintf "\027]4;%s;rgb:8080/8080/8080\027\\" idx)
  | _ -> ()

(* BEGIN already-checked screen primitive boundaries *)
let blank rows cols=emit "blank"[string_of_int rows;string_of_int cols];blank rows cols
let linefeed s=screen "linefeed"[](fun()->linefeed s)
let scroll_down s n=screen "scroll_down"[string_of_int n](fun()->scroll_down s n)
let put_glyph s text=screen "glyph"[text](fun()->put_glyph s text)
let csi t b c=screen "csi"[Stdlib.Buffer.contents b;String.make 1 c](fun()->csi t b c)
let osc t b=screen "osc"[Stdlib.Buffer.contents b](fun()->osc t b)
(* END already-checked screen primitive boundaries *)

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
