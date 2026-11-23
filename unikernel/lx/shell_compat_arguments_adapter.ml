(* Preparation returns before the checked delegate is tail-called by Shell:
   the old command frame stays live during argument/context preparation only. *)
module P=Shell_compat_arguments
type strings={filter:(string->bool)->string list->string list;starts:string->string->bool;length:string->int;substring:string->int->int->string;context:(unit->Cmd.ctx)->Cmd.ctx}
let native={filter=List.filter;starts=Cmd.starts_with;length=String.length;substring=String.sub;context=(fun make->make())}
let rec strip sort regex default args=match P.strip_step sort regex default args with
 |P.Strip_done args->args|P.Strip_more next->strip sort regex default next
let rec execute native context=function
 |P.Ready(context,algorithm,args)->context,algorithm,args
 |P.Context next->let value=native.context context in execute native context(next value)
 |P.Filter(ignore,hidden,encoding,args,next)->filter_phase native context ignore hidden encoding args next
 |P.Strip(sort,regex,default,args,next)->let values=strip sort regex default args in execute native context(next values)
 |P.Length(name,next)->let value=native.length name in execute native context(next value)
 |P.Substring(name,start,count,next)->let value=native.substring name start count in execute native context(next value)
and filter_phase native context ignore hidden encoding args next=
 let values=native.filter(P.keep ignore hidden encoding native.starts)args in
 execute native context(next values)
let grep_result(context,_,args)=context,args
let prefixed context prefix args=grep_result(execute native context(P.prefixed prefix args))
let ugrep context ~ignore ~hidden ~encoding args=grep_result(execute native context(P.ugrep ignore hidden encoding args))
let bfs context ~sort ~regex ~default args=grep_result(execute native context(P.bfs sort regex default args))
let checksum context name args=match execute native context(P.checksum name args)with context,Some algorithm,args->algorithm,context,args|_->assert false
