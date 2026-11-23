(* Frozen stubs.ml at f8002d7. Only lexical primitive observation wrappers. *)
exception Fault
let context=ref(fun()->None)
let observing=ref true
let events=ref[]
let fault=ref None
let ordinal=ref 0
let buffers=ref[]
let emit name values=if !observing then(events:=(name,(match !context()with None->values|Some scope->values@["scope:"^string_of_int scope])):: !events;let current= !ordinal in incr ordinal;if Some current= !fault then raise Fault)
let reset ?at ()=events:=[];fault:=at;ordinal:=0;buffers:=[]
let integer text=emit "integer"[text];int_of_string_opt text
let int_of_string_opt=integer
module String=struct
 include String
 let length text=emit "length"[text];length text
 let get text position=emit "get"[text;string_of_int position];get text position
 let sub text position count=emit "sub"[text;string_of_int position;string_of_int count];sub text position count
 let trim text=emit "trim"[text];trim text
 let split_on_char separator text=emit "split"[string_of_int(Char.code separator);text];split_on_char separator text
 let concat separator words=emit "concat"[separator;string_of_int(List.length words)];concat separator words
 let contains text c=emit "contains"[text;string_of_int(Char.code c)];contains text c
end
module Buffer=struct
 include Buffer
 let identify buffer=List.assq buffer !buffers
 let create capacity=emit "buffer"[string_of_int capacity];let value=create capacity in buffers:=(value,List.length !buffers):: !buffers;value
 let add_char buffer c=emit "add"[string_of_int(identify buffer);string_of_int(Char.code c)];add_char buffer c
 let contents buffer=emit "contents"[string_of_int(identify buffer)];contents buffer
end
let buffer_state()=List.rev_map(fun(buffer,id)->id,Stdlib.Buffer.contents buffer)!buffers
(* Runtime hooks preserve the original handler bodies and scope boundaries. *)
let read_hook=ref Vfs.read_string
let write_hook=ref Vfs.write_bytes
let lookup_hook=ref(fun (_:string)->())
let debug_mode=ref 1
let debug_callbacks=ref[]
module Filename=struct
 include Filename
 let basename path=emit "basename"[path];basename path
 let dirname path=emit "dirname"[path];dirname path
end
module Bytes=struct
 include Bytes
 let of_string text=emit "bytes"[text];of_string text
end
module Printf=struct
 include Printf
 let sprintf format=ksprintf(fun text->emit "format"[text];text)format
end
module Vfs=struct
 include Vfs
 let lookup ~cwd path=emit "lookup"[cwd;path];!lookup_hook path;lookup ~cwd path
 let read_string node=emit "read"[string_of_int node.ino];!read_hook node
 let size node=emit "size"[string_of_int node.ino];size node
 let write_bytes node offset bytes start count=emit "write"[string_of_int node.ino;string_of_int offset;Stdlib.Bytes.to_string bytes;string_of_int start;string_of_int count];!write_hook node offset bytes start count
 let mkdir_p path=emit "mkdir"[path];mkdir_p path
 let write_file path line=emit "write-file"[path;line];write_file path line
 let mk kind mode=emit "make"[(match kind with Builtin name->name|_->"other");string_of_int mode];mk kind mode
 let install path node=emit "install"[path;string_of_int node.ino];install path node
end
module Logs=struct
 let debug callback=
  emit "debug"[];
  let fire()=callback(fun ?header:_ ?tags:_ format->Format.kasprintf(fun text->emit "debug-text"[text])format)in
  if !debug_mode=1 then fire()else if !debug_mode=2 then debug_callbacks:=fire:: !debug_callbacks
end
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

type rule = { prefix : string list; rc : int; out : string; err : string }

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

let unescape s =
  let b = Buffer.create (String.length s) and n = String.length s in
  let rec go i =
    if i < n then
      if s.[i] = '\\' && i + 1 < n then (
        (match s.[i + 1] with 'n' -> Buffer.add_char b '\n' | 't' -> Buffer.add_char b '\t' | 'e' -> Buffer.add_char b '\027' | c -> Buffer.add_char b c);
        go (i + 2))
      else (Buffer.add_char b s.[i]; go (i + 1))
  in
  go 0;
  Buffer.contents b

(* split s at the first occurrence of sep *)
let cut sep s =
  let n = String.length sep and l = String.length s in
  let rec find i = if i + n > l then None else if String.sub s i n = sep then Some i else find (i + 1) in
  match find 0 with Some i -> Some (String.sub s 0 i, String.sub s (i + n) (l - i - n)) | None -> None

let parse_line line =
  let line = String.trim line in
  if line = "" || line.[0] = '#' then None
  else
    match cut "=>" line with
    | None -> None
    | Some (lhs, rhs) -> (
        let prefix = List.filter (( <> ) "") (String.split_on_char ' ' (String.trim lhs)) in
        let rc, rest = match cut "|" rhs with Some (a, b) -> (a, Some b) | None -> (rhs, None) in
        let out, err = match rest with None -> ("", "") | Some r -> (match cut "|" r with Some (o, e) -> (o, e) | None -> (r, "")) in
        let strip s = if String.length s > 0 && s.[0] = ' ' then String.sub s 1 (String.length s - 1) else s in
        let strip_end s = let n = String.length s in if n > 0 && s.[n - 1] = ' ' then String.sub s 0 (n - 1) else s in
        match (prefix, int_of_string_opt (String.trim rc)) with
        | _ :: _, Some rc -> Some { prefix; rc; out = unescape (strip (strip_end out)); err = unescape (strip err) }
        | _ -> None)

let file_rules () =
  match Vfs.lookup ~cwd:"/" rules_path with
  | Some ({ kind = File _; _ } as n) ->
      Vfs.read_string n >|= fun s -> List.filter_map parse_line (String.split_on_char '\n' s)
  | _ -> Lwt.return []

let rec matches prefix argv =
  match (prefix, argv) with
  | [], _ -> true
  | "*" :: p, _ :: a -> matches p a
  | w :: p, a :: r -> w = a && matches p r
  | _ :: _, [] -> false

let find rules argv =
  List.fold_left
    (fun best r ->
      if matches r.prefix argv then
        match best with Some b when List.length b.prefix >= List.length r.prefix -> best | _ -> Some r
      else best)
    None rules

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
let rec git_args = function
  | ("-c" | "-C" | "--git-dir" | "--work-tree" | "--namespace") :: _ :: r -> git_args r
  | a :: r when String.length a > 1 && a.[0] = '-' && (String.contains a '=' || List.mem a [ "--no-pager"; "-P"; "--paginate"; "-p"; "--bare"; "--no-replace-objects"; "--literal-pathspecs"; "--no-optional-locks" ]) -> git_args r
  | r -> r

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
