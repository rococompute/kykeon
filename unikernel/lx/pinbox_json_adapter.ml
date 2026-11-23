(* Native conversions and the unbounded driver for checked inbox JSON policy. *)
module P = Pinbox_json
let intrinsics : float P.intrinsics = {
 P.native_hex = int_of_string_opt; native_float = float_of_string_opt;
 native_chr = Char.chr; native_format_float = (Printf.sprintf "%.0f")
}
let utf8 b c = List.iter (fun code -> Buffer.add_char b (Char.chr code)) (P.utf8_codes c)
let parse_with native s =
 let rec loop state = match P.step native state with
 | P.More next -> loop next | P.Done value -> Ok value | P.Bad position -> Error position
 in loop (P.start s)
let parse_json = parse_with intrinsics
let quote = P.quote
let obj = P.obj
let text = P.text intrinsics
