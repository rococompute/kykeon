module Raw_lexer=Shell_lexer
module Raw_lexical=Shell_lexical_adapter
module Raw_parser=Shell_parser
module Raw_words=Shell_words
module Raw_state=Shell_state
module Raw_encode=Shell_encode
module Raw_runtime=Ocaml_shell_runtime_adapter_reference
module Raw_fields=Shell_fields
module Raw_field_adapter=Shell_fields_adapter
module Raw_field_native=Shell_fields_native
exception Fault of string
let force_parse_none=ref false
let conversion_hook:(string->string->unit)ref=ref(fun _ _->())
let context:int Lwt.key=Lwt.new_key()
let events:(string*string list*int option)list ref=ref[]
let serial=ref 0
let fault=ref None
let hook:(string->unit)ref=ref(fun _->())
let record name arguments=
 events:=(name,List.map(fun text->Bytes.to_string(Bytes.of_string text))arguments,Lwt.get context)::!events;
 !hook name;let index= !serial in incr serial;if !fault=Some index then raise(Fault name)
let ifs_hook:(string->string->unit)ref=ref(fun _ _->())
let join_hook:(string->string list->unit)ref=ref(fun _ _->())
let buffer_hook:(Stdlib.Buffer.t->unit)ref=ref(fun _->())
let reset ?at()=events:=[];serial:=0;fault:=at;hook:=(fun _->());buffer_hook:=(fun _->());ifs_hook:=(fun _ _->());join_hook:=(fun _ _->())
let decimal value=record"decimal"[string_of_int value];string_of_int value
module State=struct include Raw_state
 let with_subst_status state value=record"subst status"[string_of_int value;string_of_int state.state_status];let result=Raw_state.with_subst_status state value in record"subst done"[];result
 let with_status state value=record"status"[string_of_int value;string_of_int state.state_status];let result=Raw_state.with_status state value in record"status done"[];result
end
module Encode=struct include Raw_encode
 let encode text=record"encode"[text];Raw_encode.encode text
end
module Runtime=struct include Raw_runtime
 let subshell_with native exit io body=record"subshell"[];Raw_runtime.subshell_with native exit io(fun()->record"subshell body"[];body())
end
module Native_runtime=struct include Shell_runtime
 let subshell_with native exit io body=record"subshell"[];Shell_runtime.subshell_with native exit io(fun()->record"subshell body"[];body())
end
module String=struct include Stdlib.String
 let concat separator values=record"join"(separator::values);!join_hook separator values;Stdlib.String.concat separator values
 let trim text=record"trim"[text];Stdlib.String.trim text
end
module Buffer=struct include Stdlib.Buffer
 let create capacity=record"buffer"[string_of_int capacity];let buffer=Stdlib.Buffer.create capacity in !buffer_hook buffer;buffer
 let add_string buffer text=record"append"[text];Stdlib.Buffer.add_string buffer text
 let contents buffer=record"contents"[];Stdlib.Buffer.contents buffer
end

module Fields=struct include Raw_fields
 let expand_fields glob split pattern positions ifs value=
  record"prepare fields"(string_of_bool glob::string_of_bool split::string_of_bool pattern::ifs::positions);!ifs_hook "fields" ifs;
  Raw_fields.expand_fields glob split pattern positions ifs value
end
module Field_adapter=struct include Raw_field_adapter
 let marked ~variable ~command ~arithmetic ~environment ~split ~ifs text=
  record"marked"[string_of_bool split;ifs;text];!ifs_hook "marked" ifs;
  Raw_field_adapter.marked ~variable ~command ~arithmetic ~environment ~split ~ifs text
 let fields glob plan=record"resolve fields"[];Raw_field_adapter.fields glob plan
end

module Field_native=struct include Raw_field_native
 let marked variable command arithmetic environment split ifs text=
  record"marked"[string_of_bool split;ifs;text];!ifs_hook "marked" ifs;
  Raw_field_native.marked variable command arithmetic environment split ifs text
 let fields glob plan=record"resolve fields"[];Raw_field_native.fields glob plan
end

module Lexer=struct include Raw_lexer
 let lex text=record"lex"[text];let value=Raw_lexer.lex text in record"lex done"[];value
end
(* The current public lex facade delegates through the independently migrated
   materializer. Observe only its lexer primitive with the same native body. *)
module Lexical=struct
 include Raw_lexical
 let lex ?(empty_reference=native.P.empty_reference)src=
  finish(fun()->{native with P.empty_reference})(P.after_lex(Lexer.lex src))
end
module Parser=struct include Raw_parser
 let parse tokens=record"parse"[];if !force_parse_none then None else Raw_parser.parse tokens
end
module Words=struct include Raw_words
 let display text=record"display"[text];!conversion_hook "display" text;Raw_words.display text
 let to_pattern text=record"pattern"[text];!conversion_hook "pattern" text;Raw_words.to_pattern text
end
