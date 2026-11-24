(* Native string/Buffer primitives, conversions and unbounded checked-policy drivers. *)
module P = Pinbox_json
let intrinsics : (float, Buffer.t) P.intrinsics = {
 P.native_hex = int_of_string_opt; native_float = float_of_string_opt;
 native_chr = Char.chr; native_code = Char.code; native_format_float = (Printf.sprintf "%.0f");
 native_length = String.length; native_get = String.get; native_sub = String.sub;
 native_buffer = Buffer.create;
 native_add = (fun output byte -> Buffer.add_char output byte; output);
 native_append = (fun output text -> Buffer.add_string output text; output);
 native_contents = Buffer.contents
}
let utf8 b c = List.iter (fun code -> Buffer.add_char b (Char.chr code)) (P.utf8_codes c)
let parse_with native s =
 let rec loop state = match P.step native state with
 | P.More next -> loop next | P.Done value -> Ok value | P.Bad position -> Error position
 in loop (P.start native s)
let parse_json = parse_with intrinsics
let quote_with native text =
 let rec loop state = match P.quote_step native state with
 | P.Quote_more next -> loop next | P.Quote_done text -> text
 in loop (P.quote_start native text)
let quote = quote_with intrinsics
let obj = P.obj quote
let text = P.text intrinsics
