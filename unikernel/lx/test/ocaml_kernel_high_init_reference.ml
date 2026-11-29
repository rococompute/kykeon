(* Original ensure_hvm/make_cow_child bodies from1417971; only their
   allocation/state primitives are instrumented. No catches are introduced. *)
exception Injected of int
let events=ref[]and ordinal=ref 0 and fault=ref None
let hook=ref(fun (_:string)->())
let emit name values=events:=(name,values)::!events;let n= !ordinal in incr ordinal;
 if Some n= !fault then raise(Injected n);(!hook)name
module Hashtbl=struct include Hashtbl
 let create size=emit"table"[size];Hashtbl.create ~random:false size
end
module Memory=struct include Kernel_memory
 let space_initial base owner pages=emit"initial"[base;owner];space_initial base owner pages
 let space_fork base owner low high pages parent=emit"fork"[base;owner;low;high];space_fork base owner low high pages parent
end
module Guest=struct
 exception Fault
 type space={lo:int;hi:int;delta:int;page:int->int;cow_lo:int;cow_hi:int}
 let high_base=0x100000000
 let next_root=ref 7 and readonly_root=ref 13
 let space_new a b c=emit"root"[a;b;c];!next_root
 let space_new_ro a b c low high=emit"readonly"[a;b;c;low;high];!readonly_root
 let raw_memmove destination source length=emit"copy"[destination;source;length]
end
module Mem=struct let lo=0x1000 let hi=ref 0x9000
 let next_alloc=ref(Some 0x5000)
 let alloc ?align length=emit"alloc"[Option.value ~default:0 align;length];!next_alloc
 let release address length=emit"release"[address;length] end
module Process=struct
 type 'h process_state={proc_pid:int;proc_space:int;proc_owned_space:((int*int)*int)option;proc_hvm:'h option;proc_gspace:Guest.space option}
 let with_space state root=emit"set_root"[root];{state with proc_space=root}
 let with_owned_space state owned=emit"set_owned"[];{state with proc_owned_space=owned}
 let with_hvm state high=emit"set_high"[];{state with proc_hvm=high}
 let with_gspace state window=emit"set_window"[];{state with proc_gspace=window}
end
type proc={mutable process_state:hvm Process.process_state}
and hvm={mutable high_state:(int,int)Hashtbl.t Memory.space_state}
let hvm_page p address=emit"page"[p.process_state.Process.proc_pid;p.process_state.Process.proc_space;address];p.process_state.Process.proc_space lxor address
let ensure_hvm p =
  match Memory.space_prepare p.process_state.Process.proc_hvm p.process_state.Process.proc_space with
  | Memory.Space_ready h -> h
  | plan ->
      (match plan with
      | Memory.Space_new_root ->
          let root = Guest.space_new 0 0 0 in
          if not (Memory.space_valid root) then raise Guest.Fault;
          p.process_state <- Process.with_space p.process_state root;
          p.process_state <- Process.with_owned_space p.process_state (Some ((root,0),0))
      | Memory.Space_existing_root -> ()
      | Memory.Space_ready _ -> assert false);
      let h = {high_state=Memory.space_initial Guest.high_base p.process_state.Process.proc_pid (Hashtbl.create 1024)} in
      p.process_state <- Process.with_hvm p.process_state (Some h);
      let lo,hi,delta = match p.process_state.Process.proc_gspace with Some g -> g.lo,g.hi,g.delta | None -> 0,0,0 in
      p.process_state <- Process.with_gspace p.process_state (Some {Guest.lo;hi;delta;page=hvm_page p;cow_lo=0;cow_hi=0});
      h

(* A fork child (clone without CLONE_VM): guest memory read-only in its page
   table, copied page by page on write, so that what it does before execve
   (musl's fork-child bookkeeping, pre_exec hooks, Rust setting `environ`
   to the child's envp) never reaches the parent, whose other threads keep
   running.  A parent with high memory (big reservations) lends its high
   pages too: the child copies each one when it first touches it. *)
let rec make_cow_child ~(parent : proc) p =
  match parent.process_state.Process.proc_gspace with
  | Some g when g.Guest.lo < g.Guest.hi -> make_window_child ~parent p g
  | _ -> make_plain_child ~parent p

(* A parent with a private window (a remapped fixed-address image) lends the
   child a copy of the window, taken now, and copy-on-write views of the rest
   of guest memory.  The stack-only fallback let the child's writes outside
   the window (glibc's allocator state, for one) reach the parent. *)
and make_window_child ~(parent : proc) p (g : Guest.space) =
  let low=Mem.lo and high= !Mem.hi in
  let length=g.Guest.hi-g.Guest.lo in
  match Mem.alloc ~align:4096 length with
  | None -> false
  | Some copy ->
    Guest.raw_memmove copy (g.Guest.lo+g.Guest.delta) length;
    let root=Guest.space_new_ro g.Guest.lo g.Guest.hi copy low high in
    if not (Memory.space_valid root) then (Mem.release copy length; false) else begin
      p.process_state <- Process.with_space p.process_state root;
      p.process_state <- Process.with_owned_space p.process_state (Some ((root,copy),length));
      let parent_state=Option.map (fun h -> h.high_state) parent.process_state.Process.proc_hvm in
      let h={high_state=Memory.space_fork Guest.high_base p.process_state.Process.proc_pid low high (Hashtbl.create 64) parent_state} in
      p.process_state <- Process.with_hvm p.process_state (Some h);
      p.process_state <- Process.with_gspace p.process_state (Some {Guest.lo=g.Guest.lo;hi=g.Guest.hi;delta=copy-g.Guest.lo;page=hvm_page p;cow_lo=low;cow_hi=high});
      true
    end

and make_plain_child ~(parent : proc) p =
  let low=Mem.lo and high= !Mem.hi in
  let root=Guest.space_new_ro 0 0 0 low high in
  if not (Memory.space_valid root) then false else begin
    p.process_state <- Process.with_space p.process_state root;
    p.process_state <- Process.with_owned_space p.process_state (Some ((root,0),0));
    let parent_state=Option.map (fun h -> h.high_state) parent.process_state.Process.proc_hvm in
    let h={high_state=Memory.space_fork Guest.high_base p.process_state.Process.proc_pid low high (Hashtbl.create 64) parent_state} in
    p.process_state <- Process.with_hvm p.process_state (Some h);
    p.process_state <- Process.with_gspace p.process_state (Some {Guest.lo=0;hi=0;delta=0;page=hvm_page p;cow_lo=low;cow_hi=high});
    true
  end

(* End frozen production bodies. *)
