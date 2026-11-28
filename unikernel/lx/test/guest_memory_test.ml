module O=Ocaml_guest_memory_reference
module P=Guest_memory
module A=Guest_memory_adapter
let checked=ref 0
let native:O.space P.intrinsics={P.current=O.current_space;native_lo=(fun sp->sp.O.lo);native_hi=(fun sp->sp.O.hi);
 native_delta=(fun sp->sp.O.delta);native_cow_lo=(fun sp->sp.O.cow_lo);native_cow_hi=(fun sp->sp.O.cow_hi);native_page=(fun sp address->sp.O.page address)}
type implementation=Original|Frozen|Source
let ops={A.strlen=O.raw_strlen}
let pieces implementation address length callback=match implementation with
 |Original->O.pieces address length callback
 |Frozen->A.pieces native ops address length callback
 |Source->P.run_pieces native O.raw_strlen address length callback
let strlen implementation address length=match implementation with
 |Original->O.strlen address length
 |Frozen->A.strlen native ops address length
 |Source->P.run_strlen native O.raw_strlen address length
(* Independent corrected policy. Keep the original oracle unchanged: the one
   intended difference is clipping a positive paged span before its exclusive
   page end can wrap. The frozen runner still exercises the Source decisions. *)
let corrected_pieces address length callback=
 match O.current_space()with
 |None->callback address 0 length
 |Some space->
  let stop=address+length in
  let rec loop position=if position<stop then begin
   let is_paged=position>=O.high_base || (space.O.cow_lo<=position && position<space.O.cow_hi)in
   let ending,count=
    if is_paged && position>=0 then
     let count=min(stop-position)(4096-(position land 4095))in position+count,count
    else let ending=min stop(O.run_end space position)in ending,ending-position in
   callback(O.xl space position)(position-address)count;loop ending
  end in loop address
