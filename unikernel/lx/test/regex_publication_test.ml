(* Independent complete facade expressions retained from the former renderer. *)
module Before=struct
(* Generated from checked native Regex schemas and regex_root_runtime.soma. *)
type syntax = Regex_parser.syntax =
| Bre
| Ere
| Rust
type t = Soma_algebraic_6399d5b806f2caf162e718b6dcdbdd4295d45aca62472cf6117b5e08f8987364.regex = { re : Re.re; groups : Uint63.t }
exception Bad = Soma_algebraic_6399d5b806f2caf162e718b6dcdbdd4295d45aca62472cf6117b5e08f8987364.Bad
let word_char = Regex_parser.word_char
let hexval = Regex_parser.hexval
let posix_class = Regex_root_runtime.posix_class_with Regex_parser.native_intrinsics
let parse_with = Regex_root_runtime.parse_with
let parse = parse_with Regex_parser.native_intrinsics
let api = Regex_root_runtime.root_api
let to_re_with = Regex_root_runtime.public_to_re
let to_re = to_re_with Regex_parser.native_intrinsics
let compile_with = Regex_root_runtime.public_compile_with
let compile = compile_with Regex_parser.native_intrinsics ~compile:Re.compile
let fixed_with = Regex_root_runtime.public_fixed_with
let fixed = fixed_with Regex_parser.native_intrinsics ~compile:Re.compile
let exec = Regex_root_runtime.public_exec_with
let matches = Regex_root_runtime.public_matches
let all = Regex_root_runtime.public_all
end
module A(X:module type of Before)=struct end
module B(X:module type of Regex)=struct end
module AB=A(Regex)
module BA=B(Before)
let require label ok=if not ok then failwith label
let collect()=Gc.full_major();Gc.full_major()
let measure f=collect();let start=Gc.allocated_bytes()in
 for _=1 to 1000 do ignore(Sys.opaque_identity(f()))done;Gc.allocated_bytes()-.start
let same label before after=
 for _=1 to 10 do ignore(before());ignore(after())done;
 let a=measure before and b=measure after in
 Printf.printf "%s %.0f/%.0f B\n%!"label a b;require label(a=b)
let ()=
 require "direct native function aliases"
  (Before.word_char==Regex.word_char&&Before.hexval==Regex.hexval&&Before.parse_with==Regex.parse_with&&Before.api==Regex.api&&Before.to_re_with==Regex.to_re_with&&Before.compile_with==Regex.compile_with&&Before.fixed_with==Regex.fixed_with&&Before.exec==Regex.exec&&Before.matches==Regex.matches&&Before.all==Regex.all);
 let text=Bytes.to_string(Bytes.make 4096 'e')in
 require "same Bad slot and payload"(try raise(Regex.Bad text)with Before.Bad borrowed->borrowed==text);
 same "posix_class"(fun()->Before.posix_class "digit")(fun()->Regex.posix_class "digit");
 same "parse"(fun()->Before.parse Before.Ere "a(b|c)")(fun()->Regex.parse Regex.Ere "a(b|c)");
 same "api"(fun()->Before.api Regex_parser.native_intrinsics Re.compile)(fun()->Regex.api Regex_parser.native_intrinsics Re.compile);
 same "to_re"(fun()->Before.to_re ~icase:true Before.Ere "ab")(fun()->Regex.to_re ~icase:true Regex.Ere "ab");
 same "compile"(fun()->Before.compile Before.Ere "a")(fun()->Regex.compile Regex.Ere "a");
 same "fixed"(fun()->Before.fixed ~icase:true "a")(fun()->Regex.fixed ~icase:true "a");
 let engine=Re.compile(Re.group(Re.str "a"))in
 let before:Before.t={re=engine;groups=1}and after:Regex.t={re=engine;groups=1}in
 same "exec"(fun()->Before.exec ~pos:1 before "zaaz")(fun()->Regex.exec ~pos:1 after "zaaz");
 same "matches"(fun()->Before.matches before "zaaz")(fun()->Regex.matches after "zaaz");
 same "all"(fun()->Before.all before "zaaz")(fun()->Regex.all after "zaaz");
 print_endline "PASS: complete old/new Regex API, native function and exception identity, exact public allocation."
