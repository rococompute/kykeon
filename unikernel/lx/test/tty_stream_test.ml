module R=Ocaml_tty_stream_reference
module A=Tty_stream_adapter
module P=Tty_stream
module S=Tty_screen_adapter
let checked=ref 0
let buffer text=let b=Stdlib.Buffer.create(String.length text)in Stdlib.Buffer.add_string b text;b
let capture f=try `Ok(f())with R.Fault->`Fault|Invalid_argument text->`Invalid text|Failure text->`Failure text|Stack_overflow->`Stack
let pstate=function Tty.Ground->"ground",None|Esc->"esc",None|Charset->"charset",None|Str b->"str:"^string_of_bool b,None|Csi b->"csi",Some b|Osc(b,e)->"osc:"^string_of_bool e,Some b
let old_pstate=function R.Ground->"ground",None|Esc->"esc",None|Charset->"charset",None|Str b->"str:"^string_of_bool b,None|Csi b->"csi",Some b|Osc(b,e)->"osc:"^string_of_bool e,Some b
let buffers_snapshot input line utf8 parser=
 let name,parser=parser in let listed=[input;line;utf8]@Option.to_list parser in
 let identities=List.mapi(fun i b->List.mapi(fun j other->i,j,b==other)listed)listed in
 List.map Stdlib.Buffer.contents listed,identities,name
let old_snapshot(t:R.t)=let s=t.scr in
 (s.rows,s.cols,s.cr,s.cc,s.top,s.bot,s.saved,s.wrap_pending,Array.to_list(Array.map Array.to_list s.grid),Option.map(fun alt->alt==s.grid,Array.to_list(Array.map Array.to_list alt))s.alt,
 buffers_snapshot t.input t.line t.utf8(old_pstate t.ps),t.utf8_need,t.in_gen,t.total_out,Bytes.to_string t.termios)
let snapshot(t:Tty.t)=let s=t.scr in
 (s.rows,s.cols,s.cr,s.cc,s.top,s.bot,s.saved,s.wrap_pending,Array.to_list(Array.map Array.to_list s.grid),Option.map(fun alt->alt==s.grid,Array.to_list(Array.map Array.to_list alt))s.alt,
 buffers_snapshot t.input t.line t.utf8(pstate t.ps),t.utf8_need,t.in_gen,t.total_out,Bytes.to_string t.termios)
let rec operations t=
 let base=A.operations t in
 {base with A.new_buffer=R.Buffer.create;add_char=R.Buffer.add_char;add_string=R.Buffer.add_string;add_buffer=R.Buffer.add_buffer;
  clear=R.Buffer.clear;truncate=R.Buffer.truncate;contents=R.Buffer.contents;length=R.Buffer.length;sub=R.Buffer.sub;
  blank=(fun rows cols->R.emit "blank"[string_of_int rows;string_of_int cols];S.blank rows cols);
  termios=(fun offset->Int32.to_int(R.Bytes.get_int32_le t.Tty.termios offset));
  screen=(function
   |P.Screen_linefeed->R.screen "linefeed"[](fun()->S.linefeed t.scr)
   |P.Screen_scroll_down n->R.screen "scroll_down"[string_of_int n](fun()->S.scroll_down t.scr n)
   |P.Screen_glyph text->R.screen "glyph"[text](fun()->S.put_glyph t.scr text)
   |P.Screen_csi(b,c)->R.screen "csi"[Stdlib.Buffer.contents b;String.make 1 c](fun()->S.csi t.scr(fun text->ignore(A.run_with(operations t)(P.reply text P.Stream_done)))b c)
   |P.Screen_osc b->R.screen "osc"[Stdlib.Buffer.contents b](fun()->S.osc(fun text->ignore(A.run_with(operations t)(P.reply text P.Stream_done)))b))}
type command=Feed of char|Write of string|Type of string|Read of int|Reply of string
let old_execute t=function Feed c->R.feed_byte t c;None|Write text->R.write t text;None|Type text->R.type_ t text;None|Read n->Some(R.read t n)|Reply text->R.reply t text;None
let execute t command=A.run_with(operations t)(match command with Feed c->P.Stream_feed(c,P.Stream_done)|Write text->P.Stream_write(text,P.Stream_done)|Type text->P.type_start A.native text|Read n->P.read n|Reply text->P.reply text P.Stream_done)
let setup mode flags need alias =
 R.reset();let r=R.create ~rows:3 ~cols:6()and t=Tty.create ~rows:3 ~cols:6()in
 Bytes.set_int32_le r.termios 0(Int32.of_int(fst flags));Bytes.set_int32_le t.termios 0(Int32.of_int(fst flags));
 Bytes.set_int32_le r.termios 4 5l;Bytes.set_int32_le t.termios 4 5l;
 Bytes.set_int32_le r.termios 12(Int32.of_int(snd flags));Bytes.set_int32_le t.termios 12(Int32.of_int(snd flags));
 Stdlib.Buffer.add_string r.input"input";Stdlib.Buffer.add_string t.input"input";Stdlib.Buffer.add_string r.line"line";Stdlib.Buffer.add_string t.line"line";
 r.utf8<-buffer "old";t.utf8<-buffer "old";r.utf8_need<-need;t.utf8_need<-need;r.in_gen<-max_int;t.in_gen<-max_int;r.total_out<-max_int;t.total_out<-max_int;
 if alias then(r.utf8<-r.line;t.utf8<-t.line);
 let rb=if alias then r.utf8 else buffer"2;3"and tb=if alias then t.utf8 else buffer"2;3"in
 (match mode with 0->r.ps<-R.Ground;t.ps<-Tty.Ground|1->r.ps<-R.Esc;t.ps<-Tty.Esc|2->r.ps<-R.Charset;t.ps<-Tty.Charset
 |3->r.ps<-R.Csi rb;t.ps<-Tty.Csi tb|4->r.ps<-R.Osc(rb,false);t.ps<-Tty.Osc(tb,false)|5->r.ps<-R.Osc(rb,true);t.ps<-Tty.Osc(tb,true)
 |6->r.ps<-R.Str false;t.ps<-Tty.Str false|_->r.ps<-R.Str true;t.ps<-Tty.Str true);r,t
let public_execute t=function Feed c->Tty.feed_byte t c;None|Write text->Tty.write t text;None|Type text->Tty.type_ t text;None|Read n->Some(Tty.read t n)|Reply text->Tty.reply t text;None
let check ?fault ?(reentrant=false) ?(production=false) mode flags need alias commands =
 let run original =let r,t=setup mode flags need alias in
  let outputs=ref 0 and changes=ref 0 and reads=ref[]in
  let execute=if production then public_execute else execute in
  let output text=R.emit "output"[text];incr outputs;
   if reentrant && !outputs=1 then begin
    if original then(begin Bytes.set_int32_le r.termios 12 0l;r.utf8<-r.input;ignore(old_execute r(Read 1));ignore(old_execute r(Write "\027[6n"))end)
    else(begin Bytes.set_int32_le t.termios 12 0l;t.utf8<-t.input;ignore(execute t(Read 1));ignore(execute t(Write "\027[6n"))end)
   end in
  let change()=R.emit "change"[];incr changes;
   if reentrant && !changes=1 then
    if original then(Bytes.set_int32_le r.termios 0 0l;r.ps<-R.Esc;ignore(old_execute r(Write "Z")))
    else(Bytes.set_int32_le t.termios 0 0l;t.ps<-Tty.Esc;ignore(execute t(Write "Z")))in
  r.on_output<-output;t.on_output<-output;r.on_change<-change;t.on_change<-change;
  R.reset ?fault();let result=capture(fun()->List.iter(fun command->let result=if original then old_execute r command else execute t command in reads:=result:: !reads)commands)in
  let state=if original then old_snapshot r else snapshot t in
  let events=List.rev !(R.events)in let events=if production then List.filter(fun(name,_)->name="output"||name="change")events else events in
  result,events,state,!reads,!outputs,!changes in
 let expected=run true in let actual=run false in incr checked;
 if expected<>actual then begin
  let show(label,(result,events,_,reads,outputs,changes))=Printf.eprintf "%s result=%s outputs=%d changes=%d reads=%s\n"label(match result with `Ok()->"ok"|`Fault->"fault"|`Invalid m->"invalid:"^m|`Failure m->"failure:"^m|`Stack->"stack")outputs changes(String.concat ","(List.map(function None->"none"|Some s->Printf.sprintf "%S"s)reads));List.iter(fun(n,vs)->Printf.eprintf "  %s %s\n"n(String.concat ","(List.map(Printf.sprintf "%S")vs)))events in
  Printf.eprintf "TTY stream mismatch #%d mode=%d flags=%d,%d need=%d alias=%b fault=%s\n" !checked mode(fst flags)(snd flags)need alias(match fault with None->"none"|Some i->string_of_int i);show("old",expected);show("soma",actual);failwith "TTY stream differs"
 end;
 let _,events,_,_,_,_=expected in R.reset();List.length events
