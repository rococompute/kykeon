(* Pure OCaml conversion/rendering intrinsics plus unbounded resumption. *)
module P = Textutil_core
let native : P.text_intrinsics = {
  P.word = Fun.id; index = Fun.id; parse_int = int_of_string_opt;
  maximum_int = max_int; decimal = string_of_int;
  padded_decimal = (fun width value -> Printf.sprintf "%*d" width value);
  substring = String.sub;
}
let comparison a b = let c = compare a b in if c < 0 then P.Lt else if c > 0 then P.Gt else P.Eq
let parse_list text = match P.parse_list native text with P.Inl ranges -> Ok ranges | P.Inr error -> Error error
let rec skip_fields count text = match P.uniq_key_step count text with
  | P.Inl (count,text) -> skip_fields count text | P.Inr text -> text
let uniq_key ~icase ~skip_fields:fields ~skip_chars ~width text =
  P.uniq_key_finish native icase skip_chars width (skip_fields fields text)
