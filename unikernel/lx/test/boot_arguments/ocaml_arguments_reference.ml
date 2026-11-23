(* Exact 6185801 declarations, with a marker for the intervening pure bindings. *)
open Cmdliner
module Arg=Boot_arguments_probe.Arg
module Make(Mirage_runtime:Boot_arguments_probe.Runtime)=struct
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
let workspace_backend = Mirage_runtime.register_arg Arg.(value & opt string "" & info [ "workspace-backend" ] ~doc:"Optional IPv4:port workspace backend: the workspace files come from it at boot and go back to it at exit. Commands always run in the unikernel.")
let workspace_token = Mirage_runtime.register_arg Arg.(value & opt string "" & info [ "workspace-token" ] ~doc:"Capability for the optional workspace backend.")
let jj_init = Mirage_runtime.register_arg Arg.(value & opt string "" & info [ "jj-init" ] ~doc:"Before the agent starts, make DIR (the workspace) a jj repository colocated with git, its files committed as the run's starting point, unless it already is one. Needs /usr/bin/jj.")
let workspace_root = Mirage_runtime.register_arg Arg.(value & opt string "/home/agent/work" & info [ "workspace-root" ] ~doc:"Guest subtree managed by the optional backend.")
let ()=Boot_arguments_probe.gap()
let allow =
  Mirage_runtime.register_arg
    Arg.(value & opt_all string [] & info [ "allow" ] ~doc:"Egress allow-list entry IP[:PORT] (default: allow all). The host's solo5-vmnet --allow should match.")
let console_witness:unit->[ `Raw|`Screen|`Quiet]=console
end
