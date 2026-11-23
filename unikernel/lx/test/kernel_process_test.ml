module P=Kernel_process
module R=Ocaml_kernel_process_reference
type state=(int,int,int,int,int,int)P.process_state
let model(p:R.proc):state={
 P.proc_pid=p.pid;
 P.proc_ppid=p.ppid;
 P.proc_fds=p.fds;
 P.proc_cwd=p.cwd;
 P.proc_exe=p.exe;
 P.proc_cmdline=p.cmdline;
 P.proc_env=p.env;
 P.proc_brk_lo=p.brk_lo;
 P.proc_brk=p.brk;
 P.proc_brk_hi=p.brk_hi;
 P.proc_sigreturn_pc=p.sigreturn_pc;
 P.proc_threads=p.threads;
 P.proc_status=p.status;
 P.proc_reaped=p.reaped;
 P.proc_vfork_waiter=p.vfork_waiter;
 P.proc_maps=p.maps;
 P.proc_fmaps=p.fmaps;
 P.proc_umask=p.umask;
 P.proc_pgid=p.pgid;
 P.proc_sigact=p.sigact;
 P.proc_fixed=p.fixed;
 P.proc_space=p.space;
 P.proc_gspace=p.gspace;
 P.proc_owned_space=Option.map(fun(a,b,c)->((a,b),c))p.owned_space;
 P.proc_hvm=p.hvm
}
let checked=ref 0
let same label expected actual=incr checked;if expected<>actual then failwith("process state differs: "^label^" #"^string_of_int !checked)
let make word={
 R.pid=word;ppid=word lxor 1;fds=101;cwd="/parent";exe="/parent/program";cmdline=["old";"args"];env=["OLD=yes"];
 brk_lo=word;brk=word lxor 1;brk_hi=word lxor 2;sigreturn_pc=word lxor 3;threads=[21;22];status=Some word;
 reaped=true;vfork_waiter=Some 33;maps=[word,4096];fmaps=[word lxor 4096,8192];umask=word;pgid=word lxor 57;
 sigact=102;fixed=[1;2];space=word lxor 99;gspace=Some 55;owned_space=Some(word,word lxor 31,8192);hvm=Some 66}
let capture count f=R.events:=[];R.handle:=0;R.next_pid:=count;let state=f() in state,List.rev !(R.events),!(R.next_pid)
let initial count parent =
 let expected=capture count(fun()->model(R.new_proc ?parent ())) in
 let actual=capture count(fun()->
   R.next_pid:=P.next_identifier !(R.next_pid);
   let pid= !(R.next_pid) in
   let state:state=P.initial pid(Option.map model parent)(R.Hashtbl.create 8)(R.Hashtbl.create 8) in
   R.Hashtbl.replace ()pid state;state) in
 same "initial/registration" expected actual
let setters word=
 let original=make word in let state=model original in
 let p=make word in let value=word lxor 31 in p.R.ppid<-value; same "ppid"(model p)(P.with_ppid state (value));
 let p=make word in let value=word lxor 31 in p.R.fds<-value; same "fds"(model p)(P.with_fds state (value));
 let p=make word in let value="/changed\000path"in p.R.cwd<-value; same "cwd"(model p)(P.with_cwd state (value));
 let p=make word in let value="/program"in p.R.exe<-value; same "exe"(model p)(P.with_exe state (value));
 let p=make word in let value=["p";"a b"] in p.R.cmdline<-value; same "cmdline"(model p)(P.with_cmdline state (value));
 let p=make word in let value=["A=x";"B=y"] in p.R.env<-value; same "env"(model p)(P.with_env state (value));
 let p=make word in let value=word lxor 31 in p.R.brk_lo<-value; same "brk_lo"(model p)(P.with_brk_lo state (value));
 let p=make word in let value=word lxor 31 in p.R.brk<-value; same "brk"(model p)(P.with_brk state (value));
 let p=make word in let value=word lxor 31 in p.R.brk_hi<-value; same "brk_hi"(model p)(P.with_brk_hi state (value));
 let p=make word in let value=word lxor 31 in p.R.sigreturn_pc<-value; same "sigreturn_pc"(model p)(P.with_sigreturn_pc state (value));
 let p=make word in let value=[41;42] in p.R.threads<-value; same "threads"(model p)(P.with_threads state (value));
 let p=make word in let value=Some(word lxor 31) in p.R.status<-value; same "status"(model p)(P.with_status state (value));
 let p=make word in let value=true in p.R.reaped<-value; same "reaped"(model p)(P.with_reaped state (value));
 let p=make word in let value=Some 77 in p.R.vfork_waiter<-value; same "vfork_waiter"(model p)(P.with_vfork_waiter state (value));
 let p=make word in let value=[word,8192;4096,word] in p.R.maps<-value; same "maps"(model p)(P.with_maps state (value));
 let p=make word in let value=[word,4096] in p.R.fmaps<-value; same "fmaps"(model p)(P.with_fmaps state (value));
 let p=make word in let value=word lxor 31 in p.R.umask<-value; same "umask"(model p)(P.with_umask state (value));
 let p=make word in let value=word lxor 31 in p.R.pgid<-value; same "pgid"(model p)(P.with_pgid state (value));
 let p=make word in let value=[11;22] in p.R.fixed<-value; same "fixed"(model p)(P.with_fixed state (value));
 let p=make word in let value=word lxor 31 in p.R.space<-value; same "space"(model p)(P.with_space state (value));
 let p=make word in let value=Some 88 in p.R.gspace<-value; same "gspace"(model p)(P.with_gspace state (value));
 let p=make word in let value=Some(word,8192,word lxor 31) in p.R.owned_space<-value; same "owned_space"(model p)(P.with_owned_space state (Option.map(fun(a,b,c)->((a,b),c)) value));
 let p=make word in let value=Some 99 in p.R.hvm<-value; same "hvm"(model p)(P.with_hvm state (value));
 let p=make word in let old=p.umask in p.umask<-word land 0o777;same "umask"(model p,old)(P.set_umask state word);
 let p=make word in p.pgid<-p.pid;same "session"(model p)(P.create_session state)
let ()=
 let edges=[min_int;min_int+1;-1;0;1;2;511;512;4096;max_int-1;max_int] in
 List.iter(fun count->initial count None;List.iter(fun word->initial count(Some(make word)))edges)edges;
 List.iter(fun word->setters word;
  List.iter(fun argument->same "pid selection"(if argument=0 then word else argument)(P.select_pid word argument);
    same "group selection"(if argument=0 then word else argument)(P.select_group word argument))edges)edges;
 let rng=Random.State.make[|0x50524f43;0x534f4d41|] in
 let word()=Random.State.bits rng lxor(Random.State.bits rng lsl 30)lxor(Random.State.int rng 8 lsl 60) in
 for _=1 to 20000 do
   let value=word() in setters value;initial value(if Random.State.bool rng then Some(make(word()))else None);
   let argument=word() in same "random pid"(if argument=0 then value else argument)(P.select_pid value argument)
 done;
 Printf.printf "PASS: %d process initialization/inheritance, full-state setter and identity/group/mask comparisons match original OCaml, including handle allocation order and signed boundaries.\n" !checked
