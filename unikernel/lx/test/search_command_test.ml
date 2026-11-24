module Walk = Search_walk_runtime

let frozen_runtime (runtime : Search_command_native.runtime) : Search_walk_adapter.runtime =
  { resolve = runtime.resolve; lookup = runtime.lookup;
    read_string = runtime.read_string; read_path = runtime.read_path }

open Lwt.Infix
module R=Ocaml_search_command_reference
module A=Search
module N=Search_command_native
module P=Search_command
let checked=ref 0
let error e=match e with R.Fault->"fault"|Vfs.Err n->"vfs:"^string_of_int n|Invalid_argument s->"invalid:"^s|Failure s->"failure:"^s|Stack_overflow->"stack"|_->Printexc.to_string e
let phase ?(cancel=false) f=try let p=f()in let state=match Lwt.state p with Lwt.Return _->"resolved"|Lwt.Fail _->"rejected"|Lwt.Sleep->"pending"in
 (if cancel then Lwt.cancel p);state,(try Ok(Lwt_main.run p)with e->Error(error e))with e->"thrown",Error(error e)
let fixture ()=
 R.reset();Vfs.next_ino:=1;Hashtbl.reset(Vfs.entries Vfs.root);ignore(Vfs.mkdir_p "/tree/sub");ignore(Vfs.mkdir_p "/tree/skip");ignore(Vfs.mkdir_p "/empty");ignore(Vfs.mkdir_p "/tree/.git");ignore(Vfs.mkdir_p "/tree/.hidden-dir");
 List.iter(fun(path,text)->Vfs.write_file path text)["/tree/a","a\nb\n";"/tree/b","b\n";"/tree/sub/c","a\n";"/tree/skip/a","a\n";"/patterns","a\nb\n";"/other-patterns","b\n";"/empty-patterns","";"/tree/.ignore","skip/\n";"/tree/.rgignore","b\n";"/tree/.gitignore","git-skipped\n";"/tree/.hidden","a\n";"/tree/.hidden-dir/a","a\n";"/tree/sub/.ignore","c\n";"/tree/.git/config","a\n";"/tree/git-skipped","a\n";"/extra-ignore","sub/**\n!sub/c\n"];
 List.iter(fun(path,kind)->Vfs.install path(Vfs.mk kind 0o777))["/tree/link",Vfs.Symlink "sub";"/tree/broken",Symlink "absent";"/tree/builtin",Builtin "tool";"/tree/chr",Chr "null"]
let fields invert count count_zero count_matches files_with files_without max_count only quiet with_name line_number column vimgrep after before null heading replace passthru binary_text binary_skip binary_quiet=
 Marshal.to_string(invert,count,count_zero,count_matches,files_with,files_without,max_count,only,quiet,with_name,line_number,column,vimgrep,after,before,null,heading,replace,passthru,binary_text,binary_skip,binary_quiet)[]
let old_options(o:R.opts)=fields o.invert o.count o.count_zero o.count_matches o.files_with o.files_without o.max_count o.only o.quiet o.with_name o.line_number o.column o.vimgrep o.after o.before o.null o.heading o.replace o.passthru o.binary_text o.binary_skip o.binary_quiet
let options(o:A.opts)=fields o.invert o.count o.count_zero o.count_matches o.files_with o.files_without o.max_count o.only o.quiet o.with_name o.line_number o.column o.vimgrep o.after o.before o.null o.heading o.replace o.passthru o.binary_text o.binary_skip o.binary_quiet
let io mode event work=R.emit event[];match mode with 1->raise(Vfs.Err 71)|2->Lwt.fail(Vfs.Err 71)|3->Lwt.pause() >>=work|4->Lwt.pause() >>=fun()->Lwt.fail(Vfs.Err 71)|5->let p,_=Lwt.task()in p|_->work()
let native:P.command_intrinsics={A.native with P.option_native=(fun opts->{P.native_integer=(fun text->R.emit "integer"[text];int_of_string_opt text);
 native_context=(fun key default->R.emit "context"[key;string_of_int default];Cmd.int_value opts key ~default)});
 selection_native={P.native_glob=(fun slash icase pattern path->R.emit "glob"[string_of_bool slash;string_of_bool icase;pattern;path];Glob.matches ~slash ~icase pattern path);native_basename=R.Filename.basename};
 first_character=(fun name->R.emit "first"[name];name.[0])}
