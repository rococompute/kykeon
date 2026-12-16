(* The VFS test runtime supplies its own in-memory Blk device. *)
include Disk_read_diagnostics.Make (Blk)
