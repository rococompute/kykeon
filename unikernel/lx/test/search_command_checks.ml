module O=Ocaml_search_reference
module N=Search
let checked=ref 0
let fail message=failwith("search command differential: "^message)
let fixture ()=
 Hashtbl.clear(Vfs.entries Vfs.root);
 List.iter(fun path->ignore(Vfs.mkdir_p path))["/tree/src/nested";"/tree/skip_dir";"/tree/.git";"/tree/.secret";"/empty"];
 List.iter(fun(path,text)->Vfs.write_file path text)
 ["/tree/a.txt","a\nb\na\n";"/tree/b.log","beta\n";"/tree/binary","a\000b\na\n";
  "/tree/skip_me.txt","a\n";"/tree/skip_keep.txt","a\n";"/tree/skip_dir/item","a\n";
  "/tree/src/ok.c","a\nbeta\n";"/tree/src/no.tmp","a\n";"/tree/src/keep.tmp","a\n";
  "/tree/src/nested/deep.txt","a\n";"/tree/.hidden","a\n";"/tree/.secret/item","a\n";
  "/tree/.git/config","a\n";"/tree/hidden_by_git.txt","a\n";
  "/tree/.ignore","skip*\n!skip_keep.txt\n";"/tree/.rgignore","*.log\n";
  "/tree/.gitignore","hidden_by_git.txt\n";"/tree/src/.ignore","*.tmp\n!keep.tmp\n";
  "/tree/extra.rules","*.c\n!src/ok.c\n";"/tree/patterns","a\nbeta\n";"/tree/empty.patterns",""];
 Vfs.install "/tree/link_src"(Vfs.mk(Vfs.Symlink "src")0o777);
 Vfs.install "/tree/link_file"(Vfs.mk(Vfs.Symlink "a.txt")0o777);
 Vfs.install "/tree/.hidden_link"(Vfs.mk(Vfs.Symlink "a.txt")0o777);
 Vfs.install "/tree/broken"(Vfs.mk(Vfs.Symlink "missing")0o777);
 Vfs.install "/tree/builtin"(Vfs.mk(Vfs.Builtin "tool")0o755);
 Vfs.install "/tree/null"(Vfs.mk(Vfs.Chr "null")0o666)
let observed f=try Ok(f())with e->Error(Printexc.to_string e)
let phase f=try let p=f()in
 let state=match Lwt.state p with Lwt.Sleep->"pending"|Lwt.Return _->"resolved"|Lwt.Fail _->"rejected"in
 state,observed(fun()->Lwt_main.run p)
 with e->"thrown",Error(Printexc.to_string e)
let external_event event=List.exists(fun prefix->Cmd.starts_with prefix event)["vfs-";"out:";"err:";"stdin"]
let delayed mode work=match mode with
 |1->failwith "injected search I/O failure"|2->Lwt.fail(Failure "injected search I/O failure")
 |3->Lwt.bind(Lwt.pause())(fun()->work())
 |4->Lwt.bind(Lwt.pause())(fun()->Lwt.fail(Failure "injected search I/O failure"))
 |_->work()
