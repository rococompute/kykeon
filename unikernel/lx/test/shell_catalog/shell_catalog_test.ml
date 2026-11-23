module O=Catalog_original_shell
module N=Catalog_current_shell
module OR=Catalog_original_reload
module NR=Catalog_current_reload
module type Catalog=sig val builtins:string list val shell_builtins:string list val scope_canonical:Shell_scope.canonical end
module type Public=sig
 include Catalog
 val catalog_execute:string list->string option->(string*int)*string*string*string list list
end
let checks=ref 0
let check message condition=incr checks;if not condition then failwith message
let original=(module O:Public)and current=(module N:Public)
let catalogs(module C:Catalog)=C.builtins,C.shell_builtins
let suffixes values=let rec loop acc=function []->List.rev([]::acc)|(_::tail as values)->loop(values::acc)tail in loop[]values
let matrix values=List.map(fun one->List.map((==)one)values)values
let names(module C:Catalog)=C.builtins@C.shell_builtins@[C.scope_canonical.local_name;C.scope_canonical.dot_path]
let identity(module C:Catalog)=matrix(names(module C:Catalog)),matrix(suffixes C.builtins@suffixes C.shell_builtins)
let find name values=List.find((=)name)values
let literal_mutation(module C:Catalog)=
 let primary=find"echo"C.builtins and shell=find"echo"C.shell_builtins in
 let local=find"local"C.shell_builtins and dot=find"."C.shell_builtins in
 let mutate value f=let bytes=Bytes.unsafe_of_string value in let old=Bytes.get bytes 0 in
  Fun.protect~finally:(fun()->Bytes.set bytes 0 old)(fun()->Bytes.set bytes 0 'X';f())in
 mutate primary(fun()->shell==primary,String.get shell 0),
 mutate local(fun()->C.scope_canonical.local_name==local,String.get C.scope_canonical.local_name 0),
 mutate dot(fun()->C.scope_canonical.dot_path==dot,String.get C.scope_canonical.dot_path 0)
let ()=
 check"ordered catalogs differ"(O.builtins=N.builtins&&O.shell_builtins=N.shell_builtins);
 check"public catalogs gained duplicates"(List.length(List.sort_uniq compare N.builtins)=75&&List.length(List.sort_uniq compare N.shell_builtins)=41);
 check"literal/suffix identity matrices differ"(identity(module O)=identity(module N));
 let a=literal_mutation(module O)and b=literal_mutation(module N)in
 check"cross-catalog or cross-Shell literal mutation changed"(a=b);
 let native=Sys.backend_type=Sys.Native in
 let echoed,local,dot=a in
 check"echo alias probe lost backend sensitivity"(fst echoed=native);
 check"local alias probe lost backend sensitivity"(fst local=native);
 check"dot alias probe lost backend sensitivity"(fst dot=native);
 Printf.printf"PASS: 75/41 ordered catalogs, complete literal/list-suffix alias matrices and cross-Scope mutation (%s).\n%!"(if native then"native"else"bytecode")
let reload original=
 let first: (module Catalog)=if original then let module C=OR.Make()in(module C:Catalog)else let module C=NR.Make()in(module C:Catalog)in
 let module First=(val first:Catalog)in
 let root=First.builtins and shell=First.shell_builtins in
 let cell=Obj.repr(List.tl root)in let before=Obj.field cell 1 in
 Fun.protect~finally:(fun()->Obj.set_field cell 1 before)(fun()->
  Obj.set_field cell 1(Obj.repr(List.tl(List.tl(List.tl root))));
  let second:(module Catalog)=if original then let module C=OR.Make()in(module C:Catalog)else let module C=NR.Make()in(module C:Catalog)in
  let module Second=(val second:Catalog)in
  check"catalog static root was reconstructed on reload"(root==Second.builtins&&shell==Second.shell_builtins);
  check"catalog static mutation disappeared on reload"(List.nth Second.builtins 2="zsh");
  let handles=List.map(fun value->let slot=Weak.create 1 in Weak.set slot 0(Some value);slot)(suffixes root@suffixes shell)in
  Gc.full_major();Gc.full_major();check"static suffix became collectible"(List.for_all(fun slot->Weak.check slot 0)handles);
  root,shell,matrix(suffixes root@suffixes shell))