let corrected_cases=ref 0
let observe f=try Ok(f())with O.Fault->Error"fault"|O.Stop->Error"bounded observation"|error->Error(Printexc.to_string error)
let shape sp=Option.map(fun sp->sp.O.lo,sp.hi,sp.delta,sp.cow_lo,sp.cow_hi)sp
let run ?fault ?(rotate=false) ?(change=false) ?(answer=0) ?(corrected=false) implementation operation fields address length =
 let original=implementation=Original in
 O.events:=[];O.ordinal:=0;O.fault:=fault;O.maximum_events:=100;O.rotating:=rotate;O.raw_answer:=answer;
 let lo,hi,delta,cow_lo,cow_hi=fields in
 let page tag address=O.emit "page"[tag;address];if change then O.active:=None;address+delta+tag*4096 in
 let space:O.space={lo;hi;delta;cow_lo;cow_hi;page=page 0}
 and other:O.space={lo=lo-1;hi=hi+1;delta=delta+1;cow_lo;cow_hi;page=page 1}in
 O.active:=(if operation land 1=0 then None else Some space);O.alternate:=Some other;
 let callback physical offset count=O.emit "callback"[physical;offset;count];
  if change then begin O.active:=Some other;O.emit "nested"[if original then O.tr physical else P.tr native physical]end in
 let result=observe(fun()->match operation/2 with
 |0->`Word(if original then O.xl space address else P.xl native space address)
 |1->`Word(if original then O.tr address else P.tr native address)
 |2->`Word(if original then O.run_end space address else P.run_end native space address)
 |3->(if corrected then corrected_pieces address length callback else pieces implementation address length callback);`Unit
 |_->`Word(strlen implementation address length))in
 result,List.rev !(O.events),shape !(O.active)
let check ?fault ?rotate ?change ?answer operation fields address length=
 let old=run ?fault ?rotate ?change ?answer Original operation fields address length
 and frozen=run ?fault ?rotate ?change ?answer Frozen operation fields address length
 and fresh=run ?fault ?rotate ?change ?answer Source operation fields address length
 and expected=run ?fault ?rotate ?change ?answer ~corrected:true Original operation fields address length in
 if expected<>old then begin
  if operation<>7 || address<0 || address+length<=address || address+length<=max_int-4095
  then failwith "corrected reference changed an unrelated legacy observation";
  incr corrected_cases
 end;
 if expected<>frozen then failwith "frozen runner differs from corrected guest traversal policy";
 incr checked;if expected<>fresh then begin
  Printf.eprintf "Guest mismatch op=%d address=%d length=%d fault=%s\n"operation address length(match fault with None->"none"|Some n->string_of_int n);
  List.iter(fun(label,(_,events,_))->Printf.eprintf "%s\n"label;List.iter(fun(name,args)->Printf.eprintf "%s %s\n"name(String.concat ","(List.map string_of_int args)))events)["corrected",expected;"Source",fresh];
  failwith "guest memory differs"
 end
let long_traversal count=
 O.observing:=false;
 let pages=ref 0 in let space:O.space={lo=0;hi=0;delta=0;cow_lo=0;cow_hi=0;page=(fun address->incr pages;address)}in
 let run implementation=
  O.active:=Some space;O.rotating:=false;O.raw_answer:=0;pages:=0;
  let callbacks=ref 0 and total=ref 0 in
  let callback _ offset length=if offset<> !total then failwith "long piece offset changed";incr callbacks;total:= !total+length in
  let length=count*4096 in
  pieces implementation O.high_base length callback;
  if !callbacks<>count|| !total<>length|| !pages<>count then failwith "long piece count changed";
  pages:=0;let result=strlen implementation O.high_base length in
  if result<>length|| !pages<>count then failwith "long strlen progression changed"in
 run Original;run Frozen;run Source;O.observing:=true;
 Printf.printf "PASS: %d translated pieces and string-length chunks preserve offsets/results with bounded stack.\n%!"count
let ()=if Array.length Sys.argv=3&&Sys.argv.(1)="--long"then begin long_traversal(int_of_string Sys.argv.(2));exit 0 end
let ()=
 let words=[min_int;min_int+1;-8193;-4096;-1;0;1;4095;4096;8191;8192;0x2_0000_0000-1;0x2_0000_0000;max_int-4095;max_int]in
 let spaces=[0,8192,0x10000,0,0;4096,8192,-4096,0,16384;
  min_int,max_int,max_int,4096,8192;max_int,min_int,min_int,max_int,min_int;0,0,0,0,0]in
 List.iter(fun fields->List.iter(fun address->List.iter(fun length->for operation=0 to 9 do
  check operation fields address length
 done)words)words)spaces;
 List.iter(fun fields->List.iter(fun operation->List.iter(fun address->List.iter(fun length->List.iter(fun answer->
  check ~rotate:true ~change:true ~answer operation fields address length;
  for fault=0 to 18 do check ~fault ~rotate:true ~change:true ~answer operation fields address length done
 )[0;1;2;3;4])[min_int;-1;0;1;8193;max_int])[4095;8192;0x2_0000_0000;max_int])[3;7;9])spaces;
 let rng=Random.State.make[|0x47554553;0x4d454d|]in
 let word()=if Random.State.bool rng then List.nth words(Random.State.int rng(List.length words))else Random.State.bits rng-Random.State.bits rng in
 for _=1 to 10000 do
  check ~answer:(Random.State.int rng 5) ~rotate:(Random.State.bool rng) ~change:(Random.State.bool rng)
   (Random.State.int rng 10)(word(),word(),word(),word(),word())(word())(word())
 done;
 if P.high_base<>O.high_base||P.high_top<>O.high_top then failwith "guest high address constants changed";
 assert(!corrected_cases>0);
 Printf.printf "PASS: %d Guest translation/piece/string-length comparisons; %d observed page-wrap corrections; other legacy words, snapshots, callbacks, reentry and fault prefixes preserved.\n%!" !checked !corrected_cases

let frozen_storage={A.bytes=O.Bytes.create;bytes_string=O.Bytes.unsafe_to_string;string_bytes=O.Bytes.unsafe_of_string;
 blit=(fun text buffer offset count->O.Bytes.blit_string text 0 buffer offset count);word16=(fun buffer value->O.Bytes.set_uint16_le buffer 0 value);
 peek=O.raw_peek;poke=O.raw_poke_sub;set=O.raw_memset;move=O.raw_memmove;array_write=O.raw_poke_ba;array_read=O.raw_peek_ba;
 get64=O.raw_get_u64;get32=O.raw_get_u32;set64=O.raw_set_u64;set32=O.raw_set_u32;
 console=(fun buffer count->O.console_write_sub buffer 0 count);raw_strlen=O.raw_strlen}
let storage={P.bytes=frozen_storage.bytes;bytes_string=frozen_storage.bytes_string;string_bytes=frozen_storage.string_bytes;
 blit=frozen_storage.blit;word16=frozen_storage.word16;peek_bytes=frozen_storage.peek;poke_bytes=frozen_storage.poke;
 fill_bytes=frozen_storage.set;move=frozen_storage.move;array_write=frozen_storage.array_write;array_read=frozen_storage.array_read;
 get64=frozen_storage.get64;get32=frozen_storage.get32;set64=frozen_storage.set64;set32=frozen_storage.set32;
 console=frozen_storage.console;raw_strlen=frozen_storage.raw_strlen}
let done_unit()=P.Finish P.Unit
let done_word word=P.Finish(P.Word word)
let done_text text=P.Finish(P.Text text)
let done_texts texts=P.Finish(P.Texts texts)
let wrapper_run ?fault ?(change=false) ?(allocation_change=false) implementation operation address count value mapped=
 let original=implementation=Original in
 O.events:=[];O.ordinal:=0;O.fault:=fault;O.maximum_events:=100;O.rotating:=false;O.raw_answer:=1;
 Hashtbl.reset O.memory;Hashtbl.reset O.words64;Hashtbl.reset O.words32;O.buffers:=[];O.arrays:=[];
 let buffer=Stdlib.Bytes.of_string "abcdefghABCDEFGH0123456789"in ignore(O.buffer_id buffer);
 let array=Cstruct.create 32 in for i=0 to 31 do Cstruct.set_uint8 array i i done;ignore(O.array_id array.Cstruct.buffer);
 let other:O.space={lo=0;hi=16384;delta=8192;cow_lo=0;cow_hi=0;page=(fun a->O.emit "page"[1;a];a+8192)}in
 let space:O.space={lo=0;hi=8192;delta=4096;cow_lo=4096;cow_hi=8192;page=(fun a->O.emit "page"[0;a];
  if change then begin O.active:=Some other;Stdlib.Bytes.set buffer 0 'Z'end;a+4096)}in
 O.active:=(if mapped then Some space else None);O.alternate:=Some other;
 O.after_allocate:=(fun()->if allocation_change then O.active:=None);
 Hashtbl.replace O.words32 address value;Hashtbl.replace O.words32(address+4096)value;
 Hashtbl.replace O.words64 address 4000;Hashtbl.replace O.words64(address+8)4010;Hashtbl.replace O.words64(address+16)0;
 let text=Stdlib.Bytes.unsafe_to_string buffer in
 let result=observe(fun()->if original then match operation with
 |0->P.Text(O.peek address count)|1->O.poke_sub address buffer value count;P.Unit
 |2->O.memset address value count;P.Unit|3->O.memmove address value count;P.Unit
 |4->P.Word(O.get_u64 address)|5->O.set_u64 address value;P.Unit|6->P.Word(O.get_u32 address)
 |7->O.set_u32 address value;P.Unit|8->O.poke_ba address array.buffer value count;P.Unit
 |9->O.peek_ba address array.buffer value count;P.Unit|10->O.poke address text;P.Unit
 |11->O.console_write text;P.Unit|12->P.Text(O.cstring ~max:count address)
 |13->P.Texts(O.cstring_array address)|14->O.set_u16 address value;P.Unit|_->P.Word(O.get_i32 address)
 else if implementation=Source then match operation with
 |0->P.Text(P.public_peek native storage address count)
 |1->P.public_poke_sub native storage address buffer value count;P.Unit
 |2->P.public_memset native storage address value count;P.Unit
 |3->P.public_memmove native storage address value count;P.Unit
 |4->P.Word(P.public_get64 native storage address)
 |5->P.public_set64 native storage address value;P.Unit
 |6->P.Word(P.public_get32 native storage address)
 |7->P.public_set32 native storage address value;P.Unit
 |8->P.public_poke_ba native storage address array.buffer value count;P.Unit
 |9->P.public_peek_ba native storage address array.buffer value count;P.Unit
 |10->P.public_poke native storage String.length address text;P.Unit
 |11->P.public_console native storage String.length text;P.Unit
 |12->P.Text(P.public_cstring native storage count address)
 |13->P.Texts(P.public_cstring_array native storage address)
 |14->P.public_set16 native storage address value;P.Unit
 |_->P.Word(P.public_get_i32 native storage address)
 else let work=match operation with
 |0->P.peek native address count done_text|1->P.poke_sub address buffer value count done_unit
 |2->P.memset address value count done_unit|3->P.memmove native address value count done_unit
 |4->P.get_u64 native address done_word|5->P.set_u64 native address value done_unit|6->P.get_u32 native address done_word
 |7->P.set_u32 native address value done_unit|8->P.poke_ba address array.buffer value count done_unit
 |9->P.peek_ba address array.buffer value count done_unit|10->P.poke String.length address text done_unit
 |11->P.console_write String.length text done_unit|12->P.cstring native count address done_text
 |13->P.cstring_array address done_texts|14->P.set_u16 address value done_unit|_->P.get_i32 native address done_word in
 A.run_memory native frozen_storage work)in
 let table values=List.sort compare(Hashtbl.fold(fun a v before->(a,v)::before)values[])in
 let aliases=match result with Ok(P.Text text)->[List.map(fun buffer->Stdlib.Bytes.unsafe_to_string buffer==text)!(O.buffers)]
 |Ok(P.Texts texts)->List.map(fun text->List.map(fun buffer->Stdlib.Bytes.unsafe_to_string buffer==text)!(O.buffers))texts|_->[]in
 result,List.rev !(O.events),table O.memory,table O.words64,table O.words32,
 List.map Stdlib.Bytes.to_string !(O.buffers),Cstruct.to_string array,shape !(O.active),aliases
let wrapper_check ?fault ?change ?allocation_change operation address count value mapped=
 let old=wrapper_run ?fault ?change ?allocation_change Original operation address count value mapped
 and frozen=wrapper_run ?fault ?change ?allocation_change Frozen operation address count value mapped
 and fresh=wrapper_run ?fault ?change ?allocation_change Source operation address count value mapped in
 if old<>frozen then failwith "frozen guest storage differs from original";
 incr checked;if old<>fresh then begin
  Printf.eprintf "Guest wrapper mismatch op=%d address=%d count=%d value=%d mapped=%b fault=%s\n"operation address count value mapped(match fault with None->"none"|Some n->string_of_int n);
  let dump(label,(_,events,_,_,_,_,_,_,_))=Printf.eprintf "%s\n"label;List.iter(fun(name,args)->Printf.eprintf "%s %s\n"name(String.concat ","(List.map string_of_int args)))events in
  List.iter dump["old",old;"Source",fresh];failwith "wrapper effects/state differ"
 end
let ()=
 let words=[min_int;-1;0;1;4095;4096;8191;0x2_0000_0000;max_int]in
 List.iter(fun mapped->List.iter(fun address->List.iter(fun count->for operation=0 to 15 do
  wrapper_check operation address count 1 mapped
 done)[min_int;-1;0;1;3;8;max_int])words)[false;true];
 for operation=0 to 15 do List.iter(fun mapped->List.iter(fun address->List.iter(fun count->for fault=0 to 25 do
  wrapper_check ~fault ~change:true operation address count 1 mapped
 done)[-1;0;8])[0;4095;4096])[false;true]done;
 List.iter(fun value->List.iter(fun operation->wrapper_check operation 1 3 value false)[5;7;14;15])
 [min_int;-1;0;1;255;65536;0x8000_0000;0xffff_ffff;max_int];
 Printf.printf "PASS: %d total Guest scalar/buffer/C-string/vector policy comparisons preserve primitives, aliases, reentry, bytes and ordered faults.\n%!" !checked

let ()=if Array.length Sys.argv=3&&Sys.argv.(1)="--long-vector"then begin
 let amount=int_of_string Sys.argv.(2)in O.observing:=false;
 let run implementation=
  O.active:=None;O.rotating:=false;O.raw_answer:=4;let reads=ref 0 in
  O.get64_hook:=Some(fun address->if address<>8*(!reads+1)then failwith "vector pointer progression changed";let value=if !reads<amount then 1 else 0 in incr reads;value);
  let values=match implementation with
   |Original->O.cstring_array 8
   |Frozen->A.texts native frozen_storage (P.cstring_array 8 done_texts)
   |Source->P.run_texts native storage (P.cstring_array 8 done_texts) in
  if List.length values<>amount|| !reads<>amount+1||List.exists(fun text->text<>"")values then failwith "long vector result changed"in
 run Original;run Frozen;run Source;O.get64_hook:=None;O.observing:=true;
 Printf.printf "PASS: %d C-string vector pointers/values preserve order and terminate with bounded stack.\n%!"amount;exit 0
end

let ()=
 List.iter(fun(operation,fields,address,count)->
  let _,events,_=run ~rotate:true ~change:true ~answer:0 Original operation fields address count in
  for fault=0 to List.length events do check ~fault ~rotate:true ~change:true ~answer:0 operation fields address count done)
 [7,(0,0,0,0,0),max_int-4095,4094;9,(0,0,0,0,0),max_int-4095,max_int;7,(max_int,min_int,0,max_int,min_int),(-1),max_int];
 List.iter(fun address->wrapper_check ~allocation_change:true 0 address 8 1 true;
  for fault=0 to 20 do wrapper_check ~fault ~allocation_change:true 0 address 8 1 true done)[1;4096;O.high_base];
 Printf.printf "PASS: %d total Guest comparisons include complete bounded nonprogress fault prefixes and live space rereads after allocation.\n%!" !checked

let storage_scope_trace run =
 let weak=Weak.create 1 and trace=ref [] in
 let mark stage =
  Gc.full_major ();
  trace:=(stage,Weak.check weak 0):: !trace in
 let allocate count =
  let buffer=Bytes.make count 'x' in
  Weak.set weak 0 (Some buffer);
  mark "allocate";
  buffer in
 let convert buffer =
  (match Weak.get weak 0 with Some same when same==buffer->()|_->failwith "converted a different buffer");
  mark "convert";
  Bytes.unsafe_to_string buffer in
 let get address =
  mark "next raw read";
  address in
 let work=P.Bytes_create(32,fun buffer->
  P.Bytes_string(buffer,fun _->
   mark "conversion continuation";
   P.Get32_raw(21,done_word))) in
 let result=run allocate convert get work in
 mark "finished";
 result,List.rev !trace

let captured_space_trace run =
 let owner=Weak.create 1 and phases=ref [] in
 let mark stage =
  Gc.full_major ();
  phases:=(stage,Weak.check owner 0):: !phases in
 let key=Lwt.new_key () in
 let active=ref None in
 let access={native with P.current=(fun()-> !active)} in
 let make ()=
  let page value=mark "page";value in
  let space:O.space={lo=0;hi=0;delta=0;cow_lo=0;cow_hi=0;page} in
  Weak.set owner 0 (Some space);
  active:=Some space in
 make ();
 let callback physical offset count =
  active:=None;
  mark "callback";
  if Lwt.get key<>Some 11||physical<>O.high_base+offset||count<>4096 then
   failwith "captured memory space or callback context changed" in
 Lwt.with_value key (Some 11) (fun()->run access O.high_base 8192 callback);
 mark "finished";
 List.rev !phases

let ()=
 let frozen=storage_scope_trace(fun bytes bytes_string get32 work->
  A.run_memory native {frozen_storage with A.bytes;bytes_string;get32} work) in
 let fresh=storage_scope_trace(fun bytes bytes_string get32 work->
  P.run_memory native {storage with P.bytes;bytes_string;get32} work) in
 let frozen_space=captured_space_trace(fun native->A.pieces native ops)
 and fresh_space=captured_space_trace(fun native->P.run_pieces native O.raw_strlen) in
 let report label trace=List.iter(fun(stage,live)->Printf.eprintf "%s %s live=%b\n" label stage live)trace in
 if frozen<>fresh then (report "frozen" (snd frozen);report "Source" (snd fresh);failwith "guest buffer scope changed");
 if frozen_space<>fresh_space then (report "frozen" frozen_space;report "Source" fresh_space;failwith "guest space scope changed");
 let error=Failure(String.make 29 'f') in
 let check fault f=match f () with
  |exception actual when actual==fault->()
  |_->failwith "raw memory exception identity changed" in
 let fault _ _=raise error in
 check error (fun()->A.run_memory native {frozen_storage with A.peek=fault}
  (P.Peek_raw(1,1,fun _->failwith "read continued after raw fault")));
 check error (fun()->P.run_memory native {storage with P.peek_bytes=fault}
  (P.Peek_raw(1,1,fun _->failwith "read continued after raw fault")));
 let check_assert line column f=match f () with
  |exception Assert_failure(path,actual_line,actual_column)
    when Filename.basename path="guest_memory_adapter.ml"&&actual_line=line&&actual_column=column->()
  |_->failwith "guest result assertion location changed" in
 let invalid=P.Finish P.Unit in
 check_assert 49 86 (fun()->A.word native frozen_storage invalid);
 check_assert 49 86 (fun()->P.run_word native storage invalid);
 check_assert 50 86 (fun()->A.text native frozen_storage invalid);
 check_assert 50 86 (fun()->P.run_text native storage invalid);
 check_assert 51 90 (fun()->A.texts native frozen_storage invalid);
 check_assert 51 90 (fun()->P.run_texts native storage invalid);
 let invalid=P.Finish(P.Word 0) in
 check_assert 48 77 (fun()->A.unit native frozen_storage invalid);
 check_assert 48 77 (fun()->P.run_unit native storage invalid);
 Printf.printf "PASS: frozen raw buffer and captured address-space Weak traces, Lwt context and exact faults.\n"
