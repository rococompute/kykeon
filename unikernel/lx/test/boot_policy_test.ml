open Lwt.Infix
module P=Boot_policy
module A=Boot_policy_adapter
module O=Ocaml_boot_reference
let checked=ref 0
let observe f=try Ok(f())with e->Error(Printexc.to_string e)
let native={A.native with P.buffer_new=O.Buffer.create;
 buffer_add=(fun b c->O.Buffer.add_char b c;b);buffer_text=O.Buffer.contents;
 buffer_clear=(fun b->O.Buffer.clear b;b);text_index=O.String.index_opt;
 text_colons=O.String.split_on_char ':';text_has_slash=(fun s->O.String.contains s '/');
 text_trim=O.String.trim;text_integer=O.int_of_string}
let network={P.parse_prefix=O.Ipaddr.V4.Prefix.of_string_exn;
 parse_address=(fun s->match O.Ipaddr.V4.of_string s with Ok a->Some a|Error _->None);
 prefix_contains=O.Ipaddr.V4.Prefix.mem}
let compare label old fresh=
 O.reset();let expected=observe old in let trace=List.rev !(O.events)in
 O.reset();let actual=observe fresh in let current=List.rev !(O.events)in
 incr checked;if expected<>actual||trace<>current then begin
  Printf.eprintf "Boot mismatch %s #%d\nold=%s\nnew=%s\nold trace=%s\nnew trace=%s\n"label !checked
   (String.escaped(Marshal.to_string expected[]))(String.escaped(Marshal.to_string actual[]))
   (String.concat "|"trace)(String.concat "|"current);failwith "boot differs"
 end;List.length trace
let faults label old fresh=
 let events=compare label old fresh in
 for kind=0 to 2 do for after=0 to events do
  O.reset ~after ~kind();let expected=observe old in let trace=List.rev !(O.events)in
  O.reset ~after ~kind();let actual=observe fresh in
  incr checked;if expected<>actual||trace<>List.rev !(O.events)then failwith("boot fault "^label)
 done done
let config text=
 ignore(compare("words "^String.escaped text)(fun()->O.words text)(fun()->P.words_with native text));
 ignore(compare("unescape "^String.escaped text)(fun()->O.unescape text)(fun()->P.unescape_with native text));
 ignore(compare("split "^String.escaped text)(fun()->O.Str_split.split text)(fun()->P.split_with native text));
 incr checked;if O.key_name text<>P.key_name text then failwith "key name"
let addresses=["1.2.3.4";"10.0.0.2";"127.0.0.1";"255.255.255.255";"::1";"bad";""]
let ports=[min_int;-1;0;1;22;443;65535;max_int]
let egress entries=
 let result old()=let policy=if old then O.egress_policy entries else P.egress_policy_with native network entries in
  List.concat_map(fun address->List.map(fun port->policy address port)ports)addresses in
 faults ("egress "^String.concat ","entries)(result true)(result false)
let phase f=
 match try `Promise(f())with e->`Throw(Printexc.to_string e)with
 |`Throw e->"throw",Error e
 |`Promise promise->let initial=match Lwt.state promise with Lwt.Return _->"return"|Lwt.Fail _->"fail"|Lwt.Sleep->"sleep"in
  initial,observe(fun()->Lwt_main.run promise)
let drive ?after ?(kind=0) ?(delayed=false) ?(threshold=2) original script=
 O.reset ?after ~kind();let seen=ref 0 and slept=ref 0 and typed=ref[]in
 let ops:O.driver_ops={
  O.sleep=(fun ms->O.emit("sleep:"^string_of_int ms);incr slept;
   if delayed then Lwt.pause()else Lwt.return_unit);
  type_=(fun s->O.emit("type:"^s);typed:=s::!typed);
  screen=(fun s->O.emit("screen:"^s));
  contains=(fun s->O.emit("screen-contains:"^s);incr seen;!seen>=threshold);
  unknown=(fun s->O.emit("warning:"^s))}in
 O.driver:=ops;
 let modern:P.driver_operations={
  P.sleep=(fun ms->O.Mirage_sleep.ns(O.Duration.of_ms ms));type_=ops.type_;
  screen=(fun()->O.show_screen()"driver");contains=ops.contains;
  unknown=(fun step->O.Logs.warn(fun m->m "driver: unknown step %S"step))}in
 let result=Lwt.with_value O.context(Some 42)(fun()->phase(fun()->if original then O.drive()script else P.drive_with native modern script))in
 result,List.rev !(O.events),!seen,!slept,List.rev !typed
let check_drive ?(faults=false) ?(threshold=2) script=
 List.iter(fun delayed->let old=drive ~delayed ~threshold true script and fresh=drive ~delayed ~threshold false script in
  incr checked;if old<>fresh then begin
   Printf.eprintf "Driver differs %S\nold=%s\nnew=%s\n"script(String.escaped(Marshal.to_string old[]))(String.escaped(Marshal.to_string fresh[]));failwith "driver differs"end;
  if faults then let _,events,_,_,_=old in for kind=0 to 2 do for after=0 to List.length events do
   incr checked;if drive ~after ~kind ~delayed ~threshold true script<>drive ~after ~kind ~delayed ~threshold false script then failwith("driver fault "^script)
  done done
 )[false;true]
