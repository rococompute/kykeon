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

open Lwt.Infix

type rule = Stubs_policy_adapter.rule = { prefix : string list; rc : int; out : string; err : string }

let rules_path = Stubs_policy.rules_path
let log_path = Stubs_policy.log_path
let not_repo = Stubs_policy.not_repo
let defaults = Stubs_policy.defaults
let unescape = Stubs_policy_adapter.unescape
let cut = Stubs_policy_adapter.cut
let parse_line = Stubs_policy_adapter.parse_line
let file_rules = Stubs_policy_adapter.file_rules
let matches = Stubs_policy_adapter.matches
let find = Stubs_policy_adapter.find
let record = Stubs_policy_adapter.record
let git_args = Stubs_policy_adapter.git_args
let run = Stubs_policy_adapter.run
let install = Stubs_policy_adapter.install
