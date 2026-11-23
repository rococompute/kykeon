(* Float conversion/arithmetic, trusted printf, and allocation intrinsics. *)
module P=Textutil_seq
let render_user format value =
  try Printf.sprintf(Scanf.format_from_string format "%f")value with _->Printf.sprintf "%g"value
let render_fixed digits value = if digits=0 then Printf.sprintf "%.0f"value else Printf.sprintf "%.*f"digits value
let native : float P.seq_intrinsics = {
  P.parse_number=float_of_string_opt;float_word=float_of_int;
  is_positive=(fun x->x>0.);is_negative=(fun x->x<0.);nonzero=(fun x->x<>0.);
  above=(>);below=(<);float_add=(+.);float_subtract=(-.);sequence_value=(fun first k increment->first+.(float_of_int k*.increment));epsilon=1e-9;
  render_user;render_fixed;native_word=Fun.id;make_text=String.make;first_byte=(fun s->s.[0]);
  native_drop=Cmd.drop;unescape=Stubs.unescape;
}
let run_from native state =
  let rec loop=function
    |P.Seq_done text->Ok text|P.Seq_error error->Error error
    |state->loop(P.seq_step native state)
  in loop state
let run_with native args = run_from native(P.seq_start native args)
let run = run_with native
