module P = Pinbox_config
module Frozen = Pinbox_config_adapter
module R = Ocaml_pinbox_config_reference
let checks = ref 0
let check label expected actual = incr checks; if expected<>actual then failwith label
let exception_name = function
 | R.Failed s -> "failed:"^s | Pinbox.Failed s -> "failed:"^s
 | Failure s -> "Failure:"^s | Invalid_argument s -> "Invalid_argument:"^s
 | exn -> Printexc.to_string exn
let capture conv f = try match Lwt.state(f()) with
 | Lwt.Return x -> `Value(conv x) | Lwt.Fail e -> `Failed(exception_name e) | Lwt.Sleep -> `Pending
 with e -> `Thrown(exception_name e)
let old_tuple (ib:R.inbox) = ib.host,ib.addr,ib.port,ib.token
let new_tuple (ib:P.inbox) = ib.host,ib.addr,ib.port,ib.token
let fixtures conf hosts path =
 if path="/home/agent/.config/market/inbox" then Lwt.return conf
 else if path="/home/agent/.config/pantheon/inbox" then Lwt.return_none
 else if path="/etc/hosts" then Lwt.return hosts else failwith("unexpected file "^path)
let setup conf hosts fault =
 R.calls:=[];R.fault_after:=fault;R.read:=fixtures conf hosts
let read conf hosts path = R.call "read" path;fixtures conf hosts path
let failed message = R.Failed message
let config ?fault env conf hosts =
 setup conf hosts fault;
 let expected=capture old_tuple (fun()->R.configured env) in let old_calls=List.rev !R.calls in
 setup conf hosts fault;
 let frozen=capture new_tuple (fun()->Frozen.run_with (read conf hosts) failed
   (P.configured R.int_of_string_opt env)) in let frozen_calls=List.rev !R.calls in
 setup conf hosts fault;
 let actual=capture new_tuple (fun()->P.run_with (read conf hosts) failed
   (P.configured R.int_of_string_opt env)) in let new_calls=List.rev !R.calls in
 R.fault_after:=None;
 check "exact frozen bridge" (frozen,frozen_calls) (actual,new_calls);
 check "configuration result/error" expected actual;check "configuration ordered primitives" old_calls new_calls;
 old_calls
let resolve ?fault host hosts =
 setup None hosts fault;
 let expected=capture Fun.id (fun()->R.resolve host) in let old_calls=List.rev !R.calls in
 setup None hosts fault;
 let frozen=capture Fun.id (fun()->Frozen.run_with (read None hosts) failed
   (P.resolve R.int_of_string_opt host Fun.id)) in let frozen_calls=List.rev !R.calls in
 setup None hosts fault;
 let actual=capture Fun.id (fun()->P.run_with (read None hosts) failed
   (P.resolve R.int_of_string_opt host Fun.id)) in let new_calls=List.rev !R.calls in
 R.fault_after:=None;
 check "exact frozen bridge" (frozen,frozen_calls) (actual,new_calls);
 check "resolution result/error" expected actual;check "resolution ordered primitives" old_calls new_calls;
 old_calls
let () =
 let hosts=Some("bad.ip.v4.1 host\n1.2.3.4 host alias\n\t127.0.0.1\tlocal\n5.6.7.8 host\n"^"9.8.7.6 # commented") in
 let env url token=["MARKET_INBOX_URL",url;"MARKET_INBOX_TOKEN",token] in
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
  let fields=["MARKET_INBOX_URL",url;"MARKET_INBOX_TOKEN",token;
   "MARKET_INBOX_URL","http://local"] in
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
 (* Promise phase and callback scope are part of the original contract. *)
 let delayed conv start selected conf hosts fault rejected =
  let pending,wake=Lwt.wait() in
  setup conf hosts fault;
  let fixture path=if path=selected then pending else fixtures conf hosts path in
  R.read:=fixture;
  let reader path=R.call "read" path;fixture path in
  let made=try Some(start reader),None with e -> None,Some(exception_name e) in
  let observe()=match made with Some promise,_->capture conv(fun()->promise)|_,Some e->`Thrown e|_->assert false in
  let initial=observe() in
  let wake_scope=try (if rejected then Lwt.wakeup_exn wake(Failure "rejected file read")
    else Lwt.wakeup wake(if selected="/etc/hosts" then hosts else conf));"returned"
   with e->"threw:"^exception_name e in
  let final=observe() in let calls=List.rev !R.calls in R.fault_after:=None;
  initial,wake_scope,final,calls in
 let configs=[[],Some "url http://host:80\ntoken x\n",Some "1.2.3.4 host\n";
  [],Some "url http://missing\ntoken x\n",None;
  [],Some "url invalid\ntoken x\n",hosts;
  [],None,hosts] in
 List.iter(fun(env,conf,hosts)->
  let count=List.length(config env conf hosts) in
  List.iter(fun selected->List.iter(fun rejected->
   List.iter(fun fault->
    let old=delayed old_tuple (fun _->R.configured env) selected conf hosts fault rejected in
    let current=delayed new_tuple (fun reader->P.run_with reader failed(P.configured R.int_of_string_opt env)) selected conf hosts fault rejected in
    let frozen=delayed new_tuple (fun reader->Frozen.run_with reader failed(P.configured R.int_of_string_opt env)) selected conf hosts fault rejected in
    check "delayed frozen configuration" frozen current;
    check "delayed configuration promise phase/scope/trace" old current)
    (None::List.init count(fun n->Some n))) [false;true])
   ["/home/agent/.config/market/inbox";"/etc/hosts"]) configs;
 List.iter(fun(host,hosts)->
  let count=List.length(resolve host hosts) in
  List.iter(fun rejected->List.iter(fun fault->
   let old=delayed Fun.id (fun _->R.resolve host) "/etc/hosts" None hosts fault rejected in
   let current=delayed Fun.id (fun reader->P.run_with reader failed(P.resolve R.int_of_string_opt host Fun.id)) "/etc/hosts" None hosts fault rejected in
   let frozen=delayed Fun.id (fun reader->Frozen.run_with reader failed(P.resolve R.int_of_string_opt host Fun.id)) "/etc/hosts" None hosts fault rejected in
   check "delayed frozen resolution" frozen current;
   check "delayed resolution promise phase/scope/trace" old current)
   (None::List.init count(fun n->Some n))) [false;true])
  ["host",Some "1.2.3.4 host\n";"host",Some "bad host\n";"host",None;"1.2.3.4",None];
 Printf.printf "Pinbox configuration: %d results/errors, ordered primitive and helper comparisons passed\n" !checks
