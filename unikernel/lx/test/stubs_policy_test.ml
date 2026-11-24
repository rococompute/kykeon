module O=Ocaml_stubs_reference
module Frozen=Stubs_policy_adapter
module P=Stubs_policy
let checked=ref 0
let native:P.intrinsics={length=O.String.length;code=(fun text position->Char.code(O.String.get text position));
 substring=O.String.sub;trim=O.String.trim;split=O.String.split_on_char;integer=O.integer;contains=O.String.contains}
let frozen_storage={Frozen.buffer=O.Buffer.create;add=(fun buffer code->O.Buffer.add_char buffer(Char.chr code));contents=O.Buffer.contents}
let storage={P.allocate_buffer=frozen_storage.buffer;put_char=frozen_storage.add;contents=frozen_storage.contents}
let observe f=try Ok(f())with e->Error(match e with O.Fault->"fault"|_->Printexc.to_string e)
let compare ?frozen name old fresh=
 let run f at=O.reset ?at();let result=observe f in result,List.rev !(O.events),O.buffer_state()in
 let expected=run old None and actual=run fresh None in
 incr checked;if expected<>actual then begin
  let show(label,(_,events,_))=Printf.eprintf "%s %s\n"name label;List.iter(fun(n,vs)->Printf.eprintf "%s %s\n"n(String.concat ","(List.map(Printf.sprintf "%S")vs)))events in
  List.iter show["old",expected;"new",actual];failwith("stubs differs: "^name)
 end;
 let _,events,_=expected in
 let check_frozen at expected =
  Option.iter(fun frozen->if run frozen at<>expected then failwith("frozen stubs adapter differs: "^name))frozen in
 check_frozen None actual;
 for at=0 to List.length events do
  incr checked;
  let fault=Some at in
  let actual=run fresh fault in
  if run old fault<>actual then failwith(Printf.sprintf "stubs fault prefix differs: %s at %d"name at);
  check_frozen fault actual
 done
let shape(r:O.rule)=r.prefix,r.rc,r.out,r.err
let new_shape(r:P.rule)=r.prefix,r.rc,r.out,r.err
let unescape text=compare "unescape"
 ~frozen:(fun()->Frozen.unescape_with ~native frozen_storage text)
 (fun()->O.unescape text)(fun()->P.unescape_with native storage text)
let cut sep text=compare "cut"
 ~frozen:(fun()->Frozen.cut_with ~native frozen_storage sep text)
 (fun()->O.cut sep text)(fun()->P.cut_with native storage sep text)
let parse line=compare "parse"
 ~frozen:(fun()->Option.map new_shape(Frozen.parse_line_with ~native frozen_storage line))
 (fun()->Option.map shape(O.parse_line line))(fun()->Option.map new_shape(P.parse_line_with native storage line))
let matching patterns argv=
 List.iter(fun pattern->incr checked;if O.matches pattern argv<>P.matches pattern argv then failwith "matches differs")patterns;
 let rules=List.mapi(fun rc prefix->{O.prefix;rc;out="out";err="err"})patterns in
 let fresh=List.map(fun(r:O.rule)->{P.prefix=r.prefix;rc=r.rc;out=r.out;err=r.err})rules in
 let identify list result=Option.map(fun item->let rec go i=function []->failwith "find copied rule"|r::rest->if r==item then i else go(i+1)rest in go 0 list)result in
 incr checked;if identify rules(O.find rules argv)<>identify fresh(P.find fresh argv)then failwith "longest stable find differs"
let git argv=
 compare "git_args"(fun()->O.git_args argv)(fun()->P.git_args native argv);
 O.reset();let old=O.git_args argv and fresh=P.git_args native argv in
 let rec suffix index tail=if tail==old then index else match tail with []->failwith "original copied argv"|_::rest->suffix(index+1)rest in
 let rec drop n tail=if n=0 then tail else match tail with []->assert false|_::rest->drop(n-1)rest in
 incr checked;if fresh!=drop(suffix 0 argv)argv then failwith "git_args copied suffix"
