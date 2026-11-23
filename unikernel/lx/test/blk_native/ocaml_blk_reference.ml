(* Frozen4657d2b Blk; primitive namespaces only are observed. *)
module Cstruct=Blk_test_trace.Cstruct
module Hashtbl=Blk_test_trace.Hashtbl
module Bytes=Blk_test_trace.Bytes
module Guest=Blk_test_trace.Guest
(* Byte-addressed reads from the rootfs block device, with a small chunk
   cache.  The device itself is abstracted as [read_sectors] so that this
   library does not depend on a particular Mirage_block implementation. *)

type t = {
  sector : int;
  size : int;
  read_sectors : int -> Cstruct.t -> unit Lwt.t; (* sector index, buffer *)
  cache : (int, Cstruct.t) Hashtbl.t;
  mutable order : int list; (* most recent first *)
}

let chunk = 256 * 1024
let max_cached = 64

let v ~sector ~size read_sectors =
  { sector; size; read_sectors; cache = Hashtbl.create 64; order = [] }

let load t idx =
  match Hashtbl.find_opt t.cache idx with
  | Some c -> Lwt.return c
  | None ->
      let off = idx * chunk in
      let len = min chunk (t.size - off) in
      let len = (len + t.sector - 1) / t.sector * t.sector in
      let buf = Cstruct.create len in
      Lwt.bind (t.read_sectors (off / t.sector) buf) (fun () ->
          Hashtbl.replace t.cache idx buf;
          t.order <- idx :: t.order;
          if List.length t.order > max_cached then begin
            let rec split n = function
              | [] -> ([], [])
              | x :: r when n > 0 ->
                  let a, b = split (n - 1) r in
                  (x :: a, b)
              | l -> ([], l)
            in
            let keep, drop = split max_cached t.order in
            List.iter (Hashtbl.remove t.cache) drop;
            t.order <- keep
          end;
          Lwt.return buf)

(* Call [f chunk_buf off_in_chunk len dst_off] for each piece of [off,len). *)
let iter t off len f =
  let open Lwt.Infix in
  let rec go off len dst =
    if len <= 0 then Lwt.return_unit
    else
      let idx = off / chunk and o = off mod chunk in
      let n = min len (chunk - o) in
      load t idx >>= fun c ->
      f c o n dst;
      go (off + n) (len - n) (dst + n)
  in
  go off len 0

let read_string t off len =
  let b = Bytes.create len in
  Lwt.map
    (fun () -> Bytes.unsafe_to_string b)
    (iter t off len (fun c o n dst -> Cstruct.blit_to_bytes c o b dst n))

(* Large sequential reads straight into guest memory, bypassing the cache. *)
let read_into_guest t off len addr =
  let open Lwt.Infix in
  let big = 4 * 1024 * 1024 in
  let rec go off len addr =
    if len <= 0 then Lwt.return_unit
    else if off mod t.sector = 0 && len >= big then begin
      let buf = Cstruct.create big in
      t.read_sectors (off / t.sector) buf >>= fun () ->
      Guest.poke_cstruct addr buf;
      go (off + big) (len - big) (addr + big)
    end
    else
      let n = min len (chunk - (off mod chunk)) in
      load t (off / chunk) >>= fun c ->
      Guest.poke_cstruct addr (Cstruct.sub c (off mod chunk) n);
      go (off + n) (len - n) (addr + n)
  in
  go off len addr
