module Native_vfs=Vfs
module Native_cmd=Cmd
module O=Ocaml_shell_file_reference
module A=Shell_file_adapter
module P=Shell_file
open O
let checked=ref 0
let ensure label value=incr checked;if not value then failwith label
let error_text=function Harness_failure _ as error->raise error|error->Printexc.to_string error
let phase promise=match Lwt.state promise with Lwt.Return value->`Return value|Lwt.Fail error->`Fail(error_text error)|Lwt.Sleep->`Pending
let strings={P.length=O.String.length;sub=O.String.sub;starts=O.starts_with;split=O.String.split_on_char;head=O.List.hd;drop=O.drop;trim=O.String.trim;
 reverse=O.List.rev;basename=O.Filename.basename;any_byte=O.String.exists;code=O.Char.code;first=(fun text->O.String.get text 0)}
let operations io stdout={A.strings;filter=O.List.filter;resolve=(fun path->fst(O.Vfs.resolve~cwd:io.state.State.state_cwd path));
 view=(fun node->match node.kind with Dir _->P.Directory|Builtin _->P.Builtin|Chr _->P.Character|_->P.Generic);read=O.Vfs.read_string;stdout}
let source_effects (raw : 'n A.operations) : 'n P.operations={
 P.primitives=raw.strings;filter=raw.filter;resolve=raw.resolve;inspect=raw.view;read=raw.read;stdout=raw.stdout
}
let generated raw args=P.run(source_effects raw)args
let generated_file raw path=P.file(source_effects raw)path
let capture engine args kind text read output cancel mutation fail_at fault=
 O.events:=[];O.ordinal:=0;O.fail_at:=None;O.error:=fault;O.hook:=(fun _->());O.pending:=[];O.read_mode:=read;
 Hashtbl.clear O.Vfs.nodes;
 let bytes=Bytes.of_string text in let data=Bytes.unsafe_to_string bytes in
 let node={id=1;kind=(match kind with 0->Dir()|1->Builtin"program"|2->Chr"tty"|_->File);data=ref data}in
 List.iter(fun path->Hashtbl.replace O.Vfs.nodes path node)["a";"b";""];
 let io={state={State.state_cwd="/initial"}}in let once=ref false in
 O.hook:=(fun name->if not !once then(match mutation,name with
 |1,"resolve"->once:=true;io.state<-{State.state_cwd="/changed"};node.kind<-File
 |2,"read"->once:=true;node.kind<-Dir();node.data:="#! /bin/new\n"
 |3,"length"->once:=true;if Bytes.length bytes>0 then Bytes.set bytes 0 '\000'
 |4,"sub"->once:=true;if Bytes.length bytes>1 then Bytes.set bytes 1 '\001'
 |5,"starts"->once:=true;if Bytes.length bytes>0 then Bytes.set bytes 0 '#'
 |6,"write"->once:=true;node.data:="later"
 |_ ->()));
 let gate,wake=Lwt.task()in
 let stdout text=emit "write"[text];match output with 0->Lwt.return_unit|1->Lwt.fail(Failure"output reject")|2->raise(Failure"output throw")|_->gate in
 O.fail_at:=fail_at;
 let run()=match engine with
  | `Original->O.run io args{o=stdout}
  | `Frozen->A.run(operations io stdout)args
  | `Generated->generated(operations io stdout)args in
 let observed=Lwt.with_value O.scope(Some"caller")(fun()->try `Promise(run())with Harness_failure _ as error->raise error|error->`Throw(error_text error))in
 let initial=match observed with `Promise promise->phase promise|`Throw text->`Throw text in
 let prior=Stdlib.List.rev !(O.events)in
 (match observed with `Promise promise->if cancel then Lwt.cancel promise|_->());
 Lwt.with_value O.scope(Some"resolver")(fun()->
  let steps=ref 0 in
  while !(O.pending)<>[] || Lwt.is_sleeping gate do
   incr steps;if !steps>20 then raise(Harness_failure"unexpected extra file driver stages");
   (match !(O.pending)with []->()|resume::rest->O.pending:=rest;resume());
   if Lwt.is_sleeping gate then Lwt.wakeup wake()
  done);
 let final=match observed with `Promise promise->phase promise|`Throw text->`Throw text in
 O.fail_at:=None;O.hook:=(fun _->());initial,final,prior,Stdlib.List.rev !(O.events),io.state,!(node.data)
let check args kind text read output cancel mutation fail_at fault=
 let old=capture `Original args kind text read output cancel mutation fail_at fault in
 let frozen=capture `Frozen args kind text read output cancel mutation fail_at fault in
 if old<>frozen then failwith "frozen file adapter differs from independent original";
 let fresh=capture `Generated args kind text read output cancel mutation fail_at fault in
 incr checked;if old<>fresh then (let show(_,_,_,events,_,_)=String.concat"|"(List.map(fun(n,args,scope)->n^":"^String.concat","args^"@"^Option.value scope~default:"none")events)in Printf.eprintf"OLD %s\nNEW %s\n%!"(show old)(show fresh);failwith(Printf.sprintf"file#%d kind%d read%d output%d mutation%d fault%s" !checked kind read output mutation(Option.fold~none:"none"~some:string_of_int fail_at)));old
