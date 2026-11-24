open Lwt.Infix
module R=Ocaml_textutil_reference
module O=Ocaml_textutil_transform_command_reference
module P=Textutil_transform_command
module A=Textutil_transform_command_adapter
let checked=ref 0
let error=function O.Fault->"fault"|Invalid_argument text->"invalid:"^text|Failure text->"failure:"^text|Stack_overflow->"stack"|e->Printexc.to_string e
let phase ?(cancel=false) work=match(try Ok(work())with e->Error(error e))with
 |Error e->"thrown",Error e
 |Ok promise->let initial=match Lwt.state promise with Lwt.Return _->"return"|Lwt.Fail _->"fail"|Lwt.Sleep->"sleep"in
  (if cancel then Lwt.cancel promise);initial,(try Ok(Lwt_main.run promise)with e->Error(error e))
let setup()=
 Vfs.now:=(fun()->0.);Hashtbl.reset(Vfs.entries Vfs.root);ignore(Vfs.mkdir_p "/work");ignore(Vfs.mkdir_p "/work/dir");
 List.iter(fun(path,text)->Vfs.install("/work/"^path)(Vfs.new_file text))
 ["a","a a\na b\nb b\na b\n";"b","a a\nb b\nc c\n";"ordered","a\nb\nc\n";"same","a a\na b\nb b\na b\n";
 "short","a a\nb";"prefix","a a\n";"partial","a a";"empty","";"zero","a\000a\000b\000";"bytes",String.init 256 Char.chr;"output","before"]
let view()=List.map(fun path->path,match Vfs.lookup ~cwd:"/work"path with None->None|Some node->Some(node.Vfs.mode,Lwt_main.run(Vfs.read_string node)))["a";"b";"output";"-"]
let context ?(write_delay=false) ?(mutate=false) ?(callback_failure=0)()=
 let input=ref["stdin one\nstdin one\n";"stdin two\n";""]and writes=ref 0 in
 let write label text=
  let perform()=O.emit label[text];incr writes;
   (if mutate&& !writes=1 then Vfs.write_file "/work/b""mutated\n");
   O.suspend label(fun()->if callback_failure=1 then Lwt.fail O.Fault else if callback_failure=2 then raise O.Fault
    else if callback_failure=3 then Lwt.pause() >>=fun()->Lwt.fail O.Fault else Lwt.return_unit)in
  if write_delay then Lwt.pause() >>=perform else perform()in
 let ctx:Cmd.ctx={cwd="/work";env=[];piped=true;out=write "out";err=write "err";
  stdin=(fun()->O.emit "stdin"[];O.suspend "stdin"(fun()->let text=match !input with []->""|x::rest->input:=rest;x in Lwt.return text));
  run=(fun _ ~stdin:_ ~out:_->assert false)}in ctx,input
