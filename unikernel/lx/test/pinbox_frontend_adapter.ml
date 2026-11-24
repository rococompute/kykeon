(* Exact outer catch, help map and configuration bind. Terminal backend calls
   add no continuation; error reporting remains outside the protected body. *)
module P=Pinbox_frontend
type 'inbox operations={
 configure:unit->'inbox Lwt.t;out:string->unit Lwt.t;
 wait:'inbox->string list->int Lwt.t;command:'inbox->string list->int Lwt.t;
 err:string->unit Lwt.t;caught:string->string*int;classify:exn->exn P.problem;
}
let run_with ops usage arguments=
 let {configure;out;wait;command;err;caught;classify}=ops in
 let terminal=function
 |P.Frontend_wait(inbox,args)->wait inbox args
 |P.Frontend_command(inbox,args)->command inbox args
 |_->invalid_arg "inbox frontend terminal phase"
 in
 let begin_=function
 |P.Frontend_help(text,status)->Lwt.map(fun()->status)(out text)
 |P.Frontend_configure next->Lwt.bind(configure())(fun inbox->terminal(next inbox))
 |_->invalid_arg "inbox frontend initial phase"
 in
 let handler error=match P.handle caught(classify error)with
 |P.Frontend_report(text,status)->Lwt.map(fun()->status)(err text)
 |P.Frontend_rethrow error->Lwt.fail error
 in Lwt.catch(fun()->begin_(P.start usage arguments))handler
