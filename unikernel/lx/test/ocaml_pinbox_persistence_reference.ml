(* Frozen fbab95e shared helper bodies; only file/string/archive effects fake. *)
open Lwt.Infix
module CP=Pinbox_command
exception Failed of string
exception Fault of string
let events=ref []
let serial=ref 0
let fault=ref None
let emit name args=events:=(name,args)::!events;let index= !serial in incr serial;if !fault=Some index then raise(Fault name)
type mode=Value|Throw|Reject|Later|Later_reject|Pending
let modes=ref []
let calls=ref 0
let wakes:(unit->unit)list ref=ref []
let values:(string,string)Hashtbl.t=Hashtbl.create 8
let writes:(string,string)Hashtbl.t=Hashtbl.create 8
let files=ref ["one";"two"]
let read_file path=
 emit "read"[path];let index= !calls in incr calls;
 let mode=try List.nth !modes index with _->Value in
 let value()=Hashtbl.find_opt values path in
 match mode with
 |Throw->raise(Fault "read-invoke")|Reject->Lwt.fail(Fault "read-reject")|Value->Lwt.return(value())
 |Later|Later_reject|Pending->let promise,wake=Lwt.task()in Lwt.on_cancel promise(fun()->emit "cancel"[string_of_int index]);
  if mode<>Pending then wakes:= !wakes@[fun()->if Lwt.is_sleeping promise then
   if mode=Later then Lwt.wakeup wake(value())else Lwt.wakeup_exn wake(Fault "read-reject")];promise
let split text=emit "split"[text];String.split_on_char '\n' text
let trim text=emit "trim"[text];String.trim text
let files_of text=emit "archive"[text];!files
let configuration_failed message=Failed message
module Public_vfs=Vfs
module Vfs=struct
 let write_file path text=emit "write"[path;text];Hashtbl.replace writes path text;emit "written"[path]
end
let command_native:(unit,string)CP.intrinsics={
 CP.text=(fun _ _->"");member=(fun _ _->());is_true=(fun _->false);array=(fun _->[]);
 json_object=(fun _->"");parse_reply=(fun _->CP.Reply_other);parse_error_body=(fun _->None);empty_object=(fun()->());
 trim;split_lines=split;length=String.length;get=String.get;decimal=string_of_int;
 entry_path=(fun e->e);entry_mode=(fun _->0);entry_count=List.length;entry_data=(fun e->e)
}
let state=CP.state
let seen_file=CP.seen_file
let seen () = read_file seen_file >|= CP.seen_values command_native
let remember id = seen () >|= fun mine -> Pinbox_command_adapter.write_plan Vfs.write_file (CP.remember_write id mine)
let checkout_of id =
  read_file (state ^ "/" ^ id ^ "/dir") >>= fun dir ->
  read_file (state ^ "/" ^ id ^ "/checkout.tar") >|= fun tar ->
  Pinbox_command_adapter.checkout_plan configuration_failed files_of command_native.CP.trim
    (CP.checkout_result command_native id dir tar)

(* Same frozen helper bodies using the actual public canonical API handles. *)
module Public=struct
 module CP=Pinbox_command
 let state=Pinbox.state
 let seen_file=Pinbox.seen_file
 let read_file=Pinbox.read_file
 let command_native=Pinbox.command_native
 let files_of=Pinbox.files_of
 let configuration_failed=Pinbox.configuration_failed
 let seen () = read_file seen_file >|= CP.seen_values command_native
 let remember id = seen () >|= fun mine -> Pinbox_command_adapter.write_plan Public_vfs.write_file (CP.remember_write id mine)
 let checkout_of id =
  read_file (state ^ "/" ^ id ^ "/dir") >>= fun dir ->
  read_file (state ^ "/" ^ id ^ "/checkout.tar") >|= fun tar ->
  Pinbox_command_adapter.checkout_plan configuration_failed files_of command_native.CP.trim
   (CP.checkout_result command_native id dir tar)
end
