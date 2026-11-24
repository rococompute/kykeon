module P=Find_expression
module A=Find_expression_adapter
module R=Ocaml_find_expression_reference
module N=Find_expression_native
let checks=ref 0
let check label a b=incr checks;if a<>b then failwith label
let rec old_tree=function R.And(a,b)->`And(old_tree a,old_tree b)|R.Or(a,b)->`Or(old_tree a,old_tree b)
 |R.Comma(a,b)->`Comma(old_tree a,old_tree b)|R.Not a->`Not(old_tree a)|R.Prim p->`Prim p
let rec new_tree=function P.And(a,b)->`And(new_tree a,new_tree b)|P.Or(a,b)->`Or(new_tree a,new_tree b)
 |P.Comma(a,b)->`Comma(new_tree a,new_tree b)|P.Not a->`Not(new_tree a)|P.Prim p->`Prim p
let error=function R.Bad s|Findx.Bad s->"Bad:"^s|e->Printexc.to_string e
let selection args=let expected=R.initial args in let (follow,paths),tokens=P.initial args in check "path/follow selection" expected(follow,paths,tokens)
let parse ?(faults=false) tokens=
 let run engine fault=
  let stream=ref tokens and trace=ref[]and fault=ref fault in
  let primary()=
   trace:= !stream::!trace;
   (match !fault with Some 0->failwith"injected primary fault"|Some n->fault:=Some(n-1)|None->());
   let next()=match !stream with[]->None|t::r->stream:=r;Some t in
   match next()with
   |None->raise(R.Bad"invalid expression")
   |Some "fail"->raise(R.Bad"native primary rejected fail")
   |Some "arg"->(match next()with Some s->"arg:"^s|None->raise(R.Bad"missing argument to `arg'"))
   |Some s->s in
  let result=try
   match engine with
   | `Original -> Ok(old_tree(R.parse(fun()->R.Prim(primary()))stream))
   | `Frozen | `Generated ->
     let parse=if engine=`Frozen then A.parse_with else N.parse_with in
     (match parse(fun()->P.Prim(primary()))stream with Ok tree->Ok(new_tree tree)|Error message->Error("Bad:"^message))
   with e->Error(error e)in result,!stream,List.rev !trace in
 let compare fault=
  let expected=run `Original fault in
  if expected<>run `Frozen fault then failwith "frozen parser differs from independent original";
  check ("parse "^String.concat " " tokens)expected(run `Generated fault);
  expected in
 let _,_,calls=compare None in
 if faults then for n=0 to List.length calls-1 do ignore(compare(Some n))done
let rec old_callbacks invoke=function
 |`Prim n->R.Prim(invoke n)|`And(a,b)->R.And(old_callbacks invoke a,old_callbacks invoke b)
 |`Or(a,b)->R.Or(old_callbacks invoke a,old_callbacks invoke b)
 |`Comma(a,b)->R.Comma(old_callbacks invoke a,old_callbacks invoke b)|`Not a->R.Not(old_callbacks invoke a)
let rec new_callbacks invoke=function
 |`Prim n->P.Prim(invoke n)|`And(a,b)->P.And(new_callbacks invoke a,new_callbacks invoke b)
 |`Or(a,b)->P.Or(new_callbacks invoke a,new_callbacks invoke b)
 |`Comma(a,b)->P.Comma(new_callbacks invoke a,new_callbacks invoke b)|`Not a->P.Not(new_callbacks invoke a)
let evaluate tree=
 let run engine=
  let trace=ref[]and waiting=Queue.create()and counter=ref 0 in
  let invoke n state=
   incr state;trace:=Printf.sprintf"primitive:%d:%d"n !state::!trace;
   let fail=Failure(Printf.sprintf"primitive failure:%d"n)in
   match n mod 7 with
   |0->Lwt.return(!state mod 2=0)|1->Lwt.return false|2->Lwt.fail fail|3->raise fail
   |mode->let pending,wake=Lwt.wait()in Queue.add(wake,mode,fail)waiting;pending in
  let made=try Some(match engine with
   | `Original->R.evaluate(old_callbacks invoke tree)counter
   | `Frozen->A.evaluate(new_callbacks invoke tree)counter
   | `Generated->N.evaluate(new_callbacks invoke tree)counter),None
   with e->None,Some(error e)in
  let phase()=match made with
   |None,Some e->`Thrown e|Some promise,_->(match Lwt.state promise with Lwt.Return x->`Return x|Lwt.Fail e->`Failed(error e)|Lwt.Sleep->`Pending)
   |_->assert false in
  let observations=ref[("initial",phase(),!counter,List.rev !trace)]in
  while not(Queue.is_empty waiting)do
   let wake,mode,fail=Queue.take waiting in
   let scope=try (if mode=6 then Lwt.wakeup_exn wake fail else Lwt.wakeup wake(mode=4));"wake returned"
    with e->"wake threw:"^error e in
   observations:=(scope,phase(),!counter,List.rev !trace)::!observations
  done;List.rev !observations in
 let expected=run `Original in
 if expected<>run `Frozen then failwith "frozen evaluator differs from independent original";
 check "evaluation phase/scope/effect order"expected(run `Generated)
let ()=
 let alphabet=["x";"!";"(";")";"-o";",";"-a";"-not";"-and";"-or";"arg";"fail"]in
 let rec exhaustive depth prefix=
  let tokens=List.rev prefix in selection tokens;parse ~faults:true tokens;
  if depth>0 then List.iter(fun token->exhaustive(depth-1)(token::prefix))alphabet in
 exhaustive 4 [];
 List.iter selection [["-L";"-P";"p"];["-D";"-name";"p";"-true"];["-D"];["-H";"-L";"-O2";"-D";"stat";"--";"-true"];["-";"";")";"-true"]];
 let rng=Random.State.make[|47593;42|]in
 let random_tokens n=List.init(Random.State.int rng n)(fun _->List.nth alphabet(Random.State.int rng(List.length alphabet)))in
 for _=1 to 15000 do let tokens=random_tokens 45 in parse tokens;selection tokens done;
 let rec random_tree depth=if depth=0||Random.State.int rng 3=0 then `Prim(Random.State.int rng 14)else
  match Random.State.int rng 4 with
  |0->`Not(random_tree(depth-1))|1->`And(random_tree(depth-1),random_tree(depth-1))
  |2->`Or(random_tree(depth-1),random_tree(depth-1))|_->`Comma(random_tree(depth-1),random_tree(depth-1))in
 for a=0 to 13 do for b=0 to 13 do
  List.iter evaluate[`Prim a;`Not(`Prim a);`And(`Prim a,`Prim b);`Or(`Prim a,`Prim b);`Comma(`Prim a,`Prim b)]
 done done;
 for _=1 to 15000 do evaluate(random_tree 6)done;
 parse(List.init 2000(fun _->"(")@["x"]@List.init 2000(fun _->")"));
 parse(List.init 10000(fun _->"!")@["x"]);
 List.iter(fun action->let tree=P.Prim"test"in
  check "default print wrapping"(if action then `Prim"test"else`And(`Prim"test",`Prim"print"))
   (new_tree(P.default_action action tree "print")))[false;true];
 Printf.printf"Find expression: %d grammar/selection/default-action and asynchronous evaluation comparisons passed\n"!checks

let () =
 let scope=Lwt.new_key() in
 let fault=Failure(Bytes.to_string(Bytes.of_string "exact primary failure")) in
 let parser engine fail_at=
  let operand=Bytes.to_string(Bytes.of_string "borrowed") in
  let left=[operand] and right=[operand] in
  let current=ref("!"::left) in
  let after=["-o"]@right in
  let fault_tail=["unconsumed";"tail"] in
  let first=ref 1 and second=ref 2 in
  let calls=ref 0 and observed=ref [] in
  let primary ()=
   incr calls;
   if !current!=(if !calls=1 then left else right) then failwith "Find copied the borrowed token spine";
   if List.hd !current!=operand then failwith "Find copied the primary token";
   observed:=Lwt.get scope::!observed;
   if !calls=fail_at then (current:=fault_tail;raise fault);
   if !calls=1 then (current:=after;P.Prim first)else(current:=[];P.Prim second) in
  let outcome=try
   match Lwt.with_value scope (Some "parse") (fun()->engine primary current)with
   | Ok(P.Or(P.Not(P.Prim a),P.Prim b)) when a==first&&b==second->`Borrowed_tree
   | _->failwith "Find did not read the primary's live stream and exact returned payloads"
   with exact when exact==fault->`Exact_throw in
  outcome,!current,!current==fault_tail,!calls,!observed in
 List.iter(fun fail_at->check "parser stream mutation, borrowed values and exact native fault scope"
   (parser A.parse_with fail_at)(parser N.parse_with fail_at))[0;1;2];
 let evaluate engine mode fault_at=
  let pending,wake=Lwt.task() and second,_=Lwt.task() in
  let entry=ref 0 and events=ref [] in
  let apply label borrowed=
   if borrowed!=entry then failwith "Find evaluator copied entry";
   events:=(label,Lwt.get scope)::!events;
   if label=fault_at then raise fault;
   match label with 0->if mode=3 then Lwt.return true else pending|_->second in
  let first=P.Prim(apply 0) and rhs=P.Prim(apply 1) in
  let tree=match mode with 0->first|1->P.Not first|2|3->P.And(first,rhs)|_->P.Comma(first,rhs) in
  let evaluator=engine tree in
  if !events<>[] then failwith "Find evaluator invoked a primitive before receiving its entry";
  let result=try Some(Lwt.with_value scope (Some "caller") (fun()->evaluator entry))
   with exact when exact==fault->None in
  let phase()=match result with
   | None->`Exact_throw
   | Some p->match Lwt.state p with
    | Lwt.Return value->`Value value
    | Lwt.Sleep->`Pending
    | Lwt.Fail exact when exact==fault->`Exact_rejection
    | Lwt.Fail Lwt.Canceled->`Cancelled
    | Lwt.Fail e->raise e in
  let initial=phase() in
  let raw=Option.map(fun p->p==pending,p==second)result in
  if mode<4&&Lwt.is_sleeping pending then Lwt.with_value scope (Some "resolver") (fun()->Lwt.wakeup wake true)
  else if mode=4 then Option.iter Lwt.cancel result;
  initial,phase(),raw,List.rev !events in
 for mode=0 to 4 do
  List.iter(fun fault->check "exact Lwt return, map, bind and primitive entry alias"
    (evaluate A.evaluate mode fault)(evaluate N.evaluate mode fault))[-1;0;1]
 done;
 let prefix=List.init 40_000 (fun _->"!")@["borrowed"] in
 let measure engine=
  let stream=ref prefix in
  let primary ()=stream:=List.tl !stream;P.Prim() in
  let before=Gc.allocated_bytes() in
  let result=engine primary stream in
  let allocated=Gc.allocated_bytes()-.before in
  let rec depth n=function P.Not child->depth (n+1)child|P.Prim()->n|_->failwith "unexpected prefix tree" in
  (match result with Ok tree->check "length of long prefix" 40_000 (depth 0 tree)
   | Error message->failwith message);
  allocated in
 let frozen=measure A.parse_with in
 let generated=measure N.parse_with in
 check "pure parser loop introduced per-token allocation" true (generated<=frozen+.65536.);
 Printf.printf"PASS: exact Find mutation, exceptions, aliases, Lwt phases and 40,000-token parser allocation (%.0f/%.0f B, %d total).\n" frozen generated !checks
