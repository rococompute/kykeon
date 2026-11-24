module R=Ocaml_tty_stream_reference
module Frozen=Tty_stream_adapter
module P=Tty_stream
module S=Tty_screen
let _, (_, (_, (_, (_, (native, source_factory))))) = Tty_stream_native.commands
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
 let base=source_factory t in
 {base with P.new_buffer=R.Buffer.create;add_char=R.Buffer.add_char;add_string=R.Buffer.add_string;add_buffer=R.Buffer.add_buffer;
  clear=R.Buffer.clear;truncate=R.Buffer.truncate;contents=R.Buffer.contents;buffer_length=R.Buffer.length;slice=R.Buffer.sub;
  blank=(fun rows cols->R.emit "blank"[string_of_int rows;string_of_int cols];S.blank rows cols);
  termios=(fun offset->Int32.to_int(R.Bytes.get_int32_le t.Tty.termios offset));
  screen=(function
   |P.Screen_linefeed->R.screen "linefeed"[](fun()->S.linefeed_screen t.scr)
   |P.Screen_scroll_down n->R.screen "scroll_down"[string_of_int n](fun()->S.scroll_down t.scr n)
   |P.Screen_glyph text->R.screen "glyph"[text](fun()->S.put_glyph t.scr text)
   |P.Screen_csi(b,c)->R.screen "csi"[Stdlib.Buffer.contents b;String.make 1 c](fun()->S.csi_screen t.scr(fun text->ignore(P.run_with native (operations t)(P.reply text P.Stream_done)))b c)
   |P.Screen_osc b->R.screen "osc"[Stdlib.Buffer.contents b](fun()->S.osc_buffer(fun text->ignore(P.run_with native (operations t)(P.reply text P.Stream_done)))b))}
type command=Feed of char|Write of string|Type of string|Read of int|Reply of string
let old_execute t=function Feed c->R.feed_byte t c;None|Write text->R.write t text;None|Type text->R.type_ t text;None|Read n->Some(R.read t n)|Reply text->R.reply t text;None
let execute t command=P.run_with native (operations t)(match command with Feed c->P.Stream_feed(c,P.Stream_done)|Write text->P.Stream_write(text,P.Stream_done)|Type text->P.type_start native text|Read n->P.read n|Reply text->P.reply text P.Stream_done)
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
let frozen_terminal (t : Tty.t) : Frozen.t =
 let s=t.scr in
 let screen : Frozen.S.screen = {
  rows=s.rows;cols=s.cols;grid=s.grid;alt=s.alt;cr=s.cr;cc=s.cc;
  saved=s.saved;wrap_pending=s.wrap_pending;top=s.top;bot=s.bot;
 } in
 {
 termios=t.termios;ws_rows=t.ws_rows;ws_cols=t.ws_cols;
 input=t.input;line=t.line;scr=screen;ps=Frozen.Ground;utf8=t.utf8;utf8_need=t.utf8_need;
 on_output=t.on_output;on_change=t.on_change;pgrp=t.pgrp;total_out=t.total_out;in_gen=t.in_gen;
}

let gc_roots () =
 Gc.full_major();
 Gc.full_major()

