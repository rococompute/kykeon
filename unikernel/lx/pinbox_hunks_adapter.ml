(* Native representations and bridges to the already checked diff stages. *)
module P=Pinbox_hunks
let native = {
 P.native_split=Textutil.split_keep_last;native_array=Array.of_list;
 native_file=(fun label lines missing_nl time->({Textutil.label;lines;missing_nl;time}:Textutil.dfile));
 native_zero_time=0.;native_lines=(fun file->file.Textutil.lines);native_missing=(fun file->file.Textutil.missing_nl);
 native_map=Array.mapi;native_size=Array.length;native_myers=Textutil.myers;
 native_blocks=Textutil.blocks;native_format=(fun context a b blocks->Textutil.format_unified ~context a b blocks);
 native_index=String.index_from_opt;native_length=String.length;native_sub=String.sub;
}
let hunks old_text new_text=P.hunks native old_text new_text
