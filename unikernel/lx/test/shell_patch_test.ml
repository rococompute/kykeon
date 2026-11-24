open Lwt.Infix
module P=Shell_patch
module A=Shell_patch_adapter
module O=Ocaml_shell_patch_reference
let ()=
 if Array.length Sys.argv=3 && String.starts_with~prefix:"--heap-"Sys.argv.(1)then begin
  let size=int_of_string Sys.argv.(2)and native=P.native_strings in
  let payload=String.make size 'x'in
  let text=if Sys.argv.(1)="--heap-patch"then "*** Begin Patch\n*** Add File: large\n+"^payload^"\n*** End Patch\n"else payload in
  Gc.full_major();let before=Gc.allocated_bytes()in
  if Sys.argv.(1)="--heap-lines"then begin
   (match P.lines native text with [line]when line=payload->()|_->failwith"large split result changed");
   if P.trim native text!=text then failwith"unchanged trim identity changed"
  end else begin
   match P.patch_start native text with
   |P.Patch_operations([(name,body)],_,_)->
    (match P.operation_step native name body(fun rc changed->P.Patch_operation_done(rc,changed))[]with
    |P.Patch_absolute(_,next)->(match next"/large"with P.Patch_dirname(_,next)->(match next"/"with P.Patch_mkdir(_,P.Patch_add_record(_,content,_,_))when content=payload^"\n"->()|_->assert false)|_->assert false)
    |_->assert false)
   |_->assert false
  end;
  let allocated=Gc.allocated_bytes()-.before in
  if allocated>float_of_int(8*size+4194304)then failwith"patch allocated a byte-list-sized heap";
  Printf.printf"patch heap probe: operation=%s bytes=%d allocated=%.0f\n%!"Sys.argv.(1)size allocated;exit 0
 end;
 if Array.length Sys.argv=3 && Sys.argv.(1)="--hunk-count"then begin
  let count=int_of_string Sys.argv.(2)in
  let values=List.init count(fun _->"")in
  if P.count_values values<>count then failwith"tail count wrong";
  (match P.hunks_step P.native_strings Fun.id "a"None[values][]0 true[](fun rc changed->P.Patch_operation_done(rc,changed))with
  |P.Patch_array(_,next)->(match next()with P.Patch_search(_,_,_,actual,_,_,_,_)when actual=count->()|_->failwith"large old context count wrong")|_->assert false);
  let rec run=function
   |P.Patch_slice(_,_,_,next)->run(next())|P.Patch_values(_,next)->run(next[])|P.Patch_length(_,next)->run(next 0)
   |P.Patch_done actual when actual=count->()|_->failwith"large replacement count wrong"in
  run(P.found_hunk Fun.id()values 0(Some 0)[]0 true(fun _ position _->P.Patch_done position));
  Printf.printf"patch tail-safe hunk counts: %d old/replacement entries\n%!"count;exit 0
 end
exception Vfs_error of int
let context=Lwt.new_key()
type world={files:(string,string)Hashtbl.t;directories:(string,unit)Hashtbl.t;mutable cwd:string;
 events:string list ref;arrays:(int*string array)list ref;pending:(unit->unit)Queue.t;output:Buffer.t;errors:Buffer.t}
