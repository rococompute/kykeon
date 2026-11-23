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
