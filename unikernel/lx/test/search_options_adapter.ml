(* Generic option/table ABI bridges and native strict integer conversion. *)
module P = Search_options
let spec options = List.map (fun (names, argument) -> names, match argument with
  | P.Option_none -> Cmd.No | P.Option_required -> Cmd.Req | P.Option_optional -> Cmd.Opt) options
let intrinsics opts : P.option_intrinsics = {
  P.native_integer=int_of_string_opt;
  native_context=(fun key default->Cmd.int_value opts key ~default);
}
let syntax = function P.Match_bre -> Regex.Bre | P.Match_ere -> Regex.Ere | P.Match_rust -> Regex.Rust
