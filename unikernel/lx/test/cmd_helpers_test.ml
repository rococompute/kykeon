open Lwt.Infix
module O=Ocaml_cmd_helpers_reference
module A=Cmd_helpers_adapter
module P=Cmd_helpers
let checked=ref 0
let observe f=try Ok(f())with e->Error(Printexc.to_string e)
let native={
 P.length_word=O.String.length;substring=O.String.sub;split=O.String.split_on_char;map_text=O.List.map;concat=O.String.concat;
 trim=O.String.trim;integer=O.int_of_string_opt}
let compare_case ?fault ?(kind=0) label old fresh=
 let apply fn=O.events:=[];O.count:=0;O.after:=fault;O.failure:=kind;
  let value=observe fn in value,List.rev !(O.events)in
 let left=apply old and right=apply fresh in
 incr checked;if left<>right then failwith(Printf.sprintf"Cmd helpers %s #%d differs: %s / %s"label !checked(String.concat"|"(snd left))(String.concat"|"(snd right)))
let context ?(env=[]) ?(cwd="/") err={Cmd.cwd;env;err;out=(fun _->Lwt.return_unit);stdin=Cmd.no_input;piped=false;
 run=(fun _ ~stdin:_ ~out:_->Lwt.return 0)}
let strings_case ?fault ?kind prefix text count=
 compare_case ?fault ?kind"starts"(fun()->O.starts_with prefix text)(fun()->P.starts_with native prefix text);
 compare_case ?fault ?kind"ends"(fun()->O.ends_with prefix text)(fun()->P.ends_with native prefix text);
 compare_case ?fault ?kind"drop"(fun()->O.drop count text)(fun()->P.drop native count text);
 compare_case ?fault ?kind"lines"(fun()->O.lines text)(fun()->P.lines native text);
 compare_case ?fault ?kind"unlines"(fun()->O.unlines[prefix;text;""])(fun()->P.unlines native[prefix;text;""])
let test_identity ()=
 let text=Bytes.to_string(Bytes.of_string"value")and key=Bytes.to_string(Bytes.of_string"key")in
 let opts=[key,Some text;key,None;key,Some text]in
 let env=[key,text;key,"second"]in
 let c=context ~env(fun _->Lwt.return_unit)in
 if O.getenv c key<>Cmd.getenv c key then failwith"environment mismatch";
 (match Cmd.getenv c key with Some value when value==text->()|_->failwith"env string identity");
 (match Cmd.value opts key with Some value when value==text->()|_->failwith"option value identity");
 if Cmd.value opts key!=O.value opts key then failwith"option container identity";
 if not(List.for_all(fun value->value==text)(Cmd.values opts key))then failwith"option values identity";
 if Cmd.join""text!=text then failwith"empty path join copies name";
 (* Checked drop-last-empty must return the original split list when intact. *)
 let parts=[text;String.make(64*1024*1024)'x']in
 let supplied={A.strings with P.split=(fun _ _->parts)}in
 Gc.full_major();let before=Gc.allocated_bytes()in
 let actual=P.lines supplied"ignored"in let allocation=Gc.allocated_bytes()-.before in
 if actual!=parts||allocation>65536. then failwith"lines copied a large unused tail";
 let trimmed=P.lines{A.strings with P.split=(fun _ _->[text;""])}"ignored"in
 if List.hd trimmed!=text then failwith"trimmed line string identity";
 checked:= !checked+6
let phase cancel f=match try `Promise(f())with e->`Thrown(Printexc.to_string e)with
|`Thrown error->"throw",Error error
|`Promise promise->let state=match Lwt.state promise with Lwt.Return _->"return"|Lwt.Fail e->"fail:"^Printexc.to_string e|Lwt.Sleep->"sleep"in
 if cancel then Lwt.cancel promise;state,observe(fun()->Lwt_main.run promise)
let usage mode=
 let run old=
  let trace=ref[]in
  let err text=trace:=text::!trace;match mode with
   |0->Lwt.return_unit|1->failwith"usage throw"|2->Lwt.fail(Failure"usage fail")
   |3->Lwt.pause()|4->Lwt.pause()>>=fun()->Lwt.fail(Failure"usage delayed fail")
   |_->fst(Lwt.task())in
  let c=context err in
  let value=ref 73 in
  let result=phase(mode=5)(fun()->if old then O.usage c"cmd""message"value else Cmd.usage c"cmd""message"value)in
  (match snd result with Ok returned when returned!=value->failwith"usage value identity"|_->());
  result,List.rev !trace in
 if run true<>run false then failwith"usage promise scope changed";incr checked
let[@inline never] retained_usage old=
 let marker=Bytes.make(1024*1024)'x'in let weak=Weak.create 1 in Weak.set weak 0(Some marker);
 let promise,wake=Lwt.task()in
 let c=context ~env:["large",Bytes.unsafe_to_string marker](fun _->ignore(Bytes.length marker);promise)in
 let mapped=if old then O.usage c"cmd""message"17 else Cmd.usage c"cmd""message"17 in
 weak,mapped,wake