let ()=let old=reload true and fresh=reload false in check"reloaded mutated static catalog shapes differ"(old=fresh);
 Printf.printf"PASS: actual full-Shell functor reloads preserve root/suffix cells and unsafe tail mutations.\n%!"
let layout names=
 Hashtbl.reset(Vfs.entries Vfs.root);Vfs.next_ino:=2;
 let events=ref[]in
 Boot_layout_adapter.run{
  mkdir=Vfs.mkdir_p;set_mode=(fun node mode->node.Vfs.mode<-mode);
  make=(fun kind mode->match kind with
   |Boot_layout.Character name->Vfs.mk(Vfs.Chr name)mode
   |Boot_layout.Symbolic_link target->Vfs.mk(Vfs.Symlink target)mode
   |Boot_layout.Builtin name->check"boot layout copied catalog string"(List.exists((==)name)names);events:=name::!events;Vfs.mk(Vfs.Builtin name)mode);
  install=Vfs.install;lookup=Vfs.lookup~cwd:"/";write=Vfs.write_file;
  broker=(fun()->"");nameserver=(fun()->"1.1.1.1");dirname=Filename.dirname;
 }names;
 List.iter(fun name->List.iter(fun dir->match Vfs.lookup~cwd:"/"(dir^"/"^name)with
  |Some{Vfs.kind=Vfs.Builtin found;_}->check"installed builtin lost borrowed name"(found==name)
  |_->failwith"boot layout omitted builtin")["/bin";"/usr/bin"])names;
 List.rev !events
let run(module C:Public)argv script=ignore(layout C.builtins);C.catalog_execute argv script
let compare argv script=
 let old=run original argv script and fresh=run current argv script in
 check("public consumer differs: "^String.concat" "argv^Option.value script~default:"")(old=fresh)
let ()=
 let old=layout O.builtins and fresh=layout N.builtins in
 check"boot install catalog order differs"(old=fresh);
 check"boot omitted historical primary exclusions"(Vfs.lookup~cwd:"/""/bin/ugrep"=None&&Vfs.lookup~cwd:"/""/bin/bfs"=None);
 let all=List.sort_uniq Stdlib.compare(O.builtins@O.shell_builtins@["ugrep";"bfs";"not-a-command"])in
 List.iter(fun flags->compare("compgen"::flags)None)[["-b"];["-c"];["-A";"builtin"];["-A";"command"];["-b";"-c"];["-c";"sh"];["-c";"pa"]];
 List.iter(fun flags->compare("type"::flags@all)None)[[];["-t"];["-p"];["-P"]];
 compare("which"::all)None;compare("command"::"-v"::all)None;
 List.iter(fun name->compare[](Some("exec -a "^Shell_words.shell_quote name^" /missing/host ARG")))
  ["echo";"false";"pwd";"ugrep";"bfs";"cd";"compgen";"not-a-command"];
 Printf.printf"PASS: actual Bootlayout, compgen, type/which/command-v and exec-simple catalog consumers.\n%!"
let mutated_run(module C:Public)=
 let name=find"echo"C.builtins in let buffer=Bytes.unsafe_of_string name and first=name.[0]in
 Fun.protect~finally:(fun()->Bytes.set buffer 0 first)(fun()->Bytes.set buffer 0 'E';
  run(module C)["compgen";"-c"]None,run(module C)["type";"echo";"Echo"]None)
let ()=
 check"public consumers stopped observing literal mutation"(mutated_run original=mutated_run current);
 Printf.printf"PASS: %d concrete catalog checks including borrowed-name effects and consumer mutation.\n%!"!checks
