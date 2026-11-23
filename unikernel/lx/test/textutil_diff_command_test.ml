open Lwt.Infix
module R=Ocaml_textutil_reference
module O=Ocaml_textutil_diff_command_reference
module P=Textutil_diff_command
module A=Textutil_diff_command_adapter
module D=Textutil_diff_adapter
let checked=ref 0
let exception_view=function O.Fault->"fault"|Vfs.Err e->"vfs:"^string_of_int e|Invalid_argument m->"invalid:"^m|Failure m->"failure:"^m|Stack_overflow->"stack"|e->Printexc.to_string e
let evaluate action=
 match (try Ok(action())with e->Error(exception_view e))with
 |Error e->"raised",Error e
 |Ok promise->let initial=match Lwt.state promise with Lwt.Return _->"return"|Lwt.Fail _->"fail"|Lwt.Sleep->"sleep"in
   initial,(try Ok(Lwt_main.run promise)with e->Error(exception_view e))
let setup()=
 Vfs.now:=(fun()->0.);Vfs.next_ino:=1000;Hashtbl.reset(Vfs.entries Vfs.root);
 List.iter(fun p->ignore(Vfs.mkdir_p p))["/work";"/work/l";"/work/r";"/work/l/a";"/work/r/a";"/work/l/nest";"/work/r/nest";"/work/l/dirfile"];
 List.iter(fun(path,text)->Vfs.install("/work/"^path)(Vfs.new_file text))
 ["x","a\nb\nc\n";"y","a\nB\nc";"same","a\nb\nc\n";"empty","";"blank"," \t\n\r\n";"vt","\011\n";
  "l/b","a\nb\nc\n";"r/b","a\nB\nc";"l/nest/z","same\n";"r/nest/z","same\n";
  "l/left","left";"r/right","right";"l/dirfile/x","x";"r/dirfile","different kind";"dirfile","real file\n"];
 List.iter(fun(path,kind)->Vfs.install("/work/"^path)(Vfs.mk kind 0o755))
 ["null",Vfs.Chr "null";"builtin",Vfs.Builtin "echo";"link",Vfs.Symlink "x";"broken",Vfs.Symlink "missing"];
 Vfs.install "/work/l/cycle"(Vfs.mk(Vfs.Symlink ".")0o755);Vfs.install "/work/r/cycle"(Vfs.mk(Vfs.Symlink ".")0o755)
