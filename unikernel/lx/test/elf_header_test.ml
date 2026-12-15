module P=Elf_header
module A=Elf_header_adapter
module O=Ocaml_elf_header_reference
type implementation=Original|Frozen|Source
let head_ops_source (ops:('n,'d,'b) A.head_operations) =
 {P.inspect=ops.inspect;disk=ops.disk;read=ops.read;memory=ops.memory}
let operations_source (ops:('n,'h) A.operations) =
 {P.head=ops.head;length=ops.length;slice=ops.sub;byte=ops.byte;
  u16=ops.u16;u32=ops.u32;u64=ops.u64;header=ops.header}
let checked=ref 0
let show=function O.Bad message->"bad:"^message|O.Fault message->"fault:"^message|exn->Printexc.to_string exn
let head_ops={A.inspect=(fun node->match node.O.Vfs.kind with
 |O.Vfs.File{data=Disk{off;size}}->P.Back_disk(off,size)
 |O.Vfs.File{data=Mem{b;size}}->P.Back_memory(b,size)|_->P.Back_other);
 disk=(fun()-> !(O.Vfs.disk));read=O.Blk.read_string;memory=O.Bytes.sub_string}
let bad message=O.Bad message
let frozen_head node length=A.head_with head_ops bad node length
let source_head node length=P.head_with(head_ops_source head_ops)bad node length
let ops={A.head=frozen_head;length=O.String.length;sub=O.String.sub;
 byte=(fun text offset->Char.code(O.String.get text offset));u16=O.u16;u32=O.u32;u64=O.u64;
 header=(fun typ flags off vaddr filesz memsz->({O.typ;flags;off;vaddr;filesz;memsz}:O.phdr))}
let state promise=match Lwt.state promise with Lwt.Return value->`Value value|Lwt.Fail exn->`Fail(show exn)|Lwt.Sleep->`Sleep
let run ?fault ?(disk=Some 7) ?(modes=[]) implementation content backing task=
 let async_errors=ref []in let old_hook= !Lwt.async_exception_hook in Lwt.async_exception_hook:=(fun exn->async_errors:=show exn::!async_errors);
 O.events:=[];O.serial:=0;O.fault:=fault;O.Vfs.disk:=disk;O.modes:=modes;O.reads:=0;O.content:=content;O.wakes:=[];
 let node:O.Vfs.node={kind=(match backing with
 |`Memory size->File{data=Mem{b=Bytes.of_string content;size}}
 |`Disk(off,size)->File{data=Disk{off;size}}|`Other->Other)}in
 let invoke()=match task with
 |`Head length->
  let head=match implementation with Original->O.head|Frozen->frozen_head|Source->source_head in
  Lwt.map(fun value->`Head value)(head node length)
 |`Parse->
  let parse=match implementation with Original->O.parse|Frozen->A.parse_with ops bad
    |Source->P.parse_with(operations_source{ops with A.head=source_head})bad in
  Lwt.map(fun value->`Parse value)(parse node) in
 let promise=try `Promise(invoke())with exn->`Throw(show exn)in
 let snap()=let status=match promise with `Throw error->`Throw error|`Promise p->`Promise(state p)in status,List.rev !(O.events)in
 let before=snap()in
 let rec wake()=match !(O.wakes)with []->()|next::rest->O.wakes:=rest;next();wake()in
 wake();let after=snap()in
 (match promise with `Promise p when Lwt.is_sleeping p->Lwt.cancel p|_->());
 let cancelled=snap()in Lwt.async_exception_hook:=old_hook;before,after,cancelled,List.rev !async_errors
let compare ?fault ?disk ?modes content backing task=
 let expected=run ?fault ?disk ?modes Original content backing task in
 let frozen=run ?fault ?disk ?modes Frozen content backing task in
 let actual=run ?fault ?disk ?modes Source content backing task in
 incr checked;if expected<>actual||frozen<>actual then begin
  Printf.eprintf "ELF header mismatch #%d fault=%s\n" !checked(match fault with None->"none"|Some i->string_of_int i);
  let dump phases=let one(status,events)=Printf.eprintf "status %s\n"(match status with `Throw e->"throw:"^e|`Promise(`Fail e)->"fail:"^e|`Promise `Sleep->"sleep"|`Promise(`Value _)->"value");List.iter(fun(n,args)->Printf.eprintf "%s %s\n"n(String.concat ","(List.map string_of_int args)))events in let a,b,c,errors=phases in one a;one b;one c;List.iter(Printf.eprintf "async %s\n")errors in
  dump expected;dump frozen;dump actual;failwith"ELF head/parse differs"end
