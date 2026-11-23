module O=Ocaml_shell_runtime_full_reference
let value promise=match Lwt.state promise with Lwt.Return value->value|_->failwith "expected immediate host-fake promise"
let run original=
 let pending,_=Lwt.task()in let received=ref None in
 let action ~cwd:_ _ ~stdin=Lwt.map(fun text->received:=Some text;Some(0,"",""))(stdin())in
 let text,closed=if original then
  let io=O.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action()in
  let result=O.external_ io["probe"]~stdin:(fun()->pending){O.o=(fun _->Lwt.return_unit);e=(fun _->Lwt.return_unit)}in
  if value result<>0 then failwith "original external status changed";
  Option.get !received,value(O.closed_channel.input 1)
 else
  let io=Shell.make_io ~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action()in
  let result=Shell.external_ io["probe"]~stdin:(fun()->pending){Shell.o=(fun _->Lwt.return_unit);e=(fun _->Lwt.return_unit)}in
  if value result<>0 then failwith "production external status changed";
  Option.get !received,value(Shell.closed_channel.input 1)
 in
 if text<>""||closed<>""||(match Lwt.state pending with Lwt.Fail Lwt.Canceled->false|_->true)then failwith "timeout payload/cancellation changed";
 text==closed
module A=Shell_runtime_adapter
exception Token
let key=Lwt.new_key()
let reference sleep map_empty input()=
 let promise=input()in match Lwt.state promise with
 |Lwt.Return _|Lwt.Fail _->promise
 |Lwt.Sleep->Lwt.pick[promise;map_empty(sleep 200_000_000L)]
let provider_case source input_mode timer_mode ending=
 let events=ref[]in let record name=events:=(name,Lwt.get key):: !events in
 let input_payload=Bytes.to_string(Bytes.of_string "input")and mapped_payload=Bytes.to_string(Bytes.of_string "mapped")in
 let ip,iw=Lwt.task()and tp,tw=Lwt.task()in
 Lwt.on_cancel ip(fun()->record "cancel input");Lwt.on_cancel tp(fun()->record "cancel timer");
 let resolve promise wake mode payload=if mode=0 then Lwt.wakeup wake payload else if mode=1 then Lwt.wakeup_exn wake Token else ignore promise in
 resolve ip iw input_mode input_payload;resolve tp tw timer_mode();
 let mapped=ref None in
 let input()=record "input";ip in
 let sleep duration=record "sleep";if duration<>200_000_000L then failwith "timeout changed";tp in
 let map_empty given=record "map";if given!=tp then failwith "mapper timer promise copied";
  let result=Lwt.map(fun()->record "mapper";mapped_payload)given in mapped:=Some result;result in
 let result=Lwt.with_value key(Some 41)(fun()->if source then A.prompt_input sleep map_empty input()else reference sleep map_empty input())in
 let view promise=match Lwt.state promise with
 |Lwt.Return text->`Value(text,text==input_payload,text==mapped_payload)
 |Lwt.Fail error->`Error(Printexc.to_string error,error==Token)|Lwt.Sleep->`Sleep in
 let snapshot()=view result,result==ip,Option.fold~none:false~some:(fun mapped->result==mapped)!mapped,List.rev !events in
 let before=snapshot()in
 Lwt.with_value key(Some 99)(fun()->
  if ending=0&&Lwt.is_sleeping tp then Lwt.wakeup tw()
  else if ending=1&&Lwt.is_sleeping ip then Lwt.wakeup iw input_payload
  else if ending=2 then Lwt.cancel result);
 let after=snapshot()in Lwt.cancel result;before,after,snapshot()
let weak value=let handle=Weak.create 1 in Weak.set handle 0(Some value);fun()->Weak.check handle 0
let[@inline never] prepare_providers source=
 let input,_=Lwt.task()and timer,_=Lwt.task()in
 let input_token=Bytes.create 2048 and sleep_token=Bytes.create 2048 and provider_token=Bytes.create 2048 and mapper_token=Bytes.create 2048 in
 let wi=weak input_token and ws=weak sleep_token and wp=weak provider_token and wm=weak mapper_token in
 let read()=ignore(Sys.opaque_identity input_token);input in
 let sleep _=ignore(Sys.opaque_identity sleep_token);timer in
 let map_empty timer=ignore(Sys.opaque_identity provider_token);Lwt.map(fun()->ignore(Sys.opaque_identity mapper_token);"")timer in
 let result=if source then A.prompt_input sleep map_empty read()else reference sleep map_empty read()in
 wi,ws,wp,wm,result
let provider_contracts()=
 for input=0 to 2 do for timer=0 to 2 do for ending=0 to 2 do
  if provider_case false input timer ending<>provider_case true input timer ending then failwith "mapper/promise/context/cancel relation changed"
 done done done;
 List.iter(fun source->let wi,ws,wp,wm,result=prepare_providers source in
  Gc.full_major();Gc.full_major();
  if(wi(),ws(),wp(),wm())<>(false,false,false,true)then failwith "prompt retains providers or drops pending mapper";
  Lwt.cancel result;Gc.full_major();Gc.full_major();
  if wi()||ws()||wp()||wm()then failwith "prompt retains mapper after cancel";
  ignore(Sys.opaque_identity result)
 )[false;true];
 Printf.printf "PASS: 27 typed mapper/promise/payload/context/cancellation and sensitive provider/mapper Weak contracts match native prompt scopes.\n%!"
let ()=
 provider_contracts();
 let old=run true and current=run false in
 let expected=match Sys.backend_type with Sys.Native->true|Sys.Bytecode->false|Sys.Other _->old in
 if old<>expected then failwith "complete raw-shell alias fixture lost backend sensitivity";
 Printf.printf "public timed-input/closed-channel empty alias: old=%b Source=%b\n%!"old current;
 if old<>current then failwith "public timed-input literal lost original Shell compilation-unit alias"
