module Native_vfs = Vfs
module Host_shell = Shell
module Host_condition = Lwt_condition
module S=Kernel_program
module A=Kernel_program
module R=Ocaml_kernel_program_reference
module P=Kernel_process
open R
open Lwt.Infix
let effects={
 A.NativeBindings.find=(fun p cwd env path->R.find_exec {process_state=P.with_cwd p.process_state cwd}env path);
 mode=(fun n->match n.Vfs.kind with File _->Some n.mode|_->None);
 head=Elf.head;input=(fun input->input());make_sink=Fun.id;new_process=(fun parent->new_proc ?parent());pid=R.pid;
 space=(fun p v->assign"space"p(fun state->P.with_space state v));
 reset=(fun p field->match field with S.Program_gspace->assign"gspace"p(fun s->P.with_gspace s None)|S.Program_hvm->assign"hvm"p(fun s->P.with_hvm s None)|S.Program_owned->assign"owned_space"p(fun s->P.with_owned_space s None));
 cwd=(fun p value->assign"cwd"p(fun state->P.with_cwd state value));normalize=(fun cwd path->Vfs.normalize ~cwd path);length=String.length;
 buffer=(fun capacity->{pbuf=Buffer.create capacity;readers=0;writers=0;pgen=0});
 pipe=(fun capacity readers writers pgen->{pbuf=Buffer.create capacity;readers;writers;pgen});
 append=(fun p text->Buffer.add_string p.pbuf text);object_new=(fun fl kind->mkobj ~fl(match kind with S.Program_null->Null|S.Program_pipe_read p->PipeR p|S.Program_pipe_write p->PipeW p));
 install=(fun p obj->ignore(install_fd p obj));fd=(fun p fd->Option.map(fun f->f.obj)(get_fd p fd));open_object=obj_open;
 context=Guest.ctx_new;thread=(fun p tid ctx->new_thread ~tid p ctx);trace=R.get_trace;
 log_spawn=(fun p argv c->Log.info(fun m->m "[%d] shell runs %s as [%d]"(pid p)(String.concat" "argv)(pid c)));
 exec=(fun th path argv env-> !do_execve_ref th path argv env);exit=proc_exit;
 reaped=(fun p->assign"reaped"p(fun state->P.with_reaped state true));remove=R.remove;error_text=R.error_text;
 sink=(fun sink text->sink text);threads=R.threads;spawn=(fun th-> !spawn_thread_ref th);
 contents=(fun p->Buffer.contents p.pbuf);size=(fun p->Buffer.length p.pbuf);clear=(fun p->Buffer.clear p.pbuf);writers=R.writers;readers=R.set_readers;
 status=R.status;put_status=(fun p value->assign"status"p(fun state->P.with_status state(Some value)));notify;wait=(fun()->Lwt_condition.wait changed);
 index=(fun text->String.index_opt text '=');slice=String.sub;
 read_view=(fun object_->match R.read_view object_ with PipeR pipe|Sockpair{rx=pipe}->S.Program_read_pipe pipe|Tty tty->S.Program_read_tty tty|Reg node->S.Program_read_regular node|_->S.Program_read_other);
 buffer_slice=(fun b offset length->R.Buffer.sub b.pbuf offset length);tty_readable=R.Tty.readable;tty_read=R.Tty.read;read_string=R.Vfs.read_string;
 position=R.position;put_position=R.set_position;write=R.obj_write;
 dummy=(fun p context spec->R.make_dummy p context spec.S.program_tid spec.S.program_clear_tid spec.S.program_alive spec.S.program_mask
  (spec.S.program_stack_pointer,spec.S.program_stack_flags,spec.S.program_stack_size)spec.S.program_pending);
 make_io=(fun p spawn read write env->R.Shell.make_io ~spawn:(fun ~cwd ~env argv ~stdin ~out ~err->spawn cwd env argv stdin out err)
  ~read ~write ~cwd:p.process_state.P.proc_cwd ~env ~action:!R.action_hook());
 shell_run=R.Shell.run;log_builtin=(fun p name status->R.Log.info(fun m->m "[%d] builtin %s exited %d"(R.pid p)name status));async=R.async
}
module F=Ocaml_kernel_program_adapter_reference
let frozen_effects={
 F.find=effects.A.NativeBindings.find;
 mode=effects.A.NativeBindings.mode;
 head=effects.A.NativeBindings.head;
 input=effects.A.NativeBindings.input;
 make_sink=effects.A.NativeBindings.make_sink;
 new_process=effects.A.NativeBindings.new_process;
 pid=effects.A.NativeBindings.pid;
 space=effects.A.NativeBindings.space;
 reset=effects.A.NativeBindings.reset;
 cwd=effects.A.NativeBindings.cwd;
 normalize=effects.A.NativeBindings.normalize;
 length=effects.A.NativeBindings.length;
 buffer=effects.A.NativeBindings.buffer;
 pipe=effects.A.NativeBindings.pipe;
 append=effects.A.NativeBindings.append;
 object_new=effects.A.NativeBindings.object_new;
 install=effects.A.NativeBindings.install;
 fd=effects.A.NativeBindings.fd;
 open_object=effects.A.NativeBindings.open_object;
 context=effects.A.NativeBindings.context;
 thread=effects.A.NativeBindings.thread;
 trace=effects.A.NativeBindings.trace;
 log_spawn=effects.A.NativeBindings.log_spawn;
 exec=effects.A.NativeBindings.exec;
 exit=effects.A.NativeBindings.exit;
 reaped=effects.A.NativeBindings.reaped;
 remove=effects.A.NativeBindings.remove;
 error_text=effects.A.NativeBindings.error_text;
 sink=effects.A.NativeBindings.sink;
 threads=effects.A.NativeBindings.threads;
 spawn=effects.A.NativeBindings.spawn;
 contents=effects.A.NativeBindings.contents;
 size=effects.A.NativeBindings.size;
 clear=effects.A.NativeBindings.clear;
 writers=effects.A.NativeBindings.writers;
 readers=effects.A.NativeBindings.readers;
 status=effects.A.NativeBindings.status;
 set_status=effects.A.NativeBindings.put_status;
 notify=effects.A.NativeBindings.notify;
 wait=effects.A.NativeBindings.wait;
 index=effects.A.NativeBindings.index;
 slice=effects.A.NativeBindings.slice;
 read_view=effects.A.NativeBindings.read_view;
 buffer_slice=effects.A.NativeBindings.buffer_slice;
 tty_readable=effects.A.NativeBindings.tty_readable;
 tty_read=effects.A.NativeBindings.tty_read;
 read_string=effects.A.NativeBindings.read_string;
 position=effects.A.NativeBindings.position;
 set_position=effects.A.NativeBindings.put_position;
 write=effects.A.NativeBindings.write;
 dummy=effects.A.NativeBindings.dummy;
 make_io=effects.A.NativeBindings.make_io;
 shell_run=effects.A.NativeBindings.shell_run;
 log_builtin=effects.A.NativeBindings.log_builtin;
 async=effects.A.NativeBindings.async;
}
let frozen_backend=ref false
let perform action=if !frozen_backend then F.perform frozen_effects action else A.perform effects action
let run_program cwd env argv input=if !frozen_backend then F.run_program frozen_effects cwd env argv input else A.run_program_native effects cwd env argv input
let run_builtin p ctx name argv env=if !frozen_backend then F.run_builtin frozen_effects p ctx name argv env else A.run_builtin_native effects p ctx name argv env
let with_frozen f=Fun.protect ~finally:(fun()->frozen_backend:=false)(fun()->frozen_backend:=true;f())