let native={P.native with
 P.parse_integer=O.int_of_string_opt;
 split_lines=(fun sep text->O.emit "split_lines"[String.make 1 sep;text];P.native.P.split_lines sep text);
 uniq_key=(fun icase fields chars width text->O.emit "key"[text];P.native.P.uniq_key icase fields chars width text);
 uniq_render=(fun c d all u sep lines->O.emit "uniq"[];P.native.P.uniq_render c d all u sep lines);
 parse_ranges=(fun text->O.emit "ranges"[text];P.native.P.parse_ranges text);
 cut_render=(fun fields suppress complement ranges delimiter output sep text->O.emit "cut"[];P.native.P.cut_render fields suppress complement ranges delimiter output sep text);
 expand_set=(fun text->O.emit "set"[text];P.native.P.expand_set text);
 tr_render=(fun delete squeeze complement truncate first second text->O.emit "tr"[];P.native.P.tr_render delete squeeze complement truncate first second text);
 split_char=O.String.split_on_char;unescape=O.Stubs.unescape;delimiter_bytes=O.delimiter_bytes;
 paste_render=(fun serial delimiters columns->O.emit "paste"[];P.native.P.paste_render serial delimiters columns);
 comm_render=(fun a b c delimiter x y->O.emit "comm"[];P.native.P.comm_render a b c delimiter x y);
 difference=(fun x y->O.emit "difference"[x;y];P.native.P.difference x y);
 native_substring=O.String.sub;
 make_cursor=(fun text->O.emit "cursor"[text];P.native.P.make_cursor text);
 difference_report=O.difference_report;eof_report=O.eof_report;
}
let parse kind args=match kind with
 |"uniq"->Cmd.getopt ~numeric:"f" [ ([ "c"; "count" ], No); ([ "d"; "repeated" ], No); ([ "D"; "all-repeated" ], Opt); ([ "u"; "unique" ], No); ([ "i"; "ignore-case" ], No);
                              ([ "f"; "skip-fields" ], Req); ([ "s"; "skip-chars" ], Req); ([ "w"; "check-chars" ], Req); ([ "z"; "zero-terminated" ], No); ([ "group" ], Opt) ] args
 |"cut"->Cmd.getopt [ ([ "b"; "bytes" ], Req); ([ "c"; "characters" ], Req); ([ "f"; "fields" ], Req); ([ "d"; "delimiter" ], Req); ([ "s"; "only-delimited" ], No);
                 ([ "complement" ], No); ([ "output-delimiter" ], Req); ([ "n" ], No); ([ "z"; "zero-terminated" ], No) ] args
 |"tr"->Cmd.getopt [ ([ "d"; "delete" ], No); ([ "s"; "squeeze-repeats" ], No); ([ "c"; "C"; "complement" ], No); ([ "t"; "truncate-set1" ], No) ] args
 |"paste"->Cmd.getopt [ ([ "d"; "delimiters" ], Req); ([ "s"; "serial" ], No); ([ "z"; "zero-terminated" ], No) ] args
 |"comm"->Cmd.getopt [ ([ "1" ], No); ([ "2" ], No); ([ "3" ], No); ([ "output-delimiter" ], Req); ([ "check-order" ], No); ([ "nocheck-order" ], No); ([ "total" ], No) ] args
 |"cmp"->Cmd.getopt [ ([ "s"; "quiet"; "silent" ], No); ([ "l"; "verbose" ], No); ([ "b"; "print-bytes" ], No); ([ "n"; "bytes" ], Req); ([ "i"; "ignore-initial" ], Req) ] args
 |_ ->assert false
let kind=function "uniq"->P.Uniq|"cut"->P.Cut|"tr"->P.Tr|"paste"->P.Paste|"comm"->P.Comm|"cmp"->P.Cmp|_->assert false
let old=function "uniq"->O.uniq|"cut"->O.cut|"tr"->O.tr|"paste"->O.paste|"comm"->O.comm|"cmp"->O.cmp|_->assert false
let frozen=function "uniq"->R.uniq|"cut"->R.cut|"tr"->R.tr|"paste"->R.paste|"comm"->R.comm|"cmp"->R.cmp|_->assert false
let production=function "uniq"->Textutil.uniq|"cut"->Textutil.cut|"tr"->Textutil.tr|"paste"->Textutil.paste|"comm"->Textutil.comm|"cmp"->Textutil.cmp|_->assert false
let run ?fault ?block ?(cancel=false) ?(delay=false) ?(write_delay=false) ?(mutate=false) ?(callback_failure=0) original name args=
 setup();O.reset ?fault ?block ~delay();let ctx,input=context ~write_delay ~mutate ~callback_failure()in
 let work()=if original then old name ctx args else match parse name args with
 |Error e->Cmd.usage ctx name e(if name="cmp"then 2 else 1)
 |Ok(options,operands)->P.run_with native {read=O.read_path ctx;stdin=ctx.stdin;write=O.write_path ctx;out=ctx.out;error=ctx.err}(kind name)options operands in
 let result=phase ~cancel work in
 let held=Option.map(fun promise->match Lwt.state promise with Lwt.Return()->"return"|Lwt.Fail e->error e|Lwt.Sleep->"sleep")!(O.held)in
 result,List.rev !(O.events),!input,view(),held
let dump((initial,result),events,_,_,_)=Printf.eprintf "%s %s\n"initial(match result with Ok n->string_of_int n|Error e->e);
 List.iter(fun(k,vs)->Printf.eprintf "%s %s\n"k(String.concat ","(List.map(Printf.sprintf "%S")vs)))events
