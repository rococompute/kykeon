module O=Ocaml_shell_api_reference
module P=Shell_api
module S=Shell_state
let checks=ref 0
let ensure label value=incr checks;if not value then failwith label
let observed body=try Ok(body())with error->Error(Printexc.to_string error)
let io()=Shell.make_io ~read:(fun _ _->Lwt.return "") ~write:(fun _ _->Lwt.return_unit)
 ~cwd:"/workspace" ~env:["X","value";"X","shadow";"EMPTY",""]
 ~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()
let ()=
 List.iter(fun value->ensure "public signed index boundary"
  (observed(fun()->O.natural_index value)=observed(fun()->Shell.natural_index value)))
  [min_int;min_int+1;-1000;-1;0;1;1000;max_int-1;max_int];
 let random=Random.State.make[|1729;151|]in
 for _=1 to 4000 do
  let value=Random.State.full_int random max_int in
  let value=if Random.State.bool random then value else -value in
  ensure "random signed index parity"(observed(fun()->O.natural_index value)=observed(fun()->Shell.natural_index value))
 done;
 let contexts=List.init 24(fun n->let context=io()in
  let state=S.with_pos context.Shell.state(List.init(n mod 7)(fun i->Printf.sprintf"arg%d"i))in
  let state=S.with_status state(n-12)in
  let state={state with S.state_arg0="agent";state_errexit=n land 1<>0;
    state_nounset=n land 2<>0;state_xtrace=n land 4<>0;state_pipefail=n land 8<>0}in
  context.Shell.state<-state;context)in
 let keys=["";"?";"#";"@";"*";"$";"!";"-";"0";"00";"01";"1";"2";"7";"999";
  "-1";"+1";"0xff";"99999999999999999999999999999999999";"X";"EMPTY";"MISSING";"é\000\255"]in
 List.iter(fun context->List.iter(fun key->
  ensure "public state result/error parity"(observed(fun()->O.io_get context key)=observed(fun()->Shell.io_get context key)))keys)contexts;
 let bytes=Bytes.of_string"borrowed\000\255"in let word=Bytes.unsafe_to_string bytes in
 let value=Some word in
 ensure "found option identity"(P.state_value Shell.api_value_native failwith invalid_arg(S.Value_found value)==value);
 ensure "encoded word identity"(P.encoded(fun()->assert false)(Some word)==word);
 List.iter(fun result->ensure "state error callback identity"(
  let marker=Failure"same error"in
  try ignore(P.state_value Shell.api_value_native (fun _->raise marker)(fun _->raise marker)result);false
  with error->error==marker))[S.Value_failure word;S.Value_invalid word];
 let trace=ref[]in
 let invalid()=trace:="invalid"::!trace;min_int in
 ensure "negative invokes leaf exactly once"(P.checked_index invalid(-1)=min_int&& !trace=["invalid"]);
 trace:=[];ensure "nonnegative does not invoke leaf"(P.checked_index invalid max_int=max_int&& !trace=[]);
 let native={P.result_kind=(fun result->trace:="kind"::!trace;result);
  found_value=(fun _->trace:="found"::!trace;value);
  result_message=(fun _->trace:="message"::!trace;word)}in
 List.iter(fun kind->trace:=[];
  let callback name message=trace:=name::!trace;ensure "message alias"(message==word);value in
  ensure "result routing/identity"(P.state_value native(callback"failure")(callback"invalid")kind==value);
  let expected=match kind with P.Found->["found";"kind"]|P.Failure->["failure";"message";"kind"]|P.Invalid->["invalid";"message";"kind"]in
  ensure "result primitive order"(!trace=expected))[P.Found;P.Failure;P.Invalid];
 let script=ref[word]and tail=ref["unparsed"]in
 let parsed=P.parsed(Some(script,tail))in
 ensure "parsed script identity"(match parsed with Some result->result==script|None->false);
 script:=["changed"];ensure "parsed script mutation alias"(Option.get parsed==script&& !(Option.get parsed)=["changed"]);
 ensure "failed parse absent"(P.parsed None=None);
 let texts=["";"echo hi";"'unterminated";"${x:-hello}";"$((1+2))";"$(echo test)";
  "echo \"a b\"";"cat <<EOF\nx\nEOF\n";"if true;then echo hi;fi";"x\000\255";"ä𐍈"]in
 let check text=
  ensure "public encoding parity"(observed(fun()->O.encode text)=observed(fun()->Shell.encode text));
  let tokens=Shell.lex text in
  ensure "public parser result parity"(observed(fun()->O.parse_tokens tokens)=observed(fun()->Shell.parse_tokens tokens))in
 List.iter check texts;
 for _=1 to 5000 do check(String.init(Random.State.int random 128)(fun _->Char.chr(Random.State.int random 256)))done;
 (* No input-dependent copies are introduced by option/result interpretation. *)
 let large=Bytes.unsafe_to_string(Bytes.make(8*1024*1024)'x')in
 let argument=Some large in
 Gc.full_major();let before=Gc.allocated_bytes()in
 for _=1 to 10000 do
  if P.encoded(fun()->assert false)argument!=large then failwith"large encoded alias";
  if P.state_value Shell.api_value_native failwith invalid_arg(S.Value_found argument)!=argument then failwith"large found alias"
 done;
 let allocated=Gc.allocated_bytes()-.before in
 ensure "result routing copied input"(allocated<1024.*.1024.);
 let large_word=String.make(1024*1024)'x'in check large_word;
 Printf.printf"PASS: %d public shell API/result/index/byte/alias checks; 10k large borrowed results %.0fB\n%!" !checks allocated
