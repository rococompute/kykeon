module A=Pinbox_persistence_adapter
module O=Ocaml_pinbox_persistence_reference
let checked=ref 0
let show=function O.Failed message->"failed:"^message|O.Fault message->"fault:"^message|exn->Printexc.to_string exn
let state promise=match Lwt.state promise with Lwt.Return value->`Value value|Lwt.Fail exn->`Fail(show exn)|Lwt.Sleep->`Sleep
let run ?fault ?(modes=[]) original seen directory archive task=
 let old_hook= !Lwt.async_exception_hook in let async_errors=ref []in Lwt.async_exception_hook:=(fun exn->async_errors:=show exn::!async_errors);
 O.events:=[];O.serial:=0;O.fault:=fault;O.modes:=modes;O.calls:=0;O.wakes:=[];Hashtbl.reset O.values;Hashtbl.reset O.writes;
 let id=match task with `Seen->"id"|`Remember id|`Checkout id->id in
 let add path=function None->()|Some text->Hashtbl.replace O.values path text in
 add O.seen_file seen;add(O.state^"/"^id^"/dir")directory;add(O.state^"/"^id^"/checkout.tar")archive;
 let invoke()=match task with
 |`Seen->let p=if original then O.seen()else A.seen_with O.seen_file O.split O.read_file()in Lwt.map(fun values->`Seen values)p
 |`Remember id->let p=if original then O.remember id else A.remember_with O.seen_file O.CP.remember_write O.split O.read_file O.Vfs.write_file id in Lwt.map(fun()->`Remember)p
 |`Checkout id->let p=if original then O.checkout_of id else A.checkout_with O.state O.read_file O.files_of O.trim O.configuration_failed id in
   Lwt.map(fun(dir,files)->`Checkout(dir,files,files== !(O.files)))p
 in
 let invoked=try `Promise(invoke())with exn->`Throw(show exn)in
 let snap()=(match invoked with `Throw error->`Throw error|`Promise promise->`Promise(state promise)),List.rev !(O.events),List.sort compare(Hashtbl.fold(fun path text acc->(path,text)::acc)O.writes[])in
 let before=snap()in let rec wake()=match !(O.wakes)with []->()|next::rest->O.wakes:=rest;next();wake()in wake();let after=snap()in
 (match invoked with `Promise promise when Lwt.is_sleeping promise->Lwt.cancel promise|_->());let cancelled=snap()in
 Lwt.async_exception_hook:=old_hook;before,after,cancelled,List.rev !async_errors
let compare ?fault ?modes seen directory archive task=
 let expected=run ?fault ?modes true seen directory archive task in
 let actual=run ?fault ?modes false seen directory archive task in incr checked;
 if expected<>actual then begin
 Printf.eprintf"Pinbox persistence mismatch #%d fault=%s\n" !checked(match fault with None->"none"|Some n->string_of_int n);
 let dump(a,b,c,errors)=let one(status,events,_)=Printf.eprintf"status %s\n"(match status with `Throw e->"throw:"^e|`Promise(`Fail e)->"fail:"^e|`Promise `Sleep->"sleep"|`Promise(`Value _)->"value");List.iter(fun(n,args)->Printf.eprintf"%s %s\n"n(String.concat","(List.map(Printf.sprintf"%S")args)))events in one a;one b;one c;List.iter(Printf.eprintf"async %s\n")errors in
 dump expected;dump actual;failwith"Pinbox persistence differs"end
let inspect ?modes seen directory archive task=
 compare ?modes seen directory archive task;let _,_,(_,events,_),_=run ?modes true seen directory archive task in
 for fault=0 to List.length events do compare ~fault ?modes seen directory archive task done
let copy text=Bytes.to_string(Bytes.of_string text)
let mutate_last target body=
 let saved=copy target in Fun.protect ~finally:(fun()->Bytes.blit_string saved 0(Bytes.unsafe_of_string target)0(String.length saved))
 (fun()->Bytes.set(Bytes.unsafe_of_string target)(String.length target-1)'x';body saved)
let seed path text=ignore(Vfs.mkdir_p(Filename.dirname path));Vfs.write_file path text
let public_alias_check()=
 if Pinbox.state!=Pinbox_command.state||Pinbox.seen_file!=Pinbox_command.seen_file then failwith "public canonical state aliases changed";
 let run_state original=
  Hashtbl.clear(Vfs.entries Vfs.root);
  mutate_last Pinbox.state(fun old->
   List.iter(fun(root,directory)->seed(root^"/id/dir")directory;seed(root^"/id/checkout.tar")(String.make 512 '\000'))
    [old," /old-directory\n";Pinbox.state," /new-directory\n"];
   let directory,files=Lwt_main.run(if original then O.Public.checkout_of "id"else Pinbox.checkout_of "id")in directory,List.length files)in
 let old=run_state true and current=run_state false in
 if old<>current then failwith "public state mutation is ignored by checkout";
 let run_seen original=
  Hashtbl.clear(Vfs.entries Vfs.root);
  mutate_last Pinbox.seen_file(fun old->seed old "old\n";seed Pinbox.seen_file "target\n";
   let values=Lwt_main.run(if original then O.Public.seen()else Pinbox.seen())in
   Lwt_main.run(if original then O.Public.remember "new"else Pinbox.remember "new");
   values,Lwt_main.run(Pinbox.read_file old),Lwt_main.run(Pinbox.read_file Pinbox.seen_file))in
 let old=run_seen true and current=run_seen false in
 if old<>current then failwith "public seen-file mutation is ignored by persistence";
 Printf.printf "PASS: public Pinbox state/seen-file mutations remain shared by checkout/seen/remember.\n"
