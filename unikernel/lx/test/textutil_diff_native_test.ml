module P=Textutil_diff_command
module Old=Ocaml_textutil_diff_native_original
module H=Textutil_diff_native_probe
module O=Ocaml_textutil_diff_native_hook
module N=Textutil_diff_native_hook
module New=Textutil_diff_command_adapter
let checks=ref 0
let ensure name good=incr checks;if not good then failwith name
let outcome body=try Ok(body())with error->Error(Printexc.to_string error)
let observed old args fault=
 H.reset();H.fault:=fault;
 let label=Bytes.to_string(Bytes.of_string"borrowed label")in let labels=[label]in H.labels:=Some labels;
 let result=try Ok(if old then O.options args else N.options args)with error->ensure"injected exception object"(Some error = !H.raised && (match !H.raised with Some original->original==error|_->false));Error(Printexc.to_string error)in
 (match result with Ok value->ensure"borrowed label list"(value.P.labels==labels)|_->());
 result,List.rev !H.events
let options()=
 let atoms=["u";"U";"q";"s";"r";"N";"B";"label";"strip-trailing-cr";"i";"w";"b";"Z";"version";"y";"e";"c";"C";"unknown";"";"\000\255"]in
 let random=Random.State.make[|1729;153|]in
 let cases=[[];["u",None];["U",Some"-4"];["U",Some"invalid"];["y",None;"e",None;"c",None;"C",None];["label",Some"one";"label",Some"two"]]@
  List.init 2000(fun _->List.init(Random.State.int random 35)(fun _->List.nth atoms(Random.State.int random(List.length atoms)),if Random.State.bool random then None else Some(string_of_int(Random.State.int random 17-8))))in
 List.iter(fun args->
  ensure"actual raw/public options parity"(Old.options args=New.options args);
  let old=observed true args max_int and current=observed false args max_int in ensure"option callback order/values"(old=current);
  let _,events=old in
  List.iteri(fun index _->ensure"option callback fault prefix"(observed true args(index+1)=observed false args(index+1)))events)cases;
 H.reset();ignore(O.options[]);let old_keys=List.rev !H.keys in
 H.reset();ignore(N.options[]);let new_keys=List.rev !H.keys in
 let aliases keys=List.map(fun a->List.map(fun b->a==b)keys)keys in
 ensure"cross-site native option-key aliases"(aliases old_keys=aliases new_keys);
 H.reset();ignore(O.options[]);let first=List.rev !H.keys in H.events:=[];H.keys:=[];ignore(O.options[]);let second=List.rev !H.keys in
 let old=List.map2(==)first second in
 H.reset();ignore(N.options[]);let first=List.rev !H.keys in H.events:=[];H.keys:=[];ignore(N.options[]);let second=List.rev !H.keys in
 ensure"repeated option literal site identities"(old=List.map2(==)first second);
 H.reset();ignore(N.options[]);
 ensure"option record evaluation order"(List.map(fun(a,b,_)->a^":"^b)(List.rev !H.events)=
 ["has:y";"has:e";"has:c";"has:C";"has:version";"has:Z";"has:b";"has:w";"has:i";"has:strip-trailing-cr";"values:label";"has:B";"has:N";"has:r";"has:s";"has:q";"int:U";"has:u";"has:U"])
let weak_options old ()=
 H.reset();
 let word=Bytes.to_string(Bytes.make 1000000 'x')in
 let args=[word,None]in
 let weak=Weak.create 2 in Weak.set weak 0(Some(Obj.repr args));Weak.set weak 1(Some(Obj.repr word));
 let states=ref[]in H.during:=(fun()->Gc.full_major();Gc.full_major();states:=List.init 2(Weak.check weak)::!states);
 let result=if old then O.options args else N.options args in
 H.during:=(fun()->());ignore(Sys.opaque_identity result);
 weak,List.rev !states
let lifetimes_and_resources()=
 let old,old_states=weak_options true()and current,new_states=weak_options false()in
 ensure"option borrowed argument phase lifetime"(old_states=new_states&&List.for_all((=)[true;true])old_states);
 Gc.full_major();Gc.full_major();ensure"options released after return"(List.init 2(Weak.check old)=[false;false]&&List.init 2(Weak.check current)=[false;false]);
 let measure fn args=ignore(fn args);Gc.full_major();let before=Gc.allocated_bytes()in let answer=fn args in Gc.allocated_bytes()-.before,answer in
 List.iter(fun args->let a,old=measure Old.options args and b,current=measure New.options args in
  ensure"large options result parity"(old=current);Printf.printf"diff options resource old=%.0f Source=%.0f B\n%!"a b;ensure"options copied a large borrowed input"(b-.a<4096.))
 [List.init 200000(fun _->"ignored",None);[Bytes.to_string(Bytes.make(16*1024*1024)'x'),None]]
