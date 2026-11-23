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
  (* -H -L -P before the paths *)
  let rec leading follow = function
    | "-L" :: r -> leading true r
    | ("-H" | "-P") :: r -> leading (follow && false) r
    | "-O0" :: r | "-O1" :: r | "-O2" :: r | "-O3" :: r -> leading follow r
    | "-D" :: _ :: r -> leading follow r
    | r -> (follow, r)
  in
  let follow, args = leading false args in
  let is_expr_start a = a = "(" || a = "!" || a = "," || (String.length a > 1 && a.[0] = '-') in
  let rec split_paths acc = function a :: r when not (is_expr_start a) -> split_paths (a :: acc) r | r -> (List.rev acc, r) in
  let paths, toks = split_paths [] args in
  let paths = if paths = [] then [ "." ] else paths in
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
  let peek () = match !stream with t :: _ -> Some t | [] -> None in
  let arg name = match next () with Some a -> a | None -> raise (Bad ("missing argument to `" ^ name ^ "'")) in
  let pure f = Prim (fun e -> Lwt.return (f e)) in
  let name_test ~icase ~whole pat = pure (fun e -> if whole then Glob.matches ~icase pat e.display else Glob.matches ~icase pat (Filename.basename e.display)) in
  let time_test name spec ~scale =
    let cmp, n = num_cmp spec in
    pure (fun e -> let age = int_of_float (floor ((now -. e.node.mtime) /. scale)) in cmp_ok cmp age n)
  in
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
  let rec p_or () =
    let l = p_and () in
    match peek () with
    | Some ("-o" | "-or") -> ignore (next ()); Or (l, p_or ())
    | Some "," -> ignore (next ()); Comma (l, p_or ())
    | _ -> l
  and p_and () =
    let l = p_not () in
    match peek () with
    | Some ("-a" | "-and") -> ignore (next ()); And (l, p_and ())
    | Some t when t <> ")" && t <> "-o" && t <> "-or" && t <> "," -> And (l, p_and ())
    | _ -> l
  and p_not () =
    match peek () with
    | Some ("!" | "-not") -> ignore (next ()); Not (p_not ())
    | Some "(" ->
        ignore (next ());
        let e = p_or () in
        if next () <> Some ")" then raise (Bad "invalid expression; I was expecting to find a ')' somewhere but did not see one.");
        e
    | _ -> primary ()
  and primary () =
    match next () with
    | None -> raise (Bad "invalid expression")
    | Some t -> (
        match t with
        | "-name" -> name_test ~icase:false ~whole:false (arg t)
        | "-iname" -> name_test ~icase:true ~whole:false (arg t)
        | "-path" | "-wholename" -> name_test ~icase:false ~whole:true (arg t)
        | "-ipath" | "-iwholename" -> name_test ~icase:true ~whole:true (arg t)
        | "-lname" | "-ilname" -> let pat = arg t in pure (fun e -> match e.lnode.kind with Symlink target -> Glob.matches ~icase:(t = "-ilname") pat target | _ -> false)
        | "-regex" | "-iregex" -> (
            let src = arg t in
            match Regex.to_re ~icase:(t = "-iregex") (if !regex_bre then Regex.Bre else Regex.Ere) src with
            | Ok (r, _) -> let re = Re.compile (Re.longest (Re.seq [ Re.bos; r; Re.eos ])) in pure (fun e -> Re.execp re e.display)
            | Error m -> raise (Bad ("invalid regular expression `" ^ src ^ "': " ^ m)))
        | "-regextype" -> (match arg t with "posix-extended" | "egrep" | "posix-egrep" | "awk" | "posix-awk" -> regex_bre := false | _ -> regex_bre := true); pure (fun _ -> true)
        | "-type" | "-xtype" ->
            let spec = arg t in
            let kinds = List.map (fun s -> if s = "" then ' ' else s.[0]) (String.split_on_char ',' spec) in
            pure (fun e -> let n = if t = "-xtype" || !follow then e.node else e.lnode in List.mem (kind_char n) kinds)
        | "-size" -> let cmp, n, unit = size_units (arg t) in pure (fun e -> let sz = Vfs.size e.node in let units = (sz + unit - 1) / unit in cmp_ok cmp units n)
        | "-empty" -> pure (fun e -> match e.node.kind with Dir h -> Hashtbl.length h = 0 | File _ -> Vfs.size e.node = 0 | _ -> false)
        | "-newer" | "-anewer" | "-cnewer" -> (
            let f = arg t in
            match lookup_node f with Some r -> let mt = r.mtime in pure (fun e -> e.node.mtime > mt) | None -> raise (Bad ("`" ^ f ^ "': No such file or directory")))
        | "-mtime" | "-atime" | "-ctime" -> time_test t (arg t) ~scale:86400.
        | "-mmin" | "-amin" | "-cmin" -> time_test t (arg t) ~scale:60.
        | "-perm" ->
            let mode, bits = parse_perm (arg t) in
            pure (fun e -> let m = e.node.mode land 0o7777 in match mode with `Exact -> m = bits | `All -> m land bits = bits | `Any -> bits = 0 || m land bits <> 0)
        | "-executable" -> pure (fun e -> match e.node.kind with Builtin _ -> true | Dir _ -> true | _ -> e.node.mode land 0o111 <> 0)
        | "-readable" | "-writable" -> pure (fun _ -> true)
        | "-user" | "-group" -> ignore (arg t); pure (fun _ -> true)
        | "-uid" | "-gid" -> let v = arg t in pure (fun _ -> v = "1000" || v = "+0" || v = "-1001")
        | "-nouser" | "-nogroup" -> pure (fun _ -> false)
        | "-links" -> let cmp, n = num_cmp (arg t) in pure (fun e -> cmp_ok cmp e.node.nlink n)
        | "-inum" -> let cmp, n = num_cmp (arg t) in pure (fun e -> cmp_ok cmp e.node.ino n)
        | "-samefile" -> (let f = arg t in match lookup_node f with Some r -> pure (fun e -> e.node == r) | None -> raise (Bad ("`" ^ f ^ "': No such file or directory")))
        | "-true" -> pure (fun _ -> true)
        | "-false" -> pure (fun _ -> false)
        | "-maxdepth" -> (match int_of_string_opt (arg t) with Some n -> maxdepth := Some n; pure (fun _ -> true) | None -> raise (Bad "invalid argument to -maxdepth"))
        | "-mindepth" -> (match int_of_string_opt (arg t) with Some n -> mindepth := n; pure (fun _ -> true) | None -> raise (Bad "invalid argument to -mindepth"))
        | "-depth" | "-d" -> depth_first := true; pure (fun _ -> true)
        | "-follow" -> follow := true; pure (fun _ -> true)
        | "-xdev" | "-mount" | "-noleaf" | "-ignore_readdir_race" | "-noignore_readdir_race" | "-nowarn" | "-warn" | "-daystart" -> pure (fun _ -> true)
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
  match (if toks = [] then pure (fun _ -> true) else let e = p_or () in if !stream <> [] then raise (Bad ("unexpected `" ^ List.hd !stream ^ "'")) else e) with
  | exception Bad m -> ctx.err ("find: " ^ m ^ "\n") >|= fun () -> 1
  | expr ->
      let expr = if !has_action then expr else And (expr, Prim (fun e -> Buffer.add_string out (e.display ^ "\n"); Lwt.return true)) in
      let rec eval x e =
        match x with
        | And (a, b) -> eval a e >>= fun r -> if r then eval b e else Lwt.return false
        | Or (a, b) -> eval a e >>= fun r -> if r then Lwt.return true else eval b e
        | Not a -> eval a e >|= not
        | Comma (a, b) -> eval a e >>= fun _ -> eval b e
        | Prim f -> f e
      in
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
      >>= fun () ->
      flush_out () >>= fun () ->
      Lwt_list.iter_s
        (fun (base, acc) -> if !acc = [] then Lwt.return_unit else ctx.run (base @ List.rev !acc) ~stdin:no_input ~out:ctx.out >|= fun rc -> if rc <> 0 then status := 1)
        (List.rev !batches)
      >|= fun () -> !status

(* ---------- xargs ---------- *)

let xargs_spec =
  [ ([ "0"; "null" ], No); ([ "d"; "delimiter" ], Req); ([ "n"; "max-args" ], Req); ([ "L"; "max-lines" ], Req); ([ "l" ], Opt);
    ([ "I"; "replace" ], Req); ([ "i" ], Opt); ([ "r"; "no-run-if-empty" ], No); ([ "t"; "verbose" ], No); ([ "a"; "arg-file" ], Req);
    ([ "P"; "max-procs" ], Req); ([ "s"; "max-chars" ], Req); ([ "x"; "exit" ], No); ([ "p"; "interactive" ], No); ([ "o"; "open-tty" ], No);
    ([ "E" ], Req); ([ "e"; "eof" ], Opt); ([ "process-slot-var" ], Req); ([ "show-limits" ], No); ([ "help" ], No); ([ "version" ], No) ]

(* default input: words separated by blanks/newlines, with '...' "..." and \ quoting *)
let split_quoted s =
  let words = ref [] and b = Buffer.create 32 and have = ref false and n = String.length s in
  let push () = if !have then (words := Buffer.contents b :: !words; Buffer.clear b; have := false) in
  let rec go i =
    if i < n then
      match s.[i] with
      | ' ' | '\t' | '\n' -> push (); go (i + 1)
      | ('\'' | '"') as q -> (
          have := true;
          match String.index_from_opt s (i + 1) q with
          | Some j -> Buffer.add_string b (String.sub s (i + 1) (j - i - 1)); go (j + 1)
          | None -> Error (Printf.sprintf "unmatched %s quote; by default quotes are special to xargs unless you use the -0 option" (if q = '"' then "double" else "single")))
      | '\\' when i + 1 < n -> have := true; Buffer.add_char b s.[i + 1]; go (i + 2)
      | c -> have := true; Buffer.add_char b c; go (i + 1)
    else (push (); Ok (List.rev !words))
  in
  go 0

let delim_of s = if s = "\\0" then '\000' else match Stubs.unescape s with "" -> '\000' | u -> u.[0]

let xargs ctx args =
  match getopt ~stop_at_operand:true xargs_spec args with
  | Error e -> usage ctx "xargs" e 1
  | Ok (opts, _) when has opts "version" -> ctx.out "xargs (GNU findutils) 4.10.0 (kykeon dummy shell)\n" >|= fun () -> 0
  | Ok (opts, cmd) -> (
      let cmd = if cmd = [] then [ "echo" ] else cmd in
      let repl = match (value opts "I", has opts "i") with Some r, _ -> Some r | None, true -> Some (Option.value (value opts "i") ~default:"{}") | None, false -> None in
      (match value opts "a" with Some f -> read_path ctx f | None -> ctx.stdin () >|= fun s -> Ok s) >>= function
      | Error e -> usage ctx "xargs" e 1
      | Ok input -> (
          let eof = match (value opts "E", value opts "e") with Some e, _ | None, Some e -> Some e | _ -> None in
          let lines_in = lines input in
          let lines_in = match eof with Some e -> let rec upto = function l :: r when String.trim l <> e -> l :: upto r | _ -> [] in upto lines_in | None -> lines_in in
          let groups =
            (* each group is one command's arguments *)
            if has opts "0" || has opts "d" then
              let d = if has opts "0" then '\000' else delim_of (Option.get (value opts "d")) in
              let items = String.split_on_char d input in
              let items = match List.rev items with "" :: r -> List.rev r | _ -> items in
              let items = if d = '\000' then items else List.map (fun s -> if ends_with "\n" s && d <> '\n' then String.sub s 0 (String.length s - 1) else s) items in
              Ok (`Items items)
            else if repl <> None then Ok (`Lines (List.filter (fun l -> String.trim l <> "") (List.map (fun l -> let k = ref 0 in while !k < String.length l && (l.[!k] = ' ' || l.[!k] = '\t') do incr k done; drop !k l) lines_in)))
            else if has opts "L" || has opts "l" then
              let per = if has opts "L" then int_value opts "L" ~default:1 else int_value opts "l" ~default:1 in
              let ls = List.filter (fun l -> String.trim l <> "") lines_in in
              let rec chunk = function [] -> Ok [] | l -> let rec take k acc = function x :: r when k < per -> take (k + 1) (x :: acc) r | r -> (List.rev acc, r) in let c, r = take 0 [] l in (match (split_quoted (String.concat "\n" c), chunk r) with Ok w, Ok rest -> Ok (w :: rest) | Error e, _ | _, Error e -> Error e) in
              Result.map (fun g -> `Groups g) (chunk ls)
            else Result.map (fun w -> `Items w) (split_quoted (String.concat "\n" lines_in))
          in
          match groups with
          | Error e -> usage ctx "xargs" e 1
          | Ok g ->
              let max_args = Option.bind (value opts "n") int_of_string_opt in
              let invocations =
                match g with
                | `Lines ls -> List.map (fun l -> `Replace l) ls
                | `Groups gs -> List.map (fun w -> `Args w) gs
                | `Items items -> (
                    match max_args with
                    | Some k when k > 0 -> let rec chunk = function [] -> [] | l -> let rec take i acc = function x :: r when i < k -> take (i + 1) (x :: acc) r | r -> (List.rev acc, r) in let c, r = take 0 [] l in `Args c :: chunk r in chunk items
                    | _ -> if items = [] then [] else [ `Args items ])
              in
              let invocations = if invocations = [] && repl = None && not (has opts "r") then [ `Args [] ] else invocations in
              let worst = ref 0 in
              let rec go = function
                | [] -> Lwt.return !worst
                | inv :: rest -> (
                    let argv =
                      match (inv, repl) with
                      | `Replace l, Some r -> List.map (replace_all r l) cmd
                      | `Replace l, None -> cmd @ [ l ]
                      | `Args w, _ -> cmd @ w
                    in
                    (if has opts "t" then ctx.err (String.concat " " argv ^ "\n") else Lwt.return_unit) >>= fun () ->
                    ctx.run argv ~stdin:no_input ~out:ctx.out >>= fun rc ->
                    match rc with
                    | 0 -> go rest
                    | 127 -> Lwt.return 127
                    | 126 -> Lwt.return 126
                    | 255 -> ctx.err ("xargs: " ^ List.hd argv ^ ": exited with status 255; aborting\n") >|= fun () -> 124
                    | rc -> if rc < 126 then worst := 123; go rest)
              in
              go invocations))
