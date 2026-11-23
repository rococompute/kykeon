module P=Shell_git
module O=Ocaml_shell_git_reference
let checked=ref 0
let copy s=Bytes.to_string(Bytes.of_string s)
let check args=
 let expected=O.jj_for_git args and actual=Shell.jj_for_git args in
 incr checked;
 if expected<>actual || O.sub args<>P.sub args then failwith"git guidance/flag selection differs";
 (match O.sub args,P.sub args with Some a,Some b when a==b->()|None,None->()|_->failwith"git selector copied selected string");
 if !checked mod 97=0 then begin
  let second=Shell.jj_for_git args in if actual==second then failwith"git guidance stopped returning fresh copies";
  Bytes.set(Bytes.unsafe_of_string actual)0 '!';if Shell.jj_for_git args<>expected then failwith"unsafe guidance mutation escaped into future calls"
 end
let atoms=["";"-C";"-c";"--git-dir";"--work-tree";"--git-dir=.git";"--work-tree=.";"--";"-x";"status";"diff";"log";"show";"ls-files";"rev-parse";"add";"rm";"mv";"stage";"commit";"restore";"checkout";"blame";"grep";"unknown";"\000\255"]
let ()=
 check[];
 List.iter(fun a->check[a];List.iter(fun b->check[a;b];List.iter(fun c->check[a;b;c])atoms)atoms)atoms;
 for a=0 to 255 do check[String.make 1(Char.chr a);"status"];for b=0 to 255 do check[String.init 2(function 0->Char.chr a|_->Char.chr b);"diff"]done done;
 let rng=Random.State.make[|0x617;0x2026|]in
 for _=1 to 20000 do check(List.init(Random.State.int rng 30)(fun _->copy(List.nth atoms(Random.State.int rng(List.length atoms)))))done;
 Printf.printf"shell git: %d public-helper/grammar/byte/selector-alias/fresh-output comparisons passed\n%!" !checked
let ()=
 List.iter(fun selected->
  let args=[copy"-C";copy"path";copy selected;copy"diff"]in
  let before=Shell.jj_for_git args and old=O.jj_for_git args in
  List.iter(fun text->Bytes.fill(Bytes.unsafe_of_string text)0(String.length text)'x')args;
  if before<>old || Shell.jj_for_git args<>O.jj_for_git args then failwith"git input aliases or completed output changed"
 )["status";"";"--";"unknown"];
 List.iter(fun mode->let size=1024*1024 in let word=(if mode=0 then"-"else"s")^String.make size 'x'in
  let args=[word;"status"]in
  List.iter(fun original->Gc.full_major();let before=Gc.allocated_bytes()in
   let result=(if original then O.jj_for_git else Shell.jj_for_git)args in let allocated=Gc.allocated_bytes()-.before in
   if result<>O.jj_for_git args || allocated>65536. then failwith"git parser copied a large argument or its tail";
   Printf.printf"shell git long-arg kind=%d original=%b allocation=%.0f\n%!"mode original allocated
  )[true;false]
 )[0;1];
 let count=200001 in let args=List.init count(fun _->"--ignored")@["status"]in
 List.iter(fun original->Gc.full_major();let before=Gc.allocated_bytes()in
  let result=(if original then O.jj_for_git else Shell.jj_for_git)args in let allocated=Gc.allocated_bytes()-.before in
  if result<>O.jj_for_git["status"]||allocated>float_of_int(64*count+65536)then failwith"large argv copied tails or truncated traversal";
  Printf.printf"shell git long-argv original=%b allocation=%.0f\n%!"original allocated
 )[true;false];
 Printf.printf"shell git: unsafe input aliases,1MiB constant-allocation arguments,200001 flags passed\n%!"
