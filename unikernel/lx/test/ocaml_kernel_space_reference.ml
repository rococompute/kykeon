(* Initialization glue at bed0c6b, instrumented with opaque page-table tokens. *)
module Process=Kernel_process
exception Fault
let events : (string*int list)list ref=ref []
let failure=ref None
let index=ref 0
let handle=ref 100
let root_reply=ref 0x9000
let emit name values=events:=(name,values)::!events;let i= !index in incr index;if Some i= !failure then raise Fault
module Hashtbl=struct let create capacity=emit "table" [capacity];incr handle; !handle end
module Mem=struct let lo=0x200000 let hi=ref 0x400000
 let alloc_reply=ref(Some 0x600000)
 let alloc ?align length=emit "mem.alloc" [Option.value ~default:0 align;length]; !alloc_reply
 let release address length=emit "mem.release" [address;length] end
module Guest=struct
 exception Fault=Fault
 type space={lo:int;hi:int;delta:int;page:int->int;cow_lo:int;cow_hi:int}
 let high_base=0x100000000
 let space_new a b c=emit "space.new" [a;b;c]; !root_reply
 let space_new_ro a b c d e=emit "space.new.ro" [a;b;c;d;e]; !root_reply
 let raw_memmove a b c=emit "copy" [a;b;c]
end
type hvm = {
  mutable resv : (int * int) list;
  pages : int; (* va page -> frame *)
  mutable chunks : (int * int) list;
  mutable cur : int;
  mutable cur_end : int;
  mutable spare : int list;
  mutable next_va : int;
  owner : int; (* pid that frees it *)
  cow : int * int; (* a fork child's copy-on-write range, or (0, 0) *)
  parent_pages : int option;
      (* a fork child's parent's high pages, copied on first touch *)
}

type proc={mutable process_state:(int,int,int,Guest.space,hvm,int)Process.process_state}
let hvm_page p address=p.process_state.Process.proc_space+address
let ensure_hvm p =
  match (p).process_state.Process.proc_hvm with
  | Some h -> h
  | None ->
      if (p).process_state.Process.proc_space = 0 then begin
        let pgd = Guest.space_new 0 0 0 in
        if pgd = 0 then raise Guest.Fault;
        (let __kykeon_process_value = (pgd) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_space __kykeon_process_target.process_state __kykeon_process_value);
        (let __kykeon_process_value = (Some (pgd, 0, 0)) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_owned_space __kykeon_process_target.process_state (Option.map (fun (root,private_address,length) -> ((root,private_address),length)) __kykeon_process_value))
      end;
      let h = { resv = []; pages = Hashtbl.create 1024; chunks = []; cur = 0; cur_end = 0; spare = [];
                next_va = Guest.high_base; owner = (p).process_state.Process.proc_pid; cow = (0, 0); parent_pages = None } in
      (let __kykeon_process_value = (Some h) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_hvm __kykeon_process_target.process_state __kykeon_process_value);
      let lo, hi, delta = match (p).process_state.Process.proc_gspace with Some g -> (g.lo, g.hi, g.delta) | None -> (0, 0, 0) in
      (let __kykeon_process_value = (Some { Guest.lo; hi; delta; page = hvm_page p; cow_lo = 0; cow_hi = 0 }) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_gspace __kykeon_process_target.process_state __kykeon_process_value);
      h

(* A fork child (clone without CLONE_VM): guest memory read-only in its page
   table, copied page by page on write, so that what it does before execve
   (musl's fork-child bookkeeping, pre_exec hooks, Rust setting `environ`
   to the child's envp) never reaches the parent, whose other threads keep
   running.  A parent with high memory (big reservations) lends its high
   pages too: the child copies each one when it first touches it. *)
let rec make_cow_child ~(parent : proc) p =
  match (parent).process_state.Process.proc_gspace with
  | Some g when g.Guest.lo < g.Guest.hi -> make_window_child ~parent p g
  | _ -> make_plain_child ~parent p

(* A parent with a private window: the child gets a copy of the window, taken
   now, and copy-on-write views of the rest of guest memory. *)
and make_window_child ~(parent : proc) p (g : Guest.space) =
  let clo = Mem.lo and chi = !Mem.hi in
  let length = g.Guest.hi - g.Guest.lo in
  match Mem.alloc ~align:4096 length with
  | None -> false
  | Some copy ->
    Guest.raw_memmove copy (g.Guest.lo + g.Guest.delta) length;
    let pgd = Guest.space_new_ro g.Guest.lo g.Guest.hi copy clo chi in
    if pgd = 0 then (Mem.release copy length; false)
    else begin
      p.process_state <- Process.with_space p.process_state pgd;
      p.process_state <- Process.with_owned_space p.process_state (Some ((pgd, copy), length));
      let resv, parent_pages, next_va =
        match (parent).process_state.Process.proc_hvm with Some ph -> (ph.resv, Some ph.pages, ph.next_va) | None -> ([], None, Guest.high_base)
      in
      let h = { resv; pages = Hashtbl.create 64; chunks = []; cur = 0; cur_end = 0; spare = [];
                next_va; owner = (p).process_state.Process.proc_pid; cow = (clo, chi); parent_pages } in
      p.process_state <- Process.with_hvm p.process_state (Some h);
      p.process_state <- Process.with_gspace p.process_state
        (Some { Guest.lo = g.Guest.lo; hi = g.Guest.hi; delta = copy - g.Guest.lo; page = hvm_page p; cow_lo = clo; cow_hi = chi });
      true
    end

and make_plain_child ~(parent : proc) p =
  let clo = Mem.lo and chi = !Mem.hi in
  let pgd = Guest.space_new_ro 0 0 0 clo chi in
  if pgd = 0 then false
  else begin
    (let __kykeon_process_value = (pgd) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_space __kykeon_process_target.process_state __kykeon_process_value);
    (let __kykeon_process_value = (Some (pgd, 0, 0)) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_owned_space __kykeon_process_target.process_state (Option.map (fun (root,private_address,length) -> ((root,private_address),length)) __kykeon_process_value));
    let resv, parent_pages, next_va =
      match (parent).process_state.Process.proc_hvm with Some ph -> (ph.resv, Some ph.pages, ph.next_va) | None -> ([], None, Guest.high_base)
    in
    let h = { resv; pages = Hashtbl.create 64; chunks = []; cur = 0; cur_end = 0; spare = [];
              next_va; owner = (p).process_state.Process.proc_pid; cow = (clo, chi); parent_pages } in
    (let __kykeon_process_value = (Some h) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_hvm __kykeon_process_target.process_state __kykeon_process_value);
    (let __kykeon_process_value = (Some { Guest.lo = 0; hi = 0; delta = 0; page = hvm_page p; cow_lo = clo; cow_hi = chi }) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_gspace __kykeon_process_target.process_state __kykeon_process_value);
    true
  end

