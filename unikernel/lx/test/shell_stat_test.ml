open Lwt.Infix
module P=Shell_stat
module A=Shell_stat_adapter
module O=Ocaml_shell_stat_reference
module V=Vfs
exception Fault of string
let scope=Lwt.new_key()
let count=ref 0
let benchmark=Array.length Sys.argv>1 && Sys.argv.(1)="--format-benchmark"
let permissions n=
 let m=n.V.mode in let b i c=if m land(1 lsl i)<>0 then c else '-'in
 Printf.sprintf "%c%c%c%c%c%c%c%c%c"(b 8 'r')(b 7 'w')(b 6 'x')(b 5 'r')(b 4 'w')(b 3 'x')(b 2 'r')(b 1 'w')(b 0 'x')
let base ~resolve ~stdout ~stderr={
 A.strings={P.starts=Cmd.starts_with;drop=Cmd.drop;get=String.get};resolve;is_vfs_error=(function V.Err _->true|_->false);
 kind=(fun n->match n.V.kind with V.Dir _->P.Directory|V.Symlink _->P.Symlink|V.Chr _->P.Character|_->P.Other);
 size=V.size;mode=(fun n->n.V.mode);links=(fun n->n.V.nlink);inode=(fun n->n.V.ino);mtime=(fun n->n.V.mtime);
 time=Textutil.strftime;float=(Printf.sprintf "%.0f");decimal=string_of_int;
 octal=(fun padded value->if padded then Printf.sprintf "%04o" value else Printf.sprintf "%o" value);permissions;
 buffer=Buffer.create;add=Buffer.add_string;char=Buffer.add_char;contents=Buffer.contents;length=String.length;stdout;stderr;
}
type implementation=Original|Frozen|Source
let source_ops (ops : (_,_,_) A.effects)={
 P.strings_for_stat=ops.strings;resolve=(fun follow path->ops.resolve~follow path);
 is_vfs_error=ops.is_vfs_error;kind_of=ops.kind;
 size=ops.size;mode=ops.mode;links=ops.links;inode=ops.inode;mtime=ops.mtime;
 time=ops.time;float=ops.float;decimal=ops.decimal;octal=ops.octal;
 permissions=ops.permissions;buffer=ops.buffer;add_string=ops.add;add_char=ops.char;
 contents=ops.contents;length_text=ops.length;stdout=ops.stdout;stderr=ops.stderr;
}
let run_plain implementation effects args=match implementation with
 |Original->O.run effects args|Frozen->A.run effects args|Source->P.run(source_ops effects)args