let cancel_drive original script=
 O.reset();let pending,_=Lwt.task()in let typed=ref[]in
 let ops:O.driver_ops={O.sleep=(fun ms->O.emit("sleep:"^string_of_int ms);pending);
  type_=(fun text->typed:=text::!typed);screen=(fun _->());contains=(fun text->O.emit("screen-contains:"^text);false);unknown=(fun _->())}in
 O.driver:=ops;
 let modern:P.driver_operations={P.sleep=(fun ms->O.Mirage_sleep.ns(O.Duration.of_ms ms));
  type_=ops.type_;screen=(fun()->());contains=ops.contains;unknown=(fun _->())}in
 let promise=if original then O.drive()script else P.drive_with native modern script in
 let initial=Lwt.state promise in Lwt.cancel promise;
 let view=function Lwt.Sleep->"sleep"|Lwt.Return()->"return"|Lwt.Fail error->Printexc.to_string error in
 view initial,view(Lwt.state promise),view(Lwt.state pending),List.rev !(O.events),!typed
let ()=
 for a=0 to 255 do for b=0 to 255 do config(String.init 2(function 0->Char.chr a|_->Char.chr b))done done;
 List.iter(fun s->config s;faults "words"(fun()->O.words s)(fun()->P.words_with native s);
  faults "unescape"(fun()->O.unescape s)(fun()->P.unescape_with native s))
  ["";"\\";"''";"\"\"";"'it'\\''s'";"one 'two three' \"four\\ five\"";"a\tb\n'c";"unterminated '\\quote";"\\n\\r\\t\\e\\q\\\\"];
 List.iter config [";";";;";";;;";";;;;";"a;;";";;a";"a;;;b";"a;;;;b"];
 let envs=[[];["A=1"];["A=2";"A=3"];["";"=empty";"bare";"A==1"];O.default_env]in
 List.iter(fun base->List.iter(fun extra->faults "environment"(fun()->O.merge_env base extra)(fun()->P.merge_env native base extra))envs)envs;
 let extra=["A=extra";"C=tail"]in
 incr checked;(match P.merge_env P.native_strings ["A=old";"B=kept"] extra with
  |"B=kept"::tail when tail==extra->()|_->failwith "environment suffix identity");
 List.iter egress [ [];["1.2.3.4"];["1.2.3.4:443"];["10.0.0.0/8";"127.0.0.1:22"];
  ["1.2.3.4:443";"bad:bad"];["bad:bad"];["bad:22"];["10.0.0.0/99"];
  ["::1"];["1.2.3.4:"];["1.2.3.4:-1"];["1.2.3.4:4611686018427387903"]];
 List.iter(check_drive ~faults:true)
  ["";";;";"sleep 1;;type hello\\nworld;;key enter;;screen;;wait hello;;unknown stuff";
   " sleep -1 ;;type  hello  ;;key ctrl-c;;wait";"sleep bad";"sleep";"wait x;;wait y";"type";"screen ignored"];
 check_drive ~threshold:10000 "wait never";
 List.iter(fun script->incr checked;if cancel_drive true script<>cancel_drive false script then failwith "driver cancellation")
  ["sleep 1;;type unreachable";"wait never;;type unreachable"];
 let (_,_,seen,slept,_)=drive ~threshold:10000 false "wait never"in
 incr checked;if seen<>601||slept<>600 then failwith "driver historical poll limit";
 let rng=Random.State.make[|1729;0x424f4f54|]in
 let chars="abcXYZ012 ='\"\\\t\n;:-/"in
 for _=1 to 5000 do
  let text=String.init(Random.State.int rng 150)(fun _->chars.[Random.State.int rng(String.length chars)])in
  config text;
  if Random.State.int rng 10=0 then check_drive text
 done;
 (* Large scans stay in native strings and Buffer cursors. *)
 config(String.make 100000 'a');
 ignore(compare "large env"(fun()->O.merge_env [] (List.init 100000(fun n->"K"^string_of_int n^"=v")))
   (fun()->P.merge_env native [] (List.init 100000(fun n->"K"^string_of_int n^"=v"))));
 Printf.printf "PASS: %d boot words/environment/egress/driver output, effect, fault and promise-phase comparisons match original OCaml.\n" !checked

let () =
 let context = Lwt.new_key () in
 let failure = Invalid_argument (String.make 256 'b') in
 let run call =
  let gate, wake = Lwt.task () in
  let phases = ref [] in
  let sleep duration = phases := (duration,Lwt.get context) :: !phases; gate in
  let type_ text = phases := (String.length text,Lwt.get context) :: !phases; raise failure in
  let result = Lwt.with_value context (Some 12) (fun () -> call sleep type_) in
  let pending = Lwt.is_sleeping result in
  Lwt.with_value context (Some 51) (fun () -> Lwt.wakeup wake ());
  let same = match Lwt.state result with Lwt.Fail error -> error == failure | _ -> false in
  pending,same,List.rev !phases
 in
 let script = "sleep 6;;type x" in
 let frozen sleep type_ = A.drive {sleep;type_;screen=ignore;contains=(fun _ -> false);unknown=ignore} script in
 let checked sleep type_ = P.drive_with P.native_strings
   {sleep;type_;screen=ignore;contains=(fun _ -> false);unknown=ignore} script in
 let old = run frozen and fresh = run checked in
 if old <> fresh || fresh <> (true,true,[(6,Some 12);(1,Some 12)]) then failwith "frozen driver phase changed";
 print_endline "PASS: frozen driver retains promise phase, context and exception identity."
