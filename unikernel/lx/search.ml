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

type matcher = Search_match_adapter.matcher = { test : string -> bool; groups : string -> Re.Group.t list }
let word_ok = Search_match_adapter.word_ok
let spans = Search_match_adapter.spans
let build = Search_match_adapter.build
let expand_replacement = Search_match_adapter.expand_replacement
let replace_line = Search_match_adapter.replace_line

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

let configured (o : Search_options.configured_options) = {
  invert=o.q_invert;count=o.q_count;count_zero=o.q_count_zero;count_matches=o.q_count_matches;
  files_with=o.q_files_with;files_without=o.q_files_without;max_count=o.q_max_count;
  only=o.q_only;quiet=o.q_quiet;with_name=false;line_number=o.q_line_number;column=o.q_column;vimgrep=o.q_vimgrep;
  after=o.q_after;before=o.q_before;null=o.q_null;heading=o.q_heading;replace=o.q_replace;passthru=o.q_passthru;
  binary_text=o.q_binary_text;binary_skip=o.q_binary_skip;binary_quiet=o.q_binary_quiet
}

type state = {
  mutable selected : bool; (* any line selected anywhere: exit 0 *)
  mutable printed_group : bool; (* for "--" separators across files *)
  mutable first_file : bool; (* rg --heading blank lines *)
  mutable errors : bool;
}

let search_text_with ~offsets ~format ~spans ~expand ~replace ctx (o : opts) st m ~label text =
  let module P = Search_output in
  let ls = Array.of_list (lines text) in
  let native : Re.Group.t P.output_intrinsics = {
    P.output_test = m.test; output_groups = m.groups; output_spans = spans m;
    output_expand = expand; output_replace = replace m;
    output_offsets = offsets; output_substring = String.sub; output_format = format;
    output_word = Fun.id; output_line = Array.get ls; output_line_count = Array.length ls;
    output_with_name = (fun () -> o.with_name)
  } in
  let options : P.output_options = {
    P.o_invert=o.invert; o_count=o.count; o_count_zero=o.count_zero; o_count_matches=o.count_matches;
    o_files_with=o.files_with; o_files_without=o.files_without; o_max_count=o.max_count;
    o_only=o.only; o_quiet=o.quiet; o_line_number=o.line_number; o_column=o.column; o_vimgrep=o.vimgrep;
    o_after=o.after; o_before=o.before; o_null=o.null; o_heading=o.heading; o_replace=o.replace; o_passthru=o.passthru
  } in
  let get = function P.Selected -> st.selected | P.Printed_group -> st.printed_group | P.First_file -> st.first_file in
  let set field value = match field with P.Selected -> st.selected <- value | P.Printed_group -> st.printed_group <- value | P.First_file -> st.first_file <- value in
  Search_output_adapter.run ~out:ctx.out ~get ~set native options label
let search_text = search_text_with ~offsets:(fun group -> Re.Group.offset group 0) ~format:string_of_int ~spans ~expand:expand_replacement ~replace:replace_line

let search_file_with ~search_text ~format ~index ctx o st m ~label ~explicit text =
  let module P = Search_output in
  match P.select_binary_plan (is_binary text) o.binary_text o.binary_skip explicit o.quiet o.count o.files_with o.files_without with
  | P.Binary_skip -> Lwt.return_unit
  | P.Binary_search -> search_text ctx o st m ~label text
  | P.Binary_probe ->
      let before = st.selected in
      st.selected <- false;
      search_text ctx { o with quiet = true } st m ~label text >>= fun () ->
      let hit = st.selected in
      st.selected <- P.binary_selection before hit;
      match P.finish_binary (fun () -> index text) format hit o.binary_quiet label with
      | P.Binary_silent -> Lwt.return_unit
      | P.Binary_stdout text -> ctx.out text
      | P.Binary_stderr text -> ctx.err text
let search_file = search_file_with ~search_text ~format:string_of_int ~index:(fun text -> String.index text '\000')

(* ---------- grep ---------- *)

let grep_spec = Search_options_adapter.spec Search_options.grep_spec

