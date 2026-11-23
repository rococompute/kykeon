(* Original map_segments body with individually injected native primitives. *)
open Lwt.Infix
module P=Elf_segments
exception Bad of string
exception Fault of string
type phdr=P.phdr={typ:int;flags:int;off:int;vaddr:int;filesz:int;memsz:int}
type space={tag:int;delta:int;epoch:int ref}
let key:space Lwt.key=Lwt.new_key()
let current()=match Lwt.get key with None->"none"|Some s->string_of_int s.tag^":"^string_of_int !(s.epoch)
let events=ref []
let serial=ref 0
let fault=ref None
let memory:(int,int)Hashtbl.t=Hashtbl.create 128
let reservations=ref []
let reserve_index=ref 0
let reserve_fail=ref None
let allocated=ref(Some 0x20000)
let mutate_epoch=ref false
let mutated=ref false
let pending:int Lwt.t option ref=ref None
let in_flight:unit Lwt.t list ref=ref []
let active=ref true
type timing=Return|Throw|Fail|Delay|Partial_throw|Partial_fail|Pending
let timing=ref Return
let read_count=ref 8
let emit name args=if !active then begin events:=(name,current(),args)::!events;let index= !serial in incr serial;
 if !fault=Some index then raise(Fault name)end
let raw_write address value length=if length>0 then for i=0 to min 16 length-1 do Hashtbl.replace memory(address+i)value done
let translated address=match Lwt.get key with None->address|Some s->address+s.delta+ !(s.epoch)*64
let file_write inode offset address length=if length>0 then for i=0 to min 8 length-1 do Hashtbl.replace memory(translated(address+i))((inode+offset+i)land 255)done
let reset ?at ?(mode=Return) ?(allocation=Some 0x20000) ?reserve ?(mutate=false) ?(count=8)()=
 events:=[];serial:=0;fault:=at;Hashtbl.reset memory;reservations:=[];reserve_index:=0;
 reserve_fail:=reserve;allocated:=allocation;timing:=mode;mutate_epoch:=mutate;mutated:=false;read_count:=count;pending:=None;in_flight:=[];active:=true
module Mem=struct
 let round_down address=emit "down"[address];address land lnot 4095
 let round_up address=emit "up"[address];(address+4095)land lnot 4095
 let alloc ~align length=emit "allocate"[align;length]; !allocated
 let reserve_at address length=emit "reserve"[address;length];let i= !reserve_index in incr reserve_index;
  if !reserve_fail=Some i then false else(reservations:=(address,length)::!reservations;raw_write address 0 length;emit "reserved"[address;length];true)
end
module Guest=struct
 type nonrec space=space
 let with_space space body=emit "with-space"[match space with None->0|Some s->s.tag];
  let result=Lwt.with_value key space body in in_flight:=result::!in_flight;emit "space-return"[];result
 let memset address value length=emit "memset"[address;value;length];raw_write(translated address)value length;emit "zeroed"[address;length]
end
module Vfs=struct
 type node={ino:int}
 let pread_guest node offset address length=
  emit "pread"[node.ino;offset;address;length];
  let write amount=file_write node.ino offset address amount;
   if !mutate_epoch && not !mutated then(mutated:=true;Option.iter(fun s->incr s.epoch)(Lwt.get key));
   emit "copied"[address;amount]in
  match !timing with
  |Throw->raise(Fault "pread throw")|Fail->Lwt.fail(Fault "pread fail")
  |Partial_throw->write(min 2 length);raise(Fault "partial pread throw")
  |Partial_fail->Lwt.pause()>>=fun()->write(min 2 length);Lwt.fail(Fault "partial pread fail")
  |Return->write length;Lwt.return !read_count
  |Delay->Lwt.pause()>|=fun()->write length; !read_count
  |Pending->let promise,_=Lwt.task()in pending:=Some promise;Lwt.on_cancel promise(fun()->if !active then events:=("read canceled",current(),[])::!events);promise
end
type claim=ino:int->(int*int*bool)list->[ `Fresh|`Shared of Guest.space option|`Private of Guest.space option]
let pt_load=1 and pt_phdr=6
let map_segments ?(claim : claim = fun ~ino:_ _ -> `Fresh) node etype phoff ph =
  let loads = List.filter (fun p -> p.typ = pt_load) ph in
  if loads = [] then Lwt.fail (Bad "no PT_LOAD")
  else
    let lo = List.fold_left (fun a p -> min a (Mem.round_down p.vaddr)) max_int loads in
    let hi = List.fold_left (fun a p -> max a (Mem.round_up (p.vaddr + p.memsz))) 0 loads in
    let bias =
      if etype = 3 (* ET_DYN *) then
        match Mem.alloc ~align:0x10000 (hi - lo) with
        | Some base -> base - lo
        | None -> raise (Bad "out of memory for ET_DYN image")
      else 0
    in
    let ranges =
      List.map (fun p -> (Mem.round_down (p.vaddr + bias), Mem.round_up (p.vaddr + bias + p.memsz), p)) loads
    in
    let how =
      if etype = 3 then `Fresh
      else claim ~ino:node.Vfs.ino (List.map (fun (s, e, p) -> (s, e - s, p.flags land 2 <> 0)) ranges)
    in
    (* reserve everything before copying, so that a page shared by two
       segments is not zeroed after the first one is copied *)
    let fresh, all, space =
      match how with `Fresh -> (true, true, None) | `Shared sp -> (false, false, sp) | `Private sp -> (false, true, sp)
    in
    if etype <> 3 && fresh then
      List.iter
        (fun (s, e, _) ->
          if not (Mem.reserve_at s (e - s)) then
            raise (Bad (Printf.sprintf "segment 0x%x-0x%x outside guest memory" s e)))
        ranges;
    let maps = List.map (fun (s, e, _) -> (s, e - s)) ranges in
    Guest.with_space space (fun () ->
        Lwt_list.iter_s
          (fun p ->
            if (not all) && p.flags land 2 = 0 then Lwt.return_unit
            else
              Vfs.pread_guest node p.off (p.vaddr + bias) p.filesz >|= fun _ ->
              if (not fresh) && p.memsz > p.filesz then Guest.memset (p.vaddr + bias + p.filesz) 0 (p.memsz - p.filesz))
          loads)
    >|= fun () ->
    let phdr =
      match List.find_opt (fun p -> p.typ = pt_phdr) ph with
      | Some p -> p.vaddr + bias
      | None -> (
          match List.find_opt (fun p -> p.off <= phoff && phoff < p.off + p.filesz) loads with
          | Some p -> p.vaddr + bias + (phoff - p.off)
          | None -> 0)
    in
    (bias, phdr, maps, hi + bias)

