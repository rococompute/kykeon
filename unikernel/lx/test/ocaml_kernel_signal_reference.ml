(* Signal implementation at 42cb8c8; only primitive/state effect logging is
   injected. Frames use a sparse byte store; contexts are opaque registers. *)
module Guest = struct
  exception Fault
  type event = [ `Get of int * int | `Set of int * int * int | `Read32 of int | `Read64 of int
    | `Zero of int * int | `Store32 of int * int | `Store64 of int * int
    | `Copy of int * int * int | `Mask of int | `Reset of int | `Pending of int list
    | `Lookup of int | `Exit of int ]
  let events : event list ref = ref []
  let failure = ref None
  let index = ref 0
  let memory : (int, int) Hashtbl.t = Hashtbl.create 2048
  let registers = Array.make 37 0
  let r_sp = 31 and r_pc = 32 and r_pstate = 33
  let emit event =
    events := event :: !events; let current = !index in incr index;
    if Some current = !failure then raise Fault
  let byte a = Option.value (Hashtbl.find_opt memory a) ~default:0
  let bytes a n = String.init n (fun i -> Char.chr (byte (a+i)))
  let put a value = String.iteri (fun i c -> Hashtbl.replace memory (a+i) (Char.code c)) value
  let word a width =
    let b = Bytes.make 8 '\000' in
    for i=0 to width-1 do Bytes.set b i (Char.chr (byte (a+i))) done;
    Int64.to_int (Bytes.get_int64_le b 0)
  let store a value width =
    let b = Bytes.make 8 '\000' in Bytes.set_int64_le b 0 (Int64.of_int value);
    put a (Bytes.sub_string b 0 width)
  let get context i = emit (`Get (context,i)); registers.(i)
  let set context i value = emit (`Set (context,i,value)); registers.(i) <- value
  let get_u32 a = emit (`Read32 a); word a 4
  let get_u64 a = emit (`Read64 a); word a 8
  let set_u32 a value = emit (`Store32 (a,value)); store a value 4
  let set_u64 a value = emit (`Store64 (a,value)); store a value 8
  let memset a value size = emit (`Zero (a,size)); put a (String.make size (Char.chr value))
  let memmove destination source size = emit (`Copy (destination,source,size)); put destination (bytes source size)
end

type proc = { sigact : (int,string) Hashtbl.t; sigreturn_pc : int; mutable exited : int option }
type thread = { ctx : int; proc : proc; mutable altstack : int*int*int; mutable sigmask : int; mutable pending : int list }
let lookup p number = Guest.emit (`Lookup number); Hashtbl.find_opt p.sigact number
let remove_action p number = Guest.emit (`Reset number); Hashtbl.remove p.sigact number
let set_mask th value = Guest.emit (`Mask value); th.sigmask <- value
let set_pending th numbers = Guest.emit (`Pending numbers); th.pending <- numbers
let proc_exit p status = Guest.emit (`Exit status); p.exited <- Some status

let sa_onstack = 0x08000000 and sa_restorer = 0x04000000 and sa_nodefer = 0x40000000
and sa_resethand = 0x80000000

let sigaction p signo =
  match lookup p signo with
  | None -> (0, 0, 0, 0)
  | Some s ->
      let g o = Int64.to_int (String.get_int64_le s o) in
      (g 0, g 8, g 16, g 24)

let uc_off = 128 (* ucontext within the frame *)
let mc_off = uc_off + 176 (* sigcontext within the frame *)
let fp_off = mc_off + 288 (* fpsimd_context *)
let frame_size = 1184