let lifetime_scopes () =
 let typing set_change type_text =
  let key=Lwt.new_key () in
  let ready,wake=Lwt.task() in
  let driver_context=ref None in
  let watched=Lwt.with_value key (Some 51) (fun ()->
    Lwt.map (fun result->driver_context:=Lwt.get key;result) ready) in
  let owner=Weak.create 1 in
  set_change(fun ()->gc_roots();Lwt.wakeup wake (Weak.check owner 0,Lwt.get key));
  let[@inline never] run () =
   let text=Bytes.to_string(Bytes.make 4096 'q') in
   Weak.set owner 0 (Some text);
   type_text text
  in
  Lwt.with_value key (Some 83) run;
  let alive,context=Lwt_main.run watched in
  gc_roots();
  alive,context,!driver_context,Weak.check owner 0
 in
 let parsing set_change wrap install feed =
  let parser=Weak.create 1 and payload=Weak.create 1 and at_reply=ref None in
  set_change(fun ()->gc_roots();at_reply:=Some(Weak.check parser 0,Weak.check payload 0));
  let[@inline never] run () =
   let bytes=buffer "6" in
   let state=wrap bytes in
   Weak.set parser 0 (Some state);
   Weak.set payload 0 (Some bytes);
   install state;
   feed 'n'
  in
  run();
  gc_roots();
  !at_reply,Weak.check parser 0,Weak.check payload 0
 in
 let faults set_change type_text =
  let reason=Failure "on_change exception identity" in
  set_change (fun ()->raise reason);
  if not(try type_text "x";false with e->e==reason) then failwith "TTY wakeup exception identity changed"
 in
 let seed () =
  let terminal=Tty.create ~rows:3 ~cols:6 () in
  Bytes.set_int32_le terminal.Tty.termios 12 0l;
  terminal
 in
 let old=frozen_terminal(seed()) and fresh=seed() in
 let old_ops=Frozen.operations old and new_ops=source_factory fresh in
 List.iter(fun (selected,old_buffer,new_buffer)->
  if old_ops.Frozen.buffer selected!=old_buffer || new_ops.P.buffer selected!=new_buffer then
   failwith "TTY buffer provider changed borrowed storage identity"
 )[P.Input_buffer,old.input,fresh.input;
   P.Line_buffer,old.line,fresh.line;
   P.Utf8_buffer,old.utf8,fresh.utf8];
 let parser_buffer=buffer "6" in
 let parser=P.Csi parser_buffer in
 old_ops.parser parser;
 new_ops.put_parser parser;
 if fresh.ps==parser then failwith "TTY parser setter reused the incoming box";
 let fresh_view=(new_ops.state()).P.ps in
 if fresh_view==fresh.ps then failwith "TTY state snapshot reused the stored parser box";
 let parser_buffer_of=function P.Csi buffer->buffer|_->failwith "expected a CSI parser" in
 if parser_buffer_of (old_ops.state()).P.ps!=parser_buffer ||
    parser_buffer_of fresh_view!=parser_buffer then failwith "TTY parser snapshot copied a borrowed Buffer";
 old.ps<-Frozen.Ground;
 fresh.ps<-Tty.Ground;
 let old_change callback=old.Frozen.on_change<-callback
 and new_change callback=fresh.Tty.on_change<-callback in
 let compare_text name frozen source =
  let old_type=typing old_change frozen and new_type=typing new_change source in
  if old_type<>new_type then begin
   let show side (live,called,watched,after)=
    Printf.eprintf "%s %s Weak input=%b after=%b change_context=%s watcher_context=%s\n"
     side name live after (Option.fold ~none:"none" ~some:string_of_int called)
     (Option.fold ~none:"none" ~some:string_of_int watched) in
   show "frozen" old_type;
   show "source" new_type;
   failwith "TTY consumed text or Lwt readiness context changed"
  end in
 compare_text "type" (Frozen.type_ old) (Tty.type_ fresh);
 compare_text "reply" (Frozen.reply old) (Tty.reply fresh);
 let output set_output write =
  let owner=Weak.create 1 and observed=ref None in
  set_output(fun converted->gc_roots();observed:=Some(Weak.check owner 0,converted));
  let[@inline never] run () =
   let bytes=Bytes.make 65 'q' in
   Bytes.set bytes 64 '\n';
   let text=Bytes.to_string bytes in
   Weak.set owner 0 (Some text);
   write text
  in
  run();gc_roots();
  !observed,Weak.check owner 0 in
 let old_output=output (fun out->old.Frozen.on_output<-out) (Frozen.write old)
 and new_output=output (fun out->fresh.Tty.on_output<-out) (Tty.write fresh) in
 if old_output<>new_output then begin
  let show side (observed,after)=
   Printf.eprintf "%s converted write Weak input=%s after=%b\n"
    side (Option.fold ~none:"unobserved" ~some:(fun (alive,_)->string_of_bool alive) observed) after in
  show "frozen" old_output;
  show "source" new_output;
  failwith "TTY converted write input lifetime or output changed"
 end;
 let old_parser=parsing old_change (fun b->Frozen.Csi b) (fun p->old.Frozen.ps<-p) (Frozen.feed_byte old)
 and new_parser=parsing new_change (fun b->Tty.Csi b) (fun p->fresh.Tty.ps<-p) (Tty.feed_byte fresh) in
 if old_parser<>new_parser then begin
  let show side (at_reply,parser,payload)=
   Printf.eprintf "%s CSI reply Weak at_reply=%s parser_after=%b payload_after=%b\n"
    side (Option.fold ~none:"absent" ~some:(fun (p,b)->Printf.sprintf "%b,%b" p b) at_reply) parser payload in
  show "frozen" old_parser;
  show "source" new_parser;
  failwith "TTY parser wrapper or Buffer lifetime changed"
 end;
 faults old_change (Frozen.type_ old);
 faults new_change (Tty.type_ fresh);
 Printf.printf "PASS: exact frozen TTY typing/reply/write/CSI Weak lifetimes, Buffer/box aliases, wakeup context and exception identity.\n"

let ()=
 lifetime_scopes();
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
