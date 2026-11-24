module O=Ocaml_shell_heredoc_reference
module R=Ocaml_shell_heredoc_production_reference
module A=Shell_heredoc_adapter
module P=Shell_heredoc
let checked=ref 0
let ensure label value=incr checked;if not value then failwith label
let error_text=function O.Harness_failure _ as error->raise error|error->Printexc.to_string error
let writes={P.put=(fun b c->O.Buffer.add_char b c;b);append=(fun b s->O.Buffer.add_string b s;b)}
let primitives scan={P.write_ops=writes;length=O.String.length;buffer=O.Buffer.create;
 make_callbacks=(fun b->{A.mark=(fun k p->ignore(P.marker writes b k p));add=(fun text->ignore(writes.P.append b text))});
 get=O.String.get;index=O.String.index_from_opt;sub0=O.String.sub;contents=O.Buffer.contents;
 scan=(fun body position quoted callbacks->scan body position~quoted~mark:callbacks.A.mark~add:callbacks.A.add)}
let capture engine input mutation fault error mode=
 O.events:=[];O.ordinal:=0;O.fault:=None;O.error:=error;O.hook:=(fun _->());O.last_buffer:=None;
 let bytes=Bytes.of_string input in let body=Bytes.unsafe_to_string bytes in
 let reads=ref 0 and retained=ref None in
 O.hook:=(fun name->
  if name="get"then incr reads;
  (match mutation,name with
  |1,"buffer"when Bytes.length bytes>0->Bytes.set bytes 0 '$'
  |2,"get"when Bytes.length bytes>1&& !reads=2->Bytes.set bytes 1 '\n'
  |3,"get"when Bytes.length bytes>1&& !reads=3->Bytes.set bytes 1 'x'
  |4,"put"when Bytes.length bytes>0->Bytes.set bytes(Bytes.length bytes-1)'$'
  |5,"index"when Bytes.length bytes>1->Bytes.set bytes(Bytes.length bytes-1)'`'
  |_->()));
 let scan body position~quoted~mark~add=
  O.emit"scan"[string_of_int position;string_of_bool quoted];(match !retained with None->()|Some(old_mark,old_add)->if old_mark!=mark||old_add!=add then raise(O.Harness_failure"scanner callback identity changed"));retained:=Some(mark,add);
  if mode=0 then Shell.scan_dollar body position~quoted~mark~add else
  (mark 'v' "saved";add "tail";position+1)in
 O.fault:=fault;
 let run()=match engine with
  | `Original -> O.encode scan body
  | `Frozen -> A.run(primitives scan)body
  | `Generated -> P.run(primitives scan)body in
 let result=try Ok(run())with error->Error(error_text error)in
 O.fault:=None;O.hook:=(fun _->());
 let before=match !(O.last_buffer)with None->None|Some b->Some(Buffer.contents b)in
 let trace=List.rev !(O.events)in
 (match !retained with None->()|Some(mark,add)->mark 'z' "late";add "after");
 let after=match !(O.last_buffer)with None->None|Some b->Some(Buffer.contents b)in
 result,trace,Bytes.to_string bytes,before,after
let check input mutation fault error mode=
 let old=capture `Original input mutation fault error mode in
 let frozen=capture `Frozen input mutation fault error mode in
 if old<>frozen then failwith "frozen heredoc adapter differs from independent original";
 let fresh=capture `Generated input mutation fault error mode in
 incr checked;if old<>fresh then failwith(Printf.sprintf"heredoc#%d input=%S mutation%d fault%s mode%d\nold=%s\nnew=%s" !checked input mutation(Option.fold~none:"none"~some:string_of_int fault)mode(String.escaped(Marshal.to_string old[]))(String.escaped(Marshal.to_string fresh[])));old
