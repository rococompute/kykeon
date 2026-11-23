open Lwt.Infix
module R=Ocaml_search_command_reference
module A=Search_command_adapter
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
  let runtime:Search_walk_adapter.runtime={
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
   end else Search.search_file ctx o s m ~label ~explicit text in
  let base=A.operations runtime ctx new_search in
  let ops={base with A.getopt=(fun numeric spec args->R.Cmd.getopt ?numeric(A.spec spec)args);
   entries=R.Cmd.sorted_entries;builtin=R.Cmd.builtin_image;child=R.Hashtbl.find_opt;dirname=R.Filename.dirname;
   build=(fun options patterns->let syntax=match options.P.match_syntax with P.Match_bre->Regex.Bre|P.Match_ere->Regex.Ere|P.Match_rust->Regex.Rust in
    R.build ~syntax ~fixed:options.match_fixed ~icase:options.match_icase ~word:options.match_word ~line:options.match_line ~smart:options.match_smart patterns);
   options=(fun output with_name->R.emit "options"[];A.configured output with_name)}in
  R.search_hook:=Some old_search;
  R.reset ?fault();let result=phase ~cancel(fun()->if original then (if rg then R.rg_with else R.grep_with)runtime ctx args else (if rg then A.rg_with_ops else A.grep_with_ops) ~native ops args)in
  let events=List.rev !(R.events)and snapshots=List.rev !snapshots in R.reset();result,events,snapshots,!input,!out_count in
 let expected=run true and actual=run false in incr checked;
 if expected<>actual then begin
  Printf.eprintf "Search command mismatch #%d args=%s mode=%d stub=%b mutate=%b cycle=%b fault=%s\n" !checked(String.concat " "args)mode stub mutate cycle(match fault with None->"none"|Some n->string_of_int n);
  List.iter(fun(label,((phase,result),events,_,_,_))->Printf.eprintf "%s %s %s\n"label phase(match result with Ok n->string_of_int n|Error s->s);List.iter(fun(n,vs)->Printf.eprintf "%s %s\n"n(String.concat ","(List.map(Printf.sprintf "%S")vs)))events)["old",expected;"soma",actual];failwith "search command differs"
 end;
 let _,events,_,_,_=expected in List.length events
let ()=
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
 Printf.printf "PASS: %d grep/rg command sequencing/state/ordered primitive/fault/Lwt-phase comparisons match frozen OCaml, including short-circuit pattern files, mutable names/selections, live VFS nodes and bounded cycle observations.\n" !checked
