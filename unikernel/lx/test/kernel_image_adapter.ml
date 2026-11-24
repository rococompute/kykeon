(* Shared primitive executor for image ownership and memory teardown. *)
module Make (Memory : sig
  exception Bad of string
  val raw_memmove : int -> int -> int -> unit
  val space_new : int -> int -> int -> int
  val space_free : int -> unit
end) = struct
  type 'f effects = {
    lookup : int -> 'f option;
    snapshot : 'f -> Kernel_image.image_state;
    spans : unit -> (int * int) list;
    is_free : int -> int -> bool;
    allocate : int -> int option;
    release : int -> int -> unit;
    reserve : int -> int -> bool;
    holes : int -> int -> (int * int) list;
    refs : 'f -> int -> unit;
    remove : int -> unit;
    register : int -> int -> int -> (int * int * bool) list -> unit;
    add_fixed : int -> unit;
    clear_fixed : unit -> unit;
    add_maps : (int * int) list -> unit;
    clear_maps : unit -> unit;
    space : int -> unit;
    window : int -> int -> int -> unit;
    clear_window : unit -> unit;
    owned : int -> int -> int -> unit;
    clear_owned : unit -> unit;
    clear_high : unit -> unit;
    log_shared : int -> int -> int -> int -> unit;
    log_private : int -> int -> int -> int -> unit;
  }
  let rec perform e = function
    | Kernel_image.Image_done value -> value
    | Kernel_image.Image_bad message -> raise (Memory.Bad message)
    | Kernel_image.Image_lookup (inode, next) -> perform e (next (e.lookup inode))
    | Kernel_image.Image_snapshot (image, next) -> perform e (next (e.snapshot image))
    | Kernel_image.Image_spans next -> perform e (next (e.spans ()))
    | Kernel_image.Image_free (address, length, next) -> perform e (next (e.is_free address length))
    | Kernel_image.Image_allocate (length, next) -> perform e (next (e.allocate length))
    | Kernel_image.Image_release (address, length, next) -> e.release address length; perform e next
    | Kernel_image.Image_release_many (ranges, next) -> List.iter (fun (a,n) -> e.release a n) ranges; perform e next
    | Kernel_image.Image_reserve (address, length, next) -> perform e (next (e.reserve address length))
    | Kernel_image.Image_holes (low, high, next) -> perform e (next (e.holes low high))
    | Kernel_image.Image_new_space (low, high, private_address, next) -> perform e (next (Memory.space_new low high private_address))
    | Kernel_image.Image_free_space (space, next) -> Memory.space_free space; perform e next
    | Kernel_image.Image_copy (destination, source, length, next) -> Memory.raw_memmove destination source length; perform e next
    | Kernel_image.Image_refs (image, refs, next) -> e.refs image refs; perform e next
    | Kernel_image.Image_remove (inode, next) -> e.remove inode; perform e next
    | Kernel_image.Image_register (inode, low, high, segments, next) ->
        e.register inode low high (List.map (fun ((a,n),w) -> a,n,w) segments); perform e next
    | Kernel_image.Image_add_fixed (inode, next) -> e.add_fixed inode; perform e next
    | Kernel_image.Image_clear_fixed next -> e.clear_fixed (); perform e next
    | Kernel_image.Image_add_maps (ranges, next) -> e.add_maps ranges; perform e next
    | Kernel_image.Image_clear_maps next -> e.clear_maps (); perform e next
    | Kernel_image.Image_space (space, next) -> e.space space; perform e next
    | Kernel_image.Image_window (low, high, delta, next) -> e.window low high delta; perform e next
    | Kernel_image.Image_clear_window next -> e.clear_window (); perform e next
    | Kernel_image.Image_owned (space, private_address, length, next) -> e.owned space private_address length; perform e next
    | Kernel_image.Image_clear_owned next -> e.clear_owned (); perform e next
    | Kernel_image.Image_clear_high next -> e.clear_high (); perform e next
    | Kernel_image.Image_log_shared (length, private_address, low, high, next) -> e.log_shared length private_address low high; perform e next
    | Kernel_image.Image_log_private (low, high, length, private_address, next) -> e.log_private low high length private_address; perform e next
    | Kernel_image.Image_leave_list (inodes, next) -> perform e (Kernel_image.leave_step inodes next)
end