let check ?fault ?(mode=0) ?(mutate=false) ?(stub=false) ?(cycle=false) ?(rg=false) ?(cancel=false) ?(mutate_rules=false) args =
 let run original=
  fixture();let tree=fst(Vfs.resolve ~cwd:"/""/tree")in
  if cycle then Vfs.add tree "zz_cycle"tree;
  let searches=ref 0 and out_count=ref 0 and input=ref 0 and snapshots=ref[]in
  let first_rule=fst(Vfs.resolve ~cwd:"/""/tree/.ignore")and rules_changed=ref false in
  let note opts selected printed first errors label explicit text=
   R.emit "search"[opts;Marshal.to_string(selected,printed,first,errors)[];label;string_of_bool explicit;text];
   incr searches;snapshots:=(opts,selected,printed,first,errors,label,explicit,text):: !snapshots;
   if mutate && !searches=1 then begin
    let node=fst(Vfs.resolve ~cwd:"/""/tree/b")in node.Vfs.kind<-Vfs.Builtin "changed";
    Vfs.write_file "/other-patterns""changed\n";Vfs.add tree "new_after_snapshot"(Vfs.new_file "a\n")
   end in
  let ctx:Cmd.ctx={cwd="/";env=[];piped=false;out=(fun text->R.emit "out"[text];incr out_count;io mode "out_io"(fun()->Lwt.return_unit));
   err=(fun text->R.emit "err"[text];io mode "err_io"(fun()->Lwt.return_unit));stdin=(fun()->incr input;io mode "stdin"(fun()->Lwt.return"a\nb\n"));run=(fun _ ~stdin:_ ~out:_->assert false)}in
  let runtime:Search_command_native.runtime={
   resolve=(fun ~cwd path->R.emit "resolve"[cwd;path];Vfs.resolve ~cwd path);
   lookup=(fun ~cwd path->R.emit "lookup"[cwd;path];Vfs.lookup ~cwd path);
   read_string=(fun node->R.emit "read"[string_of_int node.Vfs.ino];io mode "read_io"(fun()->Vfs.read_string node >|=fun text->
    if mutate_rules && node==first_rule && not !rules_changed then begin rules_changed:=true;tree.Vfs.kind<-(Vfs.new_file "changed directory").kind end;text));
   read_path=(fun ctx path->R.emit "read_path"[path];io mode "path_io"(fun()->Cmd.read_path ctx path >|=fun result->if mutate&&path="patterns"then Vfs.write_file "/other-patterns""changed\n";result))}in
  let old_search ctx(o:R.opts)(s:R.state)m label explicit text=
   note(old_options o)s.selected s.printed_group s.first_file s.errors label explicit text;
   if stub then begin s.selected<-s.selected||String.contains text 'a';s.printed_group<-not s.printed_group;s.first_file<-false;
    if mutate then(o.with_name<-not o.with_name;s.errors<-not s.errors);
    io mode "search_io"(fun()->ctx.Cmd.out(label^":"^text))
   end else R.search_file_unhooked ctx o s m ~label ~explicit text in
  let new_search(o:A.opts)(s:A.state)m label explicit text=
   note(options o)s.selected s.printed_group s.first_file s.errors label explicit text;
   if stub then begin s.selected<-s.selected||String.contains text 'a';s.printed_group<-not s.printed_group;s.first_file<-false;
    if mutate then(o.with_name<-not o.with_name;s.errors<-not s.errors);
    io mode "search_io"(fun()->ctx.Cmd.out(label^":"^text))
   end else Search.search_file ctx o s m label explicit text in
  let base=N.command_operations A.primitives runtime ctx new_search in
  let ops={base with P.op_getopt=(fun numeric spec args->R.Cmd.getopt ?numeric(N.spec A.primitives spec)args);
   P.op_entries=R.Cmd.sorted_entries;P.op_builtin=R.Cmd.builtin_image;P.op_child=R.Hashtbl.find_opt;P.op_dirname=R.Filename.dirname;
   P.op_build=(fun options patterns->let syntax=match options.P.match_syntax with P.Match_bre->Regex.Bre|P.Match_ere->Regex.Ere|P.Match_rust->Regex.Rust in
    R.build ~syntax ~fixed:options.match_fixed ~icase:options.match_icase ~word:options.match_word ~line:options.match_line ~smart:options.match_smart patterns
    |> Result.map (fun (old : R.matcher) -> { Search.test=old.test; groups=old.groups }));
   P.op_options=(fun output with_name->R.emit "options"[];N.configured_options output with_name)}in
  R.search_hook:=Some old_search;
  R.reset ?fault();let result=phase ~cancel(fun()->if original then (if rg then R.rg_with else R.grep_with)(frozen_runtime runtime) ctx args else (if rg then P.rg else P.grep) native ops args)in
  let events=List.rev !(R.events)and snapshots=List.rev !snapshots in R.reset();result,events,snapshots,!input,!out_count in
 let expected=run true and actual=run false in incr checked;
 if expected<>actual then begin
  Printf.eprintf "Search command mismatch #%d args=%s mode=%d stub=%b mutate=%b cycle=%b fault=%s\n" !checked(String.concat " "args)mode stub mutate cycle(match fault with None->"none"|Some n->string_of_int n);
  List.iter(fun(label,((phase,result),events,_,_,_))->Printf.eprintf "%s %s %s\n"label phase(match result with Ok n->string_of_int n|Error s->s);List.iter(fun(n,vs)->Printf.eprintf "%s %s\n"n(String.concat ","(List.map(Printf.sprintf "%S")vs)))events)["old",expected;"soma",actual];failwith "search command differs"
 end;
 let _,events,_,_,_=expected in List.length events
