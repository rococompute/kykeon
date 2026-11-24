open Kernel_objects.Layout
module O = Kernel_event_providers_frozen
module E = Kernel_events
module N = E.NativeBindings

let require message passed = if not passed then failwith message

let current = Kernel_event_providers.events_effects O.get_fd O.mkobj O.install_fd
  O.ts_ns O.mono_ns O.notify O.gen_of O.ready_mask O.epi_events O.poll_obj O.sleep_ns O.Guest.get_i32

let[@inline never] observe_filter_scope effects table keep =
  let payload = Bytes.make 41 'x' in
  let weak = Weak.create 1 in
  Weak.set weak 0 (Some payload);
  effects.N.filter table (fun _ ->
    Gc.full_major ();
    require "the live filter retains its callback payload" (Weak.check weak 0);
    Bytes.get payload 3 = 'x' && keep);
  weak

let observe_memory effects =
  let events = ref [] in
  let seen operation args = events := (operation,args) :: !events in
  Guest.socket_get_u32 := (fun address -> seen "load32" [address]; 0xfffffff4);
  Guest.abi_get_u64 := (fun address -> seen "load64" [address]; 0x7244);
  Guest.abi_set_u16 := (fun address value -> seen "store16" [address;value]);
  Guest.abi_set_u32 := (fun address value -> seen "store32" [address;value]);
  Guest.abi_set_u64 := (fun address value -> seen "store64" [address;value]);
  Guest.abi_memset := (fun address value count -> seen "fill" [address;value;count]);
  let word = effects.N.read32 32 in
  let signed = effects.N.read_i32 36 in
  let wide = effects.N.read64 40 in
  effects.N.write16 48 11;
  effects.N.write32 52 12;
  effects.N.write64 56 13;
  effects.N.zero 64 16;
  (word,signed,wide), List.rev !events

let () =
  let result, resolver = Lwt.wait () in
  let wait limit condition =
    require "deadline and predicate are passed raw" (limit = 500 && condition () = Some 17);
    result
  in
  let arg index = index+19 in
  let old = O.events_effects ~arg ~wait () and new_ = current ~arg ~wait () in
  let expected = (0xfffffff4,-12,0x7244),
    ["load32",[32];"load32",[36];"load64",[40];"store16",[48;11];"store32",[52;12];
     "store64",[56;13];"fill",[64;0;16]] in
  require "exact guest widths, signed value and zeroing order"
    (observe_memory old = expected && observe_memory new_ = expected);
  List.iter (fun effects ->
    require "arguments and wait callbacks remain borrowed" (effects.N.arg == arg && effects.N.wait == wait);
    let predicate () = Some 17 in
    require "wait returns the exact promise" (effects.N.wait 500 predicate == result);
    let p : Kernel_proc_layout.Layout.proc =
      {process_state=Kernel_process.initial 31 None (Hashtbl.create 4) (Hashtbl.create 4)}
    in
    let timer = effects.N.resource (E.Resource_timer (11,22,33)) in
    let event = effects.N.resource (E.Resource_event (21,true,37)) in
    let table = effects.N.table 8 in
    let timer_object = effects.N.make 12 timer in
    let epoll = effects.N.make 13 (effects.N.resource (E.Resource_epoll table)) in
    require "timer view preserves the original variant payload"
      (match effects.N.view timer_object with E.Object_timer value -> value == timer | _ -> false);
    require "epoll view preserves the original table"
      (match effects.N.view epoll with E.Object_epoll value -> value == table | _ -> false);
    require "event construction and classification"
      (match event, effects.N.view (effects.N.make 14 event) with
       | Event fields, E.Object_other -> fields.cnt=21 && fields.sema && fields.egen=37
       | _ -> false);
    require "timer reads exact mutable owner fields"
      (effects.N.timer_get timer E.Timer_next = 11 && effects.N.timer_get timer E.Timer_interval = 22 &&
       effects.N.timer_get timer E.Timer_ticks = 33);
    effects.N.timer_set timer E.Timer_next 101;
    effects.N.timer_set timer E.Timer_interval 102;
    effects.N.timer_set timer E.Timer_ticks 103;
    require "timer writes update the original inline record"
      (match timer with Timer t -> (t.next,t.interval,t.ticks)=(101,102,103) | _ -> false);
    let number = effects.N.install p timer_object true in
    require "the raw descriptor keeps the original object and close-on-exec"
      (match O.get_fd p number, effects.N.fd p number with
       | Some d, Some value -> d.obj == timer_object && value == timer_object && d.cloexec
       | _ -> false);
    let entry = effects.N.entry 5 8 timer_object 11 14 in
    let fields = [E.Entry_mask,5; E.Entry_data,8; E.Entry_last,11; E.Entry_generation,14] in
    List.iter(fun (field,value) ->
      require "entry reads the real field" (effects.N.entry_get entry field = value);
      effects.N.entry_set entry field (value+1)) fields;
    require "entry changes occur on the original record"
      ((entry.ev,entry.data,entry.last,entry.lastgen)=(6,9,12,15) &&
       effects.N.entry_object entry == timer_object);
    effects.N.insert table 42 entry;
    require "table insertion and search borrow the original entry"
      (effects.N.member table 42 && Option.get (effects.N.find table 42) == entry);
    let observations = ref 0 in
    effects.N.iter table (fun found -> require "iteration returns the original entry" (found==entry); incr observations);
    require "iteration invokes the callback exactly once" (!observations=1);
    require "the fold keeps the original watched object"
      (match effects.N.objects table with [found] -> found == timer_object | _ -> false);
    let sentinel = Failure "original filter fault" in
    require "filter propagates the exact callback exception"
      (try effects.N.filter table (fun _ -> raise sentinel); false with e -> e==sentinel);
    let weak = observe_filter_scope effects table true in
    Gc.full_major ();
    require "table does not keep a completed filter callback" (not (Weak.check weak 0));
    effects.N.filter table (fun found -> require "filter receives the borrowed entry" (found==entry); false);
    require "filter removes the original entry" (not (effects.N.member table 42));
    O.clock_value := 439;
    O.timespec_value := Some 57;
    require "live clock and timespec" (effects.N.clock ()=439 && effects.N.timespec 13=Some 57);
    require "live references, index list and readiness callbacks"
      (effects.N.refs timer_object=1 && effects.N.indices 4=[0;1;2;3] &&
       effects.N.poll timer_object=O.poll_obj timer_object &&
       effects.N.ready timer_object 5=O.ready_mask timer_object 5 &&
       effects.N.report entry=O.epi_events entry);
    let counter = effects.N.counter 32 in
    effects.N.counter_set counter 909;
    require "counter keeps its original cell" (!counter=909 && effects.N.counter_get counter=909)
  ) [old;new_];
  let assertion task =
    try task (); None with Assert_failure site -> Some site
  in
  let old = O.events_effects () and new_ = current () in
  List.iter (fun probe -> require "exact original assertion site" (assertion (fun () -> probe old) = assertion (fun () -> probe new_)))
    [(fun effects -> ignore(effects.N.arg (-1)));
     (fun effects -> ignore(effects.N.wait 51 (fun () -> failwith "predicate called")));
     (fun effects -> ignore(effects.N.timer_get Null E.Timer_ticks));
     (fun effects -> effects.N.timer_set Null E.Timer_next 1)];
  Lwt.wakeup resolver (`Ok 999);
  print_endline "PASS: frozen and checked event dictionaries preserve real aliases, failures and callback lifetimes."
