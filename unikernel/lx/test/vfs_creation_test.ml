module O=Ocaml_vfs_creation_reference
module P=Vfs_creation
let checks=ref 0
let ensure message ok=incr checks;if not ok then failwith message
let copy text=Bytes.to_string(Bytes.of_string text)
let kinds()=[Vfs.Chr(copy"null");Vfs.Builtin(copy"command");Vfs.Symlink(copy"target");
 Vfs.File{data=Vfs.Mem{b=Bytes.of_string"contents";size=8}};Vfs.Dir(Hashtbl.create 1)]
let create original previous kind mode=
 let counter=if original then O.next_ino else Vfs.next_ino in
 counter:=previous;
 let node=(if original then O.mk else Vfs.mk)kind mode in
 node,!counter
let compare previous kind mode=
 let old,old_counter=create true previous kind mode and fresh,new_counter=create false previous kind mode in
 ensure "counter overflow/read-update-result changed"(old_counter=new_counter&&old.ino=fresh.ino);
 ensure "node kind was reconstructed"(old.kind==kind&&fresh.kind==kind);
 ensure "mode/default fields changed"(old.mode=fresh.mode&&old.nlink=fresh.nlink&&old.mtime=fresh.mtime);
 ensure "fresh allocation unexpectedly reused a node"(old!=fresh)
let ()=
 let saved= !Vfs.next_ino in
 Fun.protect~finally:(fun()->Vfs.next_ino:=saved)(fun()->
  List.iter(fun value->List.iter(fun mode->List.iter(fun kind->compare value kind mode)(kinds()))
   [min_int;max_int;-1;0;0o644;0o755])[min_int;min_int+1;-1;0;1;2;max_int-1;max_int];
  let random=Random.State.make[|31;271;17|]in
  for _=1 to 10000 do
   let value=Random.State.bits random lor(Random.State.bits random lsl 30)in
   let value=if Random.State.bool random then value else -value in
   compare value(Vfs.Chr(copy"device"))(Random.State.bits random)
  done);
 Printf.printf "PASS: %d full frozen VFS/node allocation comparisons and alias/default checks.\n%!" !checks
let ()=
 let aliases original=
  let first,_=create original 1(Vfs.Chr"null")0 and second,_=create original 1(Vfs.Chr"null")0 in
  let now=if original then !O.now else !Vfs.now in
  let values=[Sys.opaque_identity first.Vfs.mtime;Sys.opaque_identity second.Vfs.mtime;Sys.opaque_identity(now());Sys.opaque_identity(now())]in
  List.map(fun a->List.map(fun b->a==b)values)values in
 let saved= !Vfs.next_ino in
 Fun.protect~finally:(fun()->Vfs.next_ino:=saved)(fun()->ensure "zero-time literal origin/pooling changed"(aliases true=aliases false));
 Printf.printf "PASS: repeated node/default-clock float-box aliases match the complete original compilation unit.\n%!"
exception Token
let ()=
 (* The stored handle stays borrowed until the native constructor reads it;
    the computed increment must never replace that later observation. *)
 let events=ref[]and stored=ref 7 in
 let native={P.counter=(fun()->events:="read"::!events;!stored);
  store=(fun value->events:="store"::!events;ensure "wrong increment"(value=8);stored:=64;stored);
  construct=(fun config handle kind mode->events:="construct"::!events;
   ensure "counter handle copied or replaced"(handle==stored);config,!handle,kind,mode)}in
 let config,identifier,kind,mode=P.make native "borrowed"3 in
 ensure "reread was replaced with cached arithmetic"(identifier=64&&kind="borrowed"&&mode=3&&config.initial_links=1);
 ensure "counter/construction ordering changed"(List.rev !events=["read";"store";"construct"]);
 for failed=0 to 2 do
  let count=ref 0 in let step()=let at= !count in incr count;if at=failed then raise Token in
  let native={P.counter=(fun()->step();1);store=(fun value->step();value);construct=(fun _ _ _ _->step();())}in
  let threw=try ignore(P.make native()0);false with error->error==Token in
  ensure "primitive error was caught/copied or later stages ran"(threw&& !count=failed+1)
 done;
 Printf.printf "PASS: borrowed counter handle, storage/construction order, and exact primitive fault prefixes.\n%!"

let weak value=let handle=Weak.create 1 in Weak.set handle 0(Some value);fun()->Weak.check handle 0
let public_counter original=if original then O.next_ino else Vfs.next_ino
let public_clock original=if original then O.now else Vfs.now
let[@inline never] public_allocate original kind mode=
 if original then O.mk kind mode else Vfs.mk kind mode
