(* Frozen find helpers from bf6f6aa; test oracle only. *)
open Cmd
let calls = ref []
let fault_after = ref None
let hook = ref (fun (_:string) -> ())
let call name value = calls := (name,value)::!calls;
 (match !fault_after with Some 0->failwith "injected find primitive fault"|Some n->fault_after:=Some(n-1)|None->());
 !hook name
let int_of_string_opt s = call "int" s;Stdlib.int_of_string_opt s
let string_of_int n = call "decimal" (Stdlib.string_of_int n);Stdlib.string_of_int n
module Printf = struct
 include Printf
 let sprintf fmt = Printf.ksprintf (fun text->let name=string_of_format fmt in
  if String.contains name 'd' || String.contains name 'o' || String.contains name 'f' then call "numeric-format" name;
  text) fmt
end
module Vfs = struct
 include Vfs
 let size node = call "size" (Stdlib.string_of_int node.ino);Vfs.size node
end
module Filename = struct
 include Filename
 let basename s = call "basename" s;Filename.basename s
 let dirname s = call "dirname" s;Filename.dirname s
end
module Ptime = struct
 include Ptime
 let of_float_s t=call "time-of-float" (Int64.to_string(Int64.bits_of_float t));Ptime.of_float_s t
 let to_date_time p=call "calendar" "";Ptime.to_date_time p
end
type entry = {
  display : string; (* the path as find prints it *)
  rel : string; (* relative to its starting point, for %P *)
  node : Vfs.node; (* followed if -L *)
  lnode : Vfs.node; (* the link itself *)
  depth : int;
  start : string;
  mutable pruned : bool;
}

exception Quit

let replace_all sub by s =
  let rec parts s = match Stubs.cut sub s with Some (x, y) -> x :: parts y | None -> [ s ] in
  String.concat by (parts s)
exception Bad of string

type expr =
  | And of expr * expr
  | Or of expr * expr
  | Not of expr
  | Comma of expr * expr
  | Prim of (entry -> bool Lwt.t)

let kind_char (n : Vfs.node) = match n.kind with Dir _ -> 'd' | Symlink _ -> 'l' | Chr _ -> 'c' | File _ | Builtin _ -> 'f'

let perm_string (n : Vfs.node) =
  let m = n.mode in
  let b i c = if m land (1 lsl i) <> 0 then c else '-' in
  let t = match kind_char n with 'f' -> '-' | c -> c in
  Printf.sprintf "%c%c%c%c%c%c%c%c%c%c" t (b 8 'r') (b 7 'w') (b 6 'x') (b 5 'r') (b 4 'w') (b 3 'x') (b 2 'r') (b 1 'w') (b 0 'x')

let months = [| "Jan"; "Feb"; "Mar"; "Apr"; "May"; "Jun"; "Jul"; "Aug"; "Sep"; "Oct"; "Nov"; "Dec" |]

let tm_of t = match Ptime.of_float_s t with Some p -> Ptime.to_date_time p | None -> ((1970, 1, 1), ((0, 0, 0), 0))

let ls_time t = let (_, mo, d), ((h, mi, _), _) = tm_of t in Printf.sprintf "%s %2d %02d:%02d" months.(mo - 1) d h mi