let make ~mode ~fault ~kind ~mutation initial=
 let events=ref[]and remaining=ref fault and arrays=ref[]and serial=ref 0 and pending=Queue.create()in
 let fail()=if kind mod 3=0 then Failure"patch primitive fault"else if kind mod 3=1 then Vfs_error 5 else Invalid_argument"patch primitive fault"in
 let log event=events:=(Printf.sprintf"%d:%s"(Option.value~default:(-1)(Lwt.get context))event)::!events;
  match !remaining with None->()|Some 0->raise(fail())|Some n->remaining:=Some(n-1)in
 let files=Hashtbl.create 16 and directories=Hashtbl.create 8 in
 List.iter(fun(path,text)->Hashtbl.replace files path text)initial;
 List.iter(fun path->Hashtbl.replace directories path())["/";"/next";"/dir"];
 let world={files;directories;cwd="/";events;arrays;pending;output=Buffer.create 32;errors=Buffer.create 32}in
 let absolute path=Vfs.normalize~cwd:world.cwd path in
 let io event action=
  log event;
  match mode with
  |0->Lwt.return(action())
  |1->let p,w=Lwt.wait()in Queue.add(fun()->try Lwt.wakeup w(action())with error->Lwt.wakeup_exn w error)pending;p
  |2->Lwt.fail(Failure"patch IO rejected")|3->raise(Failure"patch IO threw")
  |_->let p,w=Lwt.wait()in Queue.add(fun()->Lwt.wakeup_exn w(Failure"patch IO rejected"))pending;p
 in
 let identify array=fst(List.find(fun(_,value)->value==array)!arrays)in
 let register array=incr serial;arrays:=( !serial,array)::!arrays;if kind>=3 then log"array-created";array in
 let effects={A.strings={P.native_trim=(fun text->log("trim:"^text);String.trim text);native_split=(fun text->log("split:"^text);String.split_on_char '\n' text);native_starts=(fun prefix text->log("starts:"^prefix^":"^text);Cmd.starts_with prefix text)};absolute=(fun path->log("absolute:"^path);absolute path);
  dirname=(fun path->log("dirname:"^path);Filename.dirname path);
  mkdir=(fun path->log("mkdir:"^path);Hashtbl.replace directories path();if mutation=2 then world.cwd<-"/next";if kind>=3 then log"mkdir-written");
  parent=(fun path->log("parent:"^path);let path=absolute path in let directory=Filename.dirname path in if not(Hashtbl.mem directories directory)then raise(Vfs_error 2);directory,Filename.basename path);
  is_vfs_error=(function Vfs_error _->true|_->false);
  remove=(fun directory name->log("remove:"^directory^":"^name);Hashtbl.remove files(Filename.concat directory name);if kind>=3 then log"removed");
  read=(fun path->let resolved=absolute path in io("read:"^path)(fun()->let result=match Hashtbl.find_opt files resolved with Some text->Ok text|None->Error"missing"in if mutation=1 then world.cwd<-"/next";result));
  write=(fun path text->let resolved=absolute path in io("write:"^path^":"^text)(fun()->if not(Hashtbl.mem directories(Filename.dirname resolved))then raise(Vfs_error 2);Hashtbl.replace files resolved text;if kind>=3 then log"file-written"));
  array=(fun values->log("array:"^String.concat"|"values);register(Array.of_list values));
  values=(fun array->log("values:"^string_of_int(identify array));Array.to_list array);
  length=(fun array->log("length:"^string_of_int(identify array));Array.length array);
  get=(fun array index->log(Printf.sprintf"get:%d:%d"(identify array)index);let result=Array.get array index in if mutation=3 && index+1<Array.length array then array.(index+1)<-"mutated";result);
  slice=(fun array start count->log(Printf.sprintf"slice:%d:%d:%d"(identify array)start count);register(Array.sub array start count));
  stdout=(fun text->io("stdout:"^text)(fun()->Buffer.add_string world.output text));
  stderr=(fun text->io("stderr:"^text)(fun()->Buffer.add_string world.errors text));stdin=(fun()->io"stdin"(fun()->"*** Begin Patch\n*** End Patch\n"));
 }in world,effects
let checked_effects (effects : ('directory,'array) A.effects) : ('directory,'array) P.effects = {
 P.strings=effects.strings;absolute=effects.absolute;dirname=effects.dirname;mkdir=effects.mkdir;
 parent=effects.parent;is_vfs_error=effects.is_vfs_error;remove=effects.remove;
 read=effects.read;write=effects.write;array=effects.array;values=effects.values;
 array_length=effects.length;get=effects.get;slice=effects.slice;
 stdout=effects.stdout;stderr=effects.stderr;stdin=effects.stdin;
}
let snapshot world result=
 let state=match result with`Thrown error->"Throw:"^Printexc.to_string error|`Promise p->match Lwt.state p with
 Lwt.Return rc->"Return:"^string_of_int rc|Lwt.Fail error->"Fail:"^Printexc.to_string error|Lwt.Sleep->"Sleep"in
 state,world.cwd,List.sort compare(List.of_seq(Hashtbl.to_seq world.files)),List.sort compare(List.of_seq(Hashtbl.to_seq world.directories)),
 List.rev !(world.events),List.map(fun(id,array)->id,Array.to_list array)!(world.arrays),Buffer.contents world.output,Buffer.contents world.errors,Queue.length world.pending
