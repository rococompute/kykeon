module Frozen = struct
  let unknown step = Logs.warn (fun m -> m "driver: unknown step %S" step)
  let missing dir = Logs.warn (fun m -> m "--jj-init %s: no /usr/bin/jj" dir)
  let failed dir rc error =
    Logs.warn (fun m -> m "--jj-init %s: jj exited %d: %s" dir rc (String.trim error))
  let ready dir start =
    Logs.info (fun m -> m "jj repository at %s (%.2fs)" dir
      (float_of_int (Lx.Kernel.mono_ns () - start) /. 1e9))
  let summary n size ending =
    Logs.info (fun m -> m "rootfs: %d entries, %d MiB; guest memory %#x-%#x (%d MiB free); unikernel ends at %#x"
      n (size lsr 20) Lx.Mem.lo !Lx.Mem.hi (Lx.Mem.total_free () lsr 20) ending)
  let exec argv = Logs.info (fun m -> m "exec %s" (String.concat " " argv))
  let exited code dt =
    Logs.info (fun m -> m "agent exited with status %d after %.2fs and %d system calls"
      code dt !Lx.Kernel.syscalls)
  let timeout dt = Logs.info (fun m -> m "timeout after %.2fs and %d system calls" dt !Lx.Kernel.syscalls)
  let checkpoint error = Logs.err (fun m -> m "workspace checkpoint failed: %s" (Printexc.to_string error))
  let dump path text = Logs.info (fun m -> m "----- dump %s (%d bytes) -----" path (String.length text))
  let absent path = Logs.info (fun m -> m "dump %s: nothing there" path)
end

module type Reporter = module type of Frozen

let observe (module R : Reporter) level =
  Lx.events := [];
  Lx.Mem.hi := 0x800000;
  let messages = ref [] in
  let report _ severity ~over k message =
    message (fun ?header ?tags:_ fmt ->
      Format.kasprintf (fun text ->
        messages := (severity,header,text) :: !messages;
        Lx.note "reported";
        over ();
        k ()) fmt) in
  Logs.set_reporter {Logs.report};
  Logs.set_level level;
  R.unknown "quote: \" and \n";
  R.missing "/home/user";
  R.failed "/home/user" 17 "  stderr \n";
  R.ready "/home/user" 1_000_000_000;
  R.summary 29 0x880000 0xc00000;
  R.exec ["cli";"two words";""];
  R.exited (-7) 2.125;
  R.timeout nan;
  R.checkpoint (Failure "fixture");
  R.dump "/tmp/example" "abc\000def";
  R.absent "/missing";
  List.rev !messages,List.rev !Lx.events,!Lx.Mem.hi

let () =
  List.iter (fun level ->
    let baseline = observe (module Frozen) level in
    let candidate = observe (module Boot_outer_logging) level in
    if baseline <> candidate then failwith "Outer boot logging messages or lazy provider events differ")
    [None;Some Logs.Error;Some Logs.Warning;Some Logs.Info];
  print_endline "PASS: outer boot severity, exact rendered messages and lazy clock/memory provider order"
