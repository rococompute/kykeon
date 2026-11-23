(* Native handle construction and original timer/pick/map/lock/bind scopes. *)
open Lwt.Infix
module P=Workspace_control
type('w,'l)operations={create_lock:unit->'l;normalize:string->string;
 make:string->int->string->string->'l->'w;
 sleep:int->unit Lwt.t;exchange:'w->string list->string list Lwt.t;
 pick:string list Lwt.t list->string list Lwt.t;
 token:'w->string;root:'w->string;lock:'w->'l;
 apply:string->string->unit;snapshot:string->string Lwt.t;
 with_lock:'l->(unit->unit Lwt.t)->unit Lwt.t}
let rec creation ops=function
 |P.Create_lock next->creation ops(next(ops.create_lock()))
 |P.Create_normalize(root,next)->creation ops(next(ops.normalize root))
 |P.Create_done(host,port,token,root,lock)->ops.make host port token root lock
 |P.Create_failed message->failwith message
let rec call ops=function
 |P.Call_timer(duration,failure,next)->let timer=ops.sleep duration >>=fun()->Lwt.fail_with failure in call ops(next timer)
 |P.Call_exchange(workspace,fields,next)->call ops(next(ops.exchange workspace fields))
 |P.Call_pick promises->ops.pick promises
let rec fetch_map ops=function
 |P.Fetch_root(workspace,next)->fetch_map ops(next(ops.root workspace))
 |P.Fetch_apply(root,bytes)->ops.apply root bytes
 |P.Fetch_failed message->failwith message
let rec fetch ops=function
 |P.Fetch_token(workspace,next)->fetch ops(next(ops.token workspace))
 |P.Fetch_call(workspace,fields,map)->call ops(P.call_start workspace fields)>|=fun reply->fetch_map ops(map reply)
let rec checkpoint_body ops=function
 |P.Checkpoint_root(workspace,next)->checkpoint_body ops(next(ops.root workspace))
 |P.Checkpoint_snapshot(root,next)->ops.snapshot root >>=fun bytes->checkpoint_body ops(next bytes)
 |P.Checkpoint_token(workspace,next)->checkpoint_body ops(next(ops.token workspace))
 |P.Checkpoint_call(workspace,fields)->call ops(P.call_start workspace fields)>|=P.checkpoint_success
let checkpoint ops=function
 |P.Checkpoint_lock(workspace,program)->ops.with_lock(ops.lock workspace)(fun()->checkpoint_body ops program)
let create ops host port token root=creation ops(P.create_start host port token root)
let run_call ops workspace fields=call ops(P.call_start workspace fields)
let run_fetch ops workspace=fetch ops(P.fetch_start workspace)
let run_checkpoint ops workspace=checkpoint ops(P.checkpoint_start workspace)
