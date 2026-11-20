(* The dummy shell.  When the agent executes /bin/sh, /bin/bash, ls, cat ...
   the kernel runs this OCaml code in place of an ELF.  It scaffolds the
   interactions an agent has with a host: a small POSIX-ish `sh -c`
   interpreter (quotes, $VARS, && || ; |, redirections, heredocs), common
   file commands over the VFS, and Codex's `apply_patch` format.

   Commands it does not know go to [io.action], the asynchronous action
   hook.  By default that is [Stubs.run]: canned answers, recorded in
   /var/log/kykeon/stubs.log (see stubs.ml).  A unikernel can install a hook
   that forwards them to a host instead (to run in a real sandbox, or ask a
   human); the agent's process simply stays "running" until the answer
   arrives. *)

open Lwt.Infix

type tok = [ `W of string | `Op of string | `Redir of string | `Heredoc of string ref ]

(* a parsed command *)
type cmd =
  | Simple of tok list
  | Not of cmd
  | Group of andor list * tok list (* { ...; } or ( ... ), with redirections *)
  | If of (andor list * andor list) list * andor list * tok list
  | While of bool * andor list * andor list * tok list (* until?, condition, body *)
  | For of string * tok list option * andor list * tok list
  | Case of tok * (tok list * andor list) list * tok list
  | Func of string * cmd

and andor = cmd list * (string * cmd list) list (* pipeline, then && / || pipelines *)

type channel = { input : int -> string Lwt.t; output : string -> unit Lwt.t }

type io = {
  read : int -> int -> string Lwt.t; (* fd, max bytes; "" at EOF *)
  write : int -> string -> unit Lwt.t;
  mutable cwd : string;
  mutable env : (string * string) list;
  action : cwd:string -> string list -> stdin:(unit -> string Lwt.t) -> (int * string * string) option Lwt.t;
      (* commands the shell lacks; stdin is read on demand *)
  mutable pos : string list; (* $1 ... *)
  mutable funcs : (string * cmd) list;
  mutable status : int; (* $? *)
  mutable channels : (int * channel) list; (* scoped shell descriptor aliases *)
}

let make_io ~read ~write ~cwd ~env ~action = { read; write; cwd; env; action; pos = []; funcs = []; status = 0; channels = [] }

let channel io fd = Option.value ~default:{ input = io.read fd; output = io.write fd } (List.assoc_opt fd io.channels)
let read_fd io fd n = (channel io fd).input n
let write_fd io fd s = (channel io fd).output s
let set_channel io fd value = io.channels <- (fd, value) :: List.remove_assoc fd io.channels
let closed_channel = { input = (fun _ -> Lwt.return ""); output = (fun _ -> Lwt.return_unit) }

exception Exit_shell of int

