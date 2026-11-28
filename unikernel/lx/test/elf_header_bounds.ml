(* Test-only client of the unchanged extracted table executor. *)
let checked=ref 0
let require value=incr checked;if not value then failwith "ELF row bounds/order mismatch"
let fault=Failure "ELF read callback"
let run ?(fail_at=None) offset stride count =
 let text=String.make(offset+count*stride)'x' in
 let ordinal=ref 0 and made=ref[] and produced=ref 0 in
 let widths=[|8;8;8;8;4;4|] and positions=[|40;32;16;8;4;0|] in
 let read width input address=
  let row= !ordinal/6 and column= !ordinal mod 6 in
  require(input==text&&width=widths.(column));
  let mathematical=Int64.add(Int64.of_int offset)(Int64.mul(Int64.of_int row)(Int64.of_int stride))in
  require(Int64.of_int address=Int64.add mathematical(Int64.of_int positions.(column)));
  require(address>=0&&address+width<=String.length text);
  if fail_at=Some !ordinal then raise fault;
  incr ordinal;width*1000000+address in
 let unused _=failwith "unrelated ELF operation" in
 let unused2 _ _=failwith "unrelated ELF operation" in
 let unused3 _ _ _=failwith "unrelated ELF operation" in
 let ops : (unit,int array) Prog.operations = {
  head=unused2;length=String.length;slice=unused3;byte=unused2;u16=unused2;
  u32=read 4;u64=read 8;
  header=(fun typ flags file_offset address file_size memory_size ->
   let row= !produced and values=[|typ;flags;file_offset;address;file_size;memory_size|]in
   let start=offset+row*stride in
   require(values=[|4000000+start;4000004+start;8000008+start;
                    8000016+start;8000032+start;8000040+start|]);
   incr produced;made:=values::!made;values) } in
 let meta : Prog.metadata={meta_type=3;meta_entry=17;meta_offset=offset;meta_stride=stride;meta_count=count}in
 let failed=match fail_at with Some index->index<count*6|None->false in
 let result=try Some(Prog.table_program ops meta text())with error->require(error==fault);None in
 require(Option.is_none result=failed);
 match result with
 |None->require(!ordinal=Option.get fail_at)
 |Some(typ,entry,start,n,headers)->
  require(typ=3&&entry=17&&start=offset&&n=count&& !ordinal=count*6);
  List.iter2(fun actual original->require(actual==original))headers(List.rev !made)
let ()=
 let random=Random.State.make[|48;56;20261128|]in
 for _=1 to 1000 do run(Random.State.int random 257)(48+Random.State.int random 33)(Random.State.int random 17)done;
 List.iter(fun at->run ~fail_at:(Some at) 64 56 4)[0;1;5;6;13;23;24];
 run 0 48 10000;
 let meta : Prog.metadata={meta_type=3;meta_entry=17;meta_offset=0;meta_stride=0;meta_count=max_int}in
 let marker=[|19|]in
 let rec finish=function
 |Prog.Table_u32(_,_,next)|Prog.Table_u64(_,_,next)->finish(next 0)
 |Prog.Table_make(_,_,_,_,_,_,next)->finish(next marker)
 |Prog.Table_next(observed,_,index,[value])->require(observed==meta&&index=max_int&&value==marker)
 |_->require false in
 finish(Prog.table_step(Prog.Table_next(meta,String.make 48 'x',max_int-1,[])));
 Printf.printf "PASS: %d actual ELF table checks, all six read spans/order, generic header aliases, faults and signed-maximum index\n%!" !checked
