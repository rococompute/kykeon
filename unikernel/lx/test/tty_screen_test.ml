module R = Ocaml_tty_reference
module A = Tty_screen
module Frozen = Tty_screen_adapter
let native = A.native ()
module P = Tty_screen
let checked = ref 0
let buffer text = let b=Buffer.create(String.length text)in Buffer.add_string b text;b
let capture f = try f();`Ok with R.Fault->`Fault|Invalid_argument msg->`Invalid msg|Failure msg->`Failure msg|Stack_overflow->`Stack
let clone_grid = Array.map Array.copy
let alias_snapshot grid alt =
 let arrays = ref [] in
 let id a = match List.find_opt(fun(_,b)->a==b)!arrays with Some(i,_)->i|None->let i=List.length !arrays in arrays:= !arrays@[i,a];i in
 let rows g = Array.to_list(Array.map(fun row->id row,Array.to_list row)g)in
 rows grid,Option.map(fun g->g==grid,rows g)alt
let snapshot (t:Tty.t) = let s=t.scr in
 (s.rows,s.cols,s.cr,s.cc,s.saved,s.wrap_pending,s.top,s.bot,alias_snapshot s.grid s.alt,t.ws_rows,t.ws_cols,Buffer.contents t.input,t.in_gen)
let reference_snapshot (t:R.t) = let s=t.scr in
 (s.rows,s.cols,s.cr,s.cc,s.saved,s.wrap_pending,s.top,s.bot,alias_snapshot s.grid s.alt,t.ws_rows,t.ws_cols,Buffer.contents t.input,t.in_gen)
let initialize rows cols cr cc top bot wrap saved alt =
 let r=R.create ~rows ~cols()and t=Tty.create ~rows ~cols()in
 let g=Array.init rows(fun row->Array.init cols(fun col->Printf.sprintf "%d:%d"row col))in
 let sg=if alt then Some(clone_grid g)else None in
 r.scr.grid<-clone_grid g;t.scr.grid<-clone_grid g;
 r.scr.alt<-Option.map clone_grid sg;t.scr.alt<-Option.map clone_grid sg;
 r.scr.cr<-cr;t.scr.cr<-cr;r.scr.cc<-cc;t.scr.cc<-cc;r.scr.top<-top;t.scr.top<-top;r.scr.bot<-bot;t.scr.bot<-bot;
 r.scr.wrap_pending<-wrap;t.scr.wrap_pending<-wrap;r.scr.saved<-saved;t.scr.saved<-saved;
 r,t
let traced_operations t =
 let ops=A.operations_for t.Tty.scr
  (fun text->Buffer.add_string t.input text;t.in_gen<-t.in_gen+1;R.emit "change"[Buffer.contents t.input])
  (fun rows cols->t.ws_rows<-rows;t.ws_cols<-cols) in
 {ops with A.op_blank=(fun rows cols->R.Array.init rows(fun _->R.Array.make cols " "));
  op_blank_row=(fun cols->R.Array.make cols " ");op_row=(fun i->R.Array.get t.scr.grid i);
  op_set_row=(fun i row->R.Array.set t.scr.grid i row);op_grid_row=R.Array.get;
  op_cell=R.Array.get;op_set_cell=R.Array.set}
type op = Csi of string*char | Resize of int*int | Scroll of bool*int | Clamp | Linefeed | Glyph of string | Erase of int*int*int | Osc of string
let render_op = function Csi(text,c)->Printf.sprintf "CSI %S %C"text c|Resize(r,c)->Printf.sprintf "resize %d %d"r c|Scroll(up,n)->Printf.sprintf "scroll %b %d"up n|Clamp->"clamp"|Linefeed->"linefeed"|Glyph text->"glyph "^text|Erase(r,a,b)->Printf.sprintf "erase %d %d %d"r a b|Osc text->"osc "^text
let native_action = function
 |Csi(text,c)->P.csi native(P.params {native with P.integer=R.int_of_string_opt}text)c
 |Resize(r,c)->P.resize r c|Scroll(up,n)->P.scroll up n P.Screen_done|Clamp->P.clamp P.Screen_done
 |Linefeed->P.linefeed P.Screen_done|Glyph text->P.glyph text P.Screen_done|Erase(r,a,b)->P.erase r a b P.Screen_done
 |Osc text->(match P.osc text with None->P.Screen_done|Some reply->P.Screen_reply(reply,P.Screen_done))
let reference_action t = function
 |Csi(text,c)->R.csi t(buffer text)c|Resize(r,c)->R.resize t r c|Scroll(up,n)->(if up then R.scroll_up else R.scroll_down)t.scr n
 |Clamp->R.clamp t.scr|Linefeed->R.linefeed t.scr|Glyph text->R.put_glyph t.scr text|Erase(r,a,b)->R.erase_line t.scr r a b|Osc text->R.osc t(buffer text)
let check ?fault setup operations =
 R.reset();let r,t=setup()in
 let rec original=function []->()|op::rest->reference_action r op;original rest in
 let rec actual=function []->()|op::rest->A.run_with(traced_operations t)(native_action op);actual rest in
 r.on_change<-(fun()->R.emit "change"[Buffer.contents r.input]);
 R.reset ?fault();let er=capture(fun()->original operations)in let re=List.rev !(R.events)and rs=reference_snapshot r in
 R.reset ?fault();let ar=capture(fun()->actual operations)in let ae=List.rev !(R.events)and ts=snapshot t in
 incr checked;
 if (er,re,rs)<>(ar,ae,ts)then begin
 Printf.eprintf "TTY mismatch #%d %s fault=%s\n" !checked(String.concat "; "(List.map render_op operations))(match fault with None->"none"|Some i->string_of_int i);
 List.iter(fun(label,result,events,(rows,cols,cr,cc,saved,wrap,top,bot,_,_,_,input,_))->Printf.eprintf "%s result=%s shape=%dx%d cursor=%d,%d saved=%d,%d wrap=%b region=%d,%d input=%S\n" label(match result with `Ok->"ok"|`Fault->"fault"|`Invalid m->"invalid:"^m|`Failure m->"failure:"^m|`Stack->"stack")rows cols cr cc(fst saved)(snd saved)wrap top bot input;List.iter(fun(n,vs)->Printf.eprintf "  %s %s\n"n(String.concat ","vs))events)["old",er,re,rs;"soma",ar,ae,ts];failwith "TTY differs"end;
 R.reset(); List.length re
