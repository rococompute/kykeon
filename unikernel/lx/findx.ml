(* find and xargs for the dummy shell, following GNU findutils 4.10.

   find: -H/-L/-P; expressions with ( ) ! -not -a -and -o -or , and the
   tests -name -iname -path -ipath -wholename -regex -iregex -lname -type
   -xtype -size -empty -newer -mtime -mmin -atime -amin -ctime -cmin -perm
   -executable -readable -writable -user -group -links -inum -samefile -true
   -false; global options -maxdepth -mindepth -depth -follow -xdev -regextype
   ...; actions -print -print0 -printf -ls -delete -prune -quit -exec ... ;
   -exec ... {} + -execdir -ok (never confirmed).  No action means -print.

   xargs: blank/quote splitting, -0, -d, -n, -L, -I/-i, -r, -t, -a, -P
   (runs sequentially), exit 123/124/127 like GNU. *)

open Lwt.Infix
open Cmd

type entry = Find_format_adapter.entry = {
  display : string; (* the path as find prints it *)
  rel : string; (* relative to its starting point, for %P *)
  node : Vfs.node; (* followed if -L *)
  lnode : Vfs.node; (* the link itself *)
  depth : int;
  start : string;
  mutable pruned : bool;
}

exception Quit

let replace_all = Find_xargs_adapter.replace_all
exception Bad of string

type 'a expression = 'a Find_expression.expr =
  | And of 'a expression * 'a expression
  | Or of 'a expression * 'a expression
  | Not of 'a expression
  | Comma of 'a expression * 'a expression
  | Prim of 'a
type expr = (entry -> bool Lwt.t) expression

let kind_char = Find_format_adapter.kind_char
let perm_string = Find_format_adapter.perm_string
let months = Find_format_adapter.months
let tm_of = Find_format_adapter.tm_of
let ls_time = Find_format_adapter.ls_time
let size_units spec = match Find_format_adapter.size_units spec with Ok result -> result | Error message -> raise (Bad message)
let num_cmp spec = match Find_format_adapter.num_cmp spec with Ok result -> result | Error message -> raise (Bad message)
let cmp_ok = Find_format_adapter.cmp_ok
let parse_perm = Find_format_adapter.parse_perm
let printf_directive = Find_format_adapter.printf_directive

let find ctx args =
  let (follow, paths), toks = Find_expression.initial args in
  let follow = ref follow and maxdepth = ref None and mindepth = ref 0 and depth_first = ref false and regex_bre = ref true in
  let has_action = ref false in
  let status = ref 0 in
  let batches : (string list * string list ref) list ref = ref [] in
  let out = Buffer.create 1024 in
  let flush_out () = let s = Buffer.contents out in Buffer.clear out; if s = "" then Lwt.return_unit else ctx.out s in
  let now = !Vfs.now () in
  let lookup_node p = match Vfs.resolve ~cwd:ctx.cwd p with n, _ -> Some n | exception Vfs.Err _ -> None in
  let stream = ref toks in
  let next () = match !stream with t :: r -> stream := r; Some t | [] -> None in
  let arg name = match next () with Some a -> a | None -> raise (Bad ("missing argument to `" ^ name ^ "'")) in
  let pure f = Prim (fun e -> Lwt.return (f e)) in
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
  let primary () =
    match next () with
    | None -> raise (Bad "invalid expression")
    | Some t -> (
        let controls = Find_predicate_adapter.{ follow; maxdepth; mindepth; depth_first; regex_bre } in
        match Find_predicate_adapter.build ~now ~arg ~lookup:lookup_node controls t with
        | Error message -> raise (Bad message)
        | Ok (Some predicate) -> Prim predicate
        | Ok None -> match t with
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
        | t -> raise (Bad ("paths must precede expression: `" ^ t ^ "'")))
  in
  match (if toks = [] then pure (fun _ -> true) else
    match Find_expression_adapter.parse_with primary stream with Ok tree -> tree | Error message -> raise (Bad message)) with
  | exception Bad m -> ctx.err ("find: " ^ m ^ "\n") >|= fun () -> 1
  | expr ->
      let expr = Find_expression.default_action !has_action expr (fun e -> Buffer.add_string out (e.display ^ "\n"); Lwt.return true) in
      let eval = Find_expression_adapter.evaluate in
      Find_traversal_adapter.traverse ~cwd:ctx.cwd ~follow ~maxdepth ~mindepth ~depth_first
        ~is_quit:(function Quit -> true | _ -> false) ~evaluate:(eval expr)
        ~flush:flush_out ~report:ctx.err ~status paths
      >>= fun () ->
      flush_out () >>= fun () ->
      Lwt_list.iter_s
        (fun (base, acc) -> if !acc = [] then Lwt.return_unit else ctx.run (base @ List.rev !acc) ~stdin:no_input ~out:ctx.out >|= fun rc -> if rc <> 0 then status := 1)
        (List.rev !batches)
      >|= fun () -> !status

(* ---------- xargs ---------- *)

let xargs_spec = Find_xargs_adapter.spec
let split_quoted = Find_xargs_adapter.split_quoted
let delim_of = Find_xargs_adapter.delim_of
let xargs = Find_xargs_adapter.xargs
