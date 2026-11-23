(* Frozen original load body; field reads and stage primitives only are fake. *)
open Lwt.Infix
exception Bad of string
exception Fault of string
type phdr={id:int;mutable typ:int;mutable flags:int;mutable off:int;mutable filesz:int}
type image={entry:int;prog_entry:int;phdr:int;phnum:int;interp_base:int;brk:int;maps:(int*int)list;fixed:(int*int*bool)list}
let pt_load=1 and pt_interp=3
let events=ref []
let serial=ref 0
let fault=ref None
let emit name args text=events:=(name,args,text)::!events;let index= !serial in incr serial;if !fault=Some index then raise(Fault name)
let field header which=let tag,value=match which with Elf_load.Header_type->0,header.typ|Header_flags->1,header.flags|Header_offset->2,header.off|Header_filesz->3,header.filesz in emit "field"[header.id;tag;value]"";value
type mode=Value|Throw|Reject|Later|Later_reject|Pending
let modes=ref []
let calls=ref 0
let wakes:(unit->unit)list ref=ref []
let stage name args value=
 emit name args "";let index= !calls in incr calls;
 let mode=try List.nth !modes index with _->Value in
 match mode with
 |Throw->raise(Fault(name^"-invoke"))|Reject->Lwt.fail(Fault(name^"-reject"))|Value->Lwt.return(value())
 |Later|Later_reject|Pending->let promise,wake=Lwt.task()in Lwt.on_cancel promise(fun()->emit "cancel"[index]"");
  if mode<>Pending then wakes:= !wakes@[fun()->if Lwt.is_sleeping promise then
   if mode=Later then try Lwt.wakeup wake(value())with exn->Lwt.wakeup_exn wake exn
   else Lwt.wakeup_exn wake(Fault(name^"-reject"))];promise
let main=ref(2,100,64,2,[])
let interpreter=ref(3,200,96,3,[])
let main_map=ref(10,20,[],30)
let interp_map=ref(40,50,[],60)
let parse node=stage "parse"[node](fun()->if node=1 then !main else !interpreter)
let map_segments ?claim node etype offset headers=stage "map"[node;etype;offset;List.length headers;(if claim=None then 0 else 1)](fun()->if node=1 then !main_map else !interp_map)
let changing=ref false
let path_header=ref None
let content=ref "xxxx/ld\000padding"
let head node length=stage "head"[node;length](fun()->
 let text=String.sub !content 0(min length(String.length !content))in
 if !changing then Option.iter(fun header->header.off<-5;header.filesz<-3)!path_header;text)
module String=struct include String
 let sub text offset length=emit "sub"[offset;length]"";Stdlib.String.sub text offset length
end
let target=ref(Some 2)
let resolve path=emit "resolve"[]path;!target
module Guest=struct let sync_icache()=emit "sync"[]""end
let load ?claim ~resolve node =
  parse node >>= fun (etype, entry, phoff, phnum, ph) ->
  map_segments ?claim node etype phoff ph >>= fun (bias, phdr, maps, brk) ->
  let fixed, maps =
    if etype = 3 then ([], maps)
    else
      let loads = List.filter (fun p -> (field p Elf_load.Header_type) = pt_load) ph in
      (List.map2 (fun (s, l) p -> (s, l, (field p Elf_load.Header_flags) land 2 <> 0)) maps loads, [])
  in
  match List.find_opt (fun p -> (field p Elf_load.Header_type) = pt_interp) ph with
  | None ->
      Guest.sync_icache ();
      Lwt.return
        { entry = entry + bias; prog_entry = entry + bias; phdr; phnum; interp_base = 0; brk; maps; fixed }
  | Some ip ->
      head node ((field ip Elf_load.Header_offset) + (field ip Elf_load.Header_filesz)) >>= fun h ->
      let path = String.sub h (field ip Elf_load.Header_offset) ((field ip Elf_load.Header_filesz) - 1) in
      (match resolve path with
      | Some n -> Lwt.return n
      | None -> Lwt.fail (Bad ("interpreter not found: " ^ path)))
      >>= fun inode ->
      parse inode >>= fun (_, ientry, iphoff, _, iph) ->
      map_segments inode 3 iphoff iph >|= fun (ibias, _, imaps, _) ->
      Guest.sync_icache ();
      { entry = ientry + ibias; prog_entry = entry + bias; phdr; phnum;
        interp_base = ibias; brk; maps = maps @ imaps; fixed }

