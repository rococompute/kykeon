(* Frozen search.ml at 1f31589; lexical primitive hooks and the marked
   typed matcher/output test boundary preserve the original control bodies. *)
exception Fault
let events=ref []
let failure=ref None
let ordinal=ref 0
let reset ?fault ()=events:=[];failure:=fault;ordinal:=0
let emit name values=events:=(name,values):: !events;let i= !ordinal in incr ordinal;if Some i= !failure then raise Fault
module Cmd=struct
 include Cmd
 let getopt ?numeric spec args=emit "getopt"[(match numeric with None->"none"|Some s->s);String.concat "|"args];getopt ?numeric spec args
 let sorted_entries node=emit "entries"[string_of_int node.Vfs.ino];sorted_entries node
 let builtin_image name=emit "builtin"[name];builtin_image name
end
module Search_options_adapter=struct
 include Search_options_adapter
 let intrinsics opts={Search_options.native_integer=(fun text->emit "integer"[text];int_of_string_opt text);
 native_context=(fun key default->emit "context"[key;string_of_int default];Cmd.int_value opts key ~default)}
end
module Filename=struct
 include Filename
 let dirname path=emit "dirname"[path];dirname path
 let basename path=emit "basename"[path];basename path
end
module Hashtbl=struct
 include Hashtbl
 let find_opt table name=emit "child"[name];find_opt table name
end
module Search_select_adapter=struct
 include Search_select_adapter
 let intrinsics:Search_select.selection_intrinsics={
  Search_select.native_glob=(fun slash icase pattern path->emit "glob"[string_of_bool slash;string_of_bool icase;pattern;path];Glob.matches ~slash ~icase pattern path);
  native_basename=Filename.basename}
 let ignore_verdict=ignore_verdict_with intrinsics
 let file_ok=file_ok_with intrinsics
 let dir_ok=dir_ok_with intrinsics
 let grep_file_ok=grep_file_ok_with intrinsics
 let grep_directory_excluded=grep_directory_excluded_with intrinsics
end
module Search_walk_adapter=struct
 include Search_walk_adapter
 let intrinsics ~ignored ~directory_ok ~file_ok ~directory_excluded={
  Search_walk.native_first=(fun name->emit "first"[name];name.[0]);native_ignored=ignored;
  native_directory_ok=directory_ok;native_file_ok=file_ok;native_directory_excluded=directory_excluded}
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
module W = Search_walk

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

(* BEGIN typed matcher/output test boundaries *)
let configured_unhooked=configured
let configured o=emit "options"[];configured_unhooked o
let build_unhooked=build
let build ~syntax ~fixed ~icase ~word ~line ~smart patterns=
 emit "build"[(match syntax with Regex.Bre->"bre"|Ere->"ere"|Rust->"rust");string_of_bool fixed;string_of_bool icase;string_of_bool word;string_of_bool line;string_of_bool smart;String.concat "|"patterns];
 build_unhooked ~syntax ~fixed ~icase ~word ~line ~smart patterns
let search_hook : (Cmd.ctx -> opts -> state -> matcher -> string -> bool -> string -> unit Lwt.t) option ref=ref None
let search_file_unhooked=search_file
let search_file ctx opts state matcher ~label ~explicit text=match !search_hook with
 |None->search_file_unhooked ctx opts state matcher ~label ~explicit text
 |Some run->run ctx opts state matcher label explicit text
(* END typed matcher/output test boundaries *)

let grep_spec = Search_options_adapter.spec Search_options.grep_spec

