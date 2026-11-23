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
 (* Mutation at the write boundary proves the subsequent observation is a
    real counter reread, rather than the computed increment reused as ino. *)
 let events=ref[]and stored=ref 7 in
 let native={P.counter=(fun()->events:="read"::!events;!stored);
  store=(fun value->events:="store"::!events;ensure "wrong increment"(value=8);stored:=64;value);
  current=(fun token->events:="reread"::!events;ensure "write token discarded"(token=8);!stored);
  construct=(fun config identifier kind mode->events:="construct"::!events;config,identifier,kind,mode)}in
 let config,identifier,kind,mode=P.make native "borrowed"3 in
 ensure "reread was replaced with cached arithmetic"(identifier=64&&kind="borrowed"&&mode=3&&config.initial_links=1);
 ensure "counter/construction ordering changed"(List.rev !events=["read";"store";"reread";"construct"]);
 for failed=0 to 3 do
  let count=ref 0 in let step()=let at= !count in incr count;if at=failed then raise Token in
  let native={P.counter=(fun()->step();1);store=(fun value->step();value);current=(fun _->step();2);construct=(fun _ _ _ _->step();())}in
  let threw=try ignore(P.make native()0);false with error->error==Token in
  ensure "primitive error was caught/copied or later stages ran"(threw&& !count=failed+1)
 done;
 Printf.printf "PASS: late counter reread, write-token sequencing, and exact primitive fault prefixes.\n%!"
