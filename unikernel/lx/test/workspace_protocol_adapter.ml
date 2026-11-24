(* Scalar conversion, native strings and Buffer primitives. All wire/path/
   entry policy and scan progress are Source-owned. *)
module P=Workspace_protocol
let native={P.length=String.length;get=String.get;substring=String.sub;
 byte_value=Char.code;word_byte=Char.chr;create=Buffer.create;
 add_byte=(fun buffer byte->Buffer.add_char buffer byte;buffer);
 add_text=(fun buffer text->Buffer.add_string buffer text;buffer);
 buffer_length=Buffer.length;contents=Buffer.contents}
let put_int buffer value=ignore(P.put_int native buffer value)
let encode fields=match P.encode native fields with P.Encoded text->text|P.Encode_failed error->failwith error
let rec decode_state=function P.Decode_done fields->fields|P.Decode_failed error->failwith error|P.Decode_more state->decode_state(P.decode_step native state)
let decode text=decode_state(P.decode_start native text)
let rec path_state=function
 |P.Path_done parts->parts|P.Path_failed error->failwith error
 |P.Path_split(path,next)->path_state(next(String.split_on_char '/' path))
 |P.Path_contains_nul(path,next)->path_state(next(String.contains path '\000'))
let parts path=path_state(P.parts_start path)
let rec entries_state integer length=function
 |P.Entries_decode(text,next)->entries_state integer length(next(decode text))
 |P.Entries_parts(path,next)->entries_state integer length(next(parts path))
 |P.Entries_length(text,next)->entries_state integer length(next(length text))
 |P.Entries_integer(text,next)->entries_state integer length(next(integer text))
 |P.Entries_done entries->entries|P.Entries_failed error->failwith error
let entries_with ~integer ~length text=entries_state integer length(P.entries_start text)
let entries text=entries_with ~integer:int_of_string ~length:String.length text