module String=Stdlib.String
module Hashtbl=Stdlib.Hashtbl
let count=ref 0
exception Harness_failure of string
let harness_failures=ref 0
let harness_failure message=incr harness_failures;raise(Harness_failure message)
let err=function Fault->"fault"|Foreign n->"foreign:"^string_of_int n|e->Printexc.to_string e
type config={run:bool;argv:string list;env:(string*string)list;rawenv:string list;node:int;mode:int;head:string;input:int;parentfd:bool;
 hm:delivery;im:delivery;em:delivery;sm:delivery;result:int;status:int option;out:string;stderr:string;threads:bool;trace:bool;log:bool;mutation:int;cancel:int option;external_exit_after:int option;observe_pending_after:int option}
let base={run=false;argv=["prog";"arg"];env=["A","1";"PATH","/bin"];rawenv=["A=1";"bad";"=empty";"K=a=b"];node=1;mode=0o755;head="\127ELF";
 input=2;parentfd=true;hm=Now;im=Now;em=Now;sm=Now;result=0;status=Some 0;out="stdout";stderr="stderr";threads=true;trace=false;log=true;mutation=0;cancel=None;external_exit_after=Some 2;observe_pending_after=None}
let capture ?failure ?(error=Fault)c original=
 R.fault_at:=None;R.fault:=error;R.hook:=(fun _->());R.events:=[];R.index:=0;R.fresh:=100;R.children:=[];R.pipes:=[];R.Buffer.all:=[];R.pending:=[];R.spawned:=0;
 Hashtbl.clear R.procs;R.trace:=c.trace;R.log_enabled:=c.log;Elf.text:=c.head;R.head_mode:=c.hm;R.input_mode:=c.im;R.exec_mode:=c.em;R.sink_mode:=c.sm;
 R.input_text:=(if c.input=1 then ""else "input\000bytes");R.exec_result:=c.result;R.exit_status:=c.status;R.initial_out:=c.out;R.initial_err:=c.stderr;R.has_threads:=c.threads;
 R.found:=(if c.node=0 then None else Some({Vfs.id=77;kind=(if c.node=1 then Vfs.File()else Vfs.Other);mode=c.mode;contents="regular contents"},"/full/prog"));
 let parent={process_state=P.initial 7 None(Hashtbl.create 8)()}in
 parent.process_state<-{parent.process_state with P.proc_cwd="/parent";proc_space=91;proc_gspace=Some 92;proc_hvm=Some 93;proc_owned_space=Some((94,95),96);proc_pgid=97};
 let inherited={oid=80;k=Null;fl=0;refs=3;pos=13}in if c.parentfd then Hashtbl.replace parent.process_state.P.proc_fds 0{obj=inherited};
 Hashtbl.replace R.procs 7 parent;
 let close_children()=List.iter(fun p->p.process_state<-P.with_status p.process_state(Some 0))!(R.children);List.iter(fun pp->pp.writers<-0)!(R.pipes)in
 let once=ref false in
 R.hook:=(fun name->match c.mutation,name with
 |1,"context.new"->List.iter(fun p->p.process_state<-{p.process_state with P.proc_pid=99})!(R.children)
 |2,("sink.out"|"sink.err")->close_children()
 |3,"notify" when not !once->once:=true;List.iter(fun pp->Stdlib.Buffer.add_string pp.pbuf.data"+late")!(R.pipes)
 |4,"wait"->close_children()
 |6,"process.reaped"->List.iter(fun p->p.process_state<-{p.process_state with P.proc_pid=99})!(R.children)
 |7,"process.exit"->List.iter(fun p->p.process_state<-P.with_cwd p.process_state"/exit")!(R.children)
 |8,"log.info"->R.log_enabled:=false
 |9,"descriptor"->Hashtbl.remove parent.process_state.P.proc_fds 0
 |10,"object.open"->Hashtbl.replace parent.process_state.P.proc_fds 0{obj={inherited with oid=81}}
 |11,"input"->parent.process_state<-{parent.process_state with P.proc_pid=123;proc_cwd="/mutated";proc_space=199}
 |12,"exec"->R.has_threads:=false
 |13,"process.threads"->close_children()
 |14,"buffer.contents" when not !once->once:=true;List.iter(fun b->Stdlib.Buffer.add_string b.R.Buffer.data"+contents")!(R.Buffer.all)
 |15,"buffer.size"->List.iter(fun pp->pp.writers<-0)!(R.pipes)
 |16,"process.status" when not !once->once:=true;List.iter(fun p->p.process_state<-P.with_status p.process_state(Some 9))!(R.children)
 |17,"text.slice"->parent.process_state<-P.with_cwd parent.process_state"/slice"
 |18,"notify"->if !R.spawned<5000 then(List.iter(fun pp->if pp.pbuf.id=104 then Stdlib.Buffer.add_string pp.pbuf.data"+")!(R.pipes);incr R.spawned)
 |_->());
 R.fault_at:=failure;R.events:=[];R.index:=0;
 let marker name texts=R.events:=(name,[],texts,Lwt.get R.scope)::!(R.events)in
 let old_async= !(Lwt.async_exception_hook)in Lwt.async_exception_hook:=(fun e->marker"driver.async"[err e]);
 let stages=ref[]and observed_pending=ref false and external_exit_sent=ref false in
 let planned_advances=100+max(Option.value ~default:0 c.external_exit_after)(Option.value ~default:0 c.observe_pending_after)in
 let drive promise normalize=
  let rec go advances cancelled=
   let state=match Lwt.state promise with Lwt.Sleep->`Sleep|Lwt.Fail e->`Fail(err e)|Lwt.Return value->`Return(normalize value)in
   stages:=state::!stages;
   match state with `Fail _|`Return _->()|`Sleep->
    if c.observe_pending_after=Some advances then(observed_pending:=true;marker"driver.observe_pending"[])
    else if advances>planned_advances then harness_failure(Printf.sprintf"program did not converge: original=%b run=%b mutation=%d status=%s"original c.run c.mutation(match c.status with None->"none"|Some n->string_of_int n))else
    if c.cancel=Some advances&&not cancelled then(Lwt.with_value R.scope(Some 999)(fun()->marker"driver.cancel"[];Lwt.cancel promise);go advances true)
    else match !(R.pending)with []->harness_failure"program pending without fake resolver"|(label,wake)::rest->R.pending:=rest;
     Lwt.with_value R.scope(Some 999)(fun()->marker"driver.wake"[label];
      (* A fake guest exits independently of the adapter being compared. This
         is a script event, not a driver timeout or a production limit. *)
      (match c.external_exit_after with Some after when label="wait"&&advances>=after&&not !external_exit_sent->
       external_exit_sent:=true;marker"driver.child_exit"[];
       List.iter(fun child->if Hashtbl.fold(fun _ fd found->found||(match fd.obj.k with PipeW _->true|_->false))child.process_state.P.proc_fds false then begin
        if child.process_state.P.proc_status=None then child.process_state<-P.with_status child.process_state(Some 0);
        Hashtbl.iter(fun _ fd->match fd.obj.k with PipeW pipe->pipe.writers<-0|_->())child.process_state.P.proc_fds
       end)!(R.children)
       |_->());
      if c.mutation=5 then close_children();wake());go(advances+1)cancelled in go 0 false in
 let result=try Lwt.with_value R.scope(Some 700)(fun()->if c.run then
  let promise=if original then R.run_program ~cwd:"/cwd" ~env:c.rawenv c.argv else run_program "/cwd" c.rawenv c.argv(fun()->Lwt.return"")in
  drive promise(fun(code,out,stderr)->`Run(code,out,stderr))
 else let input=if c.input=0 then None else Some R.input in
  let promise=if original then R.spawn_program parent ~cwd:"/cwd" ~env:c.env c.argv ~stdin:input ~out:(R.sink"out") ~err:(R.sink"err")
   else perform(S.spawn_program parent "/cwd" c.env c.argv input(R.sink"out")(R.sink"err"))in
  drive promise(fun value->`Spawn value));(if !observed_pending then `Observed_pending else `Promise)
 with Harness_failure _ as e->Lwt.async_exception_hook:=old_async;raise e|e->`Thrown(err e)in
 Lwt.async_exception_hook:=old_async;
 let obj o=o.oid,(match o.k with Null->`Null|PipeR pp->`Read(R.pipe_id pp)|PipeW pp->`Write(R.pipe_id pp)|Sockpair{rx=pp}->`Pair(R.pipe_id pp)|Tty tty->`Tty(tty.id,tty.ready,tty.text)|Reg node->`Reg(node.Vfs.id,node.contents)),o.fl,o.refs,o.pos in
 let ps p=let s=p.process_state in
  let fds=Hashtbl.fold(fun fd f xs->(fd,obj f.obj)::xs)s.P.proc_fds[]|>List.sort compare in
  s.proc_pid,s.proc_ppid,s.proc_cwd,s.proc_space,s.proc_gspace,s.proc_hvm,s.proc_owned_space,s.proc_status,s.proc_reaped,s.proc_pgid,
  List.map(fun t->t.tid,t.ctx)s.proc_threads,fds in
 let procs=Hashtbl.fold(fun id p xs->(id,ps p)::xs)R.procs[]|>List.sort compare in
 let children=List.map ps !(R.children)in
 let pipes=List.map(fun pp->R.pipe_id pp,pp.readers,pp.writers,pp.pgen)!(R.pipes)|>List.sort compare in
 let buffers=List.map(fun b->b.R.Buffer.id,Stdlib.Buffer.contents b.data)!(R.Buffer.all)|>List.sort compare in
 (result,List.rev !stages),List.rev !(R.events),(ps parent,obj inherited,procs,children,pipes,buffers,!(R.spawned),!(R.fresh),!(R.index))
let check ?failure ?error c=
 let expected=capture ?failure ?error c true in let actual=capture ?failure ?error c false in
 let frozen=with_frozen(fun()->capture ?failure ?error c false)in
 if frozen<>actual then failwith "generated executor differs from frozen adapter";incr count;
 if expected<>actual then begin
  Printf.eprintf"Program mismatch #%d run=%b mutation=%d result=%d failure=%s\n" !count c.run c.mutation c.result(match failure with None->"none"|Some n->string_of_int n);
  let dump((result,stages),events,_)=Printf.eprintf"%s stages=%s\n"(match result with `Promise->"promise"|`Observed_pending->"observed-pending"|`Thrown e->"thrown:"^e)(String.concat","(List.map(function `Sleep->"sleep"|`Fail e->"fail:"^e|`Return(`Spawn None)->"none"|`Return(`Spawn(Some n))->"some:"^string_of_int n|`Return(`Run(n,o,e))->Printf.sprintf"run:%d:%S:%S"n o e)stages));
   List.iter(fun(name,ints,texts,scope)->Printf.eprintf" %s [%s] [%s] scope=%s\n"name(String.concat","(List.map string_of_int ints))(String.concat","texts)(match scope with None->"none"|Some n->string_of_int n))events in
  dump expected;dump actual;failwith"program policy differs"end;expected
