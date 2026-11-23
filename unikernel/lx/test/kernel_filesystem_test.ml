module F=Kernel_filesystem
module A=Kernel_filesystem_adapter
module R=Ocaml_kernel_filesystem_reference
module P=Kernel_process
open R
let native={F.parse_int=int_of_string_opt;length=String.length;substring=String.sub;basename=Filename.basename;
 sort_ranges=(fun compare xs->List.sort compare xs);
 render_map=(fun lo hi suffix->Printf.sprintf "%012x-%012x rwxp 00000000 00:00 0%s\n"lo hi suffix);
 render_stat=(fun pid name ppid pgid group->Printf.sprintf "%d (%s) R %d %d %d 0 -1 0 0 0 0 0 0 0 0 0 20 0 1 0 0 0 0\n"pid name ppid pgid group);time_zero=0.}
let effects={
 A.text=(fun p->function F.Process_cwd->p.process_state.P.proc_cwd|F.Process_exe->p.process_state.P.proc_exe);
 texts=(fun p->function F.Process_cmdline->p.process_state.P.proc_cmdline|F.Process_env->p.process_state.P.proc_env);
 word=(fun p->function F.Process_pid->p.process_state.P.proc_pid|F.Process_ppid->p.process_state.P.proc_ppid|F.Process_pgid->p.process_state.P.proc_pgid|F.Process_umask->p.process_state.P.proc_umask);
 ranges=(fun p files->if files then p.process_state.P.proc_fmaps else p.process_state.P.proc_maps);
 threads=(fun p->p.process_state.P.proc_threads);sp=(fun t->R.reg t R.Guest.r_sp);
 fd=(fun p n->Option.map(fun fd->fd.obj)(R.get_fd p n));
 view=(fun o->{F.object_path=o.opath;object_type=(match o.k with Reg n->F.Object_regular n|Dirh(n,_)->F.Object_directory n|Tty _->F.Object_terminal|Null|Zero|Rand->F.Object_character|PipeR _|PipeW _->F.Object_pipe|Sockpair _|Sock _->F.Object_socket|_->F.Object_other)});
 node=(fun n->match n.Vfs.kind with Vfs.Dir d->F.Node_directory d|Vfs.Chr s->F.Node_character s|Vfs.Symlink s->F.Node_symlink s|_->F.Node_other);
 node_time=(fun n->n.Vfs.mtime);node_ino=(fun n->n.Vfs.ino);node_mode=(fun n->n.Vfs.mode);node_size=R.Vfs.size;node_type=R.Vfs.s_ifmt;
 normalize=R.Vfs.normalize;resolve=(fun follow cwd path->try Ok(R.Vfs.resolve ~follow ~cwd path)with R.Vfs.Err e->Error e);
 parent=(fun cwd path->try Ok(R.Vfs.parent ~cwd path)with R.Vfs.Err e->Error e);
 file=(fun mode contents->R.Vfs.new_file ?mode contents);
 make=(fun flags path request->R.mkobj ~fl:flags ~path(match request with F.Make_regular n->Reg n|F.Make_directory n->Dirh(n,ref None)|F.Make_terminal h->Tty h|F.Make_null->Null|F.Make_zero->Zero|F.Make_random->Rand));
 console=(fun()-> !(R.console_tty));add=R.Vfs.add;
 arg=(fun _->assert false);path_arg=(fun _->assert false);
 lookup=(fun follow cwd path->R.Vfs.lookup ~follow ~cwd path);
 directory=(fun mode->R.Vfs.mk(R.Vfs.Dir(Hashtbl.create 8))mode);
 symlink=(fun target mode->R.Vfs.mk(R.Vfs.Symlink target)mode);
 entries=R.Vfs.entries;find=R.Directory.find_opt;table_length=R.Directory.length;remove=R.Directory.remove;
 now=R.real_s;mtime=(fun node time->node.R.Vfs.mtime<-time);set_cwd=R.set_cwd;
 install=(fun p object_ cloexec->R.install_fd ~cloexec p object_);
 poke=R.Guest.poke;zero=(fun address size->R.Guest.memset address 0 size);write64=R.Guest.set_u64;
 write_stat=(fun legacy address value->(if legacy then R.write_stat else R.write_statx)address(value.F.stat_mode,value.F.stat_ino,value.F.stat_size,value.F.stat_time,value.F.stat_device));
 truncate=R.Vfs.truncate
}
let perform action=A.perform effects action
let result=function F.Fs_ok x->Ok x|F.Fs_error e->Error e
let stat s=s.F.stat_mode,s.F.stat_ino,s.F.stat_size,s.F.stat_time,s.F.stat_device
let stat_bits(mode,ino,size,time,device)=mode,ino,size,Int64.bits_of_float time,device
let object_snapshot o=let name,ids=R.tag o.k in
 let node=match o.k with Reg n|Dirh(n,_)->
  let contents=match n.R.Vfs.kind with
  |R.Vfs.File{data=R.Vfs.Mem{b;size}}->"mem:"^Bytes.to_string b^":"^string_of_int size
  |R.Vfs.File{data=R.Vfs.Disk{off;size}}->Printf.sprintf"disk:%d:%d"off size
  |R.Vfs.Dir table->"dir:"^(Hashtbl.fold(fun key child xs->(key^":"^string_of_int child.R.Vfs.ino)::xs)table[]|>List.sort compare|>String.concat";")
  |R.Vfs.Symlink target->"link:"^target|R.Vfs.Chr name->"chr:"^name|R.Vfs.Builtin name->"builtin:"^name in
  Some(n.ino,n.mode,Int64.bits_of_float n.mtime,n.nlink,contents)
 |_ ->None in
 o.oid,name,ids,o.fl,o.pos,o.refs,o.opath,node
