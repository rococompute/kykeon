module State = Shell_state
type cmd = string ref Shell_parser.command

type channel = { input : int -> string Lwt.t; output : string -> unit Lwt.t }

type io = {
  read : int -> int -> string Lwt.t;
  write : int -> string -> unit Lwt.t;
  mutable state : cmd State.shell_state;
  action : cwd:string -> string list -> stdin:(unit -> string Lwt.t) -> (int * string * string) option Lwt.t;
  mutable channels : (int * channel) list;
  mutable piped : bool;
  spawn : spawn option;
}

(* Running a real program from the guest's filesystem (an ELF such as jj):
   the kernel starts it as a child process.  [stdin] is None when the
   command's input is the shell's own (the child then inherits it, as a
   real shell's child would); its output streams to [out] and [err] as it
   is written.  The answer is None when argv.(0) is not such a program, and
   the command goes to [io.action] instead. *)
and spawn =
  cwd:string -> env:(string * string) list -> string list -> stdin:(unit -> string Lwt.t) option ->
  out:(string -> unit Lwt.t) -> err:(string -> unit Lwt.t) -> int option Lwt.t

let make_io ?spawn ~read ~write ~cwd ~env ~action () =
  { read; write; state = State.initial cwd env; action; channels = []; piped = false; spawn }
