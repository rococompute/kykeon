open Lwt.Infix
module P=Shell_redirection
module A=Shell_redirection_adapter
module O=Ocaml_shell_redirection_reference
module S=Shell.Syntax
let context=Lwt.new_key()
let checked=ref 0
let make_effects ~mode ~fault ~kind slots =
 let events=ref[]and remaining=ref fault and buffers=ref[]and serial=ref 0 and pending=Queue.create()in
 let log event=events:=(Printf.sprintf"%d:%s"(Option.value~default:(-1)(Lwt.get context))event)::!events;
  match !remaining with None->()|Some 0->if kind mod 2=0 then failwith"redirection primitive fault"else invalid_arg"redirection primitive fault"|Some n->remaining:=Some(n-1)in
 let effects={A.view=(function S.W text->P.Word text|S.Redir op->P.Redirect op|S.Heredoc slot->P.Heredoc slot|_->P.Other);
  parse=(fun text->log("parse:"^text);int_of_string_opt text);
  buffer=(fun()->log"buffer";incr serial;let buffer= !serial,Buffer.create 8 in buffers:=buffer::!buffers;if kind>=2 then log"buffer-created";buffer);
  expand=(fun text->
   log("expand:"^text);List.iter(fun slot->slot:= !slot^"!")slots;List.iter(fun(_,buffer)->Buffer.add_string buffer "+")!buffers;
   let words=if text="joined"then["two";"words"]else[text]in
   match mode with
   |0->Lwt.return words
   |1->let promise,waiter=Lwt.wait()in Queue.add(fun()->Lwt.wakeup waiter words)pending;promise
   |2->Lwt.fail(Failure"expansion rejected")
   |3->raise(Failure"expansion thrown")
   |_->let promise,waiter=Lwt.wait()in Queue.add(fun()->Lwt.wakeup_exn waiter(Failure"expansion rejected"))pending;promise)
 }in effects,events,buffers,pending
let normalize slots buffers plan=
 let input=plan.P.plan_input and output=plan.P.plan_output in
 input.P.input_file,
 Option.map(fun(slot,expand)->
  let rec find n=function[]->failwith"heredoc handle identity changed"|value::rest->if value==slot then n else find(n+1)rest in find 0 slots,expand) (input.P.input_here),
 input.P.input_descriptor,output.P.output_one,output.P.output_two,
 List.map(fun(name,(append,(id,buffer)))->if List.assoc id buffers != buffer then failwith"file buffer handle identity changed";name,append,id,Buffer.contents buffer)(P.ordered_files plan),plan.P.plan_aliases
let observe slots start events buffers pending=
 let result=try`Promise(Lwt.with_value context(Some 777)start)with error->`Thrown error in
 let snapshot()=
  let result=match result with`Thrown e->`Throw(Printexc.to_string e)|`Promise p->match Lwt.state p with
    Lwt.Return plan->`Return(normalize slots !buffers plan)|Lwt.Fail error->`Fail(Printexc.to_string error)|Lwt.Sleep->`Sleep in
  result,List.rev !events,List.map(fun(id,b)->id,Buffer.contents b)!buffers,List.map(fun slot-> !slot)slots,Queue.length pending
 in
 let states=ref[snapshot()]in
 while not(Queue.is_empty pending)do let resolve=Queue.take pending in
  Lwt.with_value context(Some 999)resolve;states:=snapshot()::!states done;
 List.rev !states
let check ?(mode=0) ?fault ?(kind=0) tokens=
 incr checked;
 let slots=List.filter_map(function S.Heredoc slot->Some slot|_->None)tokens in
 let original=List.map(fun slot-> !slot)slots in
 let old,oe,ob,op=make_effects~mode~fault~kind slots in
 let expected=observe slots(fun()->O.scan old tokens)oe ob op in
 List.iter2(fun slot text->slot:=text)slots original;
 let fresh,ne,nb,np=make_effects~mode~fault~kind slots in
 let actual=observe slots(fun()->A.scan fresh tokens)ne nb np in
 if expected<>actual then failwith(Printf.sprintf"redirection mismatch case=%d mode=%d fault=%s old=%s new=%s"!checked mode
  (match fault with None->"none"|Some n->string_of_int n)(Marshal.to_string expected[]|>String.escaped)(Marshal.to_string actual[]|>String.escaped))