let same label expected actual=incr checked;if expected<>actual then failwith("TTY "^label)
let pstate = function Tty.Ground->"ground"|Esc->"esc"|Charset->"charset"|Str b->"str:"^string_of_bool b|Csi b->"csi:"^Buffer.contents b|Osc(b,e)->"osc:"^string_of_bool e^":"^Buffer.contents b
let reference_pstate = function R.Ground->"ground"|Esc->"esc"|Charset->"charset"|Str b->"str:"^string_of_bool b|Csi b->"csi:"^Buffer.contents b|Osc(b,e)->"osc:"^string_of_bool e^":"^Buffer.contents b
let public_check chunks =
 R.reset();let r=R.create ~rows:4 ~cols:8()and t=Tty.create ~rows:4 ~cols:8()in
 let ro=ref[]and ao=ref[]and rc=ref 0 and ac=ref 0 in
 r.on_output<-(fun text->ro:=text:: !ro);t.on_output<-(fun text->ao:=text:: !ao);
 r.on_change<-(fun()->incr rc);t.on_change<-(fun()->incr ac);
 let old=capture(fun()->List.iter(R.write r)chunks)in
 let actual=capture(fun()->List.iter(Tty.write t)chunks)in
 same "public write"(old,reference_snapshot r,reference_pstate r.ps,Buffer.contents r.utf8,r.utf8_need,r.total_out,!ro,!rc)
 (actual,snapshot t,pstate t.ps,Buffer.contents t.utf8,t.utf8_need,t.total_out,!ao,!ac)