let binary_check ?fault ?(mode=0) ?(cancel=false) ?(position=1) bits before hit explicit text =
 let run original=
  let flag n=bits land(1 lsl n)<>0 in
  R.reset();let q=Search_options.grep_output(Search_options_adapter.intrinsics[])[]in
  let old=R.configured_unhooked q and fresh=N.configured_options (P.grep_output (A.native.P.option_native []) []) false in
  let old={old with R.binary_text=flag 0;binary_skip=flag 1;quiet=flag 2;count=flag 3;files_with=flag 4;files_without=flag 5;binary_quiet=flag 6;with_name=true}
  and fresh={fresh with binary_text=flag 0;binary_skip=flag 1;quiet=flag 2;count=flag 3;files_with=flag 4;files_without=flag 5;binary_quiet=flag 6;with_name=true}in
  let rs:R.state={selected=before;printed_group=false;first_file=true;errors=false}
  and ns:A.state={selected=before;printed_group=false;first_file=true;errors=false}in
  let legacy:Search_match_adapter.matcher={test=(fun _->hit);groups=(fun _->[])}in
  let matcher:Search.matcher={test=legacy.test;groups=legacy.groups}in
  let selected()=if original then rs.selected else ns.selected in
  let ctx:Cmd.ctx={cwd="/";env=[];piped=false;out=(fun message->R.emit "binary-out"[message;string_of_bool(selected())];Lwt.return_unit);
   err=(fun message->R.emit "binary-err"[message;string_of_bool(selected())];Lwt.return_unit);
   stdin=(fun()->assert false);run=(fun _ ~stdin:_ ~out:_->assert false)}in
  let out_log opts same st_same m_same label text=R.emit "binary-text"[opts;string_of_bool same;string_of_bool st_same;string_of_bool m_same;label;text]in
  let search_old ctx(o:R.opts)(state:R.state)m ~label text=
   out_log(old_options o)(o==old)(state==rs)(m==legacy)label text;
   old.with_name<-not old.with_name;o.with_name<-not o.with_name;state.selected<-hit;state.printed_group<-true;state.first_file<-false;state.errors<-true;
   io mode "binary-io"(fun()->ctx.Cmd.out text)in
  let search_new ctx(o:A.opts)(state:A.state)m ~label text=
   out_log(options o)(o==fresh)(state==ns)(m==matcher)label text;
   fresh.with_name<-not fresh.with_name;o.with_name<-not o.with_name;state.selected<-hit;state.printed_group<-true;state.first_file<-false;state.errors<-true;
   io mode "binary-io"(fun()->ctx.Cmd.out text)in
  let index text=R.emit "binary-index"[text;string_of_bool(selected())];position
  and format number=R.emit "binary-format"[string_of_int number;string_of_bool(selected())];string_of_int number in
  R.reset ?fault();let result=phase ~cancel(fun()->if original then R.search_file_with ~search_text:search_old ~format ~index ctx old rs legacy ~label:"fixture" ~explicit text
   else Search.search_file_with search_new format index ctx fresh ns matcher "fixture" explicit text)in
  let state=if original then rs.selected,rs.printed_group,rs.first_file,rs.errors,old.with_name else ns.selected,ns.printed_group,ns.first_file,ns.errors,fresh.with_name in
  let events=List.rev !(R.events)in R.reset();result,events,state in
 let expected=run true and actual=run false in incr checked;
 if expected<>actual then begin
  Printf.eprintf "Binary flow mismatch #%d bits=%d before=%b hit=%b explicit=%b bytes=%d mode=%d fault=%s\n" !checked bits before hit explicit(String.length text)mode(match fault with None->"none"|Some n->string_of_int n);
  List.iter(fun(label,((phase,result),events,(selected,group,first,errors,name)))->Printf.eprintf "%s %s %s state=%b,%b,%b,%b,%b\n"label phase(match result with Ok()->"ok"|Error s->s)selected group first errors name;List.iter(fun(n,vs)->Printf.eprintf "%s %s\n"n(String.concat ","(List.map(Printf.sprintf "%S")vs)))events)["old",expected;"soma",actual];failwith "binary flow differs"
 end;
 let _,events,_=expected in List.length events
