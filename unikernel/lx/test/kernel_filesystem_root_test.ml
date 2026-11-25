module F=Kernel_filesystem_root_frozen
module S=Kernel_filesystem_root_production
let require label value=if not value then failwith label
let initialize before failure=
 let stages,fail=if before then F.stages,F.failure else S.stages,S.failure in stages:=[];fail:=failure;
 let ok=try(if before then let module V=F.Build()in ignore V.filesystem_native else let module V=S.Build()in ignore V.filesystem_native);true
 with error->if error!=(if before then F.fault else S.fault)then raise error;false in
 fail:=None;ok,List.rev !stages
let ()=
 let expected=["report";"io";"filesystem";"maps"]in
 let old=initialize true None and current=initialize false None in
 require "original stage order sensitivity"(snd old=expected);require "construction phases"(old=current);
 List.iter(fun stage->require "fault prefixes and exception identity"(initialize true(Some stage)=initialize false(Some stage)))expected
module O=F.Build()
module N=S.Build()
let ()=
 F.observations:=[];S.observations:=[];
 require "filesystem, I/O and map behavior"(O.probe()=N.probe());
 require "original Lwt context sensitivity"(List.mem("read",Some "read") !F.observations&&List.mem("write",Some "write") !F.observations);
 require "exact effect context"(!F.observations= !S.observations);
 O.lifetime();N.lifetime();O.log_fault();N.log_fault();
 let module O2=F.Build()in let module N2=S.Build()in
 require "I/O closure sharing"((O.sysio_effects==O2.sysio_effects)=(N.sysio_effects==N2.sysio_effects));
 require "map closure sharing"((O.map_len_at==O2.map_len_at)=(N.map_len_at==N2.map_len_at));
 require "configuration closure sharing"((O.filesystem_configure==O2.filesystem_configure)=(N.filesystem_configure==N2.filesystem_configure));
 O2.cancellation();N2.cancellation();
 let old=O.allocations()and current=N.allocations()in require "exact steady-state allocation"(old=current);
 let a,b,c=old in Printf.printf "PASS: complete Kernel filesystem root preserves construction/faults, borrowing, generic results, live state/maps, promises/context, logging and lifetimes; allocation %.0f/%.0f/%.0f B.\n%!"a b c

let wrapper_graph before=
 let weak=Weak.create 1 in
 let[@inline never] prepare()=
  if before then let module V=F.Build()in Weak.set weak 0(Some V.filesystem_effects);Obj.repr V.filesystem_perform
  else let module V=S.Build()in Weak.set weak 0(Some V.filesystem_effects);Obj.repr V.filesystem_perform in
 let[@inline never] hold()=let keeper=prepare()in Gc.full_major();Gc.full_major();
  require "public filesystem wrapper retains actual dictionary"(Weak.check weak 0);ignore(Sys.opaque_identity keeper)in
 hold();Gc.full_major();Gc.full_major();require "dropped filesystem wrapper releases dictionary"(not(Weak.check weak 0))
let ()=
 wrapper_graph true;wrapper_graph false;
 let module O2=F.Build()in let module N2=S.Build()in
 require "public filesystem wrapper closure sharing"((O.filesystem_perform==O2.filesystem_perform)=(N.filesystem_perform==N2.filesystem_perform));
 let measure fn=Gc.full_major();let start=Gc.allocated_bytes()in for _=1 to 1000 do ignore(Sys.opaque_identity(fn()))done;Gc.allocated_bytes()-.start in
 let input=Kernel_filesystem.Fs_done(Bytes.of_string "public payload")in
 let old=measure(fun()->O.filesystem_perform input)and current=measure(fun()->N.filesystem_perform input)in
 require "exact generic filesystem wrapper call allocation"(old=current);
 Printf.printf "PASS: actual public filesystem wrapper preserves dictionary Weak ownership, closure sharing and exact generic allocation %.0f B.\n%!"old