let ()=
 let samples=["";"x";"text";"\127ELF";"\127ELFrest";"#! /usr/bin/env python\nrest";"#!/bin/sh";"#!";"#! \n";"#!  a  b \t";"\000";"a\009b\013c";"a\014b";String.make 513 'x';String.make 512 'x'^"\001"]in
 List.iter(fun text->for kind=0 to 3 do for read=0 to 3 do for output=0 to 3 do for mutation=0 to 6 do
 ignore(check["a";"-flag";"";"missing";"b"]kind text read output false mutation None(Failure"unused"))
 done done done done)samples;
 for char=0 to 255 do ignore(check["a"]3(String.make 1(Char.chr char))0 0 false 0 None(Failure"unused"))done;
 List.iter(fun text->for mutation=0 to 6 do
 let _,_,_,events,_,_=check["a";"missing"]3 text 3 3 false mutation None(Failure"unused")in
 List.iteri(fun n _->ignore(check["a";"missing"]3 text 3 3 false mutation(Some n)(Vfs.Err 42));ignore(check["a";"missing"]3 text 3 3 false mutation(Some n)(Failure"unknown")))events
 done)["\127ELF";"#! /usr/bin/env python\n";"abc";"\000"];
 for kind=0 to 3 do for read=0 to 3 do for output=0 to 3 do ignore(check["a";"b"]kind"plain"read output true 0 None(Failure"unused"))done done done;
 Printf.printf"PASS: %d file classification/primitive/order/alias/fault/async/cancel comparisons\n%!" !checked
