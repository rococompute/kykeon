module P=Find_predicate
module A=Find_predicate_adapter
module R=Ocaml_find_predicate_reference
module N=Find_predicate_factory
type implementation=Original|Frozen|Source
let checks=ref 0
let check label a b=incr checks;if a<>b then failwith label
let error=function R.Bad s|Findx.Bad s->"Bad:"^s|e->Printexc.to_string e
let phase f=try match Lwt.state(f())with Lwt.Return value->`Return value|Lwt.Fail e->`Failed(error e)|Lwt.Sleep->`Pending with e->`Thrown(error e)
let controls seed={A.follow=ref(seed land 1<>0);maxdepth=ref None;mindepth=ref 0;depth_first=ref false;regex_bre=ref(seed land 2<>0)}
let old_controls(c:A.controls)={R.follow=c.follow;maxdepth=c.maxdepth;mindepth=c.mindepth;depth_first=c.depth_first;regex_bre=c.regex_bre}
let source_controls(c:A.controls)={P.follow=c.follow;maxdepth=c.maxdepth;mindepth=c.mindepth;depth_first=c.depth_first;regex_bre=c.regex_bre}
let control_state(c:A.controls)= !(c.follow),!(c.maxdepth),!(c.mindepth),!(c.depth_first),!(c.regex_bre)
let fixtures kind size mode time=
 let node={Vfs.ino=73;kind=(match kind with 0->Vfs.File{data=Vfs.Disk{off=0;size}}|1->Vfs.Dir(Hashtbl.create 1)|2->Vfs.Symlink "target"|3->Vfs.Chr"null"|_->Vfs.Builtin"echo");mode;mtime=time;nlink=3}in
 let lnode={node with Vfs.ino=74;kind=Vfs.Symlink "link/target";mode=0o777}in
 let current={Findx.display="./dir/name.txt";rel="name.txt";node;lnode;depth=4;start="./dir";pruned=false}in
 let old={R.display=current.display;rel=current.rel;node;lnode;depth=current.depth;start=current.start;pruned=false}in
 old,current
