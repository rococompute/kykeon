(* Original image placement/ownership and memory cleanup at 5121e76.
   Machine, allocator and storage primitives are instrumented. *)
exception Fault
let events : (string*int list)list ref=ref []
let failure=ref None
let index=ref 0
let emit name values=events:=(name,values)::!events;let i= !index in incr index;if Some i= !failure then raise Fault
module Hashtbl=struct
 include Stdlib.Hashtbl
 let find_opt table inode=emit "lookup" [inode];find_opt table inode
 let replace table inode value=emit "register" [inode];replace table inode value
 let remove table inode=emit "remove" [inode];remove table inode
 let fold f table initial=emit "spans" [];fold f table initial
end
let allocated=ref(Some 0x800000)
let space_reply=ref 0x99000
let free_reply=ref true
let reserve_reply=ref true
let holes_reply=ref[0x400000,4096;0x402000,4096]
module Mem=struct
 let page=4096
 let alloc len=emit "allocate" [len]; !allocated
 let release a l=emit "release" [a;l]
 let is_free a l=emit "free" [a;l]; !free_reply
 let reserve_at a l=emit "reserve" [a;l]; !reserve_reply
 let reserve_free_in a b=emit "holes" [a;b]; !holes_reply
end
module Guest=struct
 type space={lo:int;hi:int;delta:int;page:int->int;cow_lo:int;cow_hi:int}
 let space_new lo hi priv=emit "space.new" [lo;hi;priv]; !space_reply
 let space_free pgd=emit "space.free" [pgd]
 let raw_memmove a b n=emit "copy" [a;b;n]
end
module Elf=struct exception Bad of string end
module Memory=struct
 exception Bad=Elf.Bad
 let raw_memmove=Guest.raw_memmove
 let space_new=Guest.space_new
 let space_free=Guest.space_free
end
module Log=struct let info f=f(fun fmt->Printf.ksprintf(fun text->emit ("log:"^text)[])fmt)end
type high={owner:int;chunks:(int*int)list}
type fimg={span:int*int;segs:(int*int*bool)list;mutable refs:int}
type proc={pid:int;mutable maps:(int*int)list;mutable fixed:int list;mutable hvm:high option;
 mutable owned_space:(int*int*int)option;mutable space:int;mutable gspace:Guest.space option}
let fixed_images : (int,fimg)Hashtbl.t=Stdlib.Hashtbl.create 8
let add_map p a l=emit "add.map" [a;l];p.maps<-(a,l)::p.maps
let hvm_page _ address=address
let release_all p =
  List.iter (fun (a, l) -> Mem.release a l) p.maps;
  p.maps <- []

let leave_fixed p =
  List.iter
    (fun ino ->
      match Hashtbl.find_opt fixed_images ino with
      | Some f ->
          f.refs <- f.refs - 1;
          if f.refs <= 0 then begin
            Hashtbl.remove fixed_images ino;
            let s, e = f.span in
            Mem.release s (e - s)
          end
      | None -> ())
    p.fixed;
  p.fixed <- []

let drop_space p =
  (match p.hvm with
  | Some h when h.owner = p.pid -> List.iter (fun (c, l) -> Mem.release c l) h.chunks
  | _ -> ());
  p.hvm <- None;
  (match p.owned_space with
  | Some (pgd, priv, len) -> Guest.space_free pgd; Mem.release priv len
  | None -> ());
  p.owned_space <- None;
  p.space <- 0;
  p.gspace <- None

let claim_fixed p ~ino segs =
  let lo = List.fold_left (fun a (s, _, _) -> min a s) max_int segs in
  let hi = List.fold_left (fun a (s, l, _) -> max a (s + l)) 0 segs in
  match Hashtbl.find_opt fixed_images ino with
  | Some f when f.segs = segs -> (
      let rw = List.filter (fun (_, _, w) -> w) segs in
      let wlo = List.fold_left (fun a (s, _, _) -> min a s) max_int rw in
      let whi = List.fold_left (fun a (s, l, _) -> max a (s + l)) 0 rw in
      if rw = [] then (f.refs <- f.refs + 1; p.fixed <- ino :: p.fixed; `Shared None)
      else
        let len = whi - wlo in
        match Mem.alloc len with
        | None -> raise (Elf.Bad "out of memory for a second instance's writable segments")
        | Some priv ->
            let pgd = Guest.space_new wlo whi priv in
            if pgd = 0 then (Mem.release priv len; raise (Elf.Bad "out of memory for a page table"));
            (* edge pages may hold read-only bytes of neighbouring segments *)
            Guest.raw_memmove priv wlo Mem.page;
            Guest.raw_memmove (priv + len - Mem.page) (whi - Mem.page) Mem.page;
            f.refs <- f.refs + 1;
            p.fixed <- ino :: p.fixed;
            p.space <- pgd;
            p.gspace <- Some { Guest.lo = wlo; hi = whi; delta = priv - wlo; page = (fun a -> hvm_page p a); cow_lo = 0; cow_hi = 0 };
            p.owned_space <- Some (pgd, priv, len);
            Log.info (fun m -> m "[%d] second instance of a fixed-address image: private %d MiB at %#x for %#x-%#x" p.pid (len lsr 20) priv wlo whi);
            `Shared p.gspace)
  | _ ->
      let busy =
        Hashtbl.fold (fun _ f acc -> acc || (let s, e = f.span in s < hi && lo < e)) fixed_images false
        || not (Mem.is_free lo (hi - lo))
      in
      if busy then begin
        (* another program sits at these addresses: map the whole image
           privately, and hold the free holes of its span so that this
           process's own allocations never land under its private window *)
        let len = hi - lo in
        match Mem.alloc len with
        | None -> raise (Elf.Bad "out of memory for a private image")
        | Some priv ->
            let pgd = Guest.space_new lo hi priv in
            if pgd = 0 then (Mem.release priv len; raise (Elf.Bad "out of memory for a page table"));
            List.iter (fun (a, l) -> add_map p a l) (Mem.reserve_free_in lo hi);
            p.space <- pgd;
            p.gspace <- Some { Guest.lo; hi; delta = priv - lo; page = (fun a -> hvm_page p a); cow_lo = 0; cow_hi = 0 };
            p.owned_space <- Some (pgd, priv, len);
            Log.info (fun m -> m "[%d] fixed-address image %#x-%#x overlaps another program: private %d MiB at %#x" p.pid lo hi (len lsr 20) priv);
            `Private p.gspace
      end
      else begin
        ignore (Mem.reserve_at lo (hi - lo));
        Hashtbl.replace fixed_images ino { span = (lo, hi); segs; refs = 1 };
        p.fixed <- ino :: p.fixed;
        `Fresh
      end

