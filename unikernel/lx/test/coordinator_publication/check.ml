open Platform
let require name ok=if not ok then failwith name
module A(X:module type of Before)=struct end
module B(X:module type of After)=struct end
module AB=A(After)
module BA=B(Before)
let reset fault=State.events:=[];State.fault:=fault;State.observed:=None
let observe run=let result=try let p=run()in(match Lwt.state p with Lwt.Fail e->`Failed e|_->`Promise p)with e->`Raised e in result,List.rev !State.events,!State.observed
let same_result a b=match a,b with`Promise a,`Promise b->a==b|`Failed a,`Failed b|`Raised a,`Raised b->a==b|_->false
let ()=
 reset None;let module Old=Before.Make()in let registration=List.rev !State.events in
 reset None;let module Fresh=After.Make()in require"complete initialization order"(registration=List.rev !State.events&& !(Fresh.boot_arguments.stage)=18);
 require"direct public aliases"(Fresh.default_env==Lx.Boot_policy.default_env&&Fresh.key_name==Lx.Boot_policy.key_name&&Fresh.show_screen==Boot_outer_services.show_screen&&Fresh.egress_policy==Boot_outer_services.egress_policy);
 reset None;let module O=Old.Main(Device)(Stack)in let modules=List.rev !State.events in
 reset None;let module N=Fresh.Main(Device)(Stack)in require"functor and local module order"(modules=["instantiate-network";"instantiate-setup"]&&modules=List.rev !State.events);
 require"generative network slots"(O.N.Token!=N.N.Token);
 let old()=O.start Device.value Stack.value and fresh()=N.start Device.value Stack.value in
 reset None;let before,trace,context=Lwt.with_value State.key(Some 42)(fun()->observe old)in
 reset None;let after,actual,ctx=Lwt.with_value State.key(Some 42)(fun()->observe fresh)in
 require"full coordinator wiring, caller context and original promise"(same_result before after&&trace=actual&&context=Some 42&&ctx=context);
 let faults=["flow";"operations";"setup";"network";"get:allow";"egress";"system";"get:broker";"get:envs";"jj";"execution";"drive";"summary"]in
 List.iter(fun fault->reset(Some fault);let a,events,_=observe old in reset(Some fault);let b,actual,_=observe fresh in require("fault phase:"^fault)(same_result a b&&events=actual))faults;
 List.iter(fun fault->
  reset(Some fault);let a,events,_=observe(fun()->let module M=Before.Make()in ignore M.default_env;Lwt.return())in
  reset(Some fault);let b,actual,_=observe(fun()->let module M=After.Make()in ignore M.default_env;Lwt.return())in
  require("registration fault:"^fault)(same_result a b&&events=actual)) ["create";"register:cmd";"register:broker";"register:allow"];
 reset None;
 let measure f=Gc.full_major();let before=Gc.allocated_bytes()in for _=1 to 1000 do ignore(Sys.opaque_identity(f()))done;Gc.allocated_bytes()-.before in
 let a=measure old and b=measure fresh in require"exact full coordinator allocation"(a=b);
 Lwt.cancel State.pending;require"original cancellation"(match Lwt.state State.pending with Lwt.Fail Lwt.Canceled->true|_->false);
 Printf.printf"PASS: full coordinator public API, 18 registrations, functor/Setup order, original aliases/promise/context/cancel, 13 runtime and 4 initialization faults, exact allocation %.0f/%.0f B.\n"a b
