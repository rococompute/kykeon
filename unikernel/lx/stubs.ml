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

let rules_path = "/etc/kykeon/stubs"
let log_path = "/var/log/kykeon/stubs.log"

let not_repo = "fatal: not a git repository (or any of the parent directories): .git\n"

(* the defaults: honest answers for what agents probe most *)
let defaults =
  let r prefix rc ?(err = "") out = { prefix; rc; out; err } in
  [ r [ "git"; "--version" ] 0 "git version 2.47.0 (kykeon stub)\n";
    r [ "git"; "version" ] 0 "git version 2.47.0 (kykeon stub)\n";
    r [ "git"; "config" ] 1 "";
    r [ "git"; "rev-parse"; "--is-inside-work-tree" ] 128 "" ~err:not_repo;
    r [ "git" ] 128 "" ~err:not_repo;
    r [ "kill" ] 0 "";
    r [ "pkill" ] 1 "";
    r [ "ps" ] 0 "  PID TTY          TIME CMD\n    1 pts/0    00:00:00 agent\n";
    r [ "tput"; "cols" ] 0 "80\n";
    r [ "tput"; "lines" ] 0 "24\n";
    r [ "tput" ] 0 "";
    r [ "stty" ] 0 "";
    r [ "clear" ] 0 "\027[H\027[2J" ]

let unescape = Stubs_policy_adapter.unescape
let cut = Stubs_policy_adapter.cut
let parse_line = Stubs_policy_adapter.parse_line

let file_rules () =
  match Vfs.lookup ~cwd:"/" rules_path with
  | Some ({ kind = File _; _ } as n) ->
      Vfs.read_string n >|= fun s -> List.filter_map parse_line (String.split_on_char '\n' s)
  | _ -> Lwt.return []

let matches = Stubs_policy_adapter.matches
let find = Stubs_policy_adapter.find

let record ~cwd argv rc =
  let line = Printf.sprintf "%d\t%s\t%s\n" rc cwd (String.concat " " argv) in
  (match Vfs.lookup ~cwd:"/" log_path with
  | Some n -> Vfs.write_bytes n (Vfs.size n) (Bytes.of_string line) 0 (String.length line) >|= ignore
  | None ->
      ignore (Vfs.mkdir_p (Filename.dirname log_path));
      Vfs.write_file log_path line;
      Lwt.return_unit)
  >|= fun () -> Logs.debug (fun m -> m "stub: %s" (String.trim line))

(* the action hook: always answers *)
(* git's global options come before its subcommand: drop them so rules can
   say `git status` (Claude Code runs git -c k=v -c k=v ... status) *)
let git_args = Stubs_policy_adapter.git_args

let run ~cwd argv ~stdin:_ =
  let argv = match argv with n :: r -> Filename.basename n :: r | [] -> [] in
  let argv = match argv with "git" :: r -> "git" :: git_args r | a -> a in
  file_rules () >>= fun fr ->
  (* a file rule beats a default of the same length *)
  let r = match find fr argv with Some r -> Some r | None -> find defaults argv in
  let rc, o, e =
    match (r, argv) with
    | Some r, _ -> (r.rc, r.out, r.err)
    | None, name :: _ ->
        (127, "", Printf.sprintf "sh: %s: command not found (kykeon: this unikernel has no %s; nothing ran)\n" name name)
    | None, [] -> (0, "", "")
  in
  record ~cwd argv rc >|= fun () -> Some (rc, o, e)

(* put the commands /etc/kykeon/stubs names on the PATH *)
let install () =
  file_rules () >|= fun fr ->
  List.iter
    (fun r ->
      let name = List.hd r.prefix in
      if not (String.contains name '/') && name <> "*" then
        List.iter
          (fun dir ->
            let p = dir ^ "/" ^ name in
            if Vfs.lookup ~cwd:"/" p = None then Vfs.install p (Vfs.mk (Vfs.Builtin name) 0o755))
          [ "/usr/bin" ])
    fr