exception Fault of string
let scope=Lwt.new_key()
let message=function Fault s->"fault:"^s|e->Printexc.to_string e
let prepare_git()=ignore(Vfs.mkdir_p"/usr/bin");Vfs.install"/usr/bin/jj"(Vfs.mk(Vfs.Builtin"jj")0o755)
let make_io read=Shell.make_io~read~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return None)()
let builtin_case original args mode=
 let args=List.map copy args in let events=ref[]and pending=Queue.create()and raw=ref None in
 let event text=events:=(text,Option.value(Lwt.get scope)~default:(-1))::!events in
 let out={Shell.o=(fun _->failwith"git wrote stdout");e=(fun text->
  event("stderr:"^text);
  List.iter(fun text->if String.length text>0 then Bytes.set(Bytes.unsafe_of_string text)0 'x')args;
  event("reentry:"^Shell.jj_for_git args);
  let p=match mode with
  |1->raise(Fault"invocation")|2->Lwt.fail(Fault"rejection")
  |3|4|5|6->let p,w=Lwt.task()in
   Lwt.on_cancel p(fun()->event"cancel";if mode=6 then raise(Fault"cancel-hook"));
   if mode=3||mode=4 then Queue.add(fun()->if mode=3 then Lwt.wakeup w()else Lwt.wakeup_exn w(Fault"queued"))pending;p
  |_->Lwt.return_unit in raw:=Some p;p)}in
 let io=make_io(fun _ _->Lwt.return"")in
 let async=ref[]and previous= !Lwt.async_exception_hook in Lwt.async_exception_hook:=(fun exn->async:=message exn::!async);
 let result=try `Promise(Lwt.with_value scope(Some 7)(fun()->if original then O.builtin args out else Shell.command io("git"::args)~stdin:(fun()->Lwt.return"")out))with exn->`Throw(message exn)in
 let state()=match result with `Throw s->"throw:"^s|`Promise p->match Lwt.state p with Lwt.Return n->"return:"^string_of_int n|Lwt.Fail e->"fail:"^message e|Lwt.Sleep->"sleep"in
 let states=ref[state()]in
 while not(Queue.is_empty pending)do let wake=Queue.take pending in(try Lwt.with_value scope(Some 9)wake with exn->event("wake:"^message exn));states:=state()::!states done;
 (match result with `Promise p when Lwt.is_sleeping p->Lwt.cancel p|_->());states:=state()::!states;
 let raw=Option.map(fun p->match Lwt.state p with Lwt.Return()->"return"|Lwt.Fail exn->"fail:"^message exn|Lwt.Sleep->"sleep")!raw in
 let answer=List.rev !states,List.rev !events,args,List.rev !async,raw in Lwt.async_exception_hook:=previous;answer
let ()=
 prepare_git();
 List.iter(fun args->for mode=0 to 6 do let old=builtin_case true args mode and fresh=builtin_case false args mode in if old<>fresh then begin
 Printf.eprintf"builtin git mismatch args=%s mode=%d\n"(String.concat"|"args)mode;
 let show(states,events,args,async,raw)=List.iter prerr_endline states;List.iter(fun(e,k)->Printf.eprintf"%d:%s\n"k e)events;List.iter prerr_endline args;List.iter prerr_endline async;Option.iter prerr_endline raw in show old;prerr_endline"NEW";show fresh;
 failwith"actual Builtin_git message/alias/reentry/fault/map/cancel phases differ"end done)
 ([]::List.map(fun text->[text])atoms@List.map(fun text->["-C";"value";text])atoms);
 Printf.printf"shell git: actual Builtin_git raw-reference invocation/reentry/map/cancel/error scopes passed\n%!"
let[@inline never] pending_lifetime original=
 let input=copy"--ignored"and io_payload=Bytes.make(1024*1024)'i'and peer=Bytes.make(1024*1024)'o'in
 let io=make_io(fun _ _->ignore(Sys.opaque_identity io_payload);Lwt.return"")in
 let raw,waker=Lwt.task()in let line_weak=Weak.create 1 in
 let out={Shell.o=(fun _->ignore(Sys.opaque_identity peer);Lwt.return_unit);e=(fun line->Weak.set line_weak 0(Some line);raw)}in
 let weak=Weak.create 5 in
 Weak.set weak 0(Some(Obj.repr out));Weak.set weak 1(Some(Obj.repr io));Weak.set weak 2(Some(Obj.repr io_payload));Weak.set weak 3(Some(Obj.repr peer));Weak.set weak 4(Some(Obj.repr input));
 let p=if original then O.builtin[input;"status"]out else Shell.command io["git";input;"status"]~stdin:(fun()->Lwt.return"")out in
 weak,line_weak,p,raw,waker
let ()=
 List.iter(fun cancel->
  let observe original=let weak,line,p,raw,waker=pending_lifetime original in
   Gc.full_major();Gc.full_major();let during=List.init 5(Weak.check weak)in let line=Weak.check line 0 in
   if cancel then Lwt.cancel p else Lwt.wakeup waker();
   let state=match Lwt.state p with Lwt.Return n->"return:"^string_of_int n|Lwt.Fail exn->"fail:"^message exn|Lwt.Sleep->"sleep"in
   Gc.full_major();Gc.full_major();ignore(Sys.opaque_identity raw);during,line,state in
  let old=observe true and fresh=observe false in
  if old<>fresh then failwith"actual Builtin_git retained raw output/input/io resources";
  let retained,line,_=old in if List.exists Fun.id retained||line then failwith"git lifetime probe lost its release witness"
 )[false;true];
 Printf.printf"shell git: actual/raw-original pending output/input/io/message/peer Weak lifetimes passed\n%!"
