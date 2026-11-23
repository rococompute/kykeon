(* Frozen show_screen from d8c3bb9, with observable terminal primitives. *)
let events=ref [] and calls=ref 0 and fault=ref None
exception Fault
let emit text=events:=text::!events;let n= !calls in incr calls;if Some n= !fault then raise Fault
let current=ref ""
module Lx=struct
 module Tty=struct let screen_text tty=emit("screen:"^string_of_int tty);!current end
 module Guest=struct let console_write text=emit("write:"^text) end
end
let show_screen tty label =
  let text = Lx.Tty.screen_text tty in
  Lx.Guest.console_write (Printf.sprintf "\r\n----- screen (%s) -----\r\n%s----- end of screen -----\r\n" label
    (String.concat "\r\n" (String.split_on_char '\n' text)))
