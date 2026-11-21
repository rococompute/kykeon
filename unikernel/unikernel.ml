(* Boot: mount the rootfs tar, lay down the dummy system (devices, /etc,
   the dummy shell's commands), then exec the agent CLI as PID 1 on an
   emulated terminal, and drive that terminal from a key script. *)

open Lwt.Infix
open Cmdliner

let cmd =
  Mirage_runtime.register_arg
    Arg.(value & opt string "/bin/sh -c 'echo hello from the dummy shell; ls /'" & info [ "cmd" ] ~doc:"Command line of the agent (PID 1).")

let envs = Mirage_runtime.register_arg Arg.(value & opt_all string [] & info [ "env" ] ~doc:"KEY=VALUE for the agent's environment.")
let cwd = Mirage_runtime.register_arg Arg.(value & opt string "/home/agent" & info [ "cwd" ])
let rows = Mirage_runtime.register_arg Arg.(value & opt int 40 & info [ "rows" ])
let cols = Mirage_runtime.register_arg Arg.(value & opt int 120 & info [ "cols" ])

let keys =
  Mirage_runtime.register_arg
    Arg.(value & opt string "" & info [ "keys" ] ~doc:"Key script: steps separated by ';;' (sleep MS | type TEXT | key NAME | wait TEXT | screen).")

let console =
  Mirage_runtime.register_arg
    Arg.(value & opt (enum [ ("raw", `Raw); ("screen", `Screen); ("quiet", `Quiet) ]) `Raw & info [ "console" ] ~doc:"raw: forward the tty to the console; screen: print the final screen; quiet: neither.")

let nameserver = Mirage_runtime.register_arg Arg.(value & opt string "1.1.1.1" & info [ "nameserver" ] ~doc:"Written to /etc/resolv.conf.")
let broker =
  Mirage_runtime.register_arg
    Arg.(value & opt string "" & info [ "broker" ] ~doc:"IP of the host auth broker; published as broker.internal in /etc/hosts.")

let trace = Mirage_runtime.register_arg Arg.(value & flag & info [ "trace" ] ~doc:"Log every system call.")
let dumps = Mirage_runtime.register_arg Arg.(value & opt_all string [] & info [ "dump" ] ~doc:"At the end of the run, print the files under PATH (the agent's own logs, say).")
let timeout = Mirage_runtime.register_arg Arg.(value & opt int 0 & info [ "timeout" ] ~doc:"Stop after N seconds (0: never).")
let stdin_null = Mirage_runtime.register_arg Arg.(value & flag & info [ "stdin-null" ] ~doc:"Use /dev/null for initial stdin (noninteractive turns); default retains terminal input.")
let workspace_backend = Mirage_runtime.register_arg Arg.(value & opt string "" & info [ "workspace-backend" ] ~doc:"Optional IPv4:port workspace/action backend; default retains local storage and command stubs.")
let workspace_token = Mirage_runtime.register_arg Arg.(value & opt string "" & info [ "workspace-token" ] ~doc:"Capability for the optional workspace backend.")
let jj_init = Mirage_runtime.register_arg Arg.(value & opt string "" & info [ "jj-init" ] ~doc:"Before the agent starts, make DIR (the workspace) a jj repository colocated with git, its files committed as the run's starting point, unless it already is one. Needs /usr/bin/jj.")
let workspace_root = Mirage_runtime.register_arg Arg.(value & opt string "/home/agent/work" & info [ "workspace-root" ] ~doc:"Guest subtree managed by the optional backend.")

(* split a command line like sh: single and double quotes, and backslash
   escapes outside single quotes (so 'it'\''s' works) *)
let words s =
  let out = ref [] and b = Buffer.create 32 and have = ref false and q = ref None and esc = ref false in
  String.iter
    (fun c ->
      match (!q, c) with
      | _, c when !esc -> Buffer.add_char b c; have := true; esc := false
      | (None | Some '"'), '\\' -> esc := true; have := true
      | None, (' ' | '\t') -> if !have then (out := Buffer.contents b :: !out; Buffer.clear b; have := false)
      | None, ('\'' | '"') -> q := Some c; have := true
      | Some q', c when c = q' -> q := None
      | _, c -> Buffer.add_char b c; have := true)
    s;
  if !have then out := Buffer.contents b :: !out;
  List.rev !out

let default_env =
  [ "HOME=/home/agent"; "USER=agent"; "LOGNAME=agent"; "SHELL=/bin/bash";
    "PATH=/usr/local/bin:/usr/bin:/bin"; "TERM=xterm-256color"; "COLORTERM=truecolor";
    "LANG=C.UTF-8"; "TMPDIR=/tmp"; "TZ=UTC" ]

let merge_env base extra =
  let key e = match String.index_opt e '=' with Some i -> String.sub e 0 i | None -> e in
  let extra_keys = List.map key extra in
  List.filter (fun e -> not (List.mem (key e) extra_keys)) base @ extra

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

let key_name = function
  | "enter" -> "\r" | "tab" -> "\t" | "esc" -> "\027" | "backspace" -> "\127"
  | "up" -> "\027[A" | "down" -> "\027[B" | "right" -> "\027[C" | "left" -> "\027[D"
  | "ctrl-c" -> "\003" | "ctrl-d" -> "\004" | s -> s

let unescape s =
  let b = Buffer.create (String.length s) in
  let n = String.length s in
  let rec go i =
    if i < n then
      if s.[i] = '\\' && i + 1 < n then (
        (match s.[i + 1] with 'n' -> Buffer.add_char b '\n' | 'r' -> Buffer.add_char b '\r' | 't' -> Buffer.add_char b '\t' | 'e' -> Buffer.add_char b '\027' | c -> Buffer.add_char b c);
        go (i + 2))
      else (Buffer.add_char b s.[i]; go (i + 1))
  in
  go 0;
  Buffer.contents b

let show_screen tty label =
  let text = Lx.Tty.screen_text tty in
  Lx.Guest.console_write (Printf.sprintf "\r\n----- screen (%s) -----\r\n%s----- end of screen -----\r\n" label
    (String.concat "\r\n" (String.split_on_char '\n' text)))

(* The terminal driver: types into the agent's tty on a script. *)
let drive tty script =
  let steps = List.filter (( <> ) "") (List.map String.trim (Str_split.split script)) in
  Lwt_list.iter_s
    (fun step ->
      let verb, arg = match String.index_opt step ' ' with Some i -> (String.sub step 0 i, String.sub step (i + 1) (String.length step - i - 1)) | None -> (step, "") in
      match verb with
      | "sleep" -> Mirage_sleep.ns (Duration.of_ms (int_of_string arg))
      | "type" -> Lx.Tty.type_ tty (unescape arg); Lwt.return_unit
      | "key" -> Lx.Tty.type_ tty (key_name arg); Lwt.return_unit
      | "screen" -> show_screen tty "driver"; Lwt.return_unit
      | "wait" ->
          let rec poll n =
            if Lx.Tty.screen_contains tty arg || n = 0 then Lwt.return_unit
            else Mirage_sleep.ns (Duration.of_ms 100) >>= fun () -> poll (n - 1)
          in
          poll 600
      | _ -> Logs.warn (fun m -> m "driver: unknown step %S" step); Lwt.return_unit)
    steps


let allow =
  Mirage_runtime.register_arg
    Arg.(value & opt_all string [] & info [ "allow" ] ~doc:"Egress allow-list entry IP[:PORT] (default: allow all). The host's solo5-vmnet --allow should match.")

module Net_of (S : Tcpip.Stack.V4V6) = struct
  let make s : Lx.Net.t =
    let ip_of str = Ipaddr.of_string_exn str in
    {
      connect =
        (fun ip port ->
          S.TCP.create_connection (S.tcp s) (ip_of ip, port) >|= function
          | Error e -> Error (Fmt.to_to_string S.TCP.pp_error e)
          | Ok flow ->
              Ok
                {
                  Lx.Net.read =
                    (fun () ->
                      S.TCP.read flow >|= function
                      | Ok (`Data cs) -> `Data (Cstruct.to_string cs)
                      | Ok `Eof -> `Eof
                      | Error e -> `Error (Fmt.to_to_string S.TCP.pp_error e));
                  write =
                    (fun d ->
                      S.TCP.write flow (Cstruct.of_string d) >|= function
                      | Ok () -> Ok ()
                      | Error e -> Error (Fmt.to_to_string S.TCP.pp_write_error e));
                  close = (fun () -> S.TCP.close flow);
                });
      udp_send =
        (fun ~src_port ip port d ->
          S.UDP.write ~src_port ~dst:(ip_of ip) ~dst_port:port (S.udp s) (Cstruct.of_string d) >|= fun _ -> ());
      udp_listen =
        (fun port cb ->
          S.UDP.listen (S.udp s) ~port (fun ~src ~dst:_ ~src_port buf ->
              cb (Ipaddr.to_string src) src_port (Cstruct.to_string buf);
              Lwt.return_unit));
      local_ip =
        (fun () ->
          match S.IP.configured_ips (S.ip s) with
          | p :: _ -> Ipaddr.Prefix.address p |> Ipaddr.to_string
          | [] -> "0.0.0.0");
    }
end

let egress_policy entries =
  if entries = [] then fun _ _ -> true
  else
    let rules =
      List.map
        (fun e ->
          match String.split_on_char ':' e with
          | [ cidr; port ] -> (Ipaddr.V4.Prefix.of_string_exn (if String.contains cidr '/' then cidr else cidr ^ "/32"), Some (int_of_string port))
          | _ -> (Ipaddr.V4.Prefix.of_string_exn (if String.contains e '/' then e else e ^ "/32"), None))
        entries
    in
    fun ip port ->
      match Ipaddr.V4.of_string ip with
      | Error _ -> false
      | Ok a -> List.exists (fun (pfx, p) -> Ipaddr.V4.Prefix.mem a pfx && (p = None || p = Some port)) rules

module Main (B : Mirage_block.S) (S : Tcpip.Stack.V4V6) = struct
  module N = Net_of (S)

  let start b s =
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
       Lx.Workspace.fetch workspace >|= fun () ->
       let fallback= !Lx.Kernel.action_hook in
       Lx.Kernel.action_hook := (fun ~cwd argv ~stdin ->
         Logs.info (fun m -> m "host runs: %s (in %s)" (String.concat " " argv) cwd);
         Lwt.catch (fun () -> Lx.Workspace.action workspace ~cwd argv ~stdin >>= function
           | None -> fallback ~cwd argv ~stdin | Some r -> Lwt.return_some r)
           (fun e -> Lwt.return_some (1,"","workspace action failed: "^Printexc.to_string e^"\n")));
       Some workspace) >>= fun workspace ->
    let env = merge_env default_env (envs ()) in
    (* the workspace as a jj repository: jj st and jj diff then show what the
       agent changed since the run began *)
    (match jj_init () with
    | "" -> Lwt.return_unit
    | dir when Lx.Vfs.lookup ~cwd:"/" "/usr/bin/jj" = None -> Logs.warn (fun m -> m "--jj-init %s: no /usr/bin/jj" dir); Lwt.return_unit
    | dir when Lx.Vfs.lookup ~cwd:"/" (dir ^ "/.jj") <> None || Lx.Vfs.lookup ~cwd:"/" (dir ^ "/.git") <> None -> Lwt.return_unit
    | dir ->
        let run argv = Lx.Kernel.run_program ~cwd:dir ~env ("/usr/bin/jj" :: argv) in
        let t0 = Lx.Kernel.mono_ns () in
        run [ "git"; "init"; "--colocate" ] >>= fun (rc, _, e) ->
        (if rc <> 0 then Lwt.return (rc, "", e) else run [ "commit"; "-m"; "kykeon: the workspace when this run began" ]) >|= fun (rc, _, e) ->
        if rc <> 0 then Logs.warn (fun m -> m "--jj-init %s: jj exited %d: %s" dir rc (String.trim e))
        else Logs.info (fun m -> m "jj repository at %s (%.2fs)" dir (float_of_int (Lx.Kernel.mono_ns () - t0) /. 1e9)))
    >>= fun () ->
    let _, img_end = Lx.Guest.image_bounds () in
    Logs.info (fun m -> m "rootfs: %d entries, %d MiB; guest memory %#x-%#x (%d MiB free); unikernel ends at %#x"
      n (size lsr 20) Lx.Mem.lo !Lx.Mem.hi (Lx.Mem.total_free () lsr 20) img_end);
    let tty = Lx.Tty.create ~rows:(rows ()) ~cols:(cols ()) () in
    tty.on_change <- Lx.Kernel.notify;
    (match console () with
    | `Raw -> tty.on_output <- Lx.Guest.console_write
    | _ -> ());
    let argv = words (cmd ()) in
    Logs.info (fun m -> m "exec %s" (String.concat " " argv));
    let t0 = Lx.Kernel.mono_ns () in
    Lwt.async (fun () -> Mirage_sleep.ns (Duration.of_ms 200) >>= fun () -> drive tty (keys ()));
    let main = Lx.Kernel.start_init ~argv ~env ~cwd:(cwd ()) ~tty ~stdin_null:(stdin_null ()) >|= fun st -> `Exit st in
    let limit = if timeout () > 0 then [ (Mirage_sleep.ns (Duration.of_sec (timeout ())) >|= fun () -> `Timeout) ] else [] in
    Lwt.pick (main :: limit) >>= fun r ->
    let dt = float_of_int (Lx.Kernel.mono_ns () - t0) /. 1e9 in
    if console () <> `Quiet then show_screen tty "final";
    let code =
      match r with
      | `Exit st ->
          let code = if st land 0x7f = 0 then (st lsr 8) land 0xff else 128 + (st land 0x7f) in
          Logs.info (fun m -> m "agent exited with status %d after %.2fs and %d system calls" code dt !Lx.Kernel.syscalls);
          code
      | `Timeout ->
          Logs.info (fun m -> m "timeout after %.2fs and %d system calls" dt !Lx.Kernel.syscalls);
          124
    in
    (match workspace with None -> Lwt.return_true | Some w ->
      Lwt.catch (fun () -> Lx.Workspace.checkpoint w >|= fun () -> true)
        (fun e -> Logs.err(fun m -> m "workspace checkpoint failed: %s" (Printexc.to_string e));Lwt.return_false)) >>= fun saved ->
    let code=if not saved && code=0 then 1 else code in
    (* --dump PATH: files under PATH, for reading an agent's in-VM logs *)
    let rec dump path =
      match Lx.Vfs.lookup ~cwd:"/" path with
      | Some ({ kind = File _; _ } as n) ->
          Lx.Vfs.read_string n >|= fun s ->
          Logs.info (fun m -> m "----- dump %s (%d bytes) -----" path (String.length s));
          Lx.Guest.console_write (s ^ "\n")
      | Some { kind = Dir h; _ } ->
          let names = List.sort compare (Hashtbl.fold (fun k _ acc -> k :: acc) h []) in
          Lwt_list.iter_s (fun k -> dump (path ^ "/" ^ k)) names
      | _ -> Logs.info (fun m -> m "dump %s: nothing there" path); Lwt.return_unit
    in
    Lwt_list.iter_s dump (dumps ()) >>= fun () ->
    if code <> 0 then exit code;
    Lwt.return_unit
end
