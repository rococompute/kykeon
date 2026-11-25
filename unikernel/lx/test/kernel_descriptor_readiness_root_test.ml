module F=Kernel_descriptor_readiness_root_frozen
module S=Kernel_descriptor_readiness_root_production
open Kernel_proc_layout.Layout
open Kernel_objects.Layout
let require name value=if not value then failwith name
let initialize before failure=
 let stages,fail=if before then F.stages,F.failure else S.stages,S.failure in stages:=[];fail:=failure;
 let ok=try (if before then let module V=F.Build()in ignore V.shared_maps else let module V=S.Build()in ignore V.shared_maps);true
 with error->if error!=(if before then F.fault else S.fault)then raise error;false in
 fail:=None;ok,List.rev !stages
let ()=
 let expected=["close";"configured";"descriptors";"shared";"readiness";"wait"]in
 let old=initialize true None and current=initialize false None in
 require "original construction order sensitivity"(snd old=expected);
 require "complete construction phases"(old=current);
 List.iter(fun stage->require "construction fault prefixes and identity"(initialize true(Some stage)=initialize false(Some stage)))expected
module O=F.Build()
module N=S.Build()
let matrix values=List.map(fun a->List.map((==)a)values)values
let ()=
 require "descriptor behavior"(O.fd_probe()=N.fd_probe());
 require "live shared ranges and mirrored guest writes"(O.shared_probe()=N.shared_probe());
 O.waiting_probe();N.waiting_probe();
 require "original assertion coordinates"(O.assertions()=[("kernel.ml",87,15);("kernel.ml",87,40);("kernel.ml",89,66)]);
 require "assertion coordinates and filename pool"(O.assertions()=N.assertions());
 let module O2=F.Build()in let module N2=S.Build()in
 require "owned map fresh per setup"(O.shared_maps!=O2.shared_maps&&N.shared_maps!=N2.shared_maps);
 require "assertion native/bytecode sharing matrix"(matrix(O.assertion_ids()@O2.assertion_ids())=matrix(N.assertion_ids()@N2.assertion_ids()));
 require "closed deliverable native/bytecode sharing"((O.deliverable==O2.deliverable)=(N.deliverable==N2.deliverable));
 require "deliverable retains its own eta function"((O.deliverable==Kernel_wait_root.signal_reader)=(N.deliverable==Kernel_wait_root.signal_reader));
 require "tty wrapper native/bytecode sharing"((O.tty_write==O2.tty_write)=(N.tty_write==N2.tty_write));
 require "tty wrapper retains identity"((O.tty_write==Tty.write)=(N.tty_write==Tty.write))
let object_of kind={k=kind;fl=2;pos=0;refs=1;opath=""}
let pipe()={pbuf=Buffer.create 4;readers=1;writers=1;pgen=3}
let ()=
 let p=pipe()in let socket={domain=2;stype=2;flow=None;connecting=false;rx=Buffer.create 4;eof=false;serr=0;lport=0;peer=None;udpq=Queue.create();wq=Lwt.return_unit;sgen=13}in
 let obj=object_of Null in let table=Hashtbl.create 4 in
 let entry={ev=0x80000005;data=9;eobj=obj;last=0;lastgen=0}in
 Hashtbl.replace table 1 entry;
 let kinds=[Reg Vfs.root;Dirh(Vfs.root,ref None);Tty(Tty.create());Null;Zero;Rand;PipeR p;PipeW p;Sockpair{rx=p;tx=pipe();creator_pid=1};Event{cnt=3;sema=true;egen=7};Timer{next=101;interval=10;ticks=0};Sock socket;Sock {socket with stype=1}]in
 let run()=List.iter(fun kind->obj.k<-kind;
  require "readiness poll"(O.poll obj=N.poll obj);require "generation"(O.generation obj=N.generation obj);
  List.iter(fun mask->require "readiness mask"(O.mask obj mask=N.mask obj mask))[0;1;4;31;min_int;max_int];
  require "epoll event"(O.event entry=N.event entry))kinds in
 run();Buffer.add_string p.pbuf "live";p.writers<-0;p.readers<-0;p.pgen<-17;socket.eof<-true;socket.serr<-3;run();
 let epoll=object_of(Epoll table)in require "epoll live readiness"(O.poll epoll=N.poll epoll);
 let allocate fn=Gc.full_major();let before=Gc.allocated_bytes()in for _=1 to 1000 do ignore(Sys.opaque_identity(fn obj))done;Gc.allocated_bytes()-.before in
 let old=allocate O.poll and current=allocate N.poll in require "readiness per-call allocation unchanged"(old=current);
 Printf.printf "PASS: complete Kernel descriptor/readiness assembly preserves construction and faults, borrowed providers, live descriptors/shared maps, generic waits/cancellation/ownership, assertion locations, closure sharing and readiness allocation %.0f/%.0f B.\n%!"old current

let wrapper_graph before=
 let weak=Weak.create 1 in
 let[@inline never] prepare()=
  if before then let module V=F.Build()in Weak.set weak 0(Some V.wait_effects);Obj.repr V.wait_until
  else let module V=S.Build()in Weak.set weak 0(Some V.wait_effects);Obj.repr V.wait_until in
 let[@inline never] hold()=let keeper=prepare()in Gc.full_major();Gc.full_major();
  require "public wait wrapper retains actual dictionary"(Weak.check weak 0);ignore(Sys.opaque_identity keeper)in
 hold();Gc.full_major();Gc.full_major();require "dropped wait wrapper releases dictionary"(not(Weak.check weak 0))
let ()=
 wrapper_graph true;wrapper_graph false;
 let module O2=F.Build()in let module N2=S.Build()in
 require "public wait wrapper closure sharing"((O.wait_until==O2.wait_until)=(N.wait_until==N2.wait_until));
 let p=O.new_proc()in let th=O.new_thread p in let calls=ref 0 in
 let condition()=incr calls;Some 7 in
 let old_partial=O.wait_until ~deadline:100 and current_partial=N.wait_until ~deadline:100 in
 let old_partial=old_partial th and current_partial=current_partial th in
 require "optional-labelled public wait partials quiet"(!calls=0);
 ignore(old_partial condition);ignore(current_partial condition);require "conditions called exactly once"(!calls=2);
 let measure fn=Gc.full_major();let start=Gc.allocated_bytes()in for _=1 to 1000 do ignore(Sys.opaque_identity(fn()))done;Gc.allocated_bytes()-.start in
 let old=measure(fun()->O.wait_until th condition)and current=measure(fun()->N.wait_until th condition)in
 require "exact generic public wait call allocation"(old=current);
 Printf.printf "PASS: actual public wait wrapper preserves dictionary Weak ownership, closure sharing, quiet optional partials and exact generic allocation %.0f B.\n%!"old
