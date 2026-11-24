open Lwt.Infix
module R=Ocaml_textutil_reference
module O=Ocaml_textutil_seq_reference
module P=Textutil_seq
module A=Textutil_seq_adapter
let checked=ref 0
let same label expected actual=incr checked;if expected<>actual then begin
 Printf.eprintf "Seq mismatch #%d: %s\n" !checked label;failwith "seq differs from original"end
let capture f=try `Result(f())with O.Fault->`Fault|Invalid_argument m->`Invalid m|Failure m->`Failure m|Stack_overflow->`Stack
let observed (native : float P.seq_intrinsics) =
 {native with P.parse_number=O.float_of_string_opt;unescape=O.Stubs.unescape;
  render_user=(fun fmt value->O.emit "render"[Int64.to_string(Int64.bits_of_float value)];native.render_user fmt value);
  render_fixed=(fun digits value->O.emit "render"[Int64.to_string(Int64.bits_of_float value)];native.render_fixed digits value)}
let frozen_native=observed A.native
let source_native=P.native_with P.native_render_user
let generated_native=observed source_native
let command_capture ?fault ?(async=false) engine args =
 O.reset ?fault();
 let write name text=O.emit name[text];if async then Lwt.pause()else Lwt.return_unit in
 let ctx:Cmd.ctx={cwd="/";env=[];piped=true;out=write "out";err=write "err";stdin=(fun()->assert false);run=(fun _ ~stdin:_ ~out:_->assert false)}in
 let run()=match engine with
  | `Original -> O.seq ctx args
  | `Frozen -> (match A.run_with frozen_native args with Error e->Cmd.usage ctx "seq" e 1|Ok text->ctx.out text>|=fun()->0)
  | `Generated -> (match P.run_with generated_native args with Error e->Cmd.usage ctx "seq" e 1|Ok text->ctx.out text>|=fun()->0) in
 let result=capture(fun()->Lwt_main.run(run()))in result,List.rev !(O.events)
let command ?fault ?async args =
 let expected=command_capture ?fault ?async `Original args in
 let frozen=command_capture ?fault ?async `Frozen args in
 if expected<>frozen then failwith "frozen seq differs from independent original";
 let actual=command_capture ?fault ?async `Generated args in
 incr checked;if expected<>actual then begin
  Printf.eprintf "Seq mismatch #%d: %s fault=%s\n" !checked(String.concat " "args)(match fault with None->"none"|Some x->string_of_int x);
  let dump(result,events)=Printf.eprintf "result=%s\n"(match result with `Result n->string_of_int n|`Fault->"fault"|`Invalid m->"invalid:"^m|`Failure m->"failure:"^m|`Stack->"stack");
    List.iter(fun(k,vs)->Printf.eprintf "%s %s\n"k(String.concat ","(List.map(Printf.sprintf "%S")vs)))events in
  dump expected;dump actual;failwith "seq differs"
 end
let terminal first increment last counter output sep fmt width digits =
 let run engine=
  O.reset();
  let state=P.Seq_generate({P.separator=sep;user_format=fmt;equal_width=width;numbers=[]},digits,first,increment,last,counter,output)in
  let result=capture(fun()->match engine with
   | `Original -> O.terminal ~separator:sep ~format:fmt ~width ~digits first increment last counter output
   | `Frozen -> (match A.run_from frozen_native state with Ok s->s|Error e->failwith e)
   | `Generated -> (match P.run_from generated_native state with Ok s->s|Error e->failwith e)) in
  result,List.rev !(O.events) in
 let expected=run `Original in
 if expected<>run `Frozen then failwith "frozen seq terminal differs from independent original";
 same "terminal generator" expected (run `Generated)
let public_capture original args =
 let output=Buffer.create 128 and errors=Buffer.create 64 in
 let ctx:Cmd.ctx={cwd="/";env=[];piped=true;out=(fun s->Buffer.add_string output s;Lwt.return_unit);err=(fun s->Buffer.add_string errors s;Lwt.return_unit);stdin=(fun()->assert false);run=(fun _ ~stdin:_ ~out:_->assert false)}in
 let rc=capture(fun()->Lwt_main.run((if original then R.seq else Textutil.seq)ctx args))in rc,Buffer.contents output,Buffer.contents errors