let ()=options();lifetimes_and_resources();Printf.printf"PASS: %d diff native options/order/fault/alias checks\n%!" !checks
module D=Textutil_diff_adapter
let flags mode={P.strip_cr=mode land 1<>0;ignore_case=mode land 2<>0;all_space=mode land 4<>0;space_change=mode land 8<>0;trailing_space=mode land 16<>0}
let file lines missing :D.dfile={label="label";lines=Array.of_list lines;missing_nl=missing;time=0.}
let set_lines file lines=Obj.set_field(Obj.repr file)1(Obj.repr(Array.of_list lines))
let set_missing file missing=Obj.set_field(Obj.repr file)2(Obj.repr missing)
let capture body=try Ok(body())with error->
 (match !H.raised with Some original->ensure"pipeline exception object"(error==original)|_->());Error(Printexc.to_string error)
let changes_case old mode missing left right mutation fault=
 H.reset_effects();H.fault_at:=fault;
 let a=file left missing and b=file right(not missing)in
 let changes=ref 0 in
 H.on_step:=(fun event->match mutation,event with
 |1,"line:0"->set_missing a(not a.missing_nl);set_missing b(not b.missing_nl)
 |2,"length"->set_missing a(not a.missing_nl);set_missing b(not b.missing_nl)
 |3,"mapped-line"->incr changes;if !changes=1 then set_lines a[]else if !changes=2 then set_lines b["replacement"]
 |_->());
 let result=capture(fun()->if old then O.changes(flags mode)a b else N.changes(flags mode)a b)in
 let strings=List.concat_map(fun(a,b)->a@b)!H.key_arrays@left@right in
 let aliases=List.map(fun a->List.map(fun b->a==b)strings)strings in
 result,List.rev !H.effects,(List.rev !H.key_arrays,aliases),(Array.to_list a.lines,a.missing_nl,Array.to_list b.lines,b.missing_nl)
let pipelines()=
 let random=Random.State.make[|1827;154|]in
 let atom()=List.nth["";"x";"X";" \t";"x\r";"x ";"a\000\255"](Random.State.int random 7)in
 let cases=List.init 250(fun _->Random.State.int random 32,Random.State.bool random,List.init(Random.State.int random 7)(fun _->atom()),List.init(Random.State.int random 7)(fun _->atom()))in
 List.iter(fun(mode,missing,left,right)->
  let a=file left missing and b=file right(not missing)in ensure"actual raw/public changes"(Old.changes(flags mode)a b=New.changes(flags mode)a b);
  for mutation=0 to 3 do
   let old=changes_case true mode missing left right mutation max_int and current=changes_case false mode missing left right mutation max_int in
   if old<>current then failwith(Printf.sprintf"changes mode%d mutation%d missing%b left=%s right=%s old=%s new=%s"mode mutation missing(String.concat","left)(String.concat","right)(String.escaped(Marshal.to_string old[]))(String.escaped(Marshal.to_string current[])));incr checks;
   let _,events,_,_=old in List.iteri(fun index _->ensure"changes fault prefix/state"(changes_case true mode missing left right mutation(index+1)=changes_case false mode missing left right mutation(index+1)))events
  done)cases;
 List.iter(fun lines->List.iter(fun start->List.iter(fun count->
  let run old fault=H.reset_effects();H.fault_at:=fault;let a=file lines false in
   let result=capture(fun()->if old then O.blank a start count else N.blank a start count)in result,List.rev !H.effects in
  let old=run true max_int and current=run false max_int in ensure"blank slice/scan/error"(old=current);
  let _,events=old in List.iteri(fun index _->ensure"blank fault prefix"(run true(index+1)=run false(index+1)))events;
  let a=file lines false in ensure"actual raw/public blank"(outcome(fun()->Old.blank a start count)=outcome(fun()->New.blank a start count)))
 [min_int;-1;0;1;2;5;max_int])[min_int;-1;0;1;3;max_int])[[];[""];[" ";"\t";"x"]];
 let blocks=[{P.old_start=0;old_count=1;new_start=0;new_count=1};{P.old_start=1;old_count=0;new_start=1;new_count=1}]in
 List.iter(fun unified->List.iter(fun context->
  let run old fault=H.reset_effects();H.fault_at:=fault;
   let a=file["old";"same"]false and b=file["new";"inserted";"same"]true in
   let iso time=H.step"time";Printf.sprintf"t%.0f"time in
   let result=capture(fun()->if old then O.render iso unified context a b blocks else N.render iso unified context a b blocks)in result,List.rev !H.effects in
  let old=run true max_int and current=run false max_int in ensure"render conversion/selection/time order"(old=current);
  let _,events=old in List.iteri(fun index _->ensure"render map/formatter fault prefix"(run true(index+1)=run false(index+1)))events;
  let a=file["old";"same"]false and b=file["new";"inserted";"same"]true in
  ensure"actual raw/public render"(Old.render string_of_float unified context a b blocks=New.render string_of_float unified context a b blocks))[-1;0;1;3;max_int])[false;true]
