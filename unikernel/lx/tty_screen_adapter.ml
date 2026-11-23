(* Mutable storage and primitive interpreter for the Soma VT screen policy. *)
module P = Tty_screen

type screen = {
  mutable rows : int; mutable cols : int; mutable grid : string array array;
  mutable alt : string array array option;
  mutable cr : int; mutable cc : int; mutable saved : int * int;
  mutable wrap_pending : bool; mutable top : int; mutable bot : int;
}
let blank rows cols = Array.init rows (fun _ -> Array.make cols " ")
let view s : P.view = {rows=s.rows;cols=s.cols;cr=s.cr;cc=s.cc;top=s.top;bot=s.bot;wrap=s.wrap_pending;saved=s.saved}
let set s field value = match field with
  |P.Rows->s.rows<-value|P.Cols->s.cols<-value|P.Cursor_row->s.cr<-value
  |P.Cursor_col->s.cc<-value|P.Top->s.top<-value|P.Bottom->s.bot<-value
let native : P.intrinsics = {integer=int_of_string_opt;decimal=string_of_int}
type ('grid,'row) operations = {
  state:unit->P.view;set:P.field->int->unit;wrap:bool->unit;save:(int*int)->unit;
  grid:unit->'grid;set_grid:'grid->unit;alt:unit->'grid option;set_alt:'grid option->unit;
  blank:int->int->'grid;blank_row:int->'row;row:int->'row;set_row:int->'row->unit;
  grid_row:'grid->int->'row;cell:'row->int->string;set_cell:'row->int->string->unit;
  reply:string->unit;window:int->int->unit;
}
let run_with ops action =
  let rec loop = function
    |P.Screen_done->()
    |P.Screen_state next->loop(next(ops.state()))
    |P.Screen_set(field,value,next)->ops.set field value;loop next
    |P.Screen_wrap(value,next)->ops.wrap value;loop next
    |P.Screen_save(value,next)->ops.save value;loop next
    |P.Screen_grid next->loop(next(ops.grid()))
    |P.Screen_set_grid(grid,next)->ops.set_grid grid;loop next
    |P.Screen_alt next->loop(next(ops.alt()))
    |P.Screen_set_alt(grid,next)->ops.set_alt grid;loop next
    |P.Screen_blank(rows,cols,next)->loop(next(ops.blank rows cols))
    |P.Screen_blank_row(cols,next)->loop(next(ops.blank_row cols))
    |P.Screen_row(index,next)->loop(next(ops.row index))
    |P.Screen_set_row(index,row,next)->ops.set_row index row;loop next
    |P.Screen_grid_row(grid,index,next)->loop(next(ops.grid_row grid index))
    |P.Screen_cell(row,index,next)->loop(next(ops.cell row index))
    |P.Screen_set_cell(row,index,text,next)->ops.set_cell row index text;loop next
    |P.Screen_reply(text,next)->ops.reply text;loop next
    |P.Screen_window(rows,cols,next)->ops.window rows cols;loop next
    |phase->loop(P.step phase)
  in loop action
let operations ?(reply=fun _->()) ?(window=fun _ _->()) s = {
  state=(fun()->view s);set=set s;wrap=(fun b->s.wrap_pending<-b);save=(fun p->s.saved<-p);
  grid=(fun()->s.grid);set_grid=(fun g->s.grid<-g);alt=(fun()->s.alt);set_alt=(fun g->s.alt<-g);
  blank;blank_row=(fun cols->Array.make cols " ");row=(fun i->s.grid.(i));set_row=(fun i row->s.grid.(i)<-row);
  grid_row=(fun grid i->grid.(i));cell=(fun row i->row.(i));set_cell=(fun row i text->row.(i)<-text);
  reply;window;
}
let scroll_up s n = run_with(operations s)(P.scroll true n P.Screen_done)
let scroll_down s n = run_with(operations s)(P.scroll false n P.Screen_done)
let clamp s = run_with(operations s)(P.clamp P.Screen_done)
let linefeed s = run_with(operations s)(P.linefeed P.Screen_done)
let put_glyph s text = run_with(operations s)(P.glyph text P.Screen_done)
let erase_line s row first last = run_with(operations s)(P.erase row first last P.Screen_done)
let resize s rows cols window = run_with(operations ~window s)(P.resize rows cols)
let params b = let (priv, ps), inter = P.params native(Buffer.contents b) in priv, ps, inter
let csi s reply b final = run_with(operations ~reply s)(P.csi native(P.params native(Buffer.contents b))final)
let osc reply b = match P.osc(Buffer.contents b)with None->()|Some text->reply text