let size_units spec =
  (* [+-]N[cwbkMG] -> (cmp, n, unit bytes) *)
  let cmp, s = match spec.[0] with '+' -> (`Gt, drop 1 spec) | '-' -> (`Lt, drop 1 spec) | _ -> (`Eq, spec) in
  let unit, s =
    match s.[String.length s - 1] with
    | 'c' -> (1, String.sub s 0 (String.length s - 1)) | 'w' -> (2, String.sub s 0 (String.length s - 1))
    | 'b' -> (512, String.sub s 0 (String.length s - 1)) | 'k' -> (1024, String.sub s 0 (String.length s - 1))
    | 'M' -> (1048576, String.sub s 0 (String.length s - 1)) | 'G' -> (1073741824, String.sub s 0 (String.length s - 1))
    | _ -> (512, s)
  in
  match int_of_string_opt s with Some n -> (cmp, n, unit) | None -> raise (Bad ("invalid argument `" ^ spec ^ "' to `-size'"))

let num_cmp spec =
  let cmp, s = match spec.[0] with '+' -> (`Gt, drop 1 spec) | '-' -> (`Lt, drop 1 spec) | _ -> (`Eq, spec) in
  match int_of_string_opt s with Some n -> (cmp, n) | None -> raise (Bad ("invalid numeric argument `" ^ spec ^ "'"))

let cmp_ok cmp v n = match cmp with `Gt -> v > n | `Lt -> v < n | `Eq -> v = n

(* -perm: octal or symbolic (u+x,g=r ...), exact / -all / /any *)
let parse_perm spec =
  let mode, s = match spec.[0] with '-' -> (`All, drop 1 spec) | '/' | '+' -> (`Any, drop 1 spec) | _ -> (`Exact, spec) in
  let bits =
    match int_of_string_opt ("0o" ^ s) with
    | Some b -> b
    | None ->
        List.fold_left
          (fun acc clause ->
            let who = ref 0 and i = ref 0 in
            while !i < String.length clause && String.contains "ugoa" clause.[!i] do
              (who := !who lor match clause.[!i] with 'u' -> 0o700 | 'g' -> 0o070 | 'o' -> 0o007 | _ -> 0o777);
              incr i
            done;
            let who = if !who = 0 then 0o777 else !who in
            let rest = if !i < String.length clause then drop (!i + 1) clause else "" in
            let p = String.fold_left (fun a c -> a lor match c with 'r' -> 0o444 | 'w' -> 0o222 | 'x' -> 0o111 | _ -> 0) 0 rest in
            acc lor (p land who))
          0 (String.split_on_char ',' s)
  in
  (mode, bits)

let printf_directive (e : entry) fmt =
  let b = Buffer.create 64 and n = String.length fmt in
  let rec go i =
    if i < n then
      match fmt.[i] with
      | '\\' when i + 1 < n ->
          (match fmt.[i + 1] with
          | 'n' -> Buffer.add_char b '\n' | 't' -> Buffer.add_char b '\t' | '0' -> Buffer.add_char b '\000' | '\\' -> Buffer.add_char b '\\'
          | 'r' -> Buffer.add_char b '\r' | 'a' -> Buffer.add_char b '\007' | c -> Buffer.add_char b '\\'; Buffer.add_char b c);
          go (i + 2)
      | '%' when i + 1 < n ->
          (* optional width like %-10p or %10s *)
          let j = ref (i + 1) in
          while !j < n && (match fmt.[!j] with '-' | '0' .. '9' | '.' -> true | _ -> false) do incr j done;
          let width = String.sub fmt (i + 1) (!j - i - 1) in
          if !j >= n then Buffer.add_string b (String.sub fmt i (n - i))
          else begin
            let c = fmt.[!j] in
            let next = ref (!j + 1) in
            let s =
              match c with
              | '%' -> "%"
              | 'p' -> e.display
              | 'f' -> Filename.basename e.display
              | 'h' -> let d = Filename.dirname e.display in if e.display = e.start && not (String.contains e.display '/') then "." else d
              | 'P' -> e.rel
              | 'H' -> e.start
              | 's' -> string_of_int (Vfs.size e.node)
              | 'k' -> string_of_int ((Vfs.size e.node + 1023) / 1024)
              | 'b' -> string_of_int ((Vfs.size e.node + 511) / 512)
              | 'd' -> string_of_int e.depth
              | 'y' -> String.make 1 (kind_char e.lnode)
              | 'Y' -> String.make 1 (kind_char e.node)
              | 'm' -> Printf.sprintf "%o" (e.node.mode land 0o7777)
              | 'M' -> perm_string e.node
              | 'u' | 'g' -> "agent"
              | 'U' | 'G' -> "1000"
              | 'i' -> string_of_int e.node.ino
              | 'n' -> string_of_int e.node.nlink
              | 'l' -> (match e.lnode.kind with Symlink t -> t | _ -> "")
              | 'T' | 'A' | 'C' when !j + 1 < n ->
                  next := !j + 2;
                  let t = e.node.mtime in
                  let (y, mo, d), ((h, mi, sec), _) = tm_of t in
                  (match fmt.[!j + 1] with
                  | '@' -> Printf.sprintf "%.10f" t
                  | 'Y' -> string_of_int y | 'm' -> Printf.sprintf "%02d" mo | 'd' -> Printf.sprintf "%02d" d
                  | 'H' -> Printf.sprintf "%02d" h | 'M' -> Printf.sprintf "%02d" mi | 'S' -> Printf.sprintf "%02d" sec
                  | 'F' -> Printf.sprintf "%04d-%02d-%02d" y mo d | 'T' -> Printf.sprintf "%02d:%02d:%02d" h mi sec
                  | '+' -> Printf.sprintf "%04d-%02d-%02d+%02d:%02d:%02d" y mo d h mi sec
                  | c -> String.make 1 c)
              | 't' | 'a' | 'c' -> let (y, mo, d), ((h, mi, s), _) = tm_of e.node.mtime in Printf.sprintf "%s %s %2d %02d:%02d:%02d %d" "Thu" months.(mo - 1) d h mi s y
              | c -> "%" ^ String.make 1 c
            in
            let s =
              match int_of_string_opt (if width <> "" && width.[0] = '-' then drop 1 width else width) with
              | Some w when String.length s < w -> if width.[0] = '-' then s ^ String.make (w - String.length s) ' ' else String.make (w - String.length s) ' ' ^ s
              | _ -> s
            in
            Buffer.add_string b s;
            go !next
          end
      | c -> Buffer.add_char b c; go (i + 1)
  in
  go 0;
  Buffer.contents b

