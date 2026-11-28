(* Mapping handler bodies from 0654bd0. Runtime primitives below are
   instrumented; mutable state and original branch structure are preserved. *)
open Lwt.Infix
exception Fault
let events : (string * int list) list ref = ref []
let failure = ref None
let index = ref 0
let emit name values = events := (name,values)::!events;
  let i= !index in incr index;if Some i= !failure then raise Fault
let free_reply = ref false
let reserve_replies = ref []
let allocation_reply = ref (Some 0x9000)
module Mem = struct
  let round_up x=(x+4095) land lnot 4095
  let round_down x=x land lnot 4095
  let is_free a n=emit "free" [a;n]; !free_reply
  let reserve_at a n=emit "reserve" [a;n];match !reserve_replies with []->true|v::rest->reserve_replies:=rest;v
  let alloc n=emit "allocate" [n]; !allocation_reply
  let release a n=emit "release" [a;n]
end
module Guest = struct
  let high_base=0x100000000
  let high_top=0x800000000000
  let memmove a b n=emit "move" [a;b;n]
  let memset a v n=emit "zero" [a;v;n]
  let sync_icache ()=emit "sync" []
end
let after_read = ref (fun ()->())
let read_result = ref 1
module Vfs = struct
  type node={ino:int}
  let pread_guest n off addr len=emit "file.read" [n.ino;off;addr;len];
    Lwt.pause() >|=fun ()-> !after_read(); !read_result
end
type obj={k:kind} and kind=Reg of Vfs.node|Other
type fd={obj:obj}
type high={mutable resv:(int*int)list;mutable next_va:int}
type proc={pid:int;mutable maps:(int*int)list;mutable fmaps:(int*int)list;
 mutable brk_lo:int;mutable brk:int;mutable brk_hi:int;mutable hvm:high option;space:int}
let get_fd _ n=emit "fd" [n];if n=3 then Some{obj={k=Reg{ino=13}}} else if n=4 then Some{obj={k=Other}}else None
let shared_maps : (int,(int*int*int)list) Hashtbl.t=Hashtbl.create 8
let shared_lookup ino off len=emit "shared.lookup" [ino;off;len];
  List.find_map(fun(fo,fl,a)->if off>=fo && off+len<=fo+fl then Some(a+(off-fo))else None)
    (Option.value(Hashtbl.find_opt shared_maps ino)~default:[])
let remove_ranges a l ranges=let e=a+l in List.concat_map(fun(s,n)->let se=s+n in
  if se<=a || s>=e then [s,n] else (if s<a then [s,a-s]else[]) @ if se>e then [e,se-e]else[])ranges
let add_map p a l=p.maps<-(a,l)::p.maps
let remove_range p a l=p.maps<-remove_ranges a l p.maps;Mem.release a l
let in_resv h a=List.exists(fun(s,l)->a>=s && a<s+l)h.resv
let resv_remove h a l=h.resv<-remove_ranges a l h.resv
let ensure_hvm p=emit "ensure.high" [];match p.hvm with Some h->h|None->
 let h={resv=[];next_va=Guest.high_base}in p.hvm<-Some h;h
let hvm_release _ space a len=emit "high.release" [space;a;len]
module Log=struct
 let info f=f(fun fmt->Printf.ksprintf(fun text->emit ("log:"^text)[])fmt)
