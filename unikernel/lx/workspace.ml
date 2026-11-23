(* Optional, storage-neutral workspace transport: fetch the files at boot,
   checkpoint them at exit. It never runs commands; every command stays in the
   unikernel. No storage implementation is selected here.
   See docs/WORKSPACE-PROTOCOL.md. *)
let limit = Workspace_protocol.frame_limit
let put_int = Workspace_protocol_adapter.put_int
let encode = Workspace_protocol_adapter.encode
let decode = Workspace_protocol_adapter.decode
let parts = Workspace_protocol_adapter.parts
type entry = Workspace_protocol.entry = {path:string;mode:int;data:string option}
let entries = Workspace_protocol_adapter.entries
(* Version-control state at the top of the workspace (the guest's jj repo,
   colocated with git) stays in the guest: snapshots leave it out and
   applying the host's tree keeps it. *)
let guest_only = Workspace_apply.guest_only
let snapshot root = Workspace_snapshot_adapter.snapshot {
  guest_only;lookup=Vfs.lookup ~follow:false ~cwd:"/";
  kind=(fun node -> match node.Vfs.kind with Vfs.Dir table -> Workspace_snapshot.Directory table |Vfs.File _ -> Workspace_snapshot.File |_->Workspace_snapshot.Other);
  fold=(fun table callback before -> Hashtbl.fold (fun name _ acc -> callback name acc) table before);
  sort=List.sort String.compare;find=Hashtbl.find;size=Vfs.size;read=Vfs.read_string;
  mode=(fun node -> node.Vfs.mode);length=String.length;print=string_of_int;encode;
} root

let apply root bytes = Workspace_apply_adapter.apply {
  parse=entries;parts;entry_path=(fun entry -> entry.path);entry_mode=(fun entry -> entry.mode);entry_data=(fun entry -> entry.data);
  allocate=Hashtbl.create;make_directory=(fun table mode -> Vfs.mk (Vfs.Dir table) mode);
  kind=(fun node -> let kind=node.Vfs.kind in kind,(match kind with Vfs.Dir table -> Workspace_apply.Directory table |_->Workspace_apply.Other));
  mode=(fun node -> node.Vfs.mode);set_mode=(fun node mode -> node.Vfs.mode <- mode);
  set_kind=(fun node kind -> node.Vfs.kind <- kind);now=(fun () -> !Vfs.now ());set_time=(fun node time -> node.Vfs.mtime <- time);
  entries=Vfs.entries;find=Hashtbl.find_opt;member=Hashtbl.mem;add=Hashtbl.add;
  add_file=Vfs.add;remove=Hashtbl.remove;new_file=(fun mode data -> Vfs.new_file ~mode data);
  lookup=Vfs.lookup ~follow:false ~cwd:"/";install=Vfs.install;
  fold=(fun table callback before -> Hashtbl.fold (fun name _ acc -> callback name acc) table before);
  iter=(fun table callback -> Hashtbl.iter callback table);
} root bytes

type t={host:string;port:int;token:string;root:string;lock:Lwt_mutex.t}
let exchange_operations () = {
  Workspace_exchange_adapter.port=(fun workspace -> workspace.port);host=(fun workspace -> workspace.host);
  allowed=(fun host port -> !Net.allowed host port);stack=(fun () -> !Net.stack);
  connect=(fun stack host port -> stack.Net.connect host port);cleanup=(fun flow -> flow.Net.close);
  encode;create=Buffer.create;length=String.length;put=put_int;contents=Buffer.contents;
  write=(fun flow text -> flow.Net.write text);read=(fun flow -> flow.Net.read ());
  substring=String.sub;get=String.get;byte_value=Char.code;decode;
}
let exchange workspace fields = Workspace_exchange_adapter.run (exchange_operations ()) workspace fields

let control_operations () = {
  Workspace_control_adapter.create_lock=Lwt_mutex.create;normalize=Vfs.normalize ~cwd:"/";
  make=(fun host port token root lock -> {host;port;token;root;lock});
  sleep=(fun ns -> Mirage_sleep.ns (Int64.of_int ns));exchange;pick=Lwt.pick;
  token=(fun workspace -> workspace.token);root=(fun workspace -> workspace.root);lock=(fun workspace -> workspace.lock);
  apply;snapshot;with_lock=Lwt_mutex.with_lock;
}
let create ~host ~port ~token ~root = Workspace_control_adapter.create (control_operations ()) host port token root
let call workspace fields = Workspace_control_adapter.run_call (control_operations ()) workspace fields
let fetch workspace = Workspace_control_adapter.run_fetch (control_operations ()) workspace
let checkpoint workspace = Workspace_control_adapter.run_checkpoint (control_operations ()) workspace
