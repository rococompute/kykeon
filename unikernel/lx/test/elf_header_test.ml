module P=Elf_header
module A=Elf_header_adapter
module O=Ocaml_elf_header_reference
let checked=ref 0
let show=function O.Bad message->"bad:"^message|O.Fault message->"fault:"^message|exn->Printexc.to_string exn
let head_ops={A.inspect=(fun node->match node.O.Vfs.kind with
 |O.Vfs.File{data=Disk{off;size}}->P.Back_disk(off,size)
 |O.Vfs.File{data=Mem{b;size}}->P.Back_memory(b,size)|_->P.Back_other);
 disk=(fun()-> !(O.Vfs.disk));read=O.Blk.read_string;memory=O.Bytes.sub_string}
let source_head node length=A.head_with head_ops(fun message->O.Bad message)node length
let ops={A.head=source_head;length=O.String.length;sub=O.String.sub;
 byte=(fun text offset->Char.code(O.String.get text offset));u16=O.u16;u32=O.u32;u64=O.u64;
 header=(fun typ flags off vaddr filesz memsz->({O.typ;flags;off;vaddr;filesz;memsz}:O.phdr))}
let state promise=match Lwt.state promise with Lwt.Return value->`Value value|Lwt.Fail exn->`Fail(show exn)|Lwt.Sleep->`Sleep
let run ?fault ?(disk=Some 7) ?(modes=[]) original content backing task=
 let async_errors=ref []in let old_hook= !Lwt.async_exception_hook in Lwt.async_exception_hook:=(fun exn->async_errors:=show exn::!async_errors);
 O.events:=[];O.serial:=0;O.fault:=fault;O.Vfs.disk:=disk;O.modes:=modes;O.reads:=0;O.content:=content;O.wakes:=[];
 let node:O.Vfs.node={kind=(match backing with
 |`Memory size->File{data=Mem{b=Bytes.of_string content;size}}
 |`Disk(off,size)->File{data=Disk{off;size}}|`Other->Other)}in
 let invoke()=match task with
 |`Head length->let p=if original then O.head node length else source_head node length in Lwt.map(fun value->`Head value)p
 |`Parse->let p=if original then O.parse node else A.parse_with ops(fun message->O.Bad message)node in Lwt.map(fun value->`Parse value)p
 in
 let promise=try `Promise(invoke())with exn->`Throw(show exn)in
 let snap()=let status=match promise with `Throw error->`Throw error|`Promise p->`Promise(state p)in status,List.rev !(O.events)in
 let before=snap()in
 let rec wake()=match !(O.wakes)with []->()|next::rest->O.wakes:=rest;next();wake()in
 wake();let after=snap()in
 (match promise with `Promise p when Lwt.is_sleeping p->Lwt.cancel p|_->());
 let cancelled=snap()in Lwt.async_exception_hook:=old_hook;before,after,cancelled,List.rev !async_errors
let compare ?fault ?disk ?modes content backing task=
 let expected=run ?fault ?disk ?modes true content backing task in
 let actual=run ?fault ?disk ?modes false content backing task in
 incr checked;if expected<>actual then begin
  Printf.eprintf "ELF header mismatch #%d fault=%s\n" !checked(match fault with None->"none"|Some i->string_of_int i);
  let dump phases=let one(status,events)=Printf.eprintf "status %s\n"(match status with `Throw e->"throw:"^e|`Promise(`Fail e)->"fail:"^e|`Promise `Sleep->"sleep"|`Promise(`Value _)->"value");List.iter(fun(n,args)->Printf.eprintf "%s %s\n"n(String.concat ","(List.map string_of_int args)))events in let a,b,c,errors=phases in one a;one b;one c;List.iter(Printf.eprintf "async %s\n")errors in
  dump expected;dump actual;failwith"ELF head/parse differs"end
