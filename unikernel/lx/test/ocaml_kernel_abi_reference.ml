(* Original ABI operations at 3df0dc6, instrumented with a fake guest. *)
module Guest = struct
  exception Fault
  type event = [ `Zero of int * int * int | `U16 of int * int | `U32 of int * int
    | `U64 of int * int | `Bytes of int * string | `Read of int | `Timestamp ]
  let events : event list ref = ref []
  let failure = ref None
  let index = ref 0
  let reader = ref (fun a -> a)
  let emit event =
    events := event :: !events;
    let current = !index in incr index;
    if Some current = !failure then raise Fault
  let memset a value n = emit (`Zero (a, value, n))
  let set_u16 a value = emit (`U16 (a, value))
  let set_u32 a value = emit (`U32 (a, value))
  let set_u64 a value = emit (`U64 (a, value))
  let poke a value = emit (`Bytes (a, value))
  let get_u64 a = emit (`Read a); !reader a
  let timestamp value = emit `Timestamp; int_of_float value
end
let capture ?failure reader f =
  Guest.events := []; Guest.failure := failure; Guest.index := 0; Guest.reader := reader;
  let result = try Ok (f ()) with Guest.Fault -> Error () in
  result, List.rev !(Guest.events)

let ts_ns a = if a = 0 then None else Some ((Guest.get_u64 a * 1_000_000_000) + Guest.get_u64 (a + 8))

let write_ts a ns =
  Guest.set_u64 a (ns / 1_000_000_000);
  Guest.set_u64 (a + 8) (ns mod 1_000_000_000)

let write_stat a (mode, ino, size, mtime, rdev) =
  Guest.memset a 0 128;
  Guest.set_u64 a 0x801;
  Guest.set_u64 (a + 8) ino;
  Guest.set_u32 (a + 16) mode;
  Guest.set_u32 (a + 20) 1;
  Guest.set_u32 (a + 24) 1000;
  Guest.set_u32 (a + 28) 1000;
  Guest.set_u64 (a + 32) rdev;
  Guest.set_u64 (a + 48) size;
  Guest.set_u32 (a + 56) 4096;
  Guest.set_u64 (a + 64) ((size + 511) / 512);
  let s = Guest.timestamp mtime in
  List.iter (fun o -> Guest.set_u64 (a + o) s) [ 72; 88; 104 ]

let write_statx a (mode, ino, size, mtime, rdev) =
  Guest.memset a 0 256;
  Guest.set_u32 a 0x7ff;
  Guest.set_u32 (a + 4) 4096;
  Guest.set_u32 (a + 16) 1;
  Guest.set_u32 (a + 20) 1000;
  Guest.set_u32 (a + 24) 1000;
  Guest.set_u16 (a + 28) mode;
  Guest.set_u64 (a + 32) ino;
  Guest.set_u64 (a + 40) size;
  Guest.set_u64 (a + 48) ((size + 511) / 512);
  let s = Guest.timestamp mtime in
  List.iter (fun o -> Guest.set_u64 (a + o) s) [ 64; 80; 96; 112 ];
  Guest.set_u32 (a + 128) (rdev lsr 8);
  Guest.set_u32 (a + 132) (rdev land 0xff);
  Guest.set_u32 (a + 136) 8;
  Guest.set_u32 (a + 140) 1

let uname_buf a =
  let field i s = Guest.memset (a + (65 * i)) 0 65; Guest.poke (a + (65 * i)) s in
  List.iteri field [ "Linux"; "mirage"; "6.8.0-mirage"; "#1 SMP PREEMPT kykeon"; "aarch64"; "(none)" ]

