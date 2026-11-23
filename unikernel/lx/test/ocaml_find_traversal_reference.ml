(* Traversal frozen from bf6f6aa; VFS and callbacks are fake test primitives. *)
open Lwt.Infix
open Cmd
open Find_format_adapter
exception Quit
let resolver=ref(fun (_:bool) (_:string)->raise(Vfs.Err Vfs.enoent))
let children=ref Cmd.sorted_entries
let seen=ref List.memq
let joiner=ref Cmd.join
module Vfs=struct
 include Vfs
 let resolve ?(follow=true) ~cwd:_ path=(!resolver follow path,path)
end
module List=struct include List let memq node nodes= !seen node nodes end
let sorted_entries node= !children node
let join a b= !joiner a b
type context={cwd:string;err:string->unit Lwt.t}
let run ~follow ~maxdepth ~mindepth ~depth_first ~(eval:entry->bool Lwt.t) ~flush_out ~status ctx paths=
 let expr=()in let eval _=eval in
      let rec visit start display rel (lnode : Vfs.node) depth seen =
        let node = if !follow then (match lnode.kind with Symlink _ -> (match Vfs.resolve ~cwd:ctx.cwd display with n, _ -> n | exception Vfs.Err _ -> lnode) | _ -> lnode) else lnode in
        let e = { display; rel; node; lnode; depth; start; pruned = false } in
        let check () = if depth >= !mindepth then eval expr e >|= ignore else Lwt.return_unit in
        (if not !depth_first then check () else Lwt.return_unit) >>= fun () ->
        (match node.kind with
        | Dir _ when (match !maxdepth with Some m -> depth < m | None -> true) && (not e.pruned || !depth_first) && not (List.memq node seen) ->
            Lwt_list.iter_s (fun (name, child) -> visit start (join display name) (join rel name) child (depth + 1) (node :: seen)) (sorted_entries node)
        | _ -> Lwt.return_unit)
        >>= fun () -> if !depth_first then check () else Lwt.return_unit
      in
      Lwt.catch
        (fun () ->
          Lwt_list.iter_s
            (fun p ->
              match Vfs.resolve ~follow:true ~cwd:ctx.cwd p with
              | exception Vfs.Err _ -> status := 1; flush_out () >>= fun () -> ctx.err ("find: '" ^ p ^ "': No such file or directory\n")
              | _ ->
                  let lnode = match Vfs.resolve ~follow:false ~cwd:ctx.cwd p with n, _ -> n | exception Vfs.Err _ -> fst (Vfs.resolve ~cwd:ctx.cwd p) in
                  (* a starting point is followed (like -H) *)
                  let lnode = match lnode.kind with Symlink _ -> fst (Vfs.resolve ~cwd:ctx.cwd p) | _ -> lnode in
                  visit p p "" lnode 0 [] >>= flush_out)
            paths)
        (function Quit -> Lwt.return_unit | e -> Lwt.fail e)