let check ?fault ?block ?cancel ?delay ?write_delay ?mutate ?callback_failure name args=
 let expected=run ?fault ?block ?cancel ?delay ?write_delay ?mutate ?callback_failure true name args
 and actual=run ?fault ?block ?cancel ?delay ?write_delay ?mutate ?callback_failure false name args in
 incr checked;if expected<>actual then begin
  Printf.eprintf "Transform command mismatch #%d %s args=%s fault=%s\n" !checked name(String.concat " "(List.map(Printf.sprintf "%S")args))(match fault with None->"none"|Some n->string_of_int n);
  dump expected;dump actual;failwith "transform command differs"
 end
let public name args=
 let run original=setup();O.reset ~delay:false();let ctx,input=context ~mutate:true()in
  phase(fun()->(if original then frozen name else production name)ctx args),List.rev !(O.events),!input,view()in
 incr checked;if run true<>run false then begin Printf.eprintf "Public transform %s args=%s\n"name(String.concat " "args);failwith "public transform differs"end
let uniq_modes=[[];["-c"];["-d"];["-D"];["-u"];["-i"];["-f1"];["-s1"];["-w1"];["-f1";"-s1";"-w2"];["-z"];["-cDu"];["-2"];["--group"];["-fwrong"];["-s-1"];["-w-1"];["-f";" 1 "];["-s";"\0111\011"];["-w";" 1 "];["--bad"]]
let cut_modes=[[];["-b1"];["-c2-4"];["-f1"];["-f2";"-d "];["-f1";"-d"];["-f2";"-d";""];["-b1";"-f2"];["-f1";"-b0"];["-b0"];["-b2-1"];["-bwrong"];["-b-2"];["-b1-";"--complement"];["-f2";"-s"];["-b1";"-z"];["-f1,3";"--output-delimiter=:" ];["--bad"]]
let cases=[
 "uniq",List.concat_map(fun opts->List.map(fun operands->opts@operands)[[];["a"];["-"];["a";"output"];["a";"missing/file"];["a";"dir"];["a";"-"];["a";"output";"ignored"];["missing"];["dir"];["empty"];["zero"]])uniq_modes;
 "cut",List.concat_map(fun opts->List.map(fun files->opts@files)[[];["a"];["-"];["-";"-"];["a";"missing";"b"];["dir";"a"];["empty";"zero"];["bytes"]])cut_modes;
 "tr",[[];["a"];["a";"b"];["a";"b";"c"];["-s";"a"];["-d";"a"];["-ds";"a";"b"];["-c";"a";"b"];["-t";"a-z";"ab"];["[:lower:]";"[:upper:]"];["\\141";"b"];["\\n";" "];["-s";""];["--bad"]];
 "paste",List.concat_map(fun opts->List.map(fun files->opts@files)[[];["a"];["-";"-"];["a";"b"];["missing";"a"];["dir";"empty"];["zero";"partial"]])
 [ [];["-s"];["-z"];["-d:"];["-d";""];["-d";"\\0"];["-d";"\\t:"];["-d";"a\000b"];["-d";"\\n"];["--bad"]];
 "comm",List.concat_map(fun opts->List.map(fun files->opts@files)[[];["a"];["a";"b"];["-";"-"];["missing";"missing2"];["missing";"a"];["a";"missing"];["dir";"a"];["empty";"ordered"];["a";"b";"extra"]])
 [ [];["-1"];["-2"];["-3"];["-123"];["--output-delimiter=:" ];["--total"];["--check-order"];["--bad"]];
 "cmp",List.concat_map(fun opts->List.map(fun files->opts@files)[[];["a"];["a";"b"];["-";"-"];["missing";"missing2"];["missing";"a"];["a";"missing"];["dir";"a"];["empty";"ordered"];["a";"empty"];["a";"same"];["a";"prefix"];["prefix";"a"];["partial";"prefix"];["a";"b";"extra"]])
 [ [];["-s"];["-l"];["-b"];["-n0"];["-i2"];["-nwrong"];["--bad"]]]