let err=function R.Fault->"fault"|R.Vfs.Err n->"vfs:"^string_of_int n|e->Printexc.to_string e
let count=ref 0
let cases=ref 0
let same label expected actual=incr count;if expected<>actual then failwith("filesystem mismatch "^label)
let paths=["/tmp/file";"/tmp/dir";"/tmp/missing";"/missing/child";"/tmp/link";"/tmp/broken";"/tmp/builtin";
 "/dev/null";"/dev/zero";"/dev/random";"/dev/urandom";"/dev/tty";"/dev/other";
 "/proc/self/cmdline";"/proc/0x10/environ";"/proc/-1/maps";"/proc/self/exe";"/proc/thread-self/exe";"/tmp/disk"]
type config={path:string;flags:int;mode:int;umask:int;dirfd:int;base:string;object_kind:int;mutate:int;maps:(int*int)list;files:(int*int)list;sp:int list;time:float;node_mode:int;tty:bool}
let base={path="/tmp/file";flags=0;mode=0o6754;umask=0o027;dirfd=(-100);base="/tmp";object_kind=0;mutate=0;
 maps=[0x3000,8192;0x1000,4096];files=[0x2000,8192;0x9000,4096];sp=[0x3800;0xa000];time=12.75;node_mode=0o751;tty=true}
let make_fixture c=
 Real_vfs.next_ino:=2;Real_vfs.root.kind<-Real_vfs.Dir(Hashtbl.create 16);Real_vfs.root.mode<-0o755;Real_vfs.root.mtime<-0.;Real_vfs.root.nlink<-1;
 let install path kind mode=let n=Real_vfs.mk kind mode in Real_vfs.install path n;n in
 let file=Real_vfs.new_file ~mode:c.node_mode "content\000bytes"in Real_vfs.install "/tmp/file"file;file.mtime<-c.time;
 let dir=install "/tmp/dir"(Real_vfs.Dir(Hashtbl.create 8))0o755 in
 List.iter(fun name->ignore(install("/dev/"^name)(Real_vfs.Chr name)0o666))["null";"zero";"random";"urandom";"tty";"other"];
 let link=install "/tmp/link"(Real_vfs.Symlink "file")0o777 in ignore(install "/tmp/broken"(Real_vfs.Symlink "missing")0o777);
 let builtin=install "/tmp/builtin"(Real_vfs.Builtin "sh")0o555 in
 let disk=install "/tmp/disk"(Real_vfs.File{data=Real_vfs.Disk{off=0;size=(-17)}})0o600 in
 let p={process_state=P.initial 7 None(Hashtbl.create 8)()}in
 p.process_state<-{p.process_state with P.proc_ppid=3;proc_pgid=19;proc_exe="/usr/bin/guest";proc_cwd="/tmp";
 proc_cmdline=["guest";"a\000b";""];proc_env=["A=B";"Z=\255"];proc_maps=c.maps;proc_fmaps=c.files;proc_umask=c.umask};
 let threads=List.mapi(fun i sp->let ctx={R.Guest.id=50+i;registers=Array.make 40 0}in ctx.registers.(R.Guest.r_sp)<-sp;{R.tid=20+i;proc=p;ctx})c.sp in
 p.process_state<-P.with_threads p.process_state threads;
 let kinds=[Reg file;Dirh(dir,ref None);Tty 11;Null;Zero;Rand;PipeR 13;PipeW 14;Sockpair 15;Sock 16;Event 17;Reg builtin;Reg disk]in
 let objects=List.mapi(fun i k->{R.oid=30+i;k;fl=19;pos=23;refs=3;opath=(if i mod 3=0 then"/tmp"else if i mod 3=1 then""else"/saved/path")})kinds in
 List.iteri(fun i obj->Hashtbl.replace p.process_state.P.proc_fds i{R.obj;cloexec=(i mod 2=0)})objects;
 R.console_tty:=(if c.tty then Some 11 else None);p,threads,objects,[file;dir;link;builtin;disk]