let resources amount=
 O.reset();O.observing:=false;
 let prefix=List.init amount(fun _->"x")in
 let old_first:O.rule={prefix;rc=1;out="";err=""}and old_second:O.rule={prefix;rc=2;out="";err=""}in
 let first:P.rule={prefix;rc=1;out="";err=""}and second:P.rule={prefix;rc=2;out="";err=""}in
 if O.find[old_first;old_second]prefix<>Some old_first || P.find[first;second]prefix<>Some first then failwith "long prefix count differs";
 let long=String.make(64*1024*1024)'x'in
 let allocated f=Gc.full_major();let before=Gc.allocated_bytes()in let result=f()in result,Gc.allocated_bytes()-.before in
 let old,old_bytes=allocated(fun()->O.git_args[long])and fresh,fresh_bytes=allocated(fun()->Stubs.git_args[long])in
 if old<>fresh || fresh_bytes>old_bytes+.4096. then failwith "large non-option argument copied";
 let flags=List.init amount(fun _->"--no-pager")@["status"]in
 let old=O.git_args flags and fresh=Stubs.git_args flags in if old<>fresh then failwith "long git flags differ";
 let line=String.concat " "prefix^" => 0"in
 let old=Option.map shape(O.parse_line line)and fresh=Option.map new_shape(Stubs.parse_line line)in
 if old<>fresh then failwith "long parsed prefix differs";
 O.observing:=true;
 Printf.printf "PASS: %d-word matching/count/normalization/parsed-prefix stress and 64 MiB argv preserve results (git bytes %.0f/%.0f).\n%!"amount old_bytes fresh_bytes
let ()=if Array.length Sys.argv=3&&Sys.argv.(1)="--resources"then begin resources(int_of_string Sys.argv.(2));exit 0 end
let ()=
 List.iter unescape["";"a";"\\";"\\n\\t\\e\\\\\\q";"a\\\000b";"\\\\n"];
 for byte=0 to 255 do unescape(String.make 1(Char.chr byte));unescape("\\"^String.make 1(Char.chr byte))done;
 List.iter(fun sep->List.iter(cut sep)["";"a";"=>";"a=>b=>c";"a||b";"a\000b";"abcabc"])["";"=";"=>";"|";"abc";"\000"];
 List.iter parse["";" # comment";"=>0";"git=>0";"git  status => 0 | out ";"npm test=>1|| err\\n";"x=>0 | one | two |three";"x=>bad | o | e";"x=>0x7f |\\t|\\e";"x=>-1 |   x   |   y  ";"x\targ => 0";"x=>+1";"x=>0 | tail\\";"x=>99999999999999999999999999"];
 let rng=Random.State.make[|0x53545542|]in
 let alphabet="ab =>|#\\nt e01-\t\000"in
 for _=1 to 1200 do let text=String.init(Random.State.int rng 55)(fun _->alphabet.[Random.State.int rng(String.length alphabet)])in parse text;unescape text done;
 let words=["git";"*";"status";"";"--version";"a"]in
 for _=1 to 1500 do
  let make()=List.init(Random.State.int rng 7)(fun _->List.nth words(Random.State.int rng(List.length words)))in
  matching(List.init(Random.State.int rng 12)(fun _->make()))(make())
 done;
 List.iter git[[];["-c"];["-c";"key=value";"status"];["-C";"dir";"--no-pager";"status"];["--git-dir=x";"--bare";"version"];["--unknown";"status"];["-";"status"];["--namespace";"a";"--work-tree";"b";"-p";"status"]];
 Printf.printf "PASS: %d stub grammar/match/selection/git comparisons preserve results, rule/suffix identity and every primitive fault prefix.\n%!" !checked

