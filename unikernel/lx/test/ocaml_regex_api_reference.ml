(* Frozen public wrappers from 3da02e3; only offset mapping is additionally
   exposed over fake group handles for precise order/identity/resource probes. *)
(* Regular expressions for the dummy shell's grep, sed, rg, [[ =~ ]], find
   -regex: a parser for three syntaxes, compiled with ocaml-re (a lazy DFA,
   so no exponential backtracking).

   Bre   POSIX basic (grep, sed) with the GNU extensions: \( \) \{m,n\} \|
         \+ \? \w \W \s \S \b \B \< \> \` \'
   Ere   POSIX extended (grep -E, sed -E, [[ =~ ]]) with the same escapes
   Rust  the ripgrep syntax (also grep -P): ERE plus \d \D \A \z, lazy
         quantifiers ( *?  +?  ??  {m,n}? ), non-capturing and named groups,
         inline flags such as (?i), \xHH \x{H..}, and \d \w \s in classes

   Not supported: backreferences (\1 in a pattern) and lookaround; compile
   says so instead of matching the wrong thing.  POSIX syntaxes use
   leftmost-longest matching, Rust leftmost-first, like the real tools. *)

type syntax = Regex_parser.syntax = Bre | Ere | Rust

type t = { re : Re.re; groups : int }

exception Bad of string

let word_char = Regex_parser.word_char
let posix_class name = Regex_parser_adapter.posix_class_with Regex_parser_adapter.intrinsics ~fail:(fun message -> raise (Bad message)) name
let hexval = Regex_parser.hexval

let parse_with native syntax pat =
  Regex_parser_adapter.parse_with native syntax pat ~fail:(fun message -> raise (Bad message))
let parse = parse_with Regex_parser_adapter.intrinsics

(* Existing Re AST/compiled-engine API and exact native exception scopes. *)
let to_re_with native ?(icase = false) syntax pat =
  match parse_with native syntax pat with
  | r, groups -> Ok (Regex_parser.apply_icase native icase r, groups)
  | exception Bad message -> Error message
let to_re = to_re_with Regex_parser_adapter.intrinsics

let compile_with native ~compile ?(icase = false) syntax pat =
  match to_re_with native ~icase syntax pat with
  | Ok (r, groups) -> Ok { re = compile (Regex_parser.prepare_compile native syntax r); groups }
  | Error message -> Error message
let compile = compile_with Regex_parser_adapter.intrinsics ~compile:Re.compile

let fixed_with native ~compile ?(icase = false) text =
  { re = compile (Regex_parser.fixed_ast native icase text); groups = 0 }
let fixed = fixed_with Regex_parser_adapter.intrinsics ~compile:Re.compile

let exec ?(pos = 0) t s = Re.exec_opt ~pos t.re s

let matches t s = Re.execp t.re s

(* all non-overlapping matches as (start, end) *)
let all t s = List.map (fun g -> Re.Group.offset g 0) (Re.all t.re s)

let offsets offset values=List.map(fun group->offset group 0)values