let tree_snapshot()=
 let seen=Hashtbl.create 32 in
 let rec visit n=if Hashtbl.mem seen n.Real_vfs.ino then()else begin
  Hashtbl.add seen n.ino("",0,0L,0,[]);
  let kind,ids=match n.kind with
  |Real_vfs.Dir table->let entries=Hashtbl.fold(fun name child xs->(name,child)::xs)table[]|>List.sort(fun(a,_)(b,_)->compare a b)in
   List.iter(fun(_,child)->visit child)entries;"dir",List.map(fun(name,child)->name,child.Real_vfs.ino)entries
  |Real_vfs.Symlink s->"link:"^s,[]|Real_vfs.Chr s->"chr:"^s,[]|Real_vfs.Builtin s->"builtin:"^s,[]
  |Real_vfs.File{data=Real_vfs.Disk{off;size}}->Printf.sprintf"disk:%d:%d"off size,[]
  |Real_vfs.File{data=Real_vfs.Mem{b;size}}->"mem:"^Bytes.to_string b^":"^string_of_int size,[]in
  Hashtbl.replace seen n.ino(kind,n.mode,Int64.bits_of_float n.mtime,n.nlink,ids)
 end in visit Real_vfs.root;Hashtbl.fold(fun ino value xs->(ino,value)::xs)seen[]|>List.sort compare
