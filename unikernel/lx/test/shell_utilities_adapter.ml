(* String and Lwt boundaries for the checked utility decisions. Keep collectors
   native: OCaml's map/filter preserve their TMC stack/allocation behavior. *)
open Lwt.Infix
module P=Shell_utilities
let native_strings={P.length=String.length;get=String.get;slice=String.sub;
 drop=Cmd.drop;rindex=String.rindex_opt;prefix=Cmd.starts_with;suffix=Cmd.ends_with;
 all=String.for_all;contains=String.contains;concat=String.concat;map=List.map;filter=List.filter}
let strip native text=
 let lookup=native.P.get text in
 let rec loop position=
  let next=P.strip_chunk P.strip_tokens lookup position in
  if P.strip_continue position next then loop next else native.P.slice text 0 next
 in loop(native.P.length text)
let output ~stdout ~stderr=function
 |P.Output text->stdout text>|=P.success
 |P.Failure(text,status)->stderr text>|=fun()->status
let echo native escapes ~stdout args=stdout(P.echo native escapes args)>|=P.success
let basename native ~stdout ~stderr args=output ~stdout ~stderr(P.basename_output native(strip native)args)
let dirname native ~stdout ~stderr args=output ~stdout ~stderr(P.dirname_output native(strip native)args)
(* No encompassing effects record: the assignment closure is consumed before
   the first bind, whereas stderr keeps the original output record live. *)
let printf format ~assign ~stdout ~stderr args=match P.printf_start args with
 |P.Printf_usage->stderr P.printf_missing>|=fun()->P.printf_usage_status
 |P.Printf_format(variable,fmt,rest)->
  let text,errors=format fmt rest in
  (match P.printf_destination variable text with
   |P.Printf_assign(name,text)->assign name text;Lwt.return_unit
   |P.Printf_stdout text->stdout text)>>=fun()->
  Lwt_list.iter_s(fun error->stderr(P.printf_error error))errors>|=fun()->P.printf_status errors