let test ?(faults=false) ?(mutate=false) ?(prefix=[]) seed now kind size mode time token args=
 let run implementation fault=
  let controls=controls seed in let old_entry,entry=fixtures kind size mode time in
  let reference={entry.node with Vfs.ino=80;mtime=now}in
  let stream=ref args in
  R.calls:=[];R.fault_after:=fault;
  R.hook:=(fun name->if mutate&&name="size"then(entry.node.mode<-0o755;entry.node.mtime<-0.;entry.node.nlink<-99));
  let argument name=R.call "argument" name;match !stream with
   |[]->raise(R.Bad("missing argument to `"^name^"'"))|arg::rest->stream:=rest;arg in
  let lookup path=R.call "lookup" path;match path with "same"->Some entry.node|"reference"->Some reference|_->None in
  let control=source_controls controls in
  let raw_compile=if implementation=Source then N.compilation argument lookup control else A.compilation argument lookup controls in
  let numbers=if implementation=Source then N.argument_intrinsics else A.arguments in
  let compile_native={raw_compile with
   P.compile_pattern=(fun icase bre pattern->match R.Regex.to_re ~icase (if bre then Regex.Bre else Regex.Ere)pattern with Ok(raw,_)->P.Inl raw|Error message->P.Inr message);
   compile_regex=(fun raw->R.Re.compile(R.Re.longest(R.Re.seq[R.Re.bos;raw;R.Re.eos])));
   compile_arguments={numbers with P.argument_int=R.int_of_string_opt}}in
  let raw_eval=if implementation=Source then N.evaluation now control else A.evaluation ~now controls in
  let eval_native={raw_eval with
   P.predicate_glob=(fun icase pattern text->R.Glob.matches ~icase pattern text);
   predicate_basename=R.Filename.basename;predicate_regex=R.Re.execp;
   predicate_size=(fun e->R.Vfs.size e.Findx.node);
   predicate_age=(fun e days->let scale=if days then 86400. else 60. in R.int_of_float(floor((now-.e.Findx.node.mtime)/.scale)))}in
  let compile_with=if implementation=Source then P.compile_with compile_native(P.update control)
   else A.compile_with compile_native(A.update controls)in
  let compiled=try
   List.iter(fun(token,arguments)->stream:=arguments;
    if implementation=Original then ignore(R.compile ~now ~arg:argument ~lookup_node:lookup(old_controls controls)token)
    else match compile_with token with Error message->raise(R.Bad message)|Ok _->())prefix;
   stream:=args;
   if implementation=Original then match R.compile ~now ~arg:argument ~lookup_node:lookup(old_controls controls)token with
    |None->Ok None|Some fn->Ok(Some(fun()->Lwt.return(fn old_entry)))
   else match compile_with token with
    |Error message->Error("Bad:"^message)|Ok None->Ok None
    |Ok(Some predicate)->Ok(Some(fun()->Lwt.return(P.evaluate eval_native predicate entry)))
   with e->Error(error e)in
  let compile_phase=match compiled with Error e->`Error e|Ok None->`Unhandled|Ok(Some _)->`Compiled in
  let before=compile_phase,!stream,control_state controls,List.rev !R.calls in
  (* Options are live during predicate evaluation, after all compilation. *)
  controls.follow:=not !(controls.follow);
  reference.mtime<-neg_infinity;
  let outcome=match compiled with Ok(Some fn)->Some(phase fn)|_->None in
  let after=outcome,control_state controls,entry.node.mode,Int64.bits_of_float entry.node.mtime,entry.node.nlink,List.rev !R.calls in
  R.hook:=(fun _->());R.fault_after:=None;before,after in
 let compare label fault=
  let expected=run Original fault in
  let frozen=run Frozen fault and actual=run Source fault in
  incr checks;if expected<>actual||frozen<>actual then failwith label;
  expected in
 let expected=compare(Printf.sprintf"predicate %s %S"token(String.concat" "args))None in
 if faults then let _,(_,_,_,_,_,trace)=expected in for fault=0 to List.length trace-1 do
  ignore(compare "predicate primitive fault prefix/state/phase"(Some fault))done
let native_contracts()=
 let time_edges=[0.;-0.;Float.succ 0.;Float.pred 0.;60.;86400.;1e99;-1e99;infinity;neg_infinity;
  nan;Int64.float_of_bits 0xfff8000000000001L;Int64.float_of_bits 0x7ff8000000000001L]in
 let controls=controls 0 in
 let control=source_controls controls in
 let _,entry=fixtures 0 128 0o755 0. in
 let same_fields={entry.Findx.node with Vfs.kind=entry.node.kind}in
 List.iter(fun now->
  let raw=(A.evaluation ~now controls) and current=N.evaluation now control in
  List.iter(fun time->
   entry.node.mtime<-time;
   check "typed greater-than preserves raw NaN, zero and infinity behavior"
    (raw.P.predicate_newer time now)(current.P.predicate_newer time now);
   List.iter(fun days->check "int_of_float, floor, division and subtraction stay ordered"
    (raw.P.predicate_age entry days)(current.P.predicate_age entry days))[false;true]
  )time_edges
 )time_edges;
 let current=N.evaluation 0. control in
 check"test nodes have equal fields but distinct identity"(entry.node==same_fields)false;
 entry.node.mtime<-same_fields.mtime;
 check"equal fields must not substitute for the actual Vfs node"
  (current.P.predicate_same entry same_fields)false;
 check"the original Entry node remains the physical referent"
  (current.P.predicate_same entry entry.node)true;
 let follow=ref false in
 let control={control with P.follow}in
 let arg _="./dir/name.*" in
 let lookup _=Some entry.node in
 let old=A.build ~now:0. ~arg ~lookup {controls with A.follow} "-regex" in
 let fresh=N.build ~now:0. ~arg ~lookup control "-regex" in
 let observe=function Ok(Some f)->phase(fun()->f entry)|_->`Thrown"compile" in
 check"raw labelled native build preserves anchored regular-expression result" (observe old)(observe fresh);
 let iterations=100000 in
 let raw=A.evaluation ~now:1234567890. controls and current=N.evaluation 1234567890. control in
 let measure compute=
  Gc.full_major();let before=Gc.allocated_bytes()and sum=ref 0 in
  for i=0 to iterations-1 do
   entry.node.mtime<-(float_of_int i);
   sum:= !sum+compute entry (i land 1=0)
  done;
  !sum,Gc.allocated_bytes()-.before in
 let old,old_bytes=measure raw.P.predicate_age and fresh,new_bytes=measure current.P.predicate_age in
 check"batched native time predicate results"old fresh;
 check"typed scalar conversion uses fixed per-call storage"
  (new_bytes-.old_bytes<=64.*.float_of_int iterations)true;
 Printf.printf"Find scalar age %d calls: frozen %.0f B Source %.0f B (%s)\n%!" iterations old_bytes new_bytes
  (match Sys.backend_type with Native->"native"|Bytecode->"bytecode"|Other name->name)
