(* Response callback immediately before 34b9abb (e6c973f), with only
   codec/string/format primitives injected. Both text fields were read before
   the existing Source json_error helper performed any decimal formatting.
   Invocation is unwrapped; only map is allowed to protect callback failures. *)
module P=Pinbox_protocol
exception Syntax
exception Unexpected of string
let checked=ref 0
let show=function Syntax->"syntax"|Unexpected m->"unexpected:"^m|Failure m->"failure:"^m|Lwt.Canceled->"canceled"|exn->Printexc.to_string exn
type delivery=Return|Throw|Fail|Delay|Delay_fail
let run ?fault ?(syntax=false) ?(unexpected=false) original delivery status body=
 let events=ref [] and serial=ref 0 in
 let emit name args=events:=(name,args)::!events;let i= !serial in incr serial;
  if fault=Some i then raise(Unexpected name)in
 let parse text=emit "parse"[text];if unexpected then raise(Unexpected "parser");if syntax then raise Syntax;
  try Pinbox.parse_json text with Pinbox.Failed _->raise Syntax in
 let error text=emit "error-object"[text];Pinbox.Obj["error",Pinbox.Str text]in
 let trim text=emit "trim"[text];String.trim text in
 let text field json=emit "text"[field];Pinbox.text field json in
 let decimal status=emit "decimal"[string_of_int status];string_of_int status in
 let native:Pinbox.json P.reply_intrinsics={
  P.native_reply_decode=(fun body->try Some(parse body)with Syntax->None);
  native_reply_error=error;native_reply_trim=trim;native_reply_text=text;native_reply_decimal=decimal;
 }in
 let response()=emit "call"[];match delivery with
 |Return->Lwt.return(status,body)|Throw->raise(Unexpected "call throw")|Fail->Lwt.fail(Unexpected "call fail")
 |Delay->Lwt.map(fun()->emit "call completion"[];status,body)(Lwt.pause())
 |Delay_fail->Lwt.bind(Lwt.pause())(fun()->emit "call completion"[];Lwt.fail(Unexpected "call fail"))in
 let old_callback(status,body)=
  let json=try parse body with Syntax->error(trim body)in
  if status>=200 && status<300 then Ok json else
  let why=text "error"json in
  let next=text "next"json in
  Error((if why=""then "the inbox answered "^decimal status else why)^
    (if next=""then ""else "\nnext: "^next))in
 let new_callback(status,body)=match P.json_reply native status body with P.Inl json->Ok json|P.Inr message->Error message in
 let invoked=try `Promise(Lwt.map(if original then old_callback else new_callback)(response()))with exn->`Throw(show exn)in
 let result=match invoked with `Throw e->`Throw e|`Promise promise->`Promise(try `Value(Lwt_main.run promise)with exn->`Error(show exn))in
 result,List.rev !events
let compare ?fault ?syntax ?unexpected delivery status body=
 let expected=run ?fault ?syntax ?unexpected true delivery status body in
 let actual=run ?fault ?syntax ?unexpected false delivery status body in
 incr checked;if expected<>actual then begin
  let dump(result,events)=Printf.eprintf "phase %s\n"(match result with `Throw e->"throw:"^e|`Promise(`Error e)->"failed:"^e|`Promise(`Value(Ok _))->"ok"|`Promise(`Value(Error e))->"error:"^e);
   List.iter(fun(name,args)->Printf.eprintf "%s %s\n"name(String.concat ","(List.map(Printf.sprintf "%S")args)))events in
  Printf.eprintf "reply completion mismatch #%d\n" !checked;dump expected;dump actual;failwith "reply completion differs"end
let ()=
 (* Explicit order and fault oracle: empty error requires status formatting,
    but next must be read first. A next-field failure must suppress decimal. *)
 List.iter(fun delivery->
  let body="{\"error\":\"\",\"next\":\"retry\"}"in
  compare delivery 503 body;
  List.iter(fun original->
   let _,events=run original delivery 503 body in
   let relevant=List.filter(fun(name,_)->name="text"||name="decimal")events in
   if relevant<>["text",["error"];"text",["next"];"decimal",["503"]]then failwith "next must precede decimal";
   let next_index=let rec find i=function ("text",["next"])::_->i|_::rest->find(i+1)rest|[]->failwith "missing next"in find 0 events in
   let _,failed=run ~fault:next_index original delivery 503 body in
   if List.exists(fun(name,_)->name="decimal")failed then failwith "decimal ran after next failed";
   compare ~fault:next_index delivery 503 body
  )[true;false]
 )[Return;Delay];
 List.iter(fun delivery->List.iter(fun status->List.iter(fun body->List.iter(fun(syntax,unexpected)->
  compare ~syntax ~unexpected delivery status body;
  let _,events=run ~syntax ~unexpected true delivery status body in
  for fault=0 to List.length events do compare ~fault ~syntax ~unexpected delivery status body done
 )[false,false;true,false;false,true])
 ["{}";"null";"[]";"invalid";" \tbad\n";"{\"error\":\"bad\",\"next\":\"retry\"}";"{\"error\":42,\"next\":true}"])
 [min_int;-1;0;199;200;204;299;300;400;500;max_int])
 [Return;Throw;Fail;Delay;Delay_fail];
 List.iter(fun original->
  (match fst(run ~unexpected:true original Return 200 "{}")with `Promise(`Error _)->()|_->failwith "callback error escaped map");
  (match fst(run original Throw 200 "{}")with `Throw _->()|_->failwith "call invocation newly protected");
  (match fst(run ~syntax:true original Return 200 "bad")with `Promise(`Value(Ok _))->()|_->failwith "syntax failure did not use fallback")
 )[true;false];
 Printf.printf "PASS: %d inbox JSON fallback/status/error/string/format/fault and unwrapped map-phase comparisons match original OCaml.\n" !checked
