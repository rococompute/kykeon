(* Exact map/bind, subshell, primitive numeric catch and narrow terminal phases. *)
module P=Shell_interpreter
type('buffer,'output)capture_effects={
 allocate:int->'buffer;append:'buffer->string->unit;contents:'buffer->string;
 stderr:unit->(string->unit Lwt.t);output:(string->unit Lwt.t)->(string->unit Lwt.t)->'output;
 no_input:unit->string Lwt.t;script:string->(unit->string Lwt.t)->'output->int Lwt.t;
 subshell:(unit->int Lwt.t)->int Lwt.t;put_subst:int->unit;put_status:int->unit;
}
type 'buffer capture_post={capture_contents:'buffer->string;capture_subst:int->unit;capture_status:int->unit}
let rec captured effects=function
 |P.Capture_put_subst(status,next)->effects.capture_subst status;captured effects(next())
 |P.Capture_put_status(status,next)->effects.capture_status status;captured effects(next())
 |P.Capture_contents buffer->effects.capture_contents buffer
 |P.Capture_allocate _|P.Capture_subshell _->assert false
let capture effects payload=
 let{allocate;append;contents;stderr;output;no_input;script;subshell;put_subst;put_status}=effects in
 let post={capture_contents=contents;capture_subst=put_subst;capture_status=put_status}in
 let body buffer payload()=let error=stderr()in
  let write text=append buffer text;Lwt.return_unit in script payload no_input(output write error)in
 let rec run=function
 |P.Capture_allocate(size,next)->run(next(allocate size))
 |P.Capture_subshell(buffer,payload,next)->Lwt.map(fun status->captured post(next status))(subshell(body buffer payload))
 |_->assert false
 in run(P.capture_start payload)
type arithmetic_effects={canonical:P.canonical;strings:P.strings;
 expand:bool->bool->string->string list Lwt.t;number:string->int;numeric:(unit->int)->P.arithmetic_result;
 report:string->unit Lwt.t;failed:int->exn}
type error_effects={error_canonical:P.canonical;error_trim:string->string;error_report:string->unit Lwt.t;error_failed:int->exn}
let decimal convert value=Lwt.return(convert value)
let fail_after_report failed status()=Lwt.fail(failed status)
let report effects context payload message status=
 let{error_canonical;error_trim;error_report;error_failed}=effects in
 let text=P.arithmetic_error_text error_canonical error_trim payload message in
 (* The original numeric callback shares its IO environment through error
    formatting, then releases it before invoking the error writer. *)
 ignore(Sys.opaque_identity context);
 Lwt.bind(error_report text)(fail_after_report error_failed status)
let numbered decimal_effect error_effect context payload result=match P.arithmetic_numbered payload result with
 |P.Arithmetic_decimal value->decimal decimal_effect value
 |P.Arithmetic_report(payload,message,status)->report error_effect context payload message status
 |_->assert false
let arithmetic effects payload=
 let{canonical;strings;expand;number;numeric;report=write;failed}=effects in
 let{P.native_join;native_trim;native_decimal;_}=strings in
 let errors={error_canonical=canonical;error_trim=native_trim;error_report=write;error_failed=failed}in
 let complete=function
 (* Bytecode keeps this completion frame through conversion/report calls;
    native drops the dead fields just as the original callback did. *)
 |P.Arithmetic_number(payload,separator,parts)->Fun.id(numbered native_decimal errors number payload(numeric(fun()->number(native_join separator parts))))
 |_->assert false in
 let rec run=function
 |P.Arithmetic_encode payload->run(P.arithmetic_encode strings payload)
 |P.Arithmetic_expand(payload,encoded,glob,split)->Lwt.bind(expand glob split encoded)(fun parts->complete(P.arithmetic_expanded canonical payload parts))
 |_->assert false
 in run(P.arithmetic_start payload)
