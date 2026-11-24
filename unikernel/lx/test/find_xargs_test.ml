module P=Find_xargs
module A=Find_xargs_adapter
module R=Ocaml_find_xargs_reference
let checks=ref 0
let check label a b=incr checks;if a<>b then failwith label
let observe f=try Ok(f())with e->Error(Printexc.to_string e)
let bytes={P.runtime.byte_operations with P.byte_index=R.String.index_from_opt;byte_trim=R.String.trim;byte_cut=R.Stubs.cut;byte_unescape=R.Stubs.unescape}
let native={P.runtime.intrinsics with
 P.policy_bytes=bytes;
 policy_getopt=(fun args->match R.getopt ~stop_at_operand:true R.xargs_spec args with Ok result->P.Inl result|Error message->P.Inr message);
 policy_has=R.has;policy_value=R.value;policy_int_value=(fun opts key default->R.int_value opts key ~default);
 policy_int=R.int_of_string_opt;
 checked_quote=P.quoted_with bytes;checked_leading=P.leading_with bytes;checked_replace=P.replace_with bytes;checked_chunks=P.chunks_with bytes}
let quotes text=
 R.calls:=[];let old=observe(fun()->R.split_quoted text)in let trace=List.rev !R.calls in
 R.calls:=[];let current=observe(fun()->match P.quoted_with bytes text with P.Inl words->Ok words|P.Inr message->Error message)in
 check "quoted bytes/output/index order"(old,trace)(current,List.rev !R.calls)
