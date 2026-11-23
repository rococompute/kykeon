(* Frozen initial Main.start body from d8c3bb9, with fake platform primitives. *)
open Lwt.Infix
exception Fault
let events=ref[] and calls=ref 0 and failure=ref None and failure_kind=ref 0
let context=Lwt.new_key()
type info={sector_size:int;size_sectors:int64}
type disk={sector:int;size:int;read_sectors:int->int->unit Lwt.t}
type workspace={host:string;port:int;token:string;root:string;mutable fetched:bool}
let initial_clock()=0.
let real_s()=123.
let network=ref None and allowed=ref(-1) and clock=ref initial_clock and trace_state=ref false and current_disk:disk option ref=ref None
let state()= !network,!allowed,(!clock==real_s),!trace_state,Option.map(fun d->d.sector,d.size)!current_disk
let emit name=
 events:=(Printf.sprintf "%d:%s:%s"(Option.value~default:(-1)(Lwt.get context))name(String.escaped(Marshal.to_string(state())[])))::!events;
 let n= !calls in incr calls;if Some n= !failure then match !failure_kind with 0->raise Fault|1->failwith "setup injected"|_->invalid_arg "setup injected"
type operations=(int,int,info,disk,workspace,int,string)Boot_setup_adapter.operations
let effects:operations option ref=ref None
let ops()=Option.get !effects
let reset ?fault ?(kind=0)()=
 events:=[];calls:=0;failure:=fault;failure_kind:=kind;network:=None;allowed:=(-1);clock:=initial_clock;trace_state:=false;current_disk:=None
module Int64=struct
 include Int64
 let to_int n=emit("narrow:"^Int64.to_string n);Int64.to_int n
 let of_int n=emit("widen:"^string_of_int n);Int64.of_int n
end
module N=struct let make _=(ops()).network() end
module B=struct
 let get_info _=(ops()).info()
 let read _ index buffers=match buffers with [buffer]->(ops()).read(Stdlib.Int64.to_int index)buffer|_->assert false
 let pp_error formatter error=emit("format-error:"^error);Fmt.string formatter error
end
module Lx=struct
 module Net=struct let stack=network let allowed=allowed end
 module Mem=struct let init()=(ops()).memory() end
 module Vfs=struct let now=clock let disk=current_disk end
 module Kernel=struct let real_s=real_s let trace=trace_state end
 module Blk=struct let v ~sector ~size reader=(ops()).disk sector size reader end
 module Tar=struct let load disk=(ops()).mount disk end
 module Stubs=struct let install()=(ops()).stubs() end
 module Workspace=struct
  let create ~host ~port ~token ~root=(ops()).create_workspace host port token root
  let fetch workspace=(ops()).fetch workspace
 end
end
let allow()=(ops()).allow()
let egress_policy entries=(ops()).egress entries
let trace()=(ops()).trace()
let lay_down_system()=(ops()).system()
let workspace_backend()=(ops()).backend()
let workspace_root()=(ops()).root()
let workspace_token()=(ops()).token()
let start b s finish=
    Lx.Net.stack := Some (N.make s);
    Lx.Net.allowed := egress_policy (allow ());
    Lx.Mem.init ();
    Lx.Vfs.now := Lx.Kernel.real_s;
    Lx.Kernel.trace := trace ();
    B.get_info b >>= fun info ->
    let sector = info.sector_size in
    let size = Int64.to_int info.size_sectors * sector in
    let read_sectors s buf =
      B.read b (Int64.of_int s) [ buf ] >>= function
      | Ok () -> Lwt.return_unit
      | Error e -> Lwt.fail_with (Fmt.str "rootfs read: %a" B.pp_error e)
    in
    let disk = Lx.Blk.v ~sector ~size read_sectors in
    Lx.Vfs.disk := Some disk;
    Lx.Tar.load disk >>= fun n ->
    lay_down_system ();
    Lx.Stubs.install () >>= fun () ->
    (if workspace_backend () = "" then Lwt.return_none else
       let host,port = match String.split_on_char ':' (workspace_backend ()) with
         | [host;port] -> host,int_of_string port | _ -> failwith "workspace-backend requires IPv4:port" in
       let workspace=Lx.Workspace.create ~host ~port ~token:(workspace_token ()) ~root:(workspace_root ()) in
       (* The backend only stores the workspace: files at boot, a checkpoint at
          exit. Every command runs here; nothing is delegated to the host. *)
       Lx.Workspace.fetch workspace >|= fun () -> Some workspace) >>= fun workspace ->
    finish size n workspace
