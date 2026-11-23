module P=Find_expression
module A=Find_expression_adapter
module R=Ocaml_find_expression_reference
let checks=ref 0
let check label a b=incr checks;if a<>b then failwith label
let rec old_tree=function R.And(a,b)->`And(old_tree a,old_tree b)|R.Or(a,b)->`Or(old_tree a,old_tree b)
 |R.Comma(a,b)->`Comma(old_tree a,old_tree b)|R.Not a->`Not(old_tree a)|R.Prim p->`Prim p
let rec new_tree=function P.And(a,b)->`And(new_tree a,new_tree b)|P.Or(a,b)->`Or(new_tree a,new_tree b)
 |P.Comma(a,b)->`Comma(new_tree a,new_tree b)|P.Not a->`Not(new_tree a)|P.Prim p->`Prim p
let error=function R.Bad s|Findx.Bad s->"Bad:"^s|e->Printexc.to_string e
let selection args=let expected=R.initial args in let (follow,paths),tokens=P.initial args in check "path/follow selection" expected(follow,paths,tokens)
let parse ?(faults=false) tokens=
 let run old fault=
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
   if old then Ok(old_tree(R.parse(fun()->R.Prim(primary()))stream))
   else match A.parse_with(fun()->P.Prim(primary()))stream with Ok tree->Ok(new_tree tree)|Error message->Error("Bad:"^message)
   with e->Error(error e)in result,!stream,List.rev !trace in
 let expected=run true None and actual=run false None in
 check ("parse "^String.concat " " tokens)expected actual;
 if faults then let _,_,calls=expected in for n=0 to List.length calls-1 do
  check "primary fault prefix/remaining stream"(run true(Some n))(run false(Some n))done
let rec old_callbacks invoke=function
 |`Prim n->R.Prim(invoke n)|`And(a,b)->R.And(old_callbacks invoke a,old_callbacks invoke b)
 |`Or(a,b)->R.Or(old_callbacks invoke a,old_callbacks invoke b)
 |`Comma(a,b)->R.Comma(old_callbacks invoke a,old_callbacks invoke b)|`Not a->R.Not(old_callbacks invoke a)
let rec new_callbacks invoke=function
 |`Prim n->P.Prim(invoke n)|`And(a,b)->P.And(new_callbacks invoke a,new_callbacks invoke b)
 |`Or(a,b)->P.Or(new_callbacks invoke a,new_callbacks invoke b)
 |`Comma(a,b)->P.Comma(new_callbacks invoke a,new_callbacks invoke b)|`Not a->P.Not(new_callbacks invoke a)
let evaluate tree=
 let run old=
  let trace=ref[]and waiting=Queue.create()and counter=ref 0 in
  let invoke n state=
   incr state;trace:=Printf.sprintf"primitive:%d:%d"n !state::!trace;
   let fail=Failure(Printf.sprintf"primitive failure:%d"n)in
   match n mod 7 with
   |0->Lwt.return(!state mod 2=0)|1->Lwt.return false|2->Lwt.fail fail|3->raise fail
   |mode->let pending,wake=Lwt.wait()in Queue.add(wake,mode,fail)waiting;pending in
  let made=try Some(if old then R.evaluate(old_callbacks invoke tree)counter else A.evaluate(new_callbacks invoke tree)counter),None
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
 check "evaluation phase/scope/effect order"(run true)(run false)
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