let inspect ?disk ?modes content backing task=
 compare ?disk ?modes content backing task;
 let _,_,(_,events),_=run ?disk ?modes true content backing task in
 for fault=0 to List.length events do compare ~fault ?disk ?modes content backing task done
let elf ?(etype=2) ?(entry=0x400000) ?(phoff=64) ?(stride=56) ?(count=2) ?(length=4096) ()=
 let b=Bytes.make length '\000'in
 if length>=64 then begin
  Bytes.blit_string"\127ELF"0 b 0 4;Bytes.set b 4 '\002';Bytes.set_uint16_le b 16 etype;Bytes.set_uint16_le b 18 183;
  Bytes.set_int64_le b 24(Int64.of_int entry);Bytes.set_int64_le b 32(Int64.of_int phoff);
  Bytes.set_uint16_le b 54 stride;Bytes.set_uint16_le b 56 count;
  for i=0 to min 20(count-1)do let o=phoff+i*stride in if o>=0&&o<=length-48 then begin
   Bytes.set_int32_le b o(Int32.of_int(i+1));Bytes.set_int32_le b(o+4)7l;
   Bytes.set_int64_le b(o+8)(Int64.of_int(i*4096));Bytes.set_int64_le b(o+16)(Int64.of_int(0x400000+i*8192));
   Bytes.set_int64_le b(o+32)4096L;Bytes.set_int64_le b(o+40)8192L
  end done
 end;Bytes.to_string b
let ()=
 let modes=[[];[O.Throw];[O.Reject];[O.Later];[O.Later_reject];[O.Pending];[O.Later;O.Throw];[O.Value;O.Later];[O.Value;O.Throw];[O.Value;O.Reject];[O.Value;O.Pending];[O.Later;O.Pending];[O.Later;O.Reject];[O.Later;O.Later_reject]]in
 List.iter(fun text->List.iter(fun task->List.iter(fun backing->List.iter(fun disk->inspect ~disk text backing task)[None;Some 7])
 [`Memory(String.length text);`Memory(-1);`Memory(String.length text+1);`Disk(123,String.length text);`Other])
 [`Head(-1);`Head 0;`Head 5;`Head max_int;`Parse]) ["";"abc";String.make 64 '\000';elf()];
 List.iter(fun mode->inspect ~modes:mode(elf())(`Disk(7,4096))`Parse;
  inspect ~modes:mode(elf ~phoff:4096 ~length:8192())(`Disk(7,8192))`Parse)modes;
 List.iter(fun off->List.iter(fun stride->List.iter(fun count->compare(elf ~phoff:off ~stride ~count())(`Memory 4096)`Parse)
 [0;1;2;3;100;65535])[0;1;8;48;56;65535]) [min_int;min_int+1;-1;0;1;63;64;4090;4096;max_int];
 let rng=Random.State.make[|0x454c46|]in
 for _=1 to 2000 do
  let length=Random.State.int rng 4500 in
  let text=if Random.State.bool rng then elf ~phoff:(Random.State.int rng 4200)~stride:(Random.State.int rng 80)~count:(Random.State.int rng 8)~length()
   else String.init length(fun _->Char.chr(Random.State.int rng 256))in
  compare ~modes:(List.nth modes(Random.State.int rng(List.length modes)))text
    (if Random.State.bool rng then `Memory length else `Disk(123,length))`Parse
 done;
 (* Full native narrowing and long bounded-by-u16 table traversal. *)
 inspect(elf ~entry:min_int ~phoff:64 ~count:2())(`Memory 4096)`Parse;
 compare(elf ~phoff:64 ~count:65535 ~stride:0())(`Memory 4096)`Parse;
 let b=Bytes.of_string(elf())in Bytes.set_int64_le b 24 Int64.min_int;
 compare(Bytes.to_string b)(`Memory 4096)`Parse;
 Printf.printf"PASS: %d ELF head/parser result/effect/sync-map-bind/cancellation/fault comparisons match original OCaml.\n" !checked
