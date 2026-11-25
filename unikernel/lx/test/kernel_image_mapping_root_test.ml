module F=Kernel_image_mapping_root_frozen
module S=Kernel_image_mapping_root_production
open Kernel_proc_layout.Layout
let require name value=if not value then failwith name
module type Root=sig
 val fixed_images:(int,Kernel_image_provider.Layout.fimg)Hashtbl.t
 val in_resv:hvm->int->bool
 val allocate_memory:int->int option
 val hvm_frame:hvm->int
 val hvm_page:proc->int->int
 val hvm_release:hvm->int->int->int->unit
 val ensure_hvm:proc->hvm
 val make_cow_child:parent:proc->proc->bool
 val image_effects:proc->Kernel_image_provider.Layout.fimg Kernel_image.effects
 val release_all:proc->unit
 val leave_fixed:proc->unit
 val drop_space:proc->unit
 val claim_fixed:proc->ino:int->(int*int*bool)list->[ `Fresh|`Shared of Guest.space option|`Private of Guest.space option]
 val mapping_state:proc->Kernel_mapping.mapping_state
 val mapping_high_log:proc->int->int->unit
 val mapping_effects:proc->Vfs.node Kernel_mapping.effects
 val assertion_errors:unit->exn list
 val assertion_ids:unit->Obj.t list
 val clear_callbacks:unit->unit
 val trace:bool ref
 val shared_maps:(int,(int*int*int)list)Hashtbl.t
end
let initialize before failure=
 if before then begin F.stages:=[];F.failure:=failure;
  try let module V=F.Build()in Ok(module V:Root),List.rev !F.stages
  with error->require "original preparation exact fault"(error==F.fault);Error(),List.rev !F.stages
 end else begin S.stages:=[];S.failure:=failure;
  try let module V=S.Build()in Ok(module V:Root),List.rev !S.stages
  with error->require "compiled preparation exact fault"(error==S.fault);Error(),List.rev !S.stages
 end
let owner()={process_state=Kernel_process.initial 71 None(Hashtbl.create 4)(Hashtbl.create 4)}
let high()={high_state=Kernel_memory.space_initial Guest.high_base 71(Hashtbl.create 4)}
let ()=
 let stages=["images";"memory";"private-log";"shared-log";"image-effects";"image-api";"high-log";"mapping-effects"]in
 List.iter(fun failure->let a,old=initialize true failure and b,current=initialize false failure in
  require "initialization/fault prefix parity"(old=current&&Result.is_ok a=Result.is_ok b);
  if failure=None then require "original preparation sequence"(old=stages))(None::List.map Option.some stages);
 let a,_=initialize true None and b,_=initialize false None in
 let module Old=(val Result.get_ok a:Root)in let module Current=(val Result.get_ok b:Root)in
 let a2,_=initialize true None and b2,_=initialize false None in
 let module Old2=(val Result.get_ok a2:Root)in let module Current2=(val Result.get_ok b2:Root)in
 require "fresh registry each initialization"(Old.fixed_images!=Old2.fixed_images&&Current.fixed_images!=Current2.fixed_images);
 require "closed assertion sharing phases"(List.map2(==)(Old.assertion_ids())(Old2.assertion_ids())=List.map2(==)(Current.assertion_ids())(Current2.assertion_ids()));
 let a=Old.assertion_errors()and b=Current.assertion_errors()in
 require "original assertion payloads"(List.map Printexc.to_string a=List.map Printexc.to_string b);
 let expected=[1826,42;1848,33]in
 require "exact assertion sites"(List.map(function Assert_failure(file,line,col)->file,line,col|_->failwith "changed assertion")b=List.map(fun(line,col)->"kernel.ml",line,col)expected);
 require "fresh exception each assertion"(List.for_all2(!=)b(Current.assertion_errors()));
 (* Run the public factories and original checked record operations on actual layouts. *)
 let state_view p=let s=p.process_state in
  s.Kernel_process.proc_maps,s.proc_fmaps,s.proc_fixed,s.proc_space,s.proc_owned_space,s.proc_brk,s.proc_brk_hi,
  Option.map(fun h->h.high_state.Kernel_memory.space_resv,h.high_state.space_next_va)s.proc_hvm in
 let sample before(module V:Root) fault_at=
  let events,index,failure,expect=if before then F.events,F.effect_index,F.effect_failure,F.expect_context else S.events,S.effect_index,S.effect_failure,S.expect_context in
  events:=[];index:=0;failure:=fault_at;expect:=true;
  Hashtbl.clear V.fixed_images;Hashtbl.clear V.shared_maps;
  let p=owner()and h=high()in p.process_state<-Kernel_process.with_hvm p.process_state(Some h);
  let snapshot p=
   state_view p,
   List.sort compare(Hashtbl.fold(fun ino image rest->(ino,image.Kernel_image_provider.Layout.span,image.segs,image.refs)::rest)V.fixed_images[]),
   List.sort compare(Hashtbl.fold(fun _ rows rest->rows::rest)V.shared_maps[])in
  let run()=
   let image=V.image_effects p and mapping=V.mapping_effects p in
   let segments=[4096,8192,true;12288,4096,false]in
   image.register 29 4096 16384 segments;
   let stored=Hashtbl.find V.fixed_images 29 in
   require "image registry/segments borrowed"(image.lookup 29=Some stored&&stored.segs==segments);
   image.refs stored 3;require "image refs live"((image.snapshot stored).Kernel_image.image_refs=3);
   image.add_fixed 29;image.add_maps[4096,8192];
   require "mapping observes image mutation"((V.mapping_state p).Kernel_mapping.map_ranges=[4096,8192]);
   let node=Vfs.new_file "file"in
   mapping.record_shared node 5 6 7;
   require "shared registration borrowed table"(Hashtbl.find V.shared_maps node.ino=[5,6,7]);
   mapping.file_add 11 12;mapping.high_add 16384 4096;mapping.high_next 24576;
   require "mapping high reads live"(mapping.ensure_high()=(24576,[16384,4096]));
   require "live reservation membership"(V.in_resv h 17000);
   mapping.high_remove 16384 4096;
   require "reservation removal current owner"(not(V.in_resv h 17000));
   mapping.store_break 31;mapping.store_break_upper 47;
   mapping.memmove min_int max_int 0;mapping.memset 1 0 8;mapping.sync_icache();
   V.release_all p;
   require "release clears maps"((V.mapping_state p).map_ranges=[]);
   image.owned 73 8192 4096;V.drop_space p;
   image.refs stored 1;V.leave_fixed p;
   require "leave clears registry"(not(Hashtbl.mem V.fixed_images 29));
   snapshot p in
  let result=try Ok(if before then Lwt.with_value F.context(Some "caller")run else Lwt.with_value S.context(Some "caller")run)
   with error->require "exact injected effect fault"(error==(if before then F.fault else S.fault));Error(snapshot p)in
  expect:=false;failure:=None;result,List.rev !events in
 let expected=sample true(module Old)None in
 let compare at=require "state/effect and synchronous fault prefix parity"(sample true(module Old)at=sample false(module Current)at)in
 compare None;List.iter(fun n->compare(Some n))(List.init(List.length(snd expected)+1)Fun.id);
 (* Labelled public claims do not execute until the segment list is supplied. *)
 let claim(module V:Root)=
  Hashtbl.clear V.fixed_images;
  let p=owner()and segments=[65536,4096,false]in
  let partial=V.claim_fixed p ~ino:101 in require "partial claim stays lazy"(Hashtbl.length V.fixed_images=0);
  require "claim fresh result"(partial segments=`Fresh);
  let stored=(Hashtbl.find V.fixed_images 101).segs in
  require "claim retains original segment conversion"(stored=segments&&stored!=segments);
  let same=V.claim_fixed p ~ino:101 segments in
  require "repeat claim shared result"(same=`Shared None)in
 claim(module Old);claim(module Current);
 let measure call=Gc.full_major();let before=Gc.allocated_bytes()in for _=1 to 1000 do call()done;Gc.allocated_bytes()-.before in
 let p=owner()in
 let compare name old current=let a=measure old and b=measure current in Printf.printf "%s allocation %.0f/%.0f B\n%!"name a b;require(name^" allocation parity")(a=b)in
 compare "image factory"(fun()->ignore(Sys.opaque_identity(Old.image_effects p)))(fun()->ignore(Sys.opaque_identity(Current.image_effects p)));
 compare "mapping factory"(fun()->ignore(Sys.opaque_identity(Old.mapping_effects p)))(fun()->ignore(Sys.opaque_identity(Current.mapping_effects p)));
 compare "mapping snapshot"(fun()->ignore(Sys.opaque_identity(Old.mapping_state p)))(fun()->ignore(Sys.opaque_identity(Current.mapping_state p)));
 let retained_factory(module V:Root) mapping=
  let weak=Weak.create 1 in
  let collect()=Gc.full_major();Gc.full_major();Weak.check weak 0 in
  let[@inline never] prepare()=let p=owner()in Weak.set weak 0(Some p);
   if mapping then let live=V.mapping_effects p in live.Kernel_mapping.store_break
   else let live=V.image_effects p in live.Kernel_image.add_fixed in
  let retained=ref(Some(prepare()))in require "retained record field keeps original owner"(collect());
  let[@inline never] invoke()=let call=Option.get !retained in retained:=None;call 97 in
  invoke();require "consumed record field releases owner"(not(collect()))in
 List.iter(fun mapping->retained_factory(module Old)mapping;retained_factory(module Current)mapping)[false;true];
 let release_lifetime before(module V:Root) fail=
  let weak=Weak.create 1 and seen=ref[]in
  let observe=if before then F.effect_observe else S.effect_observe in
  let index,failure,events=if before then F.effect_index,F.effect_failure,F.events else S.effect_index,S.effect_failure,S.events in
  index:=0;failure:=(if fail then Some 0 else None);events:=[];
  observe:=(fun()->Gc.full_major();seen:=Weak.check weak 0 :: !seen);
  let[@inline never] invoke()=let p=owner()in
   p.process_state<-Kernel_process.with_maps p.process_state[4096,8192;16384,4096];Weak.set weak 0(Some p);
   try V.release_all p;true with error->require "release lifetime exact fault"(error==(if before then F.fault else S.fault));false in
  let result=invoke()in observe:=(fun()->());failure:=None;
  Gc.full_major();Gc.full_major();require "public release releases consumed process"(not(Weak.check weak 0));
  result,List.rev !seen,List.rev !events in
 List.iter(fun fail->require "public release primitive-time owner Weak phases"
  (release_lifetime true(module Old)fail=release_lifetime false(module Current)fail))[false;true];
 Old.clear_callbacks();Current.clear_callbacks();
 print_endline "PASS: actual image/mapping root preparation/faults, callback identities/sites, memory/layout aliases, live state, labelled claims, context, mutation prefixes and allocations."