let ()=
 let slot1=ref"same"and slot2=ref"same"in
 let words=["";"file";"other";"joined";"/dev/null";"/dev/stdout";"/dev/stderr";"-";"0";"1";"2";"3";"01";"0x3";"bad";string_of_int min_int;string_of_int max_int]in
 let operators=[">";"1>";">>";"1>>";"2>";"2>>";"&>";"&>>";"<";"0<";"<<<";"<&";"0<&";">&";"2>&";"3>&";"3<&";"-1>&";"01>&";"0x3>&";"bad>&";"0<&";"";"unknown";"x";"&"]in
 check[];
 List.iter(fun op->List.iter(fun word->check[S.Redir op;S.W word])words)operators;
 let chunks=List.concat_map(fun op->List.map(fun word->[S.Redir op;S.W word])["file";"other";"1";"2";"3";"-";"bad"])[">";">>";"2>";"&>";"<&";"3>&";"4>&";"1>&";"2>&";"9<&"]in
 List.iter(fun first->List.iter(fun second->check(first@second))chunks)chunks;
 List.iter(fun tokens->List.iter(fun mode->check~mode tokens)[0;1;2;3;4];List.iter(fun kind->for fault=0 to 14 do List.iter(fun mode->check~mode~kind~fault tokens)[0;1]done)[0;1;2;3])
  [[S.Redir">";S.W"file";S.Redir">>";S.W"file";S.Redir"2>&";S.W"1"];
   [S.Redir"3>&";S.W"1";S.Redir">";S.W"file";S.Redir"2>&";S.W"3";S.Redir"3>&";S.W"2"];
   [S.Redir"9<&";S.W"0";S.Redir"0<";S.W"file";S.Redir"10>&";S.W"9"];
   [S.Redir"<&";S.W"3";S.Redir"<&";S.W"bad"];
   [S.Heredoc slot1;S.W"\001H\002";S.Redir">";S.W"file";S.Heredoc slot2];
   [S.Heredoc slot1;S.W"notmarker";S.Heredoc slot2;S.W"\001H\002"];
   [S.Redir"unknown";S.W"bad";S.Redir"3>&";S.W"0x3"]];
 let alphabet=[S.W"x";S.W"\001H\002";S.Redir">";S.Redir"3>&";S.Redir"unknown";S.Op"|";S.Heredoc slot1;S.Heredoc slot2]in
 let rec sequences n reversed=check(List.rev reversed);if n>0 then List.iter(fun token->sequences(n-1)(token::reversed))alphabet in sequences 4[];
 let random=Random.State.make[|1729;42|]in
 for _=1 to 10000 do
  let items=List.concat(List.init(Random.State.int random 15)(fun _->if Random.State.int random 5=0 then[List.nth alphabet(Random.State.int random(List.length alphabet))]else[S.Redir(List.nth operators(Random.State.int random(List.length operators)));S.W(List.nth words(Random.State.int random(List.length words)))]))in
  check~mode:(Random.State.int random 2)items
 done;
 for byte=0 to 255 do let prefix=String.make 1(Char.chr byte)in
  List.iter(fun ending->List.iter(fun word->check[S.Redir(prefix^ending);S.W word])["1";"2";"3";"-";"bad"])[">&";"<&"]
 done;
 check(List.concat(List.init 1000(fun id->[S.Redir ">";S.W("file"^string_of_int id)]))@List.concat(List.init 10000(fun _->[S.Redir ">>";S.W"file0"])));
 check(List.init 100000(fun _->S.W"ignored"));
 Printf.printf"shell redirection scans: %d plans/handle identities/ordered primitive effects/async phases passed\n%!"!checked
