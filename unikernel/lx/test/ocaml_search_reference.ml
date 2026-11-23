(* Frozen search.ml from 1c16d74, with observational primitive hooks only. *)
let primitive_enabled = ref (fun (_ : string) -> true)
let native_read_hook = ref (fun node -> Vfs.read_string node)
let native_path_hook = ref (fun ctx path -> Cmd.read_path ctx path)
let primitive_trace = ref []
let fault_after = ref None
let trace event = if !primitive_enabled event then (primitive_trace := event :: !primitive_trace;
  match !fault_after with Some 0 -> failwith "injected search primitive fault" | Some n -> fault_after := Some (n-1) | None -> ())
let int_of_string_opt source = trace ("integer:" ^ source); int_of_string_opt source
module Regex = struct
  include Regex
  let to_re ?(icase=false) syntax source =
    trace ("pattern:" ^ (match syntax with Bre->"bre"|Ere->"ere"|Rust->"rust") ^ ":" ^ source);
    to_re ~icase syntax source
end
module Re = struct
  include Re
  let str text = trace ("literal:" ^ text); str text
  let alt patterns = trace ("alternative:" ^ string_of_int(List.length patterns)); alt patterns
  let seq patterns = trace "sequence"; seq patterns
  let no_case pattern = trace "no_case"; no_case pattern
  let longest pattern = trace "longest"; longest pattern
  let compile pattern = trace "compile"; compile pattern
  let exec_opt ~pos regex text = trace (Printf.sprintf "exec:%d:%d" pos (String.length text)); exec_opt ~pos regex text
  let execp regex text = trace ("test:" ^ string_of_int(String.length text)); execp regex text
  module Group = struct
    include Re.Group
    let offset group number = trace ("offset:" ^ string_of_int number); offset group number
    let get group number = trace ("group:" ^ string_of_int number); get group number
  end
end
let string_of_int number = trace ("format:" ^ Stdlib.string_of_int number); Stdlib.string_of_int number
module Filename = struct
  include Filename
  let basename path = trace ("basename:" ^ path); basename path
end
module Glob = struct
  include Glob
  let matches ?(slash=false) ?(icase=false) pattern path =
    trace (Printf.sprintf "glob:%b:%b:%s:%s" slash icase pattern path); matches ~slash ~icase pattern path
end
module Vfs = struct
 include Vfs
 let resolve ?(follow=true) ?(depth=0) ~cwd path = trace ("vfs-resolve:" ^ cwd ^ ":" ^ path); resolve ~follow ~depth ~cwd path
 let lookup ?follow ~cwd path = trace ("vfs-lookup:" ^ cwd ^ ":" ^ path); lookup ?follow ~cwd path
 let read_string node = trace ("vfs-read:" ^ Stdlib.string_of_int node.ino); !native_read_hook node
end
module Cmd = struct
 include Cmd
 let read_path ctx path = trace ("vfs-path:" ^ path); !native_path_hook ctx path
 let int_value opts key ~default = trace ("context:" ^ key); int_value opts key ~default