let gc_usage ()=
 let old,op,ow=retained_usage true and fresh,np,nw=retained_usage false in
 Gc.full_major();Gc.full_major();if Weak.check old 0||Weak.check fresh 0 then failwith"usage mapper retains context";
 Lwt.wakeup ow();Lwt.wakeup nw();if Lwt_main.run op<>17||Lwt_main.run np<>17 then failwith"usage result changed";incr checked
let sorted ?fault ?(kind=0) ?(mutate=false) names=
 let table=Hashtbl.create 8 in
 List.iteri(fun index name->Hashtbl.add table name(Vfs.new_file(string_of_int index)))names;
 let node=Vfs.mk(Vfs.Dir table)0o755 in
 let ops:(Vfs.node,(string,Vfs.node)Hashtbl.t)A.entry_operations={
  table=(fun node->match node.Vfs.kind with Vfs.Dir table->Some table|_->None);
  snapshot=(fun table->O.Hashtbl.fold(fun key value acc->(key,value)::acc)table[]);
  sort=O.List.sort(P.compare_entry O.compare)}in
 let apply old=
  node.kind<-Vfs.Dir table;O.events:=[];O.count:=0;O.after:=fault;O.failure:=kind;O.observed_pairs:=[];
  O.mutation:=(fun()->if mutate then node.kind<-Vfs.Chr"changed");
  let result=observe(fun()->let result=if old then O.sorted_entries node else P.entries {P.entry_table=ops.table;snapshot=ops.snapshot;sort=ops.sort}(P.entries_start node)in
   let identities=List.map(fun pair->List.exists(fun original->pair==original)!(O.observed_pairs))result in
   List.map(fun(name,node)->name,node.Vfs.ino)result,identities)in
  result,List.rev !(O.events),(match node.kind with Vfs.Dir _->true|_->false)in
 if apply true<>apply false then failwith"directory snapshot/sort/comparator order changed";incr checked
let binary ()=
 for byte=0 to 255 do
  let text=String.make 1(Char.chr byte)in
  if O.is_binary text<>Cmd.is_binary text then failwith"binary byte mismatch";incr checked
 done;
 List.iter(fun size->List.iter(fun position->
  let bytes=Bytes.make size 'x'in if position>=0&&position<size then Bytes.set bytes position '\000';
  let text=Bytes.unsafe_to_string bytes in
  O.after:=None;
  if O.is_binary text<>Cmd.is_binary text then failwith"binary window mismatch";incr checked
 )[-1;0;255;256;65535;65536;size-1])[0;1;256;65535;65536;65537;1048576]
let large ()=
 O.after:=None;
 let million=1000000 in
 let text=String.make(64*1024*1024)'x'in
 if Cmd.lines text<>O.lines text then failwith"large lines";incr checked;
 let values=List.init million(fun _->"x")in
 if Cmd.unlines values<>O.unlines values then failwith"large unlines";incr checked;
 let options=List.init million(fun _->"key",Some"value")in
 if Cmd.value options"key"<>O.value options"key"||List.length(Cmd.values options"key")<>million then failwith"large option lists";incr checked;
 let environment=List.init million(fun _->"key","value")in
 if Cmd.getenv(context ~env:environment(fun _->Lwt.return_unit))"missing"<>O.getenv(context ~env:environment(fun _->Lwt.return_unit))"missing"then failwith"large environment";incr checked
let ()=
 let words=["";"/";"//";"a";"a/";"a//";"a\000b";"\255\n";"\n\n";" 1 ";"-0x10";"0b101";"1_000";"999999999999999999999999"]in
 List.iter(fun prefix->List.iter(fun text->List.iter(fun count->strings_case prefix text count)
 [min_int;-1;0;1;String.length text;String.length text+1;max_int])words)words;
 List.iter(fun prefix->List.iter(fun text->for kind=0 to 2 do for fault=0 to 3 do strings_case ~fault ~kind prefix text 1 done done)words)words;
 List.iter(fun dir->List.iter(fun name->compare_case"join"(fun()->O.join dir name)(fun()->P.join native dir name))words)words;
 List.iter(fun value->let opts=["n",Some value;"other",Some"9"]in
  for fault=0 to 2 do for kind=0 to 2 do
   compare_case ~fault ~kind"int_value"(fun()->O.int_value opts"n"~default:17)(fun()->P.int_value native (=) opts"n"17)
  done done;
  compare_case"int_value"(fun()->O.int_value opts"n"~default:min_int)(fun()->P.int_value native (=) opts"n"min_int))words;
 let rng=Random.State.make[|1729;0x48454c50|]in
 let word()=List.nth words(Random.State.int rng(List.length words))in
 for _=1 to 10000 do
  let key=word()and text=word()in
  let options=List.init(Random.State.int rng 20)(fun _->word(),if Random.State.bool rng then Some(word())else None)in
  let environment=List.init(Random.State.int rng 20)(fun _->word(),word())in
  let c=context ~env:environment(fun _->Lwt.return_unit)in
  compare_case"lookup"(fun()->O.has options key,O.value options key,O.values options key,O.getenv c key)
   (fun()->Cmd.has options key,Cmd.value options key,Cmd.values options key,Cmd.getenv c key);
  strings_case key text(Random.State.int rng 30-10)
 done;
 List.iter(fun cwd->List.iter(fun path->
  let c=context ~cwd(fun _->Lwt.return_unit)in
  compare_case"absolute"(fun()->O.abs c path)(fun()->P.absolute(fun cwd path->O.Vfs.normalize ~cwd path)cwd path))words)words;
 List.iter(fun names->List.iter(fun mutate->sorted ~mutate names;
  for kind=0 to 2 do for fault=0 to 12 do sorted ~fault ~kind ~mutate names done done)[false;true])
 [[];["one"];["z";"a";"m"];["same";"same"];words];
 O.after:=None;let node=Vfs.mk(Vfs.Chr"null")0o666 in
 if O.sorted_entries node<>Cmd.sorted_entries node then failwith"non-directory entries";incr checked;
 for mode=0 to 5 do usage mode done;
 test_identity();binary();large();gc_usage();
 if Lwt_main.run(Cmd.no_input())<>Lwt_main.run(O.no_input())then failwith"no_input";incr checked;
 Printf.printf"PASS: %d Cmd helper value/error/identity/primitive-order/snapshot/promise/Weak-GC/large-input comparisons matched\n" !checked