let[@inline never] lifetime_prepare original stage=
 O.events:=[];O.serial:=0;O.fault:=None;O.calls:=0;O.wakes:=[];
 O.modes:=List.init(stage+1)(fun i->if i=stage then O.Pending else O.Value);
 Hashtbl.reset O.values;Hashtbl.reset O.writes;
 let id=Bytes.to_string(Bytes.make 128 'i')and directory=Bytes.to_string(Bytes.of_string "  /checkout\n")in
 let wi=Weak.create 1 and wd=Weak.create 1 in Weak.set wi 0(Some id);Weak.set wd 0(Some directory);
 Hashtbl.replace O.values(O.state^"/"^id^"/dir")directory;
 Hashtbl.replace O.values(O.state^"/"^id^"/checkout.tar")"archive";
 let promise=if original then O.checkout_of id else A.checkout_with O.state O.read_file O.files_of O.trim O.configuration_failed id in
 Hashtbl.reset O.values;O.events:=[];wi,wd,promise
let lifetime_check()=
 List.iter(fun stage->
  let oi,od,op=lifetime_prepare true stage and ni,nd,np=lifetime_prepare false stage in
  Gc.full_major();Gc.full_major();
  let expected=stage<> -1,stage=1 in
  if (Weak.check oi 0,Weak.check od 0)<>expected then failwith "original checkout lifetime probe lost sensitivity";
  if (Weak.check ni 0,Weak.check nd 0)<>expected then failwith "Source checkout retains incorrect pending state";
  Lwt.cancel op;Lwt.cancel np;Gc.full_major();Gc.full_major();
  if Weak.check oi 0||Weak.check od 0||Weak.check ni 0||Weak.check nd 0 then failwith "checkout retains state after cancellation/completion";
  ignore(Sys.opaque_identity op);ignore(Sys.opaque_identity np)
 )[-1;0;1];
 Printf.printf "PASS: 3 Pinbox checkout pending/completed/cancelled ID/directory Weak lifetime comparisons match original OCaml.\n"
let ()=
 public_alias_check();
 lifetime_check();
 List.iter(fun seen->List.iter(fun id->inspect seen None None `Seen;inspect seen None None(`Remember id))
 ["";"id";"old";"new\nvalue";"a\000b"])
 [None;Some"";Some"id";Some"id\n";Some"old\nid\n";Some"\n\nold\n\n";Some"a\000b\n"];
 List.iter(fun directory->List.iter(fun archive->List.iter(fun id->inspect None directory archive(`Checkout id))
 ["";"id";"../a\000b"])[None;Some"";Some"tar bytes"])[None;Some"";Some"  /checkout\n\t";Some"/checkout"];
 let modes=[O.Value;O.Throw;O.Reject;O.Later;O.Later_reject;O.Pending]in
 List.iter(fun first->List.iter(fun second->List.iter(fun directory->
 inspect ~modes:[first;second](Some"old\n")directory(Some"archive")(`Checkout"id");
 inspect ~modes:[first;second](Some"old\n")directory None(`Remember"id");
 inspect ~modes:[first;second]None directory None `Seen
 )[None;Some" /dir\n"])modes)modes;
 let rng=Random.State.make[|0x50455253;0x494e424f|]in
 let text()=String.init(Random.State.int rng 30)(fun _->Char.chr(Random.State.int rng 256))in
 let option()=if Random.State.bool rng then None else Some(text())in
 for _=1 to 1500 do let task=List.nth[`Seen;`Remember(text());`Checkout(text())](Random.State.int rng 3)in
 compare ~modes:(List.init 2(fun _->List.nth modes(Random.State.int rng 6)))(option())(option())(option())task done;
 compare(Some(String.concat"\n"(List.init 20000 string_of_int)))None None(`Remember"new");
 compare None(Some" /dir\n")(Some"archive")(`Checkout(String.make(1024*1024)'x'));
 Printf.printf"PASS: %d Pinbox persistence result/state/identity/effect/sync-map-bind/cancellation/fault comparisons match original OCaml.\n" !checked