(* Exercise a pending read followed by a later pending output/diagnostic,
   with distinct command and driver Lwt contexts. Compare phases at each gate. *)
let staged_contexts()=
 let key=Lwt.new_key()in
 let compare rg target args finish=
  let run original=
   fixture();let events=ref[]and gates=Queue.create()and phases=ref[]in
   let note name payload=events:=(name,payload,Lwt.get key):: !events in
   let gate name value=
    note name "pending";let promise,waker=Lwt.task()in
    Lwt.on_cancel promise(fun()->note name "cancelled");
    Queue.add(name,(fun fail->if fail then Lwt.wakeup_exn waker(Failure "staged")else Lwt.wakeup waker value))gates;promise in
   let emit name text=note name text;if name=target then gate name()else Lwt.return_unit in
   let ctx:Cmd.ctx={cwd="/";env=[];piped=false;out=emit "out";err=emit "err";
    stdin=(fun()->assert false);run=(fun _ ~stdin:_ ~out:_->assert false)}in
   let runtime:Search_command_native.runtime={
    resolve=(fun ~cwd path->note "resolve"path;Vfs.resolve ~cwd path);
    lookup=(fun ~cwd path->note "lookup"path;Vfs.lookup ~cwd path);
    read_string=(fun node->note "read"(string_of_int node.Vfs.ino);gate "read""a\nb\n");
    read_path=(fun _ _->assert false)}in
   let promise=Lwt.with_value key(Some 700)(fun()->
    if original then(if rg then R.rg_with else R.grep_with)(frozen_runtime runtime) ctx args
    else(if rg then P.rg else P.grep) A.native (N.command_operations A.primitives runtime ctx(fun o s m label explicit text->Search.search_file ctx o s m label explicit text))args)in
   let observe()=phases:=(match Lwt.state promise with Lwt.Sleep->"pending"|Lwt.Return n->"return:"^string_of_int n|Lwt.Fail e->"fail:"^error e):: !phases in
   observe();
   Lwt.with_value key(Some 999)(fun()->
    if not(Queue.is_empty gates)&&fst(Queue.peek gates)="read"then begin let _,wake=Queue.take gates in note "driver""read";wake false;observe()end;
    if Queue.is_empty gates then failwith "missing staged output gate";
    let name,wake=Queue.take gates in note "driver"name;
    (match finish with 0->wake false|1->wake true|_->Lwt.cancel promise);observe());
   let result=match Lwt.state promise with Lwt.Sleep->failwith "staged command still pending"|Lwt.Return n->Ok n|Lwt.Fail e->Error(error e)in
   List.rev !events,List.rev !phases,result in
  let expected=run true and actual=run false in incr checked;
  if expected<>actual then failwith "staged command cancellation/context/phase differs";
  let events,phases,_=actual in
  if not(List.mem "pending"phases)then failwith "staged command did not suspend";
  List.iter(fun(name,_,scope)->if name<>"driver"&&scope<>Some 700 then failwith "primitive escaped command Lwt context")
   (List.filter(fun(_,payload,_)->payload<>"cancelled")events)in
 List.iter(fun rg->List.iter(fun finish->
  compare rg "out"["a";"tree/a"]finish;
  compare rg "err"["a";"tree/a";"missing"]finish;
  compare rg "err"["--unknown"]finish)[0;1;2])[false;true];
 List.iter(fun finish->compare true "out"["--type-list"]finish)[0;1;2];
 Printf.printf "PASS: later output/diagnostic cancellation, rejection and Lwt contexts preserve frozen phases.\n%!"
