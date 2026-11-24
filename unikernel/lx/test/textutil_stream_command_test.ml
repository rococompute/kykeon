open Lwt.Infix
module R=Ocaml_textutil_reference
module O=Ocaml_textutil_stream_command_reference
module P=Textutil_stream_command
module A=Textutil_stream_command_adapter
module N=Textutil_stream_command_native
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
 ["a","first\n\n\nthird\n";"b","\nlast\t\r\255\n";"empty","";"partial","last partial";
 "zero","a\000\000b\000";"bytes",String.init 256 Char.chr;"newline\nfile","x\n"]
let file_view()=List.map(fun path->path,match Vfs.lookup ~cwd:"/work"path with
 |None->None|Some n->Some(n.Vfs.mode,Lwt_main.run(Vfs.read_string n)))["a";"b";"empty";"-"]
let context ?(write_delay=false) ?(mutate=false) ?(callback_failure=0) ()=
 let input=ref["stdin one\n\n\n";"\nstdin two\n";"third"]and writes=ref 0 in
 let write kind text=
  let perform()=O.emit kind[text];incr writes;
   (if mutate&& !writes=1 then Vfs.write_file "/work/b" "changed after first effect\n");
   if callback_failure=1 then Lwt.fail O.Fault else if callback_failure=2 then raise O.Fault
   else if callback_failure=3 then Lwt.pause() >>=fun()->Lwt.fail O.Fault else Lwt.return_unit in
  if write_delay then Lwt.pause() >>=perform else perform()in
 let ctx:Cmd.ctx={cwd="/work";env=[];piped=true;out=write "out";err=write "err";
 stdin=(fun()->O.emit "stdin"[];let text=match !input with []->""|x::rest->input:=rest;x in Lwt.return text);
 run=(fun _ ~stdin:_ ~out:_->assert false)}in ctx,input
let native=
 let base={A.base with P.decimal=(fun value->O.emit "decimal"[string_of_int value];string_of_int value);
  padded_decimal=(fun width value->O.emit "padded"[string_of_int width;string_of_int value];Printf.sprintf "%*d"width value)}in
 {A.native with P.base;
  apply_cat=(fun options counter blank text->O.emit "cat"[string_of_int counter;string_of_bool blank;text];P.cat_text A.base options counter blank text);
  apply_head=(fun tail bytes start negative count sep text->
   O.emit "head"[string_of_bool tail;string_of_bool bytes;string_of_bool start;string_of_bool negative;string_of_int count;String.make 1 sep;text];
   P.head_tail_text A.base tail bytes start negative count sep text);
  apply_wc=(fun selected text->O.emit "count"[String.concat ""selected;text];P.wc_count A.base selected text);
 }
let cat_spec=[(["n";"number"],Cmd.No);(["b";"number-nonblank"],No);(["s";"squeeze-blank"],No);(["E";"show-ends"],No);
 (["T";"show-tabs"],No);(["v";"show-nonprinting"],No);(["A";"show-all"],No);(["e"],No);(["t"],No);(["u"],No)]
let head_spec=[(["n";"lines"],Cmd.Req);(["c";"bytes"],Req);(["q";"quiet";"silent"],No);(["v";"verbose"],No);
 (["f";"follow"],Opt);(["F"],No);(["s";"sleep-interval"],Req);(["pid"],Req);(["retry"],No);(["z";"zero-terminated"],No)]
let wc_spec=[(["l";"lines"],Cmd.No);(["w";"words"],No);(["c";"bytes"],No);(["m";"chars"],No);(["L";"max-line-length"],No);
 (["files0-from"],Req);(["total"],Req)]
let command implementation kind ctx args=
 let read=O.read_path ctx in
 let inputs={Textutil_sort_command.read;error=ctx.Cmd.err}in
 let frozen={A.inputs;out=ctx.out;error=ctx.err}and source={P.inputs;out=ctx.out;error=ctx.err}in
 let parse command spec args invoke=match Cmd.getopt spec args with
  |Error error->Cmd.usage ctx command error 1|Ok(opts,files)->invoke opts files in
 match implementation,kind with
 |Original,"cat"->O.cat ctx args
 |Original,"head"->O.head_tail ~tail:false ctx args
 |Original,"tail"->O.head_tail ~tail:true ctx args
 |Original,_->O.wc ctx args
 |Frozen,"cat"->parse "cat" cat_spec args(A.run_cat_with native frozen)
 |Source,"cat"->parse "cat" cat_spec args(P.run_cat_with native source)
 |((Frozen|Source) as selected),("head"|"tail")->let tail=kind="tail"in
  let rewrite=if selected=Frozen then A.head_arguments else N.head_arguments in
  (match Cmd.getopt ~numeric:"n" head_spec(rewrite tail args)with Error e->Cmd.usage ctx kind e 1|Ok(opts,files)->
   if selected=Frozen then A.run_head_with native frozen tail opts files
   else P.run_head_with native source tail opts files)
 |Frozen,_->parse "wc" wc_spec args(A.run_wc_with native {read;out=ctx.out;error=ctx.err})
 |Source,_->parse "wc" wc_spec args(P.run_wc_with native {read;wc_out=ctx.out;wc_report=ctx.err})
