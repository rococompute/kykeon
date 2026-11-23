(* Frozen complete adapter at 5a62e7a. *)
open Hash_fixture
(* Native library primitives plus delimited sequential input/sort execution. *)
open Lwt.Infix
module P=Textutil_sort_command
let native : float P.sort_intrinsics={
 P.base={P.word=Fun.id;index=Fun.id;parse_int=int_of_string_opt;maximum_int=max_int;decimal=string_of_int;
 padded_decimal=(fun width value->Printf.sprintf "%*d"width value);substring=String.sub};
 get_field=(fun fields pos->(Array.of_list fields).(pos));
 slice_fields=(fun fields start count->Array.to_list(Array.sub(Array.of_list fields)start count));
 parse_float=float_of_string_opt;float_word=float_of_int;float_zero=0.;float_negative_infinity=neg_infinity;
 float_multiply=( *. );compare_float=compare;compare_string=compare;
}
type input_operations={read:string->(string,string)result Lwt.t;error:string->unit Lwt.t}
let run_inputs_with ops process name files state=
 let rec loop=function
 |P.Input_done(status,state)->Lwt.return(`Done(status,state))
 |P.Input_boundary next->Lwt.return(`Continue next)
 |P.Input_entry next->(Lwt.apply(fun()->loop(next()))() >>=function
   |`Done result->Lwt.return(`Done result)|`Continue next->loop next)
 |P.Input_read(path,next)->ops.read path >>=fun result->loop(next(match result with Ok text->P.Inl text|Error error->P.Inr error))
 |P.Input_process(state,path,text,next)->process state path text >>=fun(status,state)->loop(next status state)
 |P.Input_error(text,next)->ops.error text >>=fun()->loop next
 |phase->loop(P.input_step phase)
 in
 let rec resume action=loop action >>=function
 |`Done result->Lwt.return result|`Continue next->resume next
 in resume(P.input_start name files state)
let read_inputs ctx name files f=
 run_inputs_with {read=Cmd.read_path ctx;error=ctx.Cmd.err}
  (fun () path text->f path text >|=fun status->status,())name files() >|=fst
let hash_sort lines=List.map snd(List.sort compare(List.map(fun line->Hashtbl.hash line,line)lines))
let stable_sort config lines=List.stable_sort(P.command_compare native config)lines

type sort_operations={inputs:input_operations;byte:string->char;
 stable_sort:P.sort_config->string list->string list;hash_sort:string list->string list;
 write:string->string->(unit,string)result Lwt.t;out:string->unit Lwt.t;error:string->unit Lwt.t}
let run_with ops options files=
 let rec loop=function
 |P.Sort_done status->Lwt.return status
 |P.Sort_error(text,next)->ops.error text >>=fun()->loop next
 |P.Sort_out(text,next)->ops.out text >>=fun()->loop next
 |P.Sort_write(path,text,next)->ops.write path text >>=fun result->loop(next(match result with Ok()->P.Inl()|Error error->P.Inr error))
 |P.Sort_byte(text,next)->loop(next(ops.byte text))
 |P.Sort_inputs(separator,files,next)->
   run_inputs_with ops.inputs(fun state path text->Lwt.return(P.accept_input separator state path text))"sort"files[]
    >>=fun(status,state)->loop(next status state)
 |P.Sort_stable(config,lines,next)->loop(next(ops.stable_sort config lines))
 |P.Sort_hash(lines,next)->loop(next(ops.hash_sort lines))
 |phase->loop(P.sort_step native phase)
 in loop(P.sort_start options files)
let run ctx options files=run_with {
 inputs={read=Cmd.read_path ctx;error=ctx.Cmd.err};byte=(fun text->text.[0]);stable_sort;hash_sort;
 write=Cmd.write_path ctx;out=ctx.out;error=ctx.err;
}options files
