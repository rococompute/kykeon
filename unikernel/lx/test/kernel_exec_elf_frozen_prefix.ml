open Kernel_proc_layout.Layout
module Actual_elf = Elf
module Actual_vfs = Vfs

let events = ref []
let note value = events := value :: !events
let input = Actual_vfs.new_file "original input"
let interpreter = Actual_vfs.new_file "original interpreter"
let interpreter_path = Bytes.to_string (Bytes.of_string "/lib/ld-kykeon.so")
let loaded : Elf_layout.Layout.image = {
  entry=0x2180;prog_entry=0x1080;phdr=0x8100;phnum=2;
  interp_base=0x2000;brk=0x9000;maps=[0x1000,0x1000];fixed=[0x9000,4096,false]
}
let next_image = ref (Lwt.return loaded)
let active_claim = ref None
let last_resolve = ref None
let last_stack : (Elf_layout.Layout.image * string list * string list * string) option ref = ref None
let last_input : Actual_vfs.node option ref = ref None
let fail_loader = ref None
let fail_claim = ref None
let layout = ref (0x20f0,(0x2000,4096))

let claim : Actual_elf.claim = fun ~ino segments ->
  note ("claim " ^ string_of_int ino);
  assert (segments == loaded.fixed);
  `Fresh

module Vfs = struct
  let lookup ?follow ~cwd path =
    assert (follow = None && cwd = "/" && path == interpreter_path);
    note "resolve";
    Some interpreter
end

module Elf = struct
  let load ?(claim : Actual_elf.claim option) ~resolve node =
    note "load";
    last_input := Some node;
    (match !fail_loader with Some error -> raise error | None -> ());
    last_resolve := Some resolve;
    active_claim := claim;
    assert (Option.get (resolve interpreter_path) == interpreter);
    ignore (Option.get claim ~ino:17 loaded.fixed);
    !next_image

  let setup_stack image ~argv ~envp ~execfn =
    note "stack";
    last_stack := Some (image,argv,envp,execfn);
    !layout
end

let claim_fixed p =
  note ("claim_factory " ^ string_of_int p.process_state.Kernel_process.proc_pid);
  (match !fail_claim with Some error -> raise error | None -> ());
  claim

let add_map = ()
let select load _ stack = load,stack
let providers =
  select
