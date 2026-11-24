(* Native RNG, reference and VFS effects for the Soma mktemp action machine. *)
open Lwt.Infix
module P=Textutil_mktemp
let rng : Random.State.t option ref = ref None
let native : P.mktemp_intrinsics = String.get
let seed time = Random.State.make [|int_of_float(time*.1000.)land 0x3fffffff;1729|]
type ('time,'random,'node) operations = {
  get_rng:unit->'random option;set_rng:'random->unit;clock:unit->'time;seed:'time->'random;
  random:'random->int->int;environment:string->string option;exists:string->bool;
  parent:string->('node*string)option;new_node:bool->'node;set_time:'node->'time->unit;
  install:'node->string->'node->unit;out:string->unit Lwt.t;error:string->unit Lwt.t;
}
let run_with ops options operands =
  let rec loop=function
    |P.Mktemp_done status->Lwt.return status
    |P.Mktemp_out(text,next)->ops.out text >>=fun()->loop next
    |P.Mktemp_error(text,next)->ops.error text >>=fun()->loop next
    |P.Mktemp_get_rng next->loop(next(ops.get_rng()))
    |P.Mktemp_clock next->loop(next(ops.clock()))
    |P.Mktemp_seed(time,next)->loop(next(ops.seed time))
    |P.Mktemp_set_rng(state,next)->ops.set_rng state;loop next
    |P.Mktemp_random(state,bound,next)->loop(next(ops.random state bound))
    |P.Mktemp_environment(name,next)->loop(next(ops.environment name))
    |P.Mktemp_exists(path,next)->loop(next(ops.exists path))
    |P.Mktemp_parent(path,next)->loop(next(ops.parent path))
    |P.Mktemp_new_node(is_directory,next)->loop(next(ops.new_node is_directory))
    |P.Mktemp_set_time(node,time,next)->ops.set_time node time;loop next
    |P.Mktemp_install(dir,name,node,next)->ops.install dir name node;loop next
    |phase->loop(P.mktemp_step native phase)
  in loop(P.mktemp_start options operands)
let options opts : P.mktemp_options = {
  P.directory=Cmd.has opts "d";dry_run=Cmd.has opts "u";quiet=Cmd.has opts "q";
  p_present=Cmd.has opts "p";tmpdir_present=Cmd.has opts "tmpdir";use_tmpdir=Cmd.has opts "t";
  p_value=Cmd.value opts "p";tmpdir_value=Cmd.value opts "tmpdir";suffix=Option.value(Cmd.value opts "suffix")~default:"";
}
let run ctx opts operands = run_with {
  get_rng=(fun()-> !rng);set_rng=(fun state->rng:=Some state);clock=(fun()-> !Vfs.now());seed;
  random=Random.State.int;environment=Cmd.getenv ctx;exists=(fun path->Vfs.lookup ~cwd:ctx.Cmd.cwd path<>None);
  parent=(fun path->try Some(Vfs.parent ~cwd:ctx.cwd path)with Vfs.Err _->None);
  new_node=(fun directory->if directory then Vfs.mk(Vfs.Dir(Hashtbl.create 8))0o700 else Vfs.new_file ~mode:0o600 "");
  set_time=(fun node time->node.Vfs.mtime<-time);install=Vfs.add;out=ctx.out;error=ctx.err;
} (options opts) operands
