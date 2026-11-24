module O=Ocaml_boot_layout_reference
module A=Boot_layout
module P=Boot_layout
module V=Vfs
let observe f=try Ok(f())with e->Error(Printexc.to_string e)
let checked=ref 0
let reset ()=V.next_ino:=1;V.root.kind<-V.Dir(Hashtbl.create 16);V.root.mode<-0o755;V.now:=(fun()->42.)
let rec snapshot path node=
 let details=match node.V.kind with
 |V.Dir entries->let entries=Hashtbl.to_seq entries|>List.of_seq|>List.sort(fun(a,_)(b,_)->compare a b)in
  "dir",List.concat_map(fun(name,node)->snapshot(path^"/"^name)node)entries
 |V.File{data=V.Mem{b;size}}->"file:"^Bytes.sub_string b 0 size,[]
 |V.File{data=V.Disk{off;size}}->Printf.sprintf"disk:%d:%d"off size,[]
 |V.Symlink target->"link:"^target,[]|V.Chr name->"chr:"^name,[]|V.Builtin name->"builtin:"^name,[]in
 (path,node.ino,node.mode,node.mtime,node.nlink,fst details)::snd details
let default_paths=["/etc/passwd";"/etc/group";"/etc/hosts";"/etc/hostname";"/etc/timezone";
 "/usr/share/zoneinfo/UTC";"/usr/share/zoneinfo/Etc/UTC";"/etc/localtime";"/etc/resolv.conf";"/etc/os-release"]
let seed paths kind=
 List.iter(fun path->ignore(V.mkdir_p(Filename.dirname path));
  match kind with 0->V.write_file path("preserved:"^path)
  |1->V.install path(V.mk(V.Dir(Hashtbl.create 1))0o700)
  |2->V.install path(V.mk(V.Symlink "/missing-target")0o711)
  |_->V.install path(V.mk(V.Chr "custom")0o600))paths
let run ?fault ?(kind=0) ?(existing=[]) ?(existing_kind=0) ?(names=["sh";"echo";"cat"])
 ?(brokers=[""]) ?(servers=["1.1.1.1"]) ?(mutate=false) ?(twice=false) original=
 reset();seed existing existing_kind;
 O.events:=[];O.calls:=0;O.after:=fault;O.fault_kind:=kind;
 let bc=ref 0 and nc=ref 0 in
 let get name count values ()=
  O.emit(name^":"^string_of_int !count);let n= !count in incr count;
  if mutate then V.write_file "/etc/os-release"(Printf.sprintf"from %s getter #%d"name n);
  match values with []->failwith(name^" unavailable")|_->List.nth values(min n(List.length values-1))in
 let broker=get "broker"bc brokers and nameserver=get "nameserver"nc servers in
 let module Old=O.Make(struct let builtins=names let broker=broker let nameserver=nameserver end)in
 let ops={A.mkdir_node=O.Observed_vfs.mkdir_p;change_mode=(fun node mode->node.V.mode<-mode);
  make_node=(fun kind mode->O.Observed_vfs.mk(match kind with P.Character n->V.Chr n|P.Symbolic_link p->V.Symlink p|P.Builtin n->V.Builtin n)mode);
  install_node=O.Observed_vfs.install;lookup_node=O.Observed_vfs.lookup ~cwd:"/";write_file=O.Observed_vfs.write_file;
  read_broker=broker;read_nameserver=nameserver;parent_path=O.Filename.dirname}in
 let apply()=if original then Old.lay_down_system()else A.run ops names in
 let result=observe(fun()->apply();if twice then apply())in
 result,List.rev !(O.events),snapshot ""V.root,!(V.next_ino),!bc,!nc
