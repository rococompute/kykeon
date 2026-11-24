open Lwt.Infix
module T=Workspace_exchange_trace
module O=Ocaml_workspace_exchange_reference
module A=Workspace_exchange_adapter
module P=Workspace_exchange
type implementation=Original|Frozen|Source
let native ops={P.port=ops.A.port;host=ops.host;allowed=ops.allowed;stack=ops.stack;
 connect=ops.connect;cleanup=ops.cleanup;encode=ops.encode;create=ops.create;length=ops.length;
 put=ops.put;contents=ops.contents;write=ops.write;read=ops.read;substring=ops.substring;
 get_byte=ops.get;byte=ops.byte_value;decode=ops.decode}
let exchange implementation ops workspace fields=match implementation with
 |Original->O.exchange workspace fields
 |Frozen->A.run ops workspace fields
 |Source->P.run(native ops)workspace fields
let checked=ref 0
let observe f=try Ok(f())with e->Error(Printexc.to_string e)
let view promise=match Lwt.state promise with Lwt.Return _->"return"|Lwt.Fail e->"fail:"^Printexc.to_string e|Lwt.Sleep->"sleep"
let operations ()={A.port=(fun(w:T.workspace)->w.port);host=(fun(w:T.workspace)->w.host);
 allowed=(fun h p-> !(T.Net.allowed)h p);stack=(fun()-> !(T.Net.stack));connect=(fun(s:T.stack)h p->s.connect h p);
 cleanup=(fun(f:T.flow)->f.close);encode=T.encode;create=T.Buffer.create;length=T.String.length;put=T.put_int;contents=T.Buffer.contents;
 write=(fun(f:T.flow)s->f.write s);read=(fun(f:T.flow)->f.read());substring=T.String.sub;get=String.get;byte_value=T.Char.code;decode=T.decode}
let wire fields=let body=Workspace_protocol_adapter.encode fields in let h=Buffer.create 4 in Workspace_protocol_adapter.put_int h(String.length body);Buffer.contents h^body
let chunks_of text cuts=
 let rec go offset=function []->[ `Data(String.sub text offset(String.length text-offset))]
 |n::tail->let n=min n(String.length text-offset)in `Data(String.sub text offset n)::go(offset+n)tail in go 0 cuts
let run ?fault ?(fault_kind=0) ?(allowed=true) ?(stack=true) ?(connect_error=false) ?(write_error=false)
 ?(connect_mode=0) ?(write_mode=0) ?(read_mode=0) ?(close_mode=0) ?(mutation=0) ?(cancel=false)
 ?(chunks=[`Data(wire["ok";"one";"two"])]) ?(fields=["request";"token"]) ?(quiet=false) implementation=
 T.reset();T.enabled:=not quiet;
 let workspace={T.host="before";port=(-7);token="cap";root="/root";lock=Lwt_mutex.create();marker=Bytes.create 0}in
 let pending=ref[]and reads=ref 0 and closes=ref[]and writes=ref[] in
 let chunks=ref chunks in let error=Bytes.to_string(Bytes.of_string"original error")in
 let perform name mode compute=
  T.emit(name^".start");let finish()=T.emit(name^".finish");compute()in
  let promise=match mode with 0->Lwt.return(finish())|1->Lwt.pause()>|=finish|2->Lwt.fail(Failure(name^" failed"))
   |3->failwith(name^" threw")|4->Lwt.pause()>>=fun()->T.emit(name^".reject");Lwt.fail(Failure(name^" rejected"))|_->fst(Lwt.task())in
  pending:=(name,(fun()->view promise))::!pending;promise in
 let close label()=closes:=label::!closes;
  if mutation=5 then Bytes.set(Bytes.unsafe_of_string error)0 'x';
  (if mutation=6 then match !(T.last_decoded)with Some(_::value::_)when String.length value>0->Bytes.set(Bytes.unsafe_of_string value)0 'x'|_->());
  perform label close_mode(fun()->())in
 let flow={T.read=(fun()->let n= !reads in incr reads;
  perform("read:"^string_of_int n)read_mode(fun()->match !chunks with []->`Eof|head::tail->chunks:=tail;head));
  write=(fun text->writes:=text::!writes;perform"write"write_mode(fun()->if write_error then Error error else Ok()));close=close"close"}in
 T.Net.allowed:=(fun host port->T.emit(Printf.sprintf"allowed:%s:%d"host port);
  if mutation=1 then begin workspace.host<-"after";workspace.port<-19 end;allowed);
 let network={T.connect=(fun host port->perform(Printf.sprintf"connect:%s:%d"host port)connect_mode(fun()->
  if mutation=2 then flow.close<-close"replacement-close";
  if connect_error then Error error else Ok flow));marker=Bytes.create 0}in
 T.Net.stack:=(if stack then Some network else None);
 T.state:=(fun()->Marshal.to_string(workspace.host,workspace.port,!reads,!closes,List.length !writes)[]);
 T.hook:=(fun event->if mutation=3 && String.starts_with ~prefix:"encode:"event then flow.close<-close"replacement-close"
  else if mutation=4 && event="contents"then flow.write<-(fun text->writes:=text::!writes;perform"replacement-write"write_mode(fun()->Ok()))
  else if mutation=7 && String.starts_with ~prefix:"code:"event then Option.iter(fun header->Bytes.set(Bytes.unsafe_of_string header)3 '\000')!(T.last_header));
 T.fault:=fault;T.inject:=(fun()->match fault_kind with 0->raise T.Fault|1->failwith"exchange injected"|_->invalid_arg"exchange injected");
 let ops=operations()in
 let result=Lwt.with_value T.context(Some 42)(fun()->match try `Promise(exchange implementation ops workspace fields)with e->`Thrown(Printexc.to_string e)with
  |`Thrown e->"throw",Error e
  |`Promise promise->let phase=view promise in
   if cancel||connect_mode=5||write_mode=5||read_mode=5||close_mode=5 then Lwt.cancel promise;
   phase,Lwt.with_value T.context(Some 99)(fun()->observe(fun()->Lwt_main.run promise)))in
 let tail_alias=match snd result,!(T.last_decoded)with Ok fields,Some(_::tail)->Some(fields==tail)|_->None in
 result,List.rev !(T.events),workspace.host,workspace.port,!reads,List.rev !closes,List.rev !writes,List.rev_map(fun(name,f)->name,f())!pending,tail_alias
