(* Native primitives plus unbounded interpreters for checked xargs policy. *)
module P=Find_xargs
let bytes : Buffer.t P.bytes_intrinsics={
 P.byte_length=String.length;byte_get=String.get;byte_sub=String.sub;byte_code=Char.code;byte_index=String.index_from_opt;
 byte_trim=String.trim;byte_split=String.split_on_char;byte_unescape=Stubs.unescape;byte_cut=Stubs.cut;
 byte_buffer=Buffer.create;byte_add=(fun b c->Buffer.add_char b c;b);byte_append=(fun b s->Buffer.add_string b s;b);
 byte_clear=(fun b->Buffer.clear b;b);byte_contents=Buffer.contents
}
let quoted_with native text=
 let rec loop state=match P.quote_step native state with P.Quote_more next->loop next|P.Quote_done words->P.Inl words|P.Quote_error message->P.Inr message in loop(P.quote_start native text)
let leading_with native text=
 let rec loop pos=match P.leading_step native text pos with P.Leading_more next->loop next|P.Leading_done text->text in loop 0
let replace_with native sub by text=
 let rec loop state=match P.replacement_step native sub by state with P.Replacement_more next->loop next|P.Replacement_done text->text in loop{P.replacement_remaining=text;replacement_parts=[]}
let chunks_with native per values=
 let rec loop state=match P.chunk_step per state with P.Chunk_more next->loop next|P.Chunk_done result->result
 |P.Chunk_quote(text,next)->loop(next(quoted_with native text))in loop(P.Chunk_descend(values,[]))
let spec=List.map(fun(names,arity)->names,(match arity with P.No_argument->Cmd.No|P.Required_argument->Cmd.Req|P.Optional_argument->Cmd.Opt))P.option_spec
let intrinsics : ((string*string option)list,Buffer.t)P.policy_intrinsics={
 P.policy_bytes=bytes;policy_getopt=(fun args->match Cmd.getopt ~stop_at_operand:true spec args with Ok result->P.Inl result|Error message->P.Inr message);
 policy_has=Cmd.has;policy_value=Cmd.value;policy_int_value=(fun opts key default->Cmd.int_value opts key ~default);policy_int=int_of_string_opt;
 policy_required=Option.get;policy_head=List.hd;
 checked_quote=quoted_with bytes;checked_leading=leading_with bytes;checked_replace=replace_with bytes;checked_chunks=chunks_with bytes
}
let run_with native ~read_file ~stdin ~out ~err ~run args=
 let rec loop work=match P.step native work with
 |P.More next->loop next|P.Return status->Lwt.return status
 |P.Read_file(path,next)->Lwt.bind(read_file path)(fun result->loop(next(match result with Ok text->P.Inl text|Error message->P.Inr message)))
 |P.Read_stdin next->Lwt.bind(Lwt.map(fun text->P.Inl text)(stdin()))(fun result->loop(next result))
 |P.Before_run(verbose,next)->Lwt.bind(match verbose with Some text->err text|None->Lwt.return_unit)(fun()->loop next)
 |P.Invoke(argv,next)->Lwt.bind(run argv)(fun status->loop(next status))
 |P.Map_output(text,status)->Lwt.map(fun()->status)(out text)
 |P.Map_report(text,status)->Lwt.map(fun()->status)(err text)
 in loop(P.Start args)
let xargs ctx args=run_with intrinsics ~read_file:(Cmd.read_path ctx) ~stdin:ctx.Cmd.stdin ~out:ctx.out ~err:ctx.err
 ~run:(fun argv->ctx.run argv ~stdin:Cmd.no_input ~out:ctx.out)args
let split_quoted text=match quoted_with bytes text with P.Inl words->Ok words|P.Inr message->Error message
let delim_of=P.delimiter bytes
let replace_all=replace_with bytes
