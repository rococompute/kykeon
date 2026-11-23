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

let execution_bindings substitute =
  let module R = Sed_runtime in
  let module A = Sed_runtime_adapter in
  { R.RuntimeBindings.make = (fun header content ->
      let cmd = match content with
      | R.Native_block body -> Block body
      | R.Native_label name -> Label name
      | R.Native_execute command -> (match command with
        | R.Execute_substitute (re, repl, global, nth, print, wfile) -> Subst {re;repl=A.native_pieces repl;global;nth;print;wfile}
        | R.Execute_translate (a,b) -> Trans (a,b) | R.Execute_text (kind,text) -> Text (kind,text)
        | R.Execute_simple kind -> Simple kind | R.Execute_quit (print,status) -> Quit (print,status)
        | R.Execute_label -> Label "" | R.Execute_branch (kind,label) -> Branch (kind,label)
        | R.Execute_read file -> ReadFile file | R.Execute_write file -> WriteFile file) in
      {a1=Option.map A.native_address header.R.header_first; a2=Option.map A.native_second_address header.header_second;
       neg=header.header_negated;cmd;active=false;range_end=0});
    readfile = (fun ins -> match ins.cmd with ReadFile file -> Some file | _ -> None);
    body = (fun ins -> match ins.cmd with Block body -> Some body | _ -> None);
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
    supplied = (fun ins regex global nth text -> match ins.cmd with
      | Subst s -> substitute regex s.repl ~global ~nth text | _ -> assert false) }

(* ---------- parsing ---------- *)

let parse_with native ~ere script =
  Sed_runtime.run_native Sed_runtime_adapter.intrinsics (Sed_runtime_adapter.parser_from native)
    (execution_bindings (fun _ _ ~global:_ ~nth:_ _ -> assert false)) Regex.matches
    (fun _ -> assert false) (fun message -> raise (Sed_error message))
    (Sed_runtime.begin_parse ere script (fun instructions -> Sed_runtime.Runtime_done instructions))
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
let execute_runtime ~supplied ~(regex_matches:Regex.t->string->bool) ~substitute (prog:instr list) ~quiet ~sep ~(read_file:string->string option) ~filename (inp : input) =
  let spec = { Sed_runtime.input_lines = inp.lines; input_missing_newline = inp.last_missing_nl;
    input_quiet = quiet; input_separator = sep; input_filename = filename; input_supplied_substitution = supplied; input_preloaded = None } in
  let result = Sed_runtime.run_native Sed_runtime_adapter.intrinsics Sed_runtime_adapter.parser_intrinsics
    (execution_bindings substitute) regex_matches read_file (fun message -> raise (Sed_error message)) (Sed_runtime.begin_execution prog spec) in
  { output = result.Sed_runtime.result_output; status = result.Sed_runtime.result_status; writes = result.Sed_runtime.result_writes }
let execute_with = execute_runtime ~supplied:true
let execute = execute_runtime ~supplied:false ~regex_matches:Regex.matches ~substitute:Sed_adapter.substitute

let spec = Sed_runtime_adapter.option_spec
let run_with operations args = Sed_runtime.run_command_native Sed_runtime_adapter.intrinsics Sed_runtime_adapter.parser_intrinsics
  (execution_bindings Sed_adapter.substitute) Regex.matches (fun message -> raise (Sed_error message))
  (function Sed_error message -> Some message | _ -> None) operations (Sed_runtime.begin_command args)
let run ctx args = run_with (Sed_runtime_adapter.operations ctx) args