let capture ?failure ?(error=R.Fault) c operation original=
 R.events:=[];R.index:=0;R.failure:=failure;R.error:=error;R.hook:=(fun _->());R.next_obj:=100;
 let p,threads,objects,nodes=make_fixture c in
 let first=List.hd nodes and object_=List.nth objects(c.object_kind mod List.length objects)in
 let once=ref false in
 R.hook:=(fun name->match c.mutate,name with
 |1,"register" when not !once->once:=true;p.process_state<-P.with_threads p.process_state[]
 |2,"register" when not !once->once:=true;List.iter(fun t->t.ctx.registers.(R.Guest.r_sp)<-0x9000)threads
 |3,"size"->first.mode<-0o123;first.mtime<-99.;first.kind<-Real_vfs.Chr"zero"
 |4,"ifmt"->first.mode<-0o777;first.kind<-Real_vfs.Dir(Hashtbl.create 1)
 |5,"normalize"->p.process_state<-P.with_umask p.process_state 0o777
 |6,"parent"->p.process_state<-P.with_umask p.process_state 0o077
 |7,"descriptor"->object_.opath<-"/mutated"
 |8,"resolve"->p.process_state<-P.with_cmdline p.process_state["changed"]
 |9,"register" when not !once->once:=true;Hashtbl.clear p.process_state.P.proc_fds
 |_->());
 let finish result=let state=(p.process_state.P.proc_cwd,p.process_state.P.proc_cmdline,p.process_state.P.proc_env,p.process_state.P.proc_umask,
  List.map(fun t->t.ctx.id,Array.to_list t.ctx.registers)threads,List.map object_snapshot objects,tree_snapshot())in
 result,List.rev !(R.events),state in
 let run()=match operation with
 |0->let value=if original then R.dir_of p c.dirfd c.path else result(perform(F.dir_of p c.dirfd c.path (fun value->F.Fs_done value)))in `Directory value
 |1->`Text(Some(if original then R.proc_maps p else perform(F.proc_maps native p (fun value->F.Fs_done value))))
 |2->`Text(if original then R.proc_file p c.path else perform(F.proc_file native p c.path (fun value->F.Fs_done value)))
 |3->let answer=if original then R.open_path p ~base:c.base c.path c.flags c.mode else result(perform(F.open_path native p c.base c.path c.flags c.mode (fun value->F.Fs_done value)))in `Object(Result.map object_snapshot answer)
 |4->`Stat(stat_bits(if original then R.stat_of_obj object_ else stat(perform(F.stat_object native object_ (fun value->F.Fs_done value)))))
 |5->let n=List.nth nodes(c.object_kind mod List.length nodes)in `Stat(stat_bits(if original then R.stat_of_node n else stat(perform(F.stat_node native n (fun value->F.Fs_done value)))))
 |_->`Text(Some(if original then R.expand_path p c.path else perform(F.expand_path native p c.path (fun value->F.Fs_done value))))in
 try finish(Ok(Lwt.with_value R.scope(Some 700)run))with e->finish(Error(err e))
let dump(result,events,_)=Printf.eprintf"result=%s\n"(match result with Ok _->"ok"|Error s->s);
 List.iter(fun(name,values,strings,_)->Printf.eprintf" %s [%s] [%s]\n"name(String.concat","(List.map string_of_int values))(String.concat","(List.map String.escaped strings)))events
let check ?failure ?error c operation=
 let expected=capture ?failure ?error c operation true in let actual=capture ?failure ?error c operation false in
 incr count;incr cases;if expected<>actual then begin
  Printf.eprintf"Filesystem mismatch #%d operation=%d path=%S flags=%#x mode=%d mutation=%d object=%d failure=%s\n" !count operation c.path c.flags c.mode c.mutate c.object_kind(match failure with None->"none"|Some n->string_of_int n);
  dump expected;dump actual;failwith"filesystem policy differs"end;expected
let has name events=List.exists(fun(n,_,_,_)->n=name)events
let contracts()=
 let value p path=perform(F.expand_path native p path(fun x->F.Fs_done x))in
 let p,_,_,_=make_fixture base in
 List.iter(fun(path,expected)->same("descriptor tail "^path)expected(value p path))
 ["/proc/self/fd/0/x","/tmp/x";"/proc/self/fd/0/","/tmp/";
  "/proc/thread-self/fd/0/x/y","/tmp/x/y";"/proc/not-a-pid/fd/0/x","/tmp/x";
  "/proc/self/fd/0","/proc/self/fd/0";"/proc/self/fd/1/x","/proc/self/fd/1/x"];
 let(_,events,_)=check{base with path="/proc/self/cmdline";flags=0x40 lor 0x80 lor 0x4000}3 in
 same "synthetic proc bypasses exclusive/directory flags" false(has"resolve"events);
 let(value,_,_)=check{base with path="/tmp/link";flags=0x8000}3 in
 same "nofollow symlink returns ELOOP"(Ok(`Object(Error(-40))))value;
 let(value,_,_)=check{base with path="/tmp/dir";flags=2}3 in
 same "write-open directory returns EISDIR"(Ok(`Object(Error(-21))))value
let flags bits=(bits land 3)lor(List.fold_left(fun acc(i,flag)->if bits land(1 lsl(i+2))<>0 then acc lor flag else acc)0
 [0,0x40;1,0x80;2,0x200;3,0x4000;4,0x8000;5,0x80000;6,0x200000])
let map_cases=[[];[0,0;0,-1];[0x1000,4096;0x2000,4096];[0x2000,4096;0x1000,8192];
 [max_int-10,30];[min_int,4096];[min_int,max_int];[-4096,8192];[0,max_int];[max_int,1];
 [0,10;0,max_int;0,-1];[10,20;10,10;20,30]]
let proc_paths=["/proc/self/cmdline";"/proc/self/environ";"/proc/self/stat";"/proc/cpuinfo";"/proc/meminfo";
 "/proc/self/maps";"/proc/self/mountinfo";"/proc/mounts";"/proc/sys/kernel/osrelease";"/proc/loadavg";
 "/proc/self/exe";"/proc/thread-self/exe";"/proc/self/unknown";"/proc/7/cmdline";"/proc/thread-self/maps"]
let large_inputs()=
 let c={base with maps=[0,4096];files=[];sp=[8192]}in
 let p,threads,_,_=make_fixture c in
 R.failure:=None;R.hook:=(fun _->());
 let args=List.init 200000(fun i->if i mod 2=0 then"a\000b"else"")in
 p.process_state<-P.with_cmdline p.process_state args;p.process_state<-P.with_env p.process_state args;
 List.iter(fun path->same "200k proc arguments/env"(R.proc_file p path)(perform(F.proc_file native p path(fun x->F.Fs_done x))))["/proc/self/cmdline";"/proc/self/environ"];
 p.process_state<-P.with_maps p.process_state(List.init 100000(fun i->i*8192,4096));
 R.events:=[];
 same "100k proc map ranges"(R.proc_maps p)(perform(F.proc_maps native p(fun x->F.Fs_done x)));
 let t=List.hd threads in
 p.process_state<-P.with_maps p.process_state[0,4096];
 p.process_state<-P.with_threads p.process_state(List.init 200000(fun _->t));
 R.events:=[];let expected=R.proc_maps p in let events=List.rev !(R.events)in
 R.events:=[];let actual=perform(F.proc_maps native p(fun x->F.Fs_done x))in
 same "200k thread scan result"expected actual;same "200k ordered SP reads"events(List.rev !(R.events));R.events:=[]
let ()=
 contracts();
 for bits=0 to 511 do
  List.iter(fun path->List.iter(fun mode->List.iter(fun umask->ignore(check{base with path;flags=flags bits;mode;umask}3))[0;0o027;max_int])[0o6754;-1])paths
 done;
 List.iter(fun path->List.iter(fun dirfd->for object_kind=0 to 12 do
  ignore(check{base with path;dirfd;object_kind}0)
 done)[-100;0;1;2;12;99;0xffffff9c;0x100000000;min_int;max_int])
 ["";"relative";"/absolute";"/proc/self/fd/0/x"];
 for object_kind=0 to 12 do for mutate=0 to 9 do
  List.iter(fun time->List.iter(fun node_mode->List.iter(fun operation->ignore(check{base with object_kind;mutate;time;node_mode}operation))[4;5])[0;0o177777;min_int;max_int])
   [0.;-0.;nan;infinity;neg_infinity;1.75]
 done done;
 List.iter(fun path->for mutate=0 to 9 do ignore(check{base with path;mutate}2)done)proc_paths;
 List.iter(fun maps->List.iter(fun files->List.iter(fun sp->for mutate=0 to 2 do
  ignore(check{base with maps;files;sp;mutate}1)
 done)[[];[0];[min_int;max_int];[4096;8192;0x9000]])map_cases)map_cases;
 List.iter(fun path->for mutate=0 to 9 do ignore(check{base with path;mutate}6)done)
 ["/proc/self/fd/0/x";"/proc/self/fd/0/";"/proc/thread-self/fd/2/x/y";"/proc/garbage/fd/0/x";
  "/proc/self/fd/0";"/proc/self/fd/-1/x";"/proc/self/fd/0x0/x";"/proc/self/fd/00_0/x";"/proc/self/fd/bad/x"];
 let errors=[R.Fault;R.Vfs.Err 2;R.Vfs.Err 13;Failure"primitive fault"]in
 List.iter(fun operation->List.iter(fun path->for mutate=0 to 9 do
  List.iter(fun flag->let c={base with path;mutate;flags=flag}in let(_,events,_)=check c operation in
   List.iteri(fun failure _->List.iter(fun error->ignore(check ~failure ~error c operation))errors)events)
   [0;0x41;0x8000;0xc0]
 done)(if operation=2 then proc_paths else paths))[0;1;2;3;4;5;6];
 let rng=Random.State.make[|0x46494c45;0x534f4d41|]in
 let word()=Random.State.bits rng lxor(Random.State.bits rng lsl 30)lxor(Random.State.int rng 8 lsl 60)in
 for _=1 to 10000 do
  let maps=List.init(Random.State.int rng 8)(fun _->word(),word())and files=List.init(Random.State.int rng 8)(fun _->word(),word())in
  ignore(check{base with maps;files;sp=[word();word()];path=List.nth paths(Random.State.int rng(List.length paths));flags=word();mode=word();umask=word();dirfd=word();object_kind=Random.State.int rng 13;mutate=Random.State.int rng 10;node_mode=word();tty=Random.State.bool rng}(Random.State.int rng 7))
 done;
 large_inputs();
 Printf.printf "PASS: %d filesystem helper comparisons match original OCaml, including open/stat/device/proc policy, signed maps, ordered SP scans, descriptor path tails, mutable state, fault boundaries and 200k-element inputs.\n" !count

module Dispatch=Kernel_syscall
let syscall_action p=function
 |Dispatch.Sys_openat->F.sys_openat native p
 |Dispatch.Sys_stat_at legacy->F.sys_stat_at native p legacy
 |Dispatch.Sys_stat->F.sys_stat native p
 |Dispatch.Sys_access_at->F.sys_access native p
 |Dispatch.Sys_readlink_at->F.sys_readlink native p
 |Dispatch.Sys_getcwd->F.sys_getcwd native p
 |Dispatch.Sys_chdir->F.sys_chdir p|Dispatch.Sys_fchdir->F.sys_fchdir p
 |Dispatch.Sys_mkdir_at->F.sys_mkdir p|Dispatch.Sys_unlink_at->F.sys_unlink p
 |Dispatch.Sys_rename_at->F.sys_rename p|Dispatch.Sys_symlink_at->F.sys_symlink p|Dispatch.Sys_link_at->F.sys_link p
 |Dispatch.Sys_truncate->F.sys_truncate p|Dispatch.Sys_statfs->F.sys_statfs()|Dispatch.Sys_memfd->F.sys_memfd p
 |_->failwith"unsupported filesystem source action"
type syscall_case={fixture:config;args:int array;strings:(int*string)list;delay:bool;reject:exn option;mutation:int}
let sysbase={fixture=base;args=[|(-100);0x1100;0;0o644;0x2000;0|];strings=[0x1100,"/tmp/file";0x1300,"/tmp/new"];
 delay=false;reject=None;mutation=0}
let promise_status p=match Lwt.state p with Lwt.Sleep->`Sleep|Lwt.Return n->`Return n|Lwt.Fail e->`Fail(err e)
let syscall_capture ?failure ?(error=R.Fault) c kind original=
 R.events:=[];R.index:=0;R.failure:=None;R.error:=error;R.hook:=(fun _->());R.next_obj:=100;
 R.pending:=[];R.truncate_delay:=c.delay;R.truncate_error:=c.reject;
 Hashtbl.clear R.Guest.strings;Hashtbl.clear R.Guest.memory;
 let p,threads,objects,nodes=make_fixture c.fixture in let th=List.hd threads in
 if c.fixture.object_kind land 16<>0 then List.iter(fun o->o.opath<-"")objects;
 if c.fixture.flags land 1<>0 then Real_vfs.add(List.nth nodes 1)"child"(List.hd nodes);
 Array.iteri(fun i value->th.ctx.registers.(i)<-value)c.args;
 List.iter(fun(address,text)->Hashtbl.replace R.Guest.strings address text)c.strings;
 Hashtbl.replace R.Guest.memory 0x2000"seed";
 let directory=List.nth nodes 1 and file=List.hd nodes in
 let tmp,_=Real_vfs.resolve ~cwd:"/""/tmp"in
 let once=ref false in
 R.hook:=(fun name->match c.mutation,name with
 |1,"cstring"->th.ctx.registers.(2)<-0x41
 |2,"normalize"->p.process_state<-P.with_cwd p.process_state"/dev"
 |3,"descriptor"->(List.hd objects).opath<-"/tmp/dir"
 |4,"resolve"->p.process_state<-P.with_umask p.process_state 0o077
 |5,"entry.find" when not !once->once:=true;tmp.kind<-Real_vfs.Dir(Hashtbl.create 8)
 |6,"clock"->p.process_state<-P.with_umask p.process_state 0o777
 |7,"install"->p.process_state<-P.with_fds p.process_state(Hashtbl.create 8)
 |8,"truncate"->(List.hd objects).k<-Dirh(directory,ref None)
 |9,"write64"->th.ctx.registers.(1)<-0x3000
 |10,"register" when not !once->once:=true;th.ctx.registers.(0)<-0
 |12,"entry.find"->file.kind<-Real_vfs.Dir(Hashtbl.create 8)
 |13,"normalize"->Hashtbl.replace R.Guest.strings 0x1300"/dev/other"
 |14,"size"->file.mtime<-99.;file.mode<-0o777;th.ctx.registers.(1)<-0x3000
 |15,"object.new"->th.ctx.registers.(1)<-1
 |16,"cstring"->p.process_state<-P.with_cwd p.process_state"/dev";p.process_state<-P.with_exe p.process_state"changed-exe";p.process_state<-P.with_cmdline p.process_state["changed-args"]
 |_->());
 R.failure:=failure;
 let path_arg i=let text=R.Guest.cstring(R.reg th i)in R.expand_path p text in
 let run()=if original then R.syscall th kind else A.syscall{effects with arg=R.reg th;path_arg}(syscall_action p kind)in
 let answer=try Ok(Lwt.with_value R.scope(Some 700)run)with e->Error(err e)in
 let snap()=
  let status=match answer with Error e->`Throw e|Ok p->(promise_status p:>[`Sleep|`Return of int|`Fail of string|`Throw of string])in
  let fds=Hashtbl.fold(fun number fd xs->(number,fd.cloexec,object_snapshot fd.obj)::xs)p.process_state.P.proc_fds[]|>List.sort compare in
  let memory=Hashtbl.fold(fun address text xs->(address,text)::xs)R.Guest.memory[]|>List.sort compare in
  let state=p.process_state.P.proc_cwd,p.process_state.P.proc_umask,p.process_state.P.proc_cmdline,p.process_state.P.proc_env,
   fds,List.map object_snapshot objects,Array.to_list th.ctx.registers,tree_snapshot(),memory,!(Real_vfs.next_ino),!(R.next_obj)in
  status,List.rev !(R.events),state in
 let phases=ref[snap()]in
 let rec drain()=match !(R.pending)with []->()|wake::rest->R.pending:=rest;
  Lwt.with_value R.scope(Some 999)(fun()->
   if c.mutation=11 then p.process_state<-P.with_fds p.process_state(Hashtbl.create 8);
   R.events:=("wake",[],[],Lwt.get R.scope)::!(R.events);wake());
  phases:=snap()::!phases;drain()in
 drain();List.rev !phases
let syschecks=ref 0
let syscall_check ?failure ?error c kind=
 let expected=syscall_capture ?failure ?error c kind true in let actual=syscall_capture ?failure ?error c kind false in
 incr syschecks;if expected<>actual then begin
  Printf.eprintf"Filesystem syscall mismatch #%d kind=%s mutation=%d delay=%b failure=%s\n" !syschecks
   (match kind with Dispatch.Sys_openat->"open"|Dispatch.Sys_stat_at b->if b then"statat"else"statx"|Dispatch.Sys_stat->"stat"|Dispatch.Sys_access_at->"access"|Dispatch.Sys_readlink_at->"readlink"|Dispatch.Sys_getcwd->"getcwd"|Dispatch.Sys_chdir->"chdir"|Dispatch.Sys_fchdir->"fchdir"|Dispatch.Sys_mkdir_at->"mkdir"|Dispatch.Sys_unlink_at->"unlink"|Dispatch.Sys_rename_at->"rename"|Dispatch.Sys_symlink_at->"symlink"|Dispatch.Sys_link_at->"link"|Dispatch.Sys_truncate->"truncate"|Dispatch.Sys_statfs->"statfs"|Dispatch.Sys_memfd->"memfd"|_->"?")
   c.mutation c.delay(match failure with None->"none"|Some n->string_of_int n);
  let dump phases=List.iteri(fun i(status,events,_)->Printf.eprintf"phase=%d status=%s\n"i(match status with `Sleep->"sleep"|`Return n->"return:"^string_of_int n|`Fail s->"fail:"^s|`Throw s->"throw:"^s);
   List.iter(fun(name,ints,strings,scope)->Printf.eprintf" %s [%s] [%s] scope=%s\n"name(String.concat","(List.map string_of_int ints))(String.concat","(List.map String.escaped strings))(match scope with None->"none"|Some n->string_of_int n))events)phases in
  dump expected;dump actual;failwith"filesystem syscall policy differs"end;expected
let last xs=List.hd(List.rev xs)
let syscall_cases()=
 let cases=ref[]in let add kind c=cases:=(kind,c)::!cases in
 for bits=0 to 511 do List.iter(fun path->
  add Dispatch.Sys_openat{sysbase with args=[|-100;0x1100;flags bits;0o6754;0;0|];strings=[0x1100,path]}
 )paths done;
 List.iter(fun legacy->List.iter(fun path->List.iter(fun flag->List.iter(fun fd->
  let args=if legacy then[|fd;0x1100;0x2000;flag;0x3000;0|]else[|fd;0x1100;flag;0xffff;0x2000;0|]in
  add(Dispatch.Sys_stat_at legacy){sysbase with args;strings=[0x1100,path]}
 )[-100;0;1;12;99]) [0;0x100;0x1000;0x1100;-1]) (""::paths)) [true;false];
 List.iter(fun fd->add Dispatch.Sys_stat{sysbase with args=[|fd;0x2000;0;0;0;0|]})[-1;0;1;2;3;4;5;6;7;8;9;10;11;12;99];
 List.iter(fun path->add Dispatch.Sys_access_at{sysbase with strings=[0x1100,path]}) (""::paths);
 let links=["/proc/self/exe";"/proc/thread-self/exe";"/proc/self/fd/bad";"/proc/self/fd/-1";"/proc/self/fd/99";
  "/proc/thread-self/fd/0";"/proc/7/fd/0";"/proc/self/fd/0/x";"/tmp/link";"/tmp/broken";"/tmp/file";"missing"]@
  List.init 13(fun fd->"/proc/self/fd/"^string_of_int fd)in
 List.iter(fun path->List.iter(fun capacity->List.iter(fun object_kind->
  add Dispatch.Sys_readlink_at{sysbase with args=[|-100;0x1100;0x2000;capacity;0;0|];strings=[0x1100,path];fixture={base with object_kind}}
 )[0;16])[-1;0;1;4;12;4096;max_int])links;
 List.iter(fun capacity->List.iter(fun address->add Dispatch.Sys_getcwd{sysbase with args=[|address;capacity;0;0;0;0|]})[0;max_int;min_int])[-1;0;4;5;4096;max_int];
 List.iter(fun path->add Dispatch.Sys_chdir{sysbase with args=[|0x1100;0;0;0;0;0|];strings=[0x1100,path]})paths;
 List.iter(fun fd->add Dispatch.Sys_fchdir{sysbase with args=[|fd;0;0;0;0;0|]})[-100;-1;0;1;2;3;12;99;0x100000001];
 List.iter(fun path->List.iter(fun mode->add Dispatch.Sys_mkdir_at{sysbase with args=[|-100;0x1100;mode;0;0;0|];strings=[0x1100,path];fixture={base with umask=0o777}})
 [0;0o7777;-1;max_int])paths;
 List.iter(fun path->List.iter(fun flags->List.iter(fun content->add Dispatch.Sys_unlink_at{sysbase with args=[|-100;0x1100;flags;0;0;0|];strings=[0x1100,path];fixture={base with flags=content}})[0;1])[0;0x200;(-1)])paths;
 List.iter(fun kind->List.iter(fun old_path->List.iter(fun new_path->List.iter(fun oldfd->List.iter(fun newfd->
  add kind{sysbase with args=[|oldfd;0x1100;newfd;0x1300;0;0|];strings=[0x1100,old_path;0x1300,new_path]}
 )[-100;1;99])[-100;1;99]) ["/tmp/new";"new";"/tmp/file";"/tmp/dir/child";"/missing/new"])
 ["/tmp/file";"file";"/tmp/dir";"/tmp/link";"/missing/file"]) [Dispatch.Sys_rename_at;Dispatch.Sys_link_at];
 List.iter(fun target->List.iter(fun path->add Dispatch.Sys_symlink_at{sysbase with args=[|0x1100;-100;0x1300;0;0;0|];strings=[0x1100,target;0x1300,path]})
 ["/tmp/new";"/tmp/file";"/missing/new"])["target";"/tmp/file";"/proc/self/fd/0/x"];
 List.iter(fun fd->List.iter(fun size->List.iter(fun delay->List.iter(fun reject->
  add Dispatch.Sys_truncate{sysbase with args=[|fd;size;0;0;0;0|];delay;reject}
 )[None;Some R.Fault;Some(R.Vfs.Err 13)])[false;true])[-1;0;1;18;4096])[-1;0;1;3;11;12;99];
 List.iter(fun address->add Dispatch.Sys_statfs{sysbase with args=[|(-1);address;0;0;0;0|]})[0;4096;max_int-16;min_int;-1];
 List.iter(fun name->List.iter(fun flags->add Dispatch.Sys_memfd{sysbase with args=[|0x1100;flags;0;0;0;0|];strings=[0x1100,name]})[0;1;2;min_int;max_int])
 ["";"job";"/proc/self/fd/0/name";"a\000b"];
 List.rev !cases
let syscall_contracts()=
 let check label value=incr syschecks;if not value then failwith("filesystem syscall contract: "^label)in
 let opened={sysbase with args=[|-100;0x1100;0x201;0;0;0|];delay=true;mutation=11}in
 let phases=syscall_capture opened Dispatch.Sys_openat true in
 let(before,events,_)=List.hd phases and(after,after_events,_)=last phases in
 check "open truncates and remains pending before install"(before=`Sleep&&has"truncate"events&&not(has"install"events));
 check "open installs into live table on resumed caller scope"(after=`Return 0&&List.exists(fun(name,_,_,scope)->name="install"&&scope=Some 700)after_events);
 let c={sysbase with args=[|-100;0x1100;0;0;0;0|]}in
 let(_,events,_)=last(syscall_capture c Dispatch.Sys_openat true)in
 let installation=List.find_index(fun(name,_,_,_)->name="install")events|>Option.get in
 let(status,_,_)=last(syscall_capture ~failure:installation c Dispatch.Sys_openat true)in
 check "non-truncating open installation fault is failed promise"(status=`Fail"fault");
 let c={sysbase with args=[|0x1100;0;0;0;0;0|];strings=[0x1100,"mem"]}in
 let(_,events,_)=last(syscall_capture c Dispatch.Sys_memfd true)in
 let installation=List.find_index(fun(name,_,_,_)->name="install")events|>Option.get in
 let(status,_,_)=last(syscall_capture ~failure:installation c Dispatch.Sys_memfd true)in
 check "memfd installation fault remains thrown"(status=`Throw"fault")
let ()=
 syscall_contracts();
 let all=syscall_cases()in
 List.iter(fun(kind,c)->ignore(syscall_check c kind))all;
 let targeted=List.filteri(fun i _->i mod 127=0)all@
  [Dispatch.Sys_openat,{sysbase with args=[|-100;0x1100;0x201;0;0;0|];delay=true};
   Dispatch.Sys_stat,{sysbase with args=[|0;0x2000;0;0;0;0|]};
   Dispatch.Sys_mkdir_at,{sysbase with strings=[0x1100,"/tmp/new"]};
   Dispatch.Sys_rename_at,{sysbase with args=[|-100;0x1100;-100;0x1300;0;0|]};
   Dispatch.Sys_link_at,{sysbase with args=[|-100;0x1100;-100;0x1300;0;0|]}]in
 let errors=[R.Fault;R.Vfs.Err 2;R.Vfs.Err 17;Failure"storage failure"]in
 List.iter(fun(kind,c)->for mutation=0 to 16 do
  let c={c with mutation}in let(_,events,_)=last(syscall_check c kind)in
  let primitives=List.filter(fun(name,_,_,_)->name<>"wake")events in
  List.iteri(fun failure _->List.iter(fun error->ignore(syscall_check ~failure ~error c kind))errors)primitives
 done)targeted;
 List.iter(fun(kind,c)->let(_,events,_)=last(syscall_check c kind)in
  List.iteri(fun failure(name,_,_,_)->if List.mem name["resolve";"parent";"entry.find";"add"]then
   List.iter(fun errno->ignore(syscall_check ~failure ~error:(R.Vfs.Err errno)c kind))[0;-1;min_int;max_int])events
 )targeted;
 let rng=Random.State.make[|0x46535359;0x534f4d41|]in
 for _=1 to 5000 do
  let kind,c=List.nth all(Random.State.int rng(List.length all))in
  let c={c with mutation=Random.State.int rng 17;delay=Random.State.bool rng;fixture={c.fixture with umask=Random.State.bits rng;node_mode=Random.State.bits rng;tty=Random.State.bool rng}}in
  ignore(syscall_check c kind)
 done;
 Printf.printf"PASS: %d filesystem syscall comparisons match original OCaml: register/VFS/memory order, stat/statx/access/readlink, cwd and directory edits, rename/link precedence, truncation/memfd/open promise boundaries, live tables, async scope, mutations and all primitive fault prefixes.\n" !syschecks