end
let trace=ref true
let ret=Lwt.return
let einval=22 and enomem=12 and efault=14
let s32 value=let value=value land 0xffffffff in if value land 0x80000000<>0 then value-0x100000000 else value
type request=Brk|Mmap|High_munmap|High_madvise|Munmap|Mremap|Dontneed
let syscall p request args=let a i=List.nth args i in match request with
  | Brk ->
      let want = a 0 in
      if want = 0 || want < p.brk_lo then ret p.brk
      else begin
        let want_hi = Mem.round_up want in
        if want_hi <= p.brk_hi then (p.brk <- want; ret p.brk)
        else if Mem.is_free p.brk_hi (want_hi - p.brk_hi) && Mem.reserve_at p.brk_hi (want_hi - p.brk_hi) then begin
          add_map p p.brk_hi (want_hi - p.brk_hi);
          p.brk_hi <- want_hi;
          p.brk <- want;
          ret p.brk
        end
        else ret p.brk
      end
  | Mmap -> (
      let addr = a 0 and len = a 1 and flags = a 3 and fd = s32 (a 4) and off = a 5 in
      if len <= 0 then ret (-einval)
      else
        let len' = Mem.round_up len in
        let fixed = flags land 0x10 <> 0 || flags land 0x100000 <> 0 in
        let anon = flags land 0x20 <> 0 in
        let prot = a 2 in
        let high_ok = anon && flags land 3 <> 1 in
        if high_ok && fixed && addr >= Guest.high_base then begin
          (* (re)map inside a high reservation: fresh zero pages *)
          let h = ensure_hvm p in
          hvm_release h p.space addr len';
          if not (in_resv h addr && in_resv h (addr + len' - 1)) then h.resv <- (addr, len') :: h.resv;
          ret addr
        end
        (* a hint inside an existing mapping is not honoured (Linux picks
           another address; V8 relies on it to keep its trusted space out
           of its sandbox) *)
        else if high_ok && (not fixed) && (len' >= 0x4000_0000 || (prot = 0 && flags land 0x4000 <> 0 && len' >= 0x400_0000)) then begin
          (* a big reservation: high, demand-paged virtual memory *)
          let h = ensure_hvm p in
          let va = (h.next_va + 0x1f_ffff) land lnot 0x1f_ffff in
          if va + len' > Guest.high_top then ret (-enomem)
          else begin
            h.next_va <- va + len';
            h.resv <- (va, len') :: h.resv;
            if !trace then Log.info (fun m -> m "[%d] high reservation %#x-%#x" p.pid va (va + len'));
            ret va
          end
        end
        else
        let shared_file =
          if flags land 3 = 1 && flags land 0x20 = 0 && fd >= 0 then
            match get_fd p fd with Some { obj = { k = Reg n; _ }; _ } -> Some n | _ -> None
          else None
        in
        match shared_file with
        | Some n when not fixed -> (
            match shared_lookup n.ino off len' with
            | Some addr -> ret addr
            | None -> (
                match Mem.alloc len' with
                | None -> ret (-enomem)
                | Some m ->
                    Hashtbl.replace shared_maps n.ino ((off, len', m) :: Option.value ~default:[] (Hashtbl.find_opt shared_maps n.ino));
                    Vfs.pread_guest n off m len >|= fun _ -> m))
        | _ ->
        let where =
          if fixed then (if Mem.reserve_at addr len' then Some addr else None)
          else if addr <> 0 && Mem.is_free (Mem.round_down addr) len' then (if Mem.reserve_at addr len' then Some (Mem.round_down addr) else None)
          else Mem.alloc len'
        in
        match where with
        | None -> ret (-enomem)
        | Some m -> (
            if fixed then begin remove_range p m len'; ignore (Mem.reserve_at m len') end;
            add_map p m len';
            if flags land 0x20 <> 0 || fd < 0 then ret m
            else
              match get_fd p fd with
              | Some { obj = { k = Reg n; _ }; _ } ->
                  p.fmaps <- (m, len') :: p.fmaps;
                  Vfs.pread_guest n off m len >|= fun _ -> Guest.sync_icache (); m
              | _ -> ret m))
  | High_munmap -> (
      match p.hvm with
      | Some h -> let l = Mem.round_up (a 1) in hvm_release h p.space (a 0) l; resv_remove h (a 0) l; ret 0
      | None -> ret (-einval))
  | High_madvise -> (
      match (p.hvm, a 2) with
      | Some h, (4 | 8 | 9) (* DONTNEED, FREE, REMOVE *) -> hvm_release h p.space (a 0) (Mem.round_up (a 1)); ret 0
      | _ -> ret 0)
  | Munmap ->
      let a0 = Mem.round_down (a 0) in
      let is_shared = Hashtbl.fold (fun _ l acc -> acc || List.exists (fun (_, fl, ad) -> a0 >= ad && a0 < ad + fl) l) shared_maps false in
      if not is_shared then remove_range p a0 (Mem.round_up (a 1));
      ret 0
  | Mremap -> (
      let old = a 0 and olen = Mem.round_up (a 1) and nlen = Mem.round_up (a 2) and flags = a 3 in
      match List.find_opt (fun (s, n) -> old >= s && old + olen <= s + n) p.maps with
      | None -> ret (-efault)
      | Some _ ->
          if nlen <= olen then (remove_range p (old + nlen) (olen - nlen); ret old)
          else if Mem.is_free (old + olen) (nlen - olen) then (ignore (Mem.reserve_at (old + olen) (nlen - olen)); add_map p (old + olen) (nlen - olen); ret old)
          else if flags land 1 = 0 then ret (-enomem)
          else (
            match Mem.alloc nlen with
            | None -> ret (-enomem)
            | Some m -> Guest.memmove m old olen; add_map p m nlen; remove_range p old olen; ret m))
  | Dontneed ->
      (* MADV_DONTNEED: anonymous pages read back as zero; private file pages
         read back from the file, which (unmodified) is what they hold *)
      let lo = Mem.round_down (a 0) in
      let hi = lo + Mem.round_up (a 1) in
      let pieces =
        List.fold_left
          (fun acc (fs, fl) ->
            let fe = fs + fl in
            List.concat_map (fun (x, y) -> if fe <= x || fs >= y then [ (x, y) ] else (if x < fs then [ (x, fs) ] else []) @ if y > fe then [ (fe, y) ] else []) acc)
          [ (lo, hi) ] p.fmaps
      in
      List.iter (fun (x, y) -> Guest.memset x 0 (y - x)) pieces;
      ret 0
