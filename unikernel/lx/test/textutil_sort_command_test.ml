open Lwt.Infix
module R=Ocaml_textutil_reference
module O=Ocaml_textutil_sort_command_reference
module P=Textutil_sort_command
module A=Textutil_sort_command_adapter
module N=Textutil_sort_command_native
type implementation=Original|Frozen|Source
let checked=ref 0
let exception_view=function O.Fault->"fault"|Invalid_argument m->"invalid:"^m|Failure m->"failure:"^m|Stack_overflow->"stack"|e->Printexc.to_string e
let evaluate action=match(try Ok(action())with e->Error(exception_view e))with
 |Error e->"raised",Error e
 |Ok promise->let initial=match Lwt.state promise with Lwt.Return _->"return"|Lwt.Fail _->"fail"|Lwt.Sleep->"sleep"in
  initial,(try Ok(Lwt_main.run promise)with e->Error(exception_view e))
let setup()=
 Vfs.now:=(fun()->0.);Hashtbl.reset(Vfs.entries Vfs.root);ignore(Vfs.mkdir_p "/work");ignore(Vfs.mkdir_p "/work/dir");
 List.iter(fun(path,text)->Vfs.install("/work/"^path)(Vfs.new_file text))
 ["a","b\na\nA\n2\n10\n";"b"," c\n\nD\n2\n";"empty","";"ordered","a\nb\nc\n";"same","x\nx\nx\n";"output","old"]
let file_view()=List.map(fun path->path,match Vfs.lookup ~cwd:"/work"path with
 |None->None|Some n->Some(n.Vfs.mode,Lwt_main.run(Vfs.read_string n)))[ "a";"b";"output";"-"]
let context ?(write_delay=false) ?(mutate=false) ()=
 let input=ref["stdin one\n";"stdin two\n"]and writes=ref 0 in
 let write kind text=
  let perform()=O.emit kind[text];incr writes;(if mutate&& !writes=1 then Vfs.write_file "/work/b" "changed\n");Lwt.return_unit in
  if write_delay then Lwt.pause() >>=perform else perform()in
 let ctx:Cmd.ctx={cwd="/work";env=[];piped=true;out=write "out";err=write "err";
 stdin=(fun()->O.emit "stdin"[];let text=match !input with []->""|x::rest->input:=rest;x in Lwt.return text);
 run=(fun _ ~stdin:_ ~out:_->assert false)}in ctx,input
let input_run ?fault ?(delay=false) ?(write_delay=false) ?(callback_failure=0) implementation files codes=
 setup();O.reset ?fault ~delay();let ctx,input=context ~write_delay ~mutate:true()in
 let codes=ref codes and progress=ref []in
 let process file text=
  O.emit "callback"[file;text];progress:=(file,text)::!progress;
  let code=match !codes with []->0|x::rest->codes:=rest;x in
  if callback_failure=1 then Lwt.fail O.Fault else if callback_failure=2 then raise O.Fault
  else if callback_failure=3 then Lwt.pause() >>=fun()->Lwt.fail O.Fault
  else if write_delay then Lwt.pause()>|=fun()->code else Lwt.return code in
 let call _ file text=process file text >|=fun code->code,() in
 let action()=match implementation with
 |Original->O.read_inputs ctx "input-test"files process
 |Frozen->A.run_inputs_with {A.read=O.read_path ctx;error=ctx.err} call "input-test" files () >|=fst
 |Source->P.run_inputs_with {P.read=O.read_path ctx;error=ctx.err} call "input-test" files () >|=fst in
 evaluate action,List.rev !(O.events),!input,!codes,List.rev !progress,file_view()
let input_check ?fault ?delay ?write_delay ?callback_failure files codes=
 let expected=input_run ?fault ?delay ?write_delay ?callback_failure Original files codes in
 let frozen=input_run ?fault ?delay ?write_delay ?callback_failure Frozen files codes in
 let actual=input_run ?fault ?delay ?write_delay ?callback_failure Source files codes in
 incr checked;if expected<>actual||frozen<>actual then failwith("input fold differs #"^string_of_int !checked)