let ()=
 for mode=0 to 7 do for byte=0 to 255 do List.iter(fun need->List.iter(fun alias->ignore(check mode(256,10)need alias[Feed(Char.chr byte)]))[false;true])[-1;0;1;2;3;min_int;max_int]done done;
 let flags=[0,0;256,2;0,8;256,10;0,2;0,10]in
 let samples=["";"abc";"a\rb\nc\127\b\004";"\240\159\152\128";"\195X\169";"\027[6n";"\027]10;?\007";"\027[?1049hhello\027[?1049l";"\027Pignored\027\\"]in
 List.iter(fun flags->List.iter(fun text->List.iter(fun reentrant->
  List.iter(fun command->let operations=[command;Read 2;Type "\r";Read 99]in
   let count=check ~reentrant 0 flags 2 false operations in
   for fault=0 to count do ignore(check ~fault ~reentrant 0 flags 2 false operations)done
  )[Write text;Type text]
 )[false;true])samples)flags;
 for first=0 to 255 do for second=0 to 255 do let text=String.init 2(function 0->Char.chr first|_->Char.chr second)in
  ignore(check 0(256,10)1 false[Type text;Read 99]);ignore(check 0(256,10)1 false[Write text])
 done done;
 List.iter(fun n->let count=check 0(256,10)0 true[Read n]in for fault=0 to count do ignore(check ~fault 0(256,10)0 true[Read n])done)[min_int;-1;0;1;3;5;6;max_int];
 List.iter(fun flags->List.iter(fun text->List.iter(fun reentrant->ignore(check ~production:true ~reentrant 0 flags 2 false[Type text;Write text;Read 2;Reply "reply";Read 99]))[false;true])samples)flags;
 let rng=Random.State.make[|0x545459;0x535452|]in
 for iteration=1 to 5000 do
  let text=String.init(Random.State.int rng 80)(fun _->Char.chr(Random.State.int rng 256))in
  let flags=List.nth flags(Random.State.int rng(List.length flags))in
  ignore(check ~production:(iteration mod 5 = 0) ~reentrant:(Random.State.bool rng)(Random.State.int rng 8)flags(Random.State.int rng 5)(Random.State.bool rng)[Write text;Type text;Read(Random.State.int rng 20)])
 done;
 ignore(check 0(0,0)0 false[Type(String.make(1024*1024)'x');Read max_int]);
 ignore(check 0(0,0)0 false[Write(String.make 100000 '\000')]);
 Printf.printf "PASS: %d TTY parser/UTF8/slave read/write/type state, Buffer identity, live flags, reentrant callbacks and ordered primitive/fault comparisons match original OCaml.\n" !checked