let error=function Fault text->"fault:"^text|V.Err n->"vfs:"^string_of_int n|e->Printexc.to_string e
let execute ?fault ?(fault_vfs=false) ?(mode=0) ?(mutation=0) original input=
 V.next_ino:=10;
 let make text=let n=V.new_file text in n.V.mode<-0o6754;n.V.nlink<-3;n.V.mtime<-1700000000.25;n in
 let first=make "abc" and second=make ""in
 let dirs=V.mk(V.Dir(Hashtbl.create 1))0o755 and link=V.mk(V.Symlink"target")0o777 and chr=V.mk(V.Chr"null")0o666 in
 let args=List.map(fun text->Bytes.to_string(Bytes.of_string text))input in
 let events=ref[]and outputs=ref[]and ordinal=ref 0 and once=ref false and queue=Queue.create()and raws=ref[]in
 let event text=
  let index= !ordinal in incr ordinal;
  events:=Printf.sprintf "%d:%s@%s"index text(match Lwt.get scope with None->"none"|Some i->string_of_int i)::!events;
  if fault=Some index then(if fault_vfs then raise(V.Err 2)else raise(Fault text))in
 let mutate text=
  if not !once then begin
   if mutation=1&&text="size"then(once:=true;first.V.mode<-0;first.V.nlink<-99;first.V.kind<-V.Dir(Hashtbl.create 1);first.V.mtime<-0.);
   if mutation=2&&text="time"then(once:=true;first.V.mode<-0o111;first.V.nlink<-8;first.V.kind<-V.Symlink"changed");
   if mutation=3&&text="get"then(once:=true;List.iter(fun text->if String.length text>0 then Bytes.set(Bytes.unsafe_of_string text)0 '%')args);
   if mutation=4&&text="contents"then(once:=true;List.iter(fun text->if String.length text>=8 then Bytes.blit_string"--printf"0(Bytes.unsafe_of_string text)0 8)args);
   if mutation=5&&text="permissions"then(once:=true;first.V.kind<-V.Dir(Hashtbl.create 1));
   if mutation=6&&text="output"then(once:=true;second.V.kind<-V.Symlink"later";second.V.mtime<- -0.5;second.V.mode<-0o777)
  end in
 let observe name f=event name;let v=f()in mutate name;v in
 let output is_error text=
  event(if is_error then"stderr"else"stdout");outputs:=(is_error,text)::!outputs;mutate"output";
  let promise=match mode with
  |1->raise(Fault"output-invocation")|2->Lwt.fail(Fault"output-rejection")
  |3|4|5->let promise,waker=Lwt.task()in if mode<>5 then Queue.add(fun()->if mode=3 then Lwt.wakeup waker()else Lwt.wakeup_exn waker(Fault"queued-output"))queue;promise
  |_->Lwt.return_unit in raws:=promise::!raws;promise in
 let e=base ~resolve:(fun ~follow path->observe("resolve:"^string_of_bool follow^":"^path)(fun()->match path with
  |"a"->first|"b"|""->second|"dir"->dirs|"link"->if follow then first else link|"chr"->chr|"bad"->raise(V.Err 2)|"throw"->raise(Fault"resolve")|_->first))~stdout:(output false)~stderr:(output true)in
 let e={e with
  A.strings={P.starts=(fun prefix text->observe("starts:"^prefix^":"^text)(fun()->Cmd.starts_with prefix text));drop=(fun n text->observe"drop"(fun()->Cmd.drop n text));get=(fun text index->observe"get"(fun()->String.get text index))};
  size=(fun n->observe"size"(fun()->V.size n));time=(fun format time->observe"time"(fun()->Textutil.strftime format time));
  permissions=(fun n->observe"permissions"(fun()->permissions n));
  buffer=(fun n->observe"buffer"(fun()->Buffer.create n));add=(fun b text->observe("add:"^text)(fun()->Buffer.add_string b text));
  char=(fun b c->observe("char:"^String.make 1 c)(fun()->Buffer.add_char b c));contents=(fun b->observe"contents"(fun()->Buffer.contents b));length=(fun text->observe"length"(fun()->String.length text))}in
 let async_errors=ref[]and previous= !Lwt.async_exception_hook in Lwt.async_exception_hook:=(fun exn->async_errors:=error exn::!async_errors);
 let result=try `Promise(Lwt.with_value scope(Some 1)(fun()->run_plain original e args))with exn->`Throw(error exn)in
 let state()=match result with `Throw e->"throw:"^e|`Promise p->match Lwt.state p with Lwt.Return n->"return:"^string_of_int n|Lwt.Fail e->"fail:"^error e|Lwt.Sleep->"sleep"in
 let states=ref[state()]in
 while not(Queue.is_empty queue)do let wake=Queue.take queue in (try Lwt.with_value scope(Some 2)wake with exn->events:=("wake:"^error exn)::!events);states:=state()::!states done;
 (match result with `Promise p when Lwt.is_sleeping p->Lwt.cancel p|_->());states:=state()::!states;
 let raw_states=List.map(fun p->match Lwt.state p with Lwt.Sleep->"sleep"|Lwt.Return()->"return"|Lwt.Fail e->"fail:"^error e)!raws in
 let result=List.rev !states,List.rev !events,List.rev !outputs,raw_states,List.rev !async_errors,
  (first.V.mode,first.V.nlink,first.V.mtime,second.V.mode,second.V.mtime),args in
 Lwt.async_exception_hook:=previous;result,!ordinal
let check ?fault ?fault_vfs ?mode ?mutation args=
 let old,n=execute ?fault ?fault_vfs ?mode ?mutation Original args and frozen,_=execute ?fault ?fault_vfs ?mode ?mutation Frozen args
 and fresh,_=execute ?fault ?fault_vfs ?mode ?mutation Source args in
 incr count;if old<>fresh || frozen<>fresh then begin
  Printf.eprintf"stat mismatch #%d args=%s mode=%d mutation=%d fault=%d vfs=%b\n" !count(String.concat"|"args)(Option.value mode~default:0)(Option.value mutation~default:0)(Option.value fault~default:(-1))(Option.value fault_vfs~default:false);
  let show(s,e,o,_,_,_,_)=List.iter prerr_endline s;List.iter prerr_endline e;List.iter(fun(b,s)->Printf.eprintf"OUT%b:%S\n"b s)o in
  show old;prerr_endline"FROZEN";show frozen;prerr_endline"NEW";show fresh;failwith"stat differential mismatch"end;n
let formats=["";"%";"\\";"%s %n %N %F %a %A %Y %X %Z %W %y %x %z %w %U %G %u %g %h %i %b %B %o %d %D %t %T %% %q";"a\\nb\\tc\\qd";"%s%s%A%A%y%Y";"\000\255%\000\\\255"]
let fixtures=[[];["a"];["bad";"a";"b"];["throw";"b"];["dir";"link";"chr";"b"];["-c"];["--format"];["--printf"];["--printfjunk";"a"];["-L";"link"];["";"-z";"a"];["--";"-foo";"a"]]
let ()=if not benchmark then
 let fixtures=fixtures@List.concat_map(fun format->[["-c";format;"a";"bad";"b"];["--format="^format;"link";"dir"];["--printf="^format;"a"];["--printfjunk";"-c";format;"chr"]])formats in
 List.iter(fun args->for mutation=0 to 6 do for mode=0 to 5 do ignore(check ~mutation ~mode args)done done)fixtures;
 List.iter(fun args->List.iter(fun mode->let n=check ~mode args in for fault=0 to n do ignore(check ~mode ~fault args);ignore(check ~mode ~fault ~fault_vfs:true args)done)[0;3;5])[["a";"b"];["bad";"a"];["-c";"%s%n%N%F%a%A%Y%y%h%i%b%B%q\\n";"a";"b"];["--format=%A";"a"]];
 let rng=Random.State.make[|0x57a7;0x2026|]and atoms=["a";"b";"bad";"dir";"link";"chr";"-c";"--printf";"--format";"--format=";"--printf=";"--printfjunk";"-L";"";"%s";"\\n";"%A%s%%"]in
 for _=1 to 10000 do let args=List.init(Random.State.int rng 12)(fun _->List.nth atoms(Random.State.int rng(List.length atoms)))in ignore(check ~mutation:(Random.State.int rng 7)~mode:(Random.State.int rng 6)args)done;
 Printf.printf"shell stat: %d primitive/fault/result/mutation/cancellation comparisons passed\n%!" !count
let ()=if not benchmark then
 let fields=[min_int;-513;-512;-511;-1;0;1;511;512;max_int]and times=[neg_infinity;-1e100;-0.5;0.;1700000000.25;1e100;infinity;nan]in
 List.iter(fun size->List.iter(fun mtime->
  let execute original=
   V.next_ino:=10;
   let node=V.mk(V.File{data=V.Mem{b=Bytes.empty;size}})size in node.V.mtime<-mtime;node.V.nlink<-size;
   let output=ref[]in let write text=output:=text::!output;Lwt.return_unit in
   let e=base ~resolve:(fun ~follow:_ _->node)~stdout:write~stderr:write in
   let state=try let p=run_plain original e ["-c";"%s %b %a %A %h %i %Y %y";"edge"]in match Lwt.state p with Lwt.Return n->"return:"^string_of_int n|Lwt.Fail e->"fail:"^error e|Lwt.Sleep->"sleep"with e->"throw:"^error e in
   state,!output in
  incr count;let source=execute Source in if execute Original<>source || execute Frozen<>source then failwith"stat signed/float metadata edge mismatch"
 )times)fields;
 Printf.printf"shell stat: %d comparisons including signed sizes/modes and float timestamps passed\n%!" !count
let ()=if not benchmark then
 let node=V.new_file"x"in node.V.mtime<-0.;
 List.iter(fun original->
  let size=1024*1024 in let text=String.make size 'x'in let length=ref 0 in
  let e=base ~resolve:(fun ~follow:_ _->node)~stdout:(fun text->length:=String.length text;Lwt.return_unit)~stderr:(fun _->assert false)in
  Gc.full_major();let before=Gc.allocated_bytes()and start=Sys.time()in
  if Lwt_main.run(run_plain original e ["--printf";text;"long"])<>0 || !length<>size then failwith"long stat format changed";
  let allocated=Gc.allocated_bytes()-.before in
  Printf.printf"shell stat 1MiB format implementation=%s allocation=%.0f seconds=%.4f\n%!"(match original with Original->"Original"|Frozen->"Frozen"|Source->"Source") allocated(Sys.time()-.start);
  if allocated>float_of_int(640*size)then failwith"stat scanner rebuilt accumulated text or byte lists"
 )[Original;Frozen;Source];
 List.iter(fun original->
  let output=ref""in let e=base ~resolve:(fun ~follow:_ _->node)~stdout:(fun s->output:=s;Lwt.return_unit)~stderr:(fun _->assert false)in
  let args=List.init 150001(fun _->"--ignore")in
  if Lwt_main.run(run_plain original e args)<>0 || !output<>""then failwith"large stat option list changed"
 )[Original;Frozen;Source];
 Printf.printf"shell stat: 1MiB cursor allocation guard and 150001 options passed\n%!"
let lifetime_resolver=ref None
let[@inline never] pending_resources original=
 let node=V.new_file"resource"in node.V.mtime<-0.;lifetime_resolver:=Some node;
 let node_weak=Weak.create 1 and buffer_weak=Weak.create 1 and line_weak=Weak.create 1 in Weak.set node_weak 0(Some node);
 let raw,_=Lwt.task()in
 let e=base ~resolve:(fun ~follow:_ _->Option.get !lifetime_resolver)
  ~stdout:(fun line->Weak.set line_weak 0(Some line);raw)~stderr:(fun _->raw)in
 let e={e with A.buffer=(fun n->let buffer=Buffer.create n in Weak.set buffer_weak 0(Some buffer);buffer)}in
 let promise=run_plain original e ["-c";String.make 10000 'x';"long"]in
 lifetime_resolver:=None;
 O.current:=None;
 node_weak,buffer_weak,line_weak,promise,raw
let ()=if not benchmark then
 let measure original=
  let node,buffer,line,promise,raw=pending_resources original in Gc.full_major();Gc.full_major();
  let retained=Weak.check node 0,Weak.check buffer 0,Weak.check line 0 in
  Lwt.cancel promise;
  retained,Lwt.state raw in
 let a,sa=measure Original and b,sb=measure Frozen and c,sc=measure Source in
 if a<>b || a<>c || sa<>sb || sa<>sc then failwith"pending stat output resource/cancellation lifetime changed";
 if a<>(false,false,false)then failwith"stat retained per-file node/Buffer/output after native invocation";
 Printf.printf"shell stat: pending output node/Buffer/line Weak lifetimes and cancellation passed\n%!"

let ()=if benchmark then begin
 let original=(match Sys.argv.(2)with"native"->Original|"frozen"->Frozen|_->Source)and size=int_of_string Sys.argv.(3)in
 let node=V.new_file"x"in node.V.mtime<-0.;
 let length=ref 0 and text=String.make size 'x'in
 let e=base ~resolve:(fun ~follow:_ _->node)~stdout:(fun text->length:=String.length text;Lwt.return_unit)~stderr:(fun _->assert false)in
 Gc.full_major();let before=Gc.allocated_bytes()and start=Sys.time()in
 let status=Lwt_main.run(run_plain original e ["--printf";text;"long"])in
 Printf.printf"stat benchmark mode=%s input=%d output=%d status=%d allocated=%.0f seconds=%.4f\n%!"Sys.argv.(2)size !length status(Gc.allocated_bytes()-.before)(Sys.time()-.start)
end

let ()=if not benchmark then begin
 let node=V.new_file""in
 List.iter(fun original->
  let written=ref 0 in let e=base ~resolve:(fun ~follow:_ _->node)~stdout:(fun _->incr written;Lwt.return_unit)~stderr:(fun _->assert false)in
  let e={e with A.time=(fun _ _->"time")}in
  let files=List.init 100001(fun _->"file")in
  if Lwt_main.run(run_plain original e ("--printf"::""::files))<>0 || !written<>100001 then failwith"stat file fold truncated or lost synchronous tail safety"
 )[Original;Frozen;Source];
 Printf.printf"shell stat: 100001-file native/Source fold passed\n%!"
end

let ()=if not benchmark then begin
 List.iter(fun value->
  if P.format_decimal value<>string_of_int value ||
     P.format_octal true value<>Printf.sprintf "%04o" value ||
     P.format_octal false value<>Printf.sprintf "%o" value
  then failwith "checked stat raw word formatting changed")
 [min_int;-1;0;1;511;max_int];
 List.iter(fun value->
  if P.format_float value<>Printf.sprintf "%.0f" value
  then failwith "checked stat raw float formatting changed")
 [neg_infinity;-1e100;-0.5;0.;0.5;1700000000.25;1e100;infinity;nan];
 Printf.printf "shell stat: exact checked signed decimal, padded/unpadded octal and raw float formatting passed\n%!"
end
let ()=if not benchmark then begin
 let payload=Sys.opaque_identity "raw" in
 let err=Fault payload and unix=V.Err 2 in
 let observe implementation fault_stage delay =
  let events=ref [] and resolution_count=ref 0 in
  let pending,wake=Lwt.task()in
  let hit stage=
   events:=(stage,Lwt.get scope):: !events;
   if stage=fault_stage && !resolution_count=(if delay then 2 else 1) then
    raise(if stage="size" then unix else err)in
  let node=V.new_file "abc" in
  let ops=base ~resolve:(fun ~follow:_ _->incr resolution_count;hit "resolve";node)
   ~stdout:(fun _->hit "stdout";if delay && !resolution_count=1 then pending else Lwt.return_unit)
   ~stderr:(fun _->hit "stderr";Lwt.return_unit)in
  let ops={ops with A.size=(fun actual->hit "size";V.size actual)}in
  let classify error=if error==err then "raw" else if error==unix then "vfs" else "different" in
  let result=try `Returned(Lwt.with_value scope(Some 7)
   (fun ()->run_plain implementation ops (if delay then ["a";"b"] else ["a"])))
   with error->`Thrown(classify error)in
  let state()=match result with `Thrown error->"throw:"^error
  | `Returned promise->match Lwt.state promise with
    | Lwt.Return n->"return:"^string_of_int n
    | Lwt.Fail error->"reject:"^classify error
    | Lwt.Sleep->"pending"in
  let before=state()in
  if delay then Lwt.with_value scope(Some 9)(fun()->Lwt.wakeup wake());
  let after=state()in O.current:=None;before,after,List.rev !events in
 List.iter(fun stage->List.iter(fun delay->
  let old=observe Original stage delay and frozen=observe Frozen stage delay and source=observe Source stage delay in
  if old<>source || frozen<>source then failwith("stat exception identity or phase changed at "^stage)
 ) [false;true]) ["resolve";"size";"stdout"];
 Printf.printf "shell stat: boxed resolver, VFS field and output exceptions preserve invocation and wakeup phases\n%!"
end

let same_physical slot actual =
 match Weak.get slot 0 with Some value -> actual == value | None -> false
let[@inline never] scoped_stat implementation =
 let node_slot=Weak.create 1 and buffer_slot=Weak.create 1 in
 let node=V.new_file "abc" in
 Weak.set node_slot 0 (Some node);
 let source=ref (Some node) in
 let failure=Fault (Sys.opaque_identity "write") and events=ref [] in
 let observe stage =
  Gc.full_major(); Gc.full_major();
  events:=(stage,Lwt.get scope,Weak.check node_slot 0,Weak.check buffer_slot 0):: !events in
 let raw,waker=Lwt.task() in
 let ops=base ~resolve:(fun ~follow path->
  if not follow || path<>"chosen" then failwith "stat lost follow or path";
  let node=Option.get !source in source:=None;node)
  ~stdout:(fun _->observe "stdout";raw) ~stderr:(fun _->assert false) in
 let ops={ops with A.size=(fun actual->
  if not (same_physical node_slot actual) then failwith "stat copied the resolved node";
  observe "size";V.size actual);
  buffer=(fun size->let buffer=Buffer.create size in Weak.set buffer_slot 0 (Some buffer);buffer);
  add=(fun buffer text->
   if not (same_physical buffer_slot buffer) then failwith "stat replaced the Buffer";
   observe "add";Buffer.add_string buffer text);
  contents=(fun buffer->
   if not (same_physical buffer_slot buffer) then failwith "stat finalized a different Buffer";
   observe "contents";Buffer.contents buffer)} in
 let promise=Lwt.with_value scope (Some 31)
  (fun ()->run_plain implementation ops ["-L";"-c";"%s";"chosen"]) in
 if not (Lwt.is_sleeping promise) then failwith "stat prematurely settled its output";
 O.current:=None;
 observe "pending";
 Lwt.with_value scope (Some 59) (fun ()->Lwt.wakeup_exn waker failure);
 if (match Lwt.state promise with Lwt.Fail error->error!=failure|_->true)
 then failwith "stat replaced the raw output rejection";
 observe "settled";
 List.rev !events
let ()=if not benchmark then begin
 let frozen=scoped_stat Frozen and fresh=scoped_stat Source in
 if frozen<>fresh then begin
  let print label values=List.iter(fun(stage,scope,node,buffer)->Printf.eprintf
   "%s %s scope=%s node=%b buffer=%b\n" label stage
   (Option.fold ~none:"none" ~some:string_of_int scope) node buffer)values in
  print "Frozen" frozen;print "Source" fresh;failwith "stat provider Weak/alias windows changed"
 end;
 Printf.printf "shell stat: physical node and Buffer aliases, boxed output rejection and provider Weak windows passed\n%!"
end

let[@inline never] raw_output_lifetime original args error_output =
 Hashtbl.reset(V.entries V.root);V.install "/a"(V.new_file"abc");
 let io=Shell.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return None)()in
 let raw,waker=Lwt.task()in
 let out={Shell.o=(fun _->if error_output then Lwt.return_unit else raw);e=(fun _->if error_output then raw else Lwt.return_unit)}in
 let weak=Weak.create 1 in Weak.set weak 0(Some out);
 let e=base ~resolve:(fun ~follow path->fst(V.resolve~follow~cwd:"/"path))~stdout:out.o~stderr:out.e in
 let promise=if original then O.run_raw e args out else Shell.command io ("stat"::args)~stdin:(fun()->Lwt.return "")out in
 (* The oracle's primitive table has already selected functions; it does not
    reconstruct or retain the raw output record under observation. *)
 O.current:=Some e;
 weak,promise,raw,waker
let ()=if not benchmark then begin
 List.iter(fun(args,error_output)->List.iter(fun cancel->
  let observe original=
   let weak,promise,raw,waker=raw_output_lifetime original args error_output in
   if not(Lwt.is_sleeping promise)then failwith"raw stat output was not pending";
   Gc.full_major();Gc.full_major();let during=Weak.check weak 0 in
   if cancel then Lwt.cancel promise else Lwt.wakeup waker();
   let state=match Lwt.state promise with Lwt.Return n->"return:"^string_of_int n|Lwt.Fail exn->"fail:"^error exn|Lwt.Sleep->"sleep"in
   Gc.full_major();Gc.full_major();let after=Weak.check weak 0 in
   ignore(Sys.opaque_identity raw);during,after,state in
  let old=observe true and fresh=observe false in
  if old<>fresh then failwith"actual Shell.command stat changed raw output-record retention/cancellation";
  let during,after,_=old in if not during || after then failwith"raw stat output lifetime guard lost its witness"
 )[false;true])[["-c";"%s";"/a";"/a"],false;["-c";"%s";"/a"],false;["bad";"/a"],true];
 Printf.printf"shell stat: actual command/raw-original output-record Weak lifetime, settlement and cancellation passed\n%!"
end
