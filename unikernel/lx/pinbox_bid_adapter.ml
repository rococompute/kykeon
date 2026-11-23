(* Standard sorting/search and the existing checked hunk engine bridge. *)
module P=Pinbox_bid
let native : P.intrinsics = {
 P.native_sort=List.sort_uniq compare;native_exists=String.exists;
 native_contains=String.contains;native_code=Char.code;
}
let rec run_with native failure hunks = function
 | P.Bid_done text->text
 | P.Bid_bad message->raise(failure message)
 | P.Bid_hunks(old_text,new_text,next)->run_with native failure hunks(next(hunks old_text new_text))
 | action->run_with native failure hunks(P.step native action)
let entry (value:Pinbox_archive.entry):P.bid_entry = {P.path=value.path;mode=value.mode;data=value.data}
let diff failure hunks base current =
 run_with native failure hunks(P.start native(List.map entry base)(List.map entry current))
