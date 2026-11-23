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
  Find_command_adapter.run ~failure:(fun message -> Bad message)
    ~catch_bad:(fun body -> try Ok (body ()) with Bad message -> Error message)
    ~quit:Quit ~is_quit:(function Quit -> true | _ -> false) ctx args

(* ---------- xargs ---------- *)

let xargs_spec = Find_xargs_adapter.spec
let split_quoted = Find_xargs_adapter.split_quoted
let delim_of = Find_xargs_adapter.delim_of
let xargs = Find_xargs_adapter.xargs
