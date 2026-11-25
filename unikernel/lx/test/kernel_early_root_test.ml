module F=Kernel_early_root_frozen
module S=Kernel_early_root_production
let require label value=if not value then failwith label
let initialize before failure=
 let stages,fail=if before then F.stages,F.failure else S.stages,S.failure in stages:=[];fail:=failure;
 let ok=try(if before then let module V=F.Build()in ignore V.trace else let module V=S.Build()in ignore V.trace);true
 with error->if error!=(if before then F.fault else S.fault)then raise error;false in
 fail:=None;ok,List.rev !stages
let ()=
 let expected=["image";"signal";"trace"]in
 let old=initialize true None and current=initialize false None in
 require "original phase sensitivity"(snd old=expected);require "construction order"(old=current);
 List.iter(fun stage->require "construction fault prefix and identity"(initialize true(Some stage)=initialize false(Some stage)))expected
module O=F.Build()
module N=S.Build()
let lifetime before=
 let trace=Weak.create 1 and owner=Weak.create 1 in
 let[@inline never] prepare()=
  if before then let module V=F.Build()in Weak.set trace 0(Some V.trace);Weak.set owner 0(Some V.events);V.image_memory
  else let module V=S.Build()in Weak.set trace 0(Some V.trace);Weak.set owner 0(Some V.events);V.image_memory in
 let[@inline never] hold()=let image=prepare()in
  Gc.full_major();Gc.full_major();
  require "memory callback releases independent tracing cell"(not(Weak.check trace 0));
  require "memory callback keeps its own original leaf owner"(Weak.check owner 0);
  image.Kernel_image.move 1 2 3;ignore(Sys.opaque_identity image)in
 hold();Gc.full_major();Gc.full_major();require "dropped memory releases leaf owner"(not(Weak.check owner 0))
let ()=
 require "memory callbacks, clocks and live process state"(O.probe()=N.probe());
 require "common registry and exit promise preserved"(O.procs==N.procs&&O.init_exit==N.init_exit&&O.init_exit_u==N.init_exit_u);
 let old=O.allocations()and current=N.allocations()in require "exact allocation"(old=current);
 let module O2=F.Build()in let module N2=S.Build()in
 require "owned tracing cells fresh"(O.trace!=O2.trace&&N.trace!=N2.trace);
 require "image/signal records fresh"(O.image_memory!=O2.image_memory&&N.image_memory!=N2.image_memory&&O.signal_memory!=O2.signal_memory&&N.signal_memory!=N2.signal_memory);
 O2.sleep_cancel();N2.sleep_cancel();lifetime true;lifetime false;
 let a,b=old in Printf.printf "PASS: complete Kernel early root preserves construction/faults, memory leaves, borrowed initial state/clocks/promises, optional factory labels, live process projection and exact allocation %.0f/%.0f B.\n%!"a b
