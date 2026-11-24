(* Buffer/state/callback primitives for the Soma terminal stream policy. *)
module P = Tty_stream
module S = Tty_screen_adapter
type pstate = Ground | Esc | Csi of Buffer.t | Osc of Buffer.t * bool | Str of bool | Charset
type t = {
  termios:Bytes.t;mutable ws_rows:int;mutable ws_cols:int;input:Buffer.t;line:Buffer.t;scr:S.screen;
  mutable ps:pstate;mutable utf8:Buffer.t;mutable utf8_need:int;
  mutable on_output:string->unit;mutable on_change:unit->unit;mutable pgrp:int;
  mutable total_out:int;mutable in_gen:int;
}
let parser = function Ground->P.Ground|Esc->P.Esc|Csi b->P.Csi b|Osc(b,e)->P.Osc(b,e)|Str e->P.Str e|Charset->P.Charset
let native_parser = function P.Ground->Ground|P.Esc->Esc|P.Csi b->Csi b|P.Osc(b,e)->Osc(b,e)|P.Str e->Str e|P.Charset->Charset
let view t : Buffer.t P.view = {ps=parser t.ps;rows=t.scr.rows;cols=t.scr.cols;cr=t.scr.cr;cc=t.scr.cc;top=t.scr.top;bot=t.scr.bot;saved=t.scr.saved;need=t.utf8_need;total=t.total_out;generation=t.in_gen}
let set t field value=match field with
 |P.Cursor_row->t.scr.cr<-value|P.Cursor_col->t.scr.cc<-value|P.Top->t.scr.top<-value|P.Bottom->t.scr.bot<-value
 |P.Utf8_need->t.utf8_need<-value|P.Total_out->t.total_out<-value|P.Input_generation->t.in_gen<-value
let native:P.intrinsics={length=String.length;character=String.get;code=Char.code;contains_newline=(fun text->String.contains text '\n')}
type ('b,'g) operations = {
 state:unit->'b P.view;set:P.scalar->int->unit;parser:'b P.parser_state->unit;wrap:bool->unit;save:(int*int)->unit;
 blank:int->int->'g;grid:'g->unit;screen:'b P.screen_call->unit;buffer:P.selected_buffer->'b;
 new_buffer:int->'b;add_char:'b->char->unit;add_string:'b->string->unit;add_buffer:'b->'b->unit;
 clear:'b->unit;truncate:'b->int->unit;contents:'b->string;length:'b->int;sub:'b->int->int->string;
 termios:int->int;output:string->unit;change:unit->unit;
}
let run_with ops action =
 let rec loop=function
 |P.Stream_done->None|P.Stream_result text->Some text
 |P.Stream_state next->loop(next(ops.state()))
 |P.Stream_set(field,value,next)->ops.set field value;loop next
 |P.Stream_parser(value,next)->ops.parser value;loop next
 |P.Stream_wrap(value,next)->ops.wrap value;loop next
 |P.Stream_save(value,next)->ops.save value;loop next
 |P.Stream_blank(rows,cols,next)->loop(next(ops.blank rows cols))
 |P.Stream_grid(grid,next)->ops.grid grid;loop next
 |P.Stream_screen(call,next)->ops.screen call;loop next
 |P.Stream_buffer(which,next)->loop(next(ops.buffer which))
 |P.Stream_new_buffer(capacity,next)->loop(next(ops.new_buffer capacity))
 |P.Stream_add_char(buffer,c,next)->ops.add_char buffer c;loop next
 |P.Stream_add_string(buffer,text,next)->ops.add_string buffer text;loop next
 |P.Stream_add_buffer(target,source,next)->ops.add_buffer target source;loop next
 |P.Stream_clear(buffer,next)->ops.clear buffer;loop next
 |P.Stream_truncate(buffer,count,next)->ops.truncate buffer count;loop next
 |P.Stream_contents(buffer,next)->loop(next(ops.contents buffer))
 |P.Stream_length(buffer,next)->loop(next(ops.length buffer))
 |P.Stream_sub(buffer,first,count,next)->loop(next(ops.sub buffer first count))
 |P.Stream_termios(offset,next)->loop(next(ops.termios offset))
 |P.Stream_output(text,next)->ops.output text;loop next
 |P.Stream_change next->ops.change();loop next
 |phase->loop(P.step native phase)
 in loop action
let rec operations t = {
 state=(fun()->view t);set=set t;parser=(fun p->t.ps<-native_parser p);wrap=(fun b->t.scr.wrap_pending<-b);save=(fun p->t.scr.saved<-p);
 blank=S.blank;grid=(fun g->t.scr.grid<-g);
 screen=(function P.Screen_linefeed->S.linefeed t.scr|P.Screen_scroll_down n->S.scroll_down t.scr n|P.Screen_glyph text->S.put_glyph t.scr text
  |P.Screen_csi(b,c)->S.csi t.scr(reply t)b c|P.Screen_osc b->S.osc(reply t)b);
 buffer=(function P.Input_buffer->t.input|P.Line_buffer->t.line|P.Utf8_buffer->t.utf8);
 new_buffer=Buffer.create;add_char=Buffer.add_char;add_string=Buffer.add_string;add_buffer=Buffer.add_buffer;
 clear=Buffer.clear;truncate=Buffer.truncate;contents=Buffer.contents;length=Buffer.length;sub=Buffer.sub;
 termios=(fun offset->Int32.to_int(Bytes.get_int32_le t.termios offset));output=(fun text->t.on_output text);change=(fun()->t.on_change());
}
and reply t text=ignore(run_with(operations t)(P.reply text P.Stream_done))
let feed_byte t c=ignore(run_with(operations t)(P.Stream_feed(c,P.Stream_done)))
let write t text=ignore(run_with(operations t)(P.Stream_write(text,P.Stream_done)))
let type_ t text=ignore(run_with(operations t)(P.type_start native text))
let read t count=match run_with(operations t)(P.read count)with Some text->text|None->assert false
