(* Public raw Shell.out retention: keeping copied callback fields is not the
   same as retaining the record passed by the caller. *)
open Lwt.Infix
module O=Ocaml_shell_output_record_reference
let collect ()=Gc.full_major();Gc.full_major()
let pending=function Lwt.Sleep->true|_->false
let status promise=match Lwt.state promise with
 |Lwt.Return rc->`Return rc|Lwt.Fail Lwt.Canceled->`Cancelled
 |Lwt.Fail e->failwith("unexpected program failure: "^Printexc.to_string e)
 |Lwt.Sleep->`Pending
let patch="*** Begin Patch\n*** Update File: /output-record-absent\n@@\n-x\n+y\n*** End Patch\n"
let make_io ()=Shell.make_io ~cwd:"/" ~env:[]
 ~read:(fun _ _->Lwt.return "") ~write:(fun _ _->Lwt.return_unit)
 ~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none) ()
let[@inline never] begin_case original which multiple =
 let io=make_io()in
 if which=1 then ignore(Vfs.mkdir_p "/output-record-destination");
 let output,resolver=Lwt.task()in
 let record=Weak.create 1 and unused=Weak.create 1 in
 let payload=ref(String.make 1048576 'u')in Weak.set unused 0(Some payload);
 let out={Shell.o=(fun _->ignore(Sys.opaque_identity payload);Lwt.return_unit);
          e=(fun _->output)}in
 Weak.set record 0(Some out);
 let args=if multiple then ["/output-record-absent";"/output-record-second-absent"]else["/output-record-absent"]in
 let promise=match which with
 |0->let args="-e"::args in if original then O.paths io "realpath" args out else Shell.command io("realpath"::args)~stdin:Cmd.no_input out
 |1->let args=args@["/output-record-destination"]in if original then O.transfer io "cp" args out else Shell.command io("cp"::args)~stdin:Cmd.no_input out
 |_->if original then O.apply_patch io patch out else Shell.apply_patch io patch out
 in promise,resolver,(fun()->[Weak.check record 0;Weak.check unused 0])
let settle cancel resolver promise=
 if cancel then Lwt.cancel promise else begin
  Lwt.wakeup resolver();
 end;
 if pending(Lwt.state promise)then failwith"driver did not settle output";
 status promise
let observe original which multiple cancel=
 let promise,resolver,weak=begin_case original which multiple in
 if not(pending(Lwt.state promise))then failwith"fixture must be pending in first stderr";
 collect();let before=weak() in
 let final=settle cancel resolver promise in
 collect();let after=weak() in
 before,final,after
let flags values=String.concat ","(List.map string_of_bool values)
let show(before,result,after)=
 let result=match result with `Return rc->"return:"^string_of_int rc|`Cancelled->"cancelled"|`Pending->"pending"in
 Printf.sprintf "pending=[%s] %s released=[%s]"(flags before)result(flags after)
let ()=
 let failures=ref 0 in
 for which=0 to 2 do
  List.iter(fun multiple->List.iter(fun cancel->
   let old=observe true which multiple cancel in
   let fresh=observe false which multiple cancel in
   Printf.printf "raw output record: command=%d multiple=%b cancel=%b old=%s new=%s\n%!"which multiple cancel(show old)(show fresh);
   if old<>fresh then incr failures;
   let before,_,after=old in
   if before<>[true;true]||after<>[false;false]then failwith "raw control lifetime sensitivity failed"
  )[false;true])[false;true]
 done;
 if !failures<>0 then failwith(Printf.sprintf "%d public Shell.out record/unused callback lifetime mismatches"!failures);
 Printf.printf "PASS: raw path/copy/patch output records and unused callbacks retain native pending/settled/cancelled lifetimes\n%!"

(* A forwarding closure must also disappear at the same terminal boundary:
   there is no remaining fold callback in these two controls. *)
let[@inline never] begin_terminal original which =
 let io=make_io()in
 let output,resolver=Lwt.task()in
 let weak=Weak.create 1 and unused=Weak.create 1 in
 let payload=ref(String.make 1048576 'u')in Weak.set unused 0(Some payload);
 let write _=ignore(Sys.opaque_identity payload);output in
 let out=if which=0 then {Shell.o=(fun _->Lwt.return_unit);e=write}
  else {Shell.o=write;e=(fun _->Lwt.return_unit)}in
 Weak.set weak 0(Some out);
 let promise=if which=0 then
  (if original then O.transfer io "cp" [] out else Shell.command io["cp"]~stdin:Cmd.no_input out)
 else let text="*** Begin Patch\n*** End Patch\n"in
  if original then O.apply_patch io text out else Shell.apply_patch io text out
 in promise,resolver,(fun()->[Weak.check weak 0;Weak.check unused 0])
let ()=
 for which=0 to 1 do List.iter(fun cancel->
  let observe original=
   let promise,resolver,weak=begin_terminal original which in
   if not(Lwt.is_sleeping promise)then failwith"terminal control not pending";
   collect();let during=weak()in let result=settle cancel resolver promise in
   collect();during,result,weak()in
  let old=observe true and fresh=observe false in
  if old<>fresh then failwith"terminal output wrapper retained consumed public record";
  let before,_,after=old in
  if before<>[false;false]||after<>[false;false]then failwith"terminal release control lost sensitivity"
 )[false;true]done;
 Printf.printf"PASS: terminal copy diagnostics and patch success release consumed output records before pending writes\n%!"
