(* Native handles and primitive strings/Buffers/Lwt for checked HTTP actions. *)
module P = Pinbox_protocol
let native : Buffer.t P.intrinsics = {
  P.native_length=String.length; native_get=String.get; native_sub=String.sub;
  native_parse=int_of_string_opt; native_code=Char.code;native_chr=Char.chr; native_decimal=string_of_int; native_buffer=Buffer.create;
  native_append=(fun buffer text->Buffer.add_string buffer text;buffer);
  native_byte=(fun buffer byte->Buffer.add_char buffer byte;buffer);
  native_contents=Buffer.contents;native_size=Buffer.length;
  native_clear=(fun buffer->Buffer.clear buffer;buffer);
}
let rec query_with native failure = function
  | P.Query_done value -> value
  | P.Query_bad message -> raise(failure message)
  | action -> query_with native failure (P.query_step native action)
let find_sub text needle position = query_with native (fun message->Failure message) (P.Query_find(text,needle,position,(fun found->P.Query_done found)))
let expected buffer = query_with native (fun message->Failure message) (P.expected native buffer (fun found->P.Query_done found))
type ('stack,'flow) operations = {
  allowed:string->int->bool;stack:unit->'stack option;
  connect:'stack->string->int->('flow,string)result Lwt.t;
  write:'flow->string->(unit,string)result Lwt.t;
  read:'flow->P.read_result Lwt.t;close:'flow->unit Lwt.t;
}
let exchange_with native ops failure address host port token meth path body =
  let rec collect = function
    | P.Collect_done -> Lwt.return_unit
    | P.Collect_bad message -> raise(failure message)
    | P.Collect_read(flow,next) -> Lwt.bind (ops.read flow) (fun result->collect(next result))
    | action -> collect(query_with native failure (P.collect_step native action))
  in
  let rec run = function
    | P.Protocol_bad message -> raise(failure message)
    | P.Protocol_allowed(address,port,next) -> run(next(ops.allowed address port))
    | P.Protocol_stack next -> run(next(ops.stack()))
    | P.Protocol_connect(stack,address,port,next) -> Lwt.bind (ops.connect stack address port)
        (fun result->run(next(match result with Ok flow->P.Inl flow|Error error->P.Inr error)))
    | P.Protocol_finalize(flow,body) -> Lwt.finalize (fun()->run(body())) (fun()->ops.close flow)
    | P.Protocol_write(flow,text,next) -> Lwt.bind (ops.write flow text)
        (fun result->run(next(match result with Ok()->P.Inl true|Error error->P.Inr error)))
    | P.Protocol_collect(flow,buffer) ->
        let reading=collect(P.Collect_more(flow,buffer)) in
        Lwt.map (fun()->query_with native failure(P.decode native buffer)) reading
  in run(P.exchange native address host port token meth path body)
let operations : (Net.t,Net.flow) operations = {
  allowed=(fun address port-> !Net.allowed address port);stack=(fun()-> !Net.stack);
  connect=(fun stack address port->stack.Net.connect address port);
  write=(fun flow text->flow.Net.write text);
  read=(fun flow->Lwt.map(function `Data text->P.Read_data text|`Eof->P.Read_eof|`Error error->P.Read_error error)(flow.Net.read()));
  close=(fun flow->flow.Net.close());
}
let exchange failure (ib:Pinbox_config.inbox) meth path body =
  exchange_with native operations failure ib.addr ib.host ib.port ib.token meth path body

type ('duration,'reply) race_operations={
 sleep:'duration->unit Lwt.t;exchange:unit->'reply Lwt.t;
}
let timer_native : (float,int64)P.race_intrinsics={
 P.native_duration=(fun timeout->Int64.of_float(timeout*.1e9));
 native_timeout_format=Printf.sprintf "%.0f";
}
let call_with ?(pick=Lwt.pick) native ops failure timeout=
 let rec run=function
 |P.Race_sleep(duration,next)->
   let timer=Lwt.bind(ops.sleep duration)(fun()->run(P.timer_complete native timeout))in
   run(next timer)
 |P.Race_exchange next->run(next(ops.exchange()))
 |P.Race_pick pending->pick pending
 |P.Race_bad message->raise(failure message)
 in run(P.call_start native timeout)
