module P=Sed_policy
module F=Ocaml_sed_adapter_reference
exception Fault of int ref
let checked=ref 0
let substitute original native regex parts global nth text=
 if original then F.substitute_with native regex parts ~global ~nth text
 else P.substitute_with native regex parts global nth text
let flatten original body instruction opening closing program=
 if original then F.flatten ~body ~instruction ~opening ~closing program
 else P.flatten body instruction opening closing program

type node={id:int;mutable children:node list option;mutable label:string}
type operation=Leaf of node|Open of node*int ref|Close of string ref
let node id children={id;children;label=string_of_int id}
let fixture()=
 let a=node 1 None and b=node 2 None and c=node 3 None in
 let inner=node 4(Some[b])in let root=node 5(Some[a;inner])in
 [root;c],[a;b;c;inner;root]
let flatten_observe original fault mutate=
 let program,nodes=fixture()and events=ref[]and left=ref fault and targets=ref[]in
 let error=Fault(ref 19)and close=Close(ref"close")in
 let log event=events:=event::!events;match !left with None->()|Some 0->raise error|Some n->left:=Some(n-1)in
 let body value=log("body:"^string_of_int value.id);
  if mutate && value.id=5 then (List.find(fun n->n.id=4)nodes).label<-"mutated";
  value.children in
 let instruction value=log("instruction:"^string_of_int value.id);
  if mutate then List.iter(fun target->target:= !target+100)!targets;Leaf value in
 let opening value target=log(Printf.sprintf"opening:%d:%d"value.id !target);targets:=target::!targets;Open(value,target)in
 let result=try
  let operations=flatten original body instruction opening close program in
  Array.iter(function Leaf value|Open(value,_)->if not(List.exists((==)value)nodes)then failwith"flatten node identity changed"|Close _ as value->if value!=close then failwith"flatten canonical close identity changed")operations;
  let values=Array.to_list(Array.map(function Leaf value->`Leaf(value.id,value.label)|Open(value,target)->
    if not(List.exists((==)target)!targets)then failwith"flatten target identity changed";`Open(value.id,!target)|Close _->`Close)operations)in
  `Return values
 with actual->if actual!=error then raise actual else`Thrown
 in
 result,List.rev !events
let ()=
 List.iter(fun mutate->List.iter(fun fault->
  incr checked;if flatten_observe true fault mutate<>flatten_observe false fault mutate then failwith"flatten outcome/effect-prefix/alias/mutation differed"
 )(None::List.init 24(fun n->Some n)))[false;true];
 let leaf=node 0 None in let program=ref[leaf]in
 for id=1 to 25000 do program:=[node id(Some !program)]done;
 List.iter(fun original->
  let close=Close(ref"large-close")in
  let ops=flatten original(fun n->n.children)(fun n->Leaf n)(fun n target->Open(n,target))close !program in
  if Array.length ops<>50001 then failwith"unbounded flatten length changed";
  Array.iteri(fun index->function Open(_,target)->if !target<>50001-index then failwith"large flatten target changed"|Close _ as value->if value!=close then failwith"large canonical close copied"|Leaf n->if n!=leaf then failwith"large leaf copied")ops
 )[true;false];
 Printf.printf"sed policy native: %d flatten effect/fault/mutation/physical-alias cases and 25,000 nested blocks passed\n%!"!checked

let weak_handles=ref(fun()->[||])
let weak_seen=ref[]
let weak value=let cell=Weak.create 1 in Weak.set cell 0(Some value);fun()->Weak.check cell 0
let sample()=Gc.full_major();Gc.full_major();(!weak_handles)()
let record phase=weak_seen:=(phase,sample())::!weak_seen
let[@inline never] weak_body marker value=record"body";ignore(Sys.opaque_identity(marker,value));value.children
let[@inline never] weak_instruction marker value=record"instruction";ignore(Sys.opaque_identity(marker,value));Leaf value
let[@inline never] weak_opening marker value target=record"opening";ignore(Sys.opaque_identity(marker,value,target));Open(value,target)
let[@inline never] weak_flatten_construct original=
 let body=ref"body provider"and instruction=ref"instruction provider"and opening=ref"opening provider"and close=ref"closing value"in
 let program,_=fixture()in
 let roots=[weak body;weak instruction;weak opening;weak close;weak program]in
 weak_handles:=(fun()->Array.of_list(List.map(fun check->check())roots));
 flatten original(weak_body body)(weak_instruction instruction)(weak_opening opening)(Close close)program
let weak_flatten_observe original=
 weak_seen:=[];let result=weak_flatten_construct original in
 let terminal=sample()in ignore(Sys.opaque_identity result);List.rev !weak_seen,terminal
let ()=
 let old=weak_flatten_observe true and fresh=weak_flatten_observe false in
 if old<>fresh then begin
  let flags a=String.concat"/"(Array.to_list(Array.map string_of_bool a))in
  let show(rows,terminal)=String.concat","(List.map(fun(name,row)->name^":"^flags row)rows)^" terminal="^flags terminal in
  Printf.eprintf"flatten Weak old=%s Source=%s\n%!"(show old)(show fresh);failwith"flatten providers/canonical close/consumed-program lifetimes changed"
 end;
 let rows,terminal=old in
 if List.map fst rows<>["body";"body";"body";"body";"body";"opening";"instruction";"opening";"instruction";"instruction"]||terminal<>[|false;false;false;true;false|]then failwith"flatten Weak oracle lost provider/map/close sensitivity";
 Printf.printf"sed policy native: body/map provider and consumed-program Weak lifetimes match each backend\n%!"

let[@inline never] weak_exec marker _ _ _=record"exec";ignore(Sys.opaque_identity marker);None
let[@inline never] weak_length marker text=record"length";ignore(Sys.opaque_identity marker);String.length text
let[@inline never] weak_substring marker text position count=record"substring";ignore(Sys.opaque_identity(marker,text));String.sub text position count
let[@inline never] weak_substitute_construct original=
 let exec=ref"exec"and length=ref"length"and substr=ref"substring"and unused=ref"unused"and regex=ref"regex"in
 let parts=[P.Lit(String.make 65536 'r')]and text=String.make 65536 't'in
 let roots=[weak exec;weak length;weak substr;weak unused;weak regex;weak parts;weak text]in
 weak_handles:=(fun()->Array.of_list(List.map(fun check->check())roots));
 let native={P.regex_exec=weak_exec exec;native_length=weak_length length;native_substring=weak_substring substr;
  group_offset=(fun _->ignore(Sys.opaque_identity unused);0,0);group_text=(fun _ _->"");native_character=(fun text position->String.make 1 text.[position])}in
 substitute original native regex parts true 1 text
let weak_substitute_observe original=
 weak_seen:=[];let result=weak_substitute_construct original in let terminal=sample()in
 ignore(Sys.opaque_identity result);List.rev !weak_seen,terminal
let ()=
 let old=weak_substitute_observe true and fresh=weak_substitute_observe false in
 if old<>fresh then begin
  let flags a=String.concat"/"(Array.to_list(Array.map string_of_bool a))in
  let show(rows,terminal)=String.concat","(List.map(fun(name,row)->name^":"^flags row)rows)^" terminal="^flags terminal in
  Printf.eprintf"substitution Weak old=%s Source=%s\n%!"(show old)(show fresh);failwith"substitution provider/regex/replacement/input lifetimes changed"
 end;
 let rows,terminal=old in
 if List.map fst rows<>["length";"exec";"length";"substring"]||terminal<>[|false;false;false;false;false;false;true|]then begin
  Printf.eprintf "substitution sensitivity rows=%s terminal=%s\n%!" (String.concat "," (List.map fst rows)) (String.concat "/" (Array.to_list (Array.map string_of_bool terminal)));
  failwith"substitution Weak oracle lost stage/release sensitivity"end;
 Printf.printf"sed policy native: substitution regex/replacement/input/provider Weak lifetimes match each backend\n%!"
let substitution_fault_observe original fault mutate=
 let error=Fault(ref 71)and left=ref fault and events=ref[]in
 let bytes=Bytes.of_string"ab"in let text=Bytes.unsafe_to_string bytes in
 let log event=events:=event::!events;match !left with None->()|Some 0->raise error|Some n->left:=Some(n-1)in
 let native={P.regex_exec=(fun position _ _->log("exec:"^string_of_int position);if position=0 then Some()else None);
  group_offset=(fun()->log"offset";0,1);
  group_text=(fun()number->log("group:"^string_of_int number);if mutate then Bytes.set bytes 1 'X';"R");
  native_length=(fun value->log"length";String.length value);
  native_substring=(fun value position count->log(Printf.sprintf"substring:%d:%d"position count);String.sub value position count);
  native_character=(fun value position->log("character:"^string_of_int position);String.make 1 value.[position])}in
 let result=try`Return(substitute original native()[P.Group 0]true 1 text)with actual->if actual!=error then raise actual else`Thrown in
 result,List.rev !events,Bytes.to_string bytes
let ()=
 List.iter(fun mutate->List.iter(fun fault->
  incr checked;
  if substitution_fault_observe true fault mutate<>substitution_fault_observe false fault mutate then
   failwith"substitution primitive error identity/order or borrowed mutation changed"
 )(None::List.init 15(fun n->Some n)))[false;true];
 List.iter(fun original->
  let text=String.make 65536 'b'in
  let native={P.regex_exec=(fun _ _ _->None);group_offset=(fun _->assert false);group_text=(fun _ _->assert false);
   native_length=String.length;native_substring=(fun value position count->if position<>0||count<>String.length value then failwith"borrowed finish arguments changed";value);
   native_character=(fun _ _->assert false)}in
  let actual,replaced=substitute original native()[]true 1 text in
  if actual!=text||replaced then failwith"substitution terminal provider string identity changed"
 )[true;false];
 Printf.printf"sed policy native: exact primitive exception identities, mutation prefixes and borrowed terminal strings passed (%d focused cases)\n%!"!checked
