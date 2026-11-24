module F=Kernel_filesystem
module N=Kernel_filesystem_adapter
module O=Ocaml_kernel_filesystem_adapter_reference
exception Fault of int
let checks=ref 0
let ensure label condition=incr checks;if not condition then failwith label
let old_ops (n:(string,string,string,string,string,string,string)N.effects):(string,string,string,string,string,string,string)O.effects={
text=n.text;texts=n.texts;word=n.word;ranges=n.ranges;threads=n.threads;sp=n.sp;fd=n.fd;view=n.view;node=n.node;node_time=n.node_time;node_ino=n.node_ino;node_mode=n.node_mode;node_size=n.node_size;node_type=n.node_type;normalize=n.normalize;resolve=n.resolve;parent=n.parent;file=n.file;make=n.make;console=n.console;add=n.add;arg=n.arg;path_arg=n.path_arg;lookup=n.lookup;directory=n.directory;symlink=n.symlink;entries=n.entries;find=n.find;table_length=n.table_length;remove=n.remove;now=n.now;mtime=n.mtime;set_cwd=n.set_cwd;install=n.install;poke=n.poke;zero=n.zero;write64=n.write64;write_stat=n.write_stat;truncate=n.truncate
}
let trial ?(lifetimes=false) syscall original mode fault recipe=
 let key=Lwt.new_key()and events=ref[]and calls=ref 0 and error=Fault fault in
 let watched=Array.init 3(fun _->Weak.create 1)in
 let observe()=if lifetimes then(Gc.full_major();Gc.full_major();Array.to_list(Array.map(fun weak->Weak.check weak 0)watched))else[]in
 let emit name=incr calls;events:=(name,Lwt.get key,observe())::!events;if !calls=fault then raise error in
 let payload=Bytes.to_string(Bytes.make 1009 'p')and waiting,wake=Lwt.task()in
 let borrow value=ensure"borrowed primitive argument"(value==payload)in
 let n:(string,string,string,string,string,string,string)N.effects={
 text=(fun p _->borrow p;emit"text";payload);texts=(fun p _->borrow p;emit"texts";[payload]);
 word=(fun p _->borrow p;emit"word";17);ranges=(fun p _->borrow p;emit"ranges";[0,17]);
 threads=(fun p->borrow p;emit"threads";[payload]);sp=(fun t->borrow t;emit"sp";17);
 fd=(fun p _->borrow p;emit"fd";Some payload);view=(fun o->borrow o;emit"view";{F.object_type=F.Object_regular payload;object_path=payload});
 node=(fun n->borrow n;emit"node";F.Node_directory payload);node_time=(fun n->borrow n;emit"node_time";payload);
 node_ino=(fun n->borrow n;emit"ino";17);node_mode=(fun n->borrow n;emit"mode";17);
 node_size=(fun n->borrow n;emit"size";17);node_type=(fun n->borrow n;emit"type";17);
 normalize=(fun ~cwd path->borrow cwd;borrow path;emit"normalize";payload);
 resolve=(fun follow cwd path->borrow cwd;borrow path;emit"resolve";if follow then Ok(payload,payload)else Error 7);
 parent=(fun cwd path->borrow cwd;borrow path;emit"parent";Ok(payload,payload));
 file=(fun _ contents->borrow contents;emit"file";payload);
 make=(fun _ path _->borrow path;emit"make";payload);console=(fun()->emit"console";Some payload);
 add=(fun a b c->borrow a;borrow b;borrow c;emit"add");
 arg=(fun _->emit"arg";17);path_arg=(fun _->emit"path";payload);
 lookup=(fun _ cwd path->borrow cwd;borrow path;emit"lookup";Some payload);
 directory=(fun _->emit"directory";payload);symlink=(fun text _->borrow text;emit"symlink";payload);
 entries=(fun node->borrow node;emit"entries";payload);find=(fun table name->borrow table;borrow name;emit"find";Some payload);
 table_length=(fun table->borrow table;emit"length";17);remove=(fun table name->borrow table;borrow name;emit"remove");
 now=(fun()->emit"now";payload);mtime=(fun n t->borrow n;borrow t;emit"mtime");
 set_cwd=(fun p cwd->borrow p;borrow cwd;emit"cwd");install=(fun p o _->borrow p;borrow o;emit"install";17);
 poke=(fun _ text->borrow text;emit"poke");zero=(fun _ _->emit"zero");write64=(fun _ _->emit"write64");write_stat=(fun _ _ _->emit"stat");
 truncate=(fun node _->borrow node;emit"truncate";match mode with 0->Lwt.return_unit|1->Lwt.fail error|2|3|4->waiting|_->raise error)
 }in
 let marker=ref payload and vector=[|payload|]in
 let value=marker,vector in
 ensure"polymorphic done borrowed tuple"(N.perform n(F.Fs_done value)==value&&O.perform(old_ops n)(F.Fs_done value)==value);
 let watch slot value=Weak.set watched.(slot)0(Some value)in
 let[@inline never] start()=
  let action=recipe watch emit payload in watch 0(Obj.repr action);
  if syscall then `Promise(if original then O.syscall(old_ops n)action else N.syscall n action)
  else `Value(match (if original then O.perform(old_ops n)action else N.perform n action) with F.Fs_return value->value|_->assert false)in
 let answer=try Lwt.with_value key(Some 17)start with e->`Throw(e==error,Printexc.to_string e)in
 let state()=match answer with `Throw e->`Throw e|`Value value->`Value value|`Promise p->match Lwt.state p with
  Lwt.Sleep->`Sleep|Lwt.Return status->`Return status|Lwt.Fail e->`Fail(e==error,Printexc.to_string e)in
 let before=state()in if lifetimes then emit"lifetime.pending";
 Lwt.with_value key(Some 99)(fun()->match mode,answer with
  |2,_->if Lwt.is_sleeping waiting then Lwt.wakeup wake()
  |3,_->if Lwt.is_sleeping waiting then Lwt.wakeup_exn wake error
  |4,`Promise p->Lwt.cancel p|_->());
 if lifetimes then emit"lifetime.after";
 before,state(),List.rev !events
