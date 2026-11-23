module P = Pinbox_config
module R = Ocaml_pinbox_config_reference
let checks = ref 0
let check label expected actual = incr checks; if expected<>actual then failwith label
let exception_name = function
 | R.Failed s -> "failed:"^s | Pinbox.Failed s -> "failed:"^s
 | Failure s -> "Failure:"^s | Invalid_argument s -> "Invalid_argument:"^s
 | exn -> Printexc.to_string exn
let capture conv f = try match Lwt.state(f()) with
 | Lwt.Return x -> `Value(conv x) | Lwt.Fail e -> `Error(exception_name e) | Lwt.Sleep -> `Pending
 with e -> `Error(exception_name e)
let old_tuple (ib:R.inbox) = ib.host,ib.addr,ib.port,ib.token
let new_tuple (ib:P.inbox) = ib.host,ib.addr,ib.port,ib.token
let fixtures conf hosts path =
 if path="/home/agent/.config/pantheon/inbox" then Lwt.return conf
 else if path="/etc/hosts" then Lwt.return hosts else failwith("unexpected file "^path)
let setup conf hosts fault =
 R.calls:=[];R.fault_after:=fault;R.read:=fixtures conf hosts
let read conf hosts path = R.call "read" path;fixtures conf hosts path
let failed message = raise(R.Failed message)
let config ?fault env conf hosts =
 setup conf hosts fault;
 let expected=capture old_tuple (fun()->R.configured env) in let old_calls=List.rev !R.calls in
 setup conf hosts fault;
 let actual=capture new_tuple (fun()->Pinbox_config_adapter.run_with (read conf hosts) failed
   (P.configured R.int_of_string_opt env)) in let new_calls=List.rev !R.calls in
 R.fault_after:=None;
 check "configuration result/error" expected actual;check "configuration ordered primitives" old_calls new_calls;
 old_calls
let resolve ?fault host hosts =
 setup None hosts fault;
 let expected=capture Fun.id (fun()->R.resolve host) in let old_calls=List.rev !R.calls in
 setup None hosts fault;
 let actual=capture Fun.id (fun()->Pinbox_config_adapter.run_with (read None hosts) failed
   (P.resolve R.int_of_string_opt host (fun value->P.Return value))) in let new_calls=List.rev !R.calls in
 R.fault_after:=None;
 check "resolution result/error" expected actual;check "resolution ordered primitives" old_calls new_calls;
 old_calls
let () =
 let hosts=Some("bad.ip.v4.1 host\n1.2.3.4 host alias\n\t127.0.0.1\tlocal\n5.6.7.8 host\n"^"9.8.7.6 # commented") in
 let env url token=["PANTHEON_INBOX_URL",url;"PANTHEON_INBOX_TOKEN",token] in
 let urls=["";"http://host";"http://host:80";"http://host:80/path:3";"http://1.2.3.4";
 "http://host:-1";"http://host:65536";"http://host:0xff";"http://host:";"http://host:3:4";
 "http://:80";"http://";"http:///path";"https://host:80";"HTTP://host";"http://local: 80 ";
 "http://127.0.0.1:80/";"http://0x7f.0.00.0b1:+1_2";"http://9.8.7.6"] in
 List.iter (fun url -> List.iter (fun token ->
  let env=env url token in let calls=config env None hosts in
  for fault=0 to List.length calls-1 do ignore(config ~fault env None hosts) done;
  List.iter (fun conf->ignore(config env conf hosts))
   [Some "url http://host:123\ntoken file-token\n";Some "url\thttp://host\ntoken\tignored";
    Some "url http://host\nurl http://local\ntoken   \n";Some " url http://local\ntoken x"])
  ["";" x ";"\012\n\t\r";"\000\255"]) urls;
 List.iter (fun host ->
  let calls=resolve host hosts in
  for fault=0 to List.length calls-1 do ignore(resolve ~fault host hosts) done;
  ignore(resolve host None))
  ["host";"alias";"local";"#";"commented";"";"1.2.3.4";"1.2.3.256";"-1.2.3.4";
   "1.2.3";"1.2.3.4.5";"0xff.0b1.0o7.+1";" 1.2.3.4";"1.2.3.4 ";"1..3.4"];
 let rng=Random.State.make [|7001;93|] in
 let alphabet="abcdef0123456789 .:/\n\t\r\012_-+" in
 let random_string n=String.init(Random.State.int rng n)(fun _->alphabet.[Random.State.int rng(String.length alphabet)]) in
 for _=1 to 15000 do
  let url=if Random.State.bool rng then "http://"^random_string 45 else random_string 40 in
  let token=random_string 15 in
  let fields=["PANTHEON_INBOX_URL",url;"PANTHEON_INBOX_TOKEN",token;
   "PANTHEON_INBOX_URL","http://local"] in
  let env=if Random.State.bool rng then fields else List.tl fields in
  let conf=if Random.State.bool rng then Some("url "^url^"\ntoken "^token^"\n"^random_string 90) else None in
  ignore(config env conf (Some(random_string 100)));
  ignore(resolve (random_string 35) (Some(random_string 100)))
 done;
 for _=1 to 12000 do
  let address=String.concat "." (List.init(1+Random.State.int rng 7)(fun _ ->
   let n=Random.State.int rng 600-150 in match Random.State.int rng 4 with
   |0->Printf.sprintf "%x" n|1->Printf.sprintf "0x%x" n|_->string_of_int n)) in
  ignore(resolve address hosts)
 done;
 for _=1 to 15000 do
  let id=random_string 40 in check "valid identifier" (R.valid_id id) (Pinbox.valid_id id);
  let mode=Random.State.bits rng in check "git mode" (R.git_mode mode) (Pinbox.git_mode mode)
 done;
 List.iter (fun id->check "id edge" (R.valid_id id)(Pinbox.valid_id id)) ["";"-";"0-";"abcd-12";"A-";"--";"123"];
 List.iter (fun mode->check "signed mode" (R.git_mode mode)(Pinbox.git_mode mode)) [min_int;max_int;-1;0;1;0o111];
 (* Both APIs must defer parsing until the asynchronous config read completes. *)
 let pending,wake=Lwt.wait() in
 setup None hosts None;
 R.read:=(fun path->if path="/home/agent/.config/pantheon/inbox" then pending else fixtures None hosts path);
 let original=R.configured [] in
 let read path=R.call "read" path;if path="/home/agent/.config/pantheon/inbox" then pending else fixtures None hosts path in
 let rewritten=Pinbox_config_adapter.run_with read failed(P.configured R.int_of_string_opt []) in
 check "original pending before config" `Pending (capture old_tuple(fun()->original));
 check "rewritten pending before config" `Pending (capture new_tuple(fun()->rewritten));
 Lwt.wakeup wake (Some "url http://1.2.3.4:89\ntoken x\n");
 check "delayed read completion" (capture old_tuple(fun()->original)) (capture new_tuple(fun()->rewritten));
 Printf.printf "Pinbox configuration: %d results/errors, ordered primitive and helper comparisons passed\n" !checks
