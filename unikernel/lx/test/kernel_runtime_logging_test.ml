module O = Kernel_proc_layout.Layout
module S = Kernel_runtime_logging

let () =
  let owner : O.proc =
    { process_state = Kernel_process.initial 211 None (Hashtbl.create 4) (Hashtbl.create 4) } in
  let thread : O.thread =
    { tid = 888; proc = owner; ctx = 100; alive = true; clear_tid = 0;
      sigmask = 0; altstack = (0,2,0); pending = []; interrupt = None } in
  let observed = ref [] and messages = ref [] in
  let read th reg = assert (thread == th); observed := reg :: !observed; th.ctx + reg in
  let log body = body (fun ?header:_ ?tags:_ format ->
    Format.kasprintf (fun text -> messages := text :: !messages) format) in
  let expect reads message =
    assert (List.rev !observed = reads && !messages = [message]);
    observed := [];
    messages := [] in
  S.dump (fun _ -> ()) read 60 61 62 63 thread;
  assert (!observed = [] && !messages = []);
  S.dump log read 60 61 62 63 thread;
  expect [2;1;0;30;63;62;61;60]
    "[211/888] fault: esr=0xa0 far=0xa1 pc=0xa2 sp=0xa3 lr=0x82 x0=0x64 x1=0x65 x2=0x66";
  thread.proc <- { process_state = Kernel_process.with_ppid owner.process_state 99 };
  S.log_result log read thread 45 (-1);
  expect [2;1;0] "[211/888] sys 45(0x64, 0x65, 0x66) = -1";
  S.log_block log read thread 46;
  expect [2;1;0] "[211/888] blocks in sys 46(0x64, 0x65, 0x66)";
  S.log_signal log read 62 thread 11 512;
  expect [62] "[211/888] signal 11 at pc=0xa2 addr=0x200";
  S.log_error log thread 63 Exit;
  expect [] ("[211] syscall 63 raised " ^ Printexc.to_string Exit);
  let write text = messages := text :: !messages in
  S.console write 11;
  expect [] "\r\n[kykeon] guest killed by signal 11; see log above\r\n";
  let fault = Failure (Bytes.to_string (Bytes.of_string "read failure")) in
  (try S.log_block log (fun _ _ -> raise fault) thread 5; assert false
   with got -> assert (got == fault));
  assert (!messages = []);
  Printf.printf "PASS: Kernel logging retains raw lazy log providers, register order, messages, CRLF and fault identity.\n"

let () =
  let owner : O.proc =
    { process_state = Kernel_process.initial 17 None (Hashtbl.create 4) (Hashtbl.create 4) } in
  let child : O.proc =
    { process_state = Kernel_process.initial 23 None (Hashtbl.create 4) (Hashtbl.create 4) } in
  let thread : O.thread =
    { tid=42; proc=child; ctx=0; alive=true; clear_tid=0;
      sigmask=0; altstack=(0,2,0); pending=[]; interrupt=None } in
  let messages = ref [] in
  let render ?header:_ ?tags:_ format =
    Format.kasprintf (fun text -> messages := text :: !messages) format in
  let deferred_path = ref None in
  let deferred_program = ref None in
  let path = Bytes.to_string (Bytes.of_string "x\ny") in
  let argv = Bytes.to_string (Bytes.of_string "foo") in
  S.log_path (fun body -> deferred_path := Some body) owner thread 51 path;
  S.log_program (fun body -> deferred_program := Some body) owner [argv; "arg"] child;
  assert (!messages = []);
  owner.process_state <- Kernel_process.initial 61 None (Hashtbl.create 4) (Hashtbl.create 4);
  child.process_state <- Kernel_process.initial 71 None (Hashtbl.create 4) (Hashtbl.create 4);
  Bytes.set (Bytes.unsafe_of_string argv) 0 'B';
  Option.get !deferred_path render;
  Option.get !deferred_program render;
  S.log_unsupported (fun body -> body render) owner 59;
  S.log_denied (fun body -> body render) owner "host" 80;
  S.log_connect_failed (fun body -> body render) owner "host" 80 "error";
  let packet = Buffer.create 8 in
  Buffer.add_string packet "question";
  S.log_dns (fun body -> body render) packet;
  assert (List.rev !messages =
    ["[61/42] sys 51 path \"x\\ny\""; "[61] shell runs Boo arg as [71]";
     "[61] unimplemented syscall 59"; "[61] connect to host:80 denied by egress policy";
     "[61] connect host:80 failed: error"; "udp send: dns query question"]);
  print_endline "PASS: checked syscall, program and network logs preserve late native fields and formatting."