let () =
 let default()=initialize 4 6 1 2 0 3 false(3,4)false in
 let finals="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz@`~!"in
 let parameters=["";"0";"1";"2";"3";"4";"5";"6";"14";"16";"18";"-1";"-3";string_of_int min_int;string_of_int max_int;"2;4";"0;0";"99;99";"?6";"?1049";"?1047;47;1049";"?1049;1049";"?1$";">";"<";"=";"1:2;3:4";"x;y";" 2 $'\";4"]in
 String.iter(fun final->List.iter(fun text->
  if not(List.mem final ['S';'T';'L';'M'] && List.mem text [string_of_int max_int])then ignore(check default[Csi(text,final)]))parameters)finals;
 List.iter(fun cr->List.iter(fun cc->List.iter(fun top->List.iter(fun bot->
  let setup()=initialize 4 6 cr cc top bot true(min_int,max_int)false in
  String.iter(fun final->List.iter(fun text->ignore(check setup[Csi(text,final)]))["";"1";"2;3";"6";"14";string_of_int min_int;string_of_int max_int])"ABCDEFGHfdrsunt"
 )[min_int;-1;0;3;max_int])[min_int;-1;0;3;max_int])[min_int;-1;0;2;max_int])[min_int;-1;0;2;max_int];
 let rng=Random.State.make[|0x545459;0x534f4d41|]in
 let small()=let rows=Random.State.int rng 5 and cols=1+Random.State.int rng 6 in
  let values=[-3;-1;0;1;2;3;4;6;8]in let pick()=List.nth values(Random.State.int rng(List.length values))in
  let r,t=initialize rows cols(pick())(pick())(pick())(pick())(Random.State.bool rng)(pick(),pick())(Random.State.bool rng)in fun()->
  let copy_r={r with R.scr={r.scr with grid=clone_grid r.scr.grid;alt=Option.map clone_grid r.scr.alt};input=buffer""}in
  let copy_t={t with Tty.scr={t.scr with grid=clone_grid t.scr.grid;alt=Option.map clone_grid t.scr.alt};input=buffer""}in copy_r,copy_t in
 let ops=List.concat_map(fun text->List.init(String.length finals)(fun i->Csi(text,finals.[i])))parameters@
  [Resize(0,0);Resize(2,3);Resize(6,8);Resize(-1,2);Resize(2,-1);Scroll(true,0);Scroll(false,-1);Scroll(true,2);Scroll(false,2);Clamp;Linefeed;Glyph"g";Erase(1,-1,99)]in
 for _=1 to 12000 do let setup=small()in let op=List.nth ops(Random.State.int rng(List.length ops))in
  let op=match op with Csi(text,final) when List.mem final['S';'T';'L';'M'] && text=string_of_int max_int->Csi("2",final)|_->op in
  let events=check setup[op]in if events<80 then for fault=0 to events do ignore(check ~fault setup[op])done done;
 List.iter(fun operations->let count=check default operations in for fault=0 to count do ignore(check ~fault default operations)done)
  [[Csi("?1049",'h');Glyph"x";Csi("?1049",'l')];[Csi("?1047;47;1049",'h');Csi("?47;1049",'l')];[Resize(2,2);Resize(5,7)];[Csi("2;3",'r');Scroll(true,2);Scroll(false,1)];[Csi("6",'n');Csi("14",'t')];[Osc"4;?;?";Osc"10;?";Osc"11;?";Osc"12;?";Osc"4;3;?";Osc"4;anything;?"]];
 for a=0 to 255 do for b=0 to 255 do let text=String.init 2(function 0->Char.chr a|_->Char.chr b)in
  R.reset();let expected=R.params(buffer text)in let trace=List.rev !(R.events)in R.reset();let (priv,ps),inter=P.params {native with P.integer=R.int_of_string_opt}text in let actual=priv,ps,inter in
  same "params bytes"(expected,trace)(actual,List.rev !(R.events));R.reset();
  let old=R.create()in old.on_change<-(fun()->());R.osc old(buffer text);let actual=P.osc text in same "OSC bytes"(Buffer.contents old.input)(Option.value actual ~default:"")
 done done;
 List.iter(fun text->same "long params"(R.params(buffer text))(let (priv,ps),inter=P.params native text in priv,ps,inter))
  [String.make(1024*1024)' ';String.concat ";"(List.init 100000(fun _->"1:2"))];
 List.iter public_check
  [["abc\r\ndef\tghi\b" ];["\027[?1049hhello";"\027[2;3Hxy";"\027[?1049l\027[6n"];["\027]10;?\007\027]4;3;?\027\\"];["\240\159";"\152\128";"x\195";"\169"];["\027[2;4r";"abcdefghijklmnop\n\n\n";"\027[2S\027[T"];["\027[?6n\027[18t\027[14t\027[16t\027[?1$p"]];
 for _=1 to 1500 do
  let chunks=List.init(1+Random.State.int rng 15)(fun _->String.init(Random.State.int rng 100)(fun _->Char.chr(Random.State.int rng 256)))in
  public_check chunks
 done;
 Printf.printf "PASS: %d TTY screen/CSI/OSC/parameter state, array alias, ordered primitive and fault comparisons match original OCaml.\n" !checked

let () =
 let observe frozen =
  let terminal = Tty.create ~rows:3 ~cols:5 () in
  let source = terminal.Tty.scr in
  let old : Frozen.screen = {
   rows=source.rows; cols=source.cols; grid=source.grid; alt=source.alt;
   cr=source.cr; cc=source.cc; top=source.top; bot=source.bot;
   saved=source.saved; wrap_pending=source.wrap_pending;
  } in
  let shifted_row = source.grid.(1) in
  if frozen then Frozen.scroll_up old 1 else A.scroll_up source 1;
  let grid = if frozen then old.grid else source.grid in
  let alias = grid.(0) == shifted_row in
  let notes = ref [] and failure = Failure "borrowed screen reply" in
  let key = Lwt.new_key () in
  let reply text = notes := (text,Lwt.get key) :: !notes; raise failure in
  let caught =
   try
    let input = buffer "6" in
    Lwt.with_value key (Some 89) (fun () ->
      if frozen then Frozen.csi old reply input 'n' else A.csi_screen source reply input 'n');
    false
   with error -> error == failure
  in
  let blank = if frozen then Frozen.blank 1 2 else A.blank 1 2 in
  alias, caught, List.rev !notes, Array.to_list (Array.map Array.to_list grid),
  (blank.(0).(0) == blank.(0).(1)), (blank.(0).(0) == grid.(2).(0))
 in
 let expected = observe true in
 if observe false <> expected then failwith "frozen screen row alias or reply stage changed";
 print_endline "PASS: exact frozen screen scopes preserve shifted row identity, reply stage and exception identity."
