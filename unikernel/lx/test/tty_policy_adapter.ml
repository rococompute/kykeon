(* Primitive terminal allocation/view access and native record storage. *)
module P=Tty_policy
module S=Tty_screen
module T=Soma_owned_817bbcffc1b62e6f7d92e0ef538fbc6b252618b29f13c9fb96bf8fe6d01aba04
let native:P.intrinsics={length=String.length;character=String.get;substring=String.sub}
type ('b,'g,'h,'r) operations={
 dimensions:unit->int*int;buffer:int->'b;blank:int->int->'g;bytes:int->'h;
 word:'h->int->int->unit;byte:'h->int->int->unit;grid:unit->'g;grid_length:'g->int;
 row:'g->int->'r;row_text:'r->string;add_string:'b->string->unit;add_char:'b->char->unit;contents:'b->string;
}
let run_with ?(native=native) ops action=
 let rec loop=function
 |P.Policy_done result->result
 |P.Policy_dimensions next->let rows,cols=ops.dimensions()in loop(next rows cols)
 |P.Policy_buffer(capacity,next)->loop(next(ops.buffer capacity))
 |P.Policy_blank(rows,cols,next)->loop(next(ops.blank rows cols))
 |P.Policy_bytes(count,next)->loop(next(ops.bytes count))
 |P.Policy_word(bytes,offset,value,next)->ops.word bytes offset value;loop next
 |P.Policy_byte(bytes,offset,value,next)->ops.byte bytes offset value;loop next
 |P.Policy_grid next->loop(next(ops.grid()))
 |P.Policy_grid_length(grid,next)->loop(next(ops.grid_length grid))
 |P.Policy_row(grid,index,next)->loop(next(ops.row grid index))
 |P.Policy_row_text(row,next)->loop(next(ops.row_text row))
 |P.Policy_add_string(buffer,text,next)->ops.add_string buffer text;loop next
 |P.Policy_add_char(buffer,c,next)->ops.add_char buffer c;loop next
 |P.Policy_contents(buffer,next)->loop(next(ops.contents buffer))
 |phase->loop(P.step native phase)
 in loop action
let storage={
 dimensions=(fun()->assert false);buffer=Buffer.create;blank=S.blank;bytes=(fun count->Bytes.make count '\000');
 word=(fun bytes offset value->Bytes.set_int32_le bytes offset(Int32.of_int value));byte=Bytes.set_uint8;
 grid=(fun()->assert false);grid_length=Array.length;row=Array.get;row_text=(fun row->String.concat ""(Array.to_list row));
 add_string=Buffer.add_string;add_char=Buffer.add_char;contents=Buffer.contents;
}
let store initial : T.t={
 termios=initial.P.initial_termios;ws_rows=initial.initial_rows;ws_cols=initial.initial_cols;
 input=initial.initial_input;line=initial.initial_line;utf8=initial.initial_utf8;
 scr=({rows=initial.initial_rows;cols=initial.initial_cols;grid=initial.initial_grid;alt=initial.initial_alt;
  cr=initial.initial_cr;cc=initial.initial_cc;saved=initial.initial_saved;wrap_pending=initial.initial_wrap;top=initial.initial_top;bot=initial.initial_bot} : S.screen);
 ps=(match initial.initial_parser_state with P.Initial_ground->Tty_stream.Ground);utf8_need=initial.initial_need;
 on_output=(fun _->());on_change=(fun()->());pgrp=initial.initial_pgrp;total_out=initial.initial_total;in_gen=initial.initial_generation;
}
let create ?(rows=P.default_rows) ?(cols=P.default_cols)()=match run_with storage(P.create rows cols)with P.Policy_initial initial->store initial|_->assert false
let default_termios()=match run_with storage(P.default_termios()) with P.Policy_termios bytes->bytes|_->assert false
let get_word (t:T.t) offset=Int32.to_int(Bytes.get_int32_le t.T.termios offset)
let flag t=P.flag(get_word t)
let icanon t=P.icanon(get_word t)
let echo t=P.echo(get_word t)
let icrnl t=P.icrnl(get_word t)
let onlcr t=P.onlcr(get_word t)
let readable (t:T.t)=P.readable(Buffer.length t.T.input)
let operations (t:T.t)={storage with dimensions=(fun()->t.T.scr.rows,t.scr.cols);grid=(fun()->t.T.scr.grid)}
let screen_text t=match run_with(operations t)(P.screen_text native(fun text->P.Policy_done(P.Policy_text text)))with P.Policy_text text->text|_->assert false
let screen_contains t needle=match run_with(operations t)(P.screen_contains native needle)with P.Policy_bool value->value|_->assert false
