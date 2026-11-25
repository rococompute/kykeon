module F=Kernel_io_root_frozen
module S=Kernel_io_root_production
open Kernel_proc_layout.Layout
open Kernel_objects.Layout
let require name value=if not value then failwith name
module type Root=sig
 val io_source:write:bool->obj->Kernel_io.io_source
 val io_effects:thread->obj->write:bool->send:(string->int Lwt.t)->retry:(unit->int Lwt.t)->Kernel_io.effects
 val obj_read:thread->obj->int->int->int Lwt.t
 val obj_write:thread->obj->string->int Lwt.t
 val sock_send:thread->sock->obj->string->(string*int)option->int Lwt.t
 val assertion_errors:unit->exn list
 val assertion_ids:unit->Obj.t list
 val raw_buffer:unit->unit->Buffer.t
 val clear_callbacks:unit->unit
 val buffer:unit->Buffer.t
 val ready:unit->unit option
 val wait:int->(unit->unit option)->[ `Ok of unit|`Dead|`Intr|`Timeout ] Lwt.t
end
let make_thread()=
 let process_state=Kernel_process.initial 71 None(Hashtbl.create 4)(Hashtbl.create 4)in
 {tid=79;proc={process_state};ctx=0;clear_tid=0;alive=false;sigmask=0;altstack=(0,2,0);pending=[];interrupt=None}
let make_object k={k;fl=2;pos=0;refs=1;opath=""}
let make_pipe text={pbuf=Buffer.create 32;readers=1;writers=1;pgen=0} |> fun p->Buffer.add_string p.pbuf text;p
let make_socket()={domain=2;stype=2;flow=None;connecting=false;rx=Buffer.create 4;eof=false;serr=0;lport=0;peer=None;udpq=Queue.create();wq=Lwt.return_unit;sgen=0}
let initialize before failure=
 if before then begin F.stages:=[];F.failure:=failure;
  try let module V=F.Build()in Ok(module V:Root),List.rev !F.stages
  with error->require "original initialization exact fault"(error==F.fault);Error(),List.rev !F.stages
 end else begin S.stages:=[];S.failure:=failure;
  try let module V=S.Build()in Ok(module V:Root),List.rev !S.stages
  with error->require "Source initialization exact fault"(error==S.fault);Error(),List.rev !S.stages
 end
