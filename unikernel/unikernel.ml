(* Boot: mount the rootfs tar, lay down the dummy system (devices, /etc,
   the dummy shell's commands), then exec the agent CLI as PID 1 on an
   emulated terminal, and drive that terminal from a key script. *)

open Lwt.Infix
open Cmdliner

(* Source selects each next schema, while the original native declarations
   publish the exact registered getter before the following callback runs. *)
let boot_arguments =
  (* Original enum occurrence: preserve its shared list and pair cells across
     module initializations. Source owns its schema/default/order contract. *)
  let console_occurrence=[("raw",`Raw);("screen",`Screen);("quiet",`Quiet)]in
  let module B = Lx.Boot_arguments in
  Lx.Boot_arguments_adapter.create {
    string_option=(fun spec -> let metadata=spec.B.string_info in
      Mirage_runtime.register_arg Arg.(value & opt string spec.B.string_default & info metadata.B.option_names ?doc:metadata.B.option_doc));
    strings_option=(fun spec -> let metadata=spec.B.strings_info in
      Mirage_runtime.register_arg Arg.(value & opt_all string spec.B.strings_default & info metadata.B.option_names ?doc:metadata.B.option_doc));
    integer_option=(fun spec -> let metadata=spec.B.integer_info in
      Mirage_runtime.register_arg Arg.(value & opt int spec.B.integer_default & info metadata.B.option_names ?doc:metadata.B.option_doc));
    flag_false=(fun metadata ->
      Mirage_runtime.register_arg Arg.(value & flag & info metadata.B.option_names ?doc:metadata.B.option_doc));
    console_option=(fun spec -> let metadata=spec.B.console_info in
      Mirage_runtime.register_arg Arg.(value & opt (enum spec.B.console_values) spec.B.console_default & info metadata.B.option_names ?doc:metadata.B.option_doc));
  } ~raw:`Raw ~screen:`Screen ~quiet:`Quiet ~console_values:console_occurrence

let cmd = Lx.Boot_arguments_adapter.string boot_arguments
let envs = Lx.Boot_arguments_adapter.strings boot_arguments
let cwd = Lx.Boot_arguments_adapter.string boot_arguments
let rows = Lx.Boot_arguments_adapter.integer boot_arguments
let cols = Lx.Boot_arguments_adapter.integer boot_arguments
let keys = Lx.Boot_arguments_adapter.string boot_arguments
let console = Lx.Boot_arguments_adapter.console boot_arguments
let nameserver = Lx.Boot_arguments_adapter.string boot_arguments
let broker = Lx.Boot_arguments_adapter.string boot_arguments
let trace = Lx.Boot_arguments_adapter.flag boot_arguments
let dumps = Lx.Boot_arguments_adapter.strings boot_arguments
let timeout = Lx.Boot_arguments_adapter.integer boot_arguments
let stdin_null = Lx.Boot_arguments_adapter.flag boot_arguments
let workspace_backend = Lx.Boot_arguments_adapter.string boot_arguments
let workspace_token = Lx.Boot_arguments_adapter.string boot_arguments
let jj_init = Lx.Boot_arguments_adapter.string boot_arguments
let workspace_root = Lx.Boot_arguments_adapter.string boot_arguments

(* split a command line like sh: single and double quotes, and backslash
   escapes outside single quotes (so 'it'\''s' works) *)
let words = Lx.Boot_policy.words_with Lx.Boot_policy.native_strings
let default_env = Lx.Boot_policy.default_env
let merge_env = Lx.Boot_policy.merge_env Lx.Boot_policy.native_strings

let lay_down_system () = Lx.Boot_layout.run {
  mkdir_node=Lx.Vfs.mkdir_p;change_mode=(fun node mode -> node.Lx.Vfs.mode <- mode);
  make_node=(fun kind mode -> Lx.Vfs.mk (match kind with
    |Lx.Boot_layout.Character name -> Lx.Vfs.Chr name
    |Lx.Boot_layout.Symbolic_link target -> Lx.Vfs.Symlink target
    |Lx.Boot_layout.Builtin name -> Lx.Vfs.Builtin name) mode);
  install_node=Lx.Vfs.install;lookup_node=Lx.Vfs.lookup ~cwd:"/";write_file=Lx.Vfs.write_file;
  read_broker=broker;read_nameserver=nameserver;parent_path=Filename.dirname;
} Lx.Shell.builtins

let key_name = Lx.Boot_policy.key_name
let unescape = Lx.Boot_policy.unescape_with Lx.Boot_policy.native_strings

let show_screen tty label = Lx.Boot_screen_adapter.show {
  screen=(fun () -> Lx.Tty.screen_text tty);write=Lx.Guest.console_write;
} label

(* The terminal driver: types into the agent's tty on a script. *)
let drive tty script = Lx.Boot_policy.drive_with Lx.Boot_policy.native_strings {
  sleep=(fun ms -> Mirage_sleep.ns (Duration.of_ms ms));
  type_=(Lx.Tty.type_ tty);screen=(fun () -> show_screen tty "driver");
  contains=(Lx.Tty.screen_contains tty);
  unknown=(fun step -> Logs.warn (fun m -> m "driver: unknown step %S" step));
} script

let allow = Lx.Boot_arguments_adapter.strings boot_arguments

module Net_of (S : Tcpip.Stack.V4V6) = struct
  let make s : Lx.Net.t = Lx.Boot_network.make {
    Lx.Boot_network.address=Ipaddr.of_string_exn;address_text=Ipaddr.to_string;
    to_buffer=Cstruct.of_string;to_text=Cstruct.to_string;
    tcp=(fun () -> S.tcp s);connect=S.TCP.create_connection;
    read=S.TCP.read;write=S.TCP.write;close=S.TCP.close;
    error=Fmt.to_to_string S.TCP.pp_error;write_error=Fmt.to_to_string S.TCP.pp_write_error;
    udp=(fun () -> S.udp s);
    send=(fun stack source address port buffer -> S.UDP.write ~src_port:source ~dst:address ~dst_port:port stack buffer);
    listen=(fun stack port callback -> S.UDP.listen stack ~port (fun ~src ~dst:_ ~src_port buffer -> callback src src_port buffer));
    ip=(fun () -> S.ip s);prefixes=S.IP.configured_ips;prefix_address=Ipaddr.Prefix.address;
  }
end

let egress_policy entries = Lx.Boot_policy.egress_policy_with Lx.Boot_policy.native_strings {
  Lx.Boot_policy.parse_prefix=Ipaddr.V4.Prefix.of_string_exn;
  parse_address=(fun text -> match Ipaddr.V4.of_string text with Ok address -> Some address | Error _ -> None);
  prefix_contains=Ipaddr.V4.Prefix.mem;
} entries

module Main (B : Mirage_block.S) (S : Tcpip.Stack.V4V6) = struct
  module N = Net_of (S)

  let start b s =
    let operations = {
      Lx.Boot_setup.network=(fun () -> N.make s);
      install_network=(fun network -> Lx.Net.stack := Some network);allow;egress=egress_policy;
      install_allowed=(fun allowed -> Lx.Net.allowed := allowed);memory=Lx.Mem.init;
      clock=(fun () -> Lx.Vfs.now := Lx.Kernel.real_s);trace;
      install_trace=(fun trace -> Lx.Kernel.trace := trace);info=(fun () -> B.get_info b);
      sector=(fun info -> info.Mirage_block.sector_size);
      sectors=(fun info -> Int64.to_int info.Mirage_block.size_sectors);
      read=(fun index buffer -> B.read b (Int64.of_int index) [buffer]);
      format_error=(fun error -> Fmt.str "rootfs read: %a" B.pp_error error);
      disk=(fun sector size reader -> Lx.Blk.v ~sector ~size reader);
      install_disk=(fun disk -> Lx.Vfs.disk := Some disk);mount=Lx.Tar.load;
      system=lay_down_system;stubs=Lx.Stubs.install;backend=workspace_backend;
      backend_parts=String.split_on_char ':';integer=int_of_string;root=workspace_root;token=workspace_token;
      create_workspace=(fun host port token root -> Lx.Workspace.create ~host ~port ~token ~root);
      fetch=Lx.Workspace.fetch;
    } in
    Lx.Boot_setup.run operations (fun size n workspace ->
    let env = merge_env default_env (envs ()) in
    (* the workspace as a jj repository: jj st and jj diff then show what the
       agent changed since the run began *)
    Lx.Boot_jj.run {
      setting=jj_init;lookup=Lx.Vfs.lookup ~cwd:"/";clock=Lx.Kernel.mono_ns;
      run_program=(fun cwd env argv -> Lx.Kernel.run_program ~cwd ~env argv);
      missing=(fun dir -> Logs.warn (fun m -> m "--jj-init %s: no /usr/bin/jj" dir));
      failed=(fun dir rc error -> Logs.warn (fun m -> m "--jj-init %s: jj exited %d: %s" dir rc (String.trim error)));
      ready=(fun dir start -> Logs.info (fun m -> m "jj repository at %s (%.2fs)" dir (float_of_int (Lx.Kernel.mono_ns () - start) /. 1e9)));
    } env
    >>= fun () ->
    let module R = Lx.Boot_run in
    let operations = {
      Lx.Boot_run.image_end=(fun () -> snd (Lx.Guest.image_bounds ()));
      summary=(fun n size img_end -> Logs.info (fun m -> m "rootfs: %d entries, %d MiB; guest memory %#x-%#x (%d MiB free); unikernel ends at %#x"
        n (size lsr 20) Lx.Mem.lo !Lx.Mem.hi (Lx.Mem.total_free () lsr 20) img_end));
      cols;rows;terminal=(fun rows cols -> Lx.Tty.create ~rows ~cols ());
      notify=(fun tty -> tty.Lx.Tty.on_change <- Lx.Kernel.notify);
      console=(fun () -> match console () with `Raw -> R.Console_raw | `Screen -> R.Console_screen | `Quiet -> R.Console_quiet);
      raw_output=(fun tty -> tty.Lx.Tty.on_output <- Lx.Guest.console_write);
      command=cmd;words;log_exec=(fun argv -> Logs.info (fun m -> m "exec %s" (String.concat " " argv)));
      now=Lx.Kernel.mono_ns;async=Lwt.async;sleep_ms=(fun ms -> Mirage_sleep.ns (Duration.of_ms ms));keys;drive;
      stdin_null;cwd;init=(fun tty argv env cwd stdin_null -> Lx.Kernel.start_init ~argv ~env ~cwd ~tty ~stdin_null);
      timeout;sleep_seconds=(fun seconds -> Mirage_sleep.ns (Duration.of_sec seconds));pick=Lwt.pick;
      elapsed=(fun start now -> float_of_int (now - start) /. 1e9);
      show_final=(fun tty -> show_screen tty "final");
      log_exit=(fun code dt -> Logs.info (fun m -> m "agent exited with status %d after %.2fs and %d system calls" code dt !Lx.Kernel.syscalls));
      log_timeout=(fun dt -> Logs.info (fun m -> m "timeout after %.2fs and %d system calls" dt !Lx.Kernel.syscalls));
      checkpoint=Lx.Workspace.checkpoint;
      checkpoint_error=(fun e -> Logs.err (fun m -> m "workspace checkpoint failed: %s" (Printexc.to_string e)));
      dump_paths=dumps;lookup=(fun path -> Lx.Vfs.lookup ~cwd:"/" path);
      kind=(fun node -> match node.Lx.Vfs.kind with File _ -> R.Node_file | Dir h -> R.Node_directory h | _ -> R.Node_other);
      read=Lx.Vfs.read_string;entries=(fun h -> Hashtbl.fold (fun k _ acc -> k :: acc) h []);sort=List.sort compare;
      dump_file=(fun path text -> Logs.info (fun m -> m "----- dump %s (%d bytes) -----" path (String.length text)));
      console_write=Lx.Guest.console_write;
      dump_missing=(fun path -> Logs.info (fun m -> m "dump %s: nothing there" path));exit;
    } in
    Lx.Boot_run.run operations size n env workspace)
end
