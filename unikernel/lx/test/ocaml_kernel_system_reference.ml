(* Frozen time/system-info syscall arms from 0cdb99a. Native primitive
   wrappers alone expose order/faults; original bodies/callbacks are intact. *)
open Lwt.Infix
module Dispatch=Kernel_syscall
exception Fault
let context=Lwt.new_key()
let events=ref[]and count=ref 0 and fault=ref None and fault_kind=ref 0
let emit event=events:=(Printf.sprintf"%d:%s"(Option.value ~default:(-1)(Lwt.get context))event)::!events;
 let n= !count in incr count;if Some n= !fault then match !fault_kind with 0->failwith"system injected"|1->invalid_arg"system injected"|_->raise Fault
let arguments=ref[|0;32;64;96;128;160|]and mutate=ref false
let arg index=let value=(!arguments).(index)in emit(Printf.sprintf"arg:%d:%d"index value);if !mutate then(!arguments).(index)<-value+1;value
let real=ref 0. and clocks=ref[]and now=ref 0 and duration=ref None and free=ref 123
let last_random=ref""
let random_override:(int->string)option ref=ref None
let bits value=Int64.to_string(Int64.bits_of_float value)
let int_of_float value=emit("to_int:"^bits value);Stdlib.int_of_float value
module Float=struct let of_int value=emit("to_float:"^string_of_int value);Float.of_int value end
let real_s()=emit("real:"^bits !real);!real
let mono_ns()=let value=match !clocks with []-> !now|value::rest->clocks:=rest;value in emit("clock:"^string_of_int value);value
let ts_ns address=emit("timespec:"^string_of_int address);!duration
let write_ts address value=emit(Printf.sprintf"write_ts:%d:%d"address value)
module Guest=struct
 let set_u64 address value=emit(Printf.sprintf"write64:%d:%d"address value)
 let set_u32 address value=emit(Printf.sprintf"write32:%d:%d"address value)
 let memset address byte length=emit(Printf.sprintf"zero:%d:%d:%d"address byte length)
 let poke address data=emit(Printf.sprintf"poke:%d:%d:%b"address(String.length data)(data== !last_random))
end
module Mem=struct let total_free()=emit("free:"^string_of_int !free);!free end
module Mirage_crypto_rng=struct let generate length=emit("random:"^string_of_int length);
 (* Harness bound models a failing RNG primitive; production has no quota. *)
 let value=match !random_override with Some generate->generate length|None->if length<0||length>4096 then invalid_arg"fake RNG length"else String.make length 'r'in last_random:=value;value end
let uname_buf address=emit("uname:"^string_of_int address)
let wait:(int->[ `Ok of unit|`Dead|`Intr|`Timeout ]Lwt.t)ref=ref(fun _->Lwt.return`Timeout)
let wait_until ~deadline _thread condition=emit("wait:"^string_of_int deadline);assert(condition()=None);(!wait)deadline
let pause_effect:(unit->unit Lwt.t)ref=ref Lwt.pause
module Raw_lwt=Lwt
module Lwt=struct include Lwt let pause()=emit"pause";(!pause_effect)() end
let ret=Lwt.return
let eintr=4 and efault=14
let syscall th a kind=match kind with
  (* --- time --- *)
  | Dispatch.Sys_clock_gettime ->
      let ns = match a 0 with 0 | 8 | 11 | 5 -> int_of_float (real_s () *. 1e9) | _ -> mono_ns () in
      write_ts (a 1) ns;
      ret 0
  | Dispatch.Sys_clock_getres -> if a 1 <> 0 then write_ts (a 1) 1; ret 0
  | Dispatch.Sys_gettimeofday ->
      let t = real_s () in
      if a 0 <> 0 then (Guest.set_u64 (a 0) (int_of_float t); Guest.set_u64 (a 0 + 8) (int_of_float ((t -. Float.of_int (int_of_float t)) *. 1e6)));
      ret 0
  | Dispatch.Sys_nanosleep -> (
      match ts_ns (a 0) with
      | Some t -> wait_until ~deadline:(mono_ns () + t) th (fun () -> None) >|= (function `Intr -> -eintr | _ -> 0)
      | None -> ret (-efault))
  | Dispatch.Sys_clock_nanosleep -> (
      match ts_ns (a 2) with
      | Some t ->
          let rel = if a 1 land 1 <> 0 then (if a 0 = 1 || a 0 = 4 || a 0 = 7 then t - mono_ns () else t - int_of_float (real_s () *. 1e9)) else t in
          wait_until ~deadline:(mono_ns () + rel) th (fun () -> None) >|= (function `Intr -> -eintr | _ -> 0)
      | None -> ret (-efault))
  | Dispatch.Sys_yield -> Lwt.pause () >|= fun () -> 0
  | Dispatch.Sys_affinity -> Guest.memset (a 2) 0 (min (a 1) 128); Guest.set_u64 (a 2) 1; ret 8
  (* --- system info --- *)
  | Dispatch.Sys_uname -> uname_buf (a 0); ret 0
  | Dispatch.Sys_getlimit legacy_limit ->
      let res, out = if legacy_limit then (a 0, a 1) else (a 1, a 3) in
      if out <> 0 then begin
        let cur, max = match res with 3 -> (8 lsl 20, -1) | 7 -> (4096, 4096) | _ -> (-1, -1) in
        Guest.set_u64 out cur; Guest.set_u64 (out + 8) max
      end;
      ret 0
  | Dispatch.Sys_getusage -> Guest.memset (a 1) 0 144; ret 0
  | Dispatch.Sys_times -> if a 0 <> 0 then Guest.memset (a 0) 0 32; ret (mono_ns () / 10_000_000)
  | Dispatch.Sys_sysinfo ->
      let b = a 0 in
      Guest.memset b 0 112;
      Guest.set_u64 b (mono_ns () / 1_000_000_000);
      Guest.set_u64 (b + 32) 3_221_225_472;
      Guest.set_u64 (b + 40) (Mem.total_free ());
      Guest.set_u32 (b + 104) 1;
      ret 0
  | Dispatch.Sys_getrandom -> Guest.poke (a 0) (Mirage_crypto_rng.generate (a 1)); ret (a 1)
  |_->invalid_arg"unsupported frozen system call"
