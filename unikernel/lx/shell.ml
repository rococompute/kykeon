(* The dummy shell.  When the agent executes /bin/sh, /bin/bash, ls, cat ...
   the kernel runs this OCaml code in place of an ELF.  It scaffolds the
   interactions an agent has with a host: a small POSIX-ish `sh -c`
   interpreter (quotes, $VARS, && || ; |, redirections, heredocs), common
   file commands over the VFS, and Codex's `apply_patch` format.

   Commands it does not know go to [io.action], the asynchronous action
   hook.  By default that is [Stubs.run]: canned answers, recorded in
   /var/log/mirage/stubs.log (see stubs.ml).  A unikernel can install a hook
   that forwards them to a host instead (to run in a real sandbox, or ask a
   human); the agent's process simply stays "running" until the answer
   arrives. *)

open Lwt.Infix

type io = {
  read : int -> int -> string Lwt.t; (* fd, max bytes; "" at EOF *)
  write : int -> string -> unit Lwt.t;
  mutable cwd : string;
  mutable env : (string * string) list;
  action : cwd:string -> string list -> stdin:(unit -> string Lwt.t) -> (int * string * string) option Lwt.t;
      (* commands the shell lacks; stdin is read on demand *)
}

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
          List.iter (fun k -> io.env <- List.remove_assoc k io.env) (List.filter (fun a -> a.[0] <> '-') args);
          Lwt.return 0
      | "shopt" | "unalias" | "alias" | "trap" | "declare" | "typeset" | "local" | "readonly" | "hash" | "ulimit"
      | "umask" | "shift" | "return" | "wait" | "disown" | "setopt" | "unsetopt" | "compdef" ->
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
          | `Cmd c -> run_script io c ~stdin out
          | `Stdin -> stdin () >>= fun s -> run_script io s ~stdin:(fun () -> Lwt.return "") out
          | `Script p -> (read_path io p >>= function Ok s -> run_script io s ~stdin out | Error e -> fail (name ^ ": " ^ p ^ ": " ^ e ^ "\n") >|= fun _ -> 127))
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
                    (match fmt.[i + 1] with 'n' -> Buffer.add_char b '\n' | 't' -> Buffer.add_char b '\t' | '\\' -> Buffer.add_char b '\\' | c -> Buffer.add_char b '\\'; Buffer.add_char b c);
                    go (i + 2)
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
              | { kind = Builtin _; _ }, _ -> out.o (f ^ ": ELF 64-bit LSB executable, ARM aarch64 (mirage-agents builtin)\n")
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
  (* tokens *)
  let n = String.length src in
  let toks = ref [] and cur = Buffer.create 32 and have = ref false in
  let heredocs = ref [] in
  let last_rc = ref 0 in
  let push () = if !have then (toks := `W (Buffer.contents cur) :: !toks; Buffer.clear cur; have := false) in
  let var_at i =
    (* returns (value, next index) for $NAME / ${NAME} / $? *)
    if i + 1 < n && src.[i + 1] = '{' then
      match String.index_from_opt src i '}' with
      | Some j -> let k = String.sub src (i + 2) (j - i - 2) in ((try List.assoc k io.env with Not_found -> ""), j + 1)
      | None -> ("$", i + 1)
    else
      if i + 1 < n && src.[i + 1] = '?' then ("\001?", i + 2) (* filled in when the command runs *)
      else
      let j = ref (i + 1) in
      while !j < n && (match src.[!j] with 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' -> true | _ -> false) do incr j done;
      if !j = i + 1 then ("$", i + 1) else ((try List.assoc (String.sub src (i + 1) (!j - i - 1)) io.env with Not_found -> ""), !j)
  in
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
          else if src.[!i] = '$' then (let v, j = var_at !i in Buffer.add_string cur v; i := j)
          else (Buffer.add_char cur src.[!i]; incr i)
        done;
        incr i
    | '\\' when !i + 1 < n -> have := true; if src.[!i + 1] <> '\n' then Buffer.add_char cur src.[!i + 1]; i := !i + 2
    | '$' -> have := true; let v, j = var_at !i in Buffer.add_string cur v; i := j
    | '#' when not !have -> (match String.index_from_opt src !i '\n' with Some j -> i := j | None -> i := n)
    | ';' -> push (); toks := `Op ";" :: !toks; incr i
    | '&' when !i + 1 < n && src.[!i + 1] = '&' -> push (); toks := `Op "&&" :: !toks; i := !i + 2
    | '|' when !i + 1 < n && src.[!i + 1] = '|' -> push (); toks := `Op "||" :: !toks; i := !i + 2
    | '|' -> push (); toks := `Op "|" :: !toks; incr i
    | '&' when !i + 1 < n && src.[!i + 1] = '>' -> push (); toks := `Redir "&>" :: !toks; i := !i + 2
    | '&' -> push (); incr i (* background: run in the foreground *)
    | '<' when !i + 1 < n && src.[!i + 1] = '<' ->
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
    | '>' | '<' ->
        let fdpfx = if !have && (let s = Buffer.contents cur in s = "1" || s = "2") then (let s = Buffer.contents cur in Buffer.clear cur; have := false; s) else "" in
        push ();
        let op =
          if c = '>' && !i + 1 < n && src.[!i + 1] = '>' then (i := !i + 2; ">>")
          else if c = '>' && !i + 1 < n && src.[!i + 1] = '|' then (i := !i + 2; ">") (* >| ignores noclobber *)
          else if c = '>' && !i + 1 < n && src.[!i + 1] = '&' then (i := !i + 2; ">&")
          else (incr i; String.make 1 c)
        in
        toks := `Redir (fdpfx ^ op) :: !toks
    | '(' | ')' | '{' | '}' when not !have -> push (); incr i
    | c -> have := true; Buffer.add_char cur c; incr i)
  done;
  push ();
  let toks = List.rev !toks in
  (* simple commands with redirections *)
  let rec simple acc = function
    | (`W _ | `Redir _ | `Heredoc _) as t :: r -> simple (t :: acc) r
    | r -> (List.rev acc, r)
  in
  let exec_simple items ~stdin out =
    let words = ref [] and outfile = ref None and errfile = ref None and infile = ref None and err_to_out = ref false and here = ref None in
    let rec go = function
      | `W w :: r -> words := w :: !words; go r
      | `Redir (">" | "1>") :: `W f :: r -> outfile := Some (f, false); go r
      | `Redir (">>" | "1>>") :: `W f :: r -> outfile := Some (f, true); go r
      | `Redir "2>" :: `W f :: r -> errfile := Some (f, false); go r
      | `Redir "2>>" :: `W f :: r -> errfile := Some (f, true); go r
      | `Redir "2>&" :: `W "1" :: r -> err_to_out := true; go r
      | `Redir "&>" :: `W f :: r -> outfile := Some (f, false); err_to_out := true; go r
      | `Redir (">&" | "1>&") :: `W "2" :: r -> go r
      | `Redir "<" :: `W f :: r -> infile := Some f; go r
      | `Heredoc slot :: r -> here := Some slot; go r
      | _ :: r -> go r
      | [] -> ()
    in
    go items;
    let status = string_of_int !last_rc in
    let rec fill w = match Stubs.cut "\001?" w with Some (a, b) -> a ^ status ^ fill b | None -> w in
    let words = List.rev_map fill !words in
    (* VAR=value prefixes and export *)
    let rec assigns = function
      | w :: r when String.contains w '=' && w.[0] <> '=' && (match w.[0] with 'A' .. 'Z' | 'a' .. 'z' | '_' -> true | _ -> false) ->
          let k = String.sub w 0 (String.index w '=') in
          let v = String.sub w (String.length k + 1) (String.length w - String.length k - 1) in
          io.env <- (k, v) :: List.remove_assoc k io.env;
          assigns r
      | r -> r
    in
    let words = assigns words in
    let words = match words with "export" :: r -> ignore (assigns r); [] | "set" :: _ -> [] | "exec" :: r -> r | w -> w in
    let ob = Buffer.create 256 and eb = Buffer.create 64 in
    let to_buf_o = !outfile <> None and to_buf_e = !errfile <> None || (!err_to_out && !outfile <> None) in
    let cmd_out =
      {
        o = (fun s -> if to_buf_o then (Buffer.add_string ob s; Lwt.return_unit) else out.o s);
        e = (fun s -> if !err_to_out then (if to_buf_o then (Buffer.add_string ob s; Lwt.return_unit) else out.o s) else if to_buf_e then (Buffer.add_string eb s; Lwt.return_unit) else out.e s);
      }
    in
    let stdin =
      match (!here, !infile) with
      | Some slot, _ -> fun () -> Lwt.return !slot
      | None, Some f -> fun () -> (read_path io f >|= function Ok s -> s | Error _ -> "")
      | None, None -> stdin
    in
    command io words ~stdin cmd_out >>= fun rc ->
    let flush target buf =
      match target with
      | Some ("/dev/null", _) -> Lwt.return_unit
      | Some (f, append) -> write_path ~append io f (Buffer.contents buf)
      | None -> Lwt.return_unit
    in
    flush !outfile ob >>= fun () -> flush !errfile eb >|= fun () -> rc
  in
  let rec pipeline toks ~stdin out =
    let items, rest = simple [] toks in
    match rest with
    | `Op "|" :: r ->
        let b = Buffer.create 256 in
        exec_simple items ~stdin { out with o = (fun s -> Buffer.add_string b s; Lwt.return_unit) } >>= fun _ ->
        pipeline r ~stdin:(fun () -> Lwt.return (Buffer.contents b)) out
    | _ -> exec_simple items ~stdin out >|= fun rc -> (rc, rest)
  in
  let rec list toks last =
    match toks with
    | [] -> Lwt.return last
    | `Op ";" :: r -> list r last
    | _ ->
        pipeline toks ~stdin out >>= fun (rc, rest) ->
        last_rc := rc;
        let rec skip_while_op op = function
          | `Op o :: r when o = op -> (
              (* skip the next pipeline *)
              let _, r' = simple [] r in
              let rec drop_pipes = function `Op "|" :: r -> let _, r' = simple [] r in drop_pipes r' | r -> r in
              skip_while_op op (drop_pipes r'))
          | r -> r
        in
        (match rest with
        | `Op "&&" :: r when rc <> 0 -> list (skip_while_op "&&" (`Op "&&" :: r) |> fun r -> match r with `Op "||" :: r -> r | r -> r) rc
        | `Op "&&" :: r -> list r rc
        | `Op "||" :: r when rc = 0 -> list (skip_while_op "||" (`Op "||" :: r) |> fun r -> match r with `Op "&&" :: r -> r | r -> r) rc
        | `Op "||" :: r -> list r rc
        | r -> list r rc)
  in
  list toks 0

let run io argv =
  let stdin () =
    let b = Buffer.create 256 in
    let rec go () = io.read 0 65536 >>= fun s -> if s = "" then Lwt.return (Buffer.contents b) else (Buffer.add_string b s; go ()) in
    go ()
  in
  Lwt.catch
    (fun () -> command io argv ~stdin { o = io.write 1; e = io.write 2 })
    (fun e -> io.write 2 ("sh: internal error: " ^ Printexc.to_string e ^ "\n") >|= fun () -> 2)