let run ?fault ?(delay=false) ?(write_delay=false) ?(mutate=false) ?(callback_failure=0) original kind args=
 setup();O.reset ?fault ~delay();let ctx,input=context ~write_delay ~mutate ~callback_failure()in
 evaluate(fun()->command original kind ctx args),List.rev !(O.events),!input,file_view()
let dump((initial,result),events,_,_)=Printf.eprintf "initial=%s result=%s\n"initial(match result with Ok n->string_of_int n|Error e->e);
 List.iter(fun(k,vs)->Printf.eprintf "%s %s\n"k(String.concat ","(List.map(Printf.sprintf "%S")vs)))events
let check ?fault ?delay ?write_delay ?mutate ?callback_failure kind args=
 let expected=run ?fault ?delay ?write_delay ?mutate ?callback_failure Original kind args in
 let frozen=run ?fault ?delay ?write_delay ?mutate ?callback_failure Frozen kind args in
 let actual=run ?fault ?delay ?write_delay ?mutate ?callback_failure Source kind args in
 incr checked;if expected<>actual||frozen<>actual then begin
  Printf.eprintf "Stream command mismatch #%d %s args=%s fault=%s\n" !checked kind(String.concat " "(List.map(Printf.sprintf "%S")args))(match fault with None->"none"|Some n->string_of_int n);
  dump expected;dump frozen;dump actual;failwith "stream command differs"
 end
let public_run original kind args=
 setup();let ctx,input=context ~mutate:true()in O.reset ~delay:false();
 let command=match original,kind with true,"cat"->R.cat|true,"head"->R.head_tail ~tail:false|true,"tail"->R.head_tail ~tail:true|true,_->R.wc
 |false,"cat"->Textutil.cat|false,"head"->Textutil.head_tail ~tail:false|false,"tail"->Textutil.head_tail ~tail:true|false,_->Textutil.wc in
 evaluate(fun()->command ctx args),List.rev !(O.events),!input,file_view()
let public kind args=incr checked;if public_run true kind args<>public_run false kind args then begin Printf.eprintf "public %s %s\n"kind(String.concat " "args);failwith "public command differs"end
let contract label passed =
 incr checked;if not passed then failwith("stream contract: "^label)
let gc()=Gc.full_major();Gc.full_major()
let saved_scopes()=
 let wc source=
  let key=Lwt.new_key() and events=ref[]in
  let emit phase=events:=(phase,Lwt.get key)::!events in
  let pending,wake=Lwt.task()in
  let read path=emit("read:"^path);if path="a"then pending else Lwt.return(Error "bad")in
  let out _=emit"out";Lwt.return_unit and error _=emit"error";Lwt.return_unit in
  let native={N.native with P.apply_wc=(fun selected text->emit"count";P.wc_count N.native.P.base selected text)}in
  let result=Lwt.with_value key(Some 72)(fun()->
   if source then P.run_wc_with native {P.read;wc_out=out;wc_report=error} [] ["a";"z"]
   else A.run_wc_with native {A.read;out;error} [] ["a";"z"])in
  contract"wc reads sequentially before summarizing" (Lwt.is_sleeping result&& !events=["read:a",Some 72]);
  Lwt.with_value key(Some 93)(fun()->Lwt.wakeup wake(Ok "a b\n"));
  List.rev !events,Lwt.state result in
 let frozen=wc false and fresh=wc true in
 contract"wc keeps the saved scope through read, summary, error and final output"
  (frozen=fresh&&fresh=
    (["read:a",Some 72;"read:z",Some 72;"count",Some 72;"error",Some 72;"out",Some 72],Lwt.Return 1))