end
(* grep and rg for the dummy shell, sharing one matcher and printer.

   grep follows GNU grep 3: BRE/ERE/fixed/-P patterns, -e/-f, -i -v -w -x,
   -c -l -L -o -q -s -m, -n -H -h -Z, -A/-B/-C/-NUM context with "--"
   separators, -r/-R with --include/--exclude/--exclude-dir, binary files,
   exit 0/1/2.

   rg follows ripgrep 14 writing to a pipe (how agents' tools run it): no
   heading and no line numbers unless -n/--heading/-p, filenames when
   searching more than one file; recursive by default, skipping hidden
   files, .ignore/.rgignore and (inside a git repository) .gitignore
   patterns, and binary files; -g globs, -t/-T types, --files, -r replace,
   --vimgrep/--column, -S smart case. *)

open Lwt.Infix
open Cmd

(* ---------- matching ---------- *)

type matcher = { test : string -> bool; groups : string -> Re.Group.t list }

let word_ok s (a, b) = (a = 0 || not (Regex.word_char s.[a - 1])) && (b = String.length s || not (Regex.word_char s.[b]))

(* non-empty matches as spans *)
let spans m s = List.filter_map (fun g -> let a, b = Re.Group.offset g 0 in if b > a then Some (a, b) else None) (m.groups s)

(* patterns: each may hold several, one per line *)
let build ~syntax ~fixed ~icase ~word ~line ~smart patterns =
  let patterns = List.concat_map (String.split_on_char '\n') patterns in
  let icase = icase || (smart && not (List.exists (fun p -> String.exists (function 'A' .. 'Z' -> true | _ -> false) p) patterns)) in
  let res =
    List.fold_left
      (fun acc p ->
        match acc with
        | Error _ -> acc
        | Ok l -> if fixed then Ok (Re.str p :: l) else (match Regex.to_re syntax p with Ok (r, _) -> Ok (r :: l) | Error e -> Error (p, e)))
      (Ok []) patterns
  in
  match res with
  | Error (p, e) -> Error (Printf.sprintf "%s: %s" p e)
  | Ok rs ->
      let r = Re.alt (List.rev rs) in
      let r = if line then Re.seq [ Re.bos; r; Re.eos ] else r in
      let r = if icase then Re.no_case r else r in
      let re = Re.compile (if syntax = Regex.Rust && not fixed then r else Re.longest r) in
      let all s =
        (* non-overlapping matches, the word test applied like GNU's -w *)
        let n = String.length s in
        let rec go pos acc =
          if pos > n then List.rev acc
          else
            match Re.exec_opt ~pos re s with
            | None -> List.rev acc
            | Some g ->
                let a, b = Re.Group.offset g 0 in
                if word && not (word_ok s (a, b)) then go (a + 1) acc
                else if b = a then go (a + 1) (g :: acc)
                else go b (g :: acc)
        in
        go 0 []
      in
      let test s = if word then all s <> [] else Re.execp re s in
      Ok { test; groups = all }

(* rg -r: $0 $1 ${1} are capture references, $$ a dollar *)
let expand_replacement tmpl g =
  let b = Buffer.create 16 and n = String.length tmpl in
  let group name = match int_of_string_opt name with Some k -> (try Re.Group.get g k with _ -> "") | None -> "" in
  let rec go i =
    if i < n then
      if tmpl.[i] = '$' && i + 1 < n then
        if tmpl.[i + 1] = '$' then (Buffer.add_char b '$'; go (i + 2))
        else if tmpl.[i + 1] = '{' then
          match String.index_from_opt tmpl i '}' with
          | Some e -> Buffer.add_string b (group (String.sub tmpl (i + 2) (e - i - 2))); go (e + 1)
          | None -> Buffer.add_char b '$'; go (i + 1)
        else
          let j = ref (i + 1) in
          while !j < n && Regex.word_char tmpl.[!j] do incr j done;
          if !j = i + 1 then (Buffer.add_char b '$'; go (i + 1)) else (Buffer.add_string b (group (String.sub tmpl (i + 1) (!j - i - 1))); go !j)
      else (Buffer.add_char b tmpl.[i]; go (i + 1))
  in
  go 0;
  Buffer.contents b

let replace_line m tmpl s =
  let b = Buffer.create (String.length s) in
  let last =
    List.fold_left
      (fun pos g -> let a, e = Re.Group.offset g 0 in if e = a then pos else (Buffer.add_string b (String.sub s pos (a - pos)); Buffer.add_string b (expand_replacement tmpl g); e))
      0 (m.groups s)
  in
  Buffer.add_string b (String.sub s last (String.length s - last));
  Buffer.contents b

(* ---------- output ---------- *)

type opts = {
  invert : bool;
  count : bool;
  count_zero : bool; (* -c prints files with no match (grep) *)
  count_matches : bool; (* rg --count-matches *)
  files_with : bool;
  files_without : bool;
  max_count : int option;
  only : bool;
  quiet : bool;
  mutable with_name : bool;
  line_number : bool;
  column : bool;
  vimgrep : bool;
  after : int;
  before : int;
  null : bool;
  heading : bool;
  replace : string option;
  passthru : bool;
  binary_text : bool; (* -a: search binary files as text *)
  binary_skip : bool; (* -I / rg's default: skip binary files *)
  binary_quiet : bool; (* rg: no "binary file matches" line *)
}

type state = {
  mutable selected : bool; (* any line selected anywhere: exit 0 *)
  mutable printed_group : bool; (* for "--" separators across files *)
  mutable first_file : bool; (* rg --heading blank lines *)
  mutable errors : bool;
}

let search_text ctx (o : opts) st m ~label text =
  let ls = Array.of_list (lines text) in
  let n = Array.length ls in
  let sep_name = if o.null then "\000" else ":" in
  let prefix ~sep i col =
    (if o.with_name && not o.heading then label ^ (if o.null then "\000" else sep) else "")
    ^ (if o.line_number then string_of_int (i + 1) ^ sep else "")
    ^ match col with Some c -> string_of_int (c + 1) ^ sep | None -> ""
  in
  let selected i = o.passthru || (m.test ls.(i) <> o.invert) in
  if o.quiet then begin
    let rec any i = i < n && (selected i || any (i + 1)) in
    if any 0 then st.selected <- true;
    Lwt.return_unit
  end
  else if o.files_with || o.files_without || o.count then begin
    let limit = Option.value o.max_count ~default:max_int in
    let rec cnt i k = if i >= n || k >= limit then k else cnt (i + 1) (if selected i then k + (if o.count_matches then max 1 (List.length (spans m ls.(i))) else 1) else k) in
    let k = cnt 0 0 in
    (* -L succeeds when it lists a file *)
    if (k > 0) <> o.files_without then st.selected <- true;
    if o.files_with then (if k > 0 then ctx.out (label ^ if o.null then "\000" else "\n") else Lwt.return_unit)
    else if o.files_without then (if k = 0 then ctx.out (label ^ if o.null then "\000" else "\n") else Lwt.return_unit)
    else if k = 0 && not o.count_zero then Lwt.return_unit
    else ctx.out ((if o.with_name then label ^ sep_name else "") ^ string_of_int k ^ "\n")
  end
  else begin
    let buf = Buffer.create 1024 in
    let emit s = Buffer.add_string buf s in
    let context = o.after > 0 || o.before > 0 in
    let last = ref (-1) and pending = ref 0 and k = ref 0 in
    let limit = Option.value o.max_count ~default:max_int in
    let any_in_file = ref false in
    let print_line ~sep i =
      if o.heading && not !any_in_file then begin
        if not st.first_file then emit "\n";
        st.first_file <- false;
        emit (label ^ "\n")
      end;
      any_in_file := true;
      let l = ls.(i) in
      let shown = match o.replace with Some r when sep = ":" && not o.invert -> replace_line m r l | _ -> l in
      if o.vimgrep && sep = ":" then List.iter (fun (a, _) -> emit (prefix ~sep i (Some a) ^ shown ^ "\n")) (spans m l)
      else if o.only && sep = ":" then
        List.iter
          (fun g ->
            let a, b = Re.Group.offset g 0 in
            if b > a then
              let s = match o.replace with Some r -> expand_replacement r g | None -> String.sub l a (b - a) in
              emit (prefix ~sep i (if o.column then Some a else None) ^ s ^ "\n"))
          (if o.invert then [] else m.groups l)
      else if o.only then ()
      else
        let col = if o.column && sep = ":" then (match spans m l with (a, _) :: _ -> Some a | [] -> Some 0) else None in
        emit (prefix ~sep i col ^ shown ^ "\n")
    in
    let rec go i =
      if i < n then begin
        if !k < limit && selected i then begin
          incr k;
          st.selected <- true;
          let from = max (!last + 1) (i - o.before) in
          if context && st.printed_group && (from > !last + 1 || !last < 0) then emit "--\n";
          for j = from to i - 1 do print_line ~sep:"-" j done;
          print_line ~sep:":" i;
          st.printed_group <- true;
          last := i;
          pending := o.after;
          go (i + 1)
        end
        else if !pending > 0 then begin
          print_line ~sep:"-" i;
          last := i;
          decr pending;
          go (i + 1)
        end
        else if !k >= limit then ()
        else go (i + 1)
      end
    in
    go 0;
    ctx.out (Buffer.contents buf)
  end

let search_file ctx o st m ~label ~explicit text =
  if is_binary text && not o.binary_text then begin
    if o.binary_skip && not explicit then Lwt.return_unit
    else if o.quiet || o.count || o.files_with || o.files_without then search_text ctx o st m ~label text
    else
      (* matches decide the status; the lines are not printed *)
      let before = st.selected in
      st.selected <- false;
      search_text ctx { o with quiet = true } st m ~label text >>= fun () ->
      let hit = st.selected in
      st.selected <- before || hit;
      if not hit then Lwt.return_unit
      else if o.binary_quiet then ctx.out (Printf.sprintf "%s: binary file matches (found \"\\0\" byte around offset %d)\n" label (String.index text '\000'))
      else ctx.err (Printf.sprintf "grep: %s: binary file matches\n" label)
  end
  else search_text ctx o st m ~label text

(* ---------- grep ---------- *)

let grep_spec =
  [ ([ "E"; "extended-regexp" ], No); ([ "F"; "fixed-strings" ], No); ([ "G"; "basic-regexp" ], No); ([ "P"; "perl-regexp" ], No);
    ([ "e"; "regexp" ], Req); ([ "f"; "file" ], Req); ([ "i"; "y"; "ignore-case" ], No); ([ "no-ignore-case" ], No);
    ([ "v"; "invert-match" ], No); ([ "w"; "word-regexp" ], No); ([ "x"; "line-regexp" ], No); ([ "c"; "count" ], No);
    ([ "color"; "colour" ], Opt); ([ "L"; "files-without-match" ], No); ([ "l"; "files-with-matches" ], No);
    ([ "m"; "max-count" ], Req); ([ "o"; "only-matching" ], No); ([ "q"; "quiet"; "silent" ], No); ([ "s"; "no-messages" ], No);
    ([ "b"; "byte-offset" ], No); ([ "H"; "with-filename" ], No); ([ "h"; "no-filename" ], No); ([ "label" ], Req);
    ([ "n"; "line-number" ], No); ([ "T"; "initial-tab" ], No); ([ "Z"; "null" ], No); ([ "z"; "null-data" ], No);
    ([ "A"; "after-context" ], Req); ([ "B"; "before-context" ], Req); ([ "C"; "context" ], Req); ([ "a"; "text" ], No);
    ([ "I" ], No); ([ "binary-files" ], Req); ([ "r"; "recursive" ], No); ([ "R"; "dereference-recursive" ], No);
    ([ "include" ], Req); ([ "exclude" ], Req); ([ "exclude-dir" ], Req); ([ "exclude-from" ], Req); ([ "U"; "binary" ], No);
    ([ "line-buffered" ], No); ([ "d"; "directories" ], Req); ([ "D"; "devices" ], Req); ([ "V"; "version" ], No); ([ "help" ], No) ]

let grep ctx args =
  match getopt ~numeric:"C" grep_spec args with
  | Error e -> ctx.err ("grep: " ^ e ^ "\nUsage: grep [OPTION]... PATTERNS [FILE]...\n") >|= fun () -> 2
  | Ok (opts, _) when has opts "V" -> ctx.out "grep (GNU grep) 3.11 (kykeon dummy shell)\n" >|= fun () -> 0
  | Ok (opts, _) when has opts "help" -> ctx.out "Usage: grep [OPTION]... PATTERNS [FILE]...\nSearch for PATTERNS in each FILE (kykeon dummy shell: see unikernel/lx/search.ml).\n" >|= fun () -> 0
  | Ok (opts, operands) -> (
      let syntax = List.fold_left (fun acc (k, _) -> match k with "E" -> `Ere | "F" -> `Fixed | "G" -> `Bre | "P" -> `Perl | _ -> acc) `Bre opts in
      (* -f FILE patterns *)
      Lwt_list.fold_left_s
        (fun acc f -> match acc with Error _ -> Lwt.return acc | Ok l -> (read_path ctx f >|= function Ok s -> Ok (l @ lines s) | Error e -> Error (f ^ ": " ^ e)))
        (Ok []) (values opts "f")
      >>= function
      | Error e -> usage ctx "grep" e 2
      | Ok from_files -> (
          let explicit = values opts "e" @ from_files in
          let patterns, files = if explicit <> [] || has opts "f" then (explicit, operands) else match operands with p :: r -> ([ p ], r) | [] -> ([], []) in
          if patterns = [] && not (has opts "f") then ctx.err "Usage: grep [OPTION]... PATTERNS [FILE]...\nTry 'grep --help' for more information.\n" >|= fun () -> 2
          else
            let icase = List.fold_left (fun acc (k, _) -> match k with "i" -> true | "no-ignore-case" -> false | _ -> acc) false opts in
            let fixed = syntax = `Fixed in
            let rsyntax = match syntax with `Ere -> Regex.Ere | `Perl -> Regex.Rust | _ -> Regex.Bre in
            match build ~syntax:rsyntax ~fixed ~icase ~word:(has opts "w") ~line:(has opts "x") ~smart:false patterns with
            | Error e -> usage ctx "grep" e 2
            | Ok m ->
                let ctxn = int_value opts "C" ~default:0 in
                let recursive = has opts "r" || has opts "R" in
                let follow = has opts "R" in
                let binary_mode = value opts "binary-files" in
                let o = {
                  invert = has opts "v"; count = has opts "c"; count_zero = true; count_matches = false;
                  files_with = has opts "l"; files_without = has opts "L"; max_count = Option.map (fun v -> Option.value (int_of_string_opt v) ~default:0) (value opts "m");
                  only = has opts "o"; quiet = has opts "q"; with_name = false; line_number = has opts "n"; column = false; vimgrep = false;
                  after = int_value opts "A" ~default:ctxn; before = int_value opts "B" ~default:ctxn; null = has opts "Z"; heading = false;
                  replace = None; passthru = false; binary_text = has opts "a" || binary_mode = Some "text";
                  binary_skip = has opts "I" || binary_mode = Some "without-match"; binary_quiet = false }
                in
                let st = { selected = false; printed_group = false; first_file = true; errors = false } in
                let msg s = st.errors <- true; if has opts "s" then Lwt.return_unit else ctx.err ("grep: " ^ s ^ "\n") in
                let includes = values opts "include" and excludes = values opts "exclude" and exclude_dirs = values opts "exclude-dir" in
                let file_ok name = (includes = [] || List.exists (fun g -> Glob.matches g name) includes) && not (List.exists (fun g -> Glob.matches g name) excludes) in
                let stdin_label = Option.value (value opts "label") ~default:"(standard input)" in
                let files = if files = [] then (if recursive then [ "" ] else [ "-" ]) else files in
                o.with_name <- (if has opts "H" then true else if has opts "h" then false else List.length files > 1);
                let name_given = has opts "H" || has opts "h" in
                let rec walk display (node : Vfs.node) top =
                  match node.kind with
                  | Dir _ ->
                      Lwt_list.iter_s
                        (fun (name, (child : Vfs.node)) ->
                          let d = join display name in
                          match child.kind with
                          | Dir _ -> if List.exists (fun g -> Glob.matches g name) exclude_dirs then Lwt.return_unit else walk d child false
                          | Symlink _ when not follow -> Lwt.return_unit
                          | Symlink _ -> (match Vfs.resolve ~cwd:ctx.cwd (if display = "" then name else d) with n, _ -> (match n.kind with Dir _ -> walk d n false | _ -> if file_ok name then file d n false else Lwt.return_unit) | exception Vfs.Err _ -> Lwt.return_unit)
                          | _ -> if file_ok name then file d child false else Lwt.return_unit)
                        (sorted_entries node)
                  | _ -> file display node top
                and file label (node : Vfs.node) explicit =
                  if o.quiet && st.selected then Lwt.return_unit
                  else match node.kind with
                    | File _ -> Vfs.read_string node >>= fun s -> search_file ctx o st m ~label ~explicit s
                    | Builtin b -> search_file ctx o st m ~label ~explicit (builtin_image b)
                    | Chr "null" -> Lwt.return_unit
                    | _ -> Lwt.return_unit
                in
                Lwt_list.iter_s
                  (fun f ->
                    if o.quiet && st.selected then Lwt.return_unit
                    else if f = "-" then ctx.stdin () >>= fun s -> search_file ctx o st m ~label:stdin_label ~explicit:true s
                    else
                      let path = if f = "" then "." else f in
                      match Vfs.resolve ~cwd:ctx.cwd path with
                      | exception Vfs.Err _ -> msg (f ^ ": No such file or directory")
                      | ({ kind = Dir _; _ } as n), _ ->
                          if recursive then begin
                            if not name_given then o.with_name <- true;
                            walk (if f = "" then "" else if f <> "/" && ends_with "/" f then String.sub f 0 (String.length f - 1) else f) n true
                          end
                          else msg (f ^ ": Is a directory")
                      | n, _ -> if recursive && List.length files = 1 && not name_given then o.with_name <- false; file f n true)
                  files
                >|= fun () ->
                if st.selected && (o.quiet || not st.errors) then 0 else if st.errors then 2 else if st.selected then 0 else 1))

(* ---------- rg ---------- *)

let rg_types =
  [ ("c", [ "*.c"; "*.h" ]); ("cpp", [ "*.cpp"; "*.cc"; "*.cxx"; "*.hpp"; "*.hh"; "*.hxx"; "*.h"; "*.inl" ]); ("cs", [ "*.cs" ]);
    ("css", [ "*.css"; "*.scss"; "*.sass"; "*.less" ]); ("docker", [ "Dockerfile"; "*.dockerfile"; "Dockerfile.*" ]); ("go", [ "*.go" ]);
    ("html", [ "*.html"; "*.htm"; "*.xhtml" ]); ("java", [ "*.java" ]); ("js", [ "*.js"; "*.jsx"; "*.mjs"; "*.cjs"; "*.vue" ]);
    ("json", [ "*.json"; "*.jsonl"; "*.json5" ]); ("kotlin", [ "*.kt"; "*.kts" ]); ("lua", [ "*.lua" ]);
    ("make", [ "Makefile"; "makefile"; "GNUmakefile"; "*.mk"; "*.mak" ]); ("markdown", [ "*.md"; "*.markdown"; "*.mdx"; "*.mkd" ]);
    ("md", [ "*.md"; "*.markdown"; "*.mdx"; "*.mkd" ]); ("ocaml", [ "*.ml"; "*.mli"; "*.mll"; "*.mly" ]); ("php", [ "*.php" ]);
    ("py", [ "*.py"; "*.pyi"; "*.pyw" ]); ("python", [ "*.py"; "*.pyi"; "*.pyw" ]); ("ruby", [ "*.rb"; "Gemfile"; "*.gemspec"; "Rakefile" ]);
    ("rust", [ "*.rs" ]); ("scala", [ "*.scala"; "*.sc" ]); ("sh", [ "*.sh"; "*.bash"; "*.zsh"; ".bashrc"; ".zshrc"; ".profile" ]);
    ("sql", [ "*.sql" ]); ("swift", [ "*.swift" ]); ("toml", [ "*.toml"; "Cargo.lock" ]); ("ts", [ "*.ts"; "*.tsx"; "*.cts"; "*.mts" ]);
    ("typescript", [ "*.ts"; "*.tsx"; "*.cts"; "*.mts" ]); ("txt", [ "*.txt" ]); ("xml", [ "*.xml"; "*.xsd"; "*.xsl"; "*.svg" ]);
    ("yaml", [ "*.yaml"; "*.yml" ]); ("zig", [ "*.zig" ]); ("dune", [ "dune"; "dune-project"; "dune-workspace" ]);
    ("elixir", [ "*.ex"; "*.exs" ]); ("haskell", [ "*.hs"; "*.lhs" ]); ("nix", [ "*.nix" ]); ("r", [ "*.R"; "*.r" ]); ("vim", [ "*.vim" ]);
    ("protobuf", [ "*.proto" ]); ("tf", [ "*.tf"; "*.tfvars" ]); ("csv", [ "*.csv" ]); ("svelte", [ "*.svelte" ]) ]

let rg_spec =
  [ ([ "e"; "regexp" ], Req); ([ "f"; "file" ], Req); ([ "i"; "ignore-case" ], No); ([ "s"; "case-sensitive" ], No); ([ "S"; "smart-case" ], No);
    ([ "F"; "fixed-strings" ], No); ([ "no-fixed-strings" ], No); ([ "w"; "word-regexp" ], No); ([ "x"; "line-regexp" ], No); ([ "v"; "invert-match" ], No);
    ([ "c"; "count" ], No); ([ "count-matches" ], No); ([ "l"; "files-with-matches" ], No); ([ "files-without-match" ], No);
    ([ "o"; "only-matching" ], No); ([ "q"; "quiet" ], No); ([ "m"; "max-count" ], Req); ([ "n"; "line-number" ], No); ([ "N"; "no-line-number" ], No);
    ([ "H"; "with-filename" ], No); ([ "I"; "no-filename" ], No); ([ "heading" ], No); ([ "no-heading" ], No); ([ "p"; "pretty" ], No);
    ([ "A"; "after-context" ], Req); ([ "B"; "before-context" ], Req); ([ "C"; "context" ], Req); ([ "g"; "glob" ], Req); ([ "iglob" ], Req);
    ([ "glob-case-insensitive" ], No); ([ "t"; "type" ], Req); ([ "T"; "type-not" ], Req); ([ "type-add" ], Req); ([ "type-list" ], No);
    ([ "hidden"; "." ], No); ([ "no-hidden" ], No); ([ "u"; "unrestricted" ], No); ([ "no-ignore" ], No); ([ "no-ignore-vcs" ], No);
    ([ "no-ignore-dot" ], No); ([ "no-require-git" ], No); ([ "ignore-file" ], Req); ([ "L"; "follow" ], No); ([ "d"; "max-depth"; "maxdepth" ], Req);
    ([ "files" ], No); ([ "0"; "null" ], No); ([ "r"; "replace" ], Req); ([ "vimgrep" ], No); ([ "column" ], No); ([ "no-column" ], No);
    ([ "passthru"; "passthrough" ], No); ([ "a"; "text" ], No); ([ "binary" ], No); ([ "z"; "search-zip" ], No); ([ "P"; "pcre2" ], No);
    ([ "U"; "multiline" ], No); ([ "multiline-dotall" ], No); ([ "json" ], No); ([ "color"; "colour" ], Req); ([ "colors" ], Req);
    ([ "j"; "threads" ], Req); ([ "sort" ], Req); ([ "sortr" ], Req); ([ "trim" ], No); ([ "max-columns"; "M" ], Req); ([ "max-columns-preview" ], No);
    ([ "max-filesize" ], Req); ([ "no-messages" ], No); ([ "no-config" ], No); ([ "stats" ], No); ([ "debug" ], No); ([ "line-buffered" ], No);
    ([ "block-buffered" ], No); ([ "crlf" ], No); ([ "E"; "encoding" ], Req); ([ "engine" ], Req); ([ "b"; "byte-offset" ], No);
    ([ "include-zero" ], No); ([ "one-file-system" ], No); ([ "path-separator" ], Req); ([ "no-unicode" ], No); ([ "V"; "version" ], No);
    ([ "h"; "help" ], No); ([ "no-ignore-parent" ], No); ([ "no-ignore-global" ], No); ([ "no-ignore-exclude" ], No); ([ "no-ignore-files" ], No) ]

(* gitignore-style rules: (pattern, negated, dir_only, anchored) relative to a base dir *)
type rule = { pat : string; neg : bool; dir_only : bool; anchored : bool; base : string }

let parse_ignore base text =
  List.filter_map
    (fun l ->
      let l = if ends_with "\r" l then String.sub l 0 (String.length l - 1) else l in
      let rec rstrip s = if ends_with " " s && not (ends_with "\\ " s) then rstrip (String.sub s 0 (String.length s - 1)) else s in
      let l = rstrip l in
      if l = "" || l.[0] = '#' then None
      else
        let neg, l = if l.[0] = '!' then (true, drop 1 l) else (false, if starts_with "\\!" l || starts_with "\\#" l then drop 1 l else l) in
        let dir_only, l = if ends_with "/" l then (true, String.sub l 0 (String.length l - 1)) else (false, l) in
        let anchored = String.contains l '/' in
        let l = if starts_with "/" l then drop 1 l else l in
        if l = "" then None else Some { pat = l; neg; dir_only; anchored; base })
    (String.split_on_char '\n' text)

(* the last matching rule decides: Some true = ignored, Some false = whitelisted *)
let ignore_verdict rules ~rel ~is_dir =
  List.fold_left
    (fun acc r ->
      if r.dir_only && not is_dir then acc
      else
        let rel_to_base = if r.base = "" then Some rel else if starts_with (r.base ^ "/") rel then Some (drop (String.length r.base + 1) rel) else None in
        match rel_to_base with
        | None -> acc
        | Some p ->
            let hit = if r.anchored then Glob.matches ~slash:true r.pat p || Glob.matches ~slash:true (r.pat ^ "/**") p else Glob.matches r.pat (Filename.basename p) in
            if hit then Some (not r.neg) else acc)
    None rules

let rg ctx args =
  match getopt rg_spec args with
  | Error e -> ctx.err ("rg: " ^ e ^ "\n") >|= fun () -> 2
  | Ok (opts, _) when has opts "V" -> ctx.out "ripgrep 14.1.1 (kykeon dummy shell)\n" >|= fun () -> 0
  | Ok (opts, _) when has opts "h" -> ctx.out "Usage: rg [OPTIONS] PATTERN [PATH ...]\n       rg [OPTIONS] --files [PATH ...]\n(kykeon dummy shell: see unikernel/lx/search.ml)\n" >|= fun () -> 0
  | Ok (opts, _) when has opts "U" || has opts "json" -> ctx.err ("rg: " ^ (if has opts "U" then "-U/--multiline" else "--json") ^ " is not supported by kykeon's dummy shell\n") >|= fun () -> 2
  | Ok (opts, operands) -> (
      let types = List.fold_left (fun acc spec -> match String.index_opt spec ':' with Some i -> let nm = String.sub spec 0 i and g = drop (i + 1) spec in (nm, g :: Option.value (List.assoc_opt nm acc) ~default:[]) :: List.remove_assoc nm acc | None -> acc) rg_types (values opts "type-add") in
      if has opts "type-list" then ctx.out (String.concat "" (List.map (fun (n, gs) -> n ^ ": " ^ String.concat ", " gs ^ "\n") (List.sort compare types))) >|= fun () -> 0
      else
        Lwt_list.fold_left_s
          (fun acc f -> match acc with Error _ -> Lwt.return acc | Ok l -> (read_path ctx f >|= function Ok s -> Ok (l @ lines s) | Error e -> Error (f ^ ": " ^ e)))
          (Ok []) (values opts "f")
        >>= function
        | Error e -> usage ctx "rg" e 2
        | Ok from_files -> (
            let list_files = has opts "files" in
            let explicit = values opts "e" @ from_files in
            let patterns, paths = if list_files || explicit <> [] || has opts "f" then (explicit, operands) else match operands with p :: r -> ([ p ], r) | [] -> ([], []) in
            if patterns = [] && not list_files && not (has opts "f") then ctx.err "rg: no pattern given (usage: rg [OPTIONS] PATTERN [PATH ...])\n" >|= fun () -> 2
            else
              let unknown = List.filter (fun t -> not (List.mem_assoc t types)) (values opts "t" @ values opts "T") in
              if unknown <> [] then usage ctx "rg" ("unrecognized file type: " ^ List.hd unknown) 2
              else
                let case = List.fold_left (fun acc (k, _) -> match k with "i" -> `I | "s" -> `S | "S" -> `Smart | _ -> acc) `S opts in
                let fixed = List.fold_left (fun acc (k, _) -> match k with "F" -> true | "no-fixed-strings" -> false | _ -> acc) false opts in
                match build ~syntax:Regex.Rust ~fixed ~icase:(case = `I) ~word:(has opts "w") ~line:(has opts "x") ~smart:(case = `Smart) patterns with
                | Error e -> usage ctx "rg" ("regex parse error: " ^ e) 2
                | Ok m ->
                    let u = List.length (List.filter (fun (k, _) -> k = "u") opts) in
                    let no_ignore = has opts "no-ignore" || u >= 1 in
                    let hidden = (has opts "hidden" || u >= 2) && not (has opts "no-hidden") in
                    let binary_text = has opts "a" || u >= 3 in
                    let ctxn = int_value opts "C" ~default:0 in
                    let pretty = has opts "p" in
                    let vimgrep = has opts "vimgrep" in
                    let o = {
                      invert = has opts "v"; count = has opts "c" || has opts "count-matches"; count_zero = has opts "include-zero";
                      count_matches = has opts "count-matches"; files_with = has opts "l"; files_without = has opts "files-without-match";
                      max_count = Option.map (fun v -> Option.value (int_of_string_opt v) ~default:0) (value opts "m");
                      only = has opts "o"; quiet = has opts "q"; with_name = false;
                      line_number = (has opts "n" || pretty || vimgrep || has opts "column") && not (has opts "N");
                      column = (has opts "column" || vimgrep) && not (has opts "no-column"); vimgrep;
                      after = int_value opts "A" ~default:ctxn; before = int_value opts "B" ~default:ctxn; null = has opts "0";
                      heading = (has opts "heading" || pretty) && not (has opts "no-heading") && not vimgrep;
                      replace = value opts "r"; passthru = has opts "passthru"; binary_text; binary_skip = not (has opts "binary"); binary_quiet = true }
                    in
                    let st = { selected = false; printed_group = false; first_file = true; errors = false } in
                    let msg s = st.errors <- true; if has opts "no-messages" then Lwt.return_unit else ctx.err ("rg: " ^ s ^ "\n") in
                    let gcase = has opts "glob-case-insensitive" in
                    let globs = List.map (fun g -> (g, gcase)) (values opts "g") @ List.map (fun g -> (g, true)) (values opts "iglob") in
                    let glob_rules = List.map (fun (g, ic) -> let neg = starts_with "!" g in ((if neg then drop 1 g else g), neg, ic)) globs in
                    let whitelist = List.exists (fun (_, neg, _) -> not neg) glob_rules in
                    let glob_hit (g, _, ic) rel = if String.contains g '/' then Glob.matches ~slash:true ~icase:ic (if starts_with "/" g then drop 1 g else g) rel || Glob.matches ~slash:true ~icase:ic (if starts_with "**/" g then g else "**/" ^ g) rel else Glob.matches ~icase:ic g (Filename.basename rel) in
                    let type_globs ts = List.concat_map (fun t -> Option.value (List.assoc_opt t types) ~default:[]) ts in
                    let want_types = type_globs (values opts "t") and not_types = type_globs (values opts "T") in
                    let file_ok rel =
                      let name = Filename.basename rel in
                      let by_glob =
                        (* the last matching glob wins; a whitelist excludes files no glob matches *)
                        match List.fold_left (fun acc ((_, neg, _) as r) -> if glob_hit r rel then Some (not neg) else acc) None glob_rules with
                        | Some v -> v
                        | None -> not whitelist
                      in
                      by_glob && (want_types = [] || List.exists (fun g -> Glob.matches g name) want_types) && not (List.exists (fun g -> Glob.matches g name) not_types)
                    in
                    let dir_ok rel = not (List.exists (fun ((_, neg, _) as r) -> neg && glob_hit r rel) glob_rules) in
                    let max_depth = Option.bind (value opts "d") int_of_string_opt in
                    let follow = has opts "L" in
                    let paths = if paths = [] then (if ctx.piped && not list_files then [ "-" ] else [ "" ]) else paths in
                    o.with_name <- (if has opts "H" || vimgrep then true else if has opts "I" then false else List.length paths > 1);
                    let name_given = has opts "H" || has opts "I" || vimgrep in
                    let emit_file display (node : Vfs.node) ~explicit =
                      if list_files then ctx.out (display ^ if o.null then "\000" else "\n")
                      else if o.quiet && st.selected then Lwt.return_unit
                      else match node.kind with File _ -> Vfs.read_string node >>= fun s -> search_file ctx o st m ~label:display ~explicit s | Builtin b -> search_file ctx o st m ~label:display ~explicit (builtin_image b) | _ -> Lwt.return_unit
                    in
                    (* is there a git repository at or above the search root? *)
                    let in_git abs_root =
                      let rec up p = Vfs.lookup ~cwd:"/" (join p ".git") <> None || (p <> "/" && up (Filename.dirname p)) in
                      has opts "no-require-git" || up abs_root
                    in
                    let read_rules (dir : Vfs.node) rel git =
                      if no_ignore then Lwt.return []
                      else
                        let names = (if has opts "no-ignore-dot" then [] else [ ".ignore"; ".rgignore" ]) @ (if git && not (has opts "no-ignore-vcs") then [ ".gitignore" ] else []) in
                        Lwt_list.map_s
                          (fun nm -> match dir.kind with Dir h -> (match Hashtbl.find_opt h nm with Some ({ kind = File _; _ } as f) -> Vfs.read_string f >|= parse_ignore rel | _ -> Lwt.return []) | _ -> Lwt.return [])
                          names
                        >|= List.concat
                    in
                    let extra_rules = Lwt_list.map_s (fun f -> read_path ctx f >|= function Ok s -> parse_ignore "" s | Error _ -> []) (values opts "ignore-file") >|= List.concat in
                    extra_rules >>= fun extra ->
                    let rec walk display rel (node : Vfs.node) depth rules git =
                      read_rules node rel git >>= fun mine ->
                      let rules = rules @ mine in
                      Lwt_list.iter_s
                        (fun (name, (child : Vfs.node)) ->
                          let d = join display name and r = join rel name in
                          let child = match child.kind with Symlink _ when follow -> (match Vfs.resolve ~cwd:ctx.cwd (if display = "" then name else d) with n, _ -> n | exception Vfs.Err _ -> child) | _ -> child in
                          let is_dir = match child.kind with Dir _ -> true | _ -> false in
                          let hidden_skip = (not hidden) && name.[0] = '.' in
                          let ignored = (not no_ignore) && ignore_verdict rules ~rel:r ~is_dir = Some true in
                          if hidden_skip || ignored || name = ".git" && not hidden then Lwt.return_unit
                          else match child.kind with
                            | Dir _ -> if (match max_depth with Some m -> depth + 1 >= m | None -> false) || not (dir_ok r) then Lwt.return_unit else walk d r child (depth + 1) rules git
                            | File _ -> if (match max_depth with Some m -> depth + 1 > m | None -> false) || not (file_ok r) then Lwt.return_unit else emit_file d child ~explicit:false
                            | _ -> Lwt.return_unit)
                        (sorted_entries node)
                    in
                    Lwt_list.iter_s
                      (fun p ->
                        if o.quiet && st.selected then Lwt.return_unit
                        else if p = "-" then ctx.stdin () >>= fun s -> search_file ctx o st m ~label:"<stdin>" ~explicit:true s
                        else
                          match Vfs.resolve ~cwd:ctx.cwd (if p = "" then "." else p) with
                          | exception Vfs.Err _ -> msg (p ^ ": No such file or directory (os error 2)")
                          | ({ kind = Dir _; _ } as n), abs_path ->
                              if not name_given then o.with_name <- true;
                              let display = if p = "" then "" else p in
                              if max_depth = Some 0 then Lwt.return_unit else walk display "" n 0 extra (in_git abs_path)
                          | n, _ -> emit_file p n ~explicit:true)
                      paths
                    >|= fun () -> if list_files then 0 else if st.errors && not st.selected then 2 else if st.selected then 0 else 1))

(* Lifted unchanged local pathname predicates from the frozen rg/grep bodies. *)
let rg_glob_rules gcase gs igs =
 let globs = List.map (fun g -> (g, gcase)) gs @ List.map (fun g -> (g, true)) igs in
 List.map (fun (g, ic) -> let neg = starts_with "!" g in ((if neg then drop 1 g else g), neg, ic)) globs
let rg_glob_hit (g, _, ic) rel = if String.contains g '/' then Glob.matches ~slash:true ~icase:ic (if starts_with "/" g then drop 1 g else g) rel || Glob.matches ~slash:true ~icase:ic (if starts_with "**/" g then g else "**/" ^ g) rel else Glob.matches ~icase:ic g (Filename.basename rel)
let rg_file_ok glob_rules want_types not_types rel =
 let name = Filename.basename rel in
 let whitelist = List.exists (fun (_, neg, _) -> not neg) glob_rules in
 let by_glob = match List.fold_left (fun acc ((_, neg, _) as r) -> if rg_glob_hit r rel then Some (not neg) else acc) None glob_rules with Some v -> v | None -> not whitelist in
 by_glob && (want_types = [] || List.exists (fun g -> Glob.matches g name) want_types) && not (List.exists (fun g -> Glob.matches g name) not_types)
let rg_dir_ok glob_rules rel = not (List.exists (fun ((_, neg, _) as r) -> neg && rg_glob_hit r rel) glob_rules)
let grep_file_ok includes excludes name = (includes = [] || List.exists (fun g -> Glob.matches g name) includes) && not (List.exists (fun g -> Glob.matches g name) excludes)

let grep_output_options opts =
let ctxn = int_value opts "C" ~default:0 in
                let _recursive = has opts "r" || has opts "R" in
                let _follow = has opts "R" in
                let binary_mode = value opts "binary-files" in
                let o = {
                  invert = has opts "v"; count = has opts "c"; count_zero = true; count_matches = false;
                  files_with = has opts "l"; files_without = has opts "L"; max_count = Option.map (fun v -> Option.value (int_of_string_opt v) ~default:0) (value opts "m");
                  only = has opts "o"; quiet = has opts "q"; with_name = false; line_number = has opts "n"; column = false; vimgrep = false;
                  after = int_value opts "A" ~default:ctxn; before = int_value opts "B" ~default:ctxn; null = has opts "Z"; heading = false;
                  replace = None; passthru = false; binary_text = has opts "a" || binary_mode = Some "text";
                  binary_skip = has opts "I" || binary_mode = Some "without-match"; binary_quiet = false }
                in
 o

let rg_output_options opts =
let u = List.length (List.filter (fun (k, _) -> k = "u") opts) in
                    let _no_ignore = has opts "no-ignore" || u >= 1 in
                    let _hidden = (has opts "hidden" || u >= 2) && not (has opts "no-hidden") in
                    let binary_text = has opts "a" || u >= 3 in
                    let ctxn = int_value opts "C" ~default:0 in
                    let pretty = has opts "p" in
                    let vimgrep = has opts "vimgrep" in
                    let o = {
                      invert = has opts "v"; count = has opts "c" || has opts "count-matches"; count_zero = has opts "include-zero";
                      count_matches = has opts "count-matches"; files_with = has opts "l"; files_without = has opts "files-without-match";
                      max_count = Option.map (fun v -> Option.value (int_of_string_opt v) ~default:0) (value opts "m");
                      only = has opts "o"; quiet = has opts "q"; with_name = false;
                      line_number = (has opts "n" || pretty || vimgrep || has opts "column") && not (has opts "N");
                      column = (has opts "column" || vimgrep) && not (has opts "no-column"); vimgrep;
                      after = int_value opts "A" ~default:ctxn; before = int_value opts "B" ~default:ctxn; null = has opts "0";
                      heading = (has opts "heading" || pretty) && not (has opts "no-heading") && not vimgrep;
                      replace = value opts "r"; passthru = has opts "passthru"; binary_text; binary_skip = not (has opts "binary"); binary_quiet = true }
                    in
 o

let grep_match_options opts =
 let syntax = List.fold_left (fun acc (k, _) -> match k with "E" -> `Ere | "F" -> `Fixed | "G" -> `Bre | "P" -> `Perl | _ -> acc) `Bre opts in
 let icase = List.fold_left (fun acc (k, _) -> match k with "i" -> true | "no-ignore-case" -> false | _ -> acc) false opts in
 (match syntax with `Ere->Regex.Ere|`Perl->Regex.Rust|_->Regex.Bre),syntax=`Fixed,icase,has opts "w",has opts "x",false
let rg_match_options opts =
 let case = List.fold_left (fun acc (k, _) -> match k with "i" -> `I | "s" -> `S | "S" -> `Smart | _ -> acc) `S opts in
 let fixed = List.fold_left (fun acc (k, _) -> match k with "F" -> true | "no-fixed-strings" -> false | _ -> acc) false opts in
 Regex.Rust,fixed,case=`I,has opts "w",has opts "x",case=`Smart

let added_types specifications = List.fold_left (fun acc spec -> match String.index_opt spec ':' with Some i -> let nm = String.sub spec 0 i and g = drop (i + 1) spec in (nm, g :: Option.value (List.assoc_opt nm acc) ~default:[]) :: List.remove_assoc nm acc | None -> acc) rg_types specifications
let type_globs types ts = List.concat_map (fun t -> Option.value (List.assoc_opt t types) ~default:[]) ts

(* Lifted original traversal decisions; callbacks expose their exact order. *)
let rg_child_policy first ignored dir_ok file_ok hidden no_ignore name kind depth max_depth =
 let hidden_skip = (not hidden) && first name = '.' in
 let ignored = (not no_ignore) && ignored () = Some true in
 if hidden_skip || ignored || name = ".git" && not hidden then `Skip
 else match kind with
 | `Dir -> if (match max_depth with Some m -> depth + 1 >= m | None -> false) || not (dir_ok ()) then `Skip else `Walk (depth + 1)
 | `File -> if (match max_depth with Some m -> depth + 1 > m | None -> false) || not (file_ok ()) then `Skip else `Emit
 | _ -> `Skip
let grep_child_policy excluded file_ok kind follow = match kind with
 | `Dir -> if excluded () then `Skip else `Directory
 | `Symlink -> if follow then `Resolve else `Skip
 | _ -> if file_ok () then `File else `Skip