let snapshot()=
 let rec walk path node=
  let record=path,node.Vfs.ino,node.mode,Int64.bits_of_float node.mtime in
  match node.kind with
  |Vfs.Dir entries->(record,`Dir)::List.concat_map(fun(name,n)->walk(path^"/"^name)n)(List.sort compare(Hashtbl.fold(fun k v acc->(k,v)::acc)entries[]))
  |Vfs.File _->[(record,`File(Lwt_main.run(Vfs.read_string node)))]
  |Vfs.Symlink target->[(record,`Link target)]|Vfs.Builtin name->[(record,`Builtin name)]|Vfs.Chr name->[(record,`Chr name)]in
 walk "" Vfs.root
let run ?fault ?(delay=false) ?(write_delay=false) ?(mutate=false) ?(cycle=false) ?(wide=0) ?(deep=0) ?(failure_kind="fault") original args=
 setup();
 for i=1 to wide do Vfs.install(Printf.sprintf "/work/l/w%05d"i)(Vfs.new_file "wide")done;
 let path=ref ""in for _=1 to deep do path:= !path^"/deep";ignore(Vfs.mkdir_p("/work/l"^ !path));ignore(Vfs.mkdir_p("/work/r"^ !path))done;
 if not cycle then List.iter(fun dir->Hashtbl.remove(Vfs.entries(fst(Vfs.resolve ~cwd:"/work"dir)))"cycle")["l";"r"];
 O.reset ?fault ~delay();O.error_kind:=failure_kind;let tick=ref 0 and input=ref["stdin one\n";"stdin two"]and writes=ref 0 in
 Vfs.now:=(fun()->O.emit "clock"[];let i= !tick in incr tick;1700000000.+.float_of_int i);
 if mutate then begin
  O.after_read:=(fun node->node.Vfs.mtime<-node.mtime+.0.5);
  O.after_lookup:=(fun path _->if path="l/a"then begin
   Hashtbl.remove(Vfs.entries(fst(Vfs.resolve ~cwd:"/work""l")))"left";
   match Vfs.lookup ~cwd:"/work""r/right"with Some n->n.mtime<-n.mtime+.1.|None->()end)
 end;
 let output kind text=
  let perform()=O.emit kind[text];incr writes;
   (if mutate && !writes=1 then Vfs.write_file "/work/r/b" "changed after output\n");Lwt.return_unit in
  if write_delay then Lwt.pause() >>=perform else perform()in
 let stdin()=
  let perform()=O.emit "stdin"[];let text=match !input with []->""|x::rest->input:=rest;x in Lwt.return text in
  if delay then Lwt.pause() >>=perform else perform()in
 let ctx:Cmd.ctx={cwd="/work";env=[];piped=true;out=output "out";err=output "err";stdin;run=(fun _ ~stdin:_ ~out:_->assert false)}in
 let ops:(float,Vfs.node,D.dfile)A.operations={
  A.lookup=(fun path->Option.map A.view(O.Vfs.lookup ~cwd:ctx.cwd path));
  resolve=(fun path->match O.Vfs.resolve ~cwd:ctx.cwd path with n,_->Some(A.view n)|exception Vfs.Err _->None);
  entries=(fun node->List.map fst(O.sorted_entries node));sort_unique=O.List.sort_uniq compare;basename=O.Filename.basename;
  stdin;clock=(fun()-> !Vfs.now());read=O.Vfs.read_string;mtime=O.get_mtime;builtin=O.builtin_image;
  make_file=(fun label lines missing time->{D.label;lines=O.Array.of_list lines;missing_nl=missing;time});
  changes=(fun flags a b->O.emit "changes"[];A.changes flags a b);
  blank=(fun file start count->O.emit "blank"[String.concat "\000"(Array.to_list file.D.lines);string_of_int start;string_of_int count];A.blank file start count);
  render=(fun unified context a b blocks->O.emit "render"(if unified then["unified";string_of_int context]else["normal"]);A.render R.iso_time unified context a b blocks);
  out=ctx.out;error=ctx.err;
 }in
 let action()=if original then O.diff ctx args else
  match Cmd.getopt ~numeric:"U"Textutil.diff_spec(P.rewrite_arguments args)with
  |Error e->A.run_action_with 0. ops(P.getopt_error e)
  |Ok(opts,operands)->A.run_with 0. ops(A.options opts)operands in
 let result=evaluate action in
 result,List.rev !(O.events),!input,!tick,snapshot()
let check ?fault ?delay ?write_delay ?mutate ?cycle ?wide ?deep ?failure_kind args=
 let expected=run ?fault ?delay ?write_delay ?mutate ?cycle ?wide ?deep ?failure_kind true args in
 let actual=run ?fault ?delay ?write_delay ?mutate ?cycle ?wide ?deep ?failure_kind false args in
 incr checked;if expected<>actual then begin
  Printf.eprintf "Diff command mismatch #%d args=%s fault=%s\n" !checked(String.concat " "(List.map(Printf.sprintf "%S")args))(match fault with None->"none"|Some n->string_of_int n);
  let dump((initial,result),events,_,tick,_)=Printf.eprintf "initial=%s result=%s ticks=%d\n"initial(match result with Ok n->string_of_int n|Error e->e)tick;
   List.iter(fun(k,vs)->Printf.eprintf "%s %s\n"k(String.concat ","(List.map(Printf.sprintf "%S")vs)))events in
  dump expected;dump actual;failwith "diff command differs"
 end
let public original args=
 setup();List.iter(fun dir->Hashtbl.remove(Vfs.entries(fst(Vfs.resolve ~cwd:"/work"dir)))"cycle")["l";"r"];
 let output=Buffer.create 512 and errors=Buffer.create 512 in
 Vfs.now:=(fun()->1700000000.);
 let ctx:Cmd.ctx={cwd="/work";env=[];piped=true;out=(fun s->Buffer.add_string output s;Lwt.return_unit);err=(fun s->Buffer.add_string errors s;Lwt.return_unit);
 stdin=(fun()->Lwt.return "stdin\n");run=(fun _ ~stdin:_ ~out:_->assert false)}in
 evaluate(fun()->(if original then R.diff else Textutil.diff)ctx args),Buffer.contents output,Buffer.contents errors
let ()=
 let modes=[[];["-u"];["-u0"];["-U";"-1"];["-U";string_of_int max_int];["-U";string_of_int min_int];["-q"];["-s"];["-B"];["-iwu"];
 ["-bZ"];["--strip-trailing-cr"];["-N"];["-r"];["-rNu"];["-rBsu"];["--label";"OLD";"--label";"NEW"];
 ["--version"];["--help"];["-c"];["-y"];["--bad"]]in
 let operands=[[];["x"];["x";"y";"extra"];["x";"y"];["x";"same"];["empty";"blank"];["blank";"vt"];
 ["missing";"x"];["missing";"missing2"];["null";"empty"];["builtin";"x"];["x";"builtin"];["link";"x"];["broken";"empty"];
 ["-";"-"];["-";"x"];["l";"r"];["l";"l"];["r";"r"];["l";"x"];["dirfile";"l/dirfile"];["l/dirfile";"dirfile"]]in
 List.iter(fun opts->List.iter(fun operands->let args=opts@operands in
  check args;check ~delay:true ~write_delay:true ~mutate:true args;
  incr checked;if public true args<>public false args then failwith "public diff command differs"
 )operands)modes;
 List.iter(fun args->List.iter(fun delay->List.iter(fun write_delay->
  let _,events,_,_,_=run ~delay ~write_delay true args in
  for fault=0 to List.length events do check ~fault ~delay ~write_delay ~mutate:true args done
 )[false;true])[false;true])
 [["x";"y"];["builtin";"null"];["-";"x"];["missing";"builtin"];["l/dirfile";"dirfile"];["-rNu";"l";"r"];["-B";"empty";"blank"]];
 List.iter(fun failure_kind->List.iter(fun args->
  let _,events,_,_,_=run true args in
  for fault=0 to List.length events do
   check ~fault ~failure_kind args;check ~fault ~failure_kind ~delay:true ~write_delay:true args
  done
 )[["x";"y"];["-";"x"];["builtin";"null"];["-rNu";"l";"r"]])["vfs";"invalid";"failure"];
 check ~wide:20000["-r";"l";"r"];
 check ~deep:100["-rNu";"l";"r"];
 let legacy_rewrite args=List.concat_map(fun a->if String.length a>2&&a.[0]='-'&&a.[1]='u'&&String.for_all(function '0'..'9'->true|_->false)(Cmd.drop 2 a)then["-U";Cmd.drop 2 a]else[a])args in
 for a=0 to 255 do for b=0 to 255 do
  let args=["pre";"-u"^String.init 2(function 0->Char.chr a|_->Char.chr b);"post"]in
  incr checked;if legacy_rewrite args<>P.rewrite_arguments args then failwith "obsolete diff argument rewrite differs"
 done done;
 List.iter(fun args->incr checked;if legacy_rewrite args<>P.rewrite_arguments args then failwith "large argument rewrite differs")
  [["-u"^String.make(1024*1024)'9'];List.init 50000(fun _->"literal")];
 for fault=0 to 150 do check ~fault ~cycle:true["-r";"l";"r"]done;
 let rng=Random.State.make[|0x44434d44;0x534f4d41|]in
 for _=1 to 1500 do
  let args=(List.nth modes(Random.State.int rng(List.length modes)))@(List.nth operands(Random.State.int rng(List.length operands)))in
  check ~delay:(Random.State.bool rng) ~write_delay:(Random.State.bool rng) ~mutate:(Random.State.bool rng) args
 done;
 Printf.printf "PASS: %d diff command result/synchronous-vs-promise/VFS/render/fault comparisons match original OCaml, including DFS order, repeated lookups, post-read times, empty-directory barriers and cyclic prefixes.\n" !checked
