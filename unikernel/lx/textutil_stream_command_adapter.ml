(* Native transform/render primitives and the original Lwt library scopes. *)
open Lwt.Infix
module P=Textutil_stream_command
module I=Textutil_sort_command_adapter
let base : P.text_intrinsics={
 P.word=Fun.id;index=Fun.id;parse_int=int_of_string_opt;maximum_int=max_int;decimal=string_of_int;
 padded_decimal=(fun width value->Printf.sprintf "%*d"width value);substring=String.sub;
}
let native : P.stream_intrinsics={
 P.base;strict_option=Option.get;apply_cat=P.cat_text base;apply_head=P.head_tail_text base;apply_wc=P.wc_count base;
}
type stream_operations={inputs:I.input_operations;out:string->unit Lwt.t;error:string->unit Lwt.t}
let run_stream_with native ops config name files=
 let state=ref P.initial_state in
 let rec process=function
 |P.Process_out text->ops.out text >|=fun()->0
 (* The continuation is a thunk: head commits first=false before its body
    primitive runs; cat commits the transform result before output. *)
 |P.Process_store(next,continue)->state:=next;process(continue())
 in
 I.run_inputs_with ops.inputs
  (fun () path text->process(P.process_input native config !state path text)>|=fun code->code,())name files() >|=fst
let run_cat_with native ops options files=run_stream_with native ops(P.cat_config options)"cat"files
let run_head_with native ops tail options files=
 let name=if tail then "tail"else "head"in
 match P.head_config native tail options files with
 |P.Inl config->run_stream_with native ops config name files
 |P.Inr error->ops.error(P.diagnostic name error)>|=fun()->1
let stream_operations ctx={inputs={I.read=Cmd.read_path ctx;error=ctx.Cmd.err};out=ctx.out;error=ctx.err}
let run_cat ctx options files=run_cat_with native(stream_operations ctx)options files
let run_head ctx tail options files=run_head_with native(stream_operations ctx)tail options files
let argument_cursor text : P.argument_cursor={argument_size=String.length text;argument_code=(fun position->Char.code text.[position])}
let head_arguments=P.head_arguments argument_cursor

type wc_operations={read:string->(string,string)result Lwt.t;out:string->unit Lwt.t;error:string->unit Lwt.t}
let result=function Ok text->P.Inl text|Error error->P.Inr error
let run_wc_with native (ops:wc_operations) options files=
 let rec loop=function
 |P.Wc_done status->Lwt.return status
 (* Keep map_s and iter_s as separate library scopes. In particular, the
    summary/format phases must run after the final protected callback. *)
 |P.Wc_read_all(files,next)->
   Lwt_list.map_s(fun path->ops.read path >|=fun value->path,result value)files >>=fun results->loop(next results)
 |P.Wc_errors(results,next)->
   Lwt_list.iter_s(fun(path,value)->match value with P.Inl _->Lwt.return_unit|P.Inr error->ops.error(P.wc_error path error))results
    >>=fun()->loop(next())
 |P.Wc_out(text,status)->ops.out text >|=fun()->status
 |phase->loop(P.wc_step native phase)
 in loop(P.wc_start options files)
let run_wc ctx options files=run_wc_with native {read=Cmd.read_path ctx;out=ctx.Cmd.out;error=ctx.err}options files
