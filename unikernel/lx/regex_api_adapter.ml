(* The exception-pattern arm protects only parse invocation, just as the
   original wrapper. AST choices use the existing checked parser policy. *)
module P=Regex_api
type ('a,'c,'r,'y) operations={parse:'y->string->'a*int;icase:bool->'a->'a;prepare:'y->'a->'a;
 literal:bool->string->'a;compile:'a->'c;record:'c->int->'r;classify:exn->exn P.problem}
let finish=function P.Done value->value|P.Raise error->raise error|_->assert false
(* Each tail dispatcher drops the consumed action and capability frame before
   invoking a primitive. Only the capabilities used by later Source stages are
   retained through a callback. *)
let invoke_parse parse classify after syntax pattern next failed=
 match parse syntax pattern with
 |value->after(next value)|exception error->finish(failed(classify error))
let parse_phase parse classify after=function
 |P.Parse(syntax,pattern,next,failed)->invoke_parse parse classify after syntax pattern next failed
 |work->finish work
let invoke_icase icase after enabled tree next=let value=icase enabled tree in after(next value)
let icase_phase icase after=function
 |P.Icase(enabled,tree,next)->invoke_icase icase after enabled tree next|work->finish work
let invoke_prepare prepare after syntax tree next=let value=prepare syntax tree in after(next value)
let prepare_phase prepare after=function
 |P.Prepare(syntax,tree,next)->invoke_prepare prepare after syntax tree next|work->finish work
let invoke_literal literal after enabled text next=let value=literal enabled text in after(next value)
let literal_phase literal after=function
 |P.Literal(enabled,text,next)->invoke_literal literal after enabled text next|work->finish work
let invoke_compile compile after tree next=let value=compile tree in after(next value)
let compile_phase compile after=function
 |P.Compile(tree,next)->invoke_compile compile after tree next|work->finish work
let invoke_record record value groups next=let value=record value groups in finish(next value)
let record_phase record=function
 |P.Record(value,groups,next)->invoke_record record value groups next|work->finish work
let run_tree {parse;icase;classify;_} work=parse_phase parse classify(icase_phase icase finish)work
let run_compiled {parse;icase;prepare;compile;record;classify;_} work=
 parse_phase parse classify(icase_phase icase(prepare_phase prepare(compile_phase compile(record_phase record))))work
let run_fixed {literal;compile;record;_} work=literal_phase literal(compile_phase compile(record_phase record))work
let tree e work=match run_tree e work with P.Tree value->Ok value|P.Rejected message->Error message|_->assert false
let compiled e work=match run_compiled e work with P.Built value->Ok value|P.Rejected message->Error message|_->assert false
let fixed e work=match run_fixed e work with P.Built value->value|_->assert false
let offsets offset values=
 (* Tail dispatch drops the plan/group-list frame before engine callbacks, as
    native List.map drops a consumed head before invoking its mapper. *)
 let[@tail_mod_cons] rec loop values=dispatch(P.map_step values)
 and[@tail_mod_cons] dispatch=function
 |P.Map_done->[]
 |P.Map_single(group,index)->(one [@tailcall false]) group index
 |P.Map_pair(first,second,index,remaining)->two first second index remaining
 and one group index=[offset group index]
 and[@tail_mod_cons] two first second index remaining=
   let a=offset first index in let b=offset second index in
   (* Stdlib's two-head map keeps its second head live through that call. *)
   ignore(Sys.opaque_identity second);a::b::loop remaining
 in loop values