let ()=
 let sequence=["object";"queue";"transport-prepare";"memory";"perform-prepare";"effects"]in
 List.iter(fun failure->let a,stages=initialize true failure and b,after=initialize false failure in
  require "preparation/fault phase parity"(stages=after&&Result.is_ok a=Result.is_ok b);
  if failure=None then require "original preparation sequence"(stages=sequence))
  (None::List.map Option.some sequence);
 let a,_=initialize true None and b,_=initialize false None in
 let module Old=(val Result.get_ok a:Root)in
 let module Current=(val Result.get_ok b:Root)in
 let th=make_thread()and pipe=make_pipe "ready"in let owner=make_object(PipeR pipe)in
 let send _=Lwt.return 83 and retry()=Lwt.return 89 in
 F.stages:=[];S.stages:=[];
 let p=Old.io_source ~write:false and q=Current.io_source ~write:false in
 require "partial source is lazy"(!F.stages=[]&& !S.stages=[]);
 require "source value parity"(p owner=q owner);
 require "observation precedes canonical conversion"(List.rev !F.stages=["observe";"canonical"]&& !F.stages= !S.stages);
 F.stages:=[];S.stages:=[];
 let p=Old.io_effects th owner ~write:false and q=Current.io_effects th owner ~write:false in
 require "partial factory is lazy"(!F.stages=[]&& !S.stages=[]);
 let p=p ~retry and q=q ~retry in require "remaining partial factory is lazy"(!F.stages=[]&& !S.stages=[]);
 ignore(p ~send);ignore(q ~send);
 require "factory call phase"(List.rev !F.stages=["io-effects"]&& !F.stages= !S.stages);
 let observe object_ sink again=require "factory owner/send/retry identities"(object_==owner&&sink==send&&again==retry)in
 F.io_observe:=observe;S.io_observe:=observe;
 List.iter(fun write->
  let old=Old.io_effects th owner ~write ~send ~retry and current=Current.io_effects th owner ~write ~send ~retry in
  require "effect send/retry handles are borrowed"(old.Kernel_io.send==send&&current.Kernel_io.send==send&&old.Kernel_io.retry==retry&&current.Kernel_io.retry==retry)) [false;true];
 F.io_observe:=(fun _ _ _->());S.io_observe:=(fun _ _ _->());
 ignore(Old.io_effects th owner ~write:false ~send ~retry);ignore(Current.io_effects th owner ~write:false ~send ~retry);
 let first=Old.assertion_ids()and source_first=Current.assertion_ids()in
 ignore(Old.io_effects th owner ~write:false ~send ~retry);ignore(Current.io_effects th owner ~write:false ~send ~retry);
 let shared a b=List.map2(==)a b in
 require "closed assertion creation phases"(shared first(Old.assertion_ids())=shared source_first(Current.assertion_ids()));
 let expected=[129,41;129,66;139,15;139,40;139,65;140,15;140,40;140,65;143,83;147,15]in
 let locations errors=List.map(function Assert_failure(file,line,column)->file,line,column|_->failwith "changed assertion exception")errors in
 let a=Old.assertion_errors()and b=Current.assertion_errors()in
 require "all original assertion sites"(locations a=locations b&&locations b=List.map(fun(line,column)->"kernel.ml",line,column)expected);
 require "fresh failing exception identities"(List.for_all2(!=)a(Old.assertion_errors())&&List.for_all2(!=)b(Current.assertion_errors()));
 require "buffer returns original storage"(Old.buffer()==pipe.pbuf&&Current.buffer()==pipe.pbuf);
 require "initial readiness"(Old.ready()=Some()&&Current.ready()=Some());
 Buffer.clear pipe.pbuf;
 require "readiness reobserves live pipe"(Old.ready()=None&&Current.ready()=None);
 let replacement=make_pipe "replacement"in owner.k<-PipeR replacement;
 require "buffer reobserves live kind"(Old.buffer()==replacement.pbuf&&Current.buffer()==replacement.pbuf);
 let rx=make_pipe "rx"and tx=make_pipe "tx"in
 owner.k<-Sockpair{rx;tx;creator_pid=0};
 List.iter(fun write->
  ignore(Old.io_effects th owner ~write ~send ~retry);ignore(Current.io_effects th owner ~write ~send ~retry);
  let expected=if write then tx.pbuf else rx.pbuf in
  require "buffer follows read/write direction"(Old.buffer()==expected&&Current.buffer()==expected)) [false;true];
 ignore(Old.io_effects th owner ~write:false ~send ~retry);ignore(Current.io_effects th owner ~write:false ~send ~retry);
 let condition()=Some()in
 let pending,wake=Lwt.task()and canceled=ref 0 in Lwt.on_cancel pending(fun()->incr canceled);
 let wait before deadline actual callback=require "deadline/thread/readiness identities"(deadline=Some max_int&&actual==th&&callback==condition);
  require "wait invocation context"((if before then Lwt.get F.context else Lwt.get S.context)=Some "caller");pending in
 F.wait_hook:=Some(wait true);S.wait_hook:=Some(wait false);
 let a=Lwt.with_value F.context(Some "caller")(fun()->Old.wait max_int condition)
 and b=Lwt.with_value S.context(Some "caller")(fun()->Current.wait max_int condition)in
 require "exact wait promise"(a==pending&&b==pending);Lwt.cancel b;require "wait cancellation"(!canceled=1);
 ignore(Sys.opaque_identity wake);
 let socket=make_socket()and text=String.make 17 'd'and destination=Some(String.make 9 'h',65535)in
 let invoke mode=
  let pending,wake=Lwt.task()and canceled=ref 0 and fault=Failure "public I/O"in
  Lwt.on_cancel pending(fun()->incr canceled);
  let immediate=Lwt.return min_int and rejected=Lwt.fail fault in
  let result before()=require "public invocation context"((if before then Lwt.get F.context else Lwt.get S.context)=Some "caller");
   match mode with 0->immediate|1->pending|2->rejected|_->raise fault in
  let read before actual object_ address length=require "reader arguments borrowed"(actual==th&&object_==owner&&address=min_int&&length=max_int);result before()in
  let write before actual object_ bytes=require "writer arguments borrowed"(actual==th&&object_==owner&&bytes==text);result before()in
  let send before actual sock object_ bytes address=require "sender arguments borrowed"(actual==th&&sock==socket&&object_==owner&&bytes==text&&address==destination);result before()in
  F.read_hook:=Some(read true);S.read_hook:=Some(read false);F.write_hook:=Some(write true);S.write_hook:=Some(write false);F.send_hook:=Some(send true);S.send_hook:=Some(send false);
  let call before kind=try Ok(if before then Lwt.with_value F.context(Some "caller")(fun()->match kind with 0->Old.obj_read th owner min_int max_int|1->Old.obj_write th owner text|_->Old.sock_send th socket owner text destination)
   else Lwt.with_value S.context(Some "caller")(fun()->match kind with 0->Current.obj_read th owner min_int max_int|1->Current.obj_write th owner text|_->Current.sock_send th socket owner text destination))with error->Error error in
  for kind=0 to 2 do match call true kind,call false kind with
   |Ok a,Ok b->let expected=match mode with 0->immediate|1->pending|_->rejected in require "exact public I/O promise"(a==expected&&b==expected)
   |Error a,Error b->require "exact public I/O exception"(a==fault&&b==fault)
   |_->failwith "public I/O phase"done;
  if mode=1 then(Lwt.cancel pending;require "public I/O cancellation"(!canceled=1));ignore(Sys.opaque_identity wake)in
 for mode=0 to 3 do invoke mode done;
 let immediate=Lwt.return 71 in
 F.read_hook:=Some(fun _ _ _ _->immediate);S.read_hook:=Some(fun _ _ _ _->immediate);
 F.write_hook:=Some(fun _ _ _->immediate);S.write_hook:=Some(fun _ _ _->immediate);
 F.send_hook:=Some(fun _ _ _ _ _->immediate);S.send_hook:=Some(fun _ _ _ _ _->immediate);
 let measure call=Gc.full_major();let start=Gc.allocated_bytes()in
  for _=1 to 1000 do call()done;Gc.allocated_bytes()-.start in
 let compare name old current=let a=measure old and b=measure current in
  Printf.printf "%s allocation: %.0f/%.0f B\n%!"name a b;
  require(name^" no extra per-call allocation")(a=b)in
 compare "source"(fun()->ignore(Sys.opaque_identity(Old.io_source ~write:false owner)))(fun()->ignore(Sys.opaque_identity(Current.io_source ~write:false owner)));
 compare "reader"(fun()->ignore(Sys.opaque_identity(Old.obj_read th owner 0 1)))(fun()->ignore(Sys.opaque_identity(Current.obj_read th owner 0 1)));
 compare "writer"(fun()->ignore(Sys.opaque_identity(Old.obj_write th owner text)))(fun()->ignore(Sys.opaque_identity(Current.obj_write th owner text)));
 compare "sender"(fun()->ignore(Sys.opaque_identity(Old.sock_send th socket owner text destination)))(fun()->ignore(Sys.opaque_identity(Current.sock_send th socket owner text destination)));
 compare "I/O factory"(fun()->ignore(Sys.opaque_identity(Old.io_effects th owner ~write:false ~send ~retry)))(fun()->ignore(Sys.opaque_identity(Current.io_effects th owner ~write:false ~send ~retry)));
 let weak_source before=
  let weak=Weak.create 1 and seen=ref[]in
  let observe stage=if stage="observe"||stage="canonical"then (Gc.full_major();Gc.full_major();seen:=(stage,Weak.check weak 0)::!seen)in
  if before then F.leaf_hook:=observe else S.leaf_hook:=observe;
  let invoke()=let owner=make_object Null in Weak.set weak 0(Some owner);
   ignore((if before then Old.io_source else Current.io_source)~write:false owner)in
  invoke();Gc.full_major();Gc.full_major();List.rev !seen,Weak.check weak 0 in
 let a=weak_source true and b=weak_source false in
 require "source owner Weak phases"(a=b);require "source releases consumed owner"(not(snd b));
 F.leaf_hook:=(fun _->());S.leaf_hook:=(fun _->());
 let callback_lifetimes before=
  let object_weak=Weak.create 1 and thread_weak=Weak.create 1 and keep=ref None in
  let prepare()=let th=make_thread()and owner=make_object(PipeR(make_pipe "retained"))in
   Weak.set object_weak 0(Some owner);Weak.set thread_weak 0(Some th);
   if before then (ignore(Old.io_effects th owner ~write:false ~send ~retry);keep:=Some(Old.raw_buffer());Old.clear_callbacks())
   else (ignore(Current.io_effects th owner ~write:false ~send ~retry);keep:=Some(Current.raw_buffer());Current.clear_callbacks())in
  prepare();Gc.full_major();Gc.full_major();
  let during=Weak.check object_weak 0,Weak.check thread_weak 0 in
  ignore(Sys.opaque_identity(Option.get !keep));keep:=None;Gc.full_major();Gc.full_major();
  during,(Weak.check object_weak 0,Weak.check thread_weak 0)in
 let a=callback_lifetimes true and b=callback_lifetimes false in
 require "buffer captures only original live owners"(a=b&&a=((true,false),(false,false)));
 F.read_hook:=None;S.read_hook:=None;F.write_hook:=None;S.write_hook:=None;F.send_hook:=None;S.send_hook:=None;
 let null=make_object Null and zero=make_object Zero in
 require "real null read"(Lwt.state(Old.obj_read th null 0 17)=Lwt.Return 0&&Lwt.state(Current.obj_read th null 0 17)=Lwt.Return 0);
 require "real null write"(Lwt.state(Old.obj_write th null text)=Lwt.Return(String.length text)&&Lwt.state(Current.obj_write th null text)=Lwt.Return(String.length text));
 F.stages:=[];S.stages:=[];
 require "real zero read"(Lwt.state(Old.obj_read th zero 0 17)=Lwt.Return 17&&Lwt.state(Current.obj_read th zero 0 17)=Lwt.Return 17);
 require "real memory effect order"(!F.stages= !S.stages);
 Printf.printf "PASS: actual I/O root inputs/objects, preparation/fault phases, labelled partials, ten original closed assertions, live callbacks, exact promises/context/cancellation and real checked null/zero I/O.\n"