let wc_fault_identity()=
 let marker=Invalid_argument (Bytes.to_string(Bytes.of_string"read-stage fault"))in
 let observe invoke=
  try match Lwt.state(invoke())with
   |Lwt.Fail error when error==marker->`Rejected
   |_->`Other
  with error when error==marker->`Thrown in
 let run source read=
  let out _=failwith"unexpected output"and error _=failwith"unexpected diagnostic"in
  if source then P.run_wc_with N.native {P.read;wc_out=out;wc_report=error} [] ["a"]
  else A.run_wc_with A.native {A.read;out;error} [] ["a"] in
 let synchronous source=observe(fun()->run source(fun _->raise marker))in
 let delayed source=
  let pending,wake=Lwt.task()in
  let result=run source(fun _->pending)in
  let asleep=Lwt.is_sleeping result in
  Lwt.wakeup_exn wake marker;
  asleep,observe(fun()->result)in
 let first=synchronous false in
 contract"wc map_s keeps synchronous primitive exception identity and phase"
  (first<>`Other&&synchronous true=first);
 contract"wc map_s keeps delayed primitive exception identity"
  (delayed false=(true,`Rejected)&&delayed true=(true,`Rejected))
let cat_buffer_scope()=
 let cat source=
  let key=Lwt.new_key() and phases=ref[] and weak=Weak.create 1 in
  let pending,_=Lwt.task()in
  let read _=let text=Bytes.unsafe_to_string(Bytes.make 513 'a')in
   Weak.set weak 0(Some text);Lwt.return(Ok text)in
  let error _=failwith"unexpected error"in
  let out text=
   phases:=(Weak.get weak 0 |> Option.exists(fun original->original==text),Lwt.get key)::!phases;
   pending in
  let inputs={Textutil_sort_command.read;error}in
  let result=Lwt.with_value key(Some 44)(fun()->
   if source then P.run_cat_with N.native {P.inputs;out;error} [] ["a"]
   else A.run_cat_with A.native {A.inputs;out;error} [] ["a"])in
  gc();let live_pending=Weak.check weak 0 in
  Lwt.cancel result;gc();
  !phases,live_pending,Weak.check weak 0,Lwt.state result in
 let frozen=cat false and fresh=cat true in
 contract"cat preserves borrowed text identity, output scope and cancellation release"
  (frozen=fresh&&fresh=([true,Some 44],false,false,Lwt.Fail Lwt.Canceled))
let files_cases=[[];["a"];["-"];["-";"-"];["a";"missing";"-";"b"];["missing";"missing2";"a"];["dir";"a"];["a";"a"];["empty";"-"];["empty";"empty"];["partial";"b"];["zero"];["bytes"];["newline\nfile"]]
let modes=["cat",[[];["-u"];["-n"];["-b"];["-s"];["-E"];["-T"];["-v"];["-A"];["-e"];["-t"];["-nbAs"];["-bsu"];["--bad"]];
 "head",[[];["-n0"];["-n1"];["-n-2"];["-n+2"];["-c2"];["-c-1"];["-z"];["-q"];["-v"];["-qv"];["-nwrong"];["-n2k"];["-f"];["-F"];["-5"];["-c2";"-n1"];["-c0"];["--bad"]];
 "tail",[[];["+2"];["+0"];["-n";"+2"];["--lines";"+2"];["-c";"+2"];["--bytes";"+2"];["-n0"];["-n-2"];["-c0"];["-c-2"];["-z"];["-v"];["-vq"];["-nwrong"];["-n2k"];["-c2";"-n1"];["--bad"]];
 "wc",[[];["-l"];["-w"];["-c"];["-m"];["-L"];["-Lmcwl"];["--total=never"];["--total=only"];["--files0-from=a"];["--bad"]]]
let ()=
 if Array.length Sys.argv=4 && Sys.argv.(1)="--bench-tail-scan" then begin
  let argument="+"^String.make(int_of_string Sys.argv.(3))'2'in
  let result=if Sys.argv.(2)="old"then
   String.length argument>1 && argument.[0]='+' && String.for_all(function '0'..'9'->true|_->false)(Cmd.drop 1 argument)
   else P.obsolete_tail_argument N.argument_cursor true ""argument in
  Printf.printf "digits=%b bytes=%d\n%!"result(String.length argument);exit 0
 end
