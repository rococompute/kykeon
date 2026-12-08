open Kernel_proc_layout.Layout
module O = Kernel_exec_elf_frozen

let require message passed = if not passed then failwith message
let observed () =
  let values = List.rev !(O.events) in
  O.events := [];
  values

let checked () =
  Kernel_exec_elf.providers O.Elf.load O.Vfs.lookup O.Elf.setup_stack O.claim_fixed

let through_provider make () =
  let load,stack = make () in
  let unused _ = failwith "unexpected exec primitive" in
  let search = Kernel_exec_provider.search_effects (fun _ _ -> None) O.Actual_vfs.normalize in
  let effects = Kernel_exec_provider.make search 0 0 0 0 unused unused unused unused
    unused unused unused unused load unused stack unused unused unused unused unused unused in
  Kernel_exec.NativeBindings.(effects.load,effects.stack)

let[@inline never] complete_partial_stack stack full =
  let value = Bytes.to_string (Bytes.of_string "borrowed argv") in
  let weak = Weak.create 1 in
  Weak.set weak 0 (Some value);
  let partial = stack O.loaded [value] in
  Gc.full_major ();
  require "partial stack retains original argv" (Weak.check weak 0);
  ignore (partial [] full);
  O.last_stack := None;
  weak

let check make =
  let owner = {process_state=Kernel_process.initial 16 None (Hashtbl.create 2) (Hashtbl.create 2)} in
  let load,stack = make () in
  require "providers assemble without invoking raw leaves" (observed ()=[]);
  let loading = load owner in
  require "loading waits for the original full application" (observed ()=[]);
  owner.process_state <- {owner.process_state with Kernel_process.proc_pid=23};
  let image,wake = Lwt.wait () in
  O.next_image := image;
  require "loader returns original pending promise" (loading O.input == image);
  require "claim, loader, interpreter and segment callbacks keep original order"
    (observed ()=["claim_factory 23";"load";"resolve";"claim 17"]);
  require "borrowed node, claim and resolver preserved"
    (Option.get !(O.last_input)==O.input && Option.get !(O.active_claim)==O.claim &&
     Option.get ((Option.get !(O.last_resolve)) O.interpreter_path)==O.interpreter);
  ignore (observed ());
  Lwt.wakeup wake O.loaded;
  require "promise wakes with original loaded ELF"
    (match Lwt.state image with Lwt.Return actual -> actual==O.loaded | _ -> false);
  let fault = Failure "failed claim construction" in
  O.fail_claim := Some fault;
  require "claim fault precedes loader entry"
    ((try ignore (loading O.input); false with error -> error==fault) &&
     observed ()=["claim_factory 23"]);
  O.fail_claim := None;
  O.fail_loader := Some fault;
  require "synchronous load fault keeps exact phase and identity"
    ((try ignore (loading O.input); false with error -> error==fault) &&
     observed ()=["claim_factory 23";"load"]);
  O.fail_loader := None;
  let rejected = Lwt.fail fault in
  O.next_image := rejected;
  require "rejected load promise stays raw" (loading O.input==rejected);
  let cancel,_ = Lwt.task () in
  O.next_image := cancel;
  Lwt.cancel (loading O.input);
  require "cancelling cancels the original loader promise"
    (match Lwt.state cancel with Lwt.Fail Lwt.Canceled -> true | _ -> false);
  ignore (observed ());
  let argv=["native argv"] and env=["FOO=BAR"] and full=Bytes.to_string (Bytes.of_string "/program") in
  let ready = stack O.loaded argv env in
  require "stack waits for execfn" (observed ()=[]);
  let result = ready full in
  let img,actual_argv,actual_env,actual_full = Option.get !(O.last_stack) in
  require "stack labels preserve borrowed arguments and original return tuple"
    (img==O.loaded && actual_argv==argv && actual_env==env && full==actual_full &&
     result== !(O.layout) && observed ()=["stack"]);
  O.last_stack := None;
  let weak = complete_partial_stack stack full in
  Gc.full_major ();
  require "completed stack releases original argv" (not (Weak.check weak 0));
  ignore (observed ())

let () =
  check (through_provider (fun () -> O.providers));
  check (through_provider checked);
  print_endline "PASS: checked ELF exec labels preserve real claims, path/argv/env aliases, faults and promise phases."
