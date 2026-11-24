open Lwt.Infix
module O=Ocaml_pinbox_protocol_reference
module Frozen=Pinbox_protocol_adapter
module P=Pinbox_protocol
exception Fault of string
let checks=ref 0
let fail message=Failure message
let show= function
 | Failure message->"Failure:"^message | O.Failed message|Pinbox.Failed message->"Failed:"^message
 | Invalid_argument message->"Invalid:"^message | Fault message->"Fault:"^message
 | Lwt.Canceled->"Canceled" | exn->Printexc.to_string exn
let outcome promise=try `Value(Lwt_main.run promise)with exn->`Error(show exn)
let capture f=try `Value(f())with exn->`Error(show exn)
let same label expected actual=incr checks;if expected<>actual then begin
 Printf.eprintf "pinbox protocol mismatch #%d: %s\n" !checks label;failwith "protocol mismatch"end
let original_expected buffer =
 match O.find_sub(Buffer.contents buffer)"\r\n\r\n"0 with None->None|Some h->
 let head=String.lowercase_ascii(String.sub(Buffer.contents buffer)0 h)in
 List.find_map(fun line->if Cmd.starts_with "content-length:"line then
 int_of_string_opt(String.trim(String.sub line 15(String.length line-15)))|>Option.map(fun n->h+4+n)else None)
 (String.split_on_char '\n'(String.concat ""(String.split_on_char '\r'head)))
let original_decode buffer=
 let raw=Buffer.contents buffer in match O.find_sub raw "\r\n\r\n"0 with
 |None->failwith "the inbox's answer was cut short"
 |Some h->let status=match String.split_on_char ' '(String.sub raw 0(min h(String.length raw)))with
 | _::code::_->Option.value(int_of_string_opt code)~default:0|_->0 in
 let total=match original_expected buffer with Some n->min n(String.length raw)|None->String.length raw in
 status,String.sub raw(h+4)(total-h-4)
let buffer text=let b=Buffer.create(String.length text)in Buffer.add_string b text;b
let test_text text=
 let actual = capture (fun () -> P.expected_buffer Pinbox.protocol_native (buffer text)) in
 same "expected" (capture (fun () -> original_expected (buffer text))) actual;
 same "frozen expected" (capture (fun () -> Frozen.expected (buffer text))) actual;
 same "decode"(capture(fun()->original_decode(buffer text)))(capture(fun()->P.query_with Pinbox.protocol_native fail(P.decode Pinbox.protocol_native(buffer text))))
type timing=Immediate|Rejected|Delayed|Delayed_rejected
let run ?(denied=false) ?(network=true) ?(connect=Ok()) ?(write=Ok()) ?fault ?(timing=Immediate) ?(steps=[]) implementation chunks =
 let events=ref[] and serial=ref 0 and pending=ref chunks in
 let emit name args=events:=(name,args)::!events;let i= !serial in incr serial;
  match fault with Some at when i=at->raise(Fault name)|_->()in
 let promise name value=
  emit name[];let timing=Option.value(List.assoc_opt name steps)~default:timing in match timing with Immediate->Lwt.return value|Rejected->Lwt.fail(Fault(name^" rejected"))
  |Delayed->Lwt.pause()>|=fun()->emit(name^" complete")[];value
  |Delayed_rejected->Lwt.pause()>>=fun()->emit(name^" complete")[];Lwt.fail(Fault(name^" rejected")) in
 let flow:Net.flow={
  write=(fun text->emit "write"[text];promise "written"write);
  read=(fun()->emit "read"[];let value=match !pending with []->`Eof|x::rest->pending:=rest;x in promise "read result"value);
  close=(fun()->promise "close"())}in
 let stack:Net.t={connect=(fun addr port->emit "connect"[addr;string_of_int port];
   promise "connected"(match connect with Error e->Error e|Ok()->Ok flow));
  udp_send=(fun ~src_port:_ _ _ _->assert false);udp_listen=(fun _ _->assert false);local_ip=(fun()->assert false)}in
 Net.allowed:=(fun addr port->emit "allowed"[addr;string_of_int port];not denied);
 Net.stack:=(if network then Some stack else None);
 let ib:Pinbox_config.inbox={host="inbox.local";addr="127.0.0.1";port=8080;token="secret"}in
 let exchange = match implementation with
  | `Original -> O.exchange
  | `Frozen -> Frozen.exchange Pinbox.configuration_failed
  | `Source -> Pinbox.exchange in
 let invoked=try `Promise(exchange ib "POST" "/v1/test" "{\"x\":1}")with exn->`Throw(show exn)in
 let result=match invoked with `Throw e->`Throw e|`Promise p->`Promise(outcome p)in
 result,List.rev !events,!pending
let test_exchange ?denied ?network ?connect ?write ?fault ?timing ?steps chunks=
 let expected=run ?denied ?network ?connect ?write ?fault ?timing ?steps `Original chunks in
 let actual=run ?denied ?network ?connect ?write ?fault ?timing ?steps `Source chunks in
 let frozen=run ?denied ?network ?connect ?write ?fault ?timing ?steps `Frozen chunks in
 same "frozen exchange" frozen actual;
 incr checks;if expected<>actual then begin
  let dump(result,events,_)=Printf.eprintf "phase=%s\n"(match result with `Throw e->"throw:"^e|`Promise(`Error e)->"failed:"^e|`Promise(`Value(n,s))->Printf.sprintf "%d:%S"n s);
   List.iter(fun(name,args)->Printf.eprintf "%s %s\n"name(String.concat ","(List.map(Printf.sprintf "%S")args)))events in
  Printf.eprintf "protocol exchange mismatch #%d\n" !checks;dump expected;dump actual;failwith "exchange mismatch"
 end