let command ?fault ?(mode=0) ?(cwd="/") ?(piped=false) rg args =
 let make_context log=
  let reads=ref 0 in
  {Cmd.cwd;env=[];piped;
   out=(fun text->log("out:"^text);delayed mode(fun()->Lwt.return_unit));
   err=(fun text->log("err:"^text);delayed mode(fun()->Lwt.return_unit));
   stdin=(fun()->incr reads;log("stdin:"^string_of_int !reads);delayed mode(fun()->Lwt.return(if !reads=1 then "a\nbeta\n" else "a\nx\n")));
   run=(fun _ ~stdin:_ ~out:_->Lwt.return 0)}in
 O.primitive_enabled:=external_event;O.primitive_trace:=[];O.fault_after:=fault;
 O.native_read_hook:=(fun node->delayed mode(fun()->Vfs.read_string node));
 O.native_path_hook:=(fun ctx path->delayed mode(fun()->Cmd.read_path ctx path));
 let old_ctx=make_context O.trace in
 let old=phase(fun()->if rg then O.rg old_ctx args else O.grep old_ctx args)in
 let expected= !(O.primitive_trace)in
 let trace=ref [] and remaining=ref fault in
 let log event=trace:=event::!trace;match !remaining with Some 0->failwith "injected search primitive fault"|Some n->remaining:=Some(n-1)|None->()in
 let runtime : Search_command_native.runtime={
  resolve=(fun ~cwd path->log("vfs-resolve:"^cwd^":"^path);Vfs.resolve ~cwd path);
  lookup=(fun ~cwd path->log("vfs-lookup:"^cwd^":"^path);Vfs.lookup ~cwd path);
  read_string=(fun node->log("vfs-read:"^string_of_int node.Vfs.ino);delayed mode(fun()->Vfs.read_string node));
  read_path=(fun ctx path->log("vfs-path:"^path);delayed mode(fun()->Cmd.read_path ctx path))}in
 let fresh_ctx=make_context log in
 let fresh=phase(fun()->if rg then N.rg_with runtime fresh_ctx args else N.grep_with runtime fresh_ctx args)in
 incr checked;
 if old<>fresh || expected<> !trace then
  fail(Printf.sprintf "%s %s mode=%d fault=%s"(if rg then "rg"else "grep")(String.concat " "args)mode(match fault with None->"none"|Some n->string_of_int n))
let plans ?fault bits name depth maximum kind =
 let flag n=bits land(1 lsl n)<>0 in
 let hidden=flag 0 and no_ignore=flag 1 and ignored=flag 2 and dir_ok=flag 3 and file_ok=flag 4 and follow=flag 5 in
 let old_kind,source_kind=match kind with 0->`Dir,Search_walk.Kind_directory|1->`File,Search_walk.Kind_file|2->`Symlink,Search_walk.Kind_symlink|_->`Other,Search_walk.Kind_other in
 let make ()=let trace=ref [] and remaining=ref fault in
  let log text=trace:=text::!trace;match !remaining with Some 0->failwith "injected plan fault"|Some n->remaining:=Some(n-1)|None->()in
  trace,(fun name->log "first";name.[0]),(fun()->log "ignore";Some ignored),
    (fun()->log "dir";dir_ok),(fun()->log "file";file_ok),(fun()->log "exclude";ignored)in
 let trace,first,ignore,dir,file,exclude=make()in
 let old=observed(fun()->let rg=O.rg_child_policy first ignore dir file hidden no_ignore name old_kind depth maximum in
   let grep=O.grep_child_policy exclude file old_kind follow in rg,grep)in
 let expected= !trace in
 let trace,first,ignore,dir,file,exclude=make()in
 let native={Search_walk.native_first=first;native_ignored=ignore;native_directory_ok=dir;native_file_ok=file;native_directory_excluded=exclude}in
 let fresh=observed(fun()->
  let rg=match Search_walk.rg_child_start native hidden no_ignore name with
   |Search_walk.Child_skip->`Skip
   |_->(match Search_walk.rg_child_kind native source_kind depth maximum with Search_walk.Child_walk next->`Walk next|Search_walk.Child_emit->`Emit|_->`Skip)in
  let grep=match Search_walk.grep_child native source_kind follow with Search_walk.Child_directory->`Directory|Search_walk.Child_resolve->`Resolve|Search_walk.Child_file->`File|_->`Skip in rg,grep)in
 incr checked;if old<>fresh || expected<> !trace then fail "traversal plan/order/native wrapping"