let ()=
 let aliases original=
  let first=public_allocate original(Vfs.Chr"null")0 and second=public_allocate original(Vfs.Chr"null")0 in
  let values=[Sys.opaque_identity first.mtime;Sys.opaque_identity second.mtime;
   Sys.opaque_identity(if original then O.root.mtime else Vfs.root.mtime);
   Sys.opaque_identity(!(public_clock original)());Sys.opaque_identity(!(public_clock original)());Sys.opaque_identity 0.]in
  List.map(fun a->List.map(fun b->a==b)values)values in
 let mutation original=
  let first=public_allocate original(Vfs.Chr"null")0 and second=public_allocate original(Vfs.Chr"null")0 in
  let box=Sys.opaque_identity first.mtime in let saved=Int64.bits_of_float box in
  Fun.protect~finally:(fun()->Obj.set_double_field(Obj.repr box)0(Int64.float_of_bits saved))(fun()->
   Obj.set_double_field(Obj.repr box)0 37.25;
   let next=public_allocate original(Vfs.Chr"null")0 in
   List.map Int64.bits_of_float[first.mtime;second.mtime;
    (if original then O.root.mtime else Vfs.root.mtime);!(public_clock original)();next.mtime])in
 let saved_o= !O.next_ino and saved_n= !Vfs.next_ino in
 Fun.protect~finally:(fun()->O.next_ino:=saved_o;Vfs.next_ino:=saved_n)(fun()->
  ensure "root/default-clock/static zero literal aliases differ"(aliases true=aliases false);
  ensure "unsafe zero-box mutation differs across existing/future nodes and clock"(mutation true=mutation false);
  List.iter(fun original->let clock=public_clock original in let saved= !clock in
   Fun.protect~finally:(fun()->clock:=saved)(fun()->clock:=(fun()->raise Token);
    let node=public_allocate original(Vfs.Chr"null")max_int in
    ensure "allocation consulted the clock or changed positive-zero bits"(Int64.bits_of_float node.mtime=0L))) [true;false]);
 Printf.printf "PASS: root/static/default-clock float aliases, unsafe mutation, and clock-free positive-zero defaults.\n%!"
let[@inline never] prepare_public_lifetime original=
 let payload=Bytes.make 4096 'x'in let data=Vfs.Mem{b=payload;size=4096}in
 let kind=Vfs.File{data}in let wk=weak kind and wd=weak data and wp=weak payload in
 let node=public_allocate original kind max_int in ref(Some node),wk,wd,wp
let ()=
 let observe original=
  let saved= !(public_counter original)in
  Fun.protect~finally:(fun()->public_counter original:=saved)(fun()->
   let holder,wk,wd,wp=prepare_public_lifetime original in
   Gc.full_major();Gc.full_major();let kept=wk(),wd(),wp()in
   let wn=weak(Option.get !holder)in
   (Option.get !holder).kind<-Vfs.Chr"changed";
   Gc.full_major();Gc.full_major();let changed=wk(),wd(),wp()in
   holder:=None;Gc.full_major();Gc.full_major();kept,changed,wn())in
 let before=observe true and after=observe false in
 ensure "public node/kind/data/payload lifetimes changed"(before=after);
 ensure "public Weak probe lost sensitivity"(before=((true,true,true),(false,false,false),false));
 Printf.printf "PASS: actual public constructor borrows kind/data/payload without retaining them after replacement or node release.\n%!"
let ()=
 let config=Gc.get()and saved_o= !O.next_ino and saved_n= !Vfs.next_ino in
 let marker=1000003 in
 let run original=
  Gc.full_major();let counter=public_counter original in let epochs=ref 0 and observations=ref[]in
  let alarm=Gc.create_alarm(fun()->incr epochs;counter:=marker)in
  Fun.protect~finally:(fun()->Gc.delete_alarm alarm)(fun()->
   let kind=Vfs.Chr"null"and holding=Array.make 32768 None in
   (* Test-only retention drives allocation GC; no production quota/fuel. *)
   for index=1 to 1000000 do
    let epoch= !epochs in counter:=7;
    let node=public_allocate original kind 3 in
    let after= !epochs and identifier=node.Vfs.ino and current= !counter in
    if after>epoch then observations:=(identifier,current)::!observations;
    holding.(index mod Array.length holding)<-Some node;
    ignore(Sys.opaque_identity node)
   done;
   ignore(Sys.opaque_identity holding);!epochs,List.sort_uniq Stdlib.compare !observations)in
 Fun.protect~finally:(fun()->Gc.set config;O.next_ino:=saved_o;Vfs.next_ino:=saved_n)(fun()->
  Gc.set{config with minor_heap_size=1024;space_overhead=1;major_heap_increment=1};
  let old_epochs,before=run true and new_epochs,after=run false in
  if before<>after then begin
   let show rows=String.concat","(List.map(fun(a,b)->Printf.sprintf"%d/%d"a b)rows)in
   Printf.eprintf "allocation GC counter read old=%s Source=%s\n%!"(show before)(show after)end;
  ensure "counter field read crossed its native allocation-GC boundary"(before=after);
  ensure "allocation-GC regression is vacuous"(old_epochs>0&&new_epochs>0&&before<>[]);
  let expected=match Sys.backend_type with Sys.Native->[marker,marker]|Sys.Bytecode->[8,marker]
   |Sys.Other name->failwith("unsupported allocation-GC backend: "^name)in
  ensure "original allocation-GC probe lost backend sensitivity"(before=expected);
  Printf.printf "PASS: 1M actual public constructors preserve allocation-GC counter timing (%d original/%d Source alarms).\n%!"old_epochs new_epochs)
