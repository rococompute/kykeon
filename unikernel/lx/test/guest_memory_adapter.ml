(* Raw scalar primitive and callbacks only; Source owns traversal/translation. *)
module P=Guest_memory
type operations={strlen:int->int->int}
let run_with native ops action=
 let rec loop=function
 |P.Done result->result
 |P.Apply(callback,physical,offset,count,next)->callback physical offset count;loop(next())
 |P.Raw_strlen(address,maximum,next)->loop(next(ops.strlen address maximum))
 |phase->loop(P.step native phase)
 in loop action
let pieces native ops address length callback=match run_with native ops(P.pieces native address length callback(fun()->P.Done P.Memory_unit))with P.Memory_unit->()|_->assert false
let strlen native ops address maximum=match run_with native ops(P.strlen native address maximum(fun value->P.Done(P.Memory_word value)))with P.Memory_word value->value|_->assert false

type ('b,'c) storage={
 bytes:int->'b;bytes_string:'b->string;string_bytes:string->'b;
 blit:string->'b->int->int->unit;word16:'b->int->unit;
 peek:int->int->string;poke:int->'b->int->int->unit;set:int->int->int->unit;move:int->int->int->unit;
 array_write:int->'c->int->int->unit;array_read:int->'c->int->int->unit;
 get64:int->int;get32:int->int;set64:int->int->unit;set32:int->int->unit;
 console:'b->int->unit;raw_strlen:int->int->int;
}
let run_memory native ops work=
 let core={strlen=ops.raw_strlen}in
 let rec loop=function
 |P.Finish result->result
 |P.Bytes_create(length,next)->loop(next(ops.bytes length))
 |P.Bytes_string(buffer,next)->loop(next(ops.bytes_string buffer))
 |P.String_bytes(text,next)->loop(next(ops.string_bytes text))
 |P.Bytes_blit(text,buffer,offset,count,next)->ops.blit text buffer offset count;loop(next())
 |P.Bytes_word16(buffer,value,next)->ops.word16 buffer value;loop(next())
 |P.Peek_raw(address,count,next)->loop(next(ops.peek address count))
 |P.Poke_raw(address,buffer,offset,count,next)->ops.poke address buffer offset count;loop(next())
 |P.Set_raw(address,value,count,next)->ops.set address value count;loop(next())
 |P.Move_raw(destination,source,count,next)->ops.move destination source count;loop(next())
 |P.Array_write_raw(address,buffer,offset,count,next)->ops.array_write address buffer offset count;loop(next())
 |P.Array_read_raw(address,buffer,offset,count,next)->ops.array_read address buffer offset count;loop(next())
 |P.Get64_raw(address,next)->loop(next(ops.get64 address))
 |P.Get32_raw(address,next)->loop(next(ops.get32 address))
 |P.Set64_raw(address,value,next)->ops.set64 address value;loop(next())
 |P.Set32_raw(address,value,next)->ops.set32 address value;loop(next())
 |P.Console_raw(buffer,count,next)->ops.console buffer count;loop(next())
 |P.Traverse(address,count,operation,next)->
   pieces native core address count(fun physical offset length->match loop(P.do_job operation physical offset length)with P.Unit->()|_->assert false);
   loop(next())
 |P.Length(address,maximum,next)->loop(next(strlen native core address maximum))
 |P.Vector(address,index,before,next)->loop(P.vector_step native address index before next)
 in loop work
let unit native ops work=match run_memory native ops work with P.Unit->()|_->assert false
let word native ops work=match run_memory native ops work with P.Word value->value|_->assert false
let text native ops work=match run_memory native ops work with P.Text value->value|_->assert false
let texts native ops work=match run_memory native ops work with P.Texts values->values|_->assert false
