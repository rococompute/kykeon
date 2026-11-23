(* Checked transforms and strict native byte/conversion/rendering primitives.
   The interpreter preserves the original bind/map and map_s callback scopes. *)
open Lwt.Infix
module P=Textutil_transform_command
module C=Textutil_core
module A=Textutil_core_adapter
module I=Textutil_sort_command_adapter
let native:P.intrinsics={
 P.parse_integer=int_of_string_opt;trim=String.trim;split_lines=C.split_keep_last;
 uniq_key=(fun icase fields chars width text->A.uniq_key ~icase ~skip_fields:fields ~skip_chars:chars ~width text);
 uniq_render=C.uniq_text A.native;
 parse_ranges=(fun text->match A.parse_list text with Ok ranges->P.Inl ranges|Error error->P.Inr error);
 cut_render=C.cut_text A.native;expand_set=C.tr_set;tr_render=C.tr_text;
 split_char=String.split_on_char;unescape=Stubs.unescape;
 delimiter_bytes=(fun text->List.map(String.make 1)(List.of_seq(String.to_seq text)));
 paste_render=C.paste_text;comm_render=C.comm_text A.comparison;difference=C.cmp_difference A.native;
 native_length=String.length;native_substring=String.sub;native_code=(fun text index->Char.code text.[index]);
 make_cursor=(fun text->{P.cursor_size=String.length text;cursor_code=(fun index->Char.code text.[index])});
 difference_report=(fun left right byte line->Printf.sprintf "%s %s differ: byte %d, line %d\n"left right byte line);
 eof_report=(fun short bytes lines->Printf.sprintf "cmp: EOF on %s after byte %d, line %d\n"short bytes lines);
}
type operations={read:string->(string,string)result Lwt.t;stdin:unit->string Lwt.t;
 write:string->string->(unit,string)result Lwt.t;out:string->unit Lwt.t;error:string->unit Lwt.t}
let sum=function Ok text->P.Inl text|Error error->P.Inr error
let run_with native ops which options operands=
 let rec loop=function
 |P.Done status->Lwt.return status
 |P.Out(text,status)->ops.out text >|=fun()->status
 |P.Error(text,status)->ops.error text >|=fun()->status
 |P.Read(path,next)->ops.read path >>=fun result->loop(next(sum result))
 |P.Stdin next->ops.stdin() >>=fun text->loop(next text)
 |P.Write(path,text,status)->ops.write path text >|=fun _->status
 |P.Inputs(config,files)->I.run_inputs_with {I.read=ops.read;error=ops.error}
   (fun () _ text->loop(P.cut_action native config text)>|=fun status->status,())"cut"files() >|=fst
 |P.Read_columns(files,next)->Lwt_list.map_s(fun path->ops.read path >|=fun result->P.paste_column native(sum result))files >>=fun columns->loop(next columns)
 |phase->loop(P.step native phase)
 in loop(P.start which options operands)
let operations ctx={read=Cmd.read_path ctx;stdin=ctx.Cmd.stdin;write=Cmd.write_path ctx;out=ctx.out;error=ctx.err}
let run ctx which options operands=run_with native(operations ctx)which options operands