let benchmark encoder size=
 let body=String.make size 'x'in Gc.full_major();let bytes=Gc.allocated_bytes()and time=Sys.time()in
 let result=encoder Shell.scan_dollar body in let allocated=Gc.allocated_bytes()-.bytes in
 ensure "literal encoding changed large bytes"(result=body&&(size=0||result!=body));
 Printf.printf "Heredoc literal%d: %.0f allocated bytes,%.6f CPU seconds\n%!"size allocated(Sys.time()-.time);allocated
let ()=if Array.length Sys.argv=4&&Sys.argv.(1)="--benchmark"then(
 let encode=if Sys.argv.(2)="native"then R.encode else if Sys.argv.(2)="source"then P.encode else invalid_arg"benchmark encoder"in
 ignore(benchmark encode(int_of_string Sys.argv.(3)));exit 0)
let ()=
 let chars=['x';'\\';'$';'`';'\n';'\000';'\001';'\002';'\255';'(';')';'{';'}']in
 let values=ref[""]in
 List.iter(fun a->let a=String.make 1 a in values:=a::!values;List.iter(fun b->let ab=a^String.make 1 b in values:=ab::!values;List.iter(fun c->values:=(ab^String.make 1 c)::!values)chars)chars)chars;
 List.iter(fun text->ignore(check text 0 None(O.Fault 99)0))!values;
 let examples=["plain";"\\$";"\\`";"\\\\";"\\\n";"trailing\\";"$NAME";"${x:-default}";"$(echo hi)";"$((2+3))";"`echo hi`";"`unfinished";"\\x\\$\\\n";"$x`y`$z"]in
 List.iter(fun text->for mutation=0 to 5 do for mode=0 to 1 do
 let _,trace,_,_,_=check text mutation None(O.Fault 99)mode in
 List.iteri(fun n _->ignore(check text mutation(Some n)(O.Fault n)mode);ignore(check text mutation(Some n)(Failure"unknown")mode))trace
 done done)examples;
 let rng=Random.State.make[|117;1729|]in
 for _=1 to 5000 do let text=String.init(Random.State.int rng 80)(fun _->Char.chr(Random.State.int rng 256))in ignore(check text(Random.State.int rng 6)None(O.Fault 99)(Random.State.int rng 2))done;
 Printf.printf"PASS: %d heredoc value/live-byte/ordered primitive/fault/retained-marker comparisons\n%!" !checked
let ()=
 let output=Buffer.create 32 in
 let io=Shell.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:["X","value"]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()in
 let out={Shell.o=(fun text->Buffer.add_string output text;Lwt.return_unit);e=(fun text->raise(O.Harness_failure("unexpected stderr:"^text)))}in
 let promise=Shell.run_script io"cat <<EOF\n$X\\$X\nEOF\n"~stdin:Cmd.no_input out in
 let stages=ref 0 in while Lwt.is_sleeping promise&&Lwt.paused_count()>0 do incr stages;if !stages>20 then raise(O.Harness_failure"unexpected public script pauses");Lwt.wakeup_paused()done;

 ensure"actual nested heredoc encoder branch"(Lwt.state promise=Lwt.Return 0&&Buffer.contents output="value$X\n")
let[@inline never] retained_provider original=
 let marker=Bytes.make(1024*1024)'p'in let weak=Weak.create 1 in Weak.set weak 0(Some marker);
 let retained=ref None in
 let scan _ position~quoted~mark~add=
  if not quoted||Bytes.length(Sys.opaque_identity marker)<>1024*1024 then raise(O.Harness_failure"scanner provider");
  add "before";retained:=Some(mark,add);position+1 in
 let result=if original then R.encode scan"$"else P.encode scan"$"in weak,retained,result