let check ?fault ?fault_kind ?allowed ?stack ?connect_error ?write_error ?connect_mode ?write_mode ?read_mode ?close_mode ?mutation ?cancel ?chunks ?fields ?quiet()=
 let old=run ?fault ?fault_kind ?allowed ?stack ?connect_error ?write_error ?connect_mode ?write_mode ?read_mode ?close_mode ?mutation ?cancel ?chunks ?fields ?quiet Original in
 let frozen=run ?fault ?fault_kind ?allowed ?stack ?connect_error ?write_error ?connect_mode ?write_mode ?read_mode ?close_mode ?mutation ?cancel ?chunks ?fields ?quiet Frozen in
 let fresh=run ?fault ?fault_kind ?allowed ?stack ?connect_error ?write_error ?connect_mode ?write_mode ?read_mode ?close_mode ?mutation ?cancel ?chunks ?fields ?quiet Source in
 incr checked;if old<>fresh||frozen<>fresh then begin
  Printf.eprintf"Workspace exchange mismatch #%d fault=%s mutation=%d\n" !checked(match fault with None->"none"|Some n->string_of_int n)(Option.value mutation~default:0);
  let orv,oe,_,_,_,_,_,_,_=old and nrv,ne,_,_,_,_,_,_,_=fresh in
  let render(phase,result)=phase^":"^(match result with Ok fields->String.concat"|"fields|Error e->e)in Printf.eprintf"old=%s new=%s\n"(render orv)(render nrv);
  let rec first i l r=match l,r with a::aa,b::bb when a=b->first(i+1)aa bb|a::_,b::_->Printf.eprintf"event %d old=%S new=%S\n"i a b|_->Printf.eprintf"event lengths %d/%d\n"(List.length oe)(List.length ne)in first 0 oe ne;failwith"exchange differs"end
