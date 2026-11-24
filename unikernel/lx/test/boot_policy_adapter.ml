(* Native strings/Buffer storage, IP primitives and Lwt terminal callbacks. *)
module P=Boot_policy
let native : Buffer.t P.strings = {
 P.text_length=String.length;text_get=String.get;text_sub=String.sub;text_trim=String.trim;
 text_index=String.index_opt;text_colons=String.split_on_char ':';
 text_has_slash=(fun text->String.contains text '/');buffer_new=Buffer.create;
 buffer_add=(fun buffer c->Buffer.add_char buffer c;buffer);buffer_text=Buffer.contents;
 buffer_clear=(fun buffer->Buffer.clear buffer;buffer);text_integer=int_of_string;
}
let words_with native text =
 let rec loop state=match P.words_step native state with P.Words_done words->words|P.Words_more state->loop state in
 loop(P.words_start native text)
let words=words_with native
let unescape_with native text =
 let rec loop state=match P.unescape_step native state with P.Escape_done text->text|P.Escape_more state->loop state in
 loop(P.unescape_start native text)
let unescape=unescape_with native
let merge_env=P.merge_env native
let egress_policy_with native network entries =
 let rules=P.egress_rules native network entries in
 P.egress_allowed network (entries=[]) rules
let egress_policy network entries=egress_policy_with native network entries
let split_with native text=
 let rec loop=function P.Split_done parts->parts|P.Split_more state->loop(P.split_step native state)in
 loop(P.split_start native text)
let split text=split_with native text
let steps_with native text=P.trim_steps native(split_with native text)
type driver_operations={sleep:int->unit Lwt.t;type_:string->unit;screen:unit->unit;
 contains:string->bool;unknown:string->unit}
let drive_with native ops script =
 let rec run=function
 |P.Driver_done->Lwt.return_unit|P.Driver_sleep milliseconds->ops.sleep milliseconds
 |P.Driver_type text->ops.type_ text;Lwt.return_unit
 |P.Driver_screen->ops.screen();Lwt.return_unit
 |P.Driver_unknown step->ops.unknown step;Lwt.return_unit
 |P.Driver_wait(text,remaining)->run(P.wait_step text remaining)
 |P.Driver_contains(text,next)->run(next(ops.contains text))
 |P.Driver_sleep_then(milliseconds,next)->Lwt.bind(ops.sleep milliseconds)(fun()->run next)
 in Lwt_list.iter_s(fun step->run(P.driver_step native step(unescape_with native))) (steps_with native script)
let drive=drive_with native
