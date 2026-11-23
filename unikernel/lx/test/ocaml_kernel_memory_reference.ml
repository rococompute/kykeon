(* Original demand-paging/frame bodies at b545d62, using instrumented
   allocator, hash-table and machine primitives. *)
exception Fault
type event = Allocate of int*int | Zero of int*int*int | Copy of int*int*int
 | Lookup of int | Store of int*int | Remove of int | Count | Entries
 | Map of int*int*int | Unmap of int*int
let events : event list ref=ref []
let failure=ref None
let index=ref 0
let emit event=events:=event::!events;let i= !index in incr index;if Some i= !failure then raise Fault
module Hashtbl=struct
 include Stdlib.Hashtbl
 let find_opt table key=emit(Lookup key);find_opt table key
 let replace table key value=emit(Store(key,value));replace table key value
 let remove table key=emit(Remove key);remove table key
 let length table=emit Count;length table
 let fold f table initial=emit Entries;fold f table initial
end
let allocation=ref(Some 0x400000)
let mapped=ref true
module Mem=struct
 let page=4096
 let alloc ~align len=emit(Allocate(align,len)); !allocation
end
module Guest=struct
 exception Fault=Fault
 let raw_memset a v n=emit(Zero(a,v,n))
 let raw_memmove a b n=emit(Copy(a,b,n))
 let space_map space page frame=emit(Map(space,page,frame)); !mapped
 let space_unmap space page=emit(Unmap(space,page))
end
type high={mutable spare:int list;mutable chunks:(int*int)list;mutable cur:int;mutable cur_end:int;
 pages:(int,int)Hashtbl.t;cow:int*int;resv:(int*int)list;parent_pages:(int,int)Hashtbl.t option}
type proc={hvm:high option;space:int}
let in_resv h a=List.exists(fun(s,l)->a>=s && a<s+l)h.resv
let hvm_frame h =
  match h.spare with
  | f :: r -> h.spare <- r; Guest.raw_memset f 0 Mem.page; f
  | [] ->
      if h.cur >= h.cur_end then begin
        match Mem.alloc ~align:0x200000 0x200000 with
        | None -> raise Guest.Fault (* out of guest memory *)
        | Some c -> h.chunks <- (c, 0x200000) :: h.chunks; h.cur <- c; h.cur_end <- c + 0x200000
      end;
      let f = h.cur in
      h.cur <- h.cur + Mem.page;
      f

(* the frame behind high address [va] of [p], mapping one if reserved *)
let hvm_page p va =
  match p.hvm with
  | None -> raise Guest.Fault
  | Some h -> (
      let pg = va land lnot 0xfff in
      match Hashtbl.find_opt h.pages pg with
      | Some f -> f
      | None ->
          let clo, chi = h.cow in
          let cow = pg >= clo && pg < chi in
          let inherited = match h.parent_pages with Some pp -> Hashtbl.find_opt pp pg | None -> None in
          if not (cow || inherited <> None || in_resv h pg) then raise Guest.Fault;
          let f = hvm_frame h in
          if cow then Guest.raw_memmove f pg Mem.page;
          (match inherited with Some pf -> Guest.raw_memmove f pf Mem.page | None -> ());
          if not (Guest.space_map p.space pg f) then raise Guest.Fault;
          Hashtbl.replace h.pages pg f;
          f)

(* drop the frames of [a, a+len): they read back as zero *)
let hvm_release h space a len =
  let e = a + len in
  let drop pg f = Guest.space_unmap space pg; h.spare <- f :: h.spare in
  if len / Mem.page < Hashtbl.length h.pages then begin
    let pg = ref (a land lnot 0xfff) in
    while !pg < e do
      (match Hashtbl.find_opt h.pages !pg with Some f -> drop !pg f; Hashtbl.remove h.pages !pg | None -> ());
      pg := !pg + Mem.page
    done
  end
  else begin
    let gone = Hashtbl.fold (fun pg f acc -> if pg >= a && pg < e then (pg, f) :: acc else acc) h.pages [] in
    List.iter (fun (pg, f) -> drop pg f; Hashtbl.remove h.pages pg) gone
  end

