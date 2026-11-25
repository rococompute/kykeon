module F=Kernel_logger_frozen
module S=Kernel_logger_production
let require label value=if not value then failwith label
let initialize before failure=
 let events,fail=if before then F.events,F.failure else S.events,S.failure in events:=[];fail:=failure;
 let ok=try (if before then let module V=F.Build()in V.verify()else let module V=S.Build()in V.verify());true
 with error->if error!=(if before then F.fault else S.fault)then raise error;false in
 fail:=None;ok,List.rev !events
let ()=
 let old=initialize true None and current=initialize false None in require "original creation/packing order sensitivity"(snd old=["create";"pack"]);require "exact initializer order"(old=current);
 List.iter(fun stage->require "exact fault phase and prefix"(initialize true(Some stage)=initialize false(Some stage)))["create";"pack"]
module O=F.Build()
module N=S.Build()
let matrix values=List.map(fun a->List.map((==)a)values)values
let ()=
 O.verify();N.verify();F.literals:=[];S.literals:=[];
 let module O2=F.Build()in let module O3=F.Build()in let module N2=S.Build()in let module N3=S.Build()in
 let flatten values=List.concat_map(fun(name,doc)->[name;Option.get doc])values in
 require "literal identity matrices"(matrix(flatten !F.literals)=matrix(flatten !S.literals));
 require "source freshness"((O2.src!=O3.src)=(N2.src!=N3.src));
 require "actual module freshness"((O2.package()!=O3.package())=(N2.package()!=N3.package()));
 F.observations:=[];S.observations:=[];
 Lwt.with_value F.context(Some"caller")(fun()->ignore(initialize true None));
 Lwt.with_value S.context(Some"caller")(fun()->ignore(initialize false None));
 require "positive constructor caller-context observation"(List.rev !F.observations=["create",Some"caller";"pack",Some"caller"]);
 require "exact constructor caller context"(!F.observations= !S.observations)
let source_only before=
 let weak=Weak.create 1 in
 let[@inline never] prepare()=
  if before then let module V=F.Build()in let packed=V.package()in Weak.set weak 0(Some packed);V.src
  else let module V=S.Build()in let packed=V.package()in Weak.set weak 0(Some packed);V.src in
 let[@inline never] hold()=let src=prepare()in Gc.full_major();Gc.full_major();let alive=Weak.check weak 0 in ignore(Sys.opaque_identity src);alive in hold()
let ()=
 require "source alone does not keep module package"(not(source_only true));
 require "source alone retains original package ownership"(source_only true=source_only false);
 let records=ref []in
 let report src level ~over k msgf=
  let render ?header ?tags format=ignore header;ignore tags;Format.kasprintf(fun text->records:=(Logs.Src.name src,level,text):: !records;over();k())format in msgf render in
 let reporter:Logs.reporter={report}in let previous=Logs.reporter()in Logs.set_reporter reporter;
 records:=[];O.emit();let old=List.rev !records in records:=[];N.emit();let current=List.rev !records in Logs.set_reporter previous;
 require "actual full logger reporter output"(old=current&&List.length old=5);
 let old=O.allocation()and current=N.allocation()in require "exact public logger call allocation"(old=current);
 Printf.printf "PASS: Kernel logger retains exact source/packed members, initialization/fault/context order, literal/freshness matrices, natural package ownership, reporter output and 10k public call allocation %.0f B.\n%!"old