let scenario ?fault ?(cancel=false) ?cancel_after ?(production=false) args input file_result statuses mode=
 let run old=
  let queue=Queue.create()and remaining=ref statuses and index=ref 0 in
  R.calls:=[];R.fault_after:=fault;
  let respond name value=
   incr index;R.call("io:"^name^":"^string_of_int !index);
   if !index mod 3<>1 then Lwt.return value else match mode with
   |0->Lwt.return value|1->raise(Failure"synchronous xargs callback")|2->Lwt.fail(Failure"rejected xargs callback")
   |kind->let promise,wake=Lwt.task()in Queue.add(fun()->if kind=4 then Lwt.wakeup_exn wake(Failure"delayed xargs callback")
     else if kind=5 then Lwt.wakeup_exn wake Lwt.Canceled else Lwt.wakeup wake value)queue;promise in
  let out text=R.call("out:"^text);respond "out"()in
  let err text=R.call("err:"^text);respond "err"()in
  let stdin()=respond "stdin" input in
  let reader _ctx path=respond("file:"^path)file_result in
  R.reader:=reader;
  let run argv ~stdin:command_stdin ~out:command_out=
   R.call("command:"^String.concat"|"argv);
   check "child stdin identity" true(command_stdin==Cmd.no_input);
   check "child output identity" true(command_out==out);
   check "child stdin empty"(Lwt.Return"")(Lwt.state(command_stdin()));
   let status=match !remaining with []->0|rc::rest->remaining:=rest;rc in
   respond "run" status in
  let ctx={Cmd.cwd="/";env=[];out;err;stdin;piped=true;run}in
  let made=try Some(if old then R.xargs ctx args else if production then Findx.xargs ctx args else
   P.run_with native {P.read_file=(fun path->R.call("read-file:"^path);reader ctx path);
    input=stdin;stdout=out;stderr=err;run_cmd=(fun argv->run argv ~stdin:Cmd.no_input ~out)} args),None with e->None,Some(Printexc.to_string e)in
  let phase()=match made with Some promise,_->(match Lwt.state promise with Lwt.Return status->`Return status|Lwt.Fail e->`Failed(Printexc.to_string e)|Lwt.Sleep->`Pending)
   |_,Some error->`Thrown error|_->assert false in
  let observations=ref[("initial",phase(),!remaining,List.rev !R.calls)]in
  let cancel_now()=let scope=try(match made with Some p,_->Lwt.cancel p|_->());"cancel returned"with e->"cancel threw:"^Printexc.to_string e in
   observations:=(scope,phase(),!remaining,List.rev !R.calls)::!observations in
  if cancel then cancel_now();
  let wakes=ref 0 in
  while not(Queue.is_empty queue)do let wake=Queue.take queue in
   let scope=try wake();"wake returned"with e->"wake threw:"^Printexc.to_string e in
   observations:=(scope,phase(),!remaining,List.rev !R.calls)::!observations;
   incr wakes;if cancel_after=Some !wakes then cancel_now()
  done;
  R.fault_after:=None;List.rev !observations,List.length !R.calls in
 let old,count=run true and current,_=run false in
 if production then
  (* Production uses the same native primitives without the test observations. *)
  let normalize values=List.map(fun(scope,phase,statuses,trace)->scope,phase,statuses,List.filter(fun event->
   String.starts_with ~prefix:"io:"event||String.starts_with ~prefix:"out:"event||String.starts_with ~prefix:"err:"event||String.starts_with ~prefix:"command:"event)trace)values in
  check "production xargs context/status/phase binding"(normalize old)(normalize current)
 else begin
  if old<>current then begin
   let dump label values=List.iter(fun(scope,phase,statuses,trace)->Printf.eprintf "%s %s %s remaining=%s\n%s\n%!" label scope
    (match phase with `Return n->"return:"^string_of_int n|`Failed e->"failed:"^e|`Thrown e->"thrown:"^e|`Pending->"pending")
    (String.concat ","(List.map string_of_int statuses))(String.concat "\n"trace))values in
   dump "old"old;dump "new"current
  end;
  check("xargs "^String.concat" "args)old current
 end;
 count
let ()=
 check "option specification"R.xargs_spec P.runtime.spec;
 List.iter quotes["";"a b";"'a b' c";"\"a b\"c";"''\"\"";"a\\ b";"a\\";"'\\n'";"\r\012\000\255";"'bad";"\"bad"];
 for a=0 to 255 do for b=0 to 255 do quotes(String.init 2(function 0->Char.chr a|_->Char.chr b))done done;
 let rng=Random.State.make[|44991;90|]in
 let alphabet="abc \t\n\r\012'\"\\\000"in
 let random n=String.init(Random.State.int rng n)(fun _->alphabet.[Random.State.int rng(String.length alphabet)])in
 for _=1 to 15000 do quotes(random 100)done;
 let cases=[[],"a b\nc";["-n";"1";"echo"],"a b c";["-n";"2";"-t";"cmd"],"a b c d e";
 ["-0";"cmd"],"a\000b\000";["-d";",";"-n";"1";"cmd"],"a\n,b\n,";
 ["-d";"\\n";"cmd"],"a\nb\n";["-d";"\\0";"cmd"],"a\000b\000";
 ["-I";"{}";"echo";"x{}y"]," a b\n\t c d\n\n";["-i";"echo";"{}"],"a\nb";
 ["-L";"1";"echo"],"a\nb\nc";["-L";"2";"echo"],"a\nb\nc";
 ["-L";"1";"echo"],"'first\n\"second";["-l2";"echo"],"a\n b\n\nc";
 ["-E";"stop";"cmd"],"a\nstop\nb";["-0";"-E";"stop";"cmd"],"a\000stop\000b\000";
 ["-r"],"";[],"";["-I";"{}";"cmd"],"";["-L";"0"]," \n\t\n";
 ["-l0"],"";["-n";"-1";"cmd"],"a b";["-n";"bad";"cmd"],"a b";
 ["-a";"file";"-n";"1";"cmd"],"unused";["--version"],"unused";["--bad"],"unused";
 ["-d"],"";["-I";"{}";"-0";"cmd"],"a\000b\000";
 ["-L";"1";"-I";"{}";"cmd";"{}"],"  a b\n\n c d";
 ["-n";"1";"-L";"2";"cmd"],"a b\nc d\ne f";
 ["-E";"stop";"-eother";"cmd"],"a\nstop\nb\nother\nc"]in
 let outcomes=[[0;0;0];[1;0;2];[127;0];[126;0];[255;0];[128;254;0];[-1;0];[min_int;max_int;0]]in
 List.iter(fun(args,input)->List.iter(fun statuses->for mode=0 to 5 do
  ignore(scenario args input(Ok"from file\nsecond")statuses mode);
  if mode>=3 then(ignore(scenario ~cancel:true args input(Ok"file")statuses mode);ignore(scenario ~cancel_after:1 args input(Ok"file")statuses mode))
 done)outcomes)cases;
 List.iter(fun(args,input)->let count=scenario args input(Ok"file one\nfile two")[0;255]0 in
  for fault=0 to count-1 do ignore(scenario ~fault args input(Ok"file one\nfile two")[0;255]0)done)cases;
 List.iter(fun result->List.iter(fun mode->ignore(scenario["-a";"file";"cmd"]""result[0]mode))[0;1;2;3;4;5])
  [Ok"a b";Error"file problem"];
 List.iter(fun(args,input)->if not(List.mem"-a"args)then ignore(scenario ~production:true args input(Ok"unused")[0;255]0))cases;
 (* Original nonpositive -L/-l and empty replacement recursion can terminate
    via Stack_overflow. These finite observations check non-progress only;
    they do not claim identical terminal resource failures for the drivers. *)
 List.iter(fun per->let rec unfold count state=if count=0 then state else match P.chunk_step per state with P.Chunk_more next->unfold(count-1)next|P.Chunk_quote(text,next)->unfold(count-1)(next(P.quoted_with P.runtime.byte_operations text))|_->failwith"nonpositive group unexpectedly finished"in
  match unfold 64(P.Chunk_descend(["line"],[]))with P.Chunk_descend(values,stack)->check "nonpositive input unchanged"["line"]values;check "nonpositive continuation growth"64(List.length stack)|_->assert false)
  [0;-1;min_int];
 let rec unfold count state=if count=0 then state else match P.replacement_step P.runtime.byte_operations "" "x" state with
  P.Replacement_more next->unfold(count-1)next|_->failwith"empty replacement unexpectedly finished"in
 let state=unfold 64{P.replacement_remaining="text";replacement_parts=[]}in
 check "empty replacement input unchanged""text"state.P.replacement_remaining;check "empty replacement work grows"64(List.length state.P.replacement_parts);
 quotes(String.make 1000000 'x');
 Printf.printf"Xargs: %d lexical/grouping/options/result/context/async-scope/cancellation/fault comparisons passed\n"!checks

let () =
 let error = Failure (String.make 256 'x') in
 let gate, wake = Lwt.task () in
 let context = Lwt.new_key () in
 let checks = ref [] in
 let stdin () = checks := Lwt.get context :: !checks; gate in
 let read_file _ = assert false and run _ = assert false in
 let out _ = assert false and err _ = assert false in
 let frozen = Lwt.with_value context (Some 40) (fun () ->
  A.run_with native ~read_file ~stdin ~out ~err ~run []) in
 let checked = Lwt.with_value context (Some 40) (fun () ->
  P.run_with native {read_file;input=stdin;stdout=out;stderr=err;run_cmd=run} []) in
 if not (Lwt.is_sleeping frozen && Lwt.is_sleeping checked) then failwith "xargs stdin did not suspend";
 Lwt.with_value context (Some 99) (fun () -> Lwt.wakeup_exn wake error);
 let seen promise = match Lwt.state promise with Lwt.Fail fault -> fault == error | _ -> false in
 if !checks <> [Some 40;Some 40] || not (seen frozen && seen checked) then
  failwith "frozen xargs stdin rejection identity or context changed";
 print_endline "PASS: frozen xargs stdin preserves the exact rejection and saved scope."
