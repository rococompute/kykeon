(* Frozen layout helper from d8c3bb9; wrapped VFS primitives observe real host VFS. *)
exception Fault
let events=ref [] and calls=ref 0 and after=ref None and fault_kind=ref 0
let emit text=events:=text::!events;let n= !calls in incr calls;
 if Some n= !after then match !fault_kind with 0->raise Fault|1->failwith "layout injected"|_->invalid_arg "layout injected"
let kind_text=function Vfs.Chr n->"chr:"^n|Vfs.Symlink n->"link:"^n|Vfs.Builtin n->"builtin:"^n|Vfs.Dir _->"dir"|Vfs.File _->"file"
module Raw_vfs=Vfs
module Observed_vfs=struct
 include Vfs
 let mkdir_p path=emit("mkdir:"^path);Raw_vfs.mkdir_p path
 let mk kind mode=emit(Printf.sprintf "make:%s:%d"(kind_text kind)mode);Raw_vfs.mk kind mode
 let install path node=emit(Printf.sprintf "install:%s:%d"path node.ino);Raw_vfs.install path node
 let lookup ~cwd path=emit("lookup:"^cwd^":"^path);Raw_vfs.lookup ~cwd path
 let write_file path text=emit("write:"^path^":"^text);Raw_vfs.write_file path text
end
module Filename=struct let dirname path=emit("dirname:"^path);Filename.dirname path end
module Make(Inputs:sig val builtins:string list val broker:unit->string val nameserver:unit->string end)=struct
 let broker=Inputs.broker let nameserver=Inputs.nameserver
 module Lx=struct module Vfs=Observed_vfs module Shell=Inputs end
let lay_down_system () =
  let open Lx in
  let chr name = Vfs.mk (Chr name) 0o666 in
  List.iter (fun d -> ignore (Vfs.mkdir_p d)) [ "/dev"; "/etc"; "/tmp"; "/home/agent"; "/bin"; "/usr/bin"; "/proc"; "/sys"; "/var/tmp"; "/root" ];
  (Vfs.mkdir_p "/tmp").mode <- 0o1777;
  List.iter (fun n -> Vfs.install ("/dev/" ^ n) (chr n)) [ "null"; "zero"; "urandom"; "random"; "tty" ];
  let ifmissing path f = if Vfs.lookup ~cwd:"/" path = None then f path in
  ifmissing "/etc/passwd" (fun p -> Vfs.write_file p "root:x:0:0:root:/root:/bin/sh\nagent:x:1000:1000:agent:/home/agent:/bin/bash\n");
  ifmissing "/etc/group" (fun p -> Vfs.write_file p "root:x:0:\nagent:x:1000:\n");
  ifmissing "/etc/hosts" (fun p ->
      Vfs.write_file p ("127.0.0.1 localhost\n" ^ if broker () = "" then "" else broker () ^ " broker.internal\n"));
  ifmissing "/etc/hostname" (fun p -> Vfs.write_file p "mirage\n");
  (* UTC, named the ways Linux programs look for it (Muse's cron reads the
     /etc/localtime link) *)
  ifmissing "/etc/timezone" (fun p -> Vfs.write_file p "Etc/UTC\n");
  let utc = "TZif\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\001\000\000\000\004\000\000\000\000\000\000UTC\000" (* a TZif v1 file: UTC, no transitions *) in
  List.iter (fun p -> ifmissing p (fun p -> ignore (Vfs.mkdir_p (Filename.dirname p)); Vfs.write_file p utc)) [ "/usr/share/zoneinfo/UTC"; "/usr/share/zoneinfo/Etc/UTC" ];
  ifmissing "/etc/localtime" (fun p -> Vfs.install p (Vfs.mk (Symlink "/usr/share/zoneinfo/Etc/UTC") 0o777));
  ifmissing "/etc/resolv.conf" (fun p -> Vfs.write_file p ("nameserver " ^ nameserver () ^ "\noptions timeout:2 attempts:2\n"));
  ifmissing "/etc/os-release" (fun p -> Vfs.write_file p "NAME=\"kykeon\"\nID=kykeon\nPRETTY_NAME=\"kykeon (MirageOS unikernel)\"\n");
  (* the dummy shell and its commands *)
  List.iter
    (fun name ->
      List.iter (fun dir -> ifmissing (dir ^ "/" ^ name) (fun p -> Vfs.install p (Vfs.mk (Builtin name) 0o755))) [ "/bin"; "/usr/bin" ])
    Shell.builtins

end