let inspect ?disk ?modes content backing task=
 compare ?disk ?modes content backing task;
 let _,_,(_,events),_=run ?disk ?modes Original content backing task in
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
let contract message condition=incr checked;if not condition then failwith("ELF header contract: "^message)
let collect()=Gc.full_major();Gc.full_major()
let[@inline never] retained_header source raw =
 let node=Bytes.make 1024 'n' in
 let weak=Weak.create 1 in Weak.set weak 0(Some node);
 let ops={A.inspect=(fun node->ignore(Sys.opaque_identity node);P.Back_disk(7,13));
  disk=(fun()->Some 19);read=(fun disk offset count->
   contract"head gets the chosen disk, offset and min length"(disk=19&&offset=7&&count=13);raw);
  memory=(fun _ _ _->assert false)}in
 let result=if source then P.head_with(head_ops_source ops)bad node 29 else A.head_with ops bad node 29 in
 weak,result
let raw_scope_contracts()=
 List.iter(fun source->
  let pending,wake=Lwt.task()in
  let weak,result=retained_header source pending in
  collect();
  contract"raw head keeps the original promise and drops its consumed node"
   (result==pending&&not(Weak.check weak 0));
  Lwt.wakeup wake "done"
 )[false;true];
 let marker=Invalid_argument(Bytes.to_string(Bytes.of_string"mapped table fault"))in
 let measure source delayed=
  let key=Lwt.new_key()and seen=ref None in
  let text=elf ~phoff:4096 ~length:8192()in
  let pending,wake=Lwt.task()in
  let ops={A.head=(fun (_:unit) length->if length=4096 then Lwt.return(String.sub text 0 4096)
        else if delayed then pending else Lwt.return text);
   length=String.length;sub=String.sub;byte=(fun s o->Char.code s.[o]);u16=String.get_uint16_le;
   u32=(fun s o->Int32.to_int(String.get_int32_le s o));
   u64=(fun s o->if o>=4096 then(seen:=Lwt.get key;raise marker)else Int64.to_int(String.get_int64_le s o));
   header=(fun _ _ _ _ _ _->())}in
  let invoke()=if source then P.parse_with(operations_source ops)bad()else A.parse_with ops bad()in
  let result=
   match try `Promise(Lwt.with_value key(Some 37)invoke)with e when e==marker->`Throw with
   |`Throw->`Throw
   |`Promise promise->
    if delayed then Lwt.with_value key(Some 92)(fun()->Lwt.wakeup wake text);
    match Lwt.state promise with Lwt.Fail e when e==marker->`Reject|_->`Other in
  result,!seen in
 List.iter(fun delayed->
  let old=measure false delayed and source=measure true delayed in
  contract"mapped table keeps raw exception identity, saved context and throw/reject phase"
   (old=source&&snd old=Some 37&&fst old<>`Other)
 )[false;true]