let ()=
 saved_scopes();wc_fault_identity();cat_buffer_scope();
 List.iter(fun(kind,options)->List.iter(fun opts->List.iter(fun files->let args=opts@files in
  check kind args;check ~delay:true ~write_delay:true ~mutate:true kind args;public kind args
 )files_cases)options)modes;
 List.iter(fun(kind,args)->List.iter(fun delay->List.iter(fun write_delay->
  let _,events,_,_=run ~delay ~write_delay ~mutate:true Original kind args in
  for fault=0 to List.length events do check ~fault ~delay ~write_delay ~mutate:true kind args done;
  List.iter(fun callback_failure->check ~delay ~write_delay ~mutate:true ~callback_failure kind args)[1;2;3]
 )[false;true])[false;true])[
 "cat",["-nsA";"a";"missing";"-";"b"];"cat",["-u";"a";"b"];
 "head",["-v";"missing";"a";"b"];"tail",["-cq2";"a";"b"];"tail",["-nwrong";"a"];
 "wc",["a";"missing";"b";"-"];"wc",["-c";"missing"];"wc",["missing";"missing2"]];
 let counts=["0";"+0";"-0";"1";"-1";"+1";"2b";"0x10";"+1k";"1M";"1K";"1B";"";" ";" 1 ";string_of_int max_int;string_of_int min_int;
 "4503599627370496k";"4611686018427387903k";"+bad";"--1";"++1"]in
 List.iter(fun kind->List.iter(fun count->List.iter(fun flag->let args=[flag;count;"-v";"a";"missing";"b"]in check kind args;public kind args)["-n";"-c"])counts)["head";"tail"];
 for byte=0 to 255 do
  let arg="+"^String.make 1(Char.chr byte)in check "tail"[arg;"a"];public "tail"[arg;"a"]
 done;
 (* Rewrite must track original predecessor, including after a rewritten +N. *)
 List.iter(fun args->check "tail"args;public "tail"args)[["+1";"+2";"a"];["-n";"+2";"+3";"a"];["--";"+2"];["a";"+2"];["--follow";"+2";"a"]];
 let rng=Random.State.make[|0x5354524d;0x534f4d41|]in
 for _=1 to 4000 do
  let kind,options=List.nth modes(Random.State.int rng(List.length modes))in
  let args=List.nth options(Random.State.int rng(List.length options))@List.nth files_cases(Random.State.int rng(List.length files_cases))in
  check ~delay:(Random.State.bool rng) ~write_delay:(Random.State.bool rng) ~mutate:(Random.State.bool rng)kind args
 done;
 (* Large operands exercise tail collectors and the library entry barriers. *)
 List.iter(fun kind->check kind(List.init 20000(fun _->"empty")))["cat";"head";"tail";"wc"];
 let flags=List.init 200000(fun i->if i land 1=0 then "-u"else "-n")in
 check "cat"(flags@["a";"b"]);public "cat"(flags@["a";"b"]);
 let flags=List.init 200000(fun _->"-u")in check "cat"(flags@["a";"b"]);public "cat"(flags@["a";"b"]);
 let flags=List.init 200000(fun i->if i land 1=0 then "-c"else "-l")in
 check "wc"(flags@["a";"b"]);public "wc"(flags@["a";"b"]);
 let long_count="+"^String.make 200000 '2'in check "tail"[long_count;"a"];public "tail"[long_count;"a"];
 List.iter(fun a->List.iter(fun b->incr checked;if P.add_counts a b<>List.map2(+)a b then failwith "wc sum wrapping differs")
 [[min_int;max_int;0;1;-1];[max_int;min_int;-1;0;1]])[[max_int;max_int;min_int;min_int;0];[min_int;min_int;max_int;max_int;-1]];
 List.iter(fun size->let digits=String.make size '2'in
  List.iter(fun suffix->let argument="+"^digits^suffix in incr checked;
   let expected=String.for_all(function '0'..'9'->true|_->false)(Cmd.drop 1 argument)in
   if P.obsolete_tail_argument N.argument_cursor true ""argument<>expected then failwith "large cursor scan differs";
   (* A character list needs about 24 bytes per input byte. Allow ample
      string/GC headroom while detecting that amplification in the scan. *)
   let peak=(Gc.quick_stat()).Gc.top_heap_words*(Sys.word_size/8)in
   if peak>16*size then failwith "tail cursor materialized input-sized character nodes"
  )["";"x"]
 )[16*1024*1024;64*1024*1024];
 let args=List.init 200000(fun i->if i land 1=0 then "+2"else "-q")in
 incr checked;if N.head_arguments true args<>List.map(fun a->if a="+2"then "-n+2"else a)args then failwith "long rewrite order differs";
 Printf.printf "PASS: %d cat/head/tail/wc result, promise, I/O and primitive-fault comparisons match frozen OCaml, including cross-file state, header order, wc read-all/diagnostic/render phases and large option/input lists.\n" !checked
