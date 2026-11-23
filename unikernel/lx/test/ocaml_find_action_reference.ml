(* Find actions frozen from bf6f6aa; fake native storage/I/O observations. *)
include Ocaml_find_format_reference
open Lwt.Infix
open Cmd
exception Quit
type expr=Prim of(entry->bool Lwt.t)
let parent_reader=ref Vfs.parent
module Vfs=struct
 include Vfs
 let parent ~cwd path=call "parent" path;!parent_reader ~cwd path
 let entries node=call "entries" (Stdlib.string_of_int node.Vfs.ino);Vfs.entries node
end
module Hashtbl=struct
 include Hashtbl
 let length entries=call "directory-size" "";Hashtbl.length entries
 let remove entries name=call "remove" name;Hashtbl.remove entries name
end
module Buffer=struct
 include Buffer
 let add_string b text=call "append" text;Buffer.add_string b text
 let contents b=call "contents" "";Buffer.contents b
 let clear b=call "clear" "";Buffer.clear b
end
module Stubs=struct
 include Stubs
 let cut sub text=call "cut" (sub^":"^text);Stubs.cut sub text
end
let replace_all sub by s=let rec parts s=match Stubs.cut sub s with Some(x,y)->x::parts y|None->[s]in String.concat by(parts s)
type state={ctx:Cmd.ctx;has_action:bool ref;depth_first:bool ref;status:int ref;batches:(string list*string list ref)list ref;out:Buffer.t}
let flush st=let s=Buffer.contents st.out in Buffer.clear st.out;if s=""then Lwt.return_unit else st.ctx.out s
let compile st ~next ~arg t=
 let ctx=st.ctx and has_action=st.has_action and depth_first=st.depth_first and status=st.status and batches=st.batches and out=st.out in
 let flush_out()=flush st in
 let pure f=Prim(fun e->Lwt.return(f e))in
  let exec_prim name =
    has_action := true;
    let rec collect acc =
      match next () with
      | None -> raise (Bad ("missing argument to `" ^ name ^ "'"))
      | Some ";" -> (List.rev acc, false)
      | Some "+" when (match acc with "{}" :: _ -> true | _ -> false) -> (List.rev acc, true)
      | Some a -> collect (a :: acc)
    in
    let cmd, plus = collect [] in
    if cmd = [] then raise (Bad ("missing argument to `" ^ name ^ "'"));
    let subst path = List.map (fun a -> replace_all "{}" path a) in
    let target e = if name = "-execdir" || name = "-okdir" then "./" ^ Filename.basename e.display else e.display in
    let wrap e argv = if name = "-execdir" || name = "-okdir" then [ "sh"; "-c"; "cd \"$1\" && shift && exec \"$@\""; "sh"; Filename.dirname e.display ] @ argv else argv in
    if name = "-ok" || name = "-okdir" then pure (fun _ -> false)
    else if plus then begin
      let base = List.filter (( <> ) "{}") cmd in
      let acc = ref [] in
      batches := (base, acc) :: !batches;
      pure (fun e -> acc := target e :: !acc; true)
    end
    else Prim (fun e -> flush_out () >>= fun () -> ctx.run (wrap e (subst (target e) cmd)) ~stdin:no_input ~out:ctx.out >|= fun rc -> rc = 0)
  in
 let value=match t with
        | "-print" -> has_action := true; pure (fun e -> Buffer.add_string out (e.display ^ "\n"); true)
        | "-print0" -> has_action := true; pure (fun e -> Buffer.add_string out (e.display ^ "\000"); true)
        | "-printf" -> has_action := true; let fmt = arg t in pure (fun e -> Buffer.add_string out (printf_directive e fmt); true)
        | "-fprint" | "-fprint0" | "-fls" -> has_action := true; ignore (arg t); pure (fun _ -> true)
        | "-ls" ->
            has_action := true;
            pure (fun e ->
                Buffer.add_string out
                  (Printf.sprintf "%9d %6d %s %3d agent agent %8d %s %s%s\n" e.node.ino ((Vfs.size e.node + 1023) / 1024) (perm_string e.lnode) e.node.nlink (Vfs.size e.node) (ls_time e.node.mtime) e.display
                     (match e.lnode.kind with Symlink s -> " -> " ^ s | _ -> ""));
                true)
        | "-delete" ->
            has_action := true;
            depth_first := true;
            Prim
              (fun e ->
                match Vfs.parent ~cwd:ctx.cwd e.display with
                | dir, name -> (
                    match e.lnode.kind with
                    | Dir h when Hashtbl.length h > 0 -> status := 1; ctx.err ("find: cannot delete '" ^ e.display ^ "': Directory not empty\n") >|= fun () -> false
                    | _ -> if e.display = "." then Lwt.return true else (Hashtbl.remove (Vfs.entries dir) name; Lwt.return true))
                | exception Vfs.Err _ -> Lwt.return false)
        | "-prune" -> pure (fun e -> e.pruned <- true; true)
        | "-quit" -> Prim (fun _ -> Lwt.fail Quit)
        | "-exec" | "-execdir" | "-ok" | "-okdir" -> exec_prim t
        | t when String.length t > 1 && t.[0] = '-' -> raise (Bad ("unknown predicate `" ^ t ^ "'"))
        | t -> raise (Bad ("paths must precede expression: `" ^ t ^ "'")) in match value with Prim f->f
let finish st=flush st >>=fun()->
 Lwt_list.iter_s(fun(base,acc)->if !acc=[]then Lwt.return_unit else st.ctx.run(base@List.rev !acc)~stdin:no_input~out:st.ctx.out >|=fun rc->if rc<>0 then st.status:=1)(List.rev !(st.batches))
 >|=fun()-> !(st.status)
