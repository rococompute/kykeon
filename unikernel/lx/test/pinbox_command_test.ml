open Lwt.Infix
module O=Ocaml_pinbox_command_reference
module P=Pinbox_command
module A=Pinbox_command
module Frozen=Pinbox_command_adapter
let checks=ref 0
let identifier="1794091815-1a2b3c4d"
let ib:Pinbox_config.inbox={host="host";addr="127.0.0.1";port=80;token="token"}
let show=function O.Failed message|Pinbox.Failed message->"Failed:"^message
 |O.Primitive_fault message->"fault:"^message|Invalid_argument message->"invalid:"^message|exn->Printexc.to_string exn
let snapshot()=
 let rec walk path node=
  let info=path,node.Vfs.mode,Int64.bits_of_float node.mtime in
  match node.kind with
  |Vfs.Dir entries->(info,`Dir)::List.concat_map(fun(name,node)->walk(path^"/"^name)node)(List.sort compare(Hashtbl.fold(fun k v acc->(k,v)::acc)entries[]))
  |Vfs.File _->[(info,`File(Lwt_main.run(Vfs.read_string node)))]|_->[(info,`Other)]in walk ""Vfs.root
let setup ?(files=[]) ()=
 Vfs.now:=(fun()->0.);Vfs.next_ino:=1;Hashtbl.reset(Vfs.entries Vfs.root);
 ignore(Vfs.mkdir_p "/work/dir");ignore(Vfs.mkdir_p "/work/empty");
 List.iter(fun(path,data)->Vfs.install path(Vfs.new_file data))files
let tar name data=
 let h=Bytes.make 512 '\000'in
 let set off count text=String.iteri(fun i c->if i<count then Bytes.set h(off+i)c)text in
 set 0 100 name;set 100 8 "0000755";set 124 12(Printf.sprintf "%011o"(String.length data));Bytes.set h 156 '0';set 257 5 "ustar";
 Bytes.to_string h^data^String.make((512-String.length data mod 512)mod 512)'\000'
let run ?fault ?(async=false) ?(status=200) ?(response="{}") ?(stdin="{}") ?(files=[]) ?(public=false) ?(frozen_command=false) ?times ?(responses=[]) ?change_seen ?fail_event ?(fail_delayed=false) ?(environment=["PANTHEON_INBOX_URL","http://127.0.0.1:80";"PANTHEON_INBOX_TOKEN","token"]) original args=
 setup ~files();O.reset ?at:fault ~async();
 (match times with None->()|Some values->let remaining=ref values and last=ref 0. in
 Vfs.now:=(fun()->O.emit "clock"[];match !remaining with []-> !last|value::rest->remaining:=rest;last:=value;value));
 let replies=Hashtbl.create 8 in List.iter(fun(path,values)->Hashtbl.replace replies path values)responses;
 let choose request=let path=match String.split_on_char ' '(List.hd(String.split_on_char '\n' request))with _::path::_->path|_->""in
  match Hashtbl.find_opt replies path with Some(value::rest)->Hashtbl.replace replies path rest;value|_->status,response in
 let named name=if fail_event=Some name then raise(O.Primitive_fault("named "^name))in
 let write kind text=O.emit kind[text];if fail_event=Some kind then
  if fail_delayed then Lwt.pause()>>=fun()->Lwt.fail(O.Primitive_fault("named "^kind))else(named kind;assert false)
  else if async then Lwt.pause()else Lwt.return_unit in
 let c:Cmd.ctx={cwd="/work";env=environment;piped=true;out=write "out";err=write "err";
  stdin=(fun()->O.emit "stdin"[];if async then Lwt.pause()>|=fun()->stdin else Lwt.return stdin);
  run=(fun _ ~stdin:_ ~out:_->assert false)}in
 let flow()=
  let sent=ref false and reply=ref(status,response)and current_path=ref ""in
  {Net.write=(fun request->O.emit "http-write"[request];named "http-write";reply:=choose request;current_path:=(match String.split_on_char ' ' request with _::path::_->path|_->"");if async then Lwt.pause()>|=fun()->Ok()else Lwt.return(Ok()));
   read=(fun()->O.emit "http-read"[];named "http-read";let value=if !sent then `Eof else(sent:=true;let status,response= !reply in `Data(Printf.sprintf "HTTP/1.1 %d Status\r\nContent-Length: %d\r\n\r\n%s"status(String.length response)response))in
    if async then Lwt.pause()>|=fun()->value else Lwt.return value);
   close=(fun()->O.emit "http-close"[];named "http-close";(match change_seen with Some value when !current_path="/v1/list"->Vfs.write_file P.seen_file value|_->());if async then Lwt.pause()else Lwt.return_unit)}in
 Net.allowed:=(fun addr port->O.emit "allowed"[addr;string_of_int port];named "allowed";true);
 Net.stack:=Some{Net.connect=(fun addr port->O.emit "connect"[addr;string_of_int port];named "connect";let f=flow()in if async then Lwt.pause()>|=fun()->Ok f else Lwt.return(Ok f));
  udp_send=(fun ~src_port:_ _ _ _->assert false);udp_listen=(fun _ _->assert false);local_ip=(fun()->assert false)};
 O.sleep:=(fun _->fst(Lwt.wait()));Pinbox.sleep:=(fun _->fst(Lwt.wait()));
 let native=Pinbox.command_native in
 let new_entry(e:O.entry):Pinbox_archive.entry={path=e.path;mode=e.mode;data=e.data}in
 let seen()=O.read_file P.seen_file >|= P.seen_values native in
 let remember id=seen()>|=fun mine->Frozen.write_plan O.Vfs.write_file(P.remember_write id mine)in
 let checkout id=
  O.read_file(P.state^"/"^id^"/dir")>>=fun directory->
  O.read_file(P.state^"/"^id^"/checkout.tar")>|=fun archive->
  Frozen.checkout_plan(fun message->Pinbox.Failed message)Pinbox.files_of native.P.trim(P.checkout_result native id directory archive)in
 let ops:(Pinbox_config.inbox,Pinbox.json,Vfs.node,Pinbox_archive.entry)A.operations={
  A.out=c.out;json=(fun ib meth path body->Pinbox.json_call ib meth path body);
  raw=(fun ib timeout meth path body->Pinbox.call ~timeout:(float_of_int timeout)ib meth path body);
  remember;stdin=c.stdin;
  observe_node=(fun cwd path->match O.Vfs.lookup ~cwd path with None->P.Node_missing|Some({kind=File _;_}as n)->P.Node_file n|Some({kind=Dir _;_}as n)->P.Node_directory n|Some _->P.Node_other);
  read=O.Vfs.read_string;normalize=(fun cwd path->O.Vfs.normalize ~cwd path);directory_size=(fun node->Hashtbl.length(Vfs.entries node));
  archive=Pinbox.files_of;mkdir=(fun path->ignore(O.Vfs.mkdir_p path));new_file=(fun mode data->O.Vfs.new_file ~mode data);
  install=O.Vfs.install;write=O.Vfs.write_file;checkout;
  walk=(fun directory->O.walk directory "" [] >|= List.map new_entry);diff=Pinbox.diff;
 }in
 let engine()=match args with
 |"wait"::rest->Pinbox_wait_adapter.run_with Pinbox.wait_native {
  Pinbox_wait_adapter.clock=(fun()-> !Vfs.now());
  json=(fun inbox timeout meth path body->Pinbox.json_call ?timeout inbox meth path body);
  seen;remember;out=c.out;
 }(fun message->Pinbox.Failed message)ib rest
 | _ when frozen_command ->
   Frozen.run_with native {
    out=ops.out;json=ops.json;raw=ops.raw;remember=ops.remember;stdin=ops.stdin;
    lookup=ops.observe_node;read=ops.read;normalize=ops.normalize;directory_size=ops.directory_size;
    archive=ops.archive;mkdir=ops.mkdir;new_file=ops.new_file;install=ops.install;write=ops.write;
    checkout=ops.checkout;walk=ops.walk;diff=ops.diff
   } (fun message -> Pinbox.Failed message) O.usage c.cwd ib args
 |_->A.run_with native ops(fun m->Pinbox.Failed m)O.usage c.cwd ib args in
 let promise()=if public then (if original then O.run else Pinbox.run)c args else Lwt.catch(fun()->if original then O.run_configured c ib args else engine())
  (function O.Failed message|Pinbox.Failed message->c.err("pantheon-inbox: "^message^"\n")>|=fun()->1|exn->Lwt.fail exn)in
 let invoked=try `Promise(promise())with exn->`Throw(show exn)in
 let result=match invoked with `Throw e->`Throw e|`Promise promise->`Promise(try `Value(Lwt_main.run promise)with exn->`Error(show exn))in
 let events=List.rev !(O.events)in
 let events=if public then List.filter(fun(name,_)->List.mem name["out";"err";"stdin";"http-write";"http-read";"http-close";"connect";"allowed"])events else events in
 result,events,snapshot(),!Vfs.next_ino
let compare ?fault ?async ?status ?response ?stdin ?files ?public ?times ?responses ?change_seen ?fail_event ?fail_delayed ?environment args=
 let expected=run ?fault ?async ?status ?response ?stdin ?files ?public ?times ?responses ?change_seen ?fail_event ?fail_delayed ?environment true args in
 let actual=run ?fault ?async ?status ?response ?stdin ?files ?public ?times ?responses ?change_seen ?fail_event ?fail_delayed ?environment false args in
 incr checks;if expected<>actual then begin
  Printf.eprintf "command mismatch #%d args=%s\n" !checks(String.concat " "args);
  let dump(result,events,_,_)=Printf.eprintf "result=%s\n"(match result with `Throw e->"throw:"^e|`Promise(`Error e)->"failed:"^e|`Promise(`Value v)->string_of_int v);
   List.iter(fun(name,args)->Printf.eprintf "%s %s\n"name(String.concat ","(List.map(Printf.sprintf "%S")args)))events in
  dump expected;dump actual;failwith "command mismatch"end