let run ()=
 fixture();
 for bits=0 to 63 do List.iter(fun name->List.iter(fun depth->List.iter(fun maximum->
  for kind=0 to 3 do plans bits name depth maximum kind done)
  [None;Some min_int;Some(-1);Some 0;Some 1;Some max_int]) [min_int;-1;0;1;max_int]) ["";"a";".git";".hidden"]done;
 for fault=0 to 6 do for bits=0 to 63 do plans ~fault bits ".hidden" max_int(Some 0)(bits mod 4)done done;
 let grep_options=[[];["-r"];["-R"];["-r";"--include=*.txt"];["-R";"--exclude-dir=src"];
  ["-r";"-n";"-H";"-A1";"-B1"];["-r";"-q"];["-r";"-c"];["-r";"-L"];
  ["-r";"-l"];["-r";"-o"];["-r";"-v"];["-r";"-I"];["-r";"-a"];
  ["-r";"--binary-files=text"];["-r";"--binary-files=without-match"];["-r";"-m0"];
  ["-r";"--exclude=*.txt"];["-r";"-h"];["-r";"-Z"];["-r";"-f";"tree/patterns"]]in
 let paths=[[];["tree"];["tree/"];["tree/src"];["tree/a.txt";"missing"];["-"];["tree/binary"];["tree/builtin"];["tree/null"];["tree/link_src"];["empty"]]in
 List.iter(fun opts->List.iter(fun paths->command false(opts@["a"]@paths))paths)grep_options;
 let rg_options=[[];["--files"];["--hidden"];["-L"];["-u"];["-uu"];["-uuu"];["--no-ignore"];
  ["--no-ignore-vcs"];["--no-ignore-dot"];["--no-require-git"];["-n";"--heading"];["--vimgrep"];
  ["--column"];["-r";"<$0>"];["-o"];["-q"];["-c"];["--count-matches"];["--files-without-match"];
  ["-g";"*.txt"];["-g";"*";"-g";"!src/**"];["--iglob";"*.C"];["-t";"c"];["-T";"txt"];
  ["--type-add";"custom:*.tmp";"-t";"custom"];["--ignore-file";"tree/extra.rules"];
  ["-d0"];["-d1"];["-d2"];["-d-1"];["-0"];["--binary"];["-a"];["--no-messages"]]in
 List.iter(fun opts->List.iter(fun paths->command true(opts@["a"]@paths))paths)rg_options;
 List.iter(fun rg->List.iter(fun args->command rg args)
  [[];["--help"];["--version"];["-e"];["--unknown"];["-f";"missing"];["-f";"-"];["-e";"["];["-e";""]]) [false;true];
 List.iter(fun args->command true args)
 [["--json"];["-U"];["--type-list"];["--type-add";"x:*.x";"--type-list"];["-t";"unknown";"a"];["--files";"tree"]];
 List.iter(fun rg->List.iter(fun args->command rg args)
 [["-f";"tree/patterns";"-f";"tree/a.txt";"tree/src/ok.c"];
  ["-f";"tree/a.txt";"-f";"tree/patterns";"-o";"tree/src/ok.c"];
  ["-f";"tree/empty.patterns";"tree/a.txt"];
  ["-f";"tree/empty.patterns";"-f";"tree/patterns";"tree/a.txt"]]) [false;true];
 List.iter(fun rg->List.iter(fun piped->command ~cwd:"/tree" ~piped rg["a"]) [false;true])[false;true];
 for mode=0 to 4 do List.iter(fun rg->List.iter(fun args->command ~mode rg args)
  [["-r";"a";"tree"];["a";"tree/a.txt"];["-f";"tree/patterns";"tree/a.txt"];["a";"-"];["--help"];["-e";"["]]) [false;true]done;
 for fault=0 to 45 do command ~fault false["-R";"a";"tree"];command ~fault true["-L";"--hidden";"a";"tree"]done;
 let empty=Vfs.new_file "a\n" in Vfs.add(fst(Vfs.resolve ~cwd:"/" "/tree"))""empty;
 List.iter(fun rg->List.iter(fun opts->command rg(opts@["a";"tree"])) [ [];["-r"];["--hidden"];["--no-ignore"];["--hidden";"--no-ignore"]])[false;true];
 O.native_read_hook:=(fun node->Vfs.read_string node);O.native_path_hook:=(fun ctx path->Cmd.read_path ctx path);
 O.primitive_enabled:=(fun _->true);O.fault_after:=None;
 !checked