let spec=[(["n";"numeric-sort"],Cmd.No);(["r";"reverse"],No);(["u";"unique"],No);(["f";"ignore-case"],No);(["b";"ignore-leading-blanks"],No);
 (["d";"dictionary-order"],No);(["g";"general-numeric-sort"],No);(["h";"human-numeric-sort"],No);(["V";"version-sort"],No);(["M";"month-sort"],No);(["R";"random-sort"],No);
 (["k";"key"],Req);(["t";"field-separator"],Req);(["o";"output"],Req);(["s";"stable"],No);(["c";"check"],Opt);(["C"],No);(["z";"zero-terminated"],No);
 (["S";"buffer-size"],Req);(["T";"temporary-directory"],Req);(["parallel"],Req);(["i";"ignore-nonprinting"],No);(["m";"merge"],No);(["sort"],Req)]
let sort_run ?fault ?(delay=false) ?(write_delay=false) ?(mutate=false) implementation args=
 setup();O.reset ?fault ~delay();let ctx,input=context ~write_delay ~mutate()in
 let byte text=O.emit "byte"[text];text.[0] in
 let action()=match implementation with
 |Original->O.sort ctx args
 |Frozen|Source->match Cmd.getopt spec args with
  |Error e->Cmd.usage ctx "sort" e 2
  |Ok(opts,files)->match implementation with
   |Frozen->A.run_with {A.inputs={read=O.read_path ctx;error=ctx.err};byte;
      stable_sort=(fun config lines->O.emit "stable"[];A.stable_sort config lines);
      hash_sort=(fun lines->O.emit "hash"[];A.hash_sort lines);
      write=O.write_path ctx;out=ctx.out;error=ctx.err} opts files
   |Source->P.run_with N.native {P.inputs={read=O.read_path ctx;error=ctx.err};sort_byte=byte;
      stable_sort=(fun config lines->O.emit "stable"[];N.stable_sort config lines);
      hash_sort_lines=(fun lines->O.emit "hash"[];N.hash_sort lines);
      write=O.write_path ctx;out=ctx.out;report=ctx.err} opts files
   |Original->assert false in
 evaluate action,List.rev !(O.events),!input,file_view()
let sort_check ?fault ?delay ?write_delay ?mutate args=
 let expected=sort_run ?fault ?delay ?write_delay ?mutate Original args in
 let frozen=sort_run ?fault ?delay ?write_delay ?mutate Frozen args in
 let actual=sort_run ?fault ?delay ?write_delay ?mutate Source args in
 incr checked;if expected<>actual||frozen<>actual then begin
  Printf.eprintf "Sort command mismatch #%d args=%s fault=%s\n" !checked(String.concat " "(List.map(Printf.sprintf "%S")args))(match fault with None->"none"|Some n->string_of_int n);
  let dump((initial,result),events,_,_)=Printf.eprintf "initial=%s result=%s\n"initial(match result with Ok n->string_of_int n|Error e->e);
   List.iter(fun(k,vs)->Printf.eprintf "%s %s\n"k(String.concat ","(List.map(Printf.sprintf "%S")vs)))events in
  dump expected;dump frozen;dump actual;failwith "sort command differs"
 end
let public original args=
 setup();let ctx,_=context()in O.reset ~delay:false();
 evaluate(fun()->(if original then R.sort else Textutil.sort)ctx args),List.rev !(O.events),file_view()
let contract label passed =
 incr checked;if not passed then failwith("sort contract: "^label)
