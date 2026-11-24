module R=Ocaml_tty_policy_reference
module A=Tty_policy_adapter
module P=Tty_policy
let checked=ref 0
let capture f=try `Ok(f())with R.Fault->`Fault|Invalid_argument text->`Invalid text|Failure text->`Failure text|Stack_overflow->`Stack
let same label expected actual=incr checked;if expected<>actual then begin Printf.eprintf "TTY policy mismatch #%d %s\n" !checked label;failwith "TTY policy differs"end
let native:P.intrinsics={length=R.String.length;character=R.String.get;substring=R.String.sub}
let storage={A.storage with A.buffer=R.Buffer.create;blank=(fun rows cols->R.Array.init rows(fun _->R.Array.make cols " "));
 bytes=(fun n->R.Bytes.make n '\000');word=(fun b off value->R.Bytes.set_int32_le b off(Int32.of_int value));byte=R.Bytes.set_uint8;
 row=(fun grid i->R.emit "row"[string_of_int i];Array.get grid i);row_text=(fun row->R.String.concat ""(R.Array.to_list row));
 add_string=R.Buffer.add_string;add_char=R.Buffer.add_char;contents=R.Buffer.contents}
let run_with ?(native=A.native) (ops : (_,_,_,_) A.operations) =
 P.run_with native {
  dimensions=ops.dimensions;make_buffer=ops.buffer;blank=ops.blank;make_bytes=ops.bytes;
  write_word=ops.word;write_byte=ops.byte;grid=ops.grid;grid_length=ops.grid_length;
  row=ops.row;row_text=ops.row_text;append_text=ops.add_string;append_char=ops.add_char;contents=ops.contents
 }
let initial_snapshot rows cols cr cc saved wrap top bot grid alt wsrows wscols input line utf8 need pgrp total generation parser bytes =
 rows,cols,cr,cc,saved,wrap,top,bot,Array.to_list(Array.map Array.to_list grid),alt,wsrows,wscols,
 (Buffer.contents input,Buffer.contents line,Buffer.contents utf8,input==line,input==utf8,line==utf8),need,pgrp,total,generation,parser,Bytes.to_string bytes
let old_snapshot(t:R.t)=let s=t.scr in initial_snapshot s.rows s.cols s.cr s.cc s.saved s.wrap_pending s.top s.bot s.grid(s.alt=None)t.ws_rows t.ws_cols t.input t.line t.utf8 t.utf8_need t.pgrp t.total_out t.in_gen(t.ps=R.Ground)t.termios
let snapshot(t:Tty.t)=let s=t.scr in initial_snapshot s.rows s.cols s.cr s.cc s.saved s.wrap_pending s.top s.bot s.grid(s.alt=None)t.ws_rows t.ws_cols t.input t.line t.utf8 t.utf8_need t.pgrp t.total_out t.in_gen(t.ps=Tty.Ground)t.termios
let creation ?fault rows cols =
 R.reset ?fault();let old=capture(fun()->old_snapshot(R.create ~rows ~cols()))in let trace=List.rev !(R.events)in
 R.reset ?fault();let actual=capture(fun()->match run_with storage(P.create rows cols)with P.Policy_initial initial->snapshot(P.store initial)|_->assert false)in let actual_trace=List.rev !(R.events)in
 if old<>actual||trace<>actual_trace then begin List.iter(fun(label,events)->Printf.eprintf "%s\n"label;List.iter(fun(n,vs)->Printf.eprintf "%s %s\n"n(String.concat ","vs))events)["old",trace;"actual",actual_trace]end;
 same "creation"(old,trace)(actual,actual_trace);R.reset();
 if fault=None then same "public creation"(capture(fun()->old_snapshot(R.create ~rows ~cols())))(capture(fun()->snapshot(Tty.create ~rows ~cols())));
 R.reset();List.length trace
let setup rows cols values =
 R.reset();let r=R.create ~rows:1 ~cols:1()and t=Tty.create ~rows:1 ~cols:1()in
 r.scr.rows<-rows;r.scr.cols<-cols;t.scr.rows<-rows;t.scr.cols<-cols;
 let grid=Array.of_list(List.map Array.of_list values)in r.scr.grid<-Array.map Array.copy grid;t.scr.grid<-Array.map Array.copy grid;r,t
let view ?fault ?(contains=None) ?(mutate=false) rows cols values =
 let run original=let r,t=setup rows cols values in let writes=ref 0 in
  let mutate_grid()=incr writes;if mutate && !writes=1 then begin
   if original then(begin if Array.length r.scr.grid>1 then r.scr.grid.(1)<-[|"live ";"row  "|];r.scr.grid<-[|[|"replacement"|]|]end)
   else(begin if Array.length t.scr.grid>1 then t.scr.grid.(1)<-[|"live ";"row  "|];t.scr.grid<-[|[|"replacement"|]|]end)
  end in
  let ops={storage with A.dimensions=(fun()->t.scr.rows,t.scr.cols);grid=(fun()->t.scr.grid)}in
  R.reset ?fault();R.buffer_after:=mutate_grid;let result=capture(fun()->if original then match contains with None->`Text(R.screen_text r)|Some needle->`Bool(R.screen_contains r needle)
   else match run_with ~native ops(match contains with None->P.screen_text native(fun text->P.Policy_done(P.Policy_text text))|Some needle->P.screen_contains native needle)with P.Policy_text text->`Text text|P.Policy_bool b->`Bool b|_->assert false)in
  result,List.rev !(R.events)in
 let expected=run true in let actual=run false in
 same "screen view/contains"expected actual;R.reset();List.length(snd expected)
let public_view rows cols values needle =
 let r,t=setup rows cols values in R.reset();
 same "public text"(capture(fun()->R.screen_text r))(capture(fun()->Tty.screen_text t));
 same "public contains"(capture(fun()->R.screen_contains r needle))(capture(fun()->Tty.screen_contains t needle));R.reset()
let ()=
 List.iter(fun rows->List.iter(fun cols->let count=creation rows cols in for fault=0 to count do ignore(creation ~fault rows cols)done)[min_int;-2;-1;0;1;2;4;max_int])[min_int;-2;-1;0;1;2;4;max_int];
 ignore(view ~mutate:true 2 3[["first "];["second "]]);
 R.reset();same "production default"(old_snapshot(R.create()))(snapshot(Tty.create()));
 let run_termios original fault=R.reset ?fault();let result=capture(fun()->Bytes.to_string(if original then R.default_termios()else match run_with storage(P.default_termios())with P.Policy_termios bytes->bytes|_->assert false))in result,List.rev !(R.events)in
 R.reset();same "public termios"(Bytes.to_string(R.default_termios()))(Bytes.to_string(Tty.default_termios()));
 let _,events=run_termios true None in for fault=0 to List.length events do same "termios byte order"(run_termios true(Some fault))(run_termios false(Some fault))done;
 List.iter(fun values->List.iter(fun dimensions->let rows,cols=dimensions in
  let count=view rows cols values in for fault=0 to count do ignore(view ~fault rows cols values)done;
  List.iter(fun needle->ignore(view ~contains:(Some needle)rows cols values))["";" ";"\n";"a";"tail";"row\n";"\000\255";"not here"]
 ) [0,0;1,1;2,3;3,5;-1,2;min_int,0])
 [ [];[[]];[["a";" ";" "];["tail  ";"  "]];[["";"   "];["\000\255";"\n"]];[["   "];["   "]]];
 let rng=Random.State.make[|0x545459;0x504f4c|]in
 for _=1 to 3000 do
  let rows=Random.State.int rng 8 and cols=Random.State.int rng 8 in
  let values=List.init rows(fun _->List.init cols(fun _->String.init(Random.State.int rng 8)(fun _->if Random.State.bool rng then ' 'else Char.chr(Random.State.int rng 256))))in
  public_view rows cols values "row";ignore(view rows cols values);ignore(view ~contains:(Some(String.init(Random.State.int rng 8)(fun _->Char.chr(Random.State.int rng 256))))rows cols values)
 done;
 List.iter(fun word->List.iter(fun bit->List.iter(fun offset->
  let r,t=setup 1 1[]in Bytes.set_int32_le r.termios offset word;Bytes.set_int32_le t.termios offset word;
  R.reset();let old=R.flag r offset bit in let trace=List.rev !(R.events)in R.reset();let actual=P.flag(fun off->Int32.to_int(R.Bytes.get_int32_le t.termios off))offset bit in
  same "flag value/reads"(old,trace)(actual,List.rev !(R.events));same "production flag"old(Tty.flag t offset bit)
 )[0;4;8;12])[min_int;-1;0;1;2;4;8;256;max_int])[Int32.min_int;Int32.max_int;-1l;0l;1l;5l;10l];
 List.iter(fun flags->List.iter(fun offset->let r,t=setup 1 1[]in Bytes.set_int32_le r.termios offset flags;Bytes.set_int32_le t.termios offset flags;
  List.iter(fun(old,newfn,public)->R.reset();let old=old r in let trace=List.rev !(R.events)in R.reset();let actual=newfn(fun off->Int32.to_int(R.Bytes.get_int32_le t.termios off))in same "feature reads"(old,trace)(actual,List.rev !(R.events));same "public feature"old(public t))
  [R.icanon,P.icanon,Tty.icanon;R.echo,P.echo,Tty.echo;R.icrnl,P.icrnl,Tty.icrnl;R.onlcr,P.onlcr,Tty.onlcr]
 )[0;4;12])[0l;1l;4l;5l;256l;10l;-1l];
 List.iter(fun text->let r,t=setup 1 1[]in Buffer.add_string r.input text;Buffer.add_string t.input text;same "readable"(R.readable r)(Tty.readable t))["";"a";"\000\255"];
 ignore(view 1 1[[String.make(1024*1024)' ']]);
 Printf.printf "PASS: %d TTY allocation/default-termios/view/search/flag/readiness results and ordered primitive/fault comparisons match original OCaml.\n" !checked

let () =
 let check (create : ?rows:int -> ?cols:int -> unit -> Tty.t) =
  let with_partial = create ~cols:2 in
  let first = with_partial ~rows:3 () and second = with_partial () in
  if first.Tty.scr.grid == second.Tty.scr.grid || first.termios == second.termios then
   failwith "TTY creation shared mutable storage";
  snapshot first, snapshot second
 in
 same "frozen optional creation" (check A.create) (check Tty.create);
 let marker = Failure "TTY buffer callback" in
 let stop _ = raise marker in
 let operations = {storage with A.buffer=stop} in
 let throws run =
  try ignore (run operations (P.create 3 2)); false with error -> error == marker
 in
 if not (throws A.run_with && throws run_with) then
  failwith "TTY allocation changed callback exception identity";
 print_endline "PASS: exact frozen creation defaults, optional stages, mutable storage and callback exception identity."