let scan_contracts()=
 let compare text=
  let indices=ref[]in let cursor:P.binary_cursor={binary_size=String.length text;binary_code=(fun index->indices:=index:: !indices;Char.code text.[index])}in
  let actual=P.binary_test cursor and expected=Cmd.is_binary text in
  let span=min(String.length text)65536 in
  let consumed=match String.index_opt text '\000'with Some at when at<span->at+1|_->span in
  incr checked;if actual<>expected || List.rev !indices<>List.init consumed Fun.id then failwith "binary cursor result/consumed span differs"in
 for byte=0 to 255 do compare(String.make 1(Char.chr byte))done;
 List.iter(fun size->compare(String.make size 'x');List.iter(fun at->if at<size then let text=Bytes.make size 'x'in Bytes.set text at '\000';compare(Bytes.to_string text))[0;1;65534;65535;65536;65537])
 [0;1;2;127;65535;65536;65537;131072];
 Printf.printf "PASS: binary cursor scans preserve exact consumed input and 64 KiB window.\n%!"
let ()=
 if Array.length Sys.argv=4 && Sys.argv.(1)="--bench-binary"then begin
  let text=String.make 65536 'x'and repetitions=int_of_string Sys.argv.(3)in
  let scan=if Sys.argv.(2)="old"then(fun()->Cmd.is_binary text)else(fun()->P.binary_test(A.native.P.make_binary_cursor text))in
  let hits=ref 0 in Gc.full_major();let allocated=Gc.allocated_bytes()and started=Sys.time()in for _=1 to repetitions do if scan()then incr hits done;
  Printf.printf "mode=%s iterations=%d bytes=%d hits=%d cpu=%.6f allocated=%.0f\n%!"Sys.argv.(2)repetitions(String.length text)!hits(Sys.time()-.started)(Gc.allocated_bytes()-.allocated);exit 0
 end
let large_operands amount=
 let operands=List.init amount(fun _->"tree/a")in
 incr checked;if P.count_list operands<>List.length operands then failwith "full operand count differs";
 List.iter(fun rg->ignore(check ~rg ~stub:true((if rg then ["-q";"a"]else["-r";"-q";"a"])@operands)))[false;true];
 Printf.printf "PASS: %d operands preserve full counts and grep/rg command phases, names and state.\n%!"amount
let ()=
 if Array.length Sys.argv=3 && Sys.argv.(1)="--large-operands"then begin large_operands(int_of_string Sys.argv.(2));exit 0 end
let ()=
 if Array.length Sys.argv=4 && Sys.argv.(1)="--bench-lines"then begin
  let text=String.make(int_of_string Sys.argv.(3))'a'in
  let result=if Sys.argv.(2)="old"then Cmd.lines text else P.lines A.native text in
  Printf.printf "lines=%d bytes=%d\n%!"(List.length result)(List.fold_left(fun n text->n+String.length text)0 result);exit 0
 end
let frozen_factory () =
 let module F = Ocaml_search_command_adapter_reference in
 let run frozen =
  let read_count = ref 0 and token = Failure "partially applied read_path" in
  let cwd = Bytes.to_string (Bytes.of_string "/factory") in
  let ctx : Cmd.ctx = {
   cwd; env = []; piped = true; out = (fun _ -> Lwt.return_unit);
   err = (fun _ -> Lwt.return_unit); stdin = (fun () -> Lwt.return "input");
   run = (fun _ ~stdin:_ ~out:_ -> assert false);
  } in
  let read_path actual =
   if actual != ctx then failwith "read_path received a different context";
   incr read_count;
   fun path -> Lwt.return (Ok path)
  in
  let runtime = { Walk.native with read_path } in
  let aliases read_string ops =
   P.(ops.op_stdin == ctx.stdin, ops.op_read_string == read_string,
      ops.op_emit Stdout == ctx.out, ops.op_emit Stderr == ctx.err,
      ops.op_child == Hashtbl.find_opt, ops.op_piped (), !read_count)
  in
  let failure = { runtime with read_path = (fun _ -> raise token) } in
  let initial, exact =
   if frozen then
    let mk runtime = F.operations runtime ctx (fun _ _ _ _ _ _ -> Lwt.return_unit) in
    let runtime = { Search_walk_adapter.runtime with read_path } in
    let failure = { runtime with read_path = (fun _ -> raise token) } in
    let initial = aliases runtime.read_string (mk runtime) in
    let exact = try ignore (mk failure); false with e -> e == token in
    initial, exact
   else
    let mk runtime = N.command_operations A.primitives runtime ctx (fun _ _ _ _ _ _ -> Lwt.return_unit) in
    let initial = aliases runtime.read_string (mk runtime) in
    let exact = try ignore (mk failure); false with e -> e == token in
    initial, exact
  in
  initial, exact
 in
 let expected = (true, true, true, true, true, true, 1), true in
 if run true <> expected || run false <> expected then
  failwith "native factory changed primitive identity or the partial read_path throw phase";
 Printf.printf "PASS: exact frozen factory preserves direct primitive aliases and partial read_path exception identity.\n%!"

