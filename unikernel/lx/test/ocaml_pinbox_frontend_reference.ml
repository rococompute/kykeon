(* 2ed1a27 entrypoint control, with only checked backend factories and I/O
   passed as operations. The classification/catch/selection order is unchanged. *)
open Lwt.Infix
module CP=Pinbox_command
exception Failed of string
exception Fault of string
type 'inbox operations={configure:unit->'inbox Lwt.t;out:string->unit Lwt.t;
 wait:'inbox->string list->int Lwt.t;command:'inbox->string list->int Lwt.t;err:string->unit Lwt.t}
let run_with ops usage args=
 let {configure;out;wait;command;err}=ops in
 Lwt.catch(fun()->match CP.initial args with
 |CP.Invocation_help status->out usage>|=fun()->status
 |CP.Invocation_configure->configure()>>=fun inbox->match CP.select_command args with
   |CP.Selected_wait rest->wait inbox rest
   |CP.Selected_command args->command inbox args)
 (function Failed message->let text,status=CP.caught message in err text>|=fun()->status|error->Lwt.fail error)
