(* Exact public envelope at14a24af; canonical Shell records, with only
   primitive field/library observations and the command-body boundary faked. *)
open Lwt.Infix
module P=Shell_command_envelope
module State=Shell_state
module Actual_vfs=Vfs
module Actual_command=Shell_command
exception Fault of int
exception Harness_failure of string
let context:string Lwt.key=Lwt.new_key()
let events=ref[]and failure=ref None and ordinal=ref 0
let fault=ref(Fault 0)and hook=ref(fun (_:string)->())
let emit name values=
 events:=(name,List.map(fun s->Bytes.to_string(Bytes.of_string s))values,Lwt.get context)::!events;
 let i= !ordinal in incr ordinal;if Some i= !failure then raise !fault;(!hook)name
let observe name value=emit name[];value
module String=struct include String
 let contains name character=let value=contains name character in emit"contains"[name;string_of_bool value];value
end
module Filename=struct include Filename let basename name=emit"basename"[name];basename name end
let replies:Actual_vfs.node option list ref=ref[]
let real_lookup=ref false
let default_reply:Actual_vfs.node option ref=ref None
module Vfs=struct include Actual_vfs
 let lookup ?(follow=true) ~cwd path=emit"lookup"[cwd;path];if !real_lookup then Actual_vfs.lookup ~follow ~cwd path else match !replies with value::rest->replies:=rest;value|[]-> !default_reply
end
module Observed=struct
 let cwd(io:Shell.io)=observe"cwd"io.state.State.state_cwd
 let env(io:Shell.io)=observe"env"io.state.State.state_env
 let piped(io:Shell.io)=observe"piped"io.piped
 let output(out:Shell.out)=observe"stdout"out.o
 let error(out:Shell.out)=observe"stderr"out.e
 let kind(node:Vfs.node)=let value=node.kind in emit"kind"[];value
end
type io=Shell.io
type out=Shell.out
let delay=ref 0
let queue:(unit->unit)Queue.t=Queue.create()
let raw:unit Lwt.t list ref=ref[]
let pending name value=
 emit name[];match !delay with
 |1->Lwt.fail(Fault 701)|2->raise(Fault 702)
 |3|4|5->let promise,wake=Lwt.task()in raw:=promise::!raw;
  if !delay<>5 then Queue.add(fun()->if Lwt.is_sleeping promise then if !delay=4 then Lwt.wakeup_exn wake(Fault 703)else Lwt.wakeup wake())queue;
  promise>|=fun()->emit"completed"[];value
 |_->Lwt.return value
let dispatch_hook=ref(fun(_io:io)(_argv:string list)(_name:string)(_args:string list)->())
let record_references=ref true
let classified_args:string list option ref=ref None
module Command=struct include Actual_command
 let classify exists name args=emit"classify"[name];if !record_references then classified_args:=Some args;classify exists name args
end
let mode=ref 0
let contexts:Cmd.ctx option ref=ref None
let delegated_argv:string list option ref=ref None
let dispatch(io:io)argv name args _selected ctx fail stdin(out:out)=
 emit"delegate"[name];(!dispatch_hook)io argv name args;if !record_references then delegated_argv:=Some argv;
 match !mode with
 |1->fail"failure\n"
 |2->let made=ctx()in if !record_references then contexts:=Some made;pending"context.wait"41
 |3->pending"external.wait"42
 |_->pending"body.wait"43
let run_context ctx argv stdin writer=ctx.Cmd.run argv ~stdin ~out:writer

let rec command io (argv : string list) ~(stdin : unit -> string Lwt.t) (out : out) : int Lwt.t =
  let fail ?(rc = 1) m = (Observed.error out) m >|= fun () -> rc in
  let ctx () = { Cmd.cwd = (Observed.cwd io); env = (Observed.env io); out = (Observed.output out); err = (Observed.error out); stdin; piped = (Observed.piped io);
                 run = (fun argv ~stdin ~out:o -> command io argv ~stdin { o; e = (Observed.error out) }) } in
  let path_lookup n =
    let path = try List.assoc "PATH" (Observed.env io) with Not_found -> "/usr/bin:/bin" in
    List.find_map (fun d -> let p = (if d = "" then "." else d) ^ "/" ^ n in if Vfs.lookup ~cwd:(Observed.cwd io) p <> None then Some p else None) (String.split_on_char ':' path)
  in
  match argv with
  | [] -> Lwt.return 0
  | name :: args -> (
      let name = if String.contains name '/' && Vfs.lookup ~cwd:(Observed.cwd io) name <> None then Filename.basename name else if String.contains name '/' then name else name in
      let name = match Vfs.lookup ~cwd:(Observed.cwd io) name with Some node -> (match Observed.kind node with Builtin b when String.contains name '/' -> b | _ -> Filename.basename name) | _ -> Filename.basename name in
      let selected=Command.classify (fun () -> path_lookup "jj" <> None) name args in
      dispatch io argv name args selected ctx fail stdin out)