let ()=
 List.iter(fun(name,cases)->List.iter(fun args->check name args;check ~delay:true ~write_delay:true ~mutate:true name args;public name args)cases)cases;
 List.iter(fun(name,args)->List.iter(fun delay->List.iter(fun write_delay->
  let _,events,_,_,_=run ~delay ~write_delay ~mutate:true true name args in
  for fault=0 to List.length events do check ~fault ~delay ~write_delay ~mutate:true name args done;
  List.iter(fun callback_failure->check ~delay ~write_delay ~callback_failure name args)[1;2;3]
 )[false;true])[false;true])[
 "uniq",["-c";"-f1";"-s0";"-w3";"a";"output"];"uniq",["-w-1";"missing"];
 "cut",["-f2";"-d ";"a";"missing";"b"];"cut",["-bwrong";"a"];
 "tr",["a";"b"];"tr",["a"];"paste",["-d";"\\t:";"a";"missing";"b"];
 "comm",["missing";"b"];"comm",["a";"b"];
 "cmp",["a";"b"];"cmp",["prefix";"a"];"cmp",["-s";"prefix";"a"]];
 (* Cancel later phases independently after all preceding operations completed. *)
 List.iter(fun(name,args,block)->check ~block ~cancel:true name args)[
 "uniq",["a";"output"],"write:output";"uniq",["a"],"out";"uniq",["missing"],"err";
 "cut",["-b1";"a";"b"],"read:b";"cut",["-b1";"a";"missing"],"err";
 "tr",["a"],"err";"tr",["a";"b"],"stdin";"tr",["a";"b"],"out";
 "paste",["a";"b"],"read:b";"paste",["a";"b"],"out";
 "comm",["a";"b"],"read:b";"comm",["missing";"b"],"read:b";
 "cmp",["prefix";"a"],"err";"cmp",["a";"b"],"out"];
 let rng=Random.State.make[|0x5452434d;0x534f4d41|]in
 for _=1 to 3000 do let name,args=List.nth cases(Random.State.int rng(List.length cases))in
  let args=List.nth args(Random.State.int rng(List.length args))in
  check ~delay:(Random.State.bool rng) ~write_delay:(Random.State.bool rng) ~mutate:(Random.State.bool rng)name args
 done;
 for code=0 to 255 do let delimiter=String.make 1(Char.chr code)in
  List.iter(fun name->let args=(if name="cut"then["-f2";"-d";delimiter;"bytes"]else["-d";delimiter;"a";"b"])in check name args;public name args)["cut";"paste"]done;
 List.iter(fun word->List.iter(fun name->let args=(if name="uniq"then["-s";word;"empty"]else["-b";word;"a"])in check name args;public name args)["uniq";"cut"])
 [string_of_int min_int;string_of_int max_int;"0x10";"1_0";" 1 ";"bad"];
 check "cut"("-b1"::List.init 20000(fun _->"empty"));
 check "paste"(List.init 20000(fun _->"empty"));
 let flags=List.init 200000(fun _->"-s")in check "tr"(flags@["a"]);public "tr"(flags@["a"]);
 let flags=List.init 200000(fun _->"-c")in check "uniq"(flags@["empty"]);public "uniq"(flags@["empty"]);
 List.iter(fun initial->incr checked;if P.newline_cursor(fun _->10)0 2 initial<>(initial+2)then failwith "newline count wrapping differs")[min_int;max_int;-1;0;1];
 List.iter(fun size->let text=String.make size 'a'in
  incr checked;if P.count_newlines(P.native.P.make_cursor text)<>0 then failwith "large prefix cursor differs";
  let peak=(Gc.quick_stat()).Gc.top_heap_words*(Sys.word_size/8)in
  if peak>16*size then failwith "EOF cursor materialized per-byte nodes"
 )[16*1024*1024;64*1024*1024];
 Printf.printf "PASS: %d uniq/cut/tr/paste/comm/cmp result, promise, trace, fault and cancellation comparisons match frozen OCaml control, including delayed validation, double reads, write-result ignoring and bounded byte scans.\n" !checked
