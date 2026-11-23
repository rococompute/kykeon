(* Frozen boot helpers from d8c3bb9, with observational primitive hooks. *)
exception Fault
let events = ref []
let fault_after = ref None
let fault_kind = ref 0
let count = ref 0
let context = Lwt.new_key ()
let emit event =
 events := (Printf.sprintf "%d:%s" (Option.value ~default:(-1) (Lwt.get context)) event) :: !events;
 let n = !count in incr count;
 if Some n = !fault_after then match !fault_kind with 0 -> raise Fault | 1 -> failwith "boot injected" | _ -> invalid_arg "boot injected"
let reset ?after ?(kind=0) () = events:=[];count:=0;fault_after:=after;fault_kind:=kind
let int_of_string text=emit("integer:"^text);int_of_string text
module Buffer=struct
 include Buffer
 let create n=emit("new:"^string_of_int n);Buffer.create n
 let add_char b c=emit("add:"^string_of_int(Char.code c));Buffer.add_char b c
 let contents b=emit "contents";Buffer.contents b
 let clear b=emit "clear";Buffer.clear b
end
module String=struct
 include String
 let index_opt text c=emit("index:"^string_of_int(Char.code c)^":"^text);String.index_opt text c
 let contains text c=emit("contains:"^string_of_int(Char.code c)^":"^text);String.contains text c
 let split_on_char c text=emit("split:"^string_of_int(Char.code c)^":"^text);String.split_on_char c text
 let trim text=emit("trim:"^text);String.trim text
end
module Ipaddr=struct
 include Ipaddr
 module V4=struct
  include Ipaddr.V4
  let of_string text=emit("address:"^text);Ipaddr.V4.of_string text
  module Prefix=struct
   include Ipaddr.V4.Prefix
   let of_string_exn text=emit("prefix:"^text);Ipaddr.V4.Prefix.of_string_exn text
   let mem address prefix=emit("member:"^Ipaddr.V4.to_string address^":"^Ipaddr.V4.Prefix.to_string prefix);Ipaddr.V4.Prefix.mem address prefix
  end
 end
end
type driver_ops={sleep:int->unit Lwt.t;type_:string->unit;screen:string->unit;contains:string->bool;unknown:string->unit}
let driver=ref{sleep=(fun _->assert false);type_=(fun _->assert false);screen=(fun _->assert false);contains=(fun _->assert false);unknown=(fun _->assert false)}
module Duration=struct let of_ms ms=emit("duration:"^string_of_int ms);ms end
module Mirage_sleep=struct let ns ms=(!driver).sleep ms end
module Lx=struct module Tty=struct let type_ _ text=(!driver).type_ text let screen_contains _ text=(!driver).contains text end end
module Logs=struct let warn f=f(fun fmt->Printf.ksprintf(fun text->(!driver).unknown text)fmt) end
let show_screen _ label=(!driver).screen label

open Lwt.Infix
module Str_split=struct
(* split on ";;" *)
let split s =
  let n = String.length s in
  let rec go i start acc =
    if i + 1 >= n then List.rev (String.sub s start (n - start) :: acc)
    else if s.[i] = ';' && s.[i + 1] = ';' then go (i + 2) (i + 2) (String.sub s start (i - start) :: acc)
    else go (i + 1) start acc
  in
  if n = 0 then [] else go 0 0 []

end
let words s =
  let out = ref [] and b = Buffer.create 32 and have = ref false and q = ref None and esc = ref false in
  String.iter
    (fun c ->
      match (!q, c) with
      | _, c when !esc -> Buffer.add_char b c; have := true; esc := false
      | (None | Some '"'), '\\' -> esc := true; have := true
      | None, (' ' | '\t') -> if !have then (out := Buffer.contents b :: !out; Buffer.clear b; have := false)
      | None, ('\'' | '"') -> q := Some c; have := true
      | Some q', c when c = q' -> q := None
      | _, c -> Buffer.add_char b c; have := true)
    s;
  if !have then out := Buffer.contents b :: !out;
  List.rev !out

let default_env =
  [ "HOME=/home/agent"; "USER=agent"; "LOGNAME=agent"; "SHELL=/bin/bash";
    "PATH=/usr/local/bin:/usr/bin:/bin"; "TERM=xterm-256color"; "COLORTERM=truecolor";
    "LANG=C.UTF-8"; "TMPDIR=/tmp"; "TZ=UTC" ]

let merge_env base extra =
  let key e = match String.index_opt e '=' with Some i -> String.sub e 0 i | None -> e in
  let extra_keys = List.map key extra in
  List.filter (fun e -> not (List.mem (key e) extra_keys)) base @ extra

let key_name = function
  | "enter" -> "\r" | "tab" -> "\t" | "esc" -> "\027" | "backspace" -> "\127"
  | "up" -> "\027[A" | "down" -> "\027[B" | "right" -> "\027[C" | "left" -> "\027[D"
  | "ctrl-c" -> "\003" | "ctrl-d" -> "\004" | s -> s

let unescape s =
  let b = Buffer.create (String.length s) in
  let n = String.length s in
  let rec go i =
    if i < n then
      if s.[i] = '\\' && i + 1 < n then (
        (match s.[i + 1] with 'n' -> Buffer.add_char b '\n' | 'r' -> Buffer.add_char b '\r' | 't' -> Buffer.add_char b '\t' | 'e' -> Buffer.add_char b '\027' | c -> Buffer.add_char b c);
        go (i + 2))
      else (Buffer.add_char b s.[i]; go (i + 1))
  in
  go 0;
  Buffer.contents b

let drive tty script =
  let steps = List.filter (( <> ) "") (List.map String.trim (Str_split.split script)) in
  Lwt_list.iter_s
    (fun step ->
      let verb, arg = match String.index_opt step ' ' with Some i -> (String.sub step 0 i, String.sub step (i + 1) (String.length step - i - 1)) | None -> (step, "") in
      match verb with
      | "sleep" -> Mirage_sleep.ns (Duration.of_ms (int_of_string arg))
      | "type" -> Lx.Tty.type_ tty (unescape arg); Lwt.return_unit
      | "key" -> Lx.Tty.type_ tty (key_name arg); Lwt.return_unit
      | "screen" -> show_screen tty "driver"; Lwt.return_unit
      | "wait" ->
          let rec poll n =
            if Lx.Tty.screen_contains tty arg || n = 0 then Lwt.return_unit
            else Mirage_sleep.ns (Duration.of_ms 100) >>= fun () -> poll (n - 1)
          in
          poll 600
      | _ -> Logs.warn (fun m -> m "driver: unknown step %S" step); Lwt.return_unit)
    steps

let egress_policy entries =
  if entries = [] then fun _ _ -> true
  else
    let rules =
      List.map
        (fun e ->
          match String.split_on_char ':' e with
          | [ cidr; port ] -> (Ipaddr.V4.Prefix.of_string_exn (if String.contains cidr '/' then cidr else cidr ^ "/32"), Some (int_of_string port))
          | _ -> (Ipaddr.V4.Prefix.of_string_exn (if String.contains e '/' then e else e ^ "/32"), None))
        entries
    in
    fun ip port ->
      match Ipaddr.V4.of_string ip with
      | Error _ -> false
      | Ok a -> List.exists (fun (pfx, p) -> Ipaddr.V4.Prefix.mem a pfx && (p = None || p = Some port)) rules
