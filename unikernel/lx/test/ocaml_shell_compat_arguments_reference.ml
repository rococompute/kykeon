(* Five exact compatibility bodies at3e3353a. Context/library operations alone
   are instrumented; canonical Shell.io/out and Cmd.ctx are never rebuilt. *)
open Lwt.Infix
module Command=Shell_command
exception Fault of int
exception Harness_failure of string
let scope:string Lwt.key=Lwt.new_key()
let events=ref[]and ordinal=ref 0 and failure=ref None
let fault=ref(Fault 0)and hook=ref(fun(_ :string)->())
let emit name values=
 events:=(name,List.map(fun s->Bytes.to_string(Bytes.of_string s))values,Lwt.get scope)::!events;
 let index= !ordinal in incr ordinal;if Some index= !failure then raise !fault;(!hook)name
let context make=emit"context.before"[];let value=make()in emit"context.after"[value.Cmd.cwd];value
let prefix_operand:string option ref=ref None
let prefix_literals:string list ref=ref[]
let starts_with prefix text=prefix_operand:=Some text;prefix_literals:=prefix::!prefix_literals;
 emit"prefix"[prefix;text];let value=Cmd.starts_with prefix text in prefix_operand:=None;value
let filter each args=emit"filter"[];List.filter(fun value->emit"predicate"[value];each value)args
let forced_length:int option ref=ref None
let length text=let length=Option.value !forced_length~default:(String.length text) in emit"length"[text;string_of_int length];length
let substring text start count=emit"substring"[text;string_of_int start;string_of_int count];String.sub text start count
let mode=ref 0
let queue:(unit->unit)Queue.t=Queue.create()
let raw:unit Lwt.t list ref=ref[]
let wait value=match !mode with
 |1->Lwt.fail(Fault 701)|2->raise(Fault 702)
 |3|4|5->let promise,wake=Lwt.task()in raw:=promise::!raw;
  if !mode<>5 then Queue.add(fun()->if Lwt.is_sleeping promise then if !mode=4 then Lwt.wakeup_exn wake(Fault 703)else Lwt.wakeup wake())queue;
  promise>|=fun()->emit"completed"[];value
 |_->Lwt.return value
let argument_hook=ref(fun(_ :string)(_ :Cmd.ctx)(_ :string list)->())
let arguments:string list option ref=ref None
let record_arguments=ref true
let delegate kind ctx args=
 emit("delegate."^kind)args;(!argument_hook)kind ctx args;
 if !record_arguments then arguments:=Some args;wait 17
module Search=struct let grep ctx args=delegate"grep"ctx args end
module Findx=struct let find ctx args=delegate"find"ctx args end
module Textutil=struct let checksum algorithm ctx args=emit"algorithm"[algorithm];delegate"checksum"ctx args end
let observed_length=length and observed_substring=substring and observed_filter=filter
module String=struct include String let length=observed_length let sub=observed_substring end
module List=struct include List let filter=observed_filter end
let run kind name args ctx=
 match kind with
 |Command.Builtin_egrep->Search.grep(context ctx)("-E"::args)
 |Command.Builtin_fgrep->Search.grep(context ctx)("-F"::args)
 |Command.Builtin_ugrep->Search.grep(context ctx)(List.filter(fun a->a<>"--ignore-files"&&a<>"--hidden"&&not(starts_with"--encoding="a))args)
 |Command.Builtin_bfs->let rec strip=function"-S"::_::r->strip r|"-regextype"::"findutils-default"::r->strip r|r->r in Findx.find(context ctx)(strip args)
 |Command.Builtin_md5sum->Textutil.checksum(String.sub name 0(String.length name-3))(context ctx)args
 |_->raise(Harness_failure"noncompat fixture command")