let inspect ?status ?response ?stdin ?files ?public ?times ?responses ?change_seen ?fail_event ?fail_delayed ?environment args=
 List.iter(fun async->compare ~public:true ~async ?status ?response ?stdin ?files ?times ?responses ?change_seen args;compare ~async ?status ?response ?stdin ?files ?times ?responses ?change_seen args;
  let _,events,_,_=run ~async ?status ?response ?stdin ?files ?public ?times ?responses ?change_seen ?fail_event ?fail_delayed ?environment true args in
  for fault=0 to List.length events do compare ~fault ~async ?status ?response ?stdin ?files ?times ?responses ?change_seen args done)[false;true]
let file_read_phases ()=
 let kinds=[P.Node_missing;P.Node_file 7;P.Node_directory 7;P.Node_other]in
 let modes=[`Return;`Throw;`Fail;`Delay;`Delay_fail]in
 let run original kind lookup_fault mode=
  let events=ref []in let emit name=events:=name::!events in
  let lookup cwd path=emit("lookup:"^cwd^":"^path);if lookup_fault then raise(O.Primitive_fault "lookup")else kind in
  let read node=emit("read:"^string_of_int node);match mode with
   |`Return->Lwt.return "data"|`Throw->raise(O.Primitive_fault "read")|`Fail->Lwt.fail(O.Primitive_fault "read")
   |`Delay->Lwt.pause()>|=fun()->"data"|`Delay_fail->Lwt.pause()>>=fun()->Lwt.fail(O.Primitive_fault "read")in
  let action()=if original then match lookup "/" "path"with
   |P.Node_file node->read node >|= Option.some|_->Lwt.return_none
   else A.read_file_with lookup read "path"in
  let invoked=try `Promise(action())with exn->`Throw(show exn)in
  let result=match invoked with `Throw e->`Throw e|`Promise promise->`Promise(try `Value(Lwt_main.run promise)with exn->`Error(show exn))in
  result,List.rev !events in
 List.iter(fun kind->List.iter(fun lookup_fault->List.iter(fun mode->
  incr checks;if run true kind lookup_fault mode<>run false kind lookup_fault mode then failwith "file read phase differs"
 )modes)[false;true])kinds
let ()=
 file_read_phases();
 List.iter(fun id->let run original=try(if original then O.need_id else Pinbox.need_id)id;`Value with exn->`Error(show exn)in
  incr checks;if run true<>run false then failwith "public identifier helper differs"
 )["";"invalid";"-";"1794091815-1a2b3c4d";"ABC-def";"0-0"];

 if P.usage<>O.usage then failwith "usage text differs";
 let json="{\"id\":\""^identifier^"\",\"kind\":\"patch\",\"seconds_left\":42,\"prompt\":\"change this\",\"status\":\"ready\"}"in
 List.iter(fun args->inspect ~response:json args)
  [["request";identifier];["request";"bad"];["request"];["status"];["list"];["skip";identifier;"reason"];["skip";"bad"];["limited";"usage";"limit"];["limited"];["unknown"]];
 inspect ~response:("{\"requests\":["^json^",{\"id\":\"second\",\"taken\":true,\"seconds_left\":1}]}")["list"];
 List.iter(fun response->List.iter(fun args->inspect ~status:400 ~response args)
  [["status"];["list"];["request";identifier];["skip";identifier;"no"];["limited";"quota"]])
 ["{}";"{\"error\":\"bad\",\"next\":\"again\"}";"not JSON"];
 List.iter(fun input->inspect ~stdin:input["reply";identifier];
  inspect ~files:["/work/reply",input]["reply";identifier;"reply"])
 ["";" \t";"{}";"{\"x\":1}";"null";"[]";"invalid";"{\"broken\""];
 List.iter(inspect)[["reply";identifier;"missing"];["reply";identifier;"dir"];["reply";identifier;"a";"b"];["reply";"bad"]];
 let archive=tar "checkout/file""base\n"in
 List.iter(fun args->inspect ~response:archive args)
 [["checkout";identifier];["checkout";identifier;"empty"];["checkout";identifier;"dir"];["checkout";identifier;"a";"b"];["checkout";"bad"]];
 inspect ~files:["/work/file","existing"]~response:archive["checkout";identifier;"file"];
 List.iter(fun response->inspect ~status:404 ~response["checkout";identifier;"newdir"])
 ["invalid";"{}";"{\"error\":\"bad\",\"next\":\"try later\"}"];
 List.iter(fun args->inspect args)[["diff";identifier];["done";identifier];["done";identifier;"changed"]];
 let stored=["/home/agent/.pantheon/"^identifier^"/dir","/work/checkout\n";"/home/agent/.pantheon/"^identifier^"/checkout.tar",archive;"/work/checkout/file","changed\n"]in
 List.iter(fun args->inspect ~files:stored args)
 [["diff";identifier];["done";identifier;"changed"];["done";identifier;"--title";"first\nsecond";"note"];["done";identifier;" \t"]];
 let unchanged=List.map(fun(p,d)->if p="/work/checkout/file"then p,"base\n"else p,d)stored in inspect ~files:unchanged["done";identifier;"note"];
 List.iter(fun prior->inspect ~files:[P.seen_file,prior]~response:json["request";identifier])
 ["";"\n";identifier;identifier^"\n";"old\n\nother\n"];
 let large_seen=String.concat "\n"(List.init 200000(fun i->if i mod 3=0 then ""else "old"))in
 compare ~files:[P.seen_file,large_seen]~response:json["request";identifier];
 let no_request=["/v1/list",[200,"{}"];"/v1/wait?seconds=0",[200,"{}"];"/v1/status",[200,"{\"status\":\"running\"}"]]in
 inspect ~times:[100.;100.;100.]~responses:no_request["wait";"0"];
 inspect ~times:[0.;0.;301.]~responses:["/v1/list",[200,"{}"];"/v1/wait?seconds=55",[200,"{}"];"/v1/status",[200,"{}"]]["wait"];
 List.iter(fun limit->inspect ~times:[0.;0.;1000.]~responses:["/v1/status",[200,"{\"status\":\"finished: done\"}"]]["wait";limit])
 ["-1";"nan";"invalid";"-0";"0.5";"55";"56";"infinity"];
 inspect ~times:[0.;0.;1.;1.]~responses:["/v1/list",[200,"{}"];"/v1/wait?seconds=2",[200,"{}"];
  "/v1/wait?seconds=1",[200,json];"/v1/status",[200,"{}"]]["wait";"2"];
 let lost="{\"requests\":[{\"id\":\"seen\",\"taken\":true},{\"id\":\"first\",\"taken\":true},{\"id\":\"second\",\"taken\":true},{\"id\":\"not-taken\",\"taken\":false}]}"in
 inspect ~files:[P.seen_file,"seen\n"]~times:[0.]~responses:["/v1/list",[200,lost];"/v1/request/first",[404,"{}"];
  "/v1/request/second",[200,json]]["wait";"0"];
 inspect ~times:[0.;0.;0.]~responses:["/v1/list",[500,"{}"];"/v1/wait?seconds=0",[500,"{\"error\":\"poll failed\"}"]]["wait";"0"];
 let large_requests="{\"requests\":["^String.concat ","(List.init 200000(fun _->"{\"id\":\"lost\",\"taken\":true}"))^"]}"in
 compare ~times:[0.]~responses:["/v1/list",[200,large_requests];"/v1/request/lost",[200,json]]["wait";"0"];
 inspect ~change_seen:"seen\nfirst\nsecond\n"~times:[0.;0.;0.;0.]~responses:["/v1/list",[200,lost];
  "/v1/status",[200,"{\"status\":\"finished: yes\"}"]]["wait";"0"];
 List.iter(fun clock->inspect ~times:[clock;clock]~responses:["/v1/status",[200,"{\"status\":\"finished: yes\"}"]]["wait";"infinity"])
 [nan;infinity;neg_infinity;1e300;-1e300];
 List.iter(fun args->compare ~public:true ~environment:[] args)
 [[];["-h"];["--help"];["help"];["status"];["--help";"extra"]];
 List.iter(fun async->List.iter(fun fail_delayed->
  compare ~public:true ~async ~fail_delayed ~fail_event:"err"~environment:[]["status"];
  compare ~public:true ~async ~fail_delayed ~fail_event:"err"["unknown"];
  compare ~public:true ~async ~fail_delayed ~fail_event:"err"~status:400~response:"{\"error\":\"bad\"}"["status"];
  compare ~public:true ~async ~fail_delayed ~fail_event:"out"["--help"];
  compare ~public:true ~async ~fail_delayed ~fail_event:"out"["status"]
 )[false;true])[false;true];
 List.iter(fun event->List.iter(fun async->compare ~public:true ~async ~fail_event:event["status"])[false;true])
 ["allowed";"connect";"http-write";"http-read";"http-close"];
 List.iter(fun original->let result,_,_,_=run ~public:true ~environment:[]~fail_event:"err"original["status"]in
  (match result with `Throw _->()|_->failwith "frontend error callback was newly protected");
  let result,_,_,_=run ~public:true ~environment:[]~fail_event:"err"~fail_delayed:true original["status"]in
  (match result with `Promise(`Error _)->()|_->failwith "frontend delayed error phase changed")
 )[true;false];
 Printf.printf "PASS: %d inbox command/wait result/state/effect/fault/async comparisons match original OCaml.\n" !checks

(* A literal-string pattern extracts to tail copies; command selection must
   retain the original operand list without copying an unused long operand. *)
let () =
 let rest=["keep"] in
 (match Pinbox_command.select_command("wait"::rest)with
 |Pinbox_command.Selected_wait actual when actual==rest->()
 |_->failwith"wait selection lost its argument suffix");
 List.iter(fun prefix->
  let first=prefix^String.make(8*1024*1024)'x'in let original=first::rest in
  Gc.full_major();let before=Gc.allocated_bytes()in
  let selected=Pinbox_command.select_command original in
  let allocated=Gc.allocated_bytes()-.before in
  (match selected with Pinbox_command.Selected_command actual when actual==original->()
   |_->failwith"command selection changed operand identity");
  if allocated>4096. then failwith"command selection copied a long unused string tail"
 )["x";"w";"wa";"wai";"wait"];
 Printf.printf"PASS: inbox command selection retains long operands without tail copies\n%!"

let () =
 List.iter (fun args ->
  List.iter (fun async ->
   for fault = 0 to 20 do
    let observed frozen_command = run ~frozen_command ~async ~fault false args in
    if observed true <> observed false then failwith "exact frozen inbox command trace changed";
    incr checks
   done
  ) [false;true]
 ) [["list"];["detail";identifier];["show";identifier];["skip";identifier;"reason"];
    ["reply";identifier];["checkout";identifier];["limited";"temporary"]];
 let key = Lwt.new_key () in
 let marker = Failure "native file read" in
 let trace read_file =
  let pending, wake = Lwt.task () in
  let owner = Weak.create 1 and stages = ref [] in
  let inspect () =
   Gc.full_major (); Gc.full_major ();
   stages := (Weak.check owner 0, Lwt.get key) :: !stages
  in
  let[@inline never] start () =
   let node = ref (Bytes.to_string (Bytes.make 4096 'b')) in
   Weak.set owner 0 (Some node);
   read_file
     (fun _ _ -> if Lwt.get key <> Some 41 then failwith "inbox lookup scope"; P.Node_file node)
     (fun actual ->
       if (match Weak.get owner 0 with Some expected -> actual != expected | None -> true)
       then failwith "borrowed inbox node changed";
       inspect (); pending)
     "selected"
  in
  let promise = Lwt.with_value key (Some 41) start in
  inspect ();
  Lwt.with_value key (Some 58) (fun () -> Lwt.wakeup_exn wake marker);
  inspect ();
  let exact = match Lwt.state promise with Lwt.Fail error -> error == marker | _ -> false in
  exact, List.rev !stages
 in
 let old = trace Frozen.read_file_with and fresh = trace A.read_file_with in
 if not (fst old) || old <> fresh then
  failwith "inbox read changed exact rejection identity or node Weak phases";
 Printf.printf "PASS: %d inbox checks including exact frozen command phases and file rejection identity.\n" !checks