let runtime_native:P.runtime_intrinsics={P.strings=native;basename=O.Filename.basename;dirname=O.Filename.dirname;
 concat=O.String.concat;format_record=(fun status cwd joined->O.Printf.sprintf "%d\t%s\t%s\n"status cwd joined);
 format_missing=(fun name->O.Printf.sprintf "sh: %s: command not found (kykeon: this unikernel has no %s; nothing ran)\n"name name)}
let frozen_ops={Frozen.lookup=(fun path->O.Vfs.lookup ~cwd:"/"path);
 is_file=(fun node->match node.Vfs.kind with Vfs.File _->true|_->false);read=O.Vfs.read_string;
 parse=Frozen.parse_line_with ~native frozen_storage;bytes=O.Bytes.of_string;size=O.Vfs.size;
 write=(fun node offset data count->O.Vfs.write_bytes node offset data 0 count);
 mkdir=(fun path->ignore(O.Vfs.mkdir_p path));write_file=O.Vfs.write_file;
 debug=(fun render->O.Logs.debug(fun m->m "stub: %s"(render())));
 head=List.hd;make=(fun name mode->O.Vfs.mk(Vfs.Builtin name)mode);install=O.Vfs.install}
let runtime_ops = {
  P.lookup=frozen_ops.lookup;is_file=frozen_ops.is_file;read=frozen_ops.read;
  parse=P.parse_line_with native storage;as_bytes=frozen_ops.bytes;size=frozen_ops.size;
  write=frozen_ops.write;mkdir=frozen_ops.mkdir;write_file=frozen_ops.write_file;
  debug=frozen_ops.debug;head=frozen_ops.head;make=frozen_ops.make;install_node=frozen_ops.install;
}
let rules_text="git status=>3 | custom\\n | error\\t\ninvalid\ngit=>9|fallback\nnewcmd=>7\n*=>2\npath/tool=>1\nnewcmd other=>4\n"
let fixture rules log=
 Vfs.next_ino:=10;Hashtbl.reset(Vfs.entries Vfs.root);
 (match rules with 1->Vfs.write_file Stubs.rules_path rules_text|2->ignore(Vfs.mkdir_p Stubs.rules_path)|3->Vfs.install Stubs.rules_path(Vfs.mk(Vfs.Builtin "config")0o644)|_->());
 (match log with 1->Vfs.write_file Stubs.log_path "earlier\n"|2->ignore(Vfs.mkdir_p Stubs.log_path)|3->Vfs.install Stubs.log_path(Vfs.mk(Vfs.Builtin "log")0o644)|4->
   let node=fst(Vfs.resolve ~cwd:"/"Stubs.rules_path)in ignore(Vfs.mkdir_p(Filename.dirname Stubs.log_path));Vfs.install Stubs.log_path node|_->());
 ignore(Vfs.mkdir_p "/usr/bin");Vfs.write_file "/usr/bin/git""existing"
let snapshot()=
 let rec walk path node acc=
  let payload=match node.Vfs.kind with Vfs.Dir _->"directory"|Vfs.File{data=Vfs.Mem data}->"file:"^Bytes.sub_string data.b 0 data.size
   |Vfs.File _->"disk"|Vfs.Builtin name->"builtin:"^name|Vfs.Symlink name->"link:"^name|Vfs.Chr name->"char:"^name in
  let acc=(path,node.ino,node.mode,payload)::acc in
  match node.kind with Vfs.Dir entries->List.fold_left(fun acc(name,child)->walk(path^"/"^name)child acc)acc
   (List.sort Stdlib.compare(Hashtbl.fold(fun name node xs->(name,node)::xs)entries[]))|_->acc in
 List.rev(walk ""Vfs.root[]),!Vfs.next_ino
