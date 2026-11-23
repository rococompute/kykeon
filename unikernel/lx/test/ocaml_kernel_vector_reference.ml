(* Original vector traversal and getdents packing at f991e49,
   lifted with instrumented guest/object primitives. *)
open Lwt.Infix
let ( let* ) = Lwt.bind
let ret = Lwt.return
let einval = 22
exception Fault
type event = [ `Read64 of int | `Peek of int * int | `Poke of int * string
 | `Store16 of int * int | `Store64 of int * int | `Zero of int * int * int
 | `Object_read of int * int | `Object_write of string ]
let events : event list ref = ref []
let failure = ref None
let index = ref 0
let emit event =
  events := event :: !events;
  let i = !index in incr index; if Some i = !failure then raise Fault
let reader = ref (fun _ -> raise Fault)
module Guest = struct
  let get_u64 address = emit (`Read64 address); !reader address
  let peek address length =
    emit (`Peek(address,length));
    if length > 4096 then invalid_arg "fixture peek length";
    String.init length (fun i->Char.chr ((address+i) land 255))
  let memset address value length = emit (`Zero(address,value,length))
  let set_u64 address value = emit (`Store64(address,value))
  let set_u16 address value = emit (`Store16(address,value))
  let poke address bytes = emit (`Poke(address,bytes))
end
let trace=ref false
module Log = struct let info _ = () end
type process = {pid:int}
let p={pid=1}
let a _=2
module Vfs = struct
  type node = {ino:int;dtype:int}
  let dtype n = n.dtype
end
let vector_io write_mode iov cnt read write =
          let rec go i acc =
            if i >= cnt then ret acc
            else
              let base = Guest.get_u64 (iov + (16 * i)) and len = Guest.get_u64 (iov + (16 * i) + 8) in
              if len = 0 then go (i + 1) acc
              else
                let* r =
                  if (not write_mode) then read base len
                  else begin
                    let data = Guest.peek base len in
                    if !trace && a 0 = 2 then Log.info (fun m -> m "[%d] stderr: %S" p.pid (String.sub data 0 (min 400 len)));
                    write data
                  end
                in
                if r < 0 then ret (if acc > 0 then acc else r)
                else if r < len then ret (acc + r)
                else go (i + 1) (acc + r)
          in
          if write_mode then begin
            (* gather into one write so that tty output stays atomic *)
            let b = Buffer.create 256 in
            for i = 0 to cnt - 1 do
              let base = Guest.get_u64 (iov + (16 * i)) and len = Guest.get_u64 (iov + (16 * i) + 8) in
              if len > 0 then Buffer.add_string b (Guest.peek base len)
            done;
            write (Buffer.contents b)
          end
          else go 0 0
let directory ents position buf cap =
          let off = ref 0 in
          let rec go () =
            if !position < Array.length ents then begin
              let name, node = ents.(!position) in
              let reclen = (19 + String.length name + 1 + 7) land lnot 7 in
              if !off + reclen <= cap then begin
                let e = buf + !off in
                Guest.memset e 0 reclen;
                Guest.set_u64 e node.Vfs.ino;
                Guest.set_u64 (e + 8) (!position + 1);
                Guest.set_u16 (e + 16) reclen;
                Guest.poke (e + 18) (String.make 1 (Char.chr (Vfs.dtype node)));
                Guest.poke (e + 19) name;
                off := !off + reclen;
                position := !position + 1;
                go ()
              end
            end
          in
          go ();
          ret (if !off = 0 && !position < Array.length ents then -einval else !off)