let collect()=Gc.full_major();Gc.full_major()
let fields_and_stable()=
 let field_source=["";"a";"b";String.make 20 'c'] in
 let observe f=try `Value(f())with e->`Error(exception_view e)in
 List.iter(fun offset->
  let old=A.native.P.get_field field_source and source=N.native.P.get_field field_source in
  let same=match observe(fun()->old offset),observe(fun()->source offset)with
   |`Value a,`Value b->a==b|`Error a,`Error b->a=b|_->false in
  contract"strict borrowed field access and exception payload"same;
  List.iter(fun count->
   let old=A.native.P.slice_fields field_source and source=N.native.P.slice_fields field_source in
   let same=match observe(fun()->old offset count),observe(fun()->source offset count)with
    |`Value a,`Value b->List.for_all2(==)a b|`Error a,`Error b->a=b|_->false in
   contract"borrow original array elements through strict native slicing"same
  )[-1;0;1;3;4;max_int]
 )[min_int;-1;0;1;3;4;max_int];
 let keys=[Option.get(Textutil_sort_command.parse_key A.native.P.base "1,1n")]in
 let config=P.make_config ["s",None] [] "" None keys in
 let lines=List.init 3000(fun index->
  Bytes.unsafe_to_string(Bytes.of_string(Printf.sprintf "%d trailing %d"(index mod 13)index)))in
 let measure sort=
  collect();let prior=Gc.allocated_bytes()in
  let sorted=sort config lines in sorted,Gc.allocated_bytes()-.prior in
 let old,old_bytes=measure A.stable_sort and source,new_bytes=measure N.stable_sort in
 contract"stable native sorting returns the same borrowed strings in equal-key order"
  (List.for_all2(==)old source);
 contract"stable native sort adds only constant allocation"
  (abs_float(new_bytes-.old_bytes)<8192.);
 Printf.printf"stable sort 3k keyed lines: frozen %.0fB Source %.0fB\n"old_bytes new_bytes
let input_scope()=
 let check run=
  let scope=Lwt.new_key()and events=ref [] in
  let note phase=events:=(phase,Lwt.get scope)::!events in
  let pending,wake=Lwt.task()in
  let read path=note("read:"^path);if path="first"then pending else Lwt.return(Ok "two")in
  let process state path _=note("process:"^path);Lwt.return(0,state+1)in
  let error _=note"error";Lwt.return_unit in
  let promise=Lwt.with_value scope(Some 71)(fun()->run read error process)in
  contract"suspends before invoking the first process" (Lwt.is_sleeping promise);
  Lwt.with_value scope(Some 29)(fun()->Lwt.wakeup wake(Ok "one"));
  List.rev !events,Lwt.state promise in
 let frozen=check(fun read error process->A.run_inputs_with {A.read;error} process "sort" ["first";"second"] 0)in
 let source=check(fun read error process->P.run_inputs_with {P.read;error} process "sort" ["first";"second"] 0)in
 contract"callback and subsequent input observe the saved initiating Lwt scope"
  (frozen=source&&source=
   (["read:first",Some 71;"process:first",Some 71;"read:second",Some 71;"process:second",Some 71],
    Lwt.Return(0,2)))
