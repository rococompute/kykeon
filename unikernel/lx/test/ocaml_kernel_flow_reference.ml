(* Exact frozen 7932da6 field expressions, unchanged. *)
open Lwt.Infix
open Kernel_flow_native
let async_close : sock -> Net.flow -> unit = (fun s f -> Lwt.async (fun () -> Lwt.catch (fun () -> Lwt.bind s.wq f.Net.close) (fun _ -> Lwt.return_unit)))
let queue_write (k:sock) = (fun data complete -> match k.flow with None -> assert false | Some flow ->
      k.wq <- Lwt.bind k.wq (fun () -> flow.write data >|= fun result -> complete (Result.is_ok result)))
