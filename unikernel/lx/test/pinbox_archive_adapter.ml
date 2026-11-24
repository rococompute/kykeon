(* Strict platform string/index and integer primitives for tar/path policy. *)
module P=Pinbox_archive
let native : P.intrinsics = {
 P.native_length=String.length;native_sub=String.sub;native_get=String.get;
 native_index=String.index_from_opt;native_parse=int_of_string_opt;native_skipped=Pinbox_walk.skipped;
}
let rec run_with native failure = function
 | P.Archive_done value->value
 | P.Archive_bad message->raise(failure message)
 | action->run_with native failure(P.step native action)
let untar failure text=run_with native failure(P.untar native text)
let files_of failure text=run_with native failure(P.files_of native text)
