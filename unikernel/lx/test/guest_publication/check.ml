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
let check_typed_providers()=
 let page address=address+8192 in
 let space:Current.space={lo=11;hi=37;delta=5;page;cow_lo=17;cow_hi=29}in
 let borrowed=Some space in
 let read()=borrowed in
 let low value=value.Current.lo and high value=value.Current.hi in
 let delta value=value.Current.delta and pager value address=value.Current.page address in
 let cow_low value=value.Current.cow_lo and cow_high value=value.Current.cow_hi in
 let native=Guest_public_runtime.make_address read low high delta pager cow_low cow_high in
 require "Source record preserves original functions"
  (native.Guest_memory.current==read&&native.native_lo==low&&native.native_hi==high&&
   native.native_delta==delta&&native.native_page==pager&&native.native_cow_lo==cow_low&&native.native_cow_hi==cow_high);
 require "Source record borrows the original option"(native.current()==borrowed);
 Current.with_space borrowed(fun()->
  let native=Current.native in
  require "actual configured fields and scope"
   (native.Guest_memory.current()==borrowed&&native.native_lo space=11&&native.native_hi space=37&&
    native.native_delta space=5&&native.native_page space 3=8195&&native.native_cow_lo space=17&&native.native_cow_hi space=29));
 let ops=Current.storage in
 let module Raw=Guest_abi_bindings.Guest_abi_native in
 require "actual storage borrows original primitive functions"
  (ops.Guest_memory.peek_bytes==Raw.raw_peek&&ops.poke_bytes==Raw.raw_poke_sub&&
   ops.fill_bytes==Raw.raw_memset&&ops.move==Raw.raw_memmove&&ops.array_write==Raw.raw_poke_ba&&
   ops.array_read==Raw.raw_peek_ba&&ops.get64==Raw.raw_get_u64&&ops.get32==Raw.raw_get_u32&&
   ops.set64==Raw.raw_set_u64&&ops.set32==Raw.raw_set_u32&&ops.raw_strlen==Raw.raw_strlen);
 let target=Bytes.make 8 '.'in
 require "storage byte allocation preserves length"(Bytes.length(ops.bytes 13)=13);
 ops.blit "abcdef" target 2 3;require "storage blit keeps source offset zero"(Bytes.to_string target="..abc...");
 ops.word16 target 0x1234;require "storage word16 keeps offset zero"(Bytes.get_uint16_le target 0=0x1234);
 let text=String.make 9 'x'in
 require "storage conversions retain borrowed backing bytes"
  (Obj.repr(ops.string_bytes text)==Obj.repr text&&Obj.repr(ops.bytes_string target)==Obj.repr target);
 Buffer.clear Guest_abi_bindings.console;ops.console(Bytes.of_string "prefix suffix")6;
 require "storage console keeps offset zero"(Buffer.contents Guest_abi_bindings.console="prefix");
 let owner=Weak.create 1 and record=Weak.create 1 in
 let[@inline never] keep_pager()=
  let unrelated=Bytes.make 1048576 'u' in Weak.set owner 0(Some unrelated);
  let low _=ignore(Sys.opaque_identity unrelated);11 in
  let native=Guest_public_runtime.make_address read low high delta pager cow_low cow_high in
  Weak.set record 0(Some native);native.Guest_memory.native_page
 in
 let retained=keep_pager()in collect();
 require "projected pager releases record and unrelated field owner"(not(Weak.check record 0)&&not(Weak.check owner 0));
 require "projected pager remains callable"(retained space 3=8195)
let ()=
 check_typed_providers();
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
