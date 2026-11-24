(* Generic primitives; native iter/map/with_space retain the loader's scopes. *)
module P=Elf_segments
type ('node,'space) operations={
 round_down:int->int;round_up:int->int;allocate:int->int->int option;
 inode:'node->int;claim:int->(int*int*bool)list->'space P.claim;
 reserve:int->int->bool;with_space:'space option->(unit->unit Lwt.t)->unit Lwt.t;
 pread:'node->int->int->int->int Lwt.t;memset:int->int->int->unit;
 format_range:int->int->string;
}
let map_segments_with ops bad node etype phoff headers=
 let copy=function
 |P.Copy_skip->Lwt.return_unit
 |P.Copy_read(node,offset,address,length,next)->
   let read=ops.pread node offset address length in
   Lwt.map(fun _->match next()with None->()|Some zero->ops.memset zero.P.zero_address zero.zero_value zero.zero_length)read
 in
 let rec run=function
 |P.Segment_fail message->Lwt.fail(bad message)
 |P.Segment_raise message->raise(bad message)
 |P.Segment_round_down(address,next)->run(next(ops.round_down address))
 |P.Segment_round_up(address,next)->run(next(ops.round_up address))
 |P.Segment_allocate(alignment,length,next)->run(next(ops.allocate alignment length))
 |P.Segment_inode(node,next)->run(next(ops.inode node))
 |P.Segment_claim(inode,ranges,next)->run(next(ops.claim inode(List.map(fun((a,n),w)->a,n,w)ranges)))
 |P.Segment_reserve(address,length,next)->run(next(ops.reserve address length))
 |P.Segment_load(space,node,fresh,all,bias,phoff,high,headers,loads,maps)->
   let copied=ops.with_space space(fun()->Lwt_list.iter_s(fun header->copy(P.copy_start node fresh all bias header))loads)in
   Lwt.map(fun()->let result=P.finish headers loads phoff high bias maps in
    result.P.result_bias,result.result_phdr,result.result_maps,result.result_brk)copied
 |action->run(P.step ops.format_range action)
 in run(P.start node etype phoff headers)
