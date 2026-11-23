open Lwt.Infix
module O=Ocaml_boot_setup_reference
module A=Boot_setup_adapter
let checked=ref 0
let observe f=try Ok(f())with e->Error(Printexc.to_string e)
let phase ?(cancel=false) f=match try `Promise(f())with e->`Thrown(Printexc.to_string e)with
 |`Thrown error->"throw",Error error
 |`Promise promise->let initial=match Lwt.state promise with Lwt.Return _->"return"|Lwt.Fail _->"fail"|Lwt.Sleep->"sleep"in
  (if cancel then Lwt.cancel promise);
  initial,observe(fun()->Lwt_main.run promise)
let run ?fault ?(kind=0) ?(mask=0) ?(sector=512) ?(sectors=12345L) ?(backend=["host:1234"]) ?(read_error=false) ?(probe=false) ?blocking ?(cancel=false) original=
 O.reset ?fault ~kind();let backends=ref backend and systems=ref 0 and memories=ref 0 and workspaces=ref[]in
 let barrier,_=Lwt.task()in
 let async index name compute=
  O.emit(name^".start");
  let finish()=O.emit(name^".finish");compute()in
  if blocking=Some name then barrier >|=finish else
  if mask land(1 lsl index)<>0 then Lwt.pause()>|=finish else Lwt.return(finish())in
 let operations:O.operations={
  A.network=(fun()->O.emit"network";17);set_network=(fun n->O.network:=Some n);
  allow=(fun()->O.emit"allow";["127.0.0.1:22"]);egress=(fun entries->O.emit("egress:"^String.concat","entries);23);
  set_allowed=(fun n->O.allowed:=n);memory=(fun()->O.emit"memory";incr memories);
  clock=(fun()->O.clock:=O.real_s);trace=(fun()->O.emit"trace";true);set_trace=(fun b->O.trace_state:=b);
  info=(fun()->async 0 "info"(fun()->{O.sector_size=sector;size_sectors=sectors}));
  sector=(fun info->info.O.sector_size);sectors=(fun info->O.Int64.to_int info.O.size_sectors);
  read=(fun index buffer->async 4(Printf.sprintf "read:%d:%d"index buffer)(fun()->if read_error then Error"disk error"else Ok()));
  format_error=(fun error->Fmt.str"rootfs read: %a"O.B.pp_error error);
  disk=(fun sector size reader->O.emit(Printf.sprintf"disk:%d:%d"sector size);{O.sector;size;read_sectors=reader});
  set_disk=(fun d->O.current_disk:=Some d);
  mount=(fun disk->async 1 "mount"(fun()->()) >>=fun()->disk.O.read_sectors 3 4 >|=fun()->31);
  system=(fun()->O.emit"system";incr systems);stubs=(fun()->async 2 "stubs"(fun()->()));
  backend=(fun()->O.emit"backend";match !backends with []->""|[last]->last|first::rest->backends:=rest;first);
  backend_parts=(fun text->String.split_on_char ':'text);integer=(fun text->int_of_string text);
  root=(fun()->O.emit"root";"/work");token=(fun()->O.emit"token";"secret-test");
  create_workspace=(fun host port token root->O.emit(Printf.sprintf"workspace:%s:%d:%s:%s"host port token root);
   let workspace={O.host;port;token;root;fetched=false}in workspaces:=workspace::!workspaces;workspace);
  fetch=(fun workspace->async 3 "fetch"(fun()->workspace.O.fetched<-true));
 }in
 O.effects:=Some operations;
 let finish size count workspace=
  O.emit(Printf.sprintf"finish:%d:%d:%s"size count(match workspace with None->"none"|Some w->Printf.sprintf"%s:%d:%s:%s:%b"w.O.host w.port w.token w.root w.fetched));
  async 5 "tail"(fun()->count)in
 let fresh={operations with A.read=(fun index buffer->ignore(O.Int64.of_int index);operations.read index buffer)}in
 let outcome=Lwt.with_value O.context(Some 7)(fun()->phase ~cancel(fun()->if original then O.start()()finish else A.run fresh finish))in
 let outcome=if cancel then let initial,result=outcome in
  (initial^":"^(match Lwt.state barrier with Lwt.Sleep->"sleep"|Lwt.Return()->"return"|Lwt.Fail e->Printexc.to_string e)),result else outcome in
 let probe=if probe then match !(O.current_disk)with None->None|Some disk->Some(Lwt.with_value O.context(Some 99)(fun()->phase(fun()->disk.O.read_sectors(-1)9)))else None in
 outcome,probe,List.rev !(O.events),O.state(),!backends,!systems,!memories,List.map(fun w->w.O.host,w.port,w.token,w.root,w.fetched)!workspaces
let check ?fault ?kind ?mask ?sector ?sectors ?backend ?read_error ?probe ?blocking ?cancel ()=
 let expected=run ?fault ?kind ?mask ?sector ?sectors ?backend ?read_error ?probe ?blocking ?cancel true in
 let actual=run ?fault ?kind ?mask ?sector ?sectors ?backend ?read_error ?probe ?blocking ?cancel false in
 incr checked;if expected<>actual then begin
  Printf.eprintf"Boot setup mismatch #%d mask=%d fault=%s\nold=%s\nnew=%s\n" !checked(Option.value mask~default:0)
   (match fault with None->"none"|Some n->string_of_int n)(String.escaped(Marshal.to_string expected[]))(String.escaped(Marshal.to_string actual[]));
  failwith"setup differs"end
let ()=
 let backends=[[];[""];["host:1234"];["bad"];["host:bad"];["host:-1"];["first:1";"second:2"];["first:1";""];
  ["::1"];["host:4611686018427387903"]]in
 List.iter(fun backend->for mask=0 to 63 do
  List.iter(fun read_error->check ~mask ~backend ~read_error ~probe:true())[false;true]
 done)backends;
 List.iter(fun sector->List.iter(fun sectors->List.iter(fun backend->check ~sector ~sectors ~backend ~probe:true())backends)
  [Int64.min_int;Int64.succ Int64.min_int;(-1L);0L;1L;Int64.max_int])[min_int;-1;0;1;512;max_int];
 List.iter(fun backend->List.iter(fun mask->List.iter(fun read_error->
  let _,_,events,_,_,_,_,_=run ~mask ~backend ~read_error true in
  for kind=0 to 2 do for fault=0 to List.length events do check ~fault ~kind ~mask ~backend ~read_error ~probe:true()done done
 )[false;true])[0;1;2;4;8;16;32;63])backends;
 let random=Random.State.make[|1729;0x53455455|]in
 List.iter(fun stage->check ~blocking:stage ~cancel:true()) ["info";"mount";"read:3:4";"stubs";"fetch";"tail"];
 for _=1 to 3000 do
  check ~mask:(Random.State.int random 64)~sector:(Random.State.bits random)
   ~sectors:(Int64.logxor(Int64.shift_left(Int64.of_int(Random.State.bits random))32)(Int64.of_int(Random.State.bits random)))
   ~backend:(List.nth backends(Random.State.int random(List.length backends)))~read_error:(Random.State.bool random)~probe:true()
 done;
 Printf.printf"PASS: %d boot setup/storage/block/workspace result, state, effect, fault and promise-phase comparisons match original OCaml.\n" !checked
