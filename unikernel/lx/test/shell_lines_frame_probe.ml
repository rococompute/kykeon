(* Test-only observations at native boundaries of complete Shell copies. *)
let refs:Obj.t Weak.t array ref=ref[||]
let active=ref false
let states:(string*bool list)list ref=ref[]
let current()=Array.to_list(Array.map(fun weak->Weak.check weak 0)!refs)
let observe phase=if !active&&not(List.mem_assoc phase !states)then begin
 Gc.full_major();Gc.full_major();states:= !states@[phase,current()]
end
let watch items=refs:=Array.of_list(List.map(fun value->let weak=Weak.create 1 in Weak.set weak 0(Some value);weak)items);states:=[];active:=true
let after_return value=observe"ordinary-return";Sys.opaque_identity value
let stdin_impl:(unit->string Lwt.t)ref=ref(fun()->Lwt.return"one\ntwo")
let output_impl:(unit->unit Lwt.t)ref=ref(fun()->Lwt.return_unit)
let read_gate:unit Lwt.t option ref=ref None
let read promise=match !read_gate with None->promise|Some gate->Lwt.bind gate(fun()->promise)
module Printf=struct include Printf
 let sprintf format=if string_of_format format="%6d\t%s\n"then observe"format";Printf.sprintf format
end
module Cmd=struct include Cmd
 let lines text=observe"lines";Cmd.lines text
end
module Vfs=struct include Vfs
 let read_string node=observe"read";read(Vfs.read_string node)
end
let append left right=observe"append";left^right
let alarm:Gc.alarm option ref=ref None
let sampled:bool list list ref=ref[]
let sample()=let state=current()in if not(List.mem state !sampled)then sampled:= !sampled@[state]
let reset()=Option.iter Gc.delete_alarm !alarm;alarm:=None;active:=false;refs:=[||];states:=[];sampled:=[];stdin_impl:=(fun()->Lwt.return"one\ntwo");output_impl:=(fun()->Lwt.return_unit);read_gate:=None