let runtime_check ?fault ?(mode=0) ?(debug=1) ?(mutate=false) operation rules log argv=
 let run original=
  fixture rules log;O.reset ?at:fault();O.debug_mode:=debug;O.debug_callbacks:=[];
  let key=Lwt.new_key()in O.context:=(fun()->Lwt.get key);
  let async=ref[]and previous_async= !Lwt.async_exception_hook in
  Lwt.async_exception_hook:=(fun error->async:=(Printexc.to_string error,Lwt.get key):: !async);
  let open Lwt.Infix in
  let resumes=Queue.create()and intermediate=ref[]in
  let io name work=O.emit(name^"-io")[];match mode with
   |1->raise O.Fault|2->Lwt.fail O.Fault|3->Lwt.pause()>>=work
   |4->let promise,_=Lwt.task()in Lwt.on_cancel promise(fun()->O.emit("cancel-"^name)[]);promise
   |5->Lwt.pause()>>=fun()->Lwt.fail O.Fault
   |6->let promise,waker=Lwt.task()in Lwt.on_cancel promise(fun()->O.emit("cancel-"^name)[]);
      Queue.add(name,(fun()->match Lwt.state(work())with Lwt.Return value->Lwt.wakeup waker value|Lwt.Fail error->Lwt.wakeup_exn waker error|Lwt.Sleep->assert false))resumes;promise
   |_->work()in
  O.read_hook:=(fun node->io "read"(fun()->Vfs.read_string node));
  O.write_hook:=(fun node offset bytes start count->io "write"(fun()->Vfs.write_bytes node offset bytes start count));
  let changed=ref false in O.lookup_hook:=(fun path->if mutate&&path=Stubs.log_path&&not !changed then begin
   changed:=true;Vfs.write_file "/usr/bin/newcmd""installed during log lookup"
  end);
  let call()=if original=`Original then match operation with
   |"rules"->O.file_rules()>|=fun rules->Marshal.to_string(List.map shape rules)[]
   |"record"->O.record ~cwd:"/cwd\tvalue"argv(-19)>|=fun()->"unit"
   |"install"->O.install()>|=fun()->"unit"
   |_->O.run ~cwd:"/cwd\tvalue"argv ~stdin:(fun()->raise(Failure "stdin must remain unused"))>|=fun reply->Marshal.to_string reply[]
  else let action=match operation with "rules"->P.file_rules runtime_native()|"record"->P.record runtime_native "/cwd\tvalue"argv(-19)|"install"->P.install runtime_native()|_->P.run runtime_native "/cwd\tvalue"argv in
   (if original=`Frozen then Frozen.run_runtime_with ~native:runtime_native frozen_ops action
    else P.run_runtime_with runtime_native runtime_ops action) >|=function
   |P.Runtime_rules rules->Marshal.to_string(List.map new_shape rules)[]|P.Runtime_unit->"unit"|P.Runtime_reply reply->Marshal.to_string(Option.map(fun((status,output),error)->status,output,error)reply)[]|_->assert false in
  let result=try let promise=Lwt.with_value key(Some 700)call in
   let phase=match Lwt.state promise with Lwt.Return _->"returned"|Lwt.Fail _->"rejected"|Lwt.Sleep->"pending"in
   Lwt.with_value key(Some 999)(fun()->
    if mode=6&&not(Queue.is_empty resumes)&&fst(Queue.peek resumes)="read"then begin
     let _,wake=Queue.take resumes in
     Vfs.write_file "/while-reading""driver mutation";wake();
     intermediate:=(match Lwt.state promise with Lwt.Sleep->"pending-after-read"|Lwt.Return _->"return-after-read"|Lwt.Fail _->"failure-after-read"):: !intermediate
    end;
    if mode=4||mode=6 then Lwt.cancel promise);
   phase,observe(fun()->Lwt_main.run promise)
   with e->"thrown",Error(match e with O.Fault->"fault"|_->Printexc.to_string e)in
  let retained=List.rev !(O.debug_callbacks)in O.debug_callbacks:=[];
  let callbacks=Lwt.with_value key(Some 999)(fun()->List.map(fun callback->observe callback)retained)in
  if fault=None&&mode=6&&operation="run"&&rules=1&&log=1&& !intermediate<>["pending-after-read"]then failwith "later write was not suspended";
  let actual=result,List.rev !(O.events),O.buffer_state(),snapshot(),callbacks,List.rev !async,List.rev !intermediate in
  Lwt.async_exception_hook:=previous_async;
  O.context:=(fun()->None);O.read_hook:=Vfs.read_string;O.write_hook:=Vfs.write_bytes;O.lookup_hook:=(fun _->());actual in
 let expected=run `Original and actual=run `Generated in
 if run `Frozen <> actual then failwith "generated and frozen stub executors differ";
 incr checked;
 if expected<>actual then begin
  Printf.eprintf "runtime mismatch op=%s rules=%d log=%d mode=%d debug=%d fault=%s argv=%s\n"operation rules log mode debug(match fault with None->"none"|Some at->string_of_int at)(String.concat " "argv);
  List.iter(fun(label,((phase,result),events,_,_,_,_,_))->Printf.eprintf "%s %s %s\n"label phase(match result with Ok text->Printf.sprintf "%S"text|Error e->e);
   List.iter(fun(name,values)->Printf.eprintf "%s %s\n"name(String.concat ","(List.map(Printf.sprintf "%S")values)))events)["old",expected;"new",actual];
  failwith "runtime state/effect/phase differs"
 end;
 let _,events,_,_,_,_,_=expected in List.length events
let ()=
 if List.map shape O.defaults<>List.map new_shape Stubs.defaults then failwith "defaults differ";
 List.iter(fun operation->List.iter(fun rules->List.iter(fun log->List.iter(fun argv->List.iter(fun debug->
  ignore(runtime_check ~debug operation rules log argv))[0;1;2])
  [[];["/bin/git";"status"];["git";"-c";"x=y";"--no-pager";"status"];["unknown"];["kill"];["newcmd";"other"]])
  (if rules=1 then[0;1;2;3;4]else[0;1;2;3]))[0;1;2;3])["run";"record";"install";"rules"];
 List.iter(fun operation->List.iter(fun rules->List.iter(fun log->for mode=0 to 6 do
  let amount=runtime_check ~mode ~mutate:true operation rules log["git";"status"]in
  for fault=0 to amount do ignore(runtime_check ~fault ~mode ~mutate:true operation rules log["git";"status"])done
 done)[0;1;2])[0;1])["run";"record";"install";"rules"];
 Printf.printf "PASS: %d total stub comparisons include file/default precedence, append/create/debug and install order, aliased VFS nodes, retained callbacks, native scopes, failed/thrown/pending promises and cancellation.\n%!" !checked

let ()=
 let open Lwt.Infix in
 let run original operation rules log argv=
  fixture rules log;O.reset();O.observing:=false;O.debug_mode:=0;
  let result=try
   let promise=if original then match operation with
    |"rules"->O.file_rules()>|=fun rules->Marshal.to_string(List.map shape rules)[]
    |"record"->O.record ~cwd:"/cwd"argv 3>|=fun()->"unit"
    |"install"->O.install()>|=fun()->"unit"
    |_->O.run ~cwd:"/cwd"argv ~stdin:(fun()->assert false)>|=fun reply->Marshal.to_string reply[]
   else match operation with
    |"rules"->Stubs.file_rules()>|=fun rules->Marshal.to_string(List.map new_shape rules)[]
    |"record"->Stubs.record ~cwd:"/cwd"argv 3>|=fun()->"unit"
    |"install"->Stubs.install()>|=fun()->"unit"
    |_->Stubs.run ~cwd:"/cwd"argv ~stdin:(fun()->assert false)>|=fun reply->Marshal.to_string reply[]in
   Ok(Lwt_main.run promise)
   with error->Error(Printexc.to_string error)in
  let answer=result,snapshot()in O.observing:=true;answer in
 List.iter(fun operation->List.iter(fun rules->List.iter(fun log->List.iter(fun argv->
  let expected=run true operation rules log argv and actual=run false operation rules log argv in
  incr checked;if expected<>actual then failwith "public Stubs ABI/result/effects differ")
  [[];["/bin/git";"--version"];["git";"-c";"x=y";"status"];["unknown"]])[0;1;2])[0;1;2])["rules";"record";"install";"run"];
 Printf.printf "PASS: %d total stub comparisons include the public production primitive bridge and flat reply-tuple ABI.\n%!" !checked

(* The original uses separate literal occurrences. Native pools them and
   bytecode keeps them distinct; mutations must follow that backend's aliases. *)
let ()=
 let old_first=List.nth O.defaults 0 and old_second=List.nth O.defaults 1 in
 let new_first=List.nth Stubs.defaults 0 and new_second=List.nth Stubs.defaults 1 in
 let old_shared=old_first.O.out==old_second.out and new_shared=new_first.P.out==new_second.out in
 Printf.printf "git version default output old shared=%b, generated shared=%b\n%!" old_shared new_shared;
 if old_shared<>new_shared ||
    (match Sys.backend_type with Sys.Native -> not old_shared | Sys.Bytecode -> old_shared | Sys.Other _ -> false)
 then failwith "git version default output alias changed";
 let exercise original =
  let first,second=if original then old_first.O.out,old_second.O.out else new_first.P.out,new_second.P.out in
  let saved=first.[0] and saved_second=second.[0] in
  let bytes=Bytes.unsafe_of_string first in
  Fun.protect(fun()->
   fixture 0 0;O.reset();O.observing:=false;O.debug_mode:=0;
   let run argv=Lwt_main.run(if original then O.run ~cwd:"/"argv~stdin:(fun()->assert false)
    else Stubs.run ~cwd:"/"argv~stdin:(fun()->assert false))in
   (match run["git";"--version"]with Some(0,output,"")when output==first->()|_->failwith "first version reply copied its default output");
   Bytes.set bytes 0 'G';let reply=run["git";"version"]in
   match reply with Some(0,output,"")when output==second&&output.[0]=(if old_shared then 'G' else saved_second)->()
   |_->failwith "version alias was not observable through run")
   ~finally:(fun()->Bytes.set bytes 0 saved;O.observing:=true)
 in exercise true;exercise false;
 Printf.printf "PASS: git version defaults retain backend-specific alias identity and mutation through the run path.\n%!"

let record_weak weak events label =
 Gc.full_major ();
 events := (label, Weak.check weak 0) :: !events

let assert_traces name run cases =
 let show trace = String.concat ", " (List.map (fun (label, live) ->
   label ^ "=" ^ string_of_bool live) trace) in
 List.iter (fun scenario ->
   let expected = run false scenario in
   let actual = run true scenario in
   if expected <> actual then begin
     Printf.eprintf "Frozen %s: %s\nGenerated %s: %s\n"
       name (show expected) name (show actual);
     failwith ("stubs " ^ name ^ " lifetime differs")
   end) cases

let[@inline never] grammar_borrow generated _ =
 let weak = Weak.create 1 in
 let events = ref [] in
 let probe = record_weak weak events in
 let create capacity = let buffer=Buffer.create capacity in Weak.set weak 0 (Some buffer);buffer in
 let observed_storage = {
   P.allocate_buffer=create;
   put_char=(fun buffer value->probe "add";Buffer.add_char buffer(Char.chr value));
   contents=(fun buffer->probe "contents";Buffer.contents buffer);
 } in
 let tested = if generated then P.run_with Stubs.native observed_storage
   else Frozen.run_with {Frozen.buffer=create;add=observed_storage.put_char;contents=observed_storage.contents} in
 let action = P.Buffer(16, fun buffer->P.Add(buffer, 83, fun ()->P.Contents(buffer,
   fun text->probe "after contents";P.Done(P.Text text)))) in
 (match tested action with P.Text "S"->()|_->failwith "stubs inherited buffer contents");
 probe "after grammar";
 List.rev !events

let[@inline never] write_borrow generated pending_write =
 let weak = Weak.create 1 in
 let events = ref [] in
 let probe = record_weak weak events in
 let pending, wake = Lwt.task () in
 let payload size =
   let bytes = Bytes.make size 'x' in
   Weak.set weak 0 (Some bytes);
   bytes in
 let write _ _ bytes count =
   probe "provider";
   (match Weak.get weak 0 with Some stored when stored == bytes -> ()
     | _ -> failwith "stubs write changed borrowed bytes");
   if pending_write then pending else Lwt.return count in
 let node = Vfs.mk (Vfs.Builtin "stub") 0o755 in
 let run () =
   let action = P.Runtime_map (P.Runtime_write (node, 0, payload 257, 257),
     fun amount -> probe "mapped continuation"; P.Runtime_done amount) in
   if generated then P.run_runtime_with runtime_native {runtime_ops with write} action
   else Frozen.run_runtime_with ~native:runtime_native {frozen_ops with write} action in
 let result = run () in
 probe "entry returned";
 if pending_write then Lwt.wakeup wake 257;
 (match Lwt_main.run result with P.Runtime_amount 257->()|_->failwith "stubs mapped write amount");
 probe "settled";
 List.rev !events

let () =
 assert_traces "grammar buffer" grammar_borrow [()];
 assert_traces "write payload" write_borrow [false; true];
 print_endline "PASS: frozen and generated grammar buffers and ready/pending write payload Weak lifetimes matched"

let () =
 let prior_level = Logs.level () and prior_reporter = Logs.reporter () in
 let old_debug render = Logs.debug (fun m -> m "stub: %s" (render ())) in
 let events = ref [] in
 let marker = Failure "native debug renderer" in
 let reporter = { Logs.report = (fun _ _ ~over k message ->
   message (fun ?header:_ ?tags:_ fmt ->
     Format.kasprintf (fun text -> events := text :: !events; over (); k ()) fmt)) } in
 let run debug level fail =
   Logs.set_level level;
   events := [];
   let phase = try
     debug (fun () ->
       events := "render" :: !events;
       if fail then raise marker;
       "borrowed input\nwith line");
     false
   with error when error == marker -> true in
   phase, List.rev !events
 in
 Fun.protect
   (fun () ->
     Logs.set_reporter reporter;
     List.iter (fun level ->
       List.iter (fun fail ->
         assert (run old_debug level fail = run Stubs_formatting.debug level fail)
       ) [false; true]
     ) [None; Some Logs.Info; Some Logs.Debug])
   ~finally:(fun () -> Logs.set_level prior_level; Logs.set_reporter prior_reporter);
 Printf.printf "PASS: actual Logs filtering, rendering order, bytes and exception identity.\n%!"

let () =
 let module Old = Ocaml_stubs_public_reference in
 assert (Stubs.native == Old.native && Stubs.storage == Old.storage);
 assert (Stubs.runtime_native == Old.runtime_native);
 assert (Stubs.runtime_storage.P.read == Old.runtime_storage.P.read);
 assert (Stubs.defaults == Old.defaults);
 assert (Stubs.matches == Old.matches && Stubs.find == Old.find);
 List.iter (fun text ->
   assert (Stubs.unescape text = Old.unescape text);
   assert (Stubs.cut "=>" text = Old.cut "=>" text);
   assert (Stubs.parse_line text = Old.parse_line text)
 ) [""; "git status=>0 | borrowed\\toutput"; "node=>127 || missing"; "bad=>bad"];
 let input () = failwith "stub unexpectedly read stdin" in
 List.iter (fun argv ->
   let fresh = Lwt_main.run (Stubs.run ~cwd:"/" argv ~stdin:input) in
   let frozen = Lwt_main.run (Old.run ~cwd:"/" argv ~stdin:input) in
   assert (fresh = frozen)
 ) [[]; ["git"; "--version"]; ["gnu-make-unsupported"]; ["node"; "--version"]];
 print_endline "PASS: generated Stubs public entry points match the frozen bindings and share native provider aliases."