(* Returns false when the signal has no handler (caller applies the default). *)
let deliver th signo ~code ~addr =
  let p = th.proc in
  let handler, flags, restorer, mask = sigaction p signo in
  if handler = 0 || handler = 1 then false
  else begin
    let r i = Guest.get th.ctx i in
    let ss_sp, ss_flags, ss_size = th.altstack in
    let sp = r Guest.r_sp in
    let on_alt = ss_flags land 2 = 0 && ss_size > 0 && sp >= ss_sp && sp < ss_sp + ss_size in
    let top =
      if flags land sa_onstack <> 0 && ss_flags land 2 = 0 && ss_size > 0 && not on_alt then ss_sp + ss_size
      else sp
    in
    let f = (top - frame_size) land lnot 15 in
    Guest.memset f 0 frame_size;
    (* siginfo *)
    Guest.set_u32 f signo;
    Guest.set_u32 (f + 8) code;
    Guest.set_u64 (f + 16) addr;
    (* ucontext *)
    Guest.set_u64 (f + uc_off + 16) ss_sp;
    Guest.set_u32 (f + uc_off + 24) (if on_alt then 1 else ss_flags);
    Guest.set_u64 (f + uc_off + 32) ss_size;
    Guest.set_u64 (f + uc_off + 40) th.sigmask;
    (* sigcontext *)
    Guest.set_u64 (f + mc_off) addr;
    for i = 0 to 30 do Guest.set_u64 (f + mc_off + 8 + (8 * i)) (r i) done;
    Guest.set_u64 (f + mc_off + 256) sp;
    Guest.set_u64 (f + mc_off + 264) (r Guest.r_pc);
    Guest.set_u64 (f + mc_off + 272) (r Guest.r_pstate);
    (* fpsimd_context: magic, size, fpsr, fpcr, v0..v31 *)
    Guest.set_u32 (f + fp_off) 0x46508001;
    Guest.set_u32 (f + fp_off + 4) 528;
    Guest.set_u32 (f + fp_off + 8) (r 36);
    Guest.set_u32 (f + fp_off + 12) (r 35);
    Guest.memmove (f + fp_off + 16) (th.ctx + 320) 512;
    (* frame record for unwinders *)
    let fr = f + frame_size - 16 in
    Guest.set_u64 fr (r 29);
    Guest.set_u64 (fr + 8) (r Guest.r_pc);
    set_mask th (th.sigmask lor mask lor (if flags land sa_nodefer = 0 then 1 lsl (signo - 1) else 0));
    if flags land sa_resethand <> 0 then remove_action p signo;
    Guest.set th.ctx 0 signo;
    Guest.set th.ctx 1 f;
    Guest.set th.ctx 2 (f + uc_off);
    Guest.set th.ctx 29 fr;
    Guest.set th.ctx 30 (if flags land sa_restorer <> 0 then restorer else p.sigreturn_pc);
    Guest.set th.ctx Guest.r_sp f;
    Guest.set th.ctx Guest.r_pc handler;
    true
  end

let sigreturn th =
  let f = Guest.get th.ctx Guest.r_sp in
  for i = 0 to 30 do Guest.set th.ctx i (Guest.get_u64 (f + mc_off + 8 + (8 * i))) done;
  Guest.set th.ctx Guest.r_sp (Guest.get_u64 (f + mc_off + 256));
  Guest.set th.ctx Guest.r_pc (Guest.get_u64 (f + mc_off + 264));
  Guest.set th.ctx Guest.r_pstate ((Guest.get_u64 (f + mc_off + 272) land 0xf0000000) lor 0x3c4);
  if Guest.get_u32 (f + fp_off) = 0x46508001 then begin
    Guest.set th.ctx 36 (Guest.get_u32 (f + fp_off + 8));
    Guest.set th.ctx 35 (Guest.get_u32 (f + fp_off + 12));
    Guest.memmove (th.ctx + 320) (f + fp_off + 16) 512
  end;
  set_mask th (Guest.get_u64 (f + uc_off + 40))

(* Deliver one pending, unmasked asynchronous signal, if any. *)
let deliver_pending th =
  match List.find_opt (fun s -> th.sigmask land (1 lsl (s - 1)) = 0 || s = 9) th.pending with
  | None -> ()
  | Some s ->
      set_pending th (List.filter (( <> ) s) th.pending);
      if not (deliver th s ~code:(-6) ~addr:0) then begin
        let handler, _, _, _ = sigaction th.proc s in
        (* default actions: ignore SIGCHLD/SIGWINCH/SIGURG/SIGCONT, else terminate *)
        if handler = 0 && not (List.mem s [ 17; 28; 23; 18 ]) then proc_exit th.proc s
      end