let ()=
 fields_and_stable();input_scope();
 let files_cases=[[];["a"];["-"];["-";"-"];["a";"missing";"-";"b"];["missing";"missing2";"a"];["dir";"a"];["a";"a"];["empty";"-"]]in
 let codes_cases=[[];[0];[9;0;-1;max_int];[max_int;min_int;3];[min_int;-1;0;1];[1;1;1]]in
 List.iter(fun files->List.iter(fun codes->List.iter(fun delay->List.iter(fun write_delay->
  input_check ~delay ~write_delay files codes;
  let _,events,_,_,_,_=input_run ~delay ~write_delay Original files codes in
  for fault=0 to List.length events do input_check ~fault ~delay ~write_delay files codes done
 )[false;true])[false;true])codes_cases)files_cases;
 List.iter(fun callback_failure->List.iter(fun files->List.iter(fun delay->
  input_check ~callback_failure ~delay files[9;max_int]
 )[false;true])files_cases)[1;2;3];
 let modes=[[];["-n"];["-g"];["-h"];["-V"];["-f"];["-d"];["-r"];["-R"];["-Ru"];["-s"];["-u"];["-nrsu"];["-c"];["-C"];["-cu"];["-cR"];["-C";"-ooutput"];["-cRu"];["-z"];
 ["-k1"];["-k0"];["-kbad"];["-k1";"-kbad"];["-k1.2,2.1nr"];["-t";""];["-t";"";"-kbad"];["-t:";"-k2"];["-t";"\\0"];["-t";"\\t"];
 ["-ooutput"];["-o";"-"];["-o";"missing/file"];["-o";"dir"];["-ooutput";"-o";"missing/file"];["--sort=version"];["--sort=general-numeric"];["--bad"]]in
 List.iter(fun opts->List.iter(fun files->let args=opts@files in
  sort_check args;sort_check ~delay:true ~write_delay:true ~mutate:true args;
  incr checked;if public true args<>public false args then failwith "public sort command differs"
 )files_cases)modes;
 List.iter(fun args->List.iter(fun delay->List.iter(fun write_delay->
  let _,events,_,_=sort_run ~delay ~write_delay Original args in
  for fault=0 to List.length events do sort_check ~fault ~delay ~write_delay ~mutate:true args done
 )[false;true])[false;true])
 [["a";"missing";"-";"b"];["-Rnu";"a";"b"];["-ooutput";"missing";"a"];["-c";"missing";"ordered"];["-k0";"a"];["-t";"";"-kbad";"a"]];
 for byte=0 to 255 do sort_check["-t";String.make 1(Char.chr byte);"-k1";"a";"b"]done;
 List.iter(fun opts->
  incr checked;if P.has opts "k"<>Cmd.has opts "k"||P.value opts "k"<>Cmd.value opts "k"||P.values opts "k"<>Cmd.values opts "k"then failwith "raw option selection differs"
 )[[];["k",None];["k",Some "1";"k",None];["k",Some "1";"other",Some "2";"k",Some "3"]];
 let rng=Random.State.make[|0x53434d44;0x534f4d41|]in
 for _=1 to 3000 do
  let args=(List.nth modes(Random.State.int rng(List.length modes)))@(List.nth files_cases(Random.State.int rng(List.length files_cases)))in
  sort_check ~delay:(Random.State.bool rng) ~write_delay:(Random.State.bool rng) ~mutate:(Random.State.bool rng)args
 done;
 input_check (List.init 20000(fun _->"empty"))[];
 sort_check ("-u"::List.init 20000(fun _->"empty"));
 (* Large option lists must use bounded native stack while preserving the
    original control order, including a strict separator failure before keys. *)
 let many_flags=List.init 200000(fun i->if i land 1=0 then "-n"else "-r")in
 let canonical=List.map(fun flag->Cmd.drop 1 flag,None)many_flags@["ignored",Some "x";"sort",Some "version"]in
 let legacy_global opts=String.concat ""(List.filter_map(fun(k,_)->if String.length k=1&&String.contains "nrfbdghVM"k.[0]then Some k else None)opts)
  ^(match Cmd.value opts "sort"with Some "numeric"->"n"|Some "version"->"V"|Some "human-numeric"->"h"|Some "general-numeric"->"g"|_->"")in
 incr checked;if legacy_global canonical<>P.global_options canonical then failwith "large global flags changed order";
 List.iter(fun tail->let args=many_flags@tail in
  sort_check args;
  incr checked;if public true args<>public false args then failwith "large public sort control differs"
 )[["a";"b"];["-c";"ordered"];["-t";"";"-kbad";"a"];["-t:";"-kbad";"a"]];
 let many_keys=List.init 200000(fun _->"-k1")in
 sort_check(many_keys@["ordered"]);
 incr checked;if public true(many_keys@["ordered"])<>public false(many_keys@["ordered"])then failwith "large key validation differs";
 Printf.printf "PASS: %d shared-input/sort control result/promise/I-O/fault comparisons match original OCaml, including status reset, stdin aliases, validation order, phase scopes, stable/hash sorting and long input lists.\n" !checked