let grep ctx args =
  match getopt ~numeric:"C" grep_spec args with
  | Error e -> ctx.err ("grep: " ^ e ^ "\nUsage: grep [OPTION]... PATTERNS [FILE]...\n") >|= fun () -> 2
  | Ok (opts, operands) -> (match Search_options.grep_initial opts with
    | Search_options.Reply_output text -> ctx.out text >|= fun () -> 0
    | Search_options.Reply_error text -> ctx.err text >|= fun () -> 2
    | Search_options.Reply_ready -> (
      (* -f FILE patterns *)
      Lwt_list.fold_left_s
        (fun acc f -> match acc with Error _ -> Lwt.return acc | Ok l -> (read_path ctx f >|= function Ok s -> Ok (l @ lines s) | Error e -> Error (f ^ ": " ^ e)))
        (Ok []) (values opts "f")
      >>= function
      | Error e -> usage ctx "grep" e 2
      | Ok from_files -> (
          let patterns, files = Search_options.choose_patterns false opts from_files operands in
          if Search_options.missing_patterns false opts patterns then ctx.err "Usage: grep [OPTION]... PATTERNS [FILE]...\nTry 'grep --help' for more information.\n" >|= fun () -> 2
          else
            let matching = Search_options.grep_matching opts in
            match build ~syntax:(Search_options_adapter.syntax matching.match_syntax) ~fixed:matching.match_fixed
              ~icase:matching.match_icase ~word:matching.match_word ~line:matching.match_line ~smart:matching.match_smart patterns with
            | Error e -> usage ctx "grep" e 2
            | Ok m ->
                let recursive = has opts "r" || has opts "R" in
                let follow = has opts "R" in
                let o = configured (Search_options.grep_output (Search_options_adapter.intrinsics opts) opts) in
                let st = { selected = false; printed_group = false; first_file = true; errors = false } in
                let msg s = st.errors <- true; if has opts "s" then Lwt.return_unit else ctx.err ("grep: " ^ s ^ "\n") in
                let includes = values opts "include" and excludes = values opts "exclude" and exclude_dirs = values opts "exclude-dir" in
                let file_ok = Search_select_adapter.grep_file_ok includes excludes in
                let stdin_label = Option.value (value opts "label") ~default:"(standard input)" in
                let files = Search_options.default_grep_files opts files in
                o.with_name <- Search_options.grep_with_name opts (List.length files);
                let name_given = has opts "H" || has opts "h" in
                let rec walk display (node : Vfs.node) top =
                  match node.kind with
                  | Dir _ ->
                      Lwt_list.iter_s
                        (fun (name, (child : Vfs.node)) ->
                          let d = join display name in
                          match child.kind with
                          | Dir _ -> if Search_select_adapter.grep_directory_excluded exclude_dirs name then Lwt.return_unit else walk d child false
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
                Search_options.grep_status st.selected o.quiet st.errors)))

(* ---------- rg ---------- *)

let rg_types = Search_options.rg_types
let rg_spec = Search_options_adapter.spec Search_options.rg_spec

(* gitignore-style rules: (pattern, negated, dir_only, anchored) relative to a base dir *)
type rule = Search_select.rule = { pat : string; neg : bool; dir_only : bool; anchored : bool; base : string }
let parse_ignore = Search_select.parse_ignore
let ignore_verdict = Search_select_adapter.ignore_verdict

let rg ctx args =
  match getopt rg_spec args with
  | Error e -> ctx.err ("rg: " ^ e ^ "\n") >|= fun () -> 2
  | Ok (opts, operands) -> (match Search_options.rg_initial opts with
    | Search_options.Reply_output text -> ctx.out text >|= fun () -> 0
    | Search_options.Reply_error text -> ctx.err text >|= fun () -> 2
    | Search_options.Reply_ready -> (
      let types = Search_options.added_types (values opts "type-add") in
      if has opts "type-list" then ctx.out (Search_options.listing_types (List.sort compare) types) >|= fun () -> 0
      else
        Lwt_list.fold_left_s
          (fun acc f -> match acc with Error _ -> Lwt.return acc | Ok l -> (read_path ctx f >|= function Ok s -> Ok (l @ lines s) | Error e -> Error (f ^ ": " ^ e)))
          (Ok []) (values opts "f")
        >>= function
        | Error e -> usage ctx "rg" e 2
        | Ok from_files -> (
            let list_files = has opts "files" in
            let patterns, paths = Search_options.choose_patterns list_files opts from_files operands in
            if Search_options.missing_patterns list_files opts patterns then ctx.err "rg: no pattern given (usage: rg [OPTIONS] PATTERN [PATH ...])\n" >|= fun () -> 2
            else
              match Search_options.unknown_type types (values opts "t" @ values opts "T") with
              | Some name -> usage ctx "rg" ("unrecognized file type: " ^ name) 2
              | None ->
                let matching = Search_options.rg_matching opts in
                match build ~syntax:(Search_options_adapter.syntax matching.match_syntax) ~fixed:matching.match_fixed
                  ~icase:matching.match_icase ~word:matching.match_word ~line:matching.match_line ~smart:matching.match_smart patterns with
                | Error e -> usage ctx "rg" ("regex parse error: " ^ e) 2
                | Ok m ->
                    let no_ignore = Search_options.rg_no_ignore opts in
                    let hidden = Search_options.rg_hidden opts in
                    let o = configured (Search_options.rg_output (Search_options_adapter.intrinsics opts) opts) in
                    let vimgrep = o.vimgrep in
                    let st = { selected = false; printed_group = false; first_file = true; errors = false } in
                    let msg s = st.errors <- true; if has opts "no-messages" then Lwt.return_unit else ctx.err ("rg: " ^ s ^ "\n") in
                    let gcase = has opts "glob-case-insensitive" in
                    let glob_rules = Search_select.glob_rules gcase (values opts "g") (values opts "iglob") in
                    let type_globs = Search_options.type_globs types in
                    let want_types = type_globs (values opts "t") and not_types = type_globs (values opts "T") in
                    let file_ok = Search_select_adapter.file_ok glob_rules want_types not_types in
                    let dir_ok = Search_select_adapter.dir_ok glob_rules in
                    let max_depth = Search_options.parsed_depth (Search_options_adapter.intrinsics opts) opts in
                    let follow = has opts "L" in
                    let paths = Search_options.default_rg_paths ctx.piped list_files paths in
                    o.with_name <- Search_options.rg_with_name opts (List.length paths);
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
                        let names = Search_options.ignore_names opts no_ignore git in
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
                    >|= fun () -> Search_options.rg_status list_files st.selected st.errors)))
