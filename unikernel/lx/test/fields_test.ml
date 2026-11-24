open Lwt.Infix
module R=Ocaml_fields_reference
module F=Shell_fields
module A=struct
 let marked ~variable ~command ~arithmetic ~environment ~split ~ifs text =
  Shell_fields_native.marked variable command arithmetic environment split ifs text
 let fields = Shell_fields_native.fields
 let paths ~lookup ~entries pattern = Shell_fields_native.paths lookup entries pattern
end
exception Fault
let checked=ref 0
let same label expected actual = incr checked; if expected<>actual then failwith("field expansion differs: "^label^" #"^string_of_int !checked)
let view value=value.F.marked_text,value.marked_unquoted,value.marked_literal,value.marked_at
let model (text,u,l,a)={F.marked_text=text;marked_unquoted=u;marked_literal=l;marked_at=a}
let capture ?failure ~glob ~split ~pattern ~ifs original word =
 let events=ref [] and count=ref 0 in
 let env=ref["IFS",ifs;"HOME","home *";"HOME","ignored";"OLDPWD","old\\path"] and cwd=ref "first/cwd" in
 let emit event=events:=event::!events;let index= !count in incr count;if Some index=failure then raise Fault in
 let request kind payload =
  emit(kind^".start",payload);
  Lwt.pause() >|=fun()->
  emit(kind^".end",payload);
  if payload="mutate" then (env:=["IFS",":";"HOME","changed ?"];cwd:="later/cwd");
  if payload="empty" then "" else if payload="mutate" then "x y::z"
  else if kind="command" then payload^"\n\n" else payload
 in
 let environment()=emit("environment",""); !cwd,!env in
 let variable=request "variable" and command=request "command" and arithmetic=request "arithmetic" in
 let paths pat=emit("glob",pat);if String.contains pat 'x' then ["x one";"x two"]else []in
 let run()=
  (if original then R.marked ~variable ~command ~arithmetic ~environment ~split:(split && not pattern) ~ifs word
   else A.marked ~variable ~command ~arithmetic ~environment ~split:(split && not pattern) ~ifs word >|=view)
  >|=fun value->
  let current_ifs=Option.value ~default:" \t\n"(List.assoc_opt "IFS" !env)in
  let positions=["one";"two words";""]in
  let fields=if original then R.fields ~glob_paths:paths ~glob ~split ~pattern ~positions ~ifs:current_ifs value
   else A.fields paths(F.expand_fields glob split pattern positions current_ifs(model value))in
  value,fields
 in
 let result=try Ok(Lwt_main.run(run()))with Fault->Error "fault"|Invalid_argument m->Error("invalid:"^m)in
 result,List.rev !events,!env,!cwd
let check ?failure ?(glob=true) ?(split=true) ?(pattern=false) ?(ifs=" \t\n") word =
 same (String.escaped word)
  (capture ?failure ~glob ~split ~pattern ~ifs true word)
  (capture ?failure ~glob ~split ~pattern ~ifs false word)
let marker kind text="\001"^String.make 1 kind^text^"\002"
let path_capture ?failure ?(changing=false) ?(bad_name=false) original pattern =
 let events=ref [] and count=ref 0 in
 let emit event=events:=event::!events;let index= !count in incr count;if Some index=failure then raise Fault in
 let names=List.map(fun name->name,R.File)["a";"b";"x one";"dir";".hidden";"*";"[x]";"back\\slash"]in
 let lookup path=
  emit("lookup",path);
  if changing && !count mod 7=0 then None else
  match path with
  | "."|"/"->Some(R.Dir(if bad_name then ["",R.File]else names))
  | "dir"|"/dir"->Some(R.Dir["a",R.File;"inner",R.Dir[];".dot",R.File])
  | "dir/inner"|"/dir/inner"->Some(R.Dir["z",R.File])
  | _->if List.mem path["a";"b";"x one";".hidden";"*";"[x]";"back\\slash";
     "/a";"/b";"/x one";"/.hidden";"/*";"/[x]";"/back\\slash";
     "dir/a";"dir/.dot";"dir/inner/z";"/dir/a";"/dir/.dot";"/dir/inner/z"]then Some R.File else None
 in
 let entries node=emit("entries","");match node with R.Dir xs->xs|R.File->assert false in
 let run()=if original then R.glob_paths ~lookup ~entries pattern else
   A.paths pattern
    ~lookup:(fun path->match lookup(if path=""then"."else path)with
      |None->None|Some(R.Dir _ as node)->Some(F.Path_directory node)|Some R.File->Some F.Path_file)
    ~entries:(fun node->List.map fst(entries node))in
 let result=try Ok(run())with Fault->Error "fault"|Invalid_argument m->Error("invalid:"^m)in
 result,List.rev !events