let done_=F.Fs_done(F.Fs_return 23)
let next emit name _=emit name;done_
let string_next emit name payload value=ensure"borrowed primitive result"(payload==value);next emit name value
let string_recipe ctor _ emit payload=ctor payload(string_next emit"next"payload)
let recipes=[
 "done",(fun _ _ _->done_);
 "text",(fun _ emit p->F.Fs_text(p,F.Process_cwd,string_next emit"next"p));
 "texts",(fun _ emit p->F.Fs_texts(p,F.Process_env,fun values->ensure"borrowed text list"(List.hd values==p);next emit"next"values));
 "word",(fun _ emit p->F.Fs_word(p,F.Process_pid,next emit"next"));
 "ranges",(fun _ emit p->F.Fs_ranges(p,true,next emit"next"));
 "threads",(fun _ emit p->F.Fs_threads(p,next emit"next"));
 "sp",(fun _ emit p->F.Fs_sp(p,next emit"next"));
 "fd",(fun _ emit p->F.Fs_fd(p,7,next emit"next"));
 "object",(fun _ emit p->F.Fs_object(p,next emit"next"));
 "node",(fun _ emit p->F.Fs_node(p,next emit"next"));
 "time",string_recipe(fun p next->F.Fs_node_time(p,next));
 "ino",(fun _ emit p->F.Fs_node_ino(p,next emit"next"));
 "mode",(fun _ emit p->F.Fs_node_mode(p,next emit"next"));
 "size",(fun _ emit p->F.Fs_node_size(p,next emit"next"));
 "type",(fun _ emit p->F.Fs_node_type(p,next emit"next"));
 "normalize",(fun _ emit p->F.Fs_normalize(p,p,string_next emit"next"p));
 "resolve.ok",(fun _ emit p->F.Fs_resolve(true,p,p,fun reply->(match reply with F.Fs_ok(a,b)->ensure"borrowed resolve pair"(a==p&&b==p)|_->assert false);next emit"next"reply));
 "resolve.error",(fun _ emit p->F.Fs_resolve(false,p,p,fun reply->ensure"native errno conversion"(reply=F.Fs_error 7);next emit"next"reply));
 "parent",(fun _ emit p->F.Fs_parent(p,p,next emit"next"));
 "file",(fun _ emit p->F.Fs_file(Some 7,p,string_next emit"next"p));
 "make",(fun _ emit p->F.Fs_make(7,p,F.Make_regular p,string_next emit"next"p));
 "console",(fun _ emit _->F.Fs_console(next emit"next"));
 "add",(fun _ _ p->F.Fs_add(p,p,p,done_));
 "arg",(fun _ emit _->F.Fs_arg(7,next emit"next"));
 "path",(fun _ emit p->F.Fs_path(7,string_next emit"next"p));
 "lookup",(fun _ emit p->F.Fs_lookup(true,p,p,next emit"next"));
 "directory",(fun _ emit p->F.Fs_directory(7,string_next emit"next"p));
 "symlink",(fun _ emit p->F.Fs_symlink(p,7,string_next emit"next"p));
 "entries",string_recipe(fun p next->F.Fs_entries(p,next));
 "find",(fun _ emit p->F.Fs_find(p,p,next emit"next"));
 "length",(fun _ emit p->F.Fs_table_length(p,next emit"next"));
 "remove",(fun _ _ p->F.Fs_remove(p,p,done_));
 "now",(fun _ emit p->F.Fs_now(string_next emit"next"p));
 "mtime",(fun _ _ p->F.Fs_mtime(p,p,done_));
 "cwd",(fun _ _ p->F.Fs_set_cwd(p,p,done_));
 "install",(fun _ emit p->F.Fs_install(p,p,true,next emit"next"));
 "poke",(fun _ _ p->F.Fs_poke(7,p,done_));
 "zero",(fun _ _ _->F.Fs_zero(7,17,done_));
 "write64",(fun _ _ _->F.Fs_write64(7,17,done_));
 "stat",(fun _ _ p->F.Fs_write_stat(false,7,{F.stat_mode=7;stat_ino=7;stat_size=7;stat_time=p;stat_device=7},done_));
 "stack.empty",(fun _ emit _->F.Fs_stack_scan(0,17,[],next emit"next"));
 "stack.scan",(fun _ emit p->F.Fs_stack_scan(0,18,[p;p],next emit"next"))
]
let describe(_,_,events)=String.concat";"(List.map(fun(name,_,roots)->name^":"^String.concat""(List.map(fun root->if root then"1"else"0")roots))events)
let check_recipe syscall (name,recipe)=
 for mode=0 to 5 do
  let _,_,events=trial syscall true mode max_int recipe in
  for fault=0 to List.length events+1 do
   let old=trial syscall true mode fault recipe and current=trial syscall false mode fault recipe in
   ensure(Printf.sprintf"filesystem frozen %s mode%d fault%d"name mode fault)(old=current)
  done;
  let old=trial ~lifetimes:true syscall true mode max_int recipe and current=trial ~lifetimes:true syscall false mode max_int recipe in
  if old<>current then failwith(Printf.sprintf"filesystem lifetime %s mode%d old=%s new=%s"name mode(describe old)(describe current));
  ensure("filesystem lifetime "^name)(old=current)
 done