let[@inline never] retained_second_read source =
 let node=Bytes.make 1024 'n' and first=Weak.create 1 and owner=Weak.create 1 in
 Weak.set owner 0(Some node);
 let pending,wake=Lwt.task()in
 let head value length=
  ignore(Sys.opaque_identity value);
  if length=4096 then
   let header=elf ~phoff:4096 ~length:4096()in Weak.set first 0(Some header);Lwt.return header
  else pending in
 let ops={A.head;length=String.length;sub=String.sub;byte=(fun s o->Char.code s.[o]);
  u16=String.get_uint16_le;u32=(fun s o->Int32.to_int(String.get_int32_le s o));
  u64=(fun s o->Int64.to_int(String.get_int64_le s o));header=(fun _ _ _ _ _ _->())}in
 let result=if source then P.parse_with(operations_source ops)bad node else A.parse_with ops bad node in
 first,owner,result,wake
let second_read_contract()=
 List.iter(fun source->
  let first,node,result,wake=retained_second_read source in
  collect();
  contract"pending second read releases the consumed node and first header"
   (Lwt.is_sleeping result&&not(Weak.check node 0)&&not(Weak.check first 0));
  Lwt.wakeup wake (elf ~phoff:4096 ~length:8192());
  contract"mapped second read returns the same metadata tuple"
   (Lwt.state result=Lwt.Return(2,0x400000,4096,2,[();()]))
 )[false;true]
let table_resource_contract()=
 let payload=ref 17 and count=65535 in
 let text=elf ~count ~stride:0()in
 let ops={A.head=(fun (_:unit) _->Lwt.return text);length=String.length;sub=String.sub;
  byte=(fun s i->Char.code s.[i]);u16=String.get_uint16_le;u32=(fun s i->Int32.to_int(String.get_int32_le s i));
  u64=(fun s i->Int64.to_int(String.get_int64_le s i));header=(fun _ _ _ _ _ _->payload)}in
 let measure run=
  collect();let prior=Gc.allocated_bytes()in
  let result=Lwt.state(run())in result,Gc.allocated_bytes()-.prior in
 let original,raw=measure(fun()->A.parse_with ops bad())in
 let current,generated=measure(fun()->P.parse_with(operations_source ops)bad())in
 let verify=function
  |Lwt.Return(2,0x400000,64,n,headers)->n=count&&List.length headers=count&&List.for_all(fun h->h==payload)headers
  |_->false in
 contract"flat five-field result borrows each native header callback payload"(verify original&&verify current);
 contract"unbounded table traversal adds only fixed allocation"(abs_float(generated-.raw)<65536.);
 Printf.printf "ELF header table %d entries: frozen %.0f B Source %.0f B\n%!" count raw generated
let architecture_contract arch other text =
 let ops = { (operations_source ops) with
   P.head = (fun _ n -> Lwt.return (String.sub text 0 (min n (String.length text)))) } in
 let parse target = Lwt.state (P.parse_for target ops bad ()) in
 let count = String.get_uint16_le text 56 in
 let entry = Int64.to_int (String.get_int64_le text 24) in
 contract "matching target preserves ELF entry point and program headers"
   (match parse arch with
    | Lwt.Return (_, pc, _, n, headers) -> pc = entry && n = count && List.length headers = n
    | _ -> false);
 contract "foreign target rejected"
   (match parse other with Lwt.Fail (O.Bad _) -> true | _ -> false)

let ()=
 let arm = elf () in
 let x86 = Bytes.of_string arm in Bytes.set_uint16_le x86 18 62;
 architecture_contract P.Aarch64 P.X86_64 arm;
 architecture_contract P.X86_64 P.Aarch64 (Bytes.to_string x86);
 (match Array.to_list Sys.argv with
  | [_; arm_path; x86_path] ->
    architecture_contract P.Aarch64 P.X86_64 (In_channel.with_open_bin arm_path In_channel.input_all);
    architecture_contract P.X86_64 P.Aarch64 (In_channel.with_open_bin x86_path In_channel.input_all)
  | [_] -> ()
  | _ -> failwith "usage: elf_header_test [AARCH64_ELF X86_64_ELF]");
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
 raw_scope_contracts();second_read_contract();table_resource_contract();
 Printf.printf"PASS: %d ELF head/parser result/effect/sync-map-bind/cancellation/fault comparisons match original OCaml.\n" !checked
