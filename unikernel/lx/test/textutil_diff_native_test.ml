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
  ensure"large options result parity"(old=current);ensure"options copied a large borrowed input"(b-.a<4096.);Printf.printf"diff options resource old=%.0f Source=%.0f B\n%!"a b)
 [List.init 200000(fun _->"ignored",None);[Bytes.to_string(Bytes.make(16*1024*1024)'x'),None]]
let ()=options();lifetimes_and_resources();Printf.printf"PASS: %d diff native options/order/fault/alias checks\n%!" !checks