let observe world start=
 let result=try`Promise(Lwt.with_value context(Some 777)start)with error->`Thrown error in
 let states=ref[snapshot world result]in
 while not(Queue.is_empty world.pending)do let resolve=Queue.take world.pending in
  (try Lwt.with_value context(Some 999)resolve with error->world.events:=("resolver-error:"^Printexc.to_string error)::!(world.events));states:=snapshot world result::!states done;
 List.rev !states
let checked=ref 0
let check ?(mode=0)?fault?(kind=0)?(mutation=0)?(initial=["/a","one\ntwo\nthree\n";"/b","old\n"])text=
 incr checked;
 let old,oe=make~mode~fault~kind~mutation initial and fresh,ne=make~mode~fault~kind~mutation initial in
 let expected=observe old(fun()->O.apply_patch oe text)and actual=observe fresh(fun()->P.apply (checked_effects ne) text)in
 if expected<>actual then failwith(Printf.sprintf"patch mismatch case=%d mode=%d mutation=%d fault=%s input=%S old=%s new=%s"!checked mode mutation
  (match fault with None->"none"|Some n->string_of_int n)text(Marshal.to_string expected[]|>String.escaped)(Marshal.to_string actual[]|>String.escaped))
let patch body="*** Begin Patch\n"^body^"*** End Patch\n"
let ()=
 let fixtures=["";"no patch";" *** Begin Patch \n";patch"";
  patch"*** Add File: fresh\n+hello\n+world\n";
  patch"*** Add File: nested/new\n+line\n*** Delete File: b\n";
  patch"*** Delete File: missing/old\n*** Add File: fresh\n+new\n";
  patch"*** Update File: a\n@@\n one\n-two\n+TWO\n three\n";
  patch"*** Update File: a\n*** Move to: moved\n@@\n-one\n+first\n";
  patch"*** Update File: a\n@@\n+prefix\n@@\n three\n+last\n";
  patch"*** Update File: a\n@@\n-no match\n+new\n@@\n-one\n+first\n";
  patch"*** Update File: a\n@@\n three\n+after\n@@\n one\n+earlier\n";
  patch"*** Update File: a\n@@\n  one \n+trimmed\n";
  patch"*** Update File: a\n*** Move to: missing/new\n";
  patch"*** Update File: absent\n@@\n+hello\n*** Add File: skipped\n+x\n";
  patch"*** Add File: first\n+ok\n*** Update File: absent\n+x\n*** Delete File: first\n";
  "ignored\n*** Begin Patch\n*** Add File: one\n+yes\n*** End Patchsuffix\n*** Add File: ignored\n+no\n";
  patch"*** Update File: a\n@@\n@@ duplicate\n\n*** End of File extra\n";
 ]in
 List.iter(fun text->List.iter(fun mode->List.iter(fun mutation->check~mode~mutation text)[0;1;2;3])[0;1;2;3;4])fixtures;
 List.iter(fun text->List.iter(fun kind->for fault=0 to 80 do List.iter(fun mode->check~mode~kind~fault text)[0;1]done)[0;1;2;3;4;5])fixtures;
 let random=Random.State.make[|1729;105|]in
 let lines=["";" one";" two";" three";"+new";"-one";"-two";" unmatched ";"@@";"@@ label";"*** End of File";"?weird"]in
 for _=1 to 5000 do
  let bodies=List.init(Random.State.int random 5)(fun _->
   let header=List.nth["*** Add File: fresh";"*** Update File: a";"*** Delete File: b";"*** Update File: absent";"*** Update File: a\n*** Move to: b"](Random.State.int random 5)in
   header^"\n"^String.concat"\n"(List.init(Random.State.int random 10)(fun _->List.nth lines(Random.State.int random(List.length lines))))^"\n")in
  check~mode:(Random.State.int random 2)~mutation:(Random.State.int random 4)(patch(String.concat""bodies))
 done;
 Printf.printf"shell patch: %d outputs/files/arrays/ordered effects/async phases matched original\n%!"!checked