let ()=
 List.iter test_text["";"abc";"\r\n\r\n";"HTTP/1.1 200 OK\r\n\r\nbody";
  "HTTP/1.1 200 OK\r\nContent-Length: 3\r\n\r\nabcdef";
  "HTTP/1.1 404 Not Found\r\ncontent-length: invalid\r\nCONTENT-LENGTH: 4\r\n\r\ndata";
  "HTTP/1.1  200 OK\r\nContent-Length: 0\r\n\r\n";
  "HTTP/1.1 0xff OK\r\nContent-Length: -1\r\n\r\nx";
  "HTTP/1.1 200 OK\r\ncon\rtent-\rlength: 2\r\n\r\nxy";
  "HTTP/1.1 200 OK\r\nContent-Length: 4611686018427387903\r\n\r\nx"];
 for a=0 to 255 do for b=0 to 255 do
  let text=String.init 2(function 0->Char.chr a|_->Char.chr b)in
  same "find byte pair"(capture(fun()->O.find_sub text "\r"0))(capture(fun()->Pinbox.find_sub text "\r"0))
 done done;
 List.iter(fun text->List.iter(fun needle->List.iter(fun start->same "find signed start"
  (capture(fun()->O.find_sub text needle start))(capture(fun()->Pinbox.find_sub text needle start)))
 [min_int;-3;-1;0;1;2;3;4;max_int])["";"a";"ab";"\r\n\r\n"])["";"a";"abab";"\r\n\r\n"];
 let headers=["HTTP/1.1 200 OK\r\nContent-Length: 3\r\n\r\nabc";
 "HTTP/1.1 503 Error\r\n\r\nmore";"invalid";"\r\n\r\n";
 "HTTP/1.1 200 OK\r\nContent-Length: -1\r\n\r\na"]in
 List.iter(fun text->
  for cut=0 to String.length text do let chunks=[`Data(String.sub text 0 cut);`Data(String.sub text cut(String.length text-cut));`Eof]in
   List.iter(fun timing->test_exchange ~timing chunks)[Immediate;Delayed];
   List.iter(fun timing->let _,events,_=run ~timing `Original chunks in for fault=0 to List.length events do test_exchange ~timing ~fault chunks done)[Immediate;Delayed]
  done)headers;
 List.iter(fun chunks->List.iter(fun timing->test_exchange ~timing chunks;
  test_exchange ~denied:true ~timing chunks;test_exchange ~network:false ~timing chunks;
  test_exchange ~connect:(Error "no route")~timing chunks;test_exchange ~write:(Error "broken")~timing chunks)
 [Immediate;Rejected;Delayed])[[`Error "reset"];[`Eof];[`Data ""];[`Data "HTTP/1.1 200 OK\r\n\r\n"];[`Data "HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n";`Error "not read"]];
 let complete=[`Data "HTTP/1.1 200 OK\r\nContent-Length: 3\r\n\r\nabc";`Eof]in
 List.iter(fun name->List.iter(fun timing->test_exchange ~steps:[name,timing] complete)
  [Immediate;Rejected;Delayed;Delayed_rejected])["connected";"written";"read result";"close"];
 let large_header="HTTP/1.1 200 OK\r\nX-Long: "^String.make(1024*1024)'A'^"\r\nContent-Length: 1\r\n\r\nx"in
 test_text large_header;
 let prefix="HTTP/1.1 200 OK\r\nContent-Length: 1\r\n\r\n"in
 let at_limit=prefix^String.make(P.max_body-String.length prefix)'x'in
 test_exchange[`Data at_limit;`Error "not read"];
 let over_limit=at_limit^"x"in test_exchange[`Data over_limit];
 List.iter(fun port->List.iter(fun body->
  let request=Printf.sprintf "%s %s HTTP/1.1\r\nHost: %s:%d\r\nAuthorization: Bearer %s\r\nUser-Agent: kykeon-pantheon-inbox\r\nAccept: */*\r\nConnection: close\r\n%sContent-Length: %d\r\n\r\n%s"
    "POST" "/path\000\255" "host\r\n" port "token" (if body=""then ""else "Content-Type: application/json\r\n") (String.length body) body in
  same "request" request(P.request Pinbox.protocol_native "POST" "/path\000\255" "host\r\n" port "token" body)
 )["";"abc";"\000\255\r\n"])[min_int;-1;0;80;65535;max_int];
 List.iter(fun status->List.iter(fun body->
  let run original=
   let remaining=ref true in
   let flow:Net.flow={read=(fun()->if !remaining then(remaining:=false;Lwt.return(`Data(Printf.sprintf "HTTP/1.1 %d Status\r\nContent-Length: %d\r\n\r\n%s"status(String.length body)body)))else Lwt.return`Eof);
    write=(fun _->Lwt.return(Ok()));close=(fun()->Lwt.return_unit)}in
   Net.allowed:=(fun _ _->true);
   Net.stack:=Some{Net.connect=(fun _ _->Lwt.return(Ok flow));udp_send=(fun ~src_port:_ _ _ _->assert false);udp_listen=(fun _ _->assert false);local_ip=(fun()->assert false)};
   O.sleep:=(fun _->fst(Lwt.wait()));Pinbox.sleep:=(fun _->fst(Lwt.wait()));
   let ib:Pinbox_config.inbox={host="host";addr="127.0.0.1";port=80;token="token"}in
   try outcome((if original then O.json_call else Pinbox.json_call)ib "GET" "/" "")with exn->`Error(show exn)
  in same "JSON status/fallback"(run true)(run false)
 )["{}";"{\"error\":\"bad\",\"next\":\"retry\"}";"{\"error\":42,\"next\":true}";"  invalid  ";"null"])
 [min_int;-1;0;199;200;204;299;300;400;max_int];
 let rng=Random.State.make[|0x50494e;0x48545450|]in
 let lengths=["";"0";"-1";"+3";"0xff";"1_0";"invalid";string_of_int min_int;string_of_int max_int]in
 for _=1 to 3000 do
  let status=if Random.State.bool rng then string_of_int(Random.State.int rng 700)else "bad"in
  let length=List.nth lengths(Random.State.int rng(List.length lengths))in
  let text="HTTP/1.1 "^status^" OK\r\n"^(if length=""then ""else "Content-Length: "^length^"\r\n")^"\r\n"^
   String.init(Random.State.int rng 60)(fun _->Char.chr(Random.State.int rng 256))in
  test_text text
 done;
 Printf.printf "PASS: %d inbox HTTP framing/response/exchange phase, ordered-effect and fault comparisons match original OCaml.\n" !checks

