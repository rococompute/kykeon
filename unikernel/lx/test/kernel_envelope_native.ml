(* Offline native boundaries shared by the exact original and extracted bridge.
   Socket/filesystem policies retain their canonical generated nominal types. *)
module Dispatch=Kernel_syscall
exception Injected of int
let context=Lwt.new_key()
let events=ref[]and ordinal=ref 0 and fault=ref None and fault_kind=ref 0
let hook=ref(fun(_ : string)->())
let emit text=events:=(Option.value~default:(-1)(Lwt.get context),text)::!events;
 let at= !ordinal in incr ordinal;
 if Some at= !fault then(match !fault_kind mod 3 with 0->raise(Injected at)|1->failwith"envelope fault"|_->invalid_arg"envelope fault");(!hook)text
module Real_table=Hashtbl
module Hashtbl=struct
 include Hashtbl
 let mem table key=emit("mem:"^string_of_int key);Real_table.mem table key
 let replace table key value=emit("replace:"^string_of_int key);Real_table.replace table key value
end
module Process=struct type 'd process_state={proc_pid:int;proc_fds:(int,'d)Real_table.t}end
type proc={mutable process_state:fd Process.process_state}
and thread={mutable proc:proc;mutable tid:int;arguments:int array}
and fd={obj:obj}
and obj={mutable k:okind;mutable opath:string}
and okind=Sockpair of{creator_pid:int;token:bytes}|Sock of sock|Other
and sock={stype:int;mutable serr:int;token:bytes}
let reg th index=emit("arg:"^string_of_int index);th.arguments.(index)
let get_fd p index=emit("fd:"^string_of_int index^":"^string_of_int p.process_state.Process.proc_pid);Real_table.find_opt p.process_state.Process.proc_fds index
let trace=ref false
let nsys:(int,unit)Real_table.t=Real_table.create 8
let enosys=38
let ret value=emit("ret:"^string_of_int value);Lwt.return value
let messages=ref[]and deferred:(unit->unit)list ref=ref[]and defer_log=ref false and filter_log=ref false
module Log=struct
 let message kind body=emit kind;
  if not !filter_log then(let invoke()=body(Printf.ksprintf(fun text->emit("message:"^text);messages:=text::!messages))in
   if !defer_log then deferred:= !deferred@[invoke]else invoke())
 let info body=message"info"body
 let warn body=message"warn"body
end
let strings:(int,string)Real_table.t=Real_table.create 4
let memory:(int,int)Real_table.t=Real_table.create 8
module Guest=struct
 let cstring address=emit("cstring:"^string_of_int address);Option.value~default:""(Real_table.find_opt strings address)
 let get_u32 address=emit("read32:"^string_of_int address);Option.value~default:4(Real_table.find_opt memory address)
 let set_u32 address value=emit(Printf.sprintf"write32:%d:%d"address value);Real_table.replace memory address value
 let set_u16 address value=emit(Printf.sprintf"write16:%d:%d"address value);Real_table.replace memory address value
 let peek address size=emit(Printf.sprintf"peek:%d:%d"address size);String.make size 'x'
 let poke address data=emit(Printf.sprintf"poke:%d:%s"address(String.escaped data))
 let memset address byte length=emit(Printf.sprintf"zero:%d:%d:%d"address byte length)
end
module Socket=Kernel_socket
module Native_socket_memory=Kernel_socket_adapter.Make(Guest)
let retained_clear:(unit->unit)option ref=ref None
let retain_clear=ref false
module Socket_memory=struct
 let perform ~clear_error action=
  emit"socket-perform";if !retain_clear then retained_clear:=Some clear_error;
  Native_socket_memory.perform~clear_error action
end
module Filesystem=Kernel_filesystem
let filesystem_native={Filesystem.parse_int=(fun text->emit("parse:"^text);int_of_string_opt text);
 length=String.length;substring=String.sub;basename=Filename.basename;
 sort_ranges=(fun _ ranges->ranges);render_map=(fun _ _ _->"");render_stat=(fun _ _ _ _ _->"");time_zero=()}
let rec filesystem_run=function
 |Filesystem.Fs_done value->value
 |Filesystem.Fs_fd(process,number,next)->filesystem_run(next(get_fd process number))
 |Filesystem.Fs_object(object_,next)->emit("object:"^object_.obj.opath);filesystem_run(next{Filesystem.object_type=Filesystem.Object_other;object_path=object_.obj.opath})
 |_->invalid_arg"unexpected path expansion action"
let filesystem_perform action=emit"filesystem-perform";filesystem_run action
let reset()=
 events:=[];ordinal:=0;fault:=None;fault_kind:=0;hook:=(fun _->());trace:=false;messages:=[];deferred:=[];defer_log:=false;filter_log:=false;retain_clear:=false;retained_clear:=None;
 Real_table.clear nsys;Real_table.clear strings;Real_table.clear memory
let process pid={process_state={Process.proc_pid=pid;proc_fds=Real_table.create 8}}
let thread p={proc=p;tid=41;arguments=[|7;1;4;32;64;0|]}
let install p number kind path=let fd={obj={k=kind;opath=path}}in Real_table.replace p.process_state.Process.proc_fds number fd;fd