(* Compile-time witnesses preserve the original public inferred APIs. *)
let _has_int : (int*unit)list->int->bool = Cmd.has
let _has_function_payload : (int*(unit->unit))list->int->bool = Cmd.has
let _value_int : (int*int option)list->int->int option = Cmd.value
let _values_pair : ((bool*float)*int option)list->bool*float->int list = Cmd.values
let _int_value_int : (int*string option)list->int->default:int->int = Cmd.int_value
let generic_key label keys query=
 let options=List.mapi(fun i key->key,Some(i+1))keys in
 compare_case(label^" has")(fun()->O.has options query)(fun()->Cmd.has options query);
 compare_case(label^" value")(fun()->O.value options query)(fun()->Cmd.value options query);
 compare_case(label^" values")(fun()->O.values options query)(fun()->Cmd.values options query);
 let numbers=List.mapi(fun i key->key,Some(Printf.sprintf" %d "(i+1)))keys in
 compare_case(label^" int_value")(fun()->O.int_value numbers query ~default:17)
  (fun()->P.int_value native (=) numbers query 17)
let generic_regressions ()=
 generic_key"int"[1;2;1]1;generic_key"bool"[true;false;true]true;
 let nan=Int64.float_of_bits 0x7ff8000000000017L and other=Int64.float_of_bits 0x7ff8000000000023L in
 List.iter(fun query->generic_key"float"[nan;other;infinity;neg_infinity;0.;-0.]query)[nan;other;0.;infinity];
 generic_key"nested"[(1,[true;false]);(2,[]);(1,[true;false])](1,[true;false]);
 let f=Sys.opaque_identity(fun x->x+1)and g=Sys.opaque_identity(fun x->x+2)in
 generic_key"same function"[f]f;generic_key"distinct function"[f]g;
 generic_key"nested function"[(0,f);(1,g)](1,g);
 generic_key"nested differing int"[(0,f)](1,g);
 if not(Cmd.has[nan,()]nan)||Cmd.value[nan,Some 7]nan<>None then failwith"compare/equal NaN distinction lost";
 if not(Cmd.has[1,f]1)then failwith"membership inspected payload";
 let selected=Some f in let options=[1,selected;2,Some g]in
 let result=Cmd.value options 1 in
 if result!=selected then failwith"generic option container identity";
 (match Cmd.values options 1 with[value]when value==f->()|_->failwith"generic payload identity");
 let order=ref[]in
 ignore(P.has(fun stored query->order:=(stored,query)::!order;Stdlib.compare stored query)[1,();2,()]9);
 if List.rev !order<>[1,9;2,9]then failwith"membership comparator order";
 order:=[];ignore(P.value(fun stored query->order:=(stored,query)::!order;stored=query)[1,Some 1;2,Some 2]9);
 if List.rev !order<>[1,9;2,9]then failwith"value equality order";
 order:=[];ignore(P.values List.filter_map(fun stored query->order:=(stored,query)::!order;stored=query)[1,Some 1;2,None]9);
 if List.rev !order<>[1,9;2,9]then failwith"values equality order";
 let options=List.init 1000000(fun _->1,Some 7)in
 let allocate f=Gc.full_major();let before=Gc.allocated_bytes()in let result=f()in result,Gc.allocated_bytes()-.before in
 let old,baseline=allocate(fun()->O.values options 1)in
 let fresh,actual=allocate(fun()->Cmd.values options 1)in
 if old<>fresh||actual>baseline+.65536. then failwith"generic values allocation amplified";
 Printf.printf"Cmd generic million values: %.0f/%.0f allocated bytes native/Source\n"baseline actual;
 checked:= !checked+9;
 Printf.printf"PASS: %d total Cmd helper comparisons including generic APIs/comparison/payload/allocation guards\n" !checked
let ()=generic_regressions()
