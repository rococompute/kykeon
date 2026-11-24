(* Native float conversion/comparison and strict array access. *)
module P = Textutil_sort
let native : float P.sort_intrinsics = {
  P.base = {
    P.word = Fun.id; index = Fun.id; parse_int = int_of_string_opt;
    maximum_int = max_int; decimal = string_of_int;
    padded_decimal = (fun width value -> Printf.sprintf "%*d" width value);
    substring = String.sub;
  };
  get_field = (fun fields pos -> (Array.of_list fields).(pos));
  slice_fields = (fun fields start count -> Array.to_list (Array.sub (Array.of_list fields) start count));
  parse_float = float_of_string_opt; float_word = float_of_int;
  float_zero = 0.; float_negative_infinity = neg_infinity;
  float_multiply = ( *. ); compare_float = compare; compare_string = compare;
}
type key = { f1 : int; c1 : int; f2 : int option; c2 : int; kopts : string }
let policy_key key = { P.field1=key.f1;character1=key.c1;field2=key.f2;character2=key.c2;key_options=key.kopts }
let parse_key text = Option.map (fun key -> {f1=key.P.field1;c1=key.character1;f2=key.field2;c2=key.character2;kopts=key.key_options}) (P.parse_key native.P.base text)
let fields ?tab text = Array.of_list (P.fields tab text)
let key_text ?tab key text = P.key_text native tab (policy_key key) text
let leading_number = P.leading_number native
let human = P.human native
let version_compare = P.version_compare compare
let compare_by = P.compare_by native
let compare_lines ~stable ~unique ~global ?tab keys = P.compare_lines native stable unique global tab (List.map policy_key keys)
let disorder ~unique compare_lines lines = P.disorder native.P.base compare_lines unique 1 lines