let ()=
 for byte=0 to 255 do
  let c=String.make 1(Char.chr byte)in
  check(c^"*** Begin Patch"^c^"\n*** Add File: fresh\n+"^c^"\n*** End Patch\n");
  check~initial:["/a",c^"\n"](patch("*** Update File: a\n@@\n-"^c^"\n+changed\n"))
 done;
 let random=Random.State.make[|257;42|]in
 for _=1 to 2000 do
  let line=String.init(Random.State.int random 12)(fun _->Char.chr(Random.State.int random 256))in
  check~initial:["/a",line](patch("*** Update File: a\n@@\n-"^line^"\n+new\n"))
 done;
 let text=patch("*** Add File: large\n"^String.concat""(List.init 10000(fun _->"+line\n")))in check text;
 let original=String.concat""(List.init 10000(fun _->"prefix\n"))^"last\n"in
 check~initial:["/a",original](patch"*** Update File: a\n@@\n-last\n+changed\n");
 List.iter(fun args->List.iter(fun mode->List.iter(fun kind->for fault=0 to 15 do
   incr checked;
   let old,oe=make~mode~fault:(Some fault)~kind~mutation:0[]and fresh,ne=make~mode~fault:(Some fault)~kind~mutation:0[]in
   let expected=observe old(fun()->O.command oe args)and actual=observe fresh(fun()->P.command (checked_effects ne) args)in
   if expected<>actual then failwith"patch argument/stdin dispatch scope differed"
  done)[0;1;2])[0;1;2;3;4]) [ [];[patch"*** Add File: a\n+x\n"];["missing begin";patch""]];
 Printf.printf"shell patch total: %d comparisons including bytes/large input/argument dispatch passed\n%!"!checked

let ()=
 Vfs.root.Vfs.kind<-Vfs.Dir(Hashtbl.create 8);
 let output=Buffer.create 32 and errors=Buffer.create 32 in
 let io=Shell.make_io~read:(fun _ _->Lwt.return"")~write:(fun fd text->Buffer.add_string(if fd=2 then errors else output)text;Lwt.return_unit)
  ~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()in
 let out={Shell.o=(fun text->Buffer.add_string output text;Lwt.return_unit);e=(fun text->Buffer.add_string errors text;Lwt.return_unit)}in
 let apply text=let status=Lwt_main.run(Shell.apply_patch io text out)in if status<>0 then failwith"production apply_patch rejected fixture"in
 apply(patch"*** Add File: dir/a\n+one\n+two\n");
 apply(patch"*** Update File: dir/a\n*** Move to: b\n@@\n-two\n+TWO\n");
 if Vfs.lookup~cwd:"/""dir/a"<>None then failwith"production patch move retained old file";
 let node=Option.get(Vfs.lookup~cwd:"/""b")in
 if Lwt_main.run(Vfs.read_string node)<>"one\nTWO\n"then failwith"production patch contents differed";
 apply(patch"*** Delete File: b\n");
 if Vfs.lookup~cwd:"/""b"<>None || Buffer.contents errors<>""then failwith"production patch delete/diagnostics differed";
 Printf.printf"shell patch: production add/update/move/delete and diagnostics passed\n%!"

let ()=
 let probe argument size=
  let pid=Unix.create_process Sys.executable_name[|Sys.executable_name;argument;string_of_int size|]Unix.stdin Unix.stdout Unix.stderr in
  let rec wait()=try snd(Unix.waitpid[]pid)with Unix.Unix_error(Unix.EINTR,_,_)->wait()in
  match wait()with Unix.WEXITED 0->()|_->failwith"patch large-input probe failed"in
 List.iter(fun size->probe"--heap-lines"size;probe"--heap-patch"size)[16777216;67108864];
 probe"--hunk-count"1000000

let () =
 let failure = Invalid_argument (String.make 256 'p') in
 let text = patch "*** Delete File: old\n" in
 let run call =
  let _,effects = make ~mode:0 ~fault:None ~kind:0 ~mutation:0 [] in
  let phases = ref [] in
  let parent _ =
   phases := Lwt.get context :: !phases;
   raise failure
  in
  let result = Lwt.with_value context (Some 44) (fun () -> call {effects with parent} text) in
  let same = match Lwt.state result with Lwt.Fail error -> error == failure | _ -> false in
  same,List.rev !phases
 in
 let frozen = run A.apply and checked = run (fun e -> P.apply (checked_effects e)) in
 if checked <> frozen || checked <> (true,[Some 44]) then failwith "exact frozen patch operation scope differs";
 print_endline "PASS: frozen patch preserves exception identity, saved context and rejected promise."