let ()=ignore(check base);ignore(check{base with run=true})
let contract label condition=incr count;if not condition then failwith("program contract: "^label)
let named name events=List.filter(fun(n,_,_,_)->n=name)events
let contracts()=
 let((_,stages),events,_)=check base in
 contract"native parallel start reads exit then drains stderr before stdout"(stages=[`Return(`Spawn(Some 0))]&&List.map(fun(_,ints,_,_)->ints)(named"buffer.contents"events)=[[104];[103]]);
 let((_,stages),events,_)=check{base with hm=Later;cancel=Some 0}in
 contract"ELF probe catch swallows cancellation before child creation"(stages=[`Sleep;`Return(`Spawn None)]&&named"process.new"events=[]&&named"head.cancel"events<>[]);
 let((_,stages),events,_)=check{base with im=Later;cancel=Some 0}in
 contract"pending input cancellation propagates before child creation"(stages=[`Sleep;`Fail(err Lwt.Canceled)]&&named"input.cancel"events<>[]&&named"process.new"events=[]&&named"head.cancel"events=[]);
 let((_,stages),events,_)=check{base with em=Later;cancel=Some 0}in
 contract"cancelled exec has not entered drain finalizer"(List.hd stages=`Sleep&&named"process.new"events<>[]&&named"process.exit"events=[]&&named"process.reaped"events=[]);
 let((_,stages),events,_)=check{base with status=None;out="";stderr="";cancel=Some 0}in
 contract"cancelled joined wait kills and reaps child exactly once"(List.hd stages=`Sleep&&List.map(fun(_,v,_,_)->v)(named"process.exit"events)=[[9]]&&List.length(named"process.reaped"events)=1&&List.length(named"pipe.readers"events)=2);
 let(_,events,_)=check{base with input=0;parentfd=true}in
 contract"inherited stdin opens before installing child descriptors"(named"object.open"events<>[]&&named"input"events=[]&&not(List.exists(fun(_,v,_,_)->v=[0;101])(named"object.new"events)));
 let((_,stages),events,_)=check{base with result=(-9)}in
 contract"exec failure reaps then writes one diagnostic and returns126"(stages=[`Return(`Spawn(Some 126))]&&named"process.spawn"events=[]&&List.length(named"error.text"events)=1&&List.length(named"sink.err"events)=1);
 let(_,events,_)=check{base with trace=true;log=false}in
 contract"disabled log leaves lazy identifiers unread"(List.length(named"process.pid"events)=2&&named"log.info"events<>[]&&named"log.text"events=[]);
 let primitive_number events wanted=
  let rec find i=function []->failwith("missing "^wanted)|(name,_,_,_)::rest->
   if name=wanted then i else find(if String.starts_with ~prefix:"driver."name then i else i+1)rest in find 0 events in
 let(_,events,_)=check base in let failure=primitive_number events "process.new"in
 let((result,stages),_,_)=check ~failure base in
 contract"post-probe fault throws synchronously with resolved probe"(result=`Thrown"fault"&&stages=[]);
 let delayed={base with hm=Later}in let(_,events,_)=check delayed in let failure=primitive_number events "process.new"in
 let((result,stages),_,_)=check ~failure delayed in
 contract"post-probe fault rejects after pending probe"(result=`Promise&&stages=[`Sleep;`Fail"fault"]);
 let((_,stages),events,_)=check{base with em=Later;status=None;mutation=5}in
 contract"delayed exec is pending and resumed callbacks keep caller scope"(List.hd stages=`Sleep&&List.for_all(fun(n,_,_,scope)->String.starts_with ~prefix:"driver."n||scope=Some 700)events)
let ()=
 contracts();
 let cases=ref[]in let add c=cases:=c::!cases in
 List.iter(fun run->List.iter(fun hm->List.iter(fun im->List.iter(fun em->List.iter(fun sm->List.iter(fun result->List.iter(fun status->
  add{base with run;hm;im;em;sm;result;status;mutation=(if status=None then 5 else 0)}
 )[None;Some 0;Some 0x2300;Some 9])[-9;0;min_int;max_int])[Now;Failed;Thrown;Later])[Now;Failed;Thrown;Later])[Now;Failed;Thrown;Later])[Now;Failed;Thrown;Later])[false;true];
 List.iter(fun run->List.iter(fun node->List.iter(fun mode->List.iter(fun head->List.iter(fun argv->List.iter(fun input->List.iter(fun parentfd->
  add{base with run;node;mode;head;argv;input;parentfd}
 )[false;true])[0;1;2])[[];["p";"x"]])["";"#!";"\127ELF";"\127ELFx";"\000ELF"])[0;1;73;0o755;min_int;max_int])[0;1;2])[false;true];
 List.iter(fun run->List.iter(fun mutation->List.iter(fun trace->List.iter(fun log->List.iter(fun result->List.iter(fun status->List.iter(fun cancel->
  add{base with run;mutation;trace;log;result;status;cancel;hm=Later;em=Later;sm=Later}
 )[None;Some 0;Some 1;Some 2])[Some 0;Some 9])[-9;0])[false;true])[false;true])(List.init 18 Fun.id))[false;true];
 List.iter(fun status->add{base with status=Some status};add{base with run=true;status=Some status})[min_int;max_int;-1;0x7f;0x80;0x100;0xff00;0x100000000];
 List.iter(fun rawenv->add{base with run=true;rawenv})[[];[""];["="];["=="];["a=b=c";"a=";"a";"=b"];["PATH=";"PATH=/bin";"X=\000\255"]];
 List.iter(fun c->ignore(check c))(List.rev !cases);
 let targeted=List.filteri(fun i _->i mod 701=0)(List.rev !cases)@
  List.concat_map(fun c->List.init 18(fun mutation->{c with mutation}))[base;{base with run=true};{base with result=(-9)};{base with run=true;result=(-9)};
   {base with hm=Later;im=Later;em=Later;sm=Later};{base with status=None;mutation=5};{base with status=None;mutation=0;external_exit_after=Some 120};
   {base with status=None;out="";stderr="";cancel=Some 0};{base with run=true;em=Later;cancel=Some 0};{base with trace=true}]in
 List.iter(fun c->let(_,events,_)=check c in
  List.iteri(fun failure _->List.iter(fun error->ignore(check ~failure ~error c))[Fault;Foreign 17;Failure"primitive fault"])
   (List.filter(fun(n,_,_,_)->not(String.starts_with ~prefix:"driver."n))events))targeted;
 Printf.printf"PASS: %d program launch comparisons match frozen OCaml: ELF/catch eligibility, inherited/explicit stdin, setup and drain order, live cleanup fields, bind/map phases, partial output, failed/thrown/pending primitives, cancellation and saved scopes.\n" !count

let ()=
 let(_,events,_)=check{base with mutation=18}in
 contract"drain continues beyond fixed fuel"(List.length(named"sink.err"events)=5000);
 let env=List.init 100000(fun i->string_of_int i,"=value")in
 contract"100k environment bindings preserve reverse map order"(S.environment_pairs env=List.rev_map(fun(k,v)->k^"="^v)env);
 let entries=List.init 20000(fun i->if i mod 7=0 then "bad"else "K=value=tail")in
 R.fault_at:=None;R.hook:=(fun _->());R.events:=[];R.index:=0;
 let reference=Lwt.with_value R.scope(Some 700)(fun()->List.filter_map(fun text->match R.String.index_opt text '='with None->None|Some i->Some(R.String.sub text 0 i,R.String.sub text(i+1)(R.String.length text-i-1)))entries)in
 let events=List.rev !(R.events)in R.events:=[];R.index:=0;
 let actual=Lwt.with_value R.scope(Some 700)(fun()->perform(S.Program_env(entries,[],fun env->S.Program_done env)))in
 contract"20k environment entries preserve native slice ordering without a cap"(Lwt.state actual=Lwt.Return reference&&events=List.rev !(R.events));
 Printf.printf"PASS: %d total program launch comparisons, including 5000 drain iterations, 100k environment bindings and 20k ordered environment parse steps.\n" !count

type builtin={operation:[`Read|`Write|`Script];kind:int;text:string;writers:int;ready:bool;position:int;maximum:int;data:string;counts:int list;
 readmode:delivery;writemode:delivery;shellmode:delivery;code:int;spawn:bool;argv:string list;envs:string list;fd:int;trace:bool;log:bool;mutation:int;cancel:int option}
let builtin_base={operation=`Read;kind=2;text="abcdef";writers=0;ready=true;position=0;maximum=3;data="abcdef";counts=[];
 readmode=Now;writemode=Now;shellmode=Now;code=0;spawn=false;argv=["old-name";"arg"];envs=["A=1";"bad";"=empty";"K=a=b"];fd=0;trace=false;log=true;mutation=0;cancel=None}
let capture_builtin ?failure ?(error=Fault)c original=
 R.fault_at:=None;R.fault:=error;R.hook:=(fun _->());R.events:=[];R.index:=0;R.fresh:=100;R.children:=[];R.pipes:=[];R.Buffer.all:=[];R.pending:=[];R.spawned:=0;
 R.dummies:=[];R.detached:=[];R.Shell.last_io:=None;R.writes:=[];R.found:=None;R.write_counts:=c.counts;R.read_mode:=c.readmode;R.write_mode:=c.writemode;
 Hashtbl.clear R.procs;R.trace:=c.trace;R.log_enabled:=c.log;
 let p={process_state=P.initial 7 None(Hashtbl.create 8)()}in p.process_state<-P.with_cwd p.process_state"/builtin";
 let buffer=R.Buffer.create 16 in Stdlib.Buffer.add_string buffer.data c.text;
 let pipe={pbuf=buffer;readers=1;writers=c.writers;pgen=17}in ignore(R.register_pipe pipe);
 let tty={R.Tty.id=40;ready=c.ready;text=c.text}in
 let node={R.Vfs.id=41;kind=R.Vfs.File();mode=0o755;contents=c.text}in
 let object_={oid=80;k=(match c.kind with 2->PipeR pipe|3->Sockpair{rx=pipe}|4->Tty tty|5->Reg node|_->Null);fl=0;refs=1;pos=c.position}in
 let replacement={oid=81;k=Null;fl=0;refs=1;pos=0}in
 if c.kind<>0 then Hashtbl.replace p.process_state.P.proc_fds c.fd{obj=object_};
 let once=ref false and sized=ref 0 in
 R.hook:=(fun name->match c.mutation,name with
 |1,"wait"->object_.k<-Reg node
 |2,"wait"->object_.k<-Tty tty;tty.ready<-true
 |3,"wait"->Hashtbl.replace p.process_state.P.proc_fds c.fd{obj=replacement}
 |4,"object.view" when not !once->once:=true;object_.k<-Reg node
 |5,"buffer.size"->incr sized;if !sized=2 then Stdlib.Buffer.add_string buffer.data"+size"
 |6,"buffer.slice" when not !once->once:=true;Stdlib.Buffer.add_string buffer.data"+slice"
 |7,"object.position"->object_.pos<-object_.pos+1
 |8,"text.length"->object_.pos<-object_.pos+1
 |9,"read_string"->object_.k<-Null;object_.pos<-2
 |10,"object.write"->Hashtbl.replace p.process_state.P.proc_fds c.fd{obj=replacement}
 |11,"notify"->p.process_state<-P.with_cwd p.process_state"/notify"
 |12,"dummy"->p.process_state<-P.with_cwd p.process_state"/dummy"
 |13,"text.index"->p.process_state<-P.with_cwd p.process_state"/env"
 |14,"shell.io"->R.trace:=true
 |15,"log.info"->p.process_state<-{p.process_state with P.proc_pid=99}
 |16,"object.position_set"->object_.pos<-777;object_.k<-Null
 |17,"async"->p.process_state<-P.with_cwd p.process_state"/async"
 |_->());
 R.Shell.body:=(fun io _->match c.operation with
 (* Isolated callback cases park the fake Shell primitive. The selected IO
    promise is driven to completion; Script cases drive the detached body. *)
 |`Read|`Write->fst(Lwt.wait())
 |`Script->R.deliver c.shellmode "shell"() >>=fun()->
  (if c.spawn then io.R.Shell.spawn ~cwd:"/callback" ~env:["CALLBACK","1"] ["missing"] ~stdin:None ~out:(R.sink"out") ~err:(R.sink"err") >|=fun result->R.emit"shell.got_spawn"[Option.value ~default:127 result][] else Lwt.return_unit) >>=fun()->
  io.R.Shell.read c.fd c.maximum >>=fun text->R.emit"shell.got_read"[][text];
  io.R.Shell.write c.fd c.data >|=fun()->c.code);
 R.events:=[];R.index:=0;R.fault_at:=failure;
 let marker name texts=R.events:=(name,[],texts,Lwt.get R.scope)::!(R.events)in
 let old_async= !(Lwt.async_exception_hook)in Lwt.async_exception_hook:=(fun error->marker"driver.async"[err error]);
 let stages=ref[]in
 let drive promise normalize=
  let rec go advances cancelled=
   let state=match Lwt.state promise with Lwt.Sleep->`Sleep|Lwt.Fail e->`Fail(err e)|Lwt.Return value->`Return(normalize value)in stages:=state::!stages;
   match state with `Return _|`Fail _->()|`Sleep->if advances>100 then harness_failure"builtin fake wait did not converge"else
    if c.cancel=Some advances&&not cancelled then(Lwt.with_value R.scope(Some 999)(fun()->marker"driver.cancel"[];Lwt.cancel promise);go advances true)
    else match !(R.pending)with []->harness_failure"builtin pending without resolver"|(label,wake)::rest->R.pending:=rest;
     Lwt.with_value R.scope(Some 999)(fun()->marker"driver.wake"[label];
      if label="wait"then(begin if Stdlib.Buffer.length buffer.data=0 then Stdlib.Buffer.add_string buffer.data"wake";pipe.writers<-0;tty.ready<-true;if tty.text=""then tty.text<-"wake"end);
      wake());go(advances+1)cancelled in go 0 false in
 let require_io()=match !(R.Shell.last_io)with Some io->io|None->harness_failure"builtin started without observable IO"in
 let setup=try Lwt.with_value R.scope(Some 700)(fun()->if original then R.run_builtin p "builtin" c.argv c.envs else run_builtin p 0 "builtin" c.argv c.envs);`Started with Harness_failure _ as e->Lwt.async_exception_hook:=old_async;raise e|e->`Thrown(err e)in
 let result=if setup<>`Started then `No_callback else try Lwt.with_value R.scope(Some 700)(fun()->match c.operation with
  |`Read->let io=require_io()in drive(io.R.Shell.read c.fd c.maximum)(fun text->`Text text)
  |`Write->let io=require_io()in drive(io.R.Shell.write c.fd c.data)(fun()->`Unit)
  |`Script->(match !(R.detached)with []->harness_failure"builtin async start produced no observable promise"|promise::_->drive promise(fun()->`Unit)));`Promise with Harness_failure _ as e->Lwt.async_exception_hook:=old_async;raise e|e->`Thrown(err e)in
 let detached=List.map(fun promise->match Lwt.state promise with Lwt.Sleep->`Sleep|Lwt.Return()->`Return|Lwt.Fail e->`Fail(err e))!(R.detached)in
 Lwt.async_exception_hook:=old_async;
 let kind=function Null->`Null|PipeR pp->`Read(R.pipe_id pp)|PipeW pp->`Write(R.pipe_id pp)|Sockpair{rx=pp}->`Pair(R.pipe_id pp)|Tty tty->`Tty(tty.id,tty.ready,tty.text)|Reg n->`Reg(n.Vfs.id,n.contents)in
 let obj o=o.oid,kind o.k,o.pos,o.refs,o.fl in
 let fds=Hashtbl.fold(fun fd f xs->(fd,obj f.obj)::xs)p.process_state.P.proc_fds[]|>List.sort compare in
 let dummies=List.map(fun t->t.tid,t.ctx,t.clear_tid,t.alive,t.sigmask,t.altstack,t.pending,Option.is_some t.interrupt)!(R.dummies)in
 let io=Option.map(fun io->io.R.Shell.cwd,io.R.Shell.env)!(R.Shell.last_io)in
 (setup,result,List.rev !stages),List.rev !(R.events),(p.process_state.P.proc_pid,p.process_state.P.proc_cwd,p.process_state.P.proc_status,fds,obj object_,obj replacement,
  Stdlib.Buffer.contents buffer.data,pipe.readers,pipe.writers,pipe.pgen,tty.ready,tty.text,dummies,io,detached,!(R.writes),!(R.write_counts),!(R.index))
let check_builtin ?failure ?error c=
 let expected=capture_builtin ?failure ?error c true in let actual=capture_builtin ?failure ?error c false in
 let frozen=with_frozen(fun()->capture_builtin ?failure ?error c false)in
 if frozen<>actual then failwith "generated builtin executor differs from frozen adapter";incr count;
 if expected<>actual then begin
  Printf.eprintf"Builtin mismatch #%d op=%s kind=%d pos=%d max=%d mutation=%d failure=%s\n" !count(match c.operation with `Read->"read"|`Write->"write"|_->"script")c.kind c.position c.maximum c.mutation(match failure with None->"none"|Some n->string_of_int n);
  let dump((setup,result,stages),events,_)=Printf.eprintf"setup=%s result=%s stages=%s\n"(match setup with `Started->"started"|`Thrown e->"thrown:"^e)(match result with `No_callback->"none"|`Promise->"promise"|`Thrown e->"thrown:"^e)
   (String.concat","(List.map(function `Sleep->"sleep"|`Fail e->"fail:"^e|`Return `Unit->"unit"|`Return(`Text text)->Printf.sprintf"text:%S"text)stages));
   List.iter(fun(name,ints,texts,scope)->Printf.eprintf" %s [%s] [%s] scope=%s\n"name(String.concat","(List.map string_of_int ints))(String.concat","texts)(match scope with None->"none"|Some n->string_of_int n))events in
  dump expected;dump actual;failwith"builtin policy differs"end;expected
let ()=ignore(check_builtin builtin_base);ignore(check_builtin{builtin_base with kind=5});ignore(check_builtin{builtin_base with operation=`Write;counts=[2;2;2]});ignore(check_builtin{builtin_base with operation=`Script});
 ()
let builtin_contracts()=
 let b=builtin_base in
 let((setup,result,stages),events,_)=check_builtin{b with kind=5;maximum=(-1)}in
 contract"regular read mapping catches even immediate slice faults"(setup=`Started&&result=`Promise&&List.exists(function `Fail _->true|_->false)stages&&named"read_string"events<>[]);
 let((_,result,stages),_,_)=check_builtin{b with maximum=(-1)}in
 contract"pipe slice faults still throw before returning a promise"((match result with `Thrown _->true|_->false)&&stages=[]);
 let primitive_number events wanted=
  let rec find index=function []->failwith("missing "^wanted)|(name,_,_,_)::rest->if name=wanted then index else
   find(if String.starts_with ~prefix:"driver."name then index else index+1)rest in find 0 events in
 let(_,events,_)=check_builtin{b with kind=5}in let failure=primitive_number events"object.position"in
 let((_,result,stages),_,_)=check_builtin ~failure{b with kind=5}in
 contract"regular file map turns synchronous continuation fault into failed promise"(result=`Promise&&stages=[`Fail"fault"]);
 let delayed={b with kind=5;readmode=Later}in let(_,events,_)=check_builtin delayed in let failure=primitive_number events"object.position"in
 let((_,result,stages),events,_)=check_builtin ~failure delayed in
 contract"regular file mapping after pending read keeps scope and rejection phase"(result=`Promise&&stages=[`Sleep;`Fail"fault"]&&List.for_all(fun(name,_,_,scope)->String.starts_with ~prefix:"driver."name||scope=Some 700)events);
 let((_,result,stages),_,_)=check_builtin{b with operation=`Write;counts=[7]}in
 contract"invalid partial write count throws synchronously after immediate write"((match result with `Thrown _->true|_->false)&&stages=[]);
 let((_,result,stages),_,_)=check_builtin{b with operation=`Write;counts=[7];writemode=Later}in
 contract"invalid partial write count rejects after pending write"(result=`Promise&&List.hd stages=`Sleep&&List.exists(function `Fail _->true|_->false)stages);
 let((_,_,stages),events,_)=check_builtin{b with text="";writers=1;mutation=3}in
 contract"wait rereads captured object rather than replacement descriptor"(List.hd stages=`Sleep&&List.rev stages|>function `Return(`Text"wak")::_->List.length(named"descriptor"events)=1|_->false);
 let((_,_,stages),events,_)=check_builtin{b with kind=4;ready=false}in
 contract"tty wait remains pending then rereads readiness"(List.hd stages=`Sleep&&List.length(named"tty.readable"events)=2&&List.length(named"tty.read"events)=1);
 let((_,_,stages),events,_)=check_builtin{b with operation=`Script;argv=[]}in
 contract"empty argv tl failure is inside detached shell catch"(stages=[`Return `Unit]&&named"shell.run"events=[]&&List.map(fun(_,ints,_,_)->ints)(named"process.exit"events)=[[512]]);
 let((_,_,stages),events,_)=check_builtin{b with operation=`Script;kind=5;readmode=Later;cancel=Some 0}in
 contract"detached catch swallows cancelled read and exits2"(List.hd stages=`Sleep&&List.rev stages=[`Return `Unit;`Sleep]&&List.map(fun(_,v,_,_)->v)(named"process.exit"events)=[[512]]);
 let(_,events,_)=check_builtin{b with operation=`Script;trace=true;log=false}in
 contract"disabled builtin log preserves lazy process identifier"(named"log.info"events<>[]&&named"process.pid"events=[])
let ()=
 builtin_contracts();let b=builtin_base in let cases=ref[]in let add c=cases:=c::!cases in
 List.iter(fun operation->List.iter(fun kind->List.iter(fun readmode->List.iter(fun position->List.iter(fun maximum->List.iter(fun text->List.iter(fun writers->List.iter(fun ready->
  add{b with operation;kind;readmode;position;maximum;text;writers;ready}
 )[false;true])[0;1])["";"abcdef";"\000\255ab"])[min_int;-1;0;1;3;6;7;max_int])[min_int;-1;0;2;6;max_int])[Now;Failed;Thrown;Later]) [0;1;2;3;4;5])[`Read;`Script];
 List.iter(fun operation->List.iter(fun kind->List.iter(fun counts->List.iter(fun data->List.iter(fun writemode->List.iter(fun cancel->
  add{b with operation;kind;counts;data;writemode;cancel}
 )[None;Some 0;Some 1])[Now;Failed;Thrown;Later])["";"abcdef";"\000\255ab"])[[];[-1];[0];[1];[2;1];[5];[6];[7];[min_int];[max_int]])[0;1;2;3;4;5])[`Write;`Script];
 List.iter(fun operation->List.iter(fun kind->List.iter(fun mutation->List.iter(fun readmode->List.iter(fun writemode->List.iter(fun trace->List.iter(fun log->
  add{b with operation;kind;mutation;readmode;writemode;trace;log;ready=false;text="";writers=1;counts=[1;0]}
 )[false;true])[false;true])[Now;Later])[Now;Later])(List.init 18 Fun.id))[0;1;2;3;4;5])[`Read;`Write;`Script];
 List.iter(fun shellmode->List.iter(fun argv->List.iter(fun code->List.iter(fun cancel->
  add{b with operation=`Script;shellmode;argv;code;cancel;trace=true}
 )[None;Some 0;Some 1])[min_int;max_int;-1;0;255;256])[[];["old"];["old";"arg"]])[Now;Failed;Thrown;Later];
 List.iter(fun fd->add{b with fd;operation=`Read};add{b with fd;operation=`Write};add{b with fd;kind=0})[min_int;max_int;-1;0;99];
 List.iter(fun shellmode->List.iter(fun mutation->add{b with operation=`Script;spawn=true;shellmode;mutation})[0;12;13;15;17])[Now;Later];
 List.iter(fun c->ignore(check_builtin c))(List.rev !cases);
 let targeted=List.filteri(fun i _->i mod 1301=0)(List.rev !cases)@
  List.concat_map(fun c->List.init 18(fun mutation->{c with mutation}))[b;{b with kind=5};{b with kind=5;readmode=Later};
   {b with kind=4;ready=false};{b with text="";writers=1};{b with operation=`Write;counts=[2;2;2]};
   {b with operation=`Write;counts=[2;2;2];writemode=Later};{b with operation=`Script;kind=5;readmode=Later;trace=true};
   {b with operation=`Script;kind=5;readmode=Later;cancel=Some 0};{b with operation=`Script;argv=[];trace=true}]in
 List.iter(fun c->let(_,events,_)=check_builtin c in List.iteri(fun failure _->List.iter(fun error->ignore(check_builtin ~failure ~error c))[Fault;Foreign 17;Failure"builtin primitive fault"])
  (List.filter(fun(name,_,_,_)->not(String.starts_with ~prefix:"driver."name))events))targeted;
 let(_,events,_)=check_builtin{b with operation=`Write;data=String.make 5000 'x';counts=[1]}in
 contract"partial write loop continues without fixed fuel"(List.length(named"object.write"events)=5000);
 Printf.printf"PASS: %d cumulative shell launch/builtin IO comparisons: captured descriptors and live kinds/offsets, pipe/tty/regular reads, partial and oversized writes, empty argv catch, detach/map/bind phases, cancellation, scope, faults and 5000 unbounded write steps.\n" !count

let ()=
 List.iter(fun run->
  let((result,stages),events,_)=check{base with run;status=None;mutation=0;external_exit_after=None;observe_pending_after=Some 102}in
  contract"explicit pending witness stays pending through spurious notifications"(result=`Observed_pending&&List.length stages=103&&List.for_all((=)`Sleep)stages&&named"driver.child_exit"events=[]&&named"process.reaped"events=[]);
  let((result,stages),events,_)=check{base with run;status=None;mutation=0;external_exit_after=Some 2}in
  contract"ordinary delayed child cases finish after explicit external exit"(result=`Promise&&List.exists(function `Return _->true|_->false)stages&&named"driver.child_exit"events<>[])
 )[false;true];
 List.iter(fun run->
  let((result,stages),events,_)=check{base with run;status=None;mutation=0;external_exit_after=Some 5000}in
  contract"joined child wait remains unbounded past former driver cap"(result=`Promise&&List.length stages>5000&&List.exists(function `Return _->true|_->false)stages&&List.length(named"wait"events)>5000)
 )[false;true];
 contract"all ordinary corpus executions completed without driver errors"(!harness_failures=0);
 let escaped=try ignore(capture{base with status=None;external_exit_after=None;observe_pending_after=None}true);false with Harness_failure _->true in
 contract"driver failure escapes program exception observation"(escaped&& !harness_failures=1);
 Printf.printf"PASS: %d comparisons/contracts after strict driver validation; two explicitly labeled pending witnesses, zero unexpected driver failures, and one guard-escape probe.\n" !count

let ()=
 (* Unsupported asynchronous map continuations must assert at the original
    production location, rather than execute/wait or flatten a promise. *)
 let forbidden()=S.Program_wait(fun()->S.Program_done 19)in
 let assertion action=match Lwt.state(A.perform effects action)with
 |Lwt.Fail(Assert_failure site)->site
 |_->failwith"asynchronous map continuation did not reject with Assert_failure"in
 let site=assertion(S.Program_map_int(S.Program_done 1,fun _->forbidden()))in
 contract"map assertion reports the original native adapter location"(site=("lx/kernel_program_adapter.ml",78,5));
 let site2=assertion(S.Program_map_unit(S.Program_done(),fun _->forbidden()))in
 contract"map assertion borrows one static diagnostic tuple"(site==site2);
 let old=Obj.field(Obj.repr site)1 in
 Fun.protect ~finally:(fun()->Obj.set_field(Obj.repr site)1 old)(fun()->
  Obj.set_field(Obj.repr site)1(Obj.repr 912);
  let _,line,_=assertion(S.Program_map_text(S.Program_done"text",fun _->forbidden()))in
  contract"map assertion preserves diagnostic mutation alias"(line=912));
 let tail=try ignore(A.synchronous effects S.Program_tl_failure);false with Failure message->message="tl"in
 contract"synchronous tail failure keeps native failure message"tail;
 let a=ref 17 in
 contract"synchronous done borrows result"(A.synchronous effects(S.Program_done a)==a);
 contract"asynchronous done borrows result"(match Lwt.state(A.perform effects(S.Program_done a))with Lwt.Return b->a==b|_->false);
 Printf.printf"PASS: %d comparisons/contracts including frozen-adapter replay and native assertion/result aliases.\n" !count

let ()=
 let exercise frozen=
  R.fault_at:=None;R.hook:=(fun _->());
  let parent={process_state=P.initial 7 None(Hashtbl.create 8)()}in
  let cwd=Bytes.to_string(Bytes.of_string"/callback")and env=["K","V"]and argv=["prog"]in
  let input=Some(fun()->Lwt.return"input")and out=(fun _->Lwt.return())and err=(fun _->Lwt.return())in
  let saved=ref None and calls=ref[]in
  let make_io p spawn read write vars=
   saved:=Some(spawn,read,write);effects.A.NativeBindings.make_io p spawn read write vars in
  let action=S.Program_io(parent,
   (fun directory variables arguments source stdout stderr->
    calls:=(directory==cwd,variables==env,arguments==argv,source==input,stdout==out,stderr==err,Lwt.get R.scope)::!calls;
    S.Program_done(Some 73)),
   (fun fd maximum->S.Program_done(string_of_int(fd+maximum))),
   (fun _ text->S.Program_done(ignore(Sys.opaque_identity text))),env,(fun io->S.Program_done io))in
  let result=if frozen then F.perform {frozen_effects with F.make_io=make_io}action
   else A.perform {effects with A.NativeBindings.make_io=make_io}action in
  contract"IO callback handles can be stored by the native provider"(match Lwt.state result with Lwt.Return _->true|_->false);
  let spawn,read,write=Option.get !saved in
  let partial=spawn cwd env argv in
  contract"partial spawn application does not run the body"(!calls=[]);
  let partial=partial input out in
  contract"five spawn arguments do not run the body"(!calls=[]);
  let result=Lwt.with_value R.scope(Some 37)(fun()->partial err)in
  contract"stored spawn callback returns the original result and borrowed inputs"
   (Lwt.state result=Lwt.Return(Some 73)&& !calls=[true,true,true,true,true,true,Some 37]);
  ignore(spawn cwd env argv input out err);
  contract"fully applied spawn executes exactly once"(List.length !calls=2);
  contract"stored partial read callback preserves both arguments"(Lwt.state(read 17 19)=Lwt.Return"36");
  contract"stored partial write callback preserves unit result"(Lwt.state(write 0 "value")=Lwt.Return());
  let arity f=match Sys.backend_type with Native->(Obj.magic(Obj.field(Obj.repr f)1):int)asr(Sys.int_size-8)|_->0 in
  arity spawn,arity read,arity write in
 let expected=exercise true in let actual=exercise false in
 contract"IO handles keep the frozen native curried closure arities"(actual=expected);
 Printf.printf"PASS: %d comparisons/contracts with full, partial and stored IO callbacks and native closure arities.\n" !count

let () =
  let module O = Kernel_objects.Layout in
  let module Q = Kernel_proc_layout.Layout in
  let module S = Kernel_program_storage in
  let fd, (position, (put_position, (writers, (readers,
    (append, (contents, (size, (clear, (slice, dummy))))))))) = S.accessors in
  let node = Native_vfs.new_file ~mode:0o640 "sample" in
  assert (S.file_mode node = Some 0o640);
  assert (S.file_mode (Native_vfs.mk (Native_vfs.Dir (Stdlib.Hashtbl.create 4)) 0o755) = None);
  let pipe = Kernel_network_storage.make_pipe_storage 8 2 3 4 in
  let make flags kind : O.obj = { k = kind; fl = flags; pos = 0; refs = 1; opath = "" } in
  let reader = S.new_object make 17 (Kernel_program.Program_pipe_read pipe) in
  let writer = S.new_object make 18 (Kernel_program.Program_pipe_write pipe) in
  (match reader.k, writer.k with O.PipeR read, O.PipeW write ->
    assert (read == pipe && write == pipe) | _ -> assert false);
  (match S.read_object reader with Kernel_program.Program_read_pipe value ->
     assert (value == pipe) | _ -> assert false);
  (match S.read_object (make 0 (O.Reg node)) with Kernel_program.Program_read_regular value ->
     assert (value == node) | _ -> assert false);
  assert (S.read_object writer = Kernel_program.Program_read_other);
  put_position reader 42;
  assert (position reader = 42 && reader.pos = 42);
  append pipe "payload";
  assert (writers pipe = 3 && size pipe = 7 && contents pipe = "payload" && slice pipe 2 3 = "ylo");
  readers pipe 19;
  assert (pipe.readers = 19);
  clear pipe;
  assert (size pipe = 0);
  let descriptors = Stdlib.Hashtbl.create 4 in
  let proc : Q.proc =
    { process_state = Kernel_process.initial 91 None descriptors (Stdlib.Hashtbl.create 4) } in
  Stdlib.Hashtbl.replace descriptors 8 { O.obj=reader; cloexec=false };
  let get (proc : Q.proc) number = Stdlib.Hashtbl.find_opt proc.process_state.P.proc_fds number in
  assert (Option.get (fd get proc 8) == reader && fd get proc 9 = None);
  let pending = [7; 8] in
  let spec : Kernel_program.program_thread_spec =
    { program_tid=123; program_clear_tid=2; program_alive=false; program_mask=15;
      program_stack_pointer=100; program_stack_flags=3; program_stack_size=8192;
      program_pending=pending } in
  let first = dummy proc 88 spec and second = dummy proc 89 spec in
  assert (first.proc == proc && first.tid = 123 && first.ctx = 88 && first.pending == pending);
  assert (first.altstack = (100,3,8192) && first.altstack != second.altstack);
  assert (first.clear_tid = 2 && not first.alive && first.sigmask = 15 && first.interrupt = None);
  Printf.printf "PASS: checked program storage preserves file/pipe/descriptor/thread aliases and live mutations.\n"

let () =
  let module O = Kernel_objects.Layout in
  let module Q = Kernel_proc_layout.Layout in
  let module P = Kernel_process in
  let descriptors = Stdlib.Hashtbl.create 4 in
  let proc : Q.proc = {process_state=P.initial 91 None descriptors (Stdlib.Hashtbl.create 4)} in
  let node = Native_vfs.new_file "payload" in
  let object_ : O.obj = {k=O.Reg node;fl=7;pos=0;refs=1;opath="/raw"} in
  Stdlib.Hashtbl.replace descriptors 11 {O.obj=object_;cloexec=false};
  let registry = Stdlib.Hashtbl.create 4 in
  Stdlib.Hashtbl.replace registry 91 proc;
  let trace = ref false in
  let exec = ref (fun _ _ _ _ -> Lwt.return 19) in
  let spawn = ref (fun _ -> assert false) in
  let get_fd (p : Q.proc) key = Stdlib.Hashtbl.find_opt p.process_state.P.proc_fds key in
  let effects =
    Kernel_program_provider.make
      (fun (shadow : Q.proc) env path ->
        assert (shadow != proc && shadow.process_state.P.proc_fds == descriptors);
        assert (shadow.process_state.P.proc_cwd = "/borrowed" && env = ["E=1"] && path = "tool");
        Some (node,"/borrowed/tool"))
      (fun _ _ -> Lwt.return "") (fun _ -> proc) (fun _ path -> path)
      (fun flags kind -> {O.k=kind;fl=flags;pos=0;refs=1;opath="/test"})
      (fun _ _ -> ()) get_fd (fun _ -> ()) (fun () -> 13)
      (fun _ _ _ -> assert false) trace (fun _ _ _ -> ()) exec (fun _ _ -> ())
      registry spawn (fun () -> ()) (fun () -> Lwt.return_unit)
      (fun _ _ data -> Lwt.return (String.length data))
      (fun _ _ _ _ _ -> assert false) (fun _ _ _ -> ()) in
  let file, name = Option.get (effects.find proc "/borrowed" ["E=1"] "tool") in
  assert (file == node && name = "/borrowed/tool" && proc.process_state.P.proc_cwd = "/");
  assert (effects.pid proc = 91 && Option.get (effects.fd proc 11) == object_);
  effects.put_position object_ 23;
  assert (effects.position object_ = 23 && object_.pos = 23);
  effects.cwd proc "/live";
  effects.put_status proc 29;
  assert (effects.status proc = Some 29 && proc.process_state.P.proc_cwd = "/live");
  trace := true;
  assert (effects.trace ());
  let pipe = effects.pipe 8 2 3 5 in
  effects.append pipe "borrowed";
  assert (effects.writers pipe = 3 && effects.size pipe = 8 && effects.buffer_slice pipe 1 3 = "orr");
  effects.clear pipe;
  assert (effects.contents pipe = "" && effects.index "T=4" = Some 1);
  assert (effects.error_text "tool" 42 = "sh: tool: cannot execute (errno 42)\n");
  effects.remove 91;
  assert (not (Stdlib.Hashtbl.mem registry 91));
  print_endline "PASS: checked Program effects preserve live fields, copied lookup owners, fd aliases and error formatting."

let () =
  let module O = Kernel_proc_layout.Layout in
  let proc : O.proc = {process_state=Kernel_process.initial 81 None
     (Stdlib.Hashtbl.create 4) (Stdlib.Hashtbl.create 4)} in
  let previous ~cwd:_ _ ~stdin:_ = Lwt.return_none in
  let current ~cwd:_ _ ~stdin:_ = Lwt.return_some (37,"out","err") in
  let hooks = ref previous in
  let open_shell = Kernel_program_provider.shell_factory Host_shell.make_io hooks in
  hooks := current;
  proc.process_state <- Kernel_process.with_cwd proc.process_state "/live";
  let expected = ["tool"; "--flag"] in
  let pending, _ = Lwt.task () in
  let read _ _ = Lwt.return "read" in
  let write _ _ = Lwt.return_unit in
  let out _ = Lwt.return_unit and err _ = Lwt.return_unit in
  let io = open_shell proc
    (fun cwd env argv input stdout stderr ->
      assert (cwd = "/run" && env = ["E","1"] && argv == expected && input = None);
      assert (stdout == out && stderr == err);
      pending)
    read write ["A","B"] in
  assert (io.state.Shell_state.state_cwd = "/live" &&
    io.read == read && io.write == write && io.action == current);
  let run = Option.get io.spawn in
  assert (run ~cwd:"/run" ~env:["E","1"] expected ~stdin:None ~out ~err == pending);
  let empty = Bytes.to_string (Bytes.of_string "borrowed input") in
  let complete = Lwt.return (31,"stdout","stderr") in
  let launch = Kernel_program_provider.launch Lwt.return empty
    (fun cwd env argv input ->
      assert (cwd = "/cli" && env = ["A=B"] && argv == expected);
      assert (Lwt.state (input ()) = Lwt.Return empty);
      complete) in
  assert (launch ~cwd:"/cli" ~env:["A=B"] expected == complete);
  print_endline "PASS: labelled Program entry points preserve current owners and borrowed Shell capabilities."

let () =
  let module O = Kernel_proc_layout.Layout in
  let module K = Kernel_objects.Layout in
  let process : O.proc = {process_state=Kernel_process.initial 82 None
     (Stdlib.Hashtbl.create 4) (Stdlib.Hashtbl.create 4)} in
  let created = ref [] and descriptors = ref [] in
  let make_proc ?parent () =
    created := parent :: !created;
    process in
  let normalize ~cwd path = cwd ^ "/" ^ path in
  let make_object ?(fl=0) ?(path="default") kind =
    { K.k=kind; fl; pos=0; refs=0; opath=path } in
  let attach ?cloexec ?min owner object_ =
    assert (cloexec = None && min = None && owner == process);
    descriptors := object_ :: !descriptors;
    7 in
  let make_thread ?(tid=1) proc ctx : O.thread =
    {tid; proc; ctx; clear_tid=0; alive=true; sigmask=0; altstack=(0,0,0);
      pending=[];interrupt=None} in
  let condition = Host_condition.create () in
  let choose, (path, (open_object, (install, (thread,wait)))) =
    Kernel_program_provider.label_providers make_proc normalize make_object attach make_thread condition in
  assert (choose None == process && choose (Some process) == process && !created = [Some process;None]);
  assert (path "/current" "name" = "/current/name");
  let object_ = open_object 42 K.Null in
  install process object_;
  assert (object_.fl = 42 && object_.opath = "default" && List.hd !descriptors == object_);
  let child = thread process 87 21 in
  assert (child.proc == process && child.tid = 87 && child.ctx = 21);
  let pending = wait () in
  assert (Lwt.is_sleeping pending);
  Host_condition.broadcast condition ();
  assert (Lwt.state pending = Lwt.Return ());
  print_endline "PASS: checked Program labels preserve optional defaults, original owners and the shared wait."
