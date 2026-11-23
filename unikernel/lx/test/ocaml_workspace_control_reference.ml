(* Frozen original create/call/fetch/checkpoint from d8c3bb9. Fake/offline
   primitives retain native Lwt/mutex scopes and share the opaque tie choice. *)
module T=Workspace_control_trace
module Lwt=T.Lwt
module Lwt_mutex=T.Lwt_mutex
module Vfs=T.Vfs
module Mirage_sleep=T.Mirage_sleep
open Lwt.Infix
type t=T.workspace={mutable host:string;mutable port:int;mutable token:string;mutable root:string;mutable lock:Lwt_mutex.t}
let exchange workspace fields=(!T.exchange)workspace fields
let snapshot root=(!T.snapshot)root
let apply root bytes=(!T.apply)root bytes
let create ~host ~port ~token ~root =
  if token="" || root="/" || root="" then failwith "workspace requires a capability and a non-root directory";
  {host;port;token;root=Vfs.normalize ~cwd:"/" root;lock=Lwt_mutex.create()}
let call t fields = Lwt.pick [exchange t fields;
  (Mirage_sleep.ns 150_000_000_000L >>= fun () -> Lwt.fail_with "workspace backend timeout")]
let fetch t = call t ["fetch";t.token] >|= function [bytes]->apply t.root bytes|_->failwith "invalid workspace fetch"
let checkpoint t = Lwt_mutex.with_lock t.lock(fun () -> snapshot t.root >>= fun bytes ->
  call t ["checkpoint";t.token;bytes] >|= fun _ -> ())
