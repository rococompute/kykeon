(* Strict native strings, bounded generic scans, input promise maps and storage. *)
open Lwt.Infix
module P=Shell_read
let native_strings={P.native_length=String.length;native_at=String.get;native_sub=String.sub;native_drop=Cmd.drop;native_contains=String.contains;native_index=String.index_opt;native_parse=int_of_string_opt;
 native_span=(fun predicate text start limit->let index=ref start in while !index<limit &&predicate(String.get text !index)do incr index done;!index);
 native_backspan=(fun predicate text start->let index=ref start in while !index>0 &&predicate(String.get text(!index-1))do decr index done;!index)}
type ('h,'b)effects={
 strings:P.strings;consumable:unit->'h option;get_cache:'h->string option;put_cache:'h->string option->unit;stdin:unit->string Lwt.t;
 buffer:int->'b;iter:(char->unit)->string->unit;append:'b->char->unit;contents:'b->string;
 environment:unit->(string*string)list;set:string->string->unit;
}
let rec record effects=function
 |P.Cache_done(line,found)->line,found
 |P.Cache_store(handle,text,next)->effects.put_cache handle(Some text);record effects next
let rec execute effects=function
 |P.Read_done status->Lwt.return status
 |P.Read_consumable state->execute effects(P.consumable_step state(effects.consumable()))
 |P.Read_cached(state,handle)->execute effects(P.cached_step state handle(effects.get_cache handle))
 |P.Read_input(state,handle,source)->
  let input=match source with P.Input_stdin->effects.stdin()|P.Input_cached text->Lwt.return text in
  (input>|=fun text->record effects(P.record_step effects.strings state handle text))
  >>=fun(line,found)->execute effects(P.after_record state line found)
 |P.Read_make_buffer(text,next)->let buffer=effects.buffer(effects.strings.P.native_length text)in execute effects(next buffer)
 |P.Read_iter(buffer,text,initial,next)->
  let pending=ref initial in effects.iter(fun character->let instruction=P.escape_step character !pending in
   if P.escape_emits instruction then effects.append buffer character;pending:=P.escape_pending instruction)text;execute effects next
 |P.Read_contents(buffer,next)->let text=effects.contents buffer in execute effects(next text)
 |P.Read_environment(line,variables,found)->execute effects(P.begin_assignment effects.strings(effects.environment())line variables found)
 |P.Read_assign(line,ifs,size,start,variables,found)->execute effects(P.assign_step effects.strings line ifs size start variables found)
 |P.Read_set(name,value,next)->effects.set name value;execute effects next
 |P.Read_next(line,ifs,size,start,variables,found)->execute effects(P.next_step effects.strings line ifs size start variables found)
let run effects args=execute effects(P.start effects.strings args)