let weak value =
 let slot = Weak.create 1 in
 Weak.set slot 0 (Some value);
 fun () -> Weak.check slot 0

let[@inline never] pending_exchange frozen =
 let read, wake = Lwt.task () in
 let reader = Bytes.create 8192 and closer = Bytes.create 16384 in
 let calls = ref [] in
 let flow : Net.flow = {
  read = (fun () -> calls := "read" :: !calls; ignore (Sys.opaque_identity reader); read);
  write = (fun _ -> calls := "write" :: !calls; Lwt.return (Ok ()));
  close = (fun () -> calls := "close" :: !calls; ignore (Sys.opaque_identity closer); Lwt.return_unit);
 } in
 let stack : Net.t = {
  connect = (fun _ _ -> calls := "connect" :: !calls; Lwt.return (Ok flow));
  udp_send = (fun ~src_port:_ _ _ _ -> assert false);
  udp_listen = (fun _ _ -> assert false);
  local_ip = (fun () -> assert false);
 } in
 let inbox : Pinbox_config.inbox = {host="inbox"; addr="127.0.0.1"; port=80; token="token"} in
 let observe = [weak stack; weak flow; weak reader; weak closer] in
 Net.allowed := (fun _ _ -> true);
 Net.stack := Some stack;
 let exchange = if frozen then Frozen.exchange Pinbox.configuration_failed else Pinbox.exchange in
 let result = exchange inbox "GET" "/" "" in
 Net.stack := None;
 result, wake, calls, observe

let () =
 let run frozen finish =
  let result, wake, calls, observe = pending_exchange frozen in
  let alive () =
   Gc.full_major ();
   Gc.full_major ();
   List.map (fun read -> read ()) observe
  in
  if Lwt.state result <> Lwt.Sleep then failwith "protocol read did not suspend";
  let pending = alive () in
  let failure = Failure "read rejected" in
  (match finish with
   | 0 -> Lwt.wakeup wake (`Data "HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n")
   | 1 -> Lwt.wakeup_exn wake failure
   | _ -> Lwt.cancel result);
  let status = match Lwt.state result with
   | Lwt.Return (200, "") -> 0
   | Lwt.Fail error when error == failure -> 1
   | Lwt.Fail Lwt.Canceled -> 2
   | _ -> failwith "unexpected protocol result or changed exception identity"
  in
  status, pending, alive (), List.rev !calls
 in
 for finish=0 to 2 do
  let expected = run true finish and actual = run false finish in
  if expected <> actual then failwith "protocol pending read or settled flow Weak window differs"
 done;
 print_endline "PASS: exact frozen pending read/flow Weak windows, cleanup order and rejection identity."
