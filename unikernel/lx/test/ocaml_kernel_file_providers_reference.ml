let sysio_effects th arg = {
  Sysio_runtime.NativeBindings.arg;descriptor=get_fd;object_=(fun (fd:fd)->fd.obj);
  view=(fun object_->match object_.k with
    |Reg node->Sysio.Object_regular node|Dirh(node,snapshot)->Sysio.Object_directory(node,snapshot)
    |Null->Sysio.Object_null|Zero->Sysio.Object_zero|Rand->Sysio.Object_random|_->Sysio.Object_other);
  position=(fun object_->object_.pos);assign_position=(fun object_ position->object_.pos<-position);
  peek=Guest.peek;trace=(fun()-> !trace);pid=(fun process->process.process_state.Process.proc_pid);
  length=String.length;substring=String.sub;
  log=(fun render->Log.info(fun m->let pid,text=render()in m "[%d] stderr: %S" pid text));
  read=(fun object_ address length->obj_read th object_ address length);
  write=(fun object_ data->obj_write th object_ data);
  pread=Vfs.pread_guest;bytes=Bytes.of_string;
  pwrite=(fun node offset data count->Vfs.write_bytes node offset data 0 count);
  inode=(fun node->node.Vfs.ino);dtype=Vfs.dtype;shared=(Hashtbl.mem shared_maps);mirror=sysio_mirror_effects;
  snapshot_get=( ! );snapshot_set=(fun snapshot entries->snapshot:=Some entries);
  entries=Vfs.entries;fold=Hashtbl.fold;sort=(List.sort compare);
  array_new=Array.of_list;array_length=Array.length;array_get=Array.get;
  slot_new=(fun()->ref None);slot_get=( ! );slot_set=(fun slot buffer->slot:=Some buffer);
  buffer_new=Buffer.create;buffer_add=Buffer.add_string;buffer_contents=Buffer.contents;
  read64=Guest.get_u64;zero=(fun address length->Guest.memset address 0 length);
  store64=Guest.set_u64;store16=Guest.set_u16;store32=Guest.set_u32;
  char=(fun address value->Guest.poke address (String.make 1 (Char.chr value)));poke=Guest.poke;
  pipe_buffer=Buffer.create;
  pipe_new=(fun pbuf readers writers pgen->{pbuf;readers;writers;pgen});
  pipe_object=(fun pipe writer flags->mkobj ~fl:flags (if writer then PipeW pipe else PipeR pipe));
  install=(fun cloexec process object_->install_fd ~cloexec process object_);
}

module Filesystem_runtime = Kernel_filesystem.NativeBindings
let filesystem_native = {
  Filesystem.parse_int=int_of_string_opt; length=String.length; substring=String.sub; basename=Filename.basename;
  sort_ranges=(fun compare ranges -> List.sort compare ranges);
  render_map=(fun low high suffix -> Printf.sprintf "%012x-%012x rwxp 00000000 00:00 0%s\n" low high suffix);
  render_stat=(fun pid name parent group last_group -> Printf.sprintf "%d (%s) R %d %d %d 0 -1 0 0 0 0 0 0 0 0 0 20 0 1 0 0 0 0\n" pid name parent group last_group);
  time_zero=0.
}
let filesystem_effects = {
  Filesystem_runtime.text=(fun p -> function Filesystem.Process_cwd -> p.process_state.Process.proc_cwd | Filesystem.Process_exe -> p.process_state.Process.proc_exe);
  texts=(fun p -> function Filesystem.Process_cmdline -> p.process_state.Process.proc_cmdline | Filesystem.Process_env -> p.process_state.Process.proc_env);
  word=(fun p -> function Filesystem.Process_pid -> p.process_state.Process.proc_pid | Filesystem.Process_ppid -> p.process_state.Process.proc_ppid
    | Filesystem.Process_pgid -> p.process_state.Process.proc_pgid | Filesystem.Process_umask -> p.process_state.Process.proc_umask);
  ranges=(fun p files -> if files then p.process_state.Process.proc_fmaps else p.process_state.Process.proc_maps);
  threads=(fun p -> p.process_state.Process.proc_threads); sp=(fun th -> reg th Guest.r_sp);
  fd=(fun p number -> Option.map (fun f -> f.obj) (get_fd p number));
  view=(fun o -> {Filesystem.object_path=o.opath; object_type=(match o.k with
    | Reg n -> Filesystem.Object_regular n | Dirh (n,_) -> Filesystem.Object_directory n
    | Tty _ -> Filesystem.Object_terminal | Null | Zero | Rand -> Filesystem.Object_character
    | PipeR _ | PipeW _ -> Filesystem.Object_pipe | Sockpair _ | Sock _ -> Filesystem.Object_socket | _ -> Filesystem.Object_other)});
  node=(fun n -> match n.Vfs.kind with Dir d -> Filesystem.Node_directory d | Chr name -> Filesystem.Node_character name
    | Symlink target -> Filesystem.Node_symlink target | _ -> Filesystem.Node_other);
  node_time=(fun n -> n.Vfs.mtime); node_ino=(fun n -> n.Vfs.ino); node_mode=(fun n -> n.Vfs.mode); node_size=Vfs.size; node_type=Vfs.s_ifmt;
  normalize=Vfs.normalize;
  resolve=(fun follow cwd path -> try Ok (Vfs.resolve ~follow ~cwd path) with Vfs.Err error -> Error error);
  parent=(fun cwd path -> try Ok (Vfs.parent ~cwd path) with Vfs.Err error -> Error error);
  file=(fun mode contents -> Vfs.new_file ?mode contents);
  make=(fun flags path kind -> mkobj ~fl:flags ~path (match kind with
    | Filesystem.Make_regular node -> Reg node | Filesystem.Make_directory node -> Dirh (node,ref None)
    | Filesystem.Make_terminal terminal -> Tty terminal | Filesystem.Make_null -> Kernel_objects.null_kind | Filesystem.Make_zero -> Zero | Filesystem.Make_random -> Rand));
  console=(fun () -> !console_tty); add=Vfs.add;
  arg=(fun _ -> assert false); path_arg=(fun _ -> assert false);
  lookup=(fun follow cwd path -> Vfs.lookup ~follow ~cwd path);
  directory=(fun mode -> Vfs.mk (Dir (Hashtbl.create 8)) mode); symlink=(fun target mode -> Vfs.mk (Symlink target) mode);
  entries=Vfs.entries; find=Hashtbl.find_opt; table_length=Hashtbl.length; remove=Hashtbl.remove;
  now=real_s; mtime=(fun node time -> node.Vfs.mtime <- time);
  set_cwd=(fun p cwd -> p.process_state <- Process.with_cwd p.process_state cwd);
  install=(fun p obj cloexec -> install_fd ~cloexec p obj);
  poke=Guest.poke; zero=(fun address size -> Guest.memset address 0 size); write64=Guest.set_u64;
  write_stat=(fun legacy address value ->
    apply_abi_writes (fun () -> int_of_float value.Filesystem.stat_time)
      ((if legacy then Abi.stat_plan else Abi.statx_plan) address value.Filesystem.stat_mode value.Filesystem.stat_ino value.Filesystem.stat_size value.Filesystem.stat_device));
  truncate=Vfs.truncate
}