let is_assign w =
  match String.index_opt w '=' with
  | Some i when i > 0 ->
      let ok = ref (match w.[0] with 'A' .. 'Z' | 'a' .. 'z' | '_' -> true | _ -> false) in
      String.iteri (fun j c -> if j < i && not (match c with 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' -> true | _ -> false) then ok := false) w;
      !ok
  | _ -> false

(* shell patterns: * and ? *)
let glob_match pat s =
  let pn = String.length pat and sn = String.length s in
  let rec go i j =
    if i = pn then j = sn
    else
      match pat.[i] with
      | '*' -> go (i + 1) j || (j < sn && go i (j + 1))
      | '?' -> j < sn && go (i + 1) (j + 1)
      | c -> j < sn && s.[j] = c && go (i + 1) (j + 1)
  in
  go 0 0

(* integer arithmetic for $(( )) and (( )) *)
let arith env_lookup expr =
  let toks =
    let n = String.length expr in
    let rec go i acc =
      if i >= n then List.rev acc
      else
        match expr.[i] with
        | ' ' | '\t' | '\n' -> go (i + 1) acc
        | '0' .. '9' ->
            let j = ref i in
            while !j < n && expr.[!j] >= '0' && expr.[!j] <= '9' do incr j done;
            go !j (`N (int_of_string (String.sub expr i (!j - i))) :: acc)
        | 'A' .. 'Z' | 'a' .. 'z' | '_' | '$' ->
            let i = if expr.[i] = '$' then i + 1 else i in
            let j = ref i in
            while !j < n && (match expr.[!j] with 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' -> true | _ -> false) do incr j done;
            go !j (`N (Option.value ~default:0 (Option.bind (env_lookup (String.sub expr i (!j - i))) (fun v -> int_of_string_opt (String.trim v)))) :: acc)
        | c ->
            let two = if i + 1 < n then String.sub expr i 2 else "" in
            if List.mem two [ "<="; ">="; "=="; "!="; "&&"; "||" ] then go (i + 2) (`O two :: acc) else go (i + 1) (`O (String.make 1 c) :: acc)
    in
    go 0 []
  in
  let st = ref toks in
  let peek () = match !st with t :: _ -> Some t | [] -> None in
  let adv () = match !st with _ :: r -> st := r | [] -> () in
  let rec level ops sub =
    let l = ref (sub ()) in
    let rec loop () =
      match peek () with
      | Some (`O o) when List.mem_assoc o ops -> adv (); let r = sub () in l := (List.assoc o ops) !l r; loop ()
      | _ -> ()
    in
    loop ();
    !l
  and b x = if x then 1 else 0
  and orr () = level [ ("||", fun a c -> b (a <> 0 || c <> 0)) ] andd
  and andd () = level [ ("&&", fun a c -> b (a <> 0 && c <> 0)) ] cmp
  and cmp () = level [ ("==", fun a c -> b (a = c)); ("!=", fun a c -> b (a <> c)); ("<", fun a c -> b (a < c)); (">", fun a c -> b (a > c)); ("<=", fun a c -> b (a <= c)); (">=", fun a c -> b (a >= c)) ] add
  and add () = level [ ("+", ( + )); ("-", ( - )) ] mul
  and mul () = level [ ("*", ( * )); ("/", fun a c -> if c = 0 then 0 else a / c); ("%", fun a c -> if c = 0 then 0 else a mod c) ] unary
  and unary () =
    match peek () with
    | Some (`O "-") -> adv (); - unary ()
    | Some (`O "!") -> adv (); b (unary () = 0)
    | Some (`O "(") -> adv (); let v = orr () in (match peek () with Some (`O ")") -> adv () | _ -> ()); v
    | Some (`N v) -> adv (); v
    | _ -> adv (); 0
  in
  try orr () with _ -> 0

(* PATTERN with * or ? in its last component, relative to cwd *)
let glob_paths cwd pat =
  let dir, base = match String.rindex_opt pat '/' with Some i -> (String.sub pat 0 i, String.sub pat (i + 1) (String.length pat - i - 1)) | None -> ("", pat) in
  if String.contains dir '*' || String.contains dir '?' then []
  else
    match Vfs.lookup ~cwd (if dir = "" then "." else if dir = "" then "/" else dir) with
    | Some { kind = Dir h; _ } ->
        Hashtbl.fold (fun name _ acc -> if glob_match base name && (base <> "" && (base.[0] = '.' || name.[0] <> '.')) then (if dir = "" then name else dir ^ "/" ^ name) :: acc else acc) h []
        |> List.sort compare
    | _ -> []

let builtins =
  [ "sh"; "bash"; "dash"; "zsh"; "echo"; "printf"; "cat"; "ls"; "pwd"; "mkdir"; "rm"; "rmdir";
    "touch"; "true"; "false"; "test"; "["; "head"; "tail"; "wc"; "grep"; "rg"; "sed"; "nl";
    "find"; "cp"; "mv"; "which"; "env"; "uname"; "whoami"; "id"; "date"; "sleep"; "basename";
    "dirname"; "apply_patch"; "applypatch"; "git"; "tee"; "sort"; "uniq"; "stat"; "realpath";
    "readlink"; "chmod"; "ln"; "xargs"; "tr"; "cut"; "seq"; "yes"; "hostname"; "file" ]

(* ---------- output plumbing for one command ---------- *)

type out = { o : string -> unit Lwt.t; e : string -> unit Lwt.t }

let lines s =
  let l = String.split_on_char '\n' s in
  match List.rev l with "" :: r -> List.rev r | _ -> l

let unlines l = String.concat "" (List.map (fun x -> x ^ "\n") l)

let abs io p = Vfs.normalize ~cwd:io.cwd p

let read_path io p =
  match Vfs.resolve ~cwd:io.cwd p with
  | { kind = Chr "null"; _ }, _ -> Lwt.return (Ok "")
  | n, _ -> (match n.kind with Dir _ -> Lwt.return (Error "Is a directory") | _ -> Vfs.read_string n >|= fun s -> Ok s)
  | exception Vfs.Err _ -> Lwt.return (Error "No such file or directory")

let write_path ?(append = false) io p data =
  let open Vfs in
  match resolve ~cwd:io.cwd p with
  | n, _ ->
      let pos = if append then size n else 0 in
      (if append then Lwt.return_unit else truncate n 0) >>= fun () ->
      write_bytes n pos (Bytes.of_string data) 0 (String.length data) >|= ignore
  | exception Err _ ->
      let dir, name = parent ~cwd:io.cwd p in
      add dir name (new_file data);
      Lwt.return_unit

let opt_flags args =
  let rec go fl = function
    | a :: r when String.length a > 1 && a.[0] = '-' && a <> "--" ->
        go (fl @ List.init (String.length a - 1) (fun i -> a.[i + 1])) r
    | "--" :: r -> (fl, r)
    | r -> (fl, r)
  in
  go [] args

let has fl c = List.mem c fl

let contains ~ci hay needle =
  let hay = if ci then String.lowercase_ascii hay else hay in
  let needle = if ci then String.lowercase_ascii needle else needle in
  let n = String.length needle and h = String.length hay in
  let rec go i = i + n <= h && (String.sub hay i n = needle || go (i + 1)) in
  n = 0 || go 0

let rec walk io path f =
  match Vfs.resolve ~follow:false ~cwd:io.cwd path with
  | exception Vfs.Err _ -> Lwt.return_unit
  | n, p -> (
      f p n >>= fun () ->
      match n.kind with
      | Dir h ->
          let names = List.sort compare (Hashtbl.fold (fun k _ a -> k :: a) h []) in
          Lwt_list.iter_s (fun k -> if k = ".git" then Lwt.return_unit else walk io (p ^ "/" ^ k) f) names
      | _ -> Lwt.return_unit)

(* ---------- apply_patch (Codex patch format) ---------- *)

let apply_patch io text out =
  let ls = lines text in
  let err m = out.e ("apply_patch: " ^ m ^ "\n") >|= fun () -> 1 in
  let rec find_start = function
    | l :: r when String.trim l = "*** Begin Patch" -> Some r
    | _ :: r -> find_start r
    | [] -> None
  in
  let starts_with p s = String.length s >= String.length p && String.sub s 0 (String.length p) = p in
  let after p s = String.trim (String.sub s (String.length p) (String.length s - String.length p)) in
  match find_start ls with
  | None -> err "missing *** Begin Patch"
  | Some body ->
      (* split into file operations *)
      let rec ops acc cur = function
        | [] -> List.rev (match cur with Some c -> c :: acc | None -> acc)
        | l :: r when starts_with "*** End Patch" l -> ops acc cur []
        | l :: r when starts_with "*** Add File:" l || starts_with "*** Update File:" l || starts_with "*** Delete File:" l ->
            let acc = match cur with Some c -> c :: acc | None -> acc in
            ops acc (Some (l, [])) r
        | l :: r -> (
            match cur with Some (h, b) -> ops acc (Some (h, b @ [ l ])) r | None -> ops acc cur r)
      in
      let changed = ref [] in
      Lwt_list.fold_left_s
        (fun rc (h, b) ->
          if rc <> 0 then Lwt.return rc
          else if starts_with "*** Add File:" h then begin
            let p = after "*** Add File:" h in
            let content = unlines (List.map (fun l -> if starts_with "+" l then String.sub l 1 (String.length l - 1) else l) b) in
            let dir = Filename.dirname (abs io p) in
            ignore (Vfs.mkdir_p dir);
            changed := ("A " ^ p) :: !changed;
            write_path io p content >|= fun () -> 0
          end
          else if starts_with "*** Delete File:" h then begin
            let p = after "*** Delete File:" h in
            (match Vfs.parent ~cwd:io.cwd p with
            | dir, name -> Hashtbl.remove (Vfs.entries dir) name
            | exception Vfs.Err _ -> ());
            changed := ("D " ^ p) :: !changed;
            Lwt.return 0
          end
          else begin
            let p = after "*** Update File:" h in
            let move_to, b =
              match b with
              | l :: r when starts_with "*** Move to:" l -> (Some (after "*** Move to:" l), r)
              | _ -> (None, b)
            in
            read_path io p >>= function
            | Error e -> err (p ^ ": " ^ e)
            | Ok orig ->
                let file = Array.of_list (lines orig) in
                (* hunks separated by @@ lines *)
                let hunks =
                  List.fold_left
                    (fun acc l ->
                      if starts_with "@@" l then [] :: acc
                      else if starts_with "*** End of File" l then acc
                      else match acc with h :: r -> (l :: h) :: r | [] -> [ [ l ] ])
                    [] b
                  |> List.rev_map List.rev |> List.filter (( <> ) [])
                in
                let cur = ref (Array.to_list file) and pos = ref 0 in
                let ok = ref true in
                List.iter
                  (fun hunk ->
                    let old_ = List.filter_map (fun l -> if starts_with "+" l then None else Some (if l = "" then "" else String.sub l 1 (String.length l - 1))) hunk in
                    let new_ = List.filter_map (fun l -> if starts_with "-" l then None else Some (if l = "" then "" else String.sub l 1 (String.length l - 1))) hunk in
                    let arr = Array.of_list !cur in
                    let n = List.length old_ in
                    let matches i trim =
                      let rec go j = function
                        | [] -> true
                        | x :: r -> i + j < Array.length arr && (if trim then String.trim arr.(i + j) = String.trim x else arr.(i + j) = x) && go (j + 1) r
                      in
                      go 0 old_
                    in
                    let rec search i trim = if i + n > Array.length arr then None else if matches i trim then Some i else search (i + 1) trim in
                    let found = match search !pos false with Some i -> Some i | None -> (match search 0 false with Some i -> Some i | None -> search 0 true) in
                    match found with
                    | None -> ok := false
                    | Some i ->
                        let before = Array.to_list (Array.sub arr 0 i) in
                        let rest = Array.to_list (Array.sub arr (i + n) (Array.length arr - i - n)) in
                        cur := before @ new_ @ rest;
                        pos := i + List.length new_)
                  hunks;
                if not !ok then err ("failed to find context in " ^ p)
                else begin
                  let target = Option.value move_to ~default:p in
                  if move_to <> None then (match Vfs.parent ~cwd:io.cwd p with dir, name -> Hashtbl.remove (Vfs.entries dir) name | exception Vfs.Err _ -> ());
                  changed := ("M " ^ target) :: !changed;
                  write_path io target (unlines !cur) >|= fun () -> 0
                end
          end)
        0 (ops [] None body)
      >>= fun rc ->
      if rc = 0 then
        out.o ("Success. Updated the following files:\n" ^ unlines (List.rev !changed)) >|= fun () -> 0
      else Lwt.return rc

(* ---------- commands ---------- *)

(* stdin sources that `read` consumes a line at a time (a while loop's
   input), keyed by the closure itself *)
let consumable : ((unit -> string Lwt.t) * string option ref) list ref = ref []

let script_exit f = Lwt.catch f (function Exit_shell rc -> Lwt.return rc | e -> Lwt.fail e)

(* how Grok Build's bash tool wrapper begins *)
let grok_wrapper = "IFS= builtin read -r -d '' __grok_user_cmd <&5;"

let rec command io (argv : string list) ~(stdin : unit -> string Lwt.t) (out : out) : int Lwt.t =
  let fail m = out.e m >|= fun () -> 1 in
  match argv with
  | [] -> Lwt.return 0
  | name :: args -> (
      let name = Filename.basename name in
      match name with
      | "true" | ":" -> Lwt.return 0
      | "false" -> Lwt.return 1
      | "builtin" -> command io args ~stdin out
      | "eval" -> run_script io (String.concat " " args) ~stdin out
      | "source" | "." -> (
          match args with
          | f :: _ -> (read_path io f >>= function Ok s -> run_script io s ~stdin out | Error e -> fail (name ^ ": " ^ f ^ ": " ^ e ^ "\n"))
          | [] -> fail (name ^ ": filename argument required\n"))
      | "unset" ->
          List.iter (fun k -> io.env <- List.remove_assoc k io.env; io.funcs <- List.remove_assoc k io.funcs) (List.filter (fun a -> a.[0] <> '-') args);
          Lwt.return 0
      | "export" | "local" | "readonly" | "declare" | "typeset" ->
          List.iter
            (fun a ->
              match String.index_opt a '=' with
              | Some i when i > 0 && a.[0] <> '-' -> let k = String.sub a 0 i in io.env <- (k, String.sub a (i + 1) (String.length a - i - 1)) :: List.remove_assoc k io.env
              | _ -> ())
            args;
          Lwt.return 0
      | "set" -> (
          match args with
          | "--" :: r -> io.pos <- r; Lwt.return 0
          | [] -> out.o (unlines (List.map (fun (k, v) -> k ^ "=" ^ v) io.env)) >|= fun () -> 0
          | _ -> Lwt.return 0 (* -e, -o pipefail, ...: options this interpreter does not keep *))
      | "shift" ->
          let k = match args with x :: _ -> Option.value ~default:1 (int_of_string_opt x) | [] -> 1 in
          let rec drop k l = if k <= 0 then l else match l with _ :: r -> drop (k - 1) r | [] -> [] in
          io.pos <- drop k io.pos;
          Lwt.return 0
      | "exit" -> Lwt.fail (Exit_shell (match args with x :: _ -> Option.value ~default:0 (int_of_string_opt x) | [] -> io.status))
      | "return" -> Lwt.return (match args with x :: _ -> Option.value ~default:0 (int_of_string_opt x) | [] -> io.status)
      | "read" ->
          let rec opts delim vars = function
            | "-d" :: d :: r -> opts (if d = "" then '\000' else d.[0]) vars r
            | ("-p" | "-t" | "-n" | "-u") :: _ :: r -> opts delim vars r
            | a :: r when String.length a > 1 && a.[0] = '-' -> opts delim vars r
            | v :: r -> opts delim (v :: vars) r
            | [] -> (delim, List.rev vars)
          in
          let delim, vars = opts '\n' [] args in
          let vars = if vars = [] then [ "REPLY" ] else vars in
          (match List.assq_opt stdin !consumable with
          | Some st ->
              (match !st with Some s -> Lwt.return s | None -> stdin ()) >|= fun s ->
              let rest = match String.index_opt s delim with Some i -> String.sub s (i + 1) (String.length s - i - 1) | None -> "" in
              st := Some rest;
              s
          | None -> stdin ())
          >>= fun s ->
          let line = match String.index_opt s delim with Some i -> String.sub s 0 i | None -> s in
          let line = if delim = '\000' then line else String.trim line in
          let rec assign vs words =
            match (vs, words) with
            | [ v ], ws -> io.env <- (v, String.concat " " ws) :: List.remove_assoc v io.env
            | v :: vr, w :: wr -> io.env <- (v, w) :: List.remove_assoc v io.env; assign vr wr
            | v :: vr, [] -> io.env <- (v, "") :: List.remove_assoc v io.env; assign vr []
            | [], _ -> ()
          in
          assign vars (if List.length vars = 1 then [ line ] else List.filter (( <> ) "") (String.split_on_char ' ' line));
          Lwt.return (if s = "" then 1 else 0)
      | "[[" ->
          let args = List.filter (( <> ) "]]") args in
          let args = List.map (function "==" | "=~" -> "=" | a -> a) args in
          command io ("[" :: args @ [ "]" ]) ~stdin out
      | "((" -> Lwt.return (if arith (fun k -> List.assoc_opt k io.env) (String.concat " " args) <> 0 then 0 else 1)
      | "break" | "continue" -> Lwt.return 0
      | "shopt" | "unalias" | "alias" | "trap" | "hash" | "ulimit"
      | "umask" | "wait" | "disown" | "setopt" | "unsetopt" | "compdef" ->
          (* shell state this interpreter does not keep *)
          Lwt.return 0
      | "sh" | "bash" | "dash" | "zsh" -> (
          (* options as bash reads them: -c anywhere among them (bash -c -l
             CMD, bash -lc CMD), -o/+o take a value, -- ends them; then the
             command string, or a script file, or stdin *)
          let rec opts c = function
            | ("-o" | "+o" | "-O" | "+O") :: _ :: r -> opts c r
            | "--" :: r -> rest c r
            | a :: r when String.length a > 1 && (a.[0] = '-' || a.[0] = '+') && a.[1] <> '-' -> opts (c || (a.[0] = '-' && String.contains a 'c')) r
            | a :: r when String.length a > 2 && String.sub a 0 2 = "--" -> opts c r (* --login, --noprofile, --norc *)
            | r -> rest c r
          and rest c = function
            | cmd :: _ when c -> `Cmd cmd
            | [] -> `Stdin
            | script :: _ -> `Script script
          in
          match opts false args with
          | `Cmd c when String.length c >= String.length grok_wrapper && String.sub c 0 (String.length grok_wrapper) = grok_wrapper ->
              (* Grok Build's tool wrapper: real bash that reads the user's
                 command from fd 5 and its shell snapshot from fd 3, defines
                 find/grep shims, then evals the command with 2>&1.  Do just
                 the essential part: read fd 5 up to NUL, run it, merge
                 stderr into stdout. *)
              let b = Buffer.create 256 in
              let rec slurp () =
                read_fd io 5 65536 >>= fun s ->
                match String.index_opt s '\000' with
                | Some i -> Buffer.add_string b (String.sub s 0 i); Lwt.return_unit
                | None -> if s = "" then Lwt.return_unit else (Buffer.add_string b s; slurp ())
              in
              slurp () >>= fun () ->
              io.env <- ("GROK_AGENT", "1") :: List.remove_assoc "GROK_AGENT" io.env;
              run_script io (Buffer.contents b) ~stdin { o = out.o; e = out.o }
          | `Cmd c -> script_exit (fun () -> run_script io c ~stdin out)
          | `Stdin -> stdin () >>= fun s -> script_exit (fun () -> run_script io s ~stdin:(fun () -> Lwt.return "") out)
          | `Script p -> (read_path io p >>= function Ok s -> script_exit (fun () -> run_script io s ~stdin out) | Error e -> fail (name ^ ": " ^ p ^ ": " ^ e ^ "\n") >|= fun _ -> 127))
      | "echo" ->
          let nl, args = match args with "-n" :: r -> (false, r) | r -> (true, r) in
          let args = match args with "-e" :: r -> r | r -> r in
          out.o (String.concat " " args ^ if nl then "\n" else "") >|= fun () -> 0
      | "printf" -> (
          match args with
          | [] -> Lwt.return 0
          | fmt :: rest ->
              let b = Buffer.create 64 and rest = ref rest in
              let next () = match !rest with x :: r -> rest := r; x | [] -> "" in
              let n = String.length fmt in
              let rec go i =
                if i < n then
                  if fmt.[i] = '\\' && i + 1 < n then begin
                    let hex c = match c with '0' .. '9' -> Some (Char.code c - 48) | 'a' .. 'f' -> Some (Char.code c - 87) | 'A' .. 'F' -> Some (Char.code c - 55) | _ -> None in
                    let oct c = match c with '0' .. '7' -> Some (Char.code c - 48) | _ -> None in
                    (* \xHH, \0NNN and \NNN take up to 2 hex or 3 octal digits *)
                    let digits conv base maxd j =
                      let rec go j v k = if k < maxd && j < n then (match conv fmt.[j] with Some d -> go (j + 1) ((v * base) + d) (k + 1) | None -> (v, j, k)) else (v, j, k) in
                      go j 0 0
                    in
                    match fmt.[i + 1] with
                    | 'n' -> Buffer.add_char b '\n'; go (i + 2)
                    | 't' -> Buffer.add_char b '\t'; go (i + 2)
                    | 'r' -> Buffer.add_char b '\r'; go (i + 2)
                    | 'e' -> Buffer.add_char b '\027'; go (i + 2)
                    | '\\' -> Buffer.add_char b '\\'; go (i + 2)
                    | 'x' -> (
                        match digits hex 16 2 (i + 2) with
                        | v, j, k when k > 0 -> Buffer.add_char b (Char.chr (v land 255)); go j
                        | _ -> Buffer.add_string b "\\x"; go (i + 2))
                    | '0' .. '7' ->
                        let start = if fmt.[i + 1] = '0' then i + 2 else i + 1 in
                        let v, j, _ = digits oct 8 3 start in
                        Buffer.add_char b (Char.chr (v land 255)); go j
                    | c -> Buffer.add_char b '\\'; Buffer.add_char b c; go (i + 2)
                  end
                  else if fmt.[i] = '%' && i + 1 < n then begin
                    (match fmt.[i + 1] with '%' -> Buffer.add_char b '%' | _ -> Buffer.add_string b (next ()));
                    go (i + 2)
                  end
                  else (Buffer.add_char b fmt.[i]; go (i + 1))
              in
              go 0;
              out.o (Buffer.contents b) >|= fun () -> 0)
      | "pwd" -> out.o (io.cwd ^ "\n") >|= fun () -> 0
      | "cd" -> (
          let target = match args with [] -> (try List.assoc "HOME" io.env with Not_found -> "/") | d :: _ -> d in
          match Vfs.resolve ~cwd:io.cwd target with
          | { kind = Dir _; _ }, p -> io.cwd <- p; Lwt.return 0
          | _ -> fail ("cd: " ^ target ^ ": Not a directory\n")
          | exception Vfs.Err _ -> fail ("cd: " ^ target ^ ": No such file or directory\n"))
      | "cat" | "tee" when name = "cat" ->
          let files = List.filter (fun a -> a <> "-n" && a <> "-") args in
          if files = [] then stdin () >>= fun s -> out.o s >|= fun () -> 0
          else
            Lwt_list.fold_left_s
              (fun rc f -> read_path io f >>= function Ok s -> out.o s >|= fun () -> rc | Error e -> out.e ("cat: " ^ f ^ ": " ^ e ^ "\n") >|= fun () -> 1)
              0 files
      | "tee" ->
          stdin () >>= fun s ->
          let append = List.mem "-a" args in
          Lwt_list.iter_s (fun f -> write_path ~append io f s) (List.filter (fun a -> a.[0] <> '-') args) >>= fun () ->
          out.o s >|= fun () -> 0
      | "ls" ->
          let fl, paths = opt_flags args in
          let paths = if paths = [] then [ "." ] else paths in
          Lwt_list.fold_left_s
            (fun rc p ->
              match Vfs.resolve ~cwd:io.cwd p with
              | exception Vfs.Err _ -> out.e ("ls: cannot access '" ^ p ^ "': No such file or directory\n") >|= fun () -> 2
              | n, _ ->
                  let entries =
                    match n.kind with
                    | Dir h -> List.sort compare (Hashtbl.fold (fun k v a -> if (has fl 'a' || has fl 'A') || k.[0] <> '.' then (k, v) :: a else a) h [])
                    | _ -> [ (p, n) ]
                  in
                  let line (k, v) =
                    if has fl 'l' then
                      let t = match v.Vfs.kind with Dir _ -> 'd' | Symlink _ -> 'l' | _ -> '-' in
                      Printf.sprintf "%c%s 1 agent agent %8d %s%s\n" t (if v.mode land 0o111 <> 0 then "rwxr-xr-x" else "rw-r--r--") (Vfs.size v) k
                        (match v.kind with Symlink s -> " -> " ^ s | _ -> "")
                    else k ^ "\n"
                  in
                  out.o (String.concat "" (List.map line entries)) >|= fun () -> rc)
            0 paths
      | "mkdir" ->
          let fl, paths = opt_flags args in
          Lwt_list.fold_left_s
            (fun rc p ->
              if has fl 'p' then (ignore (Vfs.mkdir_p (abs io p)); Lwt.return rc)
              else
                match Vfs.lookup ~cwd:io.cwd p with
                | Some _ -> out.e ("mkdir: cannot create directory '" ^ p ^ "': File exists\n") >|= fun () -> 1
                | None -> (
                    match Vfs.parent ~cwd:io.cwd p with
                    | dir, nm -> Vfs.add dir nm (Vfs.mk (Dir (Hashtbl.create 8)) 0o755); Lwt.return rc
                    | exception Vfs.Err _ -> out.e ("mkdir: cannot create directory '" ^ p ^ "'\n") >|= fun () -> 1))
            0 paths
      | "rm" | "rmdir" ->
          let fl, paths = opt_flags args in
          Lwt_list.fold_left_s
            (fun rc p ->
              match Vfs.parent ~cwd:io.cwd p with
              | dir, nm when Hashtbl.mem (Vfs.entries dir) nm ->
                  let n = Hashtbl.find (Vfs.entries dir) nm in
                  (match n.kind with
                  | Dir h when name = "rm" && not (has fl 'r' || has fl 'R') -> out.e ("rm: cannot remove '" ^ p ^ "': Is a directory\n") >|= fun () -> 1
                  | Dir h when name = "rmdir" && Hashtbl.length h > 0 -> out.e ("rmdir: failed to remove '" ^ p ^ "': Directory not empty\n") >|= fun () -> 1
                  | _ -> Hashtbl.remove (Vfs.entries dir) nm; Lwt.return rc)
              | _ -> if has fl 'f' then Lwt.return rc else out.e (name ^ ": cannot remove '" ^ p ^ "': No such file or directory\n") >|= fun () -> 1
              | exception Vfs.Err _ -> if has fl 'f' then Lwt.return rc else out.e (name ^ ": cannot remove '" ^ p ^ "'\n") >|= fun () -> 1)
            0 paths
      | "touch" ->
          Lwt_list.iter_s
            (fun p -> match Vfs.lookup ~cwd:io.cwd p with Some n -> n.mtime <- !Vfs.now (); Lwt.return_unit | None -> write_path io p "")
            (List.filter (fun a -> a.[0] <> '-') args)
          >|= fun () -> 0
      | "test" | "[" -> (
          let args = if name = "[" then List.filter (( <> ) "]") args else args in
          let neg, args = match args with "!" :: r -> (true, r) | r -> (false, r) in
          let r =
            match args with
            | [ "-f"; p ] -> (match Vfs.lookup ~cwd:io.cwd p with Some { kind = File _ | Builtin _; _ } -> true | _ -> false)
            | [ "-d"; p ] -> (match Vfs.lookup ~cwd:io.cwd p with Some { kind = Dir _; _ } -> true | _ -> false)
            | [ ("-e" | "-r" | "-x" | "-s"); p ] -> Vfs.lookup ~cwd:io.cwd p <> None
            | [ "-n"; s ] -> s <> ""
            | [ "-z"; s ] -> s = ""
            | [ a; "="; b ] | [ a; "=="; b ] -> a = b
            | [ a; "!="; b ] -> a <> b
            | [ a; ("-eq" | "-ne" | "-lt" | "-gt" | "-le" | "-ge" as op); b ] -> (
                match (int_of_string_opt (String.trim a), int_of_string_opt (String.trim b)) with
                | Some x, Some y -> (match op with "-eq" -> x = y | "-ne" -> x <> y | "-lt" -> x < y | "-gt" -> x > y | "-le" -> x <= y | _ -> x >= y)
                | _ -> false)
            | [ ("-w" | "-L" | "-h"); p ] -> Vfs.lookup ~follow:false ~cwd:io.cwd p <> None
            | [ s ] -> s <> ""
            | _ -> false
          in
          Lwt.return (if r <> neg then 0 else 1))
      | "head" | "tail" -> (
          let n, files =
            match args with
            | "-n" :: k :: r -> (int_of_string_opt k, r)
            | k :: r when String.length k > 1 && k.[0] = '-' -> (int_of_string_opt (String.sub k 1 (String.length k - 1)), r)
            | r -> (Some 10, r)
          in
          let n = Option.value n ~default:10 in
          let take s =
            let l = Array.of_list (lines s) in
            let len = Array.length l in
            let sub = if name = "head" then Array.sub l 0 (min n len) else Array.sub l (max 0 (len - n)) (min n len) in
            unlines (Array.to_list sub)
          in
          match files with
          | [] -> stdin () >>= fun s -> out.o (take s) >|= fun () -> 0
          | f :: _ -> (read_path io f >>= function Ok s -> out.o (take s) >|= fun () -> 0 | Error e -> fail (name ^ ": " ^ f ^ ": " ^ e ^ "\n")))
      | "wc" ->
          let fl, files = opt_flags args in
          let count s =
            let l = List.length (lines s) and w = List.length (List.filter (( <> ) "") (String.split_on_char ' ' (String.map (fun c -> if c = '\n' || c = '\t' then ' ' else c) s))) in
            if has fl 'l' then string_of_int l else if has fl 'c' then string_of_int (String.length s) else Printf.sprintf "%d %d %d" l w (String.length s)
          in
          (match files with
          | [] -> stdin () >>= fun s -> out.o (count s ^ "\n")
          | fs -> Lwt_list.iter_s (fun f -> read_path io f >>= function Ok s -> out.o (count s ^ " " ^ f ^ "\n") | Error _ -> Lwt.return_unit) fs)
          >|= fun () -> 0
      | "grep" | "rg" ->
          let fl, rest = opt_flags (List.filter (fun a -> a <> "--color=never" && a <> "--no-heading") args) in
          (match rest with
          | [] -> fail (name ^ ": no pattern\n")
          | pat :: files ->
              let ci = has fl 'i' and number = has fl 'n' || name = "rg" and only_names = has fl 'l' in
              let recursive = has fl 'r' || has fl 'R' || name = "rg" in
              let found = ref false in
              let scan label s =
                let ls = lines s in
                let hits = List.filteri (fun _ l -> contains ~ci l pat <> has fl 'v') ls in
                if hits <> [] then found := true;
                if only_names then (if hits <> [] then out.o (label ^ "\n") else Lwt.return_unit)
                else
                  Lwt_list.iteri_s
                    (fun i l ->
                      if contains ~ci l pat <> has fl 'v' then
                        out.o ((if label <> "" then label ^ ":" else "") ^ (if number then string_of_int (i + 1) ^ ":" else "") ^ l ^ "\n")
                      else Lwt.return_unit)
                    ls
              in
              (if files = [] && not recursive then stdin () >>= scan ""
               else
                 let files = if files = [] then [ "." ] else files in
                 Lwt_list.iter_s
                   (fun f ->
                     walk io f (fun p n ->
                         match n.kind with
                         | File _ -> Vfs.read_string n >>= fun s -> if String.contains s '\000' then Lwt.return_unit else scan (if List.length files = 1 && not recursive then "" else p) s
                         | _ -> Lwt.return_unit))
                   files)
              >|= fun () -> if !found then 0 else 1)
      | "sed" -> (
          (* sed -n 'A,Bp' FILE, the agents' favourite way to read a range *)
          let _, rest = opt_flags args in
          match rest with
          | script :: files ->
              let range =
                try Scanf.sscanf script "%d,%dp" (fun a b -> Some (a, b)) with _ -> (try Scanf.sscanf script "%dp" (fun a -> Some (a, a)) with _ -> None)
              in
              (match files with [] -> stdin () >|= fun s -> Ok s | f :: _ -> read_path io f) >>= (function
              | Error e -> fail ("sed: " ^ e ^ "\n")
              | Ok s -> (
                  match range with
                  | Some (a, b) -> out.o (unlines (List.filteri (fun i _ -> i + 1 >= a && i + 1 <= b) (lines s))) >|= fun () -> 0
                  | None -> out.e "sed: only 'A,Bp' scripts are supported by the dummy shell\n" >|= fun () -> 1))
          | [] -> fail "sed: no script\n")
      | "nl" -> (
          let files = List.filter (fun a -> a.[0] <> '-') args in
          (match files with [] -> stdin () >|= fun s -> Ok s | f :: _ -> read_path io f) >>= function
          | Ok s -> out.o (String.concat "" (List.mapi (fun i l -> Printf.sprintf "%6d\t%s\n" (i + 1) l) (lines s))) >|= fun () -> 0
          | Error e -> fail ("nl: " ^ e ^ "\n"))
      | "find" ->
          let rec split_paths acc = function a :: r when a.[0] <> '-' -> split_paths (a :: acc) r | r -> (List.rev acc, r) in
          let paths, preds = split_paths [] args in
          let paths = if paths = [] then [ "." ] else paths in
          let name_pat = let rec g = function "-name" :: p :: _ -> Some p | _ :: r -> g r | [] -> None in g preds in
          let typ = let rec g = function "-type" :: t :: _ -> Some t | _ :: r -> g r | [] -> None in g preds in
          let glob_match pat s =
            match String.index_opt pat '*' with
            | None -> pat = s
            | Some i ->
                let pre = String.sub pat 0 i and suf = String.sub pat (i + 1) (String.length pat - i - 1) in
                String.length s >= String.length pre + String.length suf
                && String.sub s 0 (String.length pre) = pre
                && String.sub s (String.length s - String.length suf) (String.length suf) = suf
          in
          Lwt_list.iter_s
            (fun root ->
              let rootabs = abs io root in
              walk io root (fun p n ->
                  let shown = if root = "." then "." ^ String.sub p (String.length rootabs) (String.length p - String.length rootabs) else p in
                  let shown = if shown = "" then "." else shown in
                  let ok_name = match name_pat with None -> true | Some pat -> glob_match pat (Filename.basename p) in
                  let ok_type = match (typ, n.kind) with None, _ -> true | Some "f", File _ -> true | Some "d", Dir _ -> true | Some "l", Symlink _ -> true | _ -> false in
                  if ok_name && ok_type then out.o (shown ^ "\n") else Lwt.return_unit))
            paths
          >|= fun () -> 0
      | "cp" | "mv" -> (
          let _, rest = opt_flags args in
          match List.rev rest with
          | dst :: srcs_rev ->
              let srcs = List.rev srcs_rev in
              Lwt_list.fold_left_s
                (fun rc src ->
                  read_path io src >>= function
                  | Error e -> out.e (name ^ ": " ^ src ^ ": " ^ e ^ "\n") >|= fun () -> 1
                  | Ok s ->
                      let target = match Vfs.lookup ~cwd:io.cwd dst with Some { kind = Dir _; _ } -> dst ^ "/" ^ Filename.basename src | _ -> dst in
                      write_path io target s >|= fun () ->
                      (if name = "mv" then match Vfs.parent ~cwd:io.cwd src with d, nm -> Hashtbl.remove (Vfs.entries d) nm | exception Vfs.Err _ -> ());
                      rc)
                0 srcs
          | [] -> fail (name ^ ": missing operand\n"))
      | "command" when (match args with a :: _ -> a.[0] <> '-' | [] -> false) -> command io args ~stdin out
      | "which" | "command" ->
          let names = List.filter (fun a -> a.[0] <> '-') args in
          Lwt_list.fold_left_s
            (fun rc n ->
              let path = try List.assoc "PATH" io.env with Not_found -> "/usr/bin:/bin" in
              match List.find_opt (fun d -> Vfs.lookup ~cwd:"/" (d ^ "/" ^ n) <> None) (String.split_on_char ':' path) with
              | Some d -> out.o (d ^ "/" ^ n ^ "\n") >|= fun () -> rc
              | None -> Lwt.return 1)
            0 names
      | "env" when args = [] -> out.o (unlines (List.map (fun (k, v) -> k ^ "=" ^ v) io.env)) >|= fun () -> 0
      | "env" when args = [ "-0" ] -> out.o (String.concat "" (List.map (fun (k, v) -> k ^ "=" ^ v ^ "\000") io.env)) >|= fun () -> 0
      | "env" ->
          let rec go = function a :: r when String.contains a '=' -> go r | "-i" :: r -> go r | r -> r in
          command io (go args) ~stdin out
      | "uname" -> out.o (if List.mem "-a" args then "Linux mirage 6.8.0-mirage #1 SMP aarch64 GNU/Linux\n" else if List.mem "-m" args then "aarch64\n" else "Linux\n") >|= fun () -> 0
      | "whoami" -> out.o "agent\n" >|= fun () -> 0
      | "hostname" -> out.o "mirage\n" >|= fun () -> 0
      | "id" -> out.o "uid=1000(agent) gid=1000(agent) groups=1000(agent)\n" >|= fun () -> 0
      | "date" ->
          let t = !Vfs.now () in
          out.o (Printf.sprintf "%.0f\n" t) >|= fun () -> 0
      | "sleep" ->
          let s = match args with x :: _ -> (try float_of_string x with _ -> 0.) | [] -> 0. in
          Mirage_sleep.ns (Int64.of_float (s *. 1e9)) >|= fun () -> 0
      | "basename" -> out.o ((match args with a :: _ -> Filename.basename a | [] -> "") ^ "\n") >|= fun () -> 0
      | "dirname" -> out.o ((match args with a :: _ -> Filename.dirname a | [] -> ".") ^ "\n") >|= fun () -> 0
      | "realpath" | "readlink" ->
          Lwt_list.iter_s (fun a -> match Vfs.resolve ~cwd:io.cwd a with _, p -> out.o (p ^ "\n") | exception Vfs.Err _ -> Lwt.return_unit) (List.filter (fun a -> a.[0] <> '-') args) >|= fun () -> 0
      | "chmod" -> Lwt.return 0
      | "seq" -> (
          match List.map int_of_string_opt args with
          | [ Some b ] -> out.o (unlines (List.init (max 0 b) (fun i -> string_of_int (i + 1)))) >|= fun () -> 0
          | [ Some a; Some b ] -> out.o (unlines (List.init (max 0 (b - a + 1)) (fun i -> string_of_int (a + i)))) >|= fun () -> 0
          | _ -> fail "seq: bad arguments\n")
      | "sort" -> stdin () >>= fun s -> out.o (unlines (List.sort compare (lines s))) >|= fun () -> 0
      | "uniq" ->
          stdin () >>= fun s ->
          let rec u = function a :: (b :: _ as r) when a = b -> u r | a :: r -> a :: u r | [] -> [] in
          out.o (unlines (u (lines s))) >|= fun () -> 0
      | "apply_patch" | "applypatch" -> (
          match args with
          | p :: _ -> apply_patch io p out
          | [] -> stdin () >>= fun s -> apply_patch io s out)
      | "tr" -> (
          let fl, sets = opt_flags args in
          let expand s =
            (* a-z ranges and \n escapes *)
            let s = Stubs.unescape s in
            let b = Buffer.create 32 and n = String.length s in
            let rec go i =
              if i < n then
                if i + 2 < n && s.[i + 1] = '-' then (
                  for c = Char.code s.[i] to Char.code s.[i + 2] do Buffer.add_char b (Char.chr c) done;
                  go (i + 3))
                else (Buffer.add_char b s.[i]; go (i + 1))
            in
            go 0;
            Buffer.contents b
          in
          stdin () >>= fun s ->
          match (has fl 'd', List.map expand sets) with
          | true, [ d ] -> out.o (String.concat "" (List.map (String.make 1) (List.filter (fun c -> not (String.contains d c)) (List.of_seq (String.to_seq s))))) >|= fun () -> 0
          | false, [ a; b ] when b <> "" ->
              let map c = match String.index_opt a c with Some i -> b.[min i (String.length b - 1)] | None -> c in
              out.o (String.map map s) >|= fun () -> 0
          | _ -> fail "tr: unsupported arguments\n")
      | "cut" -> (
          let rec opts d f = function
            | "-d" :: x :: r -> opts (Some x) f r
            | "-f" :: x :: r -> opts d (Some x) r
            | a :: r when String.length a > 2 && String.sub a 0 2 = "-d" -> opts (Some (String.sub a 2 (String.length a - 2))) f r
            | a :: r when String.length a > 2 && String.sub a 0 2 = "-f" -> opts d (Some (String.sub a 2 (String.length a - 2))) r
            | r -> (d, f, r)
          in
          let d, f, files = opts None None args in
          let delim = match d with Some s when s <> "" -> s.[0] | _ -> '\t' in
          let fields =
            match f with
            | None -> []
            | Some spec ->
                List.concat_map
                  (fun part ->
                    match String.split_on_char '-' part with
                    | [ a ] -> Option.to_list (int_of_string_opt a)
                    | [ a; "" ] -> (match int_of_string_opt a with Some a -> List.init 64 (fun i -> a + i) | None -> [])
                    | [ a; b ] -> (match (int_of_string_opt a, int_of_string_opt b) with Some a, Some b -> List.init (max 0 (b - a + 1)) (fun i -> a + i) | _ -> [])
                    | _ -> [])
                  (String.split_on_char ',' spec)
          in
          let cut_line l =
            let cols = String.split_on_char delim l in
            String.concat (String.make 1 delim) (List.filteri (fun i _ -> List.mem (i + 1) fields) cols)
          in
          let go s = out.o (unlines (List.map cut_line (lines s))) in
          match files with
          | [] -> stdin () >>= go >|= fun () -> 0
          | fs -> Lwt_list.fold_left_s (fun rc f -> read_path io f >>= function Ok s -> go s >|= fun () -> rc | Error e -> out.e ("cut: " ^ f ^ ": " ^ e ^ "\n") >|= fun () -> 1) 0 fs)
      | "xargs" ->
          let rec opts n repl = function
            | "-n" :: k :: r -> opts (int_of_string_opt k) repl r
            | "-I" :: s :: r -> opts n (Some s) r
            | ("-0" | "-r" | "--no-run-if-empty") :: r -> opts n repl r
            | r -> (n, repl, r)
          in
          let n, repl, cmd = opts None None args in
          let cmd = if cmd = [] then [ "echo" ] else cmd in
          stdin () >>= fun s ->
          let none = fun () -> Lwt.return "" in
          (match repl with
          | Some r ->
              let subst a w = match Stubs.cut r a with Some (x, y) -> x ^ w ^ y | None -> a in
              Lwt_list.fold_left_s (fun rc l -> command io (List.map (fun a -> subst a l) cmd) ~stdin:none out >|= fun c -> max rc c) 0 (List.filter (( <> ) "") (lines s))
          | None ->
              let words = List.filter (( <> ) "") (String.split_on_char ' ' (String.map (fun c -> if c = '\n' || c = '\t' || c = '\000' then ' ' else c) s)) in
              let rec chunks = function
                | [] -> []
                | l -> (
                    match n with
                    | Some k when k > 0 -> let rec take i acc = function x :: r when i < k -> take (i + 1) (x :: acc) r | r -> (List.rev acc, r) in let c, r = take 0 [] l in c :: chunks r
                    | _ -> [ l ])
              in
              if words = [] then Lwt.return 0
              else Lwt_list.fold_left_s (fun rc ws -> command io (cmd @ ws) ~stdin:none out >|= fun c -> max rc c) 0 (chunks words))
      | "stat" ->
          let fl, files = opt_flags (List.filter (fun a -> not (String.length a > 2 && String.sub a 0 2 = "--")) args) in
          let fmt = match args with "-c" :: f :: _ -> Some f | _ -> None in
          let files = match fmt with Some f -> List.filter (( <> ) f) files | None -> files in
          Lwt_list.fold_left_s
            (fun rc f ->
              match Vfs.resolve ~cwd:io.cwd f with
              | n, _ ->
                  let ty = match n.kind with Dir _ -> "directory" | Symlink _ -> "symbolic link" | Chr _ -> "character special file" | _ -> "regular file" in
                  let line =
                    match fmt with
                    | Some fmt_s ->
                        let rec repl s k v = match Stubs.cut k s with Some (a, b) -> a ^ v ^ repl b k v | None -> s in
                        List.fold_left (fun s (k, v) -> repl s k v) fmt_s
                          [ ("%s", string_of_int (Vfs.size n)); ("%n", f); ("%F", ty); ("%a", Printf.sprintf "%o" n.mode); ("%Y", Printf.sprintf "%.0f" n.mtime) ]
                        ^ "\n"
                    | None -> Printf.sprintf "  File: %s\n  Size: %d\t%s\nAccess: (%04o)\n" f (Vfs.size n) ty n.mode
                  in
                  out.o line >|= fun () -> rc
              | exception Vfs.Err _ -> out.e ("stat: cannot statx '" ^ f ^ "': No such file or directory\n") >|= fun () -> 1)
            0 files
          >|= fun rc -> ignore fl; rc
      | "ln" -> (
          let fl, rest = opt_flags args in
          match rest with
          | [ target; link ] when has fl 's' ->
              let dir, nm = Vfs.parent ~cwd:io.cwd link in
              if has fl 'f' || not (Hashtbl.mem (Vfs.entries dir) nm) then (Vfs.add dir nm (Vfs.mk (Symlink target) 0o777); Lwt.return 0)
              else fail ("ln: failed to create symbolic link '" ^ link ^ "': File exists\n")
          | [ target; link ] -> (read_path io target >>= function Ok s -> write_path io link s >|= fun () -> 0 | Error e -> fail ("ln: " ^ target ^ ": " ^ e ^ "\n"))
          | _ -> fail "ln: missing operand\n")
      | "file" ->
          Lwt_list.iter_s
            (fun f ->
              match Vfs.resolve ~cwd:io.cwd f with
              | { kind = Dir _; _ }, _ -> out.o (f ^ ": directory\n")
              | { kind = Builtin _; _ }, _ -> out.o (f ^ ": ELF 64-bit LSB executable, ARM aarch64 (kykeon builtin)\n")
              | n, _ ->
                  Vfs.read_string n >>= fun s ->
                  let kind =
                    if String.length s >= 4 && String.sub s 0 4 = "\127ELF" then "ELF 64-bit LSB executable, ARM aarch64"
                    else if s = "" then "empty"
                    else if String.exists (fun c -> Char.code c < 9 || (Char.code c > 13 && Char.code c < 32)) (String.sub s 0 (min 512 (String.length s))) then "data"
                    else "ASCII text"
                  in
                  out.o (f ^ ": " ^ kind ^ "\n")
              | exception Vfs.Err _ -> out.o (f ^ ": cannot open `" ^ f ^ "' (No such file or directory)\n"))
            (List.filter (fun a -> a.[0] <> '-') args)
          >|= fun () -> 0
      | "yes" ->
          (* a pipe here holds a command's whole output, so stop at 1000 lines *)
          let w = match args with [] -> "y" | l -> String.concat " " l in
          out.o (String.concat "" (List.init 1000 (fun _ -> w ^ "\n"))) >|= fun () -> 0
      | _ -> external_ io argv ~stdin out)

and external_ io argv ~stdin out =
  (* the hook reads stdin only if it needs it: a stub must not wait for the
     end of a terminal *)
  io.action ~cwd:io.cwd argv ~stdin >>= function
  | Some (rc, o, e) -> out.o o >>= fun () -> out.e e >|= fun () -> rc
  | None ->
      out.e ("sh: " ^ List.hd argv ^ ": command not found\n") >|= fun () -> 127

(* ---------- the interpreter ---------- *)

and run_script io (src : string) ~stdin out : int Lwt.t =
  (* ---- lexing ----
     Words keep their expansions as markers, filled in when the command
     runs (so assignments, loops and $? see the current state):
       \001 K PAYLOAD \002   K = v/V variable spec, c/C command substitution
                             source, a/A arithmetic; lower case inside
                             double quotes, upper case unquoted (split)
       \003 X                X ('*' or '?') is an unquoted glob character *)
  let n = String.length src in
  let toks = ref [] and cur = Buffer.create 32 and have = ref false in
  let heredocs = ref [] in
  let push () = if !have then (toks := `W (Buffer.contents cur) :: !toks; Buffer.clear cur; have := false) in
  let mark k payload = Buffer.add_char cur '\001'; Buffer.add_char cur k; Buffer.add_string cur payload; Buffer.add_char cur '\002' in
  (* index just past the ')' that closes the '(' at i, skipping quotes *)
  let close_paren i =
    let rec go j depth =
      if j >= n then n
      else
        match src.[j] with
        | '(' -> go (j + 1) (depth + 1)
        | ')' -> if depth = 1 then j + 1 else go (j + 1) (depth - 1)
        | '\'' -> (match String.index_from_opt src (j + 1) '\'' with Some k -> go (k + 1) depth | None -> n)
        | '"' -> let rec q k = if k >= n then n else if src.[k] = '\\' then q (k + 2) else if src.[k] = '"' then k + 1 else q (k + 1) in go (q (j + 1)) depth
        | '\\' -> go (j + 2) depth
        | _ -> go (j + 1) depth
    in
    go i 0
  in
  (* a $... expansion at i; quoted: inside "..." *)
  let dollar i ~quoted =
    let up c = if quoted then c else Char.uppercase_ascii c in
    if i + 2 < n && src.[i + 1] = '(' && src.[i + 2] = '(' then (
      (* $(( arithmetic )) *)
      let j = close_paren (i + 1) in
      mark (up 'a') (String.sub src (i + 3) (max 0 (j - i - 5)));
      j)
    else if i + 1 < n && src.[i + 1] = '(' then (
      let j = close_paren (i + 1) in
      mark (up 'c') (String.sub src (i + 2) (max 0 (j - i - 3)));
      j)
    else if i + 1 < n && src.[i + 1] = '{' then
      match String.index_from_opt src i '}' with
      | Some j -> mark (up 'v') (String.sub src (i + 2) (j - i - 2)); j + 1
      | None -> Buffer.add_char cur '$'; i + 1
    else if i + 1 < n && (match src.[i + 1] with '?' | '@' | '*' | '#' | '$' | '!' | '0' .. '9' -> true | _ -> false) then (
      mark (up 'v') (String.make 1 src.[i + 1]);
      i + 2)
    else
      let j = ref (i + 1) in
      while !j < n && (match src.[!j] with 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' -> true | _ -> false) do incr j done;
      if !j = i + 1 then (Buffer.add_char cur '$'; i + 1) else (mark (up 'v') (String.sub src (i + 1) (!j - i - 1)); !j)
  in
  let backtick i ~quoted =
    let j = match String.index_from_opt src (i + 1) '`' with Some j -> j | None -> n in
    mark (if quoted then 'c' else 'C') (String.sub src (i + 1) (max 0 (j - i - 1)));
    j + 1
  in
  (* the next char ends a reserved word like { or } *)
  let ends_word j = j >= n || (match src.[j] with ' ' | '\t' | '\n' | ';' | ')' | '&' | '|' -> true | _ -> false) in
  let i = ref 0 in
  while !i < n do
    let c = src.[!i] in
    (match c with
    | ' ' | '\t' -> push (); incr i
    | '\n' -> push (); toks := `Op ";" :: !toks; incr i;
        (* collect pending heredoc bodies *)
        List.iter
          (fun (delim, slot) ->
            let b = Buffer.create 256 in
            let fin = ref false in
            while (not !fin) && !i < n do
              let e = match String.index_from_opt src !i '\n' with Some e -> e | None -> n in
              let line = String.sub src !i (e - !i) in
              i := e + 1;
              if String.trim line = delim then fin := true else (Buffer.add_string b line; Buffer.add_char b '\n')
            done;
            slot := Buffer.contents b)
          (List.rev !heredocs);
        heredocs := []
    | '\'' ->
        have := true;
        let j = try String.index_from src (!i + 1) '\'' with Not_found -> n in
        Buffer.add_string cur (String.sub src (!i + 1) (max 0 (j - !i - 1)));
        i := j + 1
    | '"' ->
        have := true;
        incr i;
        while !i < n && src.[!i] <> '"' do
          if src.[!i] = '\\' && !i + 1 < n && (match src.[!i + 1] with '"' | '\\' | '$' | '`' -> true | _ -> false) then (Buffer.add_char cur src.[!i + 1]; i := !i + 2)
          else if src.[!i] = '$' then i := dollar !i ~quoted:true
          else if src.[!i] = '`' then i := backtick !i ~quoted:true
          else (Buffer.add_char cur src.[!i]; incr i)
        done;
        incr i
    | '\\' when !i + 1 < n -> have := true; if src.[!i + 1] <> '\n' then Buffer.add_char cur src.[!i + 1]; i := !i + 2
    | '$' -> have := true; i := dollar !i ~quoted:false
    | '`' -> have := true; i := backtick !i ~quoted:false
    | ('*' | '?') -> have := true; Buffer.add_char cur '\003'; Buffer.add_char cur c; incr i
    | '#' when not !have -> (match String.index_from_opt src !i '\n' with Some j -> i := j | None -> i := n)
    | ';' when !i + 1 < n && src.[!i + 1] = ';' -> push (); toks := `Op ";;" :: !toks; i := !i + 2
    | ';' -> push (); toks := `Op ";" :: !toks; incr i
    | '&' when !i + 1 < n && src.[!i + 1] = '&' -> push (); toks := `Op "&&" :: !toks; i := !i + 2
    | '|' when !i + 1 < n && src.[!i + 1] = '|' -> push (); toks := `Op "||" :: !toks; i := !i + 2
    | '|' -> push (); toks := `Op "|" :: !toks; incr i
    | '&' when !i + 1 < n && src.[!i + 1] = '>' -> push (); toks := `Redir "&>" :: !toks; i := !i + 2
    | '&' -> push (); incr i (* background: run in the foreground *)
    | '<' when !i + 1 < n && src.[!i + 1] = '<' && not (!i + 2 < n && src.[!i + 2] = '<') ->
        push ();
        i := !i + 2;
        if !i < n && src.[!i] = '-' then incr i;
        while !i < n && src.[!i] = ' ' do incr i done;
        let j = ref !i in
        while !j < n && src.[!j] <> '\n' && src.[!j] <> ' ' && src.[!j] <> ';' do incr j done;
        let raw = String.sub src !i (!j - !i) in
        let delim = String.concat "" (String.split_on_char '\'' (String.concat "" (String.split_on_char '"' raw))) in
        let slot = ref "" in
        heredocs := (delim, slot) :: !heredocs;
        toks := `Heredoc slot :: !toks;
        i := !j
    | '<' when !i + 2 < n && src.[!i + 1] = '<' && src.[!i + 2] = '<' ->
        (* <<< here-string: the next word, plus a newline *)
        push (); i := !i + 3; toks := `Redir "<<<" :: !toks
    | '>' | '<' ->
        let fdpfx = if !have && (let s = Buffer.contents cur in String.length s = 1 && s.[0] >= '0' && s.[0] <= '9') then (let s = Buffer.contents cur in Buffer.clear cur; have := false; s) else "" in
        push ();
        let op =
          if c = '>' && !i + 1 < n && src.[!i + 1] = '>' then (i := !i + 2; ">>")
          else if c = '>' && !i + 1 < n && src.[!i + 1] = '|' then (i := !i + 2; ">") (* >| ignores noclobber *)
          else if !i + 1 < n && src.[!i + 1] = '&' then (i := !i + 2; String.make 1 c ^ "&")
          else (incr i; String.make 1 c)
        in
        toks := `Redir (fdpfx ^ op) :: !toks
    | '(' when !i + 1 < n && src.[!i + 1] = ')' && !have && Buffer.length cur > 0 && Buffer.nth cur (Buffer.length cur - 1) = '=' ->
        (* x=() : an empty array, kept as a word *)
        Buffer.add_string cur "()"; i := !i + 2
    | '(' when !i + 1 < n && src.[!i + 1] = ')' -> push (); toks := `Op "()" :: !toks; i := !i + 2
    | '(' when (not !have) && !i + 1 < n && src.[!i + 1] = '(' ->
        (* (( arithmetic )) as a command *)
        let j = close_paren !i in
        toks := `W ("\001A" ^ String.sub src (!i + 2) (max 0 (j - !i - 4)) ^ "\002") :: `W "((" :: !toks;
        i := j
    | '(' | ')' -> push (); toks := `Op (String.make 1 c) :: !toks; incr i
    | '{' when (not !have) && ends_word (!i + 1) -> toks := `Op "{" :: !toks; incr i
    | '}' when (not !have) && ends_word (!i + 1) -> toks := `Op "}" :: !toks; incr i
    | c -> have := true; Buffer.add_char cur c; incr i)
  done;
  push ();
  let toks = List.rev !toks in
  (* ---- parsing ---- *)
  let stream = ref toks in
  let peek () = match !stream with t :: _ -> Some t | [] -> None in
  let next () = match !stream with t :: r -> stream := r; Some t | [] -> None in
  let rec skip_seps () = match peek () with Some (`Op ";") -> ignore (next ()); skip_seps () | _ -> () in
  let expect_word w = skip_seps (); match peek () with Some (`W x) when x = w -> ignore (next ()) | _ -> () in
  let redirs () =
    let rec go acc =
      match peek () with
      | Some (`Redir _ as r) -> ignore (next ()); (match peek () with Some (`W _ as w) -> ignore (next ()); go (w :: r :: acc) | _ -> go (r :: acc))
      | Some (`Heredoc _ as h) -> ignore (next ()); go (h :: acc)
      | _ -> List.rev acc
    in
    go []
  in
  let rec parse_list stops =
    (* andor lists separated by ; up to a reserved word in stops *)
    let rec go acc =
      skip_seps ();
      match peek () with
      | None -> List.rev acc
      | Some (`W w) when List.mem w stops -> List.rev acc
      | Some (`Op o) when List.mem o stops -> List.rev acc
      | Some (`Op (")" | "}" | ";;")) -> List.rev acc
      | _ ->
          let before = !stream in
          let a = parse_andor stops in
          (* always make progress: drop a token nothing could parse *)
          if !stream == before then (ignore (next ()); go acc) else go (a :: acc)
    in
    go []
  and parse_andor stops =
    let first = parse_pipeline stops in
    let rec go acc =
      match peek () with
      | Some (`Op (("&&" | "||") as o)) -> ignore (next ()); skip_seps (); let p = parse_pipeline stops in go ((o, p) :: acc)
      | _ -> List.rev acc
    in
    (first, go [])
  and parse_pipeline stops =
    let c = parse_cmd stops in
    match peek () with Some (`Op "|") -> ignore (next ()); skip_seps (); c :: parse_pipeline stops | _ -> [ c ]
  and parse_cmd stops =
    match peek () with
    | Some (`W "!") -> ignore (next ()); Not (parse_cmd stops)
    | Some (`W "if") ->
        ignore (next ());
        let rec arms acc =
          let cond = parse_list [ "then" ] in
          expect_word "then";
          let body = parse_list [ "elif"; "else"; "fi" ] in
          match next () with
          | Some (`W "elif") -> arms ((cond, body) :: acc)
          | Some (`W "else") -> let e = parse_list [ "fi" ] in expect_word "fi"; (List.rev ((cond, body) :: acc), e)
          | _ -> (List.rev ((cond, body) :: acc), [])
        in
        let a, e = arms [] in
        If (a, e, redirs ())
    | Some (`W (("while" | "until") as k)) ->
        ignore (next ());
        let cond = parse_list [ "do" ] in
        expect_word "do";
        let body = parse_list [ "done" ] in
        expect_word "done";
        While (k = "until", cond, body, redirs ())
    | Some (`W "for") ->
        ignore (next ());
        let var = match next () with Some (`W v) -> v | _ -> "_" in
        let words =
          match peek () with
          | Some (`W "in") ->
              ignore (next ());
              let rec ws acc = match peek () with Some (`W w) when w <> "do" -> ignore (next ()); ws (`W w :: acc) | _ -> List.rev acc in
              Some (ws [])
          | _ -> None
        in
        expect_word "do";
        let body = parse_list [ "done" ] in
        expect_word "done";
        For (var, words, body, redirs ())
    | Some (`W "case") ->
        ignore (next ());
        let subject = match next () with Some (`W w) -> `W w | _ -> `W "" in
        expect_word "in";
        let rec arms acc =
          skip_seps ();
          match peek () with
          | Some (`W "esac") | None -> ignore (next ()); List.rev acc
          | _ ->
              (match peek () with Some (`Op "(") -> ignore (next ()) | _ -> ());
              let rec pats acc = match next () with Some (`W p) -> (match peek () with Some (`Op "|") -> ignore (next ()); pats (`W p :: acc) | _ -> List.rev (`W p :: acc)) | _ -> List.rev acc in
              let ps = pats [] in
              (match peek () with Some (`Op ")") -> ignore (next ()) | _ -> ());
              let body = parse_list [ "esac" ] in
              (match peek () with Some (`Op ";;") -> ignore (next ()) | _ -> ());
              arms ((ps, body) :: acc)
        in
        let a = arms [] in
        Case (subject, a, redirs ())
    | Some (`Op "{") ->
        ignore (next ());
        let body = parse_list [ "}" ] in
        (match peek () with Some (`Op "}") -> ignore (next ()) | _ -> ());
        Group (body, redirs ())
    | Some (`Op "(") ->
        ignore (next ());
        let body = parse_list [ ")" ] in
        (match peek () with Some (`Op ")") -> ignore (next ()) | _ -> ());
        Group (body, redirs ())
    | Some (`W "function") -> (
        ignore (next ());
        match next () with
        | Some (`W name) ->
            (match peek () with Some (`Op "()") -> ignore (next ()) | _ -> ());
            skip_seps ();
            Func (name, parse_cmd stops)
        | _ -> Simple [])
    | Some (`W name) when (match !stream with _ :: `Op "()" :: _ -> true | _ -> false) ->
        ignore (next ()); ignore (next ()); skip_seps ();
        Func (name, parse_cmd stops)
    | _ ->
        let rec simple acc =
          match peek () with
          | Some ((`W _ | `Redir _ | `Heredoc _) as t) -> ignore (next ()); simple (t :: acc)
          | _ -> List.rev acc
        in
        Simple (simple [])
  in
  let script = parse_list [] in
  (* ---- running ---- *)
  let fail_cmd () = Lwt.return 1 in
  let rec run_list l ~stdin out =
    Lwt_list.fold_left_s (fun _ a -> run_andor a ~stdin out) io.status l
  and run_andor (first, rest) ~stdin out =
    run_pipeline first ~stdin out >>= fun rc ->
    io.status <- rc;
    Lwt_list.fold_left_s
      (fun rc (op, p) ->
        if (op = "&&" && rc = 0) || (op = "||" && rc <> 0) then (run_pipeline p ~stdin out >|= fun rc -> io.status <- rc; rc) else Lwt.return rc)
      rc rest
  and run_pipeline cmds ~stdin out =
    match cmds with
    | [] -> Lwt.return 0
    | [ c ] -> run_cmd c ~stdin out
    | c :: rest ->
        let b = Buffer.create 256 in
        run_cmd c ~stdin { out with o = (fun s -> Buffer.add_string b s; Lwt.return_unit) } >>= fun _ ->
        run_pipeline rest ~stdin:(fun () -> Lwt.return (Buffer.contents b)) out
  and run_cmd c ~stdin out =
    Lwt.pause () >>= fun () ->
    match c with
    | Simple items -> exec_simple items ~stdin out
    | Not c -> run_cmd c ~stdin out >|= fun rc -> if rc = 0 then 1 else 0
    | Group (body, rd) -> with_redirs rd ~stdin out (fun ~stdin out -> run_list body ~stdin out)
    | If (arms, els, rd) ->
        with_redirs rd ~stdin out (fun ~stdin out ->
            let rec go = function
              | (cond, body) :: r -> run_list cond ~stdin out >>= fun rc -> if rc = 0 then run_list body ~stdin out else go r
              | [] -> if els = [] then Lwt.return 0 else run_list els ~stdin out
            in
            go arms)
    | While (until, cond, body, rd) ->
        with_redirs rd ~stdin out (fun ~stdin out ->
            (* one input for the whole loop, consumed by read *)
            let st = ref None in
            let rec src () = match !st with Some s -> Lwt.return s | None -> stdin () >|= fun s -> st := Some s; ignore src; s in
            consumable := (src, st) :: !consumable;
            let stdin = src in
            Lwt.finalize (fun () ->
            let rec loop last k =
              if k > 100_000 then Lwt.return last
              else
                run_list cond ~stdin out >>= fun rc ->
                if (rc = 0) <> until then run_list body ~stdin out >>= fun last -> Lwt.pause () >>= fun () -> loop last (k + 1) else Lwt.return last
            in
            loop 0 0) (fun () -> consumable := List.filter (fun (f, _) -> f != src) !consumable; Lwt.return_unit))
    | For (var, words, body, rd) ->
        with_redirs rd ~stdin out (fun ~stdin out ->
            (match words with Some ws -> expand_all ws | None -> Lwt.return io.pos) >>= fun values ->
            Lwt_list.fold_left_s (fun _ v -> io.env <- (var, v) :: List.remove_assoc var io.env; run_list body ~stdin out) 0 values)
    | Case (subject, arms, rd) ->
        with_redirs rd ~stdin out (fun ~stdin out ->
            expand_all [ subject ] >>= fun s ->
            let s = String.concat " " s in
            let rec go = function
              | (pats, body) :: r ->
                  expand_all ~glob:false pats >>= fun ps ->
                  if List.exists (fun p -> glob_match p s) ps then run_list body ~stdin out else go r
              | [] -> Lwt.return 0
            in
            go arms)
    | Func (name, body) ->
        io.funcs <- (name, body) :: List.remove_assoc name io.funcs;
        Lwt.return 0
  (* expansion of one word into fields *)
  and expand ?(glob = true) w =
    let n = String.length w in
    let b = Buffer.create n in
    let split = ref false and quoted_at = ref false in
    let rec go i =
      if i >= n then Lwt.return_unit
      else if w.[i] = '\001' && i + 1 < n then (
        let k = w.[i + 1] in
        let j = match String.index_from_opt w (i + 2) '\002' with Some j -> j | None -> n in
        let payload = String.sub w (i + 2) (max 0 (j - i - 2)) in
        if Char.uppercase_ascii k = k then split := true;
        (match Char.lowercase_ascii k with
        | 'v' ->
            if payload = "@" && k = 'v' && n = j + 1 && i = 0 then quoted_at := true;
            Lwt.return (var_value payload)
        | 'c' ->
            let cb = Buffer.create 256 in
            script_exit (fun () -> run_script io payload ~stdin:(fun () -> Lwt.return "") { o = (fun s -> Buffer.add_string cb s; Lwt.return_unit); e = out.e }) >|= fun _ ->
            let s = Buffer.contents cb in
            let rec trim k = if k > 0 && s.[k - 1] = '\n' then trim (k - 1) else k in
            String.sub s 0 (trim (String.length s))
        | 'a' -> expand payload >|= fun parts -> string_of_int (arith (fun k -> List.assoc_opt k io.env) (String.concat " " parts))
        | _ -> Lwt.return "")
        >>= fun v ->
        Buffer.add_string b v;
        go (j + 1))
      else (Buffer.add_char b w.[i]; go (i + 1))
    in
    go 0 >>= fun () ->
    let s = Buffer.contents b in
    if !quoted_at then Lwt.return io.pos
    else
      let fields = if !split then List.filter (( <> ) "") (String.split_on_char ' ' (String.map (fun c -> if c = '\n' || c = '\t' then ' ' else c) s)) else [ s ] in
      Lwt.return
        (List.concat_map
           (fun f ->
             if glob && String.contains f '\003' then
               let pat = String.concat "" (String.split_on_char '\003' f) in
               match glob_paths io.cwd pat with [] -> [ pat ] | l -> l
             else [ String.concat "" (String.split_on_char '\003' f) ])
           fields)
  and expand_all ?glob ws = Lwt_list.map_s (function `W w -> expand ?glob w | _ -> Lwt.return []) ws >|= List.concat
  and var_value spec =
    let get k =
      match k with
      | "?" -> Some (string_of_int io.status)
      | "#" -> Some (string_of_int (List.length io.pos))
      | "@" | "*" -> Some (String.concat " " io.pos)
      | "$" -> Some "1"
      | "!" -> Some "0"
      | "0" -> Some "sh"
      | k when int_of_string_opt k <> None -> List.nth_opt io.pos (int_of_string k - 1)
      | k -> List.assoc_opt k io.env
    in
    if String.length spec > 1 && spec.[0] = '#' then string_of_int (String.length (Option.value ~default:"" (get (String.sub spec 1 (String.length spec - 1)))))
    else
      (* NAME, NAME:-word, NAME-word, NAME:=word, NAME:+word *)
      let l = String.length spec in
      let rec name_end k = if k < l && (match spec.[k] with 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' | '?' | '@' | '*' | '#' | '$' | '!' -> true | _ -> false) then name_end (k + 1) else k in
      let e = name_end 0 in
      let name = String.sub spec 0 e and op = String.sub spec e (l - e) in
      let v = get name in
      let after k = String.sub op k (String.length op - k) in
      let has_op p = String.length op >= String.length p && String.sub op 0 (String.length p) = p in
      if has_op ":-" then (match v with Some s when s <> "" -> s | _ -> after 2)
      else if has_op ":=" then (match v with Some s when s <> "" -> s | _ -> io.env <- (name, after 2) :: List.remove_assoc name io.env; after 2)
      else if has_op ":+" then (match v with Some s when s <> "" -> after 2 | _ -> "")
      else if has_op "-" then (match v with Some s -> s | None -> after 1)
      else if has_op "+" then (match v with Some _ -> after 1 | None -> "")
      else Option.value ~default:"" v
  and with_redirs ?(persist = false) ?line_delim items ~stdin out k =
    (* redirections of a command (simple or compound) *)
    let saved_channels = io.channels and aliases = ref [] and output_fd = ref None and error_fd = ref None in
    let outfile = ref None and errfile = ref None and infile = ref None and err_to_out = ref false and out_to_err = ref false and here = ref None and infd = ref None in
    let rec go = function
      | `W _ :: r -> go r
      | `Redir (">" | "1>") :: `W f :: r -> outfile := Some (f, false); go r
      | `Redir (">>" | "1>>") :: `W f :: r -> outfile := Some (f, true); go r
      | `Redir "2>" :: `W f :: r -> errfile := Some (f, false); go r
      | `Redir "2>>" :: `W f :: r -> errfile := Some (f, true); go r
      | `Redir "2>&" :: `W "1" :: r -> err_to_out := true; go r
      | `Redir "&>" :: `W f :: r -> outfile := Some (f, false); err_to_out := true; go r
      | `Redir (">&" | "1>&") :: `W "2" :: r -> out_to_err := true; go r
      | `Redir ("<" | "0<") :: `W f :: r -> infile := Some (`File f); go r
      | `Redir "<<<" :: `W s :: r -> infile := Some (`Str s); go r
      | `Redir ("<&" | "0<&") :: `W fd :: r -> (match int_of_string_opt fd with Some fd -> infd := Some fd | None -> ()); go r
      | `Redir op :: `W source :: r when Filename.check_suffix op ">&" || Filename.check_suffix op "<&" ->
          let prefix = String.sub op 0 (String.length op - 2) in
          let fd = Option.value ~default:(if op.[String.length op - 2] = '<' then 0 else 1) (int_of_string_opt prefix) in
          aliases := (fd, source) :: !aliases;
          if fd = 1 then output_fd := Some fd;
          if fd = 2 then error_fd := Some fd;
          go r
      | `Heredoc slot :: r -> here := Some slot; go r
      | _ :: r -> go r
      | [] -> ()
    in
    go items;
    List.iter (fun (fd, source) ->
      if source = "-" then set_channel io fd closed_channel else
      Option.iter (fun src -> set_channel io fd (channel io src)) (int_of_string_opt source)) (List.rev !aliases);
    let target = function
      | Some (f, append) -> expand ~glob:false f >|= fun l -> Some (String.concat " " l, append)
      | None -> Lwt.return None
    in
    target !outfile >>= fun outfile ->
    target !errfile >>= fun errfile ->
    let ob = Buffer.create 256 and eb = Buffer.create 64 in
    let to_buf_o = outfile <> None and to_buf_e = errfile <> None || (!err_to_out && outfile <> None) in
    let o s = if to_buf_o then (Buffer.add_string ob s; Lwt.return_unit) else out.o s in
    let e s = if !err_to_out then o s else if to_buf_e then (Buffer.add_string eb s; Lwt.return_unit) else out.e s in
    let cmd_out = {
      o = (match !output_fd with Some fd -> write_fd io fd | None -> if !out_to_err then e else o);
      e = (match !error_fd with Some fd -> write_fd io fd | None -> e) } in
    (* `exec 0<file` changes subsequent commands' input; aliases such as
       `exec 9>&0` retain the original pipe/socket after stdin is replaced. *)
    (if persist then match !infile with
      | Some (`File f) -> expand ~glob:false f >|= fun words ->
          let data = lazy (read_path io (String.concat " " words) >|= function Ok s -> s | Error _ -> "") in
          let offset = ref 0 in
          set_channel io 0 { input = (fun n -> Lazy.force data >|= fun s ->
            let count = min n (max 0 (String.length s - !offset)) in
            let chunk = String.sub s !offset count in offset := !offset + count; chunk);
            output = closed_channel.output }
      | _ -> Lwt.return_unit else Lwt.return_unit) >>= fun () ->
    let stdin =
      match (!here, !infile, !infd) with
      | Some slot, _, _ -> fun () -> Lwt.return !slot
      | None, Some (`File f), _ -> fun () -> expand ~glob:false f >>= fun l -> (read_path io (String.concat " " l) >|= function Ok s -> s | Error _ -> "")
      | None, Some (`Str s), _ -> fun () -> expand ~glob:false s >|= fun l -> String.concat " " l ^ "\n"
      | None, None, Some fd ->
          fun () ->
            let b = Buffer.create 256 in
            (* read must stop at its delimiter, not wait for the peer to
               close a full-duplex status socket (Prime's shell gate). *)
            let rec slurp () = read_fd io fd (if line_delim = None then 65536 else 1) >>= fun s ->
              if s = "" then Lwt.return (Buffer.contents b) else
              (Buffer.add_string b s;
               if Option.fold ~none:false ~some:(fun c -> String.contains s c) line_delim then Lwt.return (Buffer.contents b) else slurp ()) in
            slurp ()
      | None, None, None -> stdin
    in
    let flush target buf =
      match target with
      | Some ("/dev/null", _) -> Lwt.return_unit
      | Some (f, append) -> write_path ~append io f (Buffer.contents buf)
      | None -> Lwt.return_unit
    in
    Lwt.finalize (fun () -> k ~stdin cmd_out >>= fun rc ->
      flush outfile ob >>= fun () -> flush errfile eb >|= fun () -> rc)
      (fun () -> if not persist then io.channels <- saved_channels; Lwt.return_unit)
  and exec_simple items ~stdin out =
    let words = List.filter_map (function `W w -> Some w | _ -> None) (let rec strip = function `Redir _ :: `W _ :: r -> strip r | x :: r -> x :: strip r | [] -> [] in strip items) in
    (* VAR=value prefixes *)
    let rec split_assigns acc = function
      | w :: r when is_assign w -> split_assigns (w :: acc) r
      | r -> (List.rev acc, r)
    in
    let assigns, cmd = split_assigns [] words in
    Lwt_list.iter_s
      (fun w ->
        let k = String.sub w 0 (String.index w '=') in
        expand ~glob:false (String.sub w (String.length k + 1) (String.length w - String.length k - 1)) >|= fun v ->
        io.env <- (k, String.concat " " v) :: List.remove_assoc k io.env)
      assigns
    >>= fun () ->
    Lwt_list.map_s (fun w -> expand w) cmd >|= List.concat >>= fun argv ->
    let line_delim = match argv with
      | "read" :: args ->
          let rec delimiter = function "-d" :: d :: _ -> if d = "" then '\000' else d.[0] | _ :: rest -> delimiter rest | [] -> '\n' in
          Some (delimiter args)
      | _ -> None in
    with_redirs ~persist:(argv = ["exec"]) ?line_delim items ~stdin out (fun ~stdin out ->
        match argv with
        | [] -> Lwt.return io.status
        | ("export" | "local" | "readonly" | "declare" | "typeset") :: r ->
            List.iter
              (fun a ->
                match String.index_opt a '=' with
                | Some i when i > 0 && a.[0] <> '-' -> let k = String.sub a 0 i in io.env <- (k, String.sub a (i + 1) (String.length a - i - 1)) :: List.remove_assoc k io.env
                | _ -> ())
              r;
            Lwt.return 0
        | "exec" :: [] -> Lwt.return 0
        | "exec" :: r -> command io r ~stdin out
        | name :: args when List.mem_assoc name io.funcs ->
            let saved = io.pos in
            io.pos <- args;
            Lwt.finalize (fun () -> run_cmd (List.assoc name io.funcs) ~stdin out) (fun () -> io.pos <- saved; Lwt.return_unit)
        | argv -> command io argv ~stdin out)
  in
  ignore fail_cmd;
  run_list script ~stdin out

let run io argv =
  let stdin () =
    let b = Buffer.create 256 in
    let rec go () = read_fd io 0 65536 >>= fun s -> if s = "" then Lwt.return (Buffer.contents b) else (Buffer.add_string b s; go ()) in
    go ()
  in
  Lwt.catch
    (fun () -> script_exit (fun () -> command io argv ~stdin { o = write_fd io 1; e = write_fd io 2 }))
    (fun e -> write_fd io 2 ("sh: internal error: " ^ Printexc.to_string e ^ "\n") >|= fun () -> 2)