let ()=pipelines();Printf.printf"PASS: %d diff native policy comparisons including array/live-field/map/fault scopes\n%!" !checks
let weak_changes old()=
 let a=file["first";"second"]true and b=file["first";"third"]false in let options=flags(Sys.opaque_identity 6)in
 H.watch[Obj.repr a;Obj.repr b;Obj.repr a.lines;Obj.repr b.lines;Obj.repr options];
 if old then O.changes options a b else N.changes options a b
let weak_blank old()=
 let a=file[" ";"\t";" "]false in H.watch[Obj.repr a;Obj.repr a.lines];
 if old then O.blank a 0 3 else N.blank a 0 3
let weak_render old()=
 let a=file["a"]false and b=file["b"]false in
 let blocks=List.init(Sys.opaque_identity 2)(fun index->{P.old_start=index;old_count=0;new_start=index;new_count=0})in
 H.watch[Obj.repr a;Obj.repr b;Obj.repr blocks];
 if old then O.render string_of_float false 3 a b blocks else N.render string_of_float false 3 a b blocks
let pipeline_lifetimes()=
 let compare label invoke=
  let run old=H.reset();H.skip_format:=true;invoke old;H.on_step:=(fun _->());let during=List.rev !H.weak_states in
   Gc.full_major();Gc.full_major();let after=Array.to_list(Array.map(fun weak->Weak.check weak 0)!H.weak_slots)in during,after in
  let old=run true and current=run false in
  let describe (events,after)=
   let bits values=String.concat ""(List.map(fun value->if value then "1"else "0")values)in
   String.concat ";"(List.map(fun(name,values)->name^":"^bits values)events)^";after:"^bits after in
  if old<>current then failwith(Printf.sprintf"%s lifetime mismatch old=%s current=%s"label(describe old)(describe current));
  ensure(label^" terminal release")(List.for_all not(snd old));
  Printf.printf"diff %s full raw/Source borrowed-file/array/operand Weak phases match\n%!"label in
 compare"changes"(fun old->ignore(weak_changes old()));compare"blank"(fun old->ignore(weak_blank old()));compare"render"(fun old->ignore(weak_render old()));H.skip_format:=false
let pipeline_resources()=
 let measure fn=ignore(fn());Gc.full_major();let before=Gc.allocated_bytes()in let answer=fn()in Gc.allocated_bytes()-.before,answer in
 let a=file(List.init 200000(fun _->"x"))false and b=file(List.init 200000(fun _->"x"))true in
 let original,old=measure(fun()->Old.changes(flags 0)a b)and source,current=measure(fun()->New.changes(flags 0)a b)in
 ensure"large changes value"(old=current);ensure"changes added input-dependent copies"(source-.original<4096.);
 Printf.printf"diff changes 200k-line allocation old=%.0f Source=%.0f B\n%!"original source;
 let a=file(List.init 200000(fun _->" "))false in
 let original,old=measure(fun()->Old.blank a 0 200000)and source,current=measure(fun()->New.blank a 0 200000)in
 ensure"large blank value"(old=current);ensure"blank added copies"(source-.original<4096.);
 Printf.printf"diff blank 200k-line allocation old=%.0f Source=%.0f B\n%!"original source;
 let blocks=List.init 1000000(fun _->{P.old_start=0;old_count=0;new_start=0;new_count=0})in
 let convert blocks=List.map(fun block->block.P.old_start,block.old_count,block.new_start,block.new_count)blocks in
 let original()=let native=convert blocks in if Sys.opaque_identity false then string_of_int(List.length native)else string_of_int(List.length native)in
 let source()=let render _ _ native=string_of_int(List.length native)in
  P.prepare_render convert (fun _ _ a b values->render a b values)render ()false 3 ()()blocks in
 let a,old=measure original and b,current=measure source in
 ensure"million-block native TMC map"(old=current);ensure"render introduced list copies"(b-.a<4096.);
 Printf.printf"diff render 1M-block allocation old=%.0f Source=%.0f B\n%!"a b
let ()=pipeline_lifetimes();pipeline_resources();Printf.printf"PASS: %d complete diff native policy checks\n%!" !checks

let ()=
 List.iter(fun index->List.iter(fun count->List.iter(fun missing->
  ensure"signed last-line arithmetic"(P.keyed_line(flags 0)index count missing "line"=
   P.comparison_key(flags 0)(index=count-1)missing "line"))[false;true])
 [min_int;min_int+1;-1;0;1;max_int-1;max_int])[min_int;-1;0;1;max_int];
 Printf.printf"PASS: %d diff native complete/signed-index checks\n%!" !checks