let weak value =
 let reference = Weak.create 1 in
 Weak.set reference 0 (Some value);
 fun () -> Weak.check reference 0

let[@inline never] pending_factory frozen rg args =
 let module F = Ocaml_search_command_adapter_reference in
 let output, wake = Lwt.task () in
 let callback_owner = Bytes.create 8192 in
 let unused_owner = Bytes.create 16384 in
 let observed = ref [] in
 let out text =
  observed := [text, Lwt.state output] ;
  ignore (Sys.opaque_identity callback_owner);
  output
 in
 let err text =
  ignore (Sys.opaque_identity unused_owner);
  out text
 in
 let ctx : Cmd.ctx = {
  cwd = "/"; env = []; piped = false; stdin = (fun () -> Lwt.return "");
  out; err; run = (fun _ ~stdin:_ ~out:_ -> assert false);
 } in
 let alive = [weak ctx; weak out; weak err; weak callback_owner; weak unused_owner] in
 let search _ _ _ _ _ text = ctx.out text in
 let result =
  if frozen then (if rg then F.rg else F.grep) Search_walk_adapter.runtime ctx search args
  else (if rg then N.rg_command else N.grep_command) A.primitives A.native Walk.native ctx search args
 in
 result, wake, alive, !observed

let frozen_lifetimes () =
 let run frozen rg args finish =
  fixture ();
  let result, wake, alive, initial = pending_factory frozen rg args in
  let observation () =
   Gc.full_major ();
   Gc.full_major ();
   List.map (fun read -> read ()) alive
  in
  let pending = observation () in
  if Lwt.state result <> Lwt.Sleep then failwith "missing frozen Search output suspension";
  let reason = Failure "pending Search output" in
  (match finish with
   | 0 -> Lwt.wakeup wake ()
   | 1 -> Lwt.wakeup_exn wake reason
   | _ -> Lwt.cancel result);
  let status = match Lwt.state result with
   | Lwt.Return code -> code
   | Lwt.Fail error when error == reason -> -1
   | Lwt.Fail Lwt.Canceled -> -2
   | _ -> failwith "unexpected Search output outcome"
  in
  pending, observation (), status, initial
 in
 List.iter (fun (rg,args) ->
  List.iter (fun finish ->
   let expected = run true rg args finish in
   let actual = run false rg args finish in
   if actual <> expected then failwith "Search pending factory Weak trace differs"
  ) [0;1;2]
 ) [false,["--help"]; false,["--unknown"]; true,["--type-list"]; true,["a";"tree/a"]];
 Printf.printf "PASS: 12 exact frozen pending Search owner Weak traces across settlement, rejection and cancellation.\n%!"

