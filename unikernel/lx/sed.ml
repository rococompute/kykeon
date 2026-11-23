(* sed for the dummy shell, following GNU sed 4.9.

   Options: -n -e -f -E/-r -i[SUFFIX] -s -z, long forms.  Addresses: N, $,
   /re/ and \cREc (flags I M), first~step, ranges a,b a,+N a,~N 0,/re/, and
   negation with !.  Commands: { } s y d D p P n N q Q = l a i c h H g G x
   z : b t T r w F #.  s takes g p N i I m M w FILE, and its replacement
   takes & \1..\9 \n and GNU's \U \L \u \l \E.  Regexes are BRE (or ERE with
   -E) via Regex; backreferences inside a regex are not supported. *)

open Lwt.Infix
open Cmd

exception Sed_error of string

type 'r address = 'r Sed_policy.address = Line of int | Last | Re of 'r option (* None: the last regex used *) | Step of int * int | Zero

type addr = Regex.t address

type 'r second_address = 'r Sed_policy.second_address = A of 'r address | Plus of int | Mult of int

type addr2 = Regex.t second_address

type piece = Sed_policy.piece = Lit of string | Group of int | Case of char (* U L u l E *)

type cmd =
  | Block of instr list
  | Subst of { re : Regex.t option; repl : piece list; global : bool; nth : int; print : bool; wfile : string option }
  | Trans of string * string
  | Text of char * string (* a i c *)
  | Simple of char (* d D p P n N h H g G x z = l F *)
  | Quit of bool * int (* q (prints) / Q *)
  | Label of string
  | Branch of char * string (* b t T, "" = end of script *)
  | ReadFile of string
  | WriteFile of string

and instr = { a1 : addr option; a2 : addr2 option; neg : bool; cmd : cmd; mutable active : bool; mutable range_end : int }

(* ---------- parsing ---------- *)

let parse_with native ~ere script =
  let module P = Sed_policy in
  let rec instruction (P.Script_instruction (a1, a2, neg, parsed)) =
    let cmd = match parsed with
      | P.Script_block body -> Block (List.rev (List.rev_map instruction body))
      | P.Script_label name -> Label name
      | P.Script_execute command -> (match command with
        | P.Execute_substitute (re, repl, global, nth, print, wfile) -> Subst { re; repl; global; nth; print; wfile }
        | P.Execute_translate (a, b) -> Trans (a, b)
        | P.Execute_text (kind, text) -> Text (kind, text)
        | P.Execute_simple kind -> Simple kind
        | P.Execute_quit (print, status) -> Quit (print, status)
        | P.Execute_label -> Label ""
        | P.Execute_branch (kind, label) -> Branch (kind, label)
        | P.Execute_read file -> ReadFile file
        | P.Execute_write file -> WriteFile file)
    in { a1; a2; neg; cmd; active = false; range_end = 0 }
  in
  let fail position message = raise (Sed_error (Printf.sprintf "-e expression #1, char %d: %s" (min (String.length script) (position + 1)) message)) in
  let parsed = Sed_adapter.parse_with native ~ere script ~fail in
  List.rev (List.rev_map instruction parsed)
let parse = parse_with Sed_adapter.parser_intrinsics

(* ---------- running ---------- *)

(* the flattened program: blocks become jumps *)
type op = I of instr | Open of instr * int ref (* index after the matching close *) | Close

let flatten prog = Sed_adapter.flatten prog
  ~body:(fun ins -> match ins.cmd with Block body -> Some body | _ -> None)
  ~instruction:(fun ins -> I ins) ~opening:(fun ins target -> Open (ins, target)) ~closing:Close

type input = { lines : string array; last_missing_nl : bool }

let split_input ~sep s =
  let lines, last_missing_nl = Sed_policy.split_input sep s in
  { lines = Array.of_list lines; last_missing_nl }

let visual = Sed_policy.visual