exception Stop_prefix of int
let ()=
 let old,old_callbacks,old_result=retained_provider true and fresh,new_callbacks,new_result=retained_provider false in
 Gc.full_major();Gc.full_major();
 ensure"retained marker kept consumed scanner provider"(not(Weak.check old 0)&&not(Weak.check fresh 0));
 List.iter(fun callbacks->match !callbacks with Some(mark,add)->mark '\255'"payload";add "after"|None->raise(O.Harness_failure"no retained callbacks"))[old_callbacks;new_callbacks];
 ensure"after-return markers changed contents snapshot"(old_result="before"&&new_result=old_result);
 let prefix encode=
  let calls=ref 0 in
  let scan _ position~quoted:_~mark:_~add=incr calls;if !calls=17 then raise(Stop_prefix !calls);add "x";position in
  try ignore(encode scan"$");raise(O.Harness_failure"nonprogress completed")with Stop_prefix n->n,!calls in
 ensure"delegated nonprogress prefix was bounded in production"(prefix R.encode=prefix P.encode&&prefix P.encode=(17,17));
 let escaped=try ignore(check"x"0(Some 0)(O.Harness_failure"guard")0);false with O.Harness_failure"guard"->true in
 ensure"driver exception became native result"escaped;
 let old=benchmark R.encode(1024*1024)and fresh=benchmark P.encode(1024*1024)in
 ensure"encoder literal allocation exceeds bounded cursor cost"(fresh<=old+.float_of_int(32*1024*1024)+.8192.);
 Printf.printf"PASS: %d final heredoc checks including actual branch,raw retained-provider release,nonprogress prefix and1MiB resource\n%!" !checked
let[@inline never] retained_input original=
 let bytes=Bytes.make(1024*1024)'x'in Bytes.set bytes 0 '$';
 let weak=Weak.create 1 in Weak.set weak 0(Some bytes);let callbacks=ref None in
 let scan _ position~quoted:_~mark~add=callbacks:=Some(mark,add);position+1 in
 let result=if original then R.encode scan(Bytes.unsafe_to_string bytes)else P.encode scan(Bytes.unsafe_to_string bytes)in
 weak,callbacks,result
let ()=
 let old,old_callbacks,old_result=retained_input true and fresh,new_callbacks,new_result=retained_input false in
 Gc.full_major();Gc.full_major();
 ensure"retained callbacks kept consumed input bytes"(not(Weak.check old 0)&&not(Weak.check fresh 0)&&old_result=new_result&&String.length old_result=1024*1024-1);
 List.iter(fun callbacks->match !callbacks with Some(mark,add)->mark 'k'"later";add "again"|None->raise(O.Harness_failure"missing input callbacks"))[old_callbacks;new_callbacks];
 ensure"later callback writes mutated copied result"(old_result=new_result&&String.length old_result=1024*1024-1);
 Printf.printf"PASS: %d heredoc checks after raw retained-input GC/snapshot contracts\n%!" !checked

let ()=
 let failure=O.Fault 1234 in
 let trace engine reject=
  let bytes=Bytes.of_string "$x$y" in
  let body=Bytes.unsafe_to_string bytes in
  let saved=ref None and facts=ref [] in
  let scan source position ~quoted ~mark ~add=
   ensure "heredoc scan lost borrowed body or quoted label" (source==body&&quoted);
   facts:=position::!facts;
   (match !saved with
   | None->saved:=Some(mark,add);Bytes.set bytes 1 'A'
   | Some(first_mark,first_add)->
      ensure "heredoc scanner callbacks were rebuilt in the same buffer"
       (first_mark==mark&&first_add==add);
      if reject then raise failure);
   mark 'v' (String.make 1 source.[position+1]);
   add "tail";
   position+2 in
  let result=try `Value(engine scan body)with error when error==failure->`Exact_exception in
  (match !saved with Some(mark,add)->mark 'k' "deferred";add "later"|None->failwith "no heredoc callbacks escaped");
  result,List.rev !facts in
 List.iter(fun reject->
  let expected=trace R.encode reject in
  ensure "exact frozen heredoc scanner trace changed" (expected=trace A.encode reject);
  ensure "generated heredoc scanner changed label/body/exception trace" (expected=trace P.encode reject)
 )[false;true];
 Printf.printf"PASS: heredoc labelled scanner exact body/callback aliases and exception identity (%d total)\n%!" !checked