let grep_with (runtime : Search_walk_adapter.runtime) ctx args =
  match getopt ~numeric:"C" grep_spec args with
  | Error e -> ctx.err (Search_options.grep_getopt_error e) >|= fun () -> 2
  | Ok (opts, operands) -> (match Search_options.grep_initial opts with
    | Search_options.Reply_output text -> ctx.out text >|= fun () -> 0
    | Search_options.Reply_error text -> ctx.err text >|= fun () -> 2
    | Search_options.Reply_ready -> (
      (* -f FILE patterns *)
      Lwt_list.fold_left_s
        (fun acc f -> match acc with Error _ -> Lwt.return acc | Ok l -> (runtime.read_path ctx f >|= function Ok s -> Ok (lines s :: l) | Error e -> Error (Search_options.pattern_file_error f e)))
        (Ok []) (values opts "f")
      >>= function
      | Error e -> usage ctx "grep" e 2
      | Ok from_files -> (
          let from_files = Search_options.flatten_pattern_files from_files in
          let patterns, files = Search_options.choose_patterns false opts from_files operands in
          if Search_options.missing_patterns false opts patterns then ctx.err Search_options.grep_missing_pattern >|= fun () -> 2
          else
            let matching = Search_options.grep_matching opts in
            match build ~syntax:(Search_options_adapter.syntax matching.match_syntax) ~fixed:matching.match_fixed
              ~icase:matching.match_icase ~word:matching.match_word ~line:matching.match_line ~smart:matching.match_smart patterns with
            | Error e -> usage ctx "grep" e 2
            | Ok m ->
                let recursive = Search_options.grep_recursive opts in
                let follow = Search_options.grep_follow opts in
                let o = configured (Search_options.grep_output (Search_options_adapter.intrinsics opts) opts) in
                let st = { selected = false; printed_group = false; first_file = true; errors = false } in
                let msg s = st.errors <- true; match W.diagnostic (has opts "s") "grep" s with None -> Lwt.return_unit | Some text -> ctx.err text in
                let includes = values opts "include" and excludes = values opts "exclude" and exclude_dirs = values opts "exclude-dir" in
                let file_ok = Search_select_adapter.grep_file_ok includes excludes in
                let stdin_label = Search_options.grep_stdin_label opts in
                let files = Search_options.default_grep_files opts files in
                o.with_name <- Search_options.grep_with_name opts (List.length files);
                let name_given = Search_options.grep_name_given opts in
                let rec walk display (node : Vfs.node) top =
                  match node.kind with
                  | Dir _ ->
                      Lwt_list.iter_s
                        (fun (name, (child : Vfs.node)) ->
                          let d = join display name in
                          let native = Search_walk_adapter.intrinsics ~ignored:(fun () -> None) ~directory_ok:(fun () -> true)
                            ~file_ok:(fun () -> file_ok name) ~directory_excluded:(fun () -> Search_select_adapter.grep_directory_excluded exclude_dirs name) in
                          let execute = function
                            | W.Child_directory -> walk d child false
                            | W.Child_file -> file d child false
                            | _ -> Lwt.return_unit
                          in
                          match W.grep_child native (Search_walk_adapter.kind child) follow with
                          | W.Child_resolve ->
                              (match runtime.resolve ~cwd:ctx.cwd (W.symlink_path display name d) with
                              | n, _ -> (match W.grep_resolved_child native (Search_walk_adapter.kind n) with
                                | W.Child_directory -> walk d n false | W.Child_file -> file d n false | _ -> Lwt.return_unit)
                              | exception Vfs.Err _ -> Lwt.return_unit)
                          | plan -> execute plan)
                        (sorted_entries node)
                  | _ -> file display node top
                and file label (node : Vfs.node) explicit =
                  match W.file_start false o.null o.quiet st.selected label with
                  | W.File_skip -> Lwt.return_unit
                  | _ -> (match W.file_kind (Search_walk_adapter.kind node) with
                    | W.File_read -> runtime.read_string node >>= fun s -> search_file ctx o st m ~label ~explicit s
                    | W.File_builtin b -> search_file ctx o st m ~label ~explicit (builtin_image b)
                    | _ -> Lwt.return_unit)
                in
                Lwt_list.iter_s
                  (fun f ->
                    match W.operand_start o.quiet st.selected f with
                    | W.Operand_skip -> Lwt.return_unit
                    | W.Operand_stdin -> ctx.stdin () >>= fun s -> search_file ctx o st m ~label:stdin_label ~explicit:true s
                    | W.Operand_resolve path ->
                      match runtime.resolve ~cwd:ctx.cwd path with
                      | exception Vfs.Err _ -> msg (W.missing_path false f)
                      | ({ kind = Dir _; _ } as n), _ -> (match W.grep_directory recursive name_given f with
                          | Some plan -> Option.iter (fun value -> o.with_name <- value) plan.directory_with_name;
                            walk plan.directory_display n true
                          | None -> msg (W.rejected_directory f))
                      | n, _ -> Option.iter (fun value -> o.with_name <- value) (W.grep_regular_name recursive (List.length files) name_given); file f n true)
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

let rg_with (runtime : Search_walk_adapter.runtime) ctx args =
  match getopt rg_spec args with
  | Error e -> ctx.err (Search_options.rg_getopt_error e) >|= fun () -> 2
  | Ok (opts, operands) -> (match Search_options.rg_initial opts with
    | Search_options.Reply_output text -> ctx.out text >|= fun () -> 0
    | Search_options.Reply_error text -> ctx.err text >|= fun () -> 2
    | Search_options.Reply_ready -> (
      let types = Search_options.added_types (values opts "type-add") in
      if has opts "type-list" then ctx.out (Search_options.listing_types (List.sort compare) types) >|= fun () -> 0
      else
        Lwt_list.fold_left_s
          (fun acc f -> match acc with Error _ -> Lwt.return acc | Ok l -> (runtime.read_path ctx f >|= function Ok s -> Ok (lines s :: l) | Error e -> Error (Search_options.pattern_file_error f e)))
          (Ok []) (values opts "f")
        >>= function
        | Error e -> usage ctx "rg" e 2
        | Ok from_files -> (
          let from_files = Search_options.flatten_pattern_files from_files in
            let list_files = has opts "files" in
            let patterns, paths = Search_options.choose_patterns list_files opts from_files operands in
            if Search_options.missing_patterns list_files opts patterns then ctx.err Search_options.rg_missing_pattern >|= fun () -> 2
            else
              match Search_options.unknown_type types (values opts "t" @ values opts "T") with
              | Some name -> usage ctx "rg" (Search_options.rg_unknown_type name) 2
              | None ->
                let matching = Search_options.rg_matching opts in
                match build ~syntax:(Search_options_adapter.syntax matching.match_syntax) ~fixed:matching.match_fixed
                  ~icase:matching.match_icase ~word:matching.match_word ~line:matching.match_line ~smart:matching.match_smart patterns with
                | Error e -> usage ctx "rg" (Search_options.rg_regex_error e) 2
                | Ok m ->
                    let no_ignore = Search_options.rg_no_ignore opts in
                    let hidden = Search_options.rg_hidden opts in
                    let o = configured (Search_options.rg_output (Search_options_adapter.intrinsics opts) opts) in
                    let st = { selected = false; printed_group = false; first_file = true; errors = false } in
                    let msg s = st.errors <- true; match W.diagnostic (has opts "no-messages") "rg" s with None -> Lwt.return_unit | Some text -> ctx.err text in
                    let gcase = has opts "glob-case-insensitive" in
                    let glob_rules = Search_select.glob_rules gcase (values opts "g") (values opts "iglob") in
                    let type_globs = Search_options.type_globs types in
                    let want_types = type_globs (values opts "t") and not_types = type_globs (values opts "T") in
                    let file_ok = Search_select_adapter.file_ok glob_rules want_types not_types in
                    let dir_ok = Search_select_adapter.dir_ok glob_rules in
                    let max_depth = Search_options.parsed_depth (Search_options_adapter.intrinsics opts) opts in
                    let follow = Search_options.rg_follow opts in
                    let paths = Search_options.default_rg_paths ctx.piped list_files paths in
                    o.with_name <- Search_options.rg_with_name opts (List.length paths);
                    let name_given = Search_options.rg_name_given opts in
                    let emit_file display (node : Vfs.node) ~explicit =
                      match W.file_start list_files o.null o.quiet st.selected display with
                      | W.File_listing text -> ctx.out text
                      | W.File_skip -> Lwt.return_unit
                      | _ -> (match W.file_kind (Search_walk_adapter.kind node) with
                        | W.File_read -> runtime.read_string node >>= fun s -> search_file ctx o st m ~label:display ~explicit s
                        | W.File_builtin b -> search_file ctx o st m ~label:display ~explicit (builtin_image b)
                        | _ -> Lwt.return_unit)
                    in
                    (* is there a git repository at or above the search root? *)
                    let in_git abs_root =
                      let rec up p =
                        let found = runtime.lookup ~cwd:"/" (join p ".git") <> None in
                        match W.git_after p found with W.Git_found present -> present
                          | W.Git_parent -> up (Filename.dirname p) | W.Git_lookup -> assert false
                      in match W.git_start (has opts "no-require-git") with
                        | W.Git_found present -> present | W.Git_lookup -> up abs_root | W.Git_parent -> assert false
                    in
                    let read_rules (dir : Vfs.node) rel git =
                      if no_ignore then Lwt.return []
                      else
                        let names = Search_options.ignore_names opts no_ignore git in
                        Lwt_list.map_s
                          (fun nm -> match dir.kind with Dir h -> (match Hashtbl.find_opt h nm with Some ({ kind = File _; _ } as f) -> runtime.read_string f >|= parse_ignore rel | _ -> Lwt.return []) | _ -> Lwt.return [])
                          names
                        >|= List.concat
                    in
                    let extra_rules = Lwt_list.map_s (fun f -> runtime.read_path ctx f >|= function Ok s -> parse_ignore "" s | Error _ -> []) (values opts "ignore-file") >|= List.concat in
                    extra_rules >>= fun extra ->
                    let rec walk display rel (node : Vfs.node) depth rules git =
                      read_rules node rel git >>= fun mine ->
                      let rules = rules @ mine in
                      Lwt_list.iter_s
                        (fun (name, (child : Vfs.node)) ->
                          let d = join display name and r = join rel name in
                          let child = if W.follow_child (Search_walk_adapter.kind child) follow then
                            (match runtime.resolve ~cwd:ctx.cwd (W.symlink_path display name d) with n, _ -> n | exception Vfs.Err _ -> child) else child in
                          let is_dir = match child.kind with Dir _ -> true | _ -> false in
                          let native = Search_walk_adapter.intrinsics
                            ~ignored:(fun () -> ignore_verdict rules ~rel:r ~is_dir)
                            ~directory_ok:(fun () -> dir_ok r) ~file_ok:(fun () -> file_ok r)
                            ~directory_excluded:(fun () -> false) in
                          match W.rg_child_start native hidden no_ignore name with
                          | W.Child_skip -> Lwt.return_unit
                          | _ -> (match W.rg_child_kind native (Search_walk_adapter.kind child) depth max_depth with
                            | W.Child_walk next -> walk d r child next rules git
                            | W.Child_emit -> emit_file d child ~explicit:false
                            | _ -> Lwt.return_unit))
                        (sorted_entries node)
                    in
                    Lwt_list.iter_s
                      (fun p ->
                        match W.operand_start o.quiet st.selected p with
                        | W.Operand_skip -> Lwt.return_unit
                        | W.Operand_stdin -> ctx.stdin () >>= fun s -> search_file ctx o st m ~label:Search_options.rg_stdin_label ~explicit:true s
                        | W.Operand_resolve path ->
                          match runtime.resolve ~cwd:ctx.cwd path with
                          | exception Vfs.Err _ -> msg (W.missing_path true p)
                          | ({ kind = Dir _; _ } as n), abs_path ->
                              let plan = W.rg_directory max_depth name_given p in
                              Option.iter (fun value -> o.with_name <- value) plan.directory_with_name;
                              if plan.directory_walk then walk plan.directory_display "" n 0 extra (in_git abs_path) else Lwt.return_unit
                          | n, _ -> emit_file p n ~explicit:true)
                      paths
                    >|= fun () -> Search_options.rg_status list_files st.selected st.errors)))

let grep = grep_with Search_walk_adapter.runtime
let rg = rg_with Search_walk_adapter.runtime