let native_walk_record () =
 fixture ();
 let old = Search_walk_adapter.runtime and current = Walk.native in
 assert (current.read_string == Vfs.read_string && current.read_path == Cmd.read_path);
 assert (old.read_string == current.read_string && old.read_path == current.read_path);
 let payload = Bytes.to_string (Bytes.of_string "walk-built-in") in
 let node = Vfs.new_file payload in
 assert (Walk.kind_of_node node = Search_walk_adapter.kind node);
 node.Vfs.kind <- Vfs.Builtin payload;
 (match Walk.kind_of_node node, Search_walk_adapter.kind node with
  | Search_walk.Kind_builtin lhs, Search_walk.Kind_builtin rhs ->
   assert (lhs == payload && rhs == payload)
  | _ -> failwith "live traversal kind didn't read the original builtin payload");
 let ignored () = Some false and directory_ok () = true in
 let file_ok () = true and directory_excluded () = false in
 let new_intrinsics = Walk.intrinsics ~ignored ~directory_ok ~file_ok ~directory_excluded in
 let old_intrinsics = Search_walk_adapter.intrinsics ~ignored ~directory_ok ~file_ok ~directory_excluded in
 assert (new_intrinsics.Search_walk.native_ignored == ignored &&
   new_intrinsics.native_directory_ok == directory_ok &&
   new_intrinsics.native_file_ok == file_ok &&
   new_intrinsics.native_directory_excluded == directory_excluded);
 let first read text =
  try Ok (read text) with Invalid_argument error -> Error error in
 List.iter (fun text ->
  assert (first old_intrinsics.native_first text = first new_intrinsics.native_first text))
  [""; "a"; "\000"; "\255a"];
 let observe resolve lookup =
  fixture ();
  let[@inline never] prepare () =
   let cwd = Bytes.to_string (Bytes.of_string "/tree") in
   let cwd_lease = Weak.create 1 in
   Weak.set cwd_lease 0 (Some cwd);
   (* Applying only the cwd leaves both VFS operations unstarted. *)
   (ref (Some (resolve ~cwd, lookup ~cwd)), cwd_lease)
  in
  let pending, lease = prepare () in
  Gc.full_major ();
  assert (Weak.check lease 0);
  let[@inline never] call () =
   let resolve, lookup = Option.get !pending in
   let target = Vfs.new_file "new child" in
   let tree, _ = Vfs.resolve ~cwd:"/" "/tree" in
   Vfs.add tree "partial-walk" target;
   let node, display = resolve "partial-walk" in
   assert (node == target);
   (match lookup "partial-walk" with Some other -> assert (other == target) | _ -> assert false);
   assert (lookup "missing-partial-walk" = None);
   let absent =
    match resolve "missing-partial-walk" with
    | _ -> failwith "partial walk entered an absent path"
    | exception Vfs.Err errno -> errno in
   pending := None;
   display, absent
  in
  let outcome = call () in
  Gc.full_major (); Gc.full_major ();
  assert (not (Weak.check lease 0));
  outcome
 in
 assert (observe old.resolve old.lookup = observe current.resolve current.lookup);
 print_endline "PASS: generated walk record borrows VFS/Cmd readers, live nodes and labelled partial cwd leases"

