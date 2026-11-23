module M=Kernel_memory
module P=Kernel_process
module R=Ocaml_kernel_space_reference
module B=Production_space_binding
let checked=ref 0
let same label expected actual=incr checked;if expected<>actual then failwith("space state differs: "^label^" #"^string_of_int !checked)
let old_high word={R.resv=[word,4096];pages=71;chunks=[word,8192];cur=word;cur_end=word lxor 4096;
 spare=[81;82];next_va=word lxor 8192;owner=7;cow=(word,word lxor 4096);parent_pages=Some 72}
let high_view h=h.R.resv,h.pages,h.chunks,h.cur,h.cur_end,h.spare,h.next_va,h.owner,h.cow,h.parent_pages
let new_view h=h.M.space_resv,h.space_pages,h.space_chunks,h.space_cur,h.space_cur_end,h.space_spare,
 h.space_next_va,h.space_owner,h.space_cow,h.space_parent_pages
let high_model h={M.space_resv=h.R.resv;space_pages=h.pages;space_chunks=h.chunks;space_cur=h.cur;space_cur_end=h.cur_end;
 space_spare=h.spare;space_next_va=h.next_va;space_owner=h.owner;space_cow=h.cow;space_parent_pages=h.parent_pages}
let check_state word=
 let old=old_high word in let original=high_model old in
 same "fresh" ([],101,[],0,0,[],R.Guest.high_base,word,(0,0),None)
  (new_view(M.space_initial R.Guest.high_base word 101));
 List.iter(fun parent->
  let resv,parent_pages,next_va=match parent with None->[],None,R.Guest.high_base|Some p->p.R.resv,Some p.pages,p.next_va in
  same "cow"(resv,101,[],0,0,[],next_va,word,(word,word lxor 17),parent_pages)
   (new_view(M.space_fork R.Guest.high_base word word(word lxor 17)101(Option.map high_model parent))))
  [None;Some old];
 let old=old_high word in old.resv<-[word,65536];same "resv"(high_view old)(new_view(M.space_with_resv original[word,65536]));
 let old=old_high word in old.chunks<-[word,2097152];same "chunks"(high_view old)(new_view(M.space_with_chunks original[word,2097152]));
 let old=old_high word in old.cur<-word lxor 31;same "cur"(high_view old)(new_view(M.space_with_cur original(word lxor 31)));
 let old=old_high word in old.cur_end<-word lxor 31;same "end"(high_view old)(new_view(M.space_with_cur_end original(word lxor 31)));
 let old=old_high word in old.spare<-[word;13];same "spare"(high_view old)(new_view(M.space_with_spare original[word;13]));
 let old=old_high word in old.next_va<-word lxor 31;same "next"(high_view old)(new_view(M.space_with_next_va original(word lxor 31)));
 let view=M.space_memory_view original in
 same "allocator view"(original.space_spare,original.space_chunks,original.space_cur,original.space_cur_end,
  fst original.space_cow,snd original.space_cow,original.space_resv,Option.is_some original.space_parent_pages)
  (view.M.high_spare,view.high_chunks,view.high_current,view.high_end,view.high_cow_low,view.high_cow_high,view.high_reservations,view.high_parent)
let base_state root high translated=
 let state=P.initial 2 None 11 12 in
 let state=P.with_space state root in
 let state=P.with_hvm state high in
 P.with_gspace state(if translated then Some{R.Guest.lo=3;hi=7;delta=9;page=(fun _->42);cow_lo=19;cow_hi=29}else None)
let normalize high state=
 state.P.proc_space,state.proc_owned_space,Option.map high state.proc_hvm,
 Option.map(fun g->g.R.Guest.lo,g.hi,g.delta,g.cow_lo,g.cow_hi,g.page 13)state.proc_gspace
let capture ?failure root f=
 R.events:=[];R.failure:=failure;R.index:=0;R.handle:=100;R.root_reply:=root;
 let result=try Ok(f())with R.Fault->Error()in result,List.rev !(R.events)
let check_glue ?failure root word present translated current =
 let old()=let high=if present then Some(old_high word)else None in {R.process_state=base_state current high translated}in
 let newer()=let high=if present then Some{B.high_state=high_model(old_high word)}else None in
  {B.process_state=base_state current high translated}in
 let parent_old()={R.process_state=base_state 91(if present then Some(old_high(word lxor 55))else None)true}in
 let parent_new()={B.process_state=base_state 91(if present then Some{B.high_state=high_model(old_high(word lxor 55))}else None)true}in
 let run_old cow=
  let p=old()in let value=capture ?failure root(fun()->if cow then `Cow(R.make_cow_child ~parent:(parent_old())p)
    else let h=R.ensure_hvm p in `Ready(high_view h,Option.get p.process_state.P.proc_hvm==h))in value,normalize high_view p.process_state in
 let run_new cow=
  let p=newer()in let value=capture ?failure root(fun()->if cow then `Cow(B.make_cow_child ~parent:(parent_new())p)
    else let h=B.ensure_hvm p in `Ready(new_view h.B.high_state,Option.get p.process_state.P.proc_hvm==h))in value,normalize(fun h->new_view h.B.high_state)p.process_state in
 same "ensure glue"(run_old false)(run_new false);
 same "cow glue"(run_old true)(run_new true)
let ()=
 let edges=[min_int;min_int+1;-1;0;1;4096;max_int]in
 List.iter check_state edges;
 List.iter(fun root->List.iter(fun word->List.iter(fun present->List.iter(fun translated->List.iter(fun current->
  check_glue root word present translated current;
  List.iter(fun failure->check_glue ~failure root word present translated current)(List.init 5 Fun.id)
 )[0;71;max_int])[false;true])[false;true])edges)edges;
 let table=ref 7 in
 let parent=M.space_initial 0 1 table in let child=M.space_fork 0 2 0 4096(ref 8)(Some parent)in
 same "borrowed table identity"true(Option.get child.M.space_parent_pages==table);
 table:=99;same "borrowed table live value"99 !(Option.get child.M.space_parent_pages);
 let rng=Random.State.make[|0x53504143;0x534f4d41|]in
 let word()=Random.State.bits rng lxor(Random.State.bits rng lsl 30)lxor(Random.State.int rng 8 lsl 60)in
 for _=1 to 10000 do
  let value=word()in check_state value;
  check_glue(word())value(Random.State.bool rng)(Random.State.bool rng)(word())
 done;
 Printf.printf "PASS: %d high-space/COW state and current-production-glue comparisons match original OCaml, including allocation faults, partial process state, table identity and allocator views.\n" !checked