let ()=
 let operands=[[];["0"];["1"];["5"];["-1"];["1";"5"];["-3";"3"];["3";"-3"];["1";"2";"7"];["7";"-2";"1"];
 ["-3.5";"0.25";"-2.5"];["1.0e1";"1.5e1"];["0";"0";"2"];["1";"-0.";"3"];["bad"];["1";"bad"];["1";"2";"3";"4"]]in
 let options=[[];["-s";","];["-s:"];["--separator=\\t"];["-s";"\\0"];["-w"];["--equal-width"];["-f";"%.2f"];
 ["-f";"%g"];["-f";"%s"];["-f";"%f%f"];["-w";"-f";"%+g"];["-s";"\\n";"-w"];["-s"];["-f"];["--"];["--format=%g"]]in
 List.iter(fun nums->List.iter(fun opts->let args=opts@nums in command args;
  same "production command"(public_capture true args)(public_capture false args);
  for fault=0 to 7 do command ~fault ~async:true args done
 )options)operands;
 let strange=["nan";"-nan";"inf";"-inf";"1e300";"1e-300";"0x1p0";"-0.";"bad"]in
 List.iter(fun a->List.iter(fun b->List.iter(fun c->
  for fault=0 to 5 do command ~fault [a;b;c]done
 )strange)strange)strange;
 let edges=[nan;infinity;neg_infinity;0.;-0.;1.;-1.;1e300;1e-300]in
 List.iter(fun first->List.iter(fun inc->List.iter(fun last->List.iter(fun counter->
  List.iter(fun width->terminal first inc last counter ["tail";"earlier"] ":" None width 0)[false;true]
 )[9999999;10000000;10000001;max_int])edges)edges)edges;
 List.iter(fun fmt->List.iter(fun digits->terminal (-1.) 0.25 3000000. 10000000 ["";"long"] ";" fmt true digits)[0;1;3])
  [None;Some "%.2f";Some "%+g";Some "%s"];
 let rng=Random.State.make[|0x534551;0x534f4d41|]in
 let finite=[|"0";"1";"-1";"5";"-5";"0.5";"2.50";"1e1";"bad"|]in
 for _=1 to 5000 do
  let nums=List.init(Random.State.int rng 5)(fun _->finite.(Random.State.int rng(Array.length finite)))in
  let args=(List.nth options(Random.State.int rng(List.length options)))@nums in
  command args
 done;
 for _=1 to 10000 do
  let bits()=let x=Random.State.int64 rng Int64.max_int in if Random.State.bool rng then Int64.logor x Int64.min_int else x in
  let increment=Int64.float_of_bits(bits())in
  let first=if Random.State.bool rng then Int64.float_of_bits(bits())else -. (10000000.*.increment)in
  terminal first increment nan 9999999 [] ":" None (Random.State.bool rng) 0
 done;
 List.iter command [["-f";"v=%g";"-w";"1";"10"];["-f";"%.99999999999999999999999f";"1"];["1e300";"1e300";"1e300"];
  ["inf";"1";"1"];["-inf";"-1";"1"];["nan";"0";"1"];["1."^String.make 65536 '0']];
 command((List.init 50000(fun _->"-w"))@["1";"3"]);
 command["-s";String.make(1024*1024)'x';"1";"3"];
 Printf.printf "PASS: %d seq result/conversion/option/fault comparisons match original OCaml, including native printf fallbacks, equal-width quirks, NaN/inf arithmetic, partial prefixes and the original ten-million terminal bound.\n" !checked

