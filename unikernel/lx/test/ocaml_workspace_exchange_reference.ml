(* Frozen original Workspace.exchange from d8c3bb9; fake Net and observed
   string/codec primitives only. No actual network operation is available. *)
open Lwt.Infix
type t=Workspace_exchange_trace.workspace={mutable host:string;mutable port:int;mutable token:string;mutable root:string;lock:Lwt_mutex.t;marker:bytes}
module Net=Workspace_exchange_trace.Net
module Buffer=Workspace_exchange_trace.Buffer
module String=Workspace_exchange_trace.String
module Char=Workspace_exchange_trace.Char
let limit=67108864
let encode=Workspace_exchange_trace.encode
let decode=Workspace_exchange_trace.decode
let put_int=Workspace_exchange_trace.put_int
let exchange t fields =
  if not (!Net.allowed t.host t.port) then Lwt.fail_with "workspace endpoint is outside egress policy" else
  let stack=match !Net.stack with Some s->s|None->failwith "no network stack" in
  stack.connect t.host t.port >>= function
  | Error e->Lwt.fail_with e
  | Ok flow -> Lwt.finalize(fun () ->
      let request=encode fields in let h=Buffer.create 4 in put_int h (String.length request);
      flow.write (Buffer.contents h^request) >>= function
      | Error e->Lwt.fail_with e
      | Ok () ->
        let pending=ref "" in
        let rec exactly n =
          if String.length !pending>=n then (let x=String.sub !pending 0 n in pending:=String.sub !pending n (String.length !pending-n);Lwt.return x)
          else flow.read() >>= function
            | `Data s when String.length !pending+String.length s<=limit+4 -> pending:= !pending^s;exactly n
            | _ -> Lwt.fail_with "workspace transport ended or exceeded limit" in
        exactly 4 >>= fun h -> let n=ref 0 in String.iter(fun c->n:=(!n lsl 8) lor Char.code c) h;
        if !n<0 || !n>limit then Lwt.fail_with "workspace frame exceeds limit" else
        exactly !n >|= fun s -> match decode s with
        | "ok"::result->result | "error"::why::_->failwith ("workspace backend: "^why)
        | _->failwith "invalid workspace response") flow.close