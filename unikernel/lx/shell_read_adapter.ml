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
(* A pending record must not retain its provider after invocation. Keep the
   mapped cache-write phase and the assignment phase separate from prepare. *)
type 'h record_effects={record_strings:P.strings;write_cache:'h->string option->unit}
type 'b continuation_effects={
 post_strings:P.strings;make_buffer:int->'b;iter_bytes:(char->unit)->string->unit;
 emit:'b->char->unit;buffer_contents:'b->string;get_environment:unit->(string*string)list;set_variable:string->string->unit;
}
let record_effects effects={record_strings=effects.strings;write_cache=effects.put_cache}
let continuation_effects effects={post_strings=effects.strings;make_buffer=effects.buffer;iter_bytes=effects.iter;
 emit=effects.append;buffer_contents=effects.contents;get_environment=effects.environment;set_variable=effects.set}
let rec record effects=function
 |P.Cache_done(line,found)->line,found
 |P.Cache_store(handle,text,next)->effects.write_cache handle(Some text);record effects next
let rec continue effects=function
 |P.Read_done status->Lwt.return status
 |P.Read_make_buffer(text,next)->let buffer=effects.make_buffer(effects.post_strings.P.native_length text)in continue effects(next buffer)
 |P.Read_iter(buffer,text,initial,next)->
  let pending=ref initial in effects.iter_bytes(fun character->let instruction=P.escape_step character !pending in
   if P.escape_emits instruction then effects.emit buffer character;pending:=P.escape_pending instruction)text;continue effects next
 |P.Read_contents(buffer,next)->let text=effects.buffer_contents buffer in continue effects(next text)
 |P.Read_environment(line,variables,found)->continue effects(P.begin_assignment effects.post_strings(effects.get_environment())line variables found)
 |P.Read_assign(line,ifs,size,start,variables,found)->continue effects(P.assign_step effects.post_strings line ifs size start variables found)
 |P.Read_set(name,value,next)->effects.set_variable name value;continue effects next
 |P.Read_next(line,ifs,size,start,variables,found)->continue effects(P.next_step effects.post_strings line ifs size start variables found)
 |P.Read_consumable _|P.Read_cached _|P.Read_input _->assert false
let rec execute effects=function
 |P.Read_consumable state->execute effects(P.consumable_step state(effects.consumable()))
 |P.Read_cached(state,handle)->execute effects(P.cached_step state handle(effects.get_cache handle))
 |P.Read_input(state,handle,source)->
  let input=match source with P.Input_stdin->effects.stdin()|P.Input_cached text->Lwt.return text in
  let mapped=record_effects effects and resumed=continuation_effects effects in
  (input>|=fun text->record mapped(P.record_step mapped.record_strings state handle text))
  >>=fun(line,found)->continue resumed(P.after_record state line found)
 |other->continue(continuation_effects effects)other
let run effects args=execute effects(P.start effects.strings args)