let () =
 let fresh text=Bytes.to_string(Bytes.of_string text) in
 let mutate text offset byte=Bytes.set(Bytes.unsafe_of_string text)offset byte in
 let injected run native =
  let separator=fresh ":" and format=fresh "%g" and first=fresh "1" and last=fresh "2" in
  let events=ref [] in
  let capture label=events:=label::!events in
  let native={native with P.unescape=(fun text->
    if text!=separator then failwith "split seq option copied separator";
    capture "separator"; text);
   parse_number=(fun text->
    if text==first then (capture "first"; mutate last 0 '3')
    else if text==last then capture "last" else failwith "seq copied operand";
    float_of_string_opt text);
   render_user=(fun text value->
    if text!=format then failwith "seq copied the user format";
    capture "format";
    if value=1. then mutate separator 0 '|';
    A.render_user text value)} in
  let result=run native ["-s";separator;"-f";format;first;last] in
  result,List.rev !events in
 let expected=injected A.run_with A.native in
 same "borrowed and live-mutated seq option and operand aliases" expected (injected P.run_with source_native);
 same "live mutation evaluated in order" (Ok "1|2|3\n",["separator";"first";"last";"format";"format";"format"]) expected;
 let scope=Lwt.new_key() in
 let marker=Failure(fresh "seq provider fault") in
 let old ctx args=Textutil_frontend.run {Textutil.frontend_native with sequence=A.run} Textutil_frontend.Seq ctx args in
 let probe command produce_error mode =
  let pending,wake=Lwt.task() in
  let weak_operand=Weak.create 1 and weak_format=Weak.create 1 and weak_args=Weak.create 1 in
  let alive ()=
   Gc.full_major();
   Weak.check weak_operand 0,Weak.check weak_format 0,Weak.check weak_args 0 in
  let events=ref [] in
  let provided=ref None in
  let write error text=
   let lifetimes=alive() in
   if error<>produce_error || Option.exists (fun operand->text==operand) (Weak.get weak_operand 0)
    then failwith "seq selected wrong output or borrowed an operand";
   events:=(error,text,Lwt.get scope,lifetimes)::!events;
   let raw=match mode with
    | 0 -> raise marker
    | 1 -> Lwt.fail marker
    | 2 -> Lwt.return_unit
    | _ -> pending in
   provided:=Some raw;
   raw in
  let ctx:Cmd.ctx={cwd="/";env=[];piped=true;out=write false;err=write true;stdin=(fun()->assert false);run=(fun _ ~stdin:_ ~out:_->assert false)} in
  let enter ()=
   let borrowed=if produce_error then fresh "bad" else fresh "4" in
   let format=fresh "value:%g" in
   let args=["-f";format;borrowed] in
   Weak.set weak_operand 0 (Some borrowed); Weak.set weak_format 0 (Some format); Weak.set weak_args 0 (Some args);
   command ctx args in
  let promise=try Some(Lwt.with_value scope (Some "caller") enter) with exn when exn==marker->None in
  let inspect()=match promise with
   | None->`Throw
   | Some p->match Lwt.state p with
    | Lwt.Sleep->`Pending
    | Lwt.Return code->`Return code
    | Lwt.Fail Lwt.Canceled->`Cancelled
    | Lwt.Fail error when error==marker->`Rejected
    | Lwt.Fail error->raise error in
  let before=inspect() in
  let before_lifetimes=alive() in
  if mode=3 then Lwt.with_value scope (Some "resolver") (fun()->Lwt.wakeup wake())
  else if mode=4 then Lwt.with_value scope (Some "resolver") (fun()->Lwt.wakeup_exn wake marker)
  else if mode=5 then Option.iter Lwt.cancel promise;
  let raw=match Lwt.state pending with Lwt.Sleep->`Pending|Lwt.Return()->`Return|Lwt.Fail Lwt.Canceled->`Cancelled|Lwt.Fail e when e==marker->`Rejected|Lwt.Fail e->raise e in
  let raw_alias=match promise,!provided with
   | Some result,Some provider -> Obj.repr result==Obj.repr provider
   | _ -> false in
  before,inspect(),raw,raw_alias,!events,before_lifetimes,alive() in
 List.iter(fun produce_error->for mode=0 to 5 do
  let original=probe R.seq produce_error mode in
  let expected=probe old produce_error mode in
  let actual=probe Textutil.seq produce_error mode in
  let without_weak (before,after,raw,raw_alias,trace,_,_)=before,after,raw,raw_alias,List.map(fun(error,text,scope,_)->error,text,scope)trace in
  same "actual/frozen seq promise phase, cancellation and Weak options" expected actual;
  same "independent seq phase, context and exact failure" (without_weak original) (without_weak actual)
 done)[false;true];
 let output command args =
  let result=ref None in
  let ctx:Cmd.ctx={cwd="/";env=[];piped=true;out=(fun text->result:=Some text;Lwt.return_unit);err=(fun _->assert false);
   stdin=(fun()->assert false);run=(fun _ ~stdin:_ ~out:_->assert false)} in
  ignore(Lwt_main.run(command ctx args));Option.get !result in
 let aliases command =
  let empty1=output command ["0"] and empty2=output command ["0"] in
  let first=output command ["-f";"%g";"1"] and second=output command ["-f";"%g";"1"] in
  empty1==empty2,first==second,first,second in
 same "fresh nonempty output and canonical empty output" (aliases R.seq) (aliases Textutil.seq);
 Printf.printf "PASS: seq borrowed and mutable operands/format/separator, output identities, throw/reject/cancel and Weak guard (%d total).\n" !checked

let () =
 let values=List.map Int64.float_of_bits
  [0x7ff8835000001111L;0x7ff01240000abcdeL;0xfff9235000011111L;0xfff0235000011111L;0L;Int64.min_int] in
 List.iter(fun first->List.iter(fun increment->List.iter(fun index->
  let evaluate native=Int64.bits_of_float(native.P.sequence_value first index increment)in
  same "seq preserves exact quiet/signaling NaN payload selection"
   (evaluate A.native) (evaluate source_native)
 )[min_int;-1;0;1;10_000_000;max_int])values)values;
 let arithmetic_allocation native =
  let first=Sys.opaque_identity 0.5 and increment=Sys.opaque_identity 1.25 in
  let step=native.P.sequence_value in
  let before=Gc.allocated_bytes() in
  for counter=0 to 10_000 do ignore(Sys.opaque_identity(step first counter increment))done;
  Gc.allocated_bytes()-.before in
 same "native/byte seq arithmetic introduces no intermediate boxing"
  (arithmetic_allocation A.native) (arithmetic_allocation source_native);
 Printf.printf "PASS: exact fused native/byte arithmetic bits and allocation for distinct NaNs and word bounds (%d total).\n" !checked
