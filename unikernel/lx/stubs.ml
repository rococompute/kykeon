(* Stubs for the commands the dummy shell lacks.

   When an agent runs a program the unikernel has no implementation of
   (git, node, python3, make, ...), the shell asks the action hook; this is
   the default hook.  It answers from a table of canned results instead of
   running anything, and records the call, so an agent sees a defined,
   explanatory answer and the host can see what the agent tried to do.

   Rules come from /etc/kykeon/stubs (per run; scripts/agent.sh --stubs FILE)
   and then the defaults below.  The longest matching argv prefix wins.  One
   rule per line, '#' starts a comment:

     ARGV PREFIX... => RC [| STDOUT [| STDERR]]

     git status => 0 | On branch main\nnothing to commit, working tree clean\n
     npm test   => 1 || npm: stubbed in this unikernel\n
     node       => 127

   \n, \t and \\ are escapes in STDOUT and STDERR.  A '*' word matches any
   one argument.  Commands named in the file are also installed in /usr/bin,
   so `which` and `command -v` find them.

   A command no rule matches gets the shell's usual "command not found"
   (status 127), with a note that it is a stub.  Every call is appended to
   /var/log/kykeon/stubs.log as RC<TAB>CWD<TAB>ARGV. *)

module Policy = Stubs_policy

type rule = Policy.rule = { prefix : string list; rc : int; out : string; err : string }

let native, storage, runtime_native = Stubs_policy_native.make_native
    (fun status cwd joined -> Printf.sprintf "%d\t%s\t%s\n" status cwd joined)
    (fun name ->
      Printf.sprintf "sh: %s: command not found (kykeon: this unikernel has no %s; nothing ran)\n" name name)

let rules_path = Policy.rules_path
let log_path = Policy.log_path
let not_repo = Policy.not_repo
let defaults = Policy.defaults
let unescape = Policy.native_unescape native storage
let cut = Policy.cut_with native storage
let parse_line = Policy.parse_line_with native storage
let matches = Policy.matches
let find = Policy.find
let git_args = Policy.git_args native

let runtime_storage = Stubs_policy_native.make_storage parse_line
    (fun render -> Logs.debug (fun m -> m "stub: %s" (render ())))
    (fun name mode -> Vfs.mk (Vfs.Builtin name) mode)

let file_rules () = Policy.runtime_file_rules runtime_native runtime_storage ()
let record ~cwd argv status = Policy.runtime_record runtime_native runtime_storage cwd argv status
let run ~cwd argv ~stdin:_ = Policy.native_run runtime_native runtime_storage cwd argv
let install () = Policy.runtime_install runtime_native runtime_storage ()
