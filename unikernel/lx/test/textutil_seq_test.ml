open Lwt.Infix
module R=Ocaml_textutil_reference
module O=Ocaml_textutil_seq_reference
module P=Textutil_seq
module A=Textutil_seq_adapter
let checked=ref 0
let same label expected actual=incr checked;if expected<>actual then begin
 Printf.eprintf "Seq mismatch #%d: %s\n" !checked label;failwith "seq differs from original"end
let capture f=try `Result(f())with O.Fault->`Fault|Invalid_argument m->`Invalid m|Failure m->`Failure m|Stack_overflow->`Stack
let observed={A.native with P.parse_number=O.float_of_string_opt;unescape=O.Stubs.unescape;
 render_user=(fun fmt value->O.emit "render"[Int64.to_string(Int64.bits_of_float value)];A.render_user fmt value);
 render_fixed=(fun digits value->O.emit "render"[Int64.to_string(Int64.bits_of_float value)];A.render_fixed digits value)}
let command_capture ?fault ?(async=false) original args =
 O.reset ?fault();
 let write name text=O.emit name[text];if async then Lwt.pause()else Lwt.return_unit in
 let ctx:Cmd.ctx={cwd="/";env=[];piped=true;out=write "out";err=write "err";stdin=(fun()->assert false);run=(fun _ ~stdin:_ ~out:_->assert false)}in
 let run()=if original then O.seq ctx args else match A.run_with observed args with Error e->Cmd.usage ctx "seq" e 1|Ok text->ctx.out text>|=fun()->0 in
 let result=capture(fun()->Lwt_main.run(run()))in result,List.rev !(O.events)
let command ?fault ?async args =
 let expected=command_capture ?fault ?async true args and actual=command_capture ?fault ?async false args in
 incr checked;if expected<>actual then begin
  Printf.eprintf "Seq mismatch #%d: %s fault=%s\n" !checked(String.concat " "args)(match fault with None->"none"|Some x->string_of_int x);
  let dump(result,events)=Printf.eprintf "result=%s\n"(match result with `Result n->string_of_int n|`Fault->"fault"|`Invalid m->"invalid:"^m|`Failure m->"failure:"^m|`Stack->"stack");
    List.iter(fun(k,vs)->Printf.eprintf "%s %s\n"k(String.concat ","(List.map(Printf.sprintf "%S")vs)))events in
  dump expected;dump actual;failwith "seq differs"
 end
let terminal first increment last counter output sep fmt width digits =
 let run original=O.reset();let result=capture(fun()->if original then
   O.terminal ~separator:sep ~format:fmt ~width ~digits first increment last counter output
   else match A.run_from observed(P.Seq_generate({P.separator=sep;user_format=fmt;equal_width=width;numbers=[]},digits,first,increment,last,counter,output))with Ok s->s|Error e->failwith e)in
   result,List.rev !(O.events)in
 same "terminal generator"(run true)(run false)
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
