open Lwt.Infix
exception Fault
let context=Lwt.new_key()
let events=ref []and count=ref 0 and fault=ref None and inject=ref(fun()->raise Fault)
let hook=ref(fun _->())and state=ref(fun()->"")
let emit text=events:=(Printf.sprintf"%d:%s:%s"(Option.value~default:(-1)(Lwt.get context))text((!state)()))::!events;
 let n= !count in incr count;if Some n= !fault then(!inject)();(!hook)text
let locks:Lwt_mutex.t list ref=ref[]
let lock_id lock=let rec find i=function []->locks:= !locks@[lock];i|head::tail->if head==lock then i else find(i+1)tail in find 0 !locks
let reset()=events:=[];count:=0;fault:=None;hook:=(fun _->());state:=(fun()->"");locks:=[]
type workspace={mutable host:string;mutable port:int;mutable token:string;mutable root:string;mutable lock:Lwt_mutex.t}
let sleep:(int64->unit Lwt.t)ref=ref(fun _->fst(Lwt.task()))
let exchange:(workspace->string list->string list Lwt.t)ref=ref(fun _ _->Lwt.return[])
let snapshot:(string->string Lwt.t)ref=ref(fun _->Lwt.return"")
let apply:(string->string->unit)ref=ref(fun _ _->())
module Mirage_sleep=struct let ns duration=(!sleep)duration end
module Vfs=struct let normalize ~cwd root=emit("normalize:"^cwd^":"^root);Vfs.normalize ~cwd root end
module Lwt_mutex=struct
 include Lwt_mutex
 let create()=emit"mutex.create";let lock=Lwt_mutex.create()in ignore(lock_id lock);lock
 let with_lock lock body=let id=lock_id lock in emit("lock.start:"^string_of_int id);
  Lwt_mutex.with_lock lock(fun()->emit("lock.acquired:"^string_of_int id);body())
end
let pick promises=
 let status p=match Lwt.state p with Lwt.Return _->"return"|Lwt.Fail e->Printexc.to_string e|Lwt.Sleep->"sleep"in
 emit("pick:"^String.concat","(List.map status promises));
 (* Control only the scheduler's private random tie choice in the oracle.
    Production continues to use unmodified Lwt.pick. *)
 let failed=List.filter(fun p->match Lwt.state p with Lwt.Fail _->true|_->false)promises in
 let ready=if failed<>[]then failed else List.filter(fun p->match Lwt.state p with Lwt.Return _->true|_->false)promises in
 match ready with first::_::_->List.iter Lwt.cancel promises;first|_->Lwt.pick promises
let observed_pick=pick
module Raw_lwt=Lwt
module Lwt=struct include Raw_lwt let pick=observed_pick end
