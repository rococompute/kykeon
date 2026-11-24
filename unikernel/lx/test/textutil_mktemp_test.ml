open Lwt.Infix
module R=Ocaml_textutil_reference
module O=Ocaml_textutil_mktemp_reference
module P=Textutil_mktemp
module A=Textutil_mktemp_adapter
let checked=ref 0
let capture f=try `Result(f())with O.Fault->`Fault|Invalid_argument m->`Invalid m|Failure m->`Failure m|Vfs.Err e->`Vfs e|Stack_overflow->`Stack
let snapshot ()=
 let rec walk path node =
   let common=path,node.Vfs.mode,Int64.bits_of_float node.mtime in
   match node.kind with
   |Vfs.Dir entries->(common,`Dir)::List.concat_map(fun(name,child)->walk(path^"/"^name)child)(List.sort compare(Hashtbl.fold(fun k v acc->(k,v)::acc)entries[]))
   |Vfs.File _->[(common,`File(Vfs.size node))]|_->[(common,`Other)]in
 walk "" Vfs.root
let rng_view state=match state with None->None|Some state->let copy=Random.State.copy state in Some(List.init 16(fun _->Random.State.bits copy))
let setup collision=
 Vfs.now:=(fun()->0.);Vfs.next_ino:=1;Hashtbl.reset(Vfs.entries Vfs.root);
 List.iter(fun path->ignore(Vfs.mkdir_p path))["/work";"/tmp";"/env";"/chosen"];
 if collision then List.iter(fun path->Vfs.install path(Vfs.new_file ~mode:0o644 "old"))
   ["/work/aaa";"/tmp/aaa";"/env/aaa";"/chosen/aaa"]
let checked_operations (e : ('f,'r,'n) A.operations) : ('f,'r,'n) P.operations = {
 P.get_rng=e.get_rng;set_rng=e.set_rng;clock=e.clock;seed=e.seed;random=e.random;
 environment=e.environment;path_exists=e.exists;parent_node=e.parent;new_node=e.new_node;
 set_time=(fun (node,time) -> e.set_time node time);install=e.install;out=e.out;error=e.error;
}
let run ?fault ?force ?(collision=false) ?(fresh=true) ?(async=false) ?(time=1700000000.123) ?(env=[]) original args=
 setup collision;O.reset ?fault ?force();
 let initial=if fresh then None else Some(Random.State.make[|271828;1729|])in
 O.rng:=Option.map Random.State.copy initial;A.rng:=Option.map Random.State.copy initial;
 let ticks=ref 0 in
 Vfs.now:=(fun()->O.emit "clock"[];let i= !ticks in incr ticks;time+.float_of_int i);
 let write name text=O.emit name[text];if async then Lwt.pause()else Lwt.return_unit in
 let ctx:Cmd.ctx={cwd="/work";env;piped=true;out=write "out";err=write "err";stdin=(fun()->assert false);run=(fun _ ~stdin:_ ~out:_->assert false)}in
 let ops:(float,Random.State.t,Vfs.node)A.operations={
  A.get_rng=(fun()->O.emit "getrng"[]; !A.rng);set_rng=(fun state->O.emit "setrng"[];A.rng:=Some state);
  clock=(fun()-> !Vfs.now());seed=(fun time->O.Random.State.make[|int_of_float(time*.1000.)land 0x3fffffff;1729|]);
  random=O.Random.State.int;environment=O.getenv ctx;exists=(fun path->O.Vfs.lookup ~cwd:ctx.cwd path<>None);
  parent=(fun path->try Some(O.Vfs.parent ~cwd:ctx.cwd path)with Vfs.Err _->None);
  new_node=(fun directory->if directory then O.Vfs.mk(Vfs.Dir(Hashtbl.create 8))0o700 else O.Vfs.new_file ~mode:0o600 "");
  set_time=(fun node time->O.emit "settime"[Int64.to_string(Int64.bits_of_float time)];node.Vfs.mtime<-time);
  install=O.Vfs.add;out=ctx.out;error=ctx.err;
 }in
 let action()=if original then O.mktemp ctx args else
   match Cmd.getopt[(["d";"directory"],Cmd.No);(["u";"dry-run"],No);(["q";"quiet"],No);(["p"],Req);(["tmpdir"],Opt);(["t"],No);(["suffix"],Req)]args with
   |Error e->Cmd.usage ctx "mktemp"e 1|Ok(opts,operands)->P.run_with (checked_operations ops) (P.options opts) operands in
 let result=capture(fun()->Lwt_main.run(action()))in
 result,List.rev !(O.events),snapshot(),rng_view(if original then !O.rng else !A.rng),!Vfs.next_ino,!ticks
let check ?fault ?force ?collision ?fresh ?async ?time ?env args=
 let expected=run ?fault ?force ?collision ?fresh ?async ?time ?env true args in
 let actual=run ?fault ?force ?collision ?fresh ?async ?time ?env false args in
 incr checked;if expected<>actual then begin
  Printf.eprintf "Mktemp mismatch #%d args=%s\n" !checked(String.concat " "(List.map(Printf.sprintf "%S")args));
  let dump(result,events,_,_,ino,ticks)=Printf.eprintf "result=%s ino=%d ticks=%d\n"(match result with `Result n->string_of_int n|`Fault->"fault"|`Invalid m->"invalid:"^m|`Failure m->"failure:"^m|`Vfs e->"vfs:"^string_of_int e|`Stack->"stack")ino ticks;
   List.iter(fun(k,vs)->Printf.eprintf "%s %s\n"k(String.concat ","(List.map(Printf.sprintf "%S")vs)))events in
  dump expected;dump actual;failwith "mktemp differs"
 end
let public original args=
 setup false;Vfs.now:=(fun()->1700000000.123);R.rng:=None;Textutil.rng:=None;
 let out=Buffer.create 128 and err=Buffer.create 128 in
 let ctx:Cmd.ctx={cwd="/work";env=["TMPDIR","/env"];piped=true;out=(fun s->Buffer.add_string out s;Lwt.return_unit);err=(fun s->Buffer.add_string err s;Lwt.return_unit);stdin=(fun()->assert false);run=(fun _ ~stdin:_ ~out:_->assert false)}in
 let result=capture(fun()->Lwt_main.run((if original then R.mktemp else Textutil.mktemp)ctx args))in
 result,Buffer.contents out,Buffer.contents err,snapshot(),rng_view(if original then !R.rng else !Textutil.rng)
let ()=
 let options=[[];["-u"];["-d"];["-q"];["-du"];["-p";"/chosen"];["-p";""];["--tmpdir"];["--tmpdir=/chosen"];
  ["-p";"";"--tmpdir=/chosen"];["-t"];["--suffix=.txt"];["--suffix=/x"];["--bad"]]in
 let operands=[[];["XXX"];["aXXX"];["X"];["XX"];[""];["abc"];["XxxXXX"];["XXXa"];["aXXX";"bXXX"];["missing/XXX"];["/chosen/XXX"]]in
 List.iter(fun opts->List.iter(fun operands->let args=opts@operands in
  List.iter(fun fresh->List.iter(fun env->check ~fresh ~env args)[[];["TMPDIR","/env"];["TMPDIR",""]])[false;true];
  incr checked;if public true args<>public false args then failwith "public mktemp differs"
 )operands)options;
 List.iter(fun time->List.iter(fun args->check ~time args)[["-u"];["XX"];["XXX"];["-d";"XXX"]])
  [nan;infinity;neg_infinity;-1.;0.;1e300;-1e300];
 List.iter(fun args->let _,events,_,_,_,_=run true args in
  for fault=0 to List.length events do check ~fault ~async:true args done
 )[["XXX"];["-d";"XXX"];["-u";"XXX"];["-q";"missing/XXX"];["missing/XXX"];["XX"];["a";"b"]];
 List.iter(fun args->check ~force:0 ~collision:true args;
  let _,events,_,_,_,_=run ~force:0 ~collision:true true args in
  for fault=0 to List.length events do check ~fault ~force:0 ~collision:true args done
 )[["XXX"];["-u";"XXX"];["-d";"XXX"];["-p";"/chosen";"XXX"]];
 let _,collision_events,_,_,_,_=run ~force:0 ~collision:true true ["XXX"]in
 let count kind=List.length(List.filter(fun(name,_)->name=kind)collision_events)in
 incr checked;if count "lookup"<>101 || count "random"<>303 then failwith "original collision count changed";
 let rng=Random.State.make[|0x544d50;0x534f4d41|]in
 for _=1 to 2000 do
  let prefix=String.init(Random.State.int rng 50)(fun _->Char.chr(Random.State.int rng 256))in
  let template=prefix^String.make(Random.State.int rng 12)'X'in
  check ~fresh:(Random.State.bool rng) ((List.nth options(Random.State.int rng(List.length options)))@[template])
 done;
 check["-u";String.make(1024*1024)'a'^"XXX"];
 check["-u";String.make 10000 'X'];
 Printf.printf "PASS: %d mktemp result/RNG/clock/VFS/fault comparisons match original OCaml, including initialization before rejection, quiet failures, 101 collision lookups, creation clocks and large templates.\n" !checked
