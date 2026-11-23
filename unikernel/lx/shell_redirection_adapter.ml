(* Token views, unbounded iteration and native buffer allocation. *)
open Lwt.Infix
module P=Shell_redirection
type ('t,'h,'b) scan_effects={
 view:'t->'h P.token_view;
 expand:string->string list Lwt.t;
 buffer:unit->'b;
 parse:string->int option;
}
let scan effects tokens=
 let rec run=function
 |P.Scan_done state->Lwt.return state
 |P.Scan_more(state,tokens)->run(P.scan_step effects.parse state tokens)
 |P.Scan_inspect(token,next)->let view=effects.view token in run(next view)
 |P.Scan_expand_sink(word,append,state,next)->
   let expanded=effects.expand word in
   (expanded >|= fun words -> match P.scanned_file state (String.concat " " words) with
    |P.File_existing sink -> state,sink
    |P.File_allocate name -> let buffer=effects.buffer()in P.record_file state name append buffer,P.Sink_file name)
   >>=fun(state,sink)->run(next state sink)
 in run(P.scan_step effects.parse(P.initial())tokens)

type slice_effects={get_offset:unit->int;put_offset:int->unit;substring:string->int->int->string}
let rec run_slice effects=function
 |P.Slice_done text->text
 |P.Slice_get next->let offset=effects.get_offset()in run_slice effects(next offset)
 |P.Slice_substring(text,offset,count,next)->let chunk=effects.substring text offset count in run_slice effects(next chunk)
 |P.Slice_put(offset,next)->effects.put_offset offset;run_slice effects next