let apply_case mode s =
  Sed_policy.apply_case (match mode with `U -> Sed_policy.Case_upper | `L -> Sed_policy.Case_lower | `N -> Sed_policy.Case_normal) s

let expand_repl repl g = Sed_adapter.expand_repl repl g
let substitute re repl ~global ~nth ps = Sed_adapter.substitute re repl ~global ~nth ps

type result = { output : string; status : int; writes : (string * string) list }

(* run the program over one input stream; [filename] for F *)
let execution_bindings substitute =
  let module R = Sed_runtime in
  let module A = Sed_runtime_adapter in
  { A.body = (fun ins -> match ins.cmd with Block body -> Some body | _ -> None);
    label = (fun ins -> match ins.cmd with Label name -> Some name | _ -> None);
    meta = (fun ins -> { R.meta_first = Option.map A.address ins.a1; meta_second = Option.map A.second_address ins.a2;
      meta_negated = ins.neg; meta_active = ins.active; meta_ending = ins.range_end });
    flags = (fun ins -> { R.flag_second = Option.is_some ins.a2; flag_active = ins.active; flag_negated = ins.neg });
    command = (fun ins -> match ins.cmd with
      | Block _ | Label _ -> R.Execute_label
      | Subst s -> R.Execute_substitute (s.re, A.pieces s.repl, s.global, s.nth, s.print, s.wfile)
      | Trans (a, b) -> R.Execute_translate (a, b)
      | Text (kind, text) -> R.Execute_text (kind, text)
      | Simple kind -> R.Execute_simple kind
      | Quit (print, status) -> R.Execute_quit (print, status)
      | Branch (kind, label) -> R.Execute_branch (kind, label)
      | ReadFile file -> R.Execute_read file
      | WriteFile file -> R.Execute_write file);
    active = (fun ins active -> ins.active <- active);
    ending = (fun ins ending -> ins.range_end <- ending);
    supplied = (fun ins regex ~global ~nth text -> match ins.cmd with
      | Subst s -> substitute regex s.repl ~global ~nth text | _ -> assert false) }

let execute_runtime ~supplied ~regex_matches ~substitute prog ~quiet ~sep ~read_file ~filename (inp : input) =
  let spec = { Sed_runtime.input_lines = inp.lines; input_missing_newline = inp.last_missing_nl;
    input_quiet = quiet; input_separator = sep; input_filename = filename; input_supplied_substitution = supplied } in
  let result = Sed_runtime_adapter.run (execution_bindings substitute) ~regex_matches ~read_file
    ~fail:(fun message -> raise (Sed_error message)) (Sed_runtime.begin_execution prog spec) in
  { output = result.Sed_runtime.result_output; status = result.result_status; writes = result.result_writes }
let execute_with = execute_runtime ~supplied:true
let execute = execute_runtime ~supplied:false ~regex_matches:Regex.matches ~substitute:Sed_adapter.substitute

(* ---------- the command ---------- *)

let spec =
  [ ([ "n"; "quiet"; "silent" ], No); ([ "e"; "expression" ], Req); ([ "f"; "file" ], Req); ([ "E"; "r"; "regexp-extended" ], No);
    ([ "i"; "in-place" ], Opt); ([ "s"; "separate" ], No); ([ "z"; "null-data" ], No); ([ "u"; "unbuffered" ], No); ([ "l"; "line-length" ], Req);
    ([ "posix" ], No); ([ "debug" ], No); ([ "sandbox" ], No); ([ "follow-symlinks" ], No); ([ "b"; "binary" ], No); ([ "help" ], No); ([ "version" ], No) ]

let run ctx args =
  match getopt spec args with
  | Error e -> ctx.err ("sed: " ^ e ^ "\nUsage: sed [OPTION]... {script-only-if-no-other-script} [input-file]...\n") >|= fun () -> 1
  | Ok (opts, _) when has opts "version" -> ctx.out "sed (GNU sed) 4.9 (kykeon dummy shell)\n" >|= fun () -> 0
  | Ok (opts, _) when has opts "help" -> ctx.out "Usage: sed [OPTION]... {script-only-if-no-other-script} [input-file]...\n(kykeon dummy shell: see unikernel/lx/sed.ml)\n" >|= fun () -> 0
  | Ok (opts, operands) -> (
      (* scripts from -e and -f in order, else the first operand *)
      Lwt_list.fold_left_s
        (fun acc (k, v) ->
          match (acc, k, v) with
          | Ok l, "e", Some s -> Lwt.return (Ok (s :: l))
          | Ok l, "f", Some f -> (read_path ctx f >|= function Ok s -> Ok ((if ends_with "\n" s then String.sub s 0 (String.length s - 1) else s) :: l) | Error e -> Error ("couldn't open file " ^ f ^ ": " ^ e))
          | _ -> Lwt.return acc)
        (Ok []) opts
      >>= function
      | Error e -> usage ctx "sed" e 1
      | Ok scripts -> (
          let scripts, files = if scripts <> [] then (List.rev scripts, operands) else match operands with s :: r -> ([ s ], r) | [] -> ([], []) in
          if scripts = [] then ctx.err "Usage: sed [OPTION]... {script-only-if-no-other-script} [input-file]...\n" >|= fun () -> 1
          else
            let script = String.concat "\n" scripts in
            let quiet = has opts "n" || starts_with "#n\n" script || script = "#n" in
            match parse ~ere:(has opts "E") script with
            | exception Sed_error m -> usage ctx "sed" m 1
            | prog -> (
                let sep = if has opts "z" then '\000' else '\n' in
                let in_place = has opts "i" in
                let suffix = value opts "i" in
                let files = if files = [] then [ "-" ] else files in
                let status = ref 0 in
                let read_file f = None in
                ignore read_file;
                (* r FILE contents are read up front *)
                let rec rfiles l = List.concat_map (fun ins -> match ins.cmd with ReadFile f -> [ f ] | Block b -> rfiles b | _ -> []) l in
                Lwt_list.map_s (fun f -> read_path ctx f >|= function Ok s -> (f, Some s) | Error _ -> (f, None)) (rfiles prog) >>= fun rcontents ->
                let read_file f = Option.join (List.assoc_opt f rcontents) in
                let flush_writes writes = Lwt_list.iter_s (fun (f, s) -> write_path ctx f s >|= ignore) writes in
                let run_on ~filename text =
                  match execute prog ~quiet ~sep ~read_file ~filename (split_input ~sep text) with
                  | exception Sed_error m -> Error m
                  | r -> Ok r
                in
                if in_place || has opts "s" then
                  Lwt_list.iter_s
                    (fun f ->
                      if !status = 1 then Lwt.return_unit
                      else
                        read_path ctx f >>= function
                        | Error e -> status := 2; ctx.err (Printf.sprintf "sed: can't read %s: %s\n" f e)
                        | Ok text -> (
                            match run_on ~filename:f text with
                            | Error m -> status := 1; ctx.err ("sed: " ^ m ^ "\n")
                            | Ok r ->
                                if r.status <> 0 then status := r.status;
                                flush_writes r.writes >>= fun () ->
                                if in_place then
                                  (match suffix with
                                  | Some sfx when sfx <> "" ->
                                      let backup = if String.contains sfx '*' then String.concat (Filename.basename f) (String.split_on_char '*' sfx) else f ^ sfx in
                                      let backup = if String.contains sfx '*' && not (String.contains sfx '/') then Filename.concat (Filename.dirname f) backup else backup in
                                      write_path ctx backup text >|= ignore
                                  | _ -> Lwt.return_unit)
                                  >>= fun () -> write_path ctx f r.output >|= ignore
                                else ctx.out r.output))
                    files
                  >|= fun () -> !status
                else
                  (* one stream over all inputs: line numbers and $ span files *)
                  Lwt_list.fold_left_s
                    (fun acc f -> read_path ctx f >>= function Ok s -> Lwt.return (acc ^ (if acc <> "" && not (ends_with (String.make 1 sep) acc) then String.make 1 sep else "") ^ s) | Error e -> status := 2; ctx.err (Printf.sprintf "sed: can't read %s: %s\n" f e) >|= fun () -> acc)
                    "" files
                  >>= fun text ->
                  match run_on ~filename:(match files with [ f ] -> f | _ -> "-") text with
                  | Error m -> ctx.err ("sed: " ^ m ^ "\n") >|= fun () -> 4
                  | Ok r -> flush_writes r.writes >>= fun () -> ctx.out r.output >|= fun () -> if r.status <> 0 then r.status else !status)))
