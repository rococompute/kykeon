(* Resource regressions exercise the generated production functions directly.
   Allocation assertions allow fixed extraction overhead, but no input-sized
   discarded string copies. Large lists must retain native tail-safe behavior. *)
module X=Find_xargs
module XA=Find_xargs_adapter
module A=Find_action
module AA=Find_action_native
module E=Find_expression
module P=Find_predicate
module PA=Find_predicate_factory
let checked=ref 0
let check label condition=incr checked;if not condition then failwith label
let allocated fn=
 let before=Gc.allocated_bytes()in let value=fn()in let bytes=Gc.allocated_bytes()-.before in value,bytes
let bounded label before after=check(label^" allocated an unused input-sized tail")(after<=before+.65536.)
let long_inputs()=
 let text=String.make(64*1024*1024)'x'in
 let parts=[text]in
 let old,old_alloc=allocated(fun()->match List.rev parts with ""::rest->List.rev rest|_->parts)in
 let current,new_alloc=allocated(fun()->X.drop_last_empty parts)in
 let drop_old=old_alloc and drop_new=new_alloc in
 check "drop_last_empty list identity"(current==parts&&old==parts);bounded "drop_last_empty"old_alloc new_alloc;
 let original value=match value with Some ";"->None|Some "+"when false->None|Some text->Some text|None->None in
 let _,old_alloc=allocated(fun()->original(Some text))in
 let result,new_alloc=allocated(fun()->A.compile_step(A.Collected("-exec",[],Some text)))in
 (match result with A.C_more(A.Collect(_, [kept]))->check "collected long word identity"(kept==text)|_->failwith"collected word changed");
 bounded "collected argument"old_alloc new_alloc;let collected_new=new_alloc in
 let _,guard_alloc=allocated(fun()->A.compile_step(A.Collected("-exec",[text],Some "+")))in
 bounded "plus guard"old_alloc guard_alloc;
 let original_error text=if String.length text>1&&text.[0]='-'then "unknown predicate `"^text^"'"else"paths must precede expression: `"^text^"'"in
 let expected,old_alloc=allocated(fun()->String.length(original_error text))in
 Gc.full_major();
 let result,new_alloc=allocated(fun()->A.compile_step(A.Compile text))in
 (match result with A.C_error message->check "long unknown error length"(String.length message=expected)|_->failwith"unknown token accepted");
 bounded "unknown action dispatch"old_alloc new_alloc;
 let ((_,paths),tokens),path_alloc=allocated(fun()->E.initial[text])in
 check "long starting path retained"(tokens=[]&&match paths with[kept]->kept==text|_->false);
 bounded "long path selection"0. path_alloc;
 let _,grammar_alloc=allocated(fun()->E.step{E.tokens=[text];frames=[];parsing=E.Calling E.Call_not})in
 bounded "long grammar token"0. grammar_alloc;
 let controls=P.{follow=ref false;maxdepth=ref None;mindepth=ref 0;depth_first=ref false;regex_bre=ref true}in
 let native=PA.compilation(fun _->failwith"unknown token consumed an argument")(fun _->None)controls in
 let result,predicate_alloc=allocated(fun()->P.compile native text)in
 check "long unknown predicate is unhandled"(match result with P.Unhandled->true|_->false);
 bounded "long predicate dispatch"0. predicate_alloc;
 let result,public_alloc=allocated(fun()->PA.build ~now:0.
  ~arg:(fun _->failwith"unknown token consumed an argument") ~lookup:(fun _->None) controls text)in
 check "long unknown predicate is unhandled through labelled public build"(result=Ok None);
 bounded "long public predicate dispatch"predicate_alloc public_alloc;
 Printf.printf"Find resource: 64MiB drop %.0f/%.0f bytes, collected %.0f bytes, grammar %.0f bytes, predicate %.0f bytes\n%!"
  drop_old drop_new collected_new grammar_alloc predicate_alloc
let filter_order name filter=
 for fail_at=0 to 5 do
  let run filter=
   let trace=ref[]in let result=try Ok(filter(fun value->trace:=value:: !trace;if value=fail_at then failwith"predicate fault";value mod 2=0)[0;1;2;3;4])
    with error->Error(Printexc.to_string error)in result,List.rev !trace in
  check(name^" predicate order/fault prefix")(run List.filter=run filter)
 done
let large_lists()=
 let count=1000000 and word="argument"and tail="tail"in
 let values=List.init count(fun _->word)in
 let check_values label expected values=check label(List.length values=expected);check(label^" first identity")(List.hd values==word)in
 check_values "xargs kept filter"count(X.filter_tail(fun _->true)values);
 check_values "find action kept filter"count(A.filter_tail(fun _->true)values);
 check_values "xargs tail append"(count+1)(X.append_tail values[tail]);
 check_values "action tail append"(count+1)(A.append_tail values[tail]);
 let result=X.step XA.intrinsics(X.Execute([],values,None,[X.Args[tail]],0))in
 (match result with X.Before_run(None,X.Run(_,_,_,argv,_,_))->check_values "xargs command argv"(count+1)argv|_->failwith"xargs invocation plan changed");
 let command=values@["{}"]in
 (match A.compile_step(A.Exec_ready("-exec",command,true))with
 |A.C_add_batch(base,_)->check_values "exec plus kept base"count base|_->failwith"exec plus compilation changed");
 let noop _=Lwt.return_unit in
 let ctx={Cmd.cwd="/";env=[];out=noop;err=noop;stdin=Cmd.no_input;piped=false;run=(fun _~stdin:_~out:_->Lwt.return 0)}in
 let state=AA.create ctx false Exit in
 (match A.batch_step(AA.intrinsics state)values(ref[tail])with
 |A.Batch_run argv->check_values "find batch argv"(count+1)argv|_->failwith"nonempty batch skipped");
 (* Actual input with a million kept lines exercises both grouping filters. *)
 let input=String.concat"\n"values in
 (match X.prepare_groups XA.intrinsics[](Some"{}")input with
 |X.Inl(X.Lines lines)->check "replacement kept lines"(List.length lines=count)|_->failwith"replacement grouping changed");
 let observed=ref 0 in
 let native={XA.intrinsics with X.checked_chunks=(fun _ values->observed:=List.length values;X.Inl[])}in
 ignore(X.prepare_groups native["L",Some"1"]None input);
 check "line grouping kept lines"(!observed=count)
let ()=
 filter_order "xargs filter" X.filter_tail;filter_order "action filter" A.filter_tail;
 long_inputs();Gc.full_major();large_lists();
 Printf.printf"Find resource: %d long-input, million-entry, identity and callback-order checks passed\n%!"!checked
