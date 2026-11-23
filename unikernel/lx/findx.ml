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
  let state = Find_action_adapter.create ctx follow Quit in
  let follow = state.follow and maxdepth = state.maxdepth and mindepth = state.mindepth
  and depth_first = state.depth_first and regex_bre = state.regex_bre in
  let status = state.status in
  let flush_out () = Find_action_adapter.flush state in
  let now = !Vfs.now () in
  let lookup_node = Find_action_adapter.lookup state in
  let stream = ref toks in
  let next () = match !stream with t :: r -> stream := r; Some t | [] -> None in
  let arg = Find_action_adapter.argument next (fun message -> Bad message) in
  let primary () =
    let t = Find_action_adapter.primary_token next (fun message -> Bad message) in
    let controls = Find_predicate_adapter.{ follow; maxdepth; mindepth; depth_first; regex_bre } in
    match Find_predicate_adapter.build ~now ~arg ~lookup:lookup_node controls t with
    | Error message -> raise (Bad message)
    | Ok (Some predicate) -> Prim predicate
    | Ok None -> match Find_action_adapter.compilation state ~argument:arg ~next t with
      | Error message -> raise (Bad message)
      | Ok op -> Prim (Find_action_adapter.evaluate state op)
  in
  match (if toks = [] then Prim (Find_action_adapter.evaluate state (Find_action.Noop true)) else
    match Find_expression_adapter.parse_with primary stream with Ok tree -> tree | Error message -> raise (Bad message)) with
  | exception Bad m -> ctx.err ("find: " ^ m ^ "\n") >|= fun () -> 1
  | expr ->
      let expr = Find_expression.default_action !(state.has_action) expr (Find_action_adapter.evaluate state (Find_action.Print "\n")) in
      let eval = Find_expression_adapter.evaluate in
      Find_traversal_adapter.traverse ~cwd:ctx.cwd ~follow ~maxdepth ~mindepth ~depth_first
        ~is_quit:(function Quit -> true | _ -> false) ~evaluate:(eval expr)
        ~flush:flush_out ~report:ctx.err ~status paths
      >>= fun () ->
      Find_action_adapter.finish state

(* ---------- xargs ---------- *)

let xargs_spec = Find_xargs_adapter.spec
let split_quoted = Find_xargs_adapter.split_quoted
let delim_of = Find_xargs_adapter.delim_of
let xargs = Find_xargs_adapter.xargs
