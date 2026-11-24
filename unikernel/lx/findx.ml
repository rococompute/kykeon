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

type entry = Soma_owned_820a0aa92e5cd1bdf329209497db000b2be1311d8bcf2cc950e26fed4f0082d1.t = {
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

let kind_char, (perm_string, (months, (tm_of, (ls_time,
    (parse_size_units, (parse_number, (parse_perm, (printf_directive, (_, _))))))))) =
  Find_format_native.commands
let size_units spec = match parse_size_units spec with Ok result -> result | Error message -> raise (Bad message)
let num_cmp spec = match parse_number spec with Ok result -> result | Error message -> raise (Bad message)
let cmp_ok = Find_format.compare_with

let find ctx args =
  Find_command_adapter.run ~failure:(fun message -> Bad message)
    ~catch_bad:(fun body -> try Ok (body ()) with Bad message -> Error message)
    ~quit:Quit ~is_quit:(function Quit -> true | _ -> false) ctx args

(* ---------- xargs ---------- *)

let xargs_spec = Find_xargs_adapter.spec
let split_quoted = Find_xargs_adapter.split_quoted
let delim_of = Find_xargs_adapter.delim_of
let xargs = Find_xargs_adapter.xargs
