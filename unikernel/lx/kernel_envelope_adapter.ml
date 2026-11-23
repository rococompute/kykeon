(* Native datatype elimination, scalar projections and canonical typed bridges.
   The three effect records keep their original independent capture boundaries. *)
module P=Kernel_envelope
type path_effects={arg:int->int;cstring:int->string;trace:unit->bool;info:string->unit;expand:string->string}
let rec path e=function
 |P.Path_arg(index,next)->path e(next(e.arg index))
 |P.Path_cstring(address,next)->path e(next(e.cstring address))
 |P.Path_trace next->path e(next(e.trace()))
 |P.Path_info(text,next)->e.info text;path e next
 |P.Path_expand text->e.expand text
let path_arg e index=path e(P.path index)
type ('d,'s,'v,'c) socket_effects={
 arg:int->int;lookup:int->'d option;
 inspect:'a. 'd->pair:(int->'a)->internet:('s->'a)->other:(unit->'a)->'a;
 error:'s->int;kind:'s->int;pair:int->'v;internet:int->int->'v;missing:unit->'v;other:unit->'v;
 noop:P.noop_role->'c;clear:'s->'c;perform:'v->'c->int->int->int->int->int;
}
(* Once a canonical view and its clear closure exist, descriptor lookup and
   projection operations must not survive into the argument-reading phase. *)
type ('v,'c) argument_effects={read_arg:int->int;perform_option:'v->'c->int->int->int->int->int}
let rec arguments e=function
 |P.Option_arg(index,next)->arguments e(next(e.read_arg index))
 |P.Option_perform(view,clear,level,option,data,length)->e.perform_option view clear level option data length
let rec socket e=function
 |P.Sock_arg(index,next)->socket e(next(e.arg index))
 |P.Sock_lookup(number,next)->socket e(next(e.lookup number))
 |P.Sock_inspect(descriptor,pair,internet,other)->socket e(e.inspect descriptor~pair~internet~other:(fun()->other))
 |P.Sock_error(payload,next)->socket e(next(e.error payload))
 |P.Sock_type(payload,next)->socket e(next(e.kind payload))
 |P.Sock_pair(creator,next)->socket e(next(e.pair creator))
 |P.Sock_internet(kind,error,next)->socket e(next(e.internet kind error))
 |P.Sock_missing next->socket e(next(e.missing()))
 |P.Sock_other next->socket e(next(e.other()))
 |P.Sock_noop(role,next)->socket e(next(e.noop role))
 |P.Sock_clear(payload,next)->socket e(next(e.clear payload))
 |P.Sock_arguments(view,clear)->let args={read_arg=e.arg;perform_option=e.perform}in arguments args(P.argument_start view clear)
let getsockopt e=socket e(P.getsockopt())
type unknown_effects={mem:unit->bool;replace:unit->unit;warn:unit->unit}
let rec unknown e=function
 |P.Unknown_mem next->unknown e(next(e.mem()))
 |P.Unknown_replace next->e.replace();unknown e next
 |P.Unknown_warn next->e.warn();unknown e next
 |P.Unknown_done status->status
let unimplemented e enosys=unknown e(P.unknown enosys)
