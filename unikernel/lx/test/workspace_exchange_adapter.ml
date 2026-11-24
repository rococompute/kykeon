(* Native promise scopes, flow callbacks and individual string/Buffer/ref
   primitives. Protocol callbacks invoke the checked workspace codec. *)
open Lwt.Infix
module P=Workspace_exchange
type('w,'s,'f,'b)operations={port:'w->int;host:'w->string;allowed:string->int->bool;stack:unit->'s option;
 connect:'s->string->int->('f,string)result Lwt.t;cleanup:'f->(unit->unit Lwt.t);
 encode:string list->string;create:int->'b;length:string->int;put:'b->int->unit;contents:'b->string;
 write:'f->string->(unit,string)result Lwt.t;read:'f->[ `Data of string|`Eof|`Error of string]Lwt.t;
 substring:string->int->int->string;get:string->int->char;byte_value:char->int;decode:string->string list}
type pending={mutable text:string}
let rec exactly ops pending=function
 |P.Exact_pending next->exactly ops pending(next pending.text)
 |P.Exact_length(text,next)->exactly ops pending(next(ops.length text))
 |P.Exact_substring(text,offset,size,next)->exactly ops pending(next(ops.substring text offset size))
 |P.Exact_set(text,next)->pending.text<-text;exactly ops pending(next())
 |P.Exact_read(flow,next)->ops.read flow >>=fun reply->exactly ops pending(next(match reply with `Data text->P.Read_chunk text|_->P.Read_ended))
 |P.Exact_again(flow,wanted)->exactly ops pending(P.exact_start flow wanted)
 |P.Exact_return text->Lwt.return text|P.Exact_failed message->Lwt.fail_with message
let rec response ops=function
 |P.Response_decode(text,next)->response ops(next(ops.decode text))
 |P.Response_return fields->fields|P.Response_failed message->failwith message
let receive ops flow=
 let pending={text=""}in
 exactly ops pending(P.exact_start flow P.four) >>=fun header->
 match P.frame_selection(P.header_word {P.get=ops.get;byte_value=ops.byte_value}header)with
 |P.Frame_failed message->Lwt.fail_with message
 |P.Frame_read size->exactly ops pending(P.exact_start flow size)>|=fun text->response ops(P.response_start text)
let rec body ops flow=function
 |P.Body_encode(fields,next)->body ops flow(next(ops.encode fields))
 |P.Body_buffer(capacity,next)->body ops flow(next(ops.create capacity))
 |P.Body_length(text,next)->body ops flow(next(ops.length text))
 |P.Body_put(buffer,value,next)->ops.put buffer value;body ops flow(next())
 |P.Body_contents(buffer,next)->body ops flow(next(ops.contents buffer))
 |P.Body_write(text,next)->ops.write flow text >>=fun result->body ops flow(next(match result with Ok()->None|Error error->Some error))
 |P.Body_receive->receive ops flow|P.Body_failed message->Lwt.fail_with message
let rec exchange ops=function
 |P.Exchange_port(workspace,next)->exchange ops(next(ops.port workspace))
 |P.Exchange_host(workspace,next)->exchange ops(next(ops.host workspace))
 |P.Exchange_allowed(host,port,next)->exchange ops(next(ops.allowed host port))
 |P.Exchange_stack next->exchange ops(next(ops.stack()))
 |P.Exchange_connect(stack,host,port,next)->ops.connect stack host port >>=fun result->exchange ops(next(match result with Ok flow->P.Inl flow|Error error->P.Inr error))
 |P.Exchange_finalize(flow,program)->Lwt.finalize(fun()->body ops flow program)(ops.cleanup flow)
 |P.Exchange_failed message->Lwt.fail_with message|P.Exchange_raise message->failwith message
let run ops workspace fields=exchange ops(P.exchange_start workspace fields)
