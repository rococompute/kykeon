let require label condition=if not condition then failwith label
module A(X:module type of Before)=struct end
module B(X:module type of Current)=struct end
module AB=A(Current)
module BA=B(Before)
let collect()=Gc.full_major();Gc.full_major()
let measure f=collect();let before=Gc.allocated_bytes()in
 for _=1 to 1000 do ignore(Sys.opaque_identity(f()))done;Gc.allocated_bytes()-.before
let same label a b=let old=measure a and current=measure b in
 Printf.printf "%s %.0f/%.0f B\n%!"label old current;require label(old=current)
let ()=
 require "provider and function object aliases"(Current.native==Before.native&&Current.storage==Before.storage&&Current.length_primitive==Before.length_primitive&&Current.write_length==Before.write_length&&Current.space_new==Before.space_new&&Current.cstring==Before.cstring&&Current.poke_cstruct==Before.poke_cstruct&&Current.peek_cstruct==Before.peek_cstruct);
 require "27-slot ABI representative aliases"(Current.ctx_new==Before.ctx_new&&Current.raw_poke_sub==Before.raw_poke_sub&&Current.raw_peek_ba==Before.raw_peek_ba&&Current.get==Before.get&&Current.enter_space==Before.enter_space);
 require "same scope key, layout and exception"(Current.space_key==Before.space_key&&Current.Fault==Before.Fault);
 let bytes=Bytes.of_string "original bytes\000suffix"and text=Bytes.to_string(Bytes.of_string "text")in
 Before.poke_sub 100 bytes 0(Bytes.length bytes);let a=Before.peek 100 8 in
 Current.poke_sub 100 bytes 0(Bytes.length bytes);let b=Current.peek 100 8 in
 require "memory and optional cstring"(a=b&&Current.cstring 100=Before.cstring 100&&Current.cstring ~max:5 100=Before.cstring ~max:5 100);
 require "generic done continuations"((Current.done_unit(): (bytes,int)Guest_memory.work)=(Before.done_unit(): (bytes,int)Guest_memory.work));
 let callback()=text in
 require "generic function continuation"((Current.done_text text: ((unit->string),bytes)Guest_memory.work)=(Before.done_text text: ((unit->string),bytes)Guest_memory.work));
 require "generic scope function identity"(Current.with_space None(fun()->callback)==callback&&Before.with_space None(fun()->callback)==callback);
 let page address=address in
 let space:Current.space={lo=0;hi=65536;delta=0;page;cow_lo=0;cow_hi=0}in
 let option=Some space in
 let exercise scope current=
  let pending,wake=Lwt.task()in
  let promise=scope option(fun()->
   require "same option and pager objects"(current()==option&&(Option.get(current())).page==page);
   let fault=Failure "scope fault"in
   require "nested exact fault and restoration"(try scope None(fun()->raise fault);false with error->error==fault&&current()==option);
   Lwt.map(fun()->current()==option)pending)in
  require "outer scope restored"(current()=None);
  Lwt.wakeup wake();require "resumed original context"(Lwt_main.run promise)
 in
 exercise Before.with_space Before.current_space;exercise Current.with_space Current.current_space;
 same "guest with_space"(fun()->Before.with_space option(fun()->text))(fun()->Current.with_space option(fun()->text));
 same "guest current_space"Before.current_space Current.current_space;
 same "guest peek"(fun()->Before.peek 100 8)(fun()->Current.peek 100 8);
 same "guest poke_sub"(fun()->Before.poke_sub 100 bytes 0 8)(fun()->Current.poke_sub 100 bytes 0 8);
 same "guest memset"(fun()->Before.memset 100 0 8)(fun()->Current.memset 100 0 8);
 same "guest memmove"(fun()->Before.memmove 108 100 8)(fun()->Current.memmove 108 100 8);
 same "guest get64"(fun()->Before.get_u64 100)(fun()->Current.get_u64 100);
 same "guest set64"(fun()->Before.set_u64 100 7)(fun()->Current.set_u64 100 7);
 same "guest poke"(fun()->Before.poke 100 text)(fun()->Current.poke 100 text);
 same "guest cstring"(fun()->Before.cstring ~max:8 100)(fun()->Current.cstring ~max:8 100);
 let weak=Weak.create 1 in
 let phases with_space=
  let[@inline never] enter()=
   let owner=Bytes.make 1048576 'x'in Weak.set weak 0(Some owner);
   let page address=ignore(Sys.opaque_identity owner);address in
   let space:Current.space={lo=0;hi=65536;delta=0;page;cow_lo=0;cow_hi=0}in
   let pending,wake=Lwt.task()in
   let promise=with_space(Some space)(fun()->Lwt.map(fun()->Current.current_space()<>None)pending)in
   promise,wake
  in
  let promise,wake=enter()in collect();let before=Weak.check weak 0 in
  Lwt.wakeup wake();require "deferred scope"(Lwt_main.run promise);collect();let after=Weak.check weak 0 in
  ignore(Sys.opaque_identity promise);before,after
 in
 require "natural pager-owner lifetime phases"(phases Before.with_space=phases Current.with_space);
 print_endline "PASS: complete Guest facade signatures, ABI/provider/function aliases, generic scopes/continuations, faults and resumed context, exact public allocation and natural Weak pager ownership."
