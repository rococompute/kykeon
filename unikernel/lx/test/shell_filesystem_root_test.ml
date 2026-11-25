module F=Shell_filesystem_root_frozen
module S=Shell_filesystem_root_production
let require name value=if not value then failwith name
let initialize before failure=
 let stages,fail=if before then F.stages,F.failure else S.stages,S.failure in
 stages:=[];fail:=failure;
 let success=try (if before then let module V=F.Build()in ignore V.path_io_native else let module V=S.Build()in ignore V.path_io_native);true
 with error->if error!=(if before then F.fault else S.fault)then raise error;false in
 fail:=None;success,List.rev !stages
let ()=
 let old=initialize true None and current=initialize false None in
 require "original construction sensitivity"(snd old=["absolute";"paths";"endpoints";"modes"]);
 require "construction stages"(old=current);
 List.iter(fun stage->require "construction fault prefix and exception identity"(initialize true(Some stage)=initialize false(Some stage)))["absolute";"paths";"endpoints";"modes"]
module O=F.Build()
module N=S.Build()
let matrix xs=List.map(fun a->List.map((==)a)xs)xs
let ()=
 require "initialization order"(!F.stages= !S.stages);
 let module O2=F.Build()in let module N2=S.Build()in
 let sharing=List.map2(fun(a,b)(c,d)->a==b,c==d)(List.combine(O.ids())(O2.ids()))(List.combine(N.ids())(N2.ids()))in
 List.iteri(fun i(old,current)->Printf.printf "callback %d old-shared=%b new-shared=%b\n%!"i old current)sharing;
 require "literal constant identity"(matrix(!O.answers @ !O2.answers)=matrix(!N.answers @ !N2.answers));
 require "callback sharing across setup"(List.for_all(fun(old,current)->old=current)sharing);
 print_endline "PASS: filesystem initialization and callback/literal sharing"

let ()=
 let old=O.patch_probe()and current=N.patch_probe()in
 Printf.printf "patch callbacks old=%b/%b new=%b/%b\n%!"(fst old)(snd old)(fst current)(snd current);
 require "per-call patch callback sharing"(old=current);
 let old=O.patch_allocation()and current=N.patch_allocation()in
 Printf.printf "patch allocation %.0f/%.0f B\n%!"old current;
 require "patch provider allocation unchanged"(old=current)

let ()=
 let old=O.behavior()and current=N.behavior()in
 let shape(a,b,c,d,e,f,g,h,i,j,k,l,_)=a,b,c,d,e,f,g,h,i,j,k,l in
 require "public path/patch/VFS behavior"(shape old=shape current);
 let roots(_,_,_,_,_,_,_,_,_,_,_,_,r)=r in
 require "root literal sites observed"(List.length(roots old)=2&&List.length(roots current)=2);
 require "public and composed root literal pool"(matrix(roots old)=matrix(roots current));
 let old=O.pure_allocations()and current=N.pure_allocations()in
 let a,b,c=old and x,y,z=current in
 Printf.printf "permission/canonical/relative allocations %.0f/%.0f %.0f/%.0f %.0f/%.0f B\n%!"a x b y c z;
 require "pure helper exact allocations"(old=current);
 print_endline "PASS: split path/filesystem roots preserve phases/faults, closed sharing, live paths, labels, writes, clone/mode/patch operations, literal pools and exact invocation allocations."

let ()=
 let graph before=
  let weak=Weak.create 1 in
  let[@inline never] prepare()=if before then let module V=F.Build()in Weak.set weak 0(Some(Obj.repr V.path_core));V.canonical
   else let module V=S.Build()in Weak.set weak 0(Some(Obj.repr V.path_core));V.canonical in
  let canonical=prepare()in Gc.full_major();Gc.full_major();let held=Weak.check weak 0 in
  let io=Shell.make_io ~read:(fun _ _->Lwt.return "") ~write:(fun _ _->Lwt.return_unit) ~cwd:"/" ~env:[] ~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  ignore(Sys.opaque_identity(canonical io ~missing:1 "/missing"));held in
 let old=graph true and current=graph false in
 Printf.printf "canonical retains public path helper: %b/%b\n%!"old current;
 require "public path helper lifetime while canonical is retained"(old=current)
