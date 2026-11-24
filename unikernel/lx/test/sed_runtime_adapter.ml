(* Remaining native primitive bindings and generated-module ABI conversions.
   Runtime storage, synchronous execution and promise scopes live in Source. *)
module R = Sed_runtime
module P = Sed_policy
let address = function
  | P.Line n -> R.Line n | P.Last -> R.Last | P.Re re -> R.Re re
  | P.Step (n, step) -> R.Step (n, step) | P.Zero -> R.Zero
let second_address = function P.A a -> R.A (address a) | P.Plus n -> R.Plus n | P.Mult n -> R.Mult n
let piece = function P.Lit s -> R.Lit s | P.Group n -> R.Group n | P.Case c -> R.Case c
let pieces xs = List.rev (List.rev_map piece xs)
let intrinsics : (Regex.t, Re.Group.t) R.substitution_intrinsics = {
  R.regex_exec = (fun position regex text -> Regex.exec ~pos:position regex text);
  group_offset = (fun groups -> Re.Group.offset groups 0);
  group_text = (fun groups number -> try Re.Group.get groups number with _ -> "");
  native_length = String.length; native_substring = String.sub;
  native_character = (fun text position -> String.make 1 text.[position]);
}
let parser_from (native : Regex.t P.parser_intrinsics) : Regex.t R.parser_intrinsics = {
  R.parse_native_integer = native.P.parse_native_integer;
  parse_native_regex = (fun ere icase source -> match native.parse_native_regex ere icase source with
    | P.Compiled regex -> R.Compiled regex | P.Compile_failed message -> R.Compile_failed message);
  parse_native_unescape = native.parse_native_unescape; parse_native_trim = native.parse_native_trim;
}
let parser_intrinsics = parser_from Sed_adapter.parser_intrinsics
let native_address = function
  | R.Line n -> P.Line n | R.Last -> P.Last | R.Re regex -> P.Re regex
  | R.Step (n, step) -> P.Step (n, step) | R.Zero -> P.Zero
let native_second_address = function R.A a -> P.A (native_address a) | R.Plus n -> P.Plus n | R.Mult n -> P.Mult n
let native_piece = function R.Lit s -> P.Lit s | R.Group n -> P.Group n | R.Case c -> P.Case c
let native_pieces xs = List.rev (List.rev_map native_piece xs)
let option_spec = List.rev (List.rev_map (fun (names, requirement) -> names, match requirement with
  | R.Option_none -> Cmd.No | R.Option_required -> Cmd.Req | R.Option_optional -> Cmd.Opt) R.option_spec)
let operations ctx : R.CommandIO.effects = {
  R.CommandIO.getopt = (fun args -> match Cmd.getopt option_spec args with Ok (opts, operands) -> R.Options_ok (opts, operands) | Error message -> R.Options_error message);
  read = Cmd.read_path ctx; write = Cmd.write_path ctx; out = ctx.Cmd.out; error = ctx.err;
}