let[@inline never] retained_connection implementation=
 T.reset();T.enabled:=false;
 let workspace={T.host="weak";port=1;token="cap";root="/root";lock=Lwt_mutex.create();marker=Bytes.make(1024*1024)'w'}in
 let raw,wake=Lwt.task()in
 let stack={T.connect=(fun _ _->raw);marker=Bytes.make(1024*1024)'s'}in
 let weak_workspace=Weak.create 1 and weak_stack=Weak.create 1 in
 Weak.set weak_workspace 0(Some workspace);Weak.set weak_stack 0(Some stack);
 T.Net.allowed:=(fun _ _->true);T.Net.stack:=Some stack;
 let promise=exchange implementation (operations()) workspace ["request"]in
 T.Net.stack:=None;weak_workspace,weak_stack,promise,wake
let[@inline never] retained_cleanup implementation=
 T.reset();T.enabled:=false;T.track_slices:=true;
 let close,wake=Lwt.task()in let chunk=wire["ok"]^String.make(2*1024*1024)'j'in
 let chunks=ref[chunk]in
 let flow={T.read=(fun()->match !chunks with []->Lwt.return`Eof|head::tail->chunks:=tail;Lwt.return(`Data head));
  write=(fun _->Lwt.return(Ok()));close=(fun()->close)}in
 T.Net.allowed:=(fun _ _->true);T.Net.stack:=Some{T.connect=(fun _ _->Lwt.return(Ok flow));marker=Bytes.create 0};
 let workspace={T.host="weak";port=1;token="cap";root="/root";lock=Lwt_mutex.create();marker=Bytes.create 0}in
 let promise=exchange implementation (operations()) workspace ["request"]in
 T.Net.stack:=None;let weak= !(T.slices)in T.slices:=[];T.track_slices:=false;promise,wake,weak
let retention_regressions ()=
 let connections=List.map retained_connection [Original;Frozen;Source]in
 Gc.full_major();Gc.full_major();
 List.iter(fun(workspace,stack,promise,wake)->
  if Weak.check workspace 0||Weak.check stack 0 then
    failwith "pending exchange retained unrelated workspace or stack";
  Lwt.wakeup wake(Error"finished");
  ignore(observe(fun()->Lwt_main.run promise)))connections;
 (* Each probe owns an independent pending buffer and captured close callback. *)
 let cleanups=List.map retained_cleanup [Original;Frozen;Source]in
 Gc.full_major();Gc.full_major();
 List.iter(fun(promise,wake,weak)->
  if weak=[]then failwith "surplus slice probe did not run";
  if List.exists(fun value->Weak.check value 0)weak then failwith "cleanup retained consumed pending surplus";
  Lwt.wakeup wake();ignore(Lwt_main.run promise))cleanups;
 Printf.printf "PASS: pending exchange handle/stack and cleanup-surplus Weak/GC regressions match original\n"