let check ?fault ?kind ?existing ?existing_kind ?names ?brokers ?servers ?mutate ?twice()=
 let old=run ?fault ?kind ?existing ?existing_kind ?names ?brokers ?servers ?mutate ?twice true in
 let fresh=run ?fault ?kind ?existing ?existing_kind ?names ?brokers ?servers ?mutate ?twice false in
 incr checked;if old<>fresh then begin
  Printf.eprintf"Layout mismatch #%d fault=%s\n" !checked(match fault with None->"none"|Some n->string_of_int n);
  let oe,ol,_,_,_,_=old and ne,nl,_,_,_,_=fresh in
  Printf.eprintf"old result %s new %s\n"(match oe with Ok()->"ok"|Error e->e)(match ne with Ok()->"ok"|Error e->e);
  let rec first i l r=match l,r with a::aa,b::bb when a=b->first(i+1)aa bb|a::_,b::_->Printf.eprintf"event %d old=%S new=%S\n"i a b|_->Printf.eprintf"event lengths %d / %d\n"(List.length ol)(List.length nl)in first 0 ol nl;
  failwith"layout differs"end
let ()=
 List.iter(fun existing_kind->List.iter(fun existing->List.iter(fun brokers->
  check ~existing_kind ~existing ~brokers();check ~existing_kind ~existing ~brokers ~twice:true ~mutate:true()
 )[[""];["10.0.0.1"];["first";"second"]])[[];default_paths;["/etc/hosts";"/etc/resolv.conf"];["/bin/sh";"/usr/bin/cat"]])[0;1;2;3];
 List.iter(fun names->check ~names ~brokers:["first";"second"]~servers:["bad\nserver"]())
  [[];["sh";"sh";"cat"];["";"a/b";"../etc/passwd";"../../tmp/x";"x\000y"]];
 for bits=0 to 1023 do let existing=List.mapi(fun i p->i,p)default_paths|>List.filter_map(fun(i,p)->if bits land(1 lsl i)<>0 then Some p else None)in
  check ~existing ~brokers:["first";"second"]()done;
 List.iter(fun existing->List.iter(fun mutate->let _,events,_,_,_,_=run ~existing ~mutate ~brokers:["first";"second"]true in
  for kind=0 to 2 do for fault=0 to List.length events do check ~fault ~kind ~existing ~mutate ~brokers:["first";"second"]()done done
 )[false;true])[[];default_paths];
 let random=Random.State.make[|0x4c4159;1729|]in
 for _=1 to 3000 do
  let existing=List.filter(fun _->Random.State.bool random)default_paths in
  let names=List.init(Random.State.int random 15)(fun _->String.init(Random.State.int random 15)(fun _->Char.chr(Random.State.int random 256)))in
  check ~existing ~existing_kind:(Random.State.int random 4)~names ~brokers:["";"next"]~mutate:(Random.State.bool random)()
 done;
 check ~names:(List.init 10000(fun i->"builtin"^string_of_int i))~twice:true();
 check ~brokers:[]();check ~servers:[]();
 Printf.printf"PASS: %d boot layout ordered VFS/state/getter/fault cases matched\n" !checked

let () =
 let root_table = Vfs.entries Vfs.root in
 Hashtbl.clear root_table;
 let broker_calls = ref [] and resolver_calls = ref 0 in
 let broker () =
  broker_calls := "broker" :: !broker_calls;
  if List.length !broker_calls = 1 then "configured" else "10.0.0.5" in
 let resolver () = incr resolver_calls; "10.0.0.6" in
 let existing = Vfs.new_file "existing shell" in
 Vfs.install "/bin/sh" existing;
 Boot_layout_runtime.lay_down_system broker resolver ["sh"; "wc"];
 let lookup path = Option.get (Vfs.lookup ~follow:false ~cwd:"/" path) in
 assert (lookup "/bin/sh" == existing);
 assert ((lookup "/tmp").mode = 0o1777);
 assert ((lookup "/dev/tty").kind = Vfs.Chr "tty");
 assert ((lookup "/bin/wc").kind = Vfs.Builtin "wc");
 assert ((lookup "/etc/localtime").kind = Vfs.Symlink "/usr/share/zoneinfo/Etc/UTC");
 assert (List.length !broker_calls = 2 && !resolver_calls = 1);
 assert (match Lwt.state (Vfs.read_string (lookup "/etc/hosts")) with
  | Lwt.Return text -> text = "127.0.0.1 localhost\n10.0.0.5 broker.internal\n"
  | _ -> false);
 print_endline "PASS: production boot population preserves existing nodes, modes, kinds and live getters."