let io()=Shell.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()
let ()=
 let dir=Native_vfs.mk(Native_vfs.Dir(Hashtbl.create 8))0o755 in Native_vfs.add Native_vfs.root"file-fixture"dir;
 let nested=Native_vfs.mk(Native_vfs.Dir(Hashtbl.create 8))0o755 in Native_vfs.add dir"dir"nested;
 let text="#!/bin/sh\n"in let node=Native_vfs.mk(Native_vfs.File{data=Native_vfs.Mem{b=Bytes.of_string text;size=String.length text}})0o644 in Native_vfs.add dir"text"node;
 let output=Buffer.create 64 in let out={Shell.o=(fun text->Buffer.add_string output text;Lwt.return_unit);e=(fun _->raise(Harness_failure"file used stderr"))}in
 let result=Shell.command(io())["file";"-ignored";"/file-fixture/dir";"/file-fixture/text";"/file-fixture/missing"]~stdin:Native_cmd.no_input out in
 ensure"actual file branch classification/final status"(phase result=`Return 0&&Buffer.contents output="/file-fixture/dir: directory\n/file-fixture/text: sh script, ASCII text executable\n/file-fixture/missing: cannot open `/file-fixture/missing' (No such file or directory)\n")
let[@inline never] actual_record original=
 let marker=Bytes.make(1024*1024)'e'in let weak=Weak.create 1 in Weak.set weak 0(Some marker);
 let gate,wake=Lwt.task()in
 let out={Shell.o=(fun _->gate);e=(fun _->if Bytes.length(Sys.opaque_identity marker)=0 then assert false;Lwt.return_unit)}in
 let promise=if original then Ocaml_shell_file_production_reference.run(io())["/file-fixture/dir"]out
 else Shell.command(io())["file";"/file-fixture/dir"]~stdin:Native_cmd.no_input out in
 weak,promise,wake
let ()=
 let old,op,ow=actual_record true and fresh,np,nw=actual_record false in
 Gc.full_major();Gc.full_major();
 ensure"actual file iterator dropped raw unused stderr record"(Weak.check old 0&&Weak.check fresh 0&&Lwt.is_sleeping op&&Lwt.is_sleeping np);
 Lwt.wakeup ow();Lwt.wakeup nw();Gc.full_major();Gc.full_major();
 ensure"file iterator retained output record after completion"(not(Weak.check old 0)&&not(Weak.check fresh 0)&&phase op=`Return 0&&phase np=`Return 0)
let[@inline never] per_file_provider original=
 O.fail_at:=None;O.hook:=(fun _->());O.pending:=[];O.read_mode:=3;Hashtbl.clear O.Vfs.nodes;
 let marker=Bytes.make(1024*1024)'i'in let weak=Weak.create 1 in Weak.set weak 0(Some marker);
 let io={state={State.state_cwd=Bytes.unsafe_to_string marker}}in
 let node={id=9;kind=File;data=ref"plain"}in Hashtbl.replace O.Vfs.nodes"a"node;
 let out={o=(fun _->Lwt.return_unit)}in
 let promise=if original then O.file io"a"out else generated_file(operations io out.o)"a"in
 O.events:=[];weak,promise,!(O.pending)
let ()=
 let old,op,oq=per_file_provider true and fresh,np,nq=per_file_provider false in
 Gc.full_major();Gc.full_major();
 ensure"per-file read continuation retained consumed cwd provider"(not(Weak.check old 0)&&not(Weak.check fresh 0)&&Lwt.is_sleeping op&&Lwt.is_sleeping np);
 List.iter(fun wake->wake())oq;List.iter(fun wake->wake())nq;
 ensure"per-file provider pruning changed output completion"(phase op=`Return()&&phase np=`Return());
 List.iter(fun kind->
  O.fail_at:=None;O.hook:=(fun _->());O.read_mode:=0;Hashtbl.clear O.Vfs.nodes;
  let node={id=11;kind;data=ref"plain"}in Hashtbl.replace O.Vfs.nodes"a"node;
  let io={state={State.state_cwd="/"}}in let gate,wake=Lwt.task()in let stdout _=gate in
  let old=O.file io"a"{o=stdout}and fresh=generated_file(operations io stdout)"a"in
  ensure"per-file raw stdout identity changed"(old==gate&&fresh==gate);Lwt.wakeup wake()
 )[Dir();Builtin"x";Chr"x";File];
 let escaped=try ignore(check["a"]3"plain"0 0 false 0(Some 0)(Harness_failure"guard"));false with Harness_failure"guard"->true in
 ensure"file driver guard was classified as native outcome"escaped
let ()=
 let measure label classify text=
  Gc.full_major();let before=Gc.allocated_bytes()and time=Sys.time()in let result=classify text in
  let bytes=Gc.allocated_bytes()-.before in Printf.printf"File %s: %.0fB,%.6fs\n%!"label bytes(Sys.time()-.time);result,bytes in
 List.iter(fun(size,shebang)->let text=(if shebang then"#!/"else"")^String.make size 'x'in
  let old,ob=measure(Printf.sprintf"raw%d%s"size(if shebang then"shebang"else"plain"))Ocaml_shell_file_production_reference.classify text in
  let fresh,nb=measure(Printf.sprintf"Source%d%s"size(if shebang then"shebang"else"plain"))(P.classify P.native_strings)text in
  ensure"large file classification result changed"(old=fresh);ensure"file classification allocation amplified"(nb<=ob+.8192.)
 )[1024*1024,false;64*1024*1024,false;1024*1024,true];
 let args=List.init 1000000(fun _->"-flag")in let out={Shell.o=(fun _->raise(Harness_failure"filtered flags output"));e=(fun _->raise(Harness_failure"file stderr"))}in
 let old=Ocaml_shell_file_production_reference.run(io())args out
 and fresh=generated{A.strings=P.native_strings;filter=List.filter;resolve=(fun _->raise(Harness_failure"filtered flags resolve"));view=(fun _->assert false);read=(fun _->assert false);stdout=out.o}args in
 ensure"million operand filtering tail safety"(phase old=`Return 0&&phase fresh=`Return 0);
 Printf.printf"PASS: %d file final checks incl actual/raw-output GC,per-file raw promises/provider release,large bytes and1M flags\n%!" !checked

let ()=
 let marker=Native_vfs.Err 123 in
 let path=Bytes.to_string(Bytes.of_string "borrowed file") in
 let node=ref 0 in
 let fixture engine fault =
  let trace=ref [] in
  let pending,wake=Lwt.task() in
  let op label=trace:=(label,Lwt.get O.scope)::!trace;if label=fault then raise marker in
  let operations={
   A.strings=P.native_strings;filter=Stdlib.List.filter;
   resolve=(fun exact->ensure "file resolver copied the operand" (exact==path);op "resolve";node);
   view=(fun exact->ensure "file inspection rebuilt the node" (exact==node);op "inspect";P.Generic);
   read=(fun exact->ensure "file read rebuilt the node" (exact==node);op "read";
    if fault="rejected read" then Lwt.fail marker
    else if fault="pending read" then pending else Lwt.return "ascii");
   stdout=(fun text->op "stdout";if fault="rejected write" then Lwt.fail marker else Lwt.return_unit)
  } in
  let result=try Some(Lwt.with_value O.scope (Some "caller") (fun()->engine operations path))
   with error when error==marker->None in
  let inspect()=match result with
   | None->`Throw
   | Some p->match Lwt.state p with
    | Lwt.Return()->`Done
    | Lwt.Sleep->`Pending
    | Lwt.Fail error when error==marker->`Exact_rejection
    | Lwt.Fail error->raise error in
  let before=inspect() in
  if fault="pending read" then Lwt.with_value O.scope (Some "resolver")(fun()->Lwt.wakeup wake "late");
  before,inspect(),Stdlib.List.rev !trace in
 Stdlib.List.iter(fun fault->
  let expected=fixture A.file fault in
  ensure "file catch escaped the resolver or changed borrowed callback phase"
   (expected=fixture generated_file fault)
 )["resolve";"inspect";"read";"stdout";"rejected read";"pending read";"rejected write";""];
 Printf.printf"PASS: exact Vfs exception boundaries, borrowed path/node and read/output context (%d total)\n%!" !checked