let finalize_contracts()=
 let marker=Invalid_argument(Bytes.to_string(Bytes.of_string"exact cleanup fault"))in
 let spot source mode=
  let key=Lwt.new_key()and phases=ref[]in
  let note phase=phases:=(phase,Lwt.get key)::!phases in
  let raw_closed,wake=Lwt.task()in
  let replies=ref[`Data(wire["ok";"response"])]in
  let flow={T.read=(fun()->let reply=List.hd !replies in replies:=List.tl !replies;Lwt.return reply);
   write=(fun _->Lwt.return(Ok()));close=(fun()->assert false)}in
  let ops={(operations())with A.cleanup=(fun flow'->
   if flow'!=flow then failwith"changed flow ownership";
   note "acquire";if mode=0 then raise marker;
   fun()->note"cleanup";raw_closed);
   encode=(fun fields->note"body";if mode=1 then raise marker;T.encode fields)}in
  let action=P.Exchange_finalize(flow,P.body_start ["request"])in
  let begin_()=if source then P.run_action(native ops)action else A.exchange ops action in
  let result=
   match try `Promise(Lwt.with_value key(Some 67)begin_)with error when error==marker->`Throw with
   |`Throw->`Throw
   |`Promise promise->
    if not(Lwt.is_sleeping promise)then failwith"finalizer skipped pending close";
    Lwt.with_value key(Some 92)(fun()->if mode=2 then Lwt.wakeup_exn wake marker else Lwt.wakeup wake());
    match Lwt.state promise with Lwt.Fail error when error==marker->`Reject|_->`Wrong in
  result,List.rev !phases in
 List.iter(fun mode->
  let frozen=spot false mode and fresh=spot true mode in
  let expected=if mode=0 then `Throw,["acquire",Some 67]
   else `Reject,["acquire",Some 67;"body",Some 67;"cleanup",Some 67]in
  incr checked;if frozen<>expected||fresh<>frozen then
   failwith"workspace finalize getter/body/cleanup changed phase, context or exception identity"
 )[0;1;2];
 print_endline "PASS: close acquisition precedes finalize body, with exact synchronous and delayed exception identity."
let ()=
 List.iter(fun allowed->List.iter(fun stack->List.iter(fun connect_error->List.iter(fun write_error->for mutation=0 to 7 do
  check ~allowed ~stack ~connect_error ~write_error ~mutation()
 done)[false;true])[false;true])[false;true])[false;true];
 for connect_mode=0 to 5 do for write_mode=0 to 5 do for read_mode=0 to 5 do
  check ~connect_mode ~write_mode ~read_mode()
 done done done;
 for close_mode=0 to 5 do List.iter(fun connect_error->List.iter(fun write_error->check ~close_mode ~connect_error ~write_error())[false;true])[false;true]done;
 let responses=[[];["ok"];["ok";"data"];["error";"why";"ignored"];["error"];["bad"];["ok";"\000\255"]]in
 List.iter(fun response->let raw=wire response in List.iter(fun cuts->List.iter(fun read_mode->check ~chunks:(chunks_of raw cuts)~read_mode())[0;1])
  [[];[0];[1;1;1;1];[4];[5;0;1];List.init(String.length raw)(fun _->1)])responses;
 List.iter(fun chunks->check ~chunks();check ~chunks ~read_mode:1())
 [ [];[`Eof];[`Error"ignored"];[`Data"\000"];[`Data"\000\000\000\000"];[`Data"\255\255\255\255"];[`Data(wire["ok"]^"surplus")];[`Data"";`Data"";`Data(wire["ok"])]];
 for mutation=0 to 7 do List.iter(fun read_mode->let _,events,_,_,_,_,_,_,_=run ~mutation ~read_mode Original in
  for fault_kind=0 to 2 do for fault=0 to List.length events do check ~fault ~fault_kind ~mutation ~read_mode()done done
 )[0;1]done;
 List.iter(fun mode->check ~cancel:true ~connect_mode:mode~write_mode:mode~read_mode:mode())[0;1];
 check ~read_mode:1 ~quiet:true ~chunks:(List.init 100000(fun _->`Data"")@[ `Data(wire["ok"])])();
 let large=wire["ok"]in
 List.iter(fun delta->check ~quiet:true ~chunks:[`Data(large^String.make(Workspace_exchange.pending_limit-String.length large+delta)'j')]())[-1;0;1];
 List.iter(fun value->let h=Buffer.create 4 in Workspace_protocol_adapter.put_int h value;check ~chunks:[`Data(Buffer.contents h)]())
 [0;1;Workspace_exchange.frame_limit;Workspace_exchange.frame_limit+1;0xffffffff;-1];
 retention_regressions();finalize_contracts();
 let random=Random.State.make[|0x455843;1729|]in
 for _=1 to 3000 do
  let value()=String.init(Random.State.int random 80)(fun _->Char.chr(Random.State.int random 256))in
  let fields=List.init(Random.State.int random 8)(fun _->value())in
  let response=(if Random.State.bool random then "ok"else"error")::List.init(Random.State.int random 5)(fun _->value())in
  let packet=wire response in let cuts=List.init(Random.State.int random 15)(fun _->Random.State.int random 10)in
  check ~fields ~chunks:(chunks_of packet cuts)~read_mode:(Random.State.int random 2)~mutation:(Random.State.int random 8)()
 done;
 for n=0 to 65535 do let header=Buffer.create 4 in Workspace_protocol_adapter.put_int header n;let text=Buffer.contents header in
  let expected=ref 0 in String.iter(fun c->expected:=(!expected lsl 8)lor Char.code c)text;
  let actual=Workspace_exchange.header_word {Workspace_exchange.get=String.get;byte_value=Char.code}text in
  if actual<> !expected then failwith "header word decode differs";incr checked
 done;
 check ~quiet:true ~fields:(List.init 32769(fun _->""))();
 check ~quiet:true ~fields:[String.make(Workspace_exchange.frame_limit+1)'x']~mutation:3();
 Printf.printf"PASS: %d workspace exchange wire/handle/callback/finalize/fault/cancellation/phase cases matched\n" !checked
