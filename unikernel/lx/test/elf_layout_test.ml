let old_u16 s o = String.get_uint16_le s o
let old_u32 s o = Int32.to_int (String.get_int32_le s o) land 0xffffffff
let old_u64 s o = Int64.to_int (String.get_int64_le s o)
let observe f s o = try Ok (f s o) with Invalid_argument text -> Error text

let () =
 let maps = [7, 8192; min_int, max_int] in
 let fixed = [14, 4096, true; max_int, 0, false] in
 let view : _ Elf_load.image = {
   image_entry = max_int; image_prog_entry = min_int; image_phdr = 0; image_phnum = 4;
   image_interp_base = 998; image_break = 1024; image_maps = maps; image_fixed = fixed
 } in
 let public = Elf_layout.copy_image view in
 assert (public.maps == maps && public.fixed == fixed);
 assert ((public.entry,public.prog_entry,public.phdr,public.phnum,public.interp_base,public.brk) =
         (max_int,min_int,0,4,998,1024));
 let inputs = [""; "\000\000"; "\255\255\255\255\255\255\255\255";
               "\017\016\134\000\255\195\192\255\000";
               String.init 256 Char.chr] in
 List.iter (fun text ->
  List.iter (fun (old, fresh) ->
    for offset = -1 to String.length text + 1 do
      assert (observe old text offset = observe fresh text offset)
    done;
    List.iter (fun offset -> assert (observe old text offset = observe fresh text offset)) [min_int; max_int]
  ) [old_u16,Elf_layout.u16; old_u32,Elf_layout.u32; old_u64,Elf_layout.u64]
 ) inputs;
 print_endline "PASS: the ELF public layout preserves raw lists, integer widths and exact faults."