let ()=
 native_contracts();
 let integers=[min_int;min_int+1;-1073741824;-1025;-513;-1;0;1;511;512;1023;1024;max_int-1;max_int]in
 let times=[nan;Int64.float_of_bits 0xfff8000000000001L;Int64.float_of_bits 0x7ff8000000000001L;infinity;neg_infinity;0.;-1.;1234567890.;1e99;-1e99]in
 let cases=["-name",["*.txt"];"-iname",["NAME.*"];"-path",["./*"];"-wholename",["*"];
 "-ipath",["./DIR/*"];"-iwholename",["*"];"-lname",["link/*"];"-ilname",["LINK/*"];
 "-regex",[".*name.*"];"-iregex",[".*NAME.*"];"-regex",["["];
 "-regextype",["awk"];"-regextype",["posix-basic"];"-type",["f,l"];"-xtype",[",f"];
 "-size",["+1k"];"-empty",[];"-newer",["reference"];"-anewer",["missing"];"-cnewer",["same"];
 "-mtime",["+1"];"-atime",["-1"];"-ctime",["0"];"-mmin",["1"];"-amin",["+0"];"-cmin",["-1"];
 "-perm",["-u+x,g=r"];"-executable",[];"-readable",[];"-writable",[];"-user",["nobody"];
 "-group",[""];"-uid",["+0"];"-gid",["-1001"];"-nouser",[];"-nogroup",[];
 "-links",["3"];"-inum",["73"];"-samefile",["same"];"-samefile",["reference"];"-samefile",["missing"];
 "-true",[];"-false",[];"-maxdepth",["-1"];"-mindepth",["0x10"];"-depth",[];"-d",[];"-follow",[];
 "-xdev",[];"-mount",[];"-noleaf",[];"-ignore_readdir_race",[];"-noignore_readdir_race",[];"-nowarn",[];"-warn",[];"-daystart",[];
 "-unknown",[];"-print",[];"-delete",[];"-exec",["arg"]]in
 List.iter(fun(token,args)->
  for seed=0 to 3 do for kind=0 to 4 do test ~faults:true ~mutate:true seed 1234567890. kind max_int 0o6751 0. token args done done;
  test ~faults:true 0 0. 0 0 0 0. token [])cases;
 List.iter(fun size->List.iter(fun(token,args)->test ~faults:true 1 nan 0 size min_int neg_infinity token args)
  ["-size",["+1"];"-size",["-1w"];"-size",["1G"];"-links",[string_of_int size];"-inum",[string_of_int size];"-perm",[string_of_int size]])integers;
 List.iter(fun now->List.iter(fun mtime->List.iter(fun token->test ~faults:true 0 now 0 0 0o644 mtime token["+1"])["-mtime";"-mmin"])times)times;
 for mode=0 to 8191 do
  List.iter(fun spec->test 0 0. 0 0 mode 0. "-perm"[spec])
   ["0";"111";"-111";"/111";"u+x";"-ug=rw,o=x";"/a+w";"ugoa"]
 done;
 List.iter(fun prefix->List.iter(fun(token,args)->test ~faults:true ~prefix 0 0. 0 123 0o644 0. token args)
  ["-regex",[".*(name|target).*\\|foo"];"-type",["f"];"-xtype",["l"];"-uid",["1000"]])
  [["-regextype",["awk"]];["-regextype",["awk"];"-regextype",["posix-basic"]];
   ["-follow",[];"-depth",[];"-mindepth",["-1"];"-maxdepth",["0x10"]]];
 let rng=Random.State.make[|34477;508|]in
 let specs=["";"+";"-";"/";"0";"1";"+1";"-1";"u+x";"ug=r,o-x";"/a+w";"0xff";"--3";"1_2";"1G";"f,l";"";"same";"reference";"missing";"["]in
 for _=1 to 20000 do
  let token,args=List.nth cases(Random.State.int rng(List.length cases))in
  let args=if Random.State.bool rng then args else [List.nth specs(Random.State.int rng(List.length specs))]in
  test(Random.State.int rng 4)(List.nth times(Random.State.int rng(List.length times)))(Random.State.int rng 5)
   (List.nth integers(Random.State.int rng(List.length integers)))(Random.State.bits rng)
   (List.nth times(Random.State.int rng(List.length times))) token args
 done;
 Printf.printf"Find predicates: %d compilation/option/evaluation results, ordered primitive faults and phase comparisons passed\n"!checks