let completion_recipe node watch emit payload=
 let continuation=F.Fs_text(payload,F.Process_cwd,fun _->emit"mapped.next";F.Fs_done 29)in
 let completion=F.Fs_after_unit((if node then Some payload else None),0,continuation)in
 watch 1(Obj.repr completion);watch 2(Obj.repr continuation);F.Fs_done completion
let ()=
 List.iter(check_recipe false)recipes;
 List.iter(check_recipe true)["ready",(fun _ _ _->F.Fs_done(F.Fs_return 7));
  "mapped.none",completion_recipe false;"mapped.node",completion_recipe true;
 "dynamic.none",(fun watch emit payload->F.Fs_text(payload,F.Process_cwd,fun _->completion_recipe false watch emit payload));
 "dynamic.node",(fun watch emit payload->F.Fs_text(payload,F.Process_cwd,fun _->completion_recipe true watch emit payload))];
 let recipe _ emit payload=
  let rec loop count=if count=0 then done_ else F.Fs_text(payload,F.Process_cwd,fun _->loop(count-1))in loop 100001 in
 ensure"100001 native filesystem steps"(trial false true 0 max_int recipe=trial false false 0 max_int recipe);
 Printf.printf"PASS: %d frozen filesystem executor checks: all primitive actions, labelled normalize, aliases, exact fault/context boundaries, action/completion/next Weak phases, ready/pending/rejected/canceled maps and100001 steps.\n%!" !checks
