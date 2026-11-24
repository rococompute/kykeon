(* Pure native conversion/rendering/allocation intrinsics and unbounded iteration.
   All shell-specific parsing, padding, directives and escape rules are Soma. *)
module P=Shell_output
let intrinsics : float P.output_intrinsics={
 P.native_int=int_of_string_opt;native_strict_int=int_of_string;
 native_format_int=(fun kind value->match kind with P.Integer_decimal->string_of_int value
  |P.Integer_octal->Printf.sprintf "%o" value|P.Integer_hex->Printf.sprintf "%x" value|P.Integer_upper_hex->Printf.sprintf "%X" value);
 native_float=float_of_string_opt;native_float_of_word=float_of_int;native_float_zero=0.;
 native_nonnegative=(fun value->value>=0.);
 native_format_float=(fun kind precision value->match kind with
  |P.Floating_fixed->Printf.sprintf "%.*f" precision value
  |P.Floating_scientific->Printf.sprintf "%.*e" precision value
  |P.Floating_general->Printf.sprintf "%.*g" precision value);
 native_make=String.make;native_word=Fun.id;native_nat=Fun.id
}
let rec echo state=match P.echo_step state with
 |P.Echo_done(text,stopped)->text,stopped
 |P.Echo_more next->echo next
let echo_escapes text=echo(P.echo_start text)
let format_with intrinsics format args=
 let rec loop state=match P.printf_step intrinsics format state with
 |P.Printf_done(text,errors)->text,errors
 |P.Printf_more next->loop next
 |P.Printf_invalid message->invalid_arg message
 |P.Printf_echo(state,next)->let text,stopped=echo state in loop(next text stopped)
 in loop(P.printf_start format args)

let printf_format = format_with intrinsics
