(* Populate the VFS from a ustar/pax tar image on the block device.  Regular
   file contents are not read: the VFS points at their byte range. *)

open Lwt.Infix

let octal = Tar_fields_adapter.octal
let cstr = Tar_fields_adapter.cstr
let pax = Tar_fields_adapter.pax

let load (d : Blk.t) =
  let fields={Tar_load.native_length=String.length;native_sub=String.sub;native_index=String.index_opt;
    native_index_from=String.index_from_opt;native_map=String.map;native_trim=String.trim;native_int=int_of_string}in
  Tar_load_adapter.load_with {
    Tar_load_adapter.native={Tar_load.native_fields=fields;native_byte=(fun text offset->text.[offset]);
      native_make=String.make;native_float=float_of_int};
    size=(fun device->device.Blk.size);read=Blk.read_string;
    normalize=(fun path->Vfs.normalize ~cwd:"/" path);
    protect=(fun body->try body()with Vfs.Err _->());
    mkdir=Vfs.mkdir_p;mode=(fun node mode->node.Vfs.mode<-mode);
    make=(fun kind mode->Vfs.mk(match kind with
      |Tar_load.Kind_symlink target->Symlink target
      |Tar_load.Kind_file(off,size)->File{data=Disk{off;size}})mode);
    mtime=(fun node time->node.Vfs.mtime<-time);
    lookup=(fun path->Vfs.lookup ~cwd:"/" path);install=Vfs.install;
  }d