let ()=
 native_walk_record ();
 frozen_factory ();
 frozen_lifetimes ();
 staged_contexts();
 scan_contracts();
 large_operands 200000;
 let flags=[[];["-r"];["-R"];["-r";"-q"];["-r";"-h"];["-r";"-H"];["-r";"--exclude-dir=skip"];["-r";"--include=a"];["-R";"--exclude=b"];
 ["-r";"-n";"-C1"];["-r";"-l"];["-r";"-L"];["-r";"-o"];["-r";"-a"];["-r";"-I"];["-r";"-m0"];["-r";"-s"]]in
 let paths=[[];["tree"];["tree/"];["tree/sub"];["tree/a";"missing"];["tree/builtin"];["tree/chr"];["empty"];["-"];["-";"-"];["tree/broken"]]in
 List.iter(fun opts->List.iter(fun paths->List.iter(fun stub->List.iter(fun mutate->ignore(check ~stub ~mutate(opts@["a"]@paths)))[false;true])[false;true])paths)flags;
 let cases=[[];["--help"];["--version"];["--unknown"];["-e"];["-e";"["];["-f";"missing"];["-f";"empty-patterns";"tree/a"];
 ["-f";"patterns";"-f";"other-patterns";"tree/a"];["-f";"missing";"-f";"patterns";"tree/a"];["-f";"-";"tree/a"];["a";"-"];["-R";"a";"tree"]]in
 List.iter(fun args->for mode=0 to 4 do List.iter(fun stub->let count=check ~mode ~stub ~mutate:true args in for fault=0 to count do ignore(check ~fault ~mode ~stub ~mutate:true args)done)[false;true]done)cases;
 for fault=0 to 90 do ignore(check ~fault ~cycle:true ~stub:true["-R";"a";"tree"])done;
 let rng=Random.State.make[|0x47524550;0x534f4d41|]in
 for _=1 to 3000 do
  let opts=List.nth flags(Random.State.int rng(List.length flags))and path=List.nth paths(Random.State.int rng(List.length paths))in
  let pattern=List.nth["a";"b";"^";"[";""](Random.State.int rng 5)in
  ignore(check ~stub:(Random.State.bool rng) ~mutate:(Random.State.bool rng) ~mode:(Random.State.int rng 5)(opts@[pattern]@path))
 done;
 ignore(check("-f"::"missing"::List.concat_map(fun _->["-f";"patterns"])(List.init 30000 Fun.id)@["tree/a"]));
 let rg_flags=[[];["--files"];["-L"];["--hidden"];["--no-hidden"];["--no-ignore"];["--no-ignore-dot"];["--no-ignore-vcs"];["--no-require-git"];["-u"];["-uu"];["-uuu"];["-q"];["--heading"];["--vimgrep"];["-g";"*";"-g";"!sub/**"];["-t";"txt"];["-T";"txt"];["--type-add";"mine:*";"-t";"mine"];["--ignore-file";"extra-ignore"];["-d0"];["-d1"];["-d2"];["-d-1"];["--no-messages"];["-0"]]in
 List.iter(fun opts->List.iter(fun path->List.iter(fun stub->List.iter(fun mutate->ignore(check ~rg:true ~stub ~mutate(opts@["a"]@path)))[false;true])[false;true])paths)rg_flags;
 let rg_cases=cases@[["--type-list"];["--type-add";"x:*.x";"--type-list"];["--json"];["-U"];["--files";"tree"];["-L";"--hidden";"--ignore-file";"extra-ignore";"a";"tree"];["-d0";"--ignore-file";"missing";"a";"tree"]]in
 List.iter(fun args->for mode=0 to 4 do List.iter(fun stub->let count=check ~rg:true ~mode ~stub ~mutate:true args in for fault=0 to count do ignore(check ~rg:true ~fault ~mode ~stub ~mutate:true args)done)[false;true]done)rg_cases;
 List.iter(fun args->let count=check ~rg:true ~mutate_rules:true args in for fault=0 to count do ignore(check ~rg:true ~mutate_rules:true ~fault args)done)
  [["a";"tree"];["--hidden";"a";"tree"];["--files";"tree"];["--no-ignore";"a";"tree"]];
 List.iter(fun rg->List.iter(fun args->ignore(check ~rg ~cancel:true ~mode:5 args);ignore(check ~rg ~stub:true ~mutate:true ~cancel:true ~mode:5 args))
  [["--help"];["a";"-"];["-f";"patterns";"tree/a"];["a";"tree/a"];["-r";"a";"tree"]])[false;true];
 for fault=0 to 120 do ignore(check ~rg:true ~fault ~cycle:true ~stub:true["-L";"a";"tree"])done;
 for _=1 to 3000 do let opts=List.nth rg_flags(Random.State.int rng(List.length rg_flags))and path=List.nth paths(Random.State.int rng(List.length paths))in
  ignore(check ~rg:true ~stub:(Random.State.bool rng) ~mutate:(Random.State.bool rng) ~mode:(Random.State.int rng 5)(opts@["a"]@path))done;
 for bits=0 to 127 do List.iter(fun before->List.iter(fun hit->List.iter(fun explicit->List.iter(fun text->
  ignore(binary_check bits before hit explicit text))["";"a";"b\000a";"\000";"a\000\nb\n"])[false;true])[false;true])[false;true]done;
 List.iter(fun bits->List.iter(fun before->List.iter(fun hit->List.iter(fun explicit->for mode=0 to 4 do
  let count=binary_check ~mode bits before hit explicit "a\000b\n"in
  for fault=0 to count do ignore(binary_check ~fault ~mode bits before hit explicit "a\000b\n")done
 done;ignore(binary_check ~mode:5 ~cancel:true bits before hit explicit "a\000b\n"))[false;true])[false;true])[false;true])[0;1;2;4;8;16;32;64;66;127];
 List.iter(fun position->ignore(binary_check ~position 64 true true true "a\000b"))[min_int;-1;0;1;max_int];
 List.iter(fun text->List.iter(fun bits->ignore(binary_check bits true true false text))[0;2;64;66])
  [String.make 65535 'a'^"\000";String.make 65536 'a'^"\000";String.make 65537 'a'^"\000";String.make 65536 'a'];
 Printf.printf "PASS: %d grep/rg command and binary flow sequencing/state/ordered primitive/fault/Lwt-phase comparisons match frozen OCaml, including short-circuit pattern files, mutable names/selections, live VFS nodes and bounded cycle observations.\n" !checked

let () =
 let check frozen actual source =
   assert (actual = frozen);
   List.iter2 (fun (names, _) (borrowed, _) -> assert (names == borrowed)) source actual in
 let module Options = Search_options in
 let module Old = Search_options_adapter in
 check (Old.spec Options.grep_spec) Search.grep_spec Options.grep_spec;
 check (Old.spec Options.rg_spec) Search.rg_spec Options.rg_spec;
 let names = [Bytes.to_string (Bytes.of_string "borrowed-key")] in
 let source = [names, Options.Option_none; names, Options.Option_required; names, Options.Option_optional] in
 let fresh = Search_options_runtime.spec source in
 check (Old.spec source) fresh source;
 assert (fst (List.hd fresh) == names);
 print_endline "PASS: both published Search option tables preserve nominal tags and borrow every original name list."