type ('t,'h,'b,'k,'c,'w) post_effects={
 scanner:('t,'h,'b)scan_effects;
 channels:unit->'k;put_channels:'k->unit;
 piped:unit->bool;put_piped:bool->unit;
 channel:int->'c;set_channel:int->'c->unit;closed:unit->'c;
 channel_output:'c->'w->'c;
 stdout:unit->'w;stderr:unit->'w;null_writer:unit->'w;descriptor_writer:int->'w;buffer_writer:'b->'w;
 stdin:unit->string Lwt.t;
 read_file:string->(string,string)result Lwt.t;
 write_file:bool->string->string->unit Lwt.t;
 present:string->bool;parent:string->unit;is_vfs_error:exn->bool;
 slot:'h->string;encode:string->string;
 read_descriptor:int->int->string Lwt.t;
 append:'b->string->unit;contents:'b->string;contains:string->char->bool;
 read_channel:(int->string Lwt.t)->'c;
 report:string->unit Lwt.t;
 body:(unit->string Lwt.t)->'w->'w->int Lwt.t;
}
let file_data effects path=effects.read_file path >|=fun result->P.contents_or_empty(match result with Ok text->Some text|Error _->None)
let persistent_channel effects path=
 let data=lazy(file_data effects(path()))and offset=ref 0 in
 let native={get_offset=(fun()-> !offset);put_offset=(fun value->offset:=value);substring=String.sub}in
 let read count=Lazy.force data >|=fun text->run_slice native(P.persistent_slice Fun.id count text)in
 effects.read_channel read
let rec run_read effects=function
 |P.Read_done text->Lwt.return text
 |P.Read_expand_file word->effects.scanner.expand word >>=fun words->run_read effects(P.Read_file(P.words_path words))
 |P.Read_expand_final(word,join,newline)->effects.scanner.expand word >|=P.joined_input join newline
 |P.Read_file path->file_data effects path
 |P.Read_buffer(number,delimiter)->let buffer=effects.scanner.buffer()in run_read effects(P.Read_more(buffer,number,delimiter))
 |P.Read_more(buffer,number,delimiter)->run_read effects(P.read_step effects.contains buffer number delimiter)
 |P.Read_descriptor(number,count,next)->effects.read_descriptor number count >>=fun text->run_read effects(next text)
 |P.Read_append(buffer,text,next)->effects.append buffer text;run_read effects(next())
 |P.Read_contents buffer->Lwt.return(effects.contents buffer)
let input effects=function
 |P.Input_outer->effects.stdin
 |P.Input_slot(slot,false)->(fun()->Lwt.return(effects.slot slot))
 |P.Input_slot(slot,true)->(fun()->let text=effects.slot slot in let word=effects.encode text in run_read effects(P.Read_expand_final(word,"",false)))
 |P.Input_file_word word->(fun()->run_read effects(P.Read_expand_file word))
 |P.Input_here_string word->(fun()->run_read effects(P.Read_expand_final(word," ",true)))
 |P.Input_fd(number,delimiter)->(fun()->run_read effects(P.Read_buffer(number,delimiter)))
let writer effects sink files=match P.writer_for sink files with
 |P.Writer_out->effects.stdout()|P.Writer_err->effects.stderr()|P.Writer_null->effects.null_writer()
 |P.Writer_descriptor number->effects.descriptor_writer number|P.Writer_buffer buffer->effects.buffer_writer buffer
 |P.Writer_missing->raise Not_found
let rec cleanup effects=function
 |P.Cleanup_done->Lwt.return_unit
 |P.Cleanup_channels(channels,next)->effects.put_channels channels;cleanup effects next
 |P.Cleanup_piped(piped,next)->effects.put_piped piped;cleanup effects next
let rec precreate effects=function
 |P.Precreate_done->Lwt.return_unit
 |P.Precreate_lookup(path,next)->let present=effects.present path in precreate effects(next present)
 |P.Precreate_write path->try effects.write_file false path ""with error->if effects.is_vfs_error error then Lwt.return_unit else raise error
let rec execute_post effects=function
 |P.Post_done status->Lwt.return status
 |P.Post_channels next->let channels=effects.channels()in execute_post effects(next channels)
 |P.Post_piped next->let piped=effects.piped()in execute_post effects(next piped)
 |P.Post_scan(tokens,next)->scan effects.scanner tokens >>=fun state->execute_post effects(next state)
 |P.Post_aliases(remaining,files,next)->execute_post effects(P.alias_step remaining files next)
 |P.Post_channel(number,next)->let channel=effects.channel number in execute_post effects(next channel)
 |P.Post_closed next->let channel=effects.closed()in execute_post effects(next channel)
 |P.Post_writer(sink,files,next)->let value=writer effects sink files in execute_post effects(next value)
 |P.Post_channel_output(channel,writer,next)->let channel=effects.channel_output channel writer in execute_post effects(next channel)
 |P.Post_set_channel(number,channel,next)->effects.set_channel number channel;execute_post effects next
 |P.Post_parse(text,next)->let value=effects.scanner.parse text in execute_post effects(next value)
 |P.Post_persist_input(word,next)->
   (effects.scanner.expand word >|=fun words->let channel=persistent_channel effects(fun()->P.words_path words)in effects.set_channel(P.persistent_descriptor())channel)
   >>=fun()->execute_post effects next
 |P.Post_put_piped(piped,next)->effects.put_piped piped;execute_post effects next
 |P.Post_input(view,next)->let source=input effects view in execute_post effects(next source)
 |P.Post_validate(value,next)->execute_post effects(P.validation_step value next)
 |P.Post_expand_check(word,next)->effects.scanner.expand word >>=fun words->execute_post effects(P.Post_exists_input(P.words_path words,next))
 |P.Post_exists_input(path,next)->let present=effects.present path in execute_post effects(P.exists_input_step path present next)
 |P.Post_missing_input(path,next)->(effects.report(P.missing_input_message path)>|=fun()->false)>>=fun present->execute_post effects(next present)
 |P.Post_parents(remaining,next)->execute_post effects(P.parent_step remaining next)
 |P.Post_parent(path,next)->let present=try effects.parent path;true with error->if effects.is_vfs_error error then false else raise error in execute_post effects(next present)
 |P.Post_put_channels(channels,next)->effects.put_channels channels;execute_post effects next
 |P.Post_report(text,status)->effects.report text>|=fun()->status
 |P.Post_precreate(remaining,next)->execute_post effects(P.precreate_step remaining next)
 |P.Post_precreate_file(path,next)->Lwt.apply(fun()->precreate effects(P.precreate_start path))()>>=fun()->execute_post effects next
 |P.Post_finalize(body,after)->Lwt.finalize(fun()->execute_post effects body)(fun()->cleanup effects after)
 |P.Post_body(source,stdout,stderr,next)->effects.body source stdout stderr>>=fun status->execute_post effects(next status)
 |P.Post_flush(remaining,status)->execute_post effects(P.flush_step remaining status)
 |P.Post_flush_file(path,append,buffer,next)->Lwt.apply(fun()->let text=effects.contents buffer in effects.write_file append path text)()>>=fun()->execute_post effects next
let redirect effects ~persist ~delimiter tokens=execute_post effects(P.post_start persist delimiter tokens)