let check_path ?failure ?changing ?bad_name pattern=
 same("path "^String.escaped pattern)
  (path_capture ?failure ?changing ?bad_name true pattern)
  (path_capture ?failure ?changing ?bad_name false pattern)
let ()=
 List.iter(fun split->for a=0 to 255 do
  check ~split(String.make 1(Char.chr a));
  for b=0 to 255 do check ~split(String.init 2(function 0->Char.chr a|_->Char.chr b))done
 done)[false;true];
 List.iter(fun kind->List.iter(fun payload->
  let word=marker kind payload in
  List.iter(fun w->List.iter(fun ifs->List.iter(fun split->List.iter(fun glob->List.iter(fun pattern->
   check ~glob ~split ~pattern ~ifs w
  )[false;true])[false;true])[false;true])[" \t\n";"";":";" \255";"x"]) [word;"x"^word;word^"*";word^marker 't' "";word^marker 'v' "mutate"^marker 'V' ":a::";String.sub word 0(String.length word-1)]
 )["";"@";"@}";"*?[]\\";"empty";"mutate";"a b::c\n\n";"+";"-";"agent";"root";"\000\255"])
 ['v';'V';'c';'C';'a';'A';'t';'T';'!';'\255'];
 let effects=marker 'v' "mutate"^marker 't' ""^marker 'c' "x\n\n"^marker 'A' "arithmetic"^marker 'V' "a:x"in
 for failure=0 to 13 do check ~failure effects done;
 let paths=["";"/";"//";"*";".*";"\\.*";"*/";"*/*";"*/*/";"dir/*";"dir/inner/*";
  "dir/inner/z";"/dir//inner/z";"a/";"a/z";"missing";"missing/*";"a";"\\*";"\\[x]";
  "[ab]";"[!a]";"[[:alpha:]]*";"?";"**";"*/*/*";"/dir/*/z";"back\\\\slash"]in
 List.iter(fun pattern->check_path pattern;check_path ~changing:true pattern;check_path ~bad_name:true pattern;
  for failure=0 to 15 do check_path ~failure pattern done)paths;
 let rng=Random.State.make[|0x4649454c;0x534f4d41|]in
 let alphabet="abx/.*?[]\\ \000\255\001\002\003\004\005vVcCaAtT@\n:"in
 for _=1 to 10000 do
  let text=String.init(Random.State.int rng 70)(fun _->alphabet.[Random.State.int rng(String.length alphabet)])in
  check ~glob:(Random.State.bool rng) ~split:(Random.State.bool rng) ~pattern:(Random.State.bool rng) text;
  check_path ~changing:(Random.State.bool rng) text
 done;
 List.iter check [String.make(1024*1024)'a';marker 'V'(String.make(1024*1024)'x');
   marker 'c'(String.make 65536 '\n');String.init 65536(fun i->Char.chr(i mod 256))];
 Printf.printf "PASS: %d marked-word, field and pathname result/effect comparisons match original OCaml, including async mutations, faults, malformed markers, hidden paths and repeated directory lookups.\n" !checked
