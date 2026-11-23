module T=Cmdliner.Term
module C=Cmdliner.Cmd
module Q=Boot_arguments_probe
let check condition message=if not condition then raise(Q.Driver_failure message)
let early_message="Called too early. Please delay this call to after the start function of the unikernel."
type 'a cell={arg:'a T.t;mutable value:'a option}
type rig={initialized:bool ref;register:'a.'a T.t->(unit->'a);terms:unit T.t list ref;getters:Obj.t Weak.t list ref;parse:string array->string*string*string}
let make_rig()=
 let terms=ref[]and getters=ref[]and index=ref 0 and initialized=ref false in
 let register:type a.a T.t->unit->a=fun arg->
  if !initialized then invalid_arg "The function register_arg was called to late. Please call register_arg before the start function is executed (e.g. in a top-level binding).";
  incr index;Q.event("register:"^string_of_int !index^":"^String.concat"," !Q.last_info);
  let cell={arg;value=None}in let set value=cell.value<-Some value in
  terms:=T.(const set$cell.arg)::!terms;
  let getter()=match cell.value with None->invalid_arg early_message|Some value->value in
  let weak=Weak.create 1 in Weak.set weak 0(Some(Obj.repr getter));getters:= !getters@[weak];
  Q.event("registered:"^string_of_int !index);getter in
 let parse argv=
  let collect term rest=T.(const(fun()()->())$term$rest)in
  let term=List.fold_right collect !terms(T.const())in
  let output=Buffer.create 256 and errors=Buffer.create 256 in
  let help=Format.formatter_of_buffer output and err=Format.formatter_of_buffer errors in
  let result=C.eval_value ~help ~err ~env:(fun _->None)~argv(C.v(C.info"boot")term)in
  Format.pp_print_flush help();Format.pp_print_flush err();
  (match result with Ok(`Ok())->initialized:=true|_->());
  (match result with Ok(`Ok())->"ok"|Ok`Help->"help"|Ok`Version->"version"|Error`Parse->"parse"|Error`Term->"term"|Error`Exn->"exn"),Buffer.contents output,Buffer.contents errors in
 {initialized;register;terms;getters;parse}
let build original rig=
 let module Runtime=struct let register_arg=rig.register end in
 if original then let module M=Ocaml_arguments_reference.Make(Runtime)in(module M:Q.Getters)
 else let module M=Arguments_production.Make(Runtime)in(module M:Q.Getters)
let getter_objects(module G:Q.Getters)=[Obj.repr G.cmd;Obj.repr G.envs;Obj.repr G.cwd;Obj.repr G.rows;Obj.repr G.cols;Obj.repr G.keys;Obj.repr G.console;Obj.repr G.nameserver;Obj.repr G.broker;Obj.repr G.trace;Obj.repr G.dumps;Obj.repr G.timeout;Obj.repr G.stdin_null;Obj.repr G.workspace_backend;Obj.repr G.workspace_token;Obj.repr G.jj_init;Obj.repr G.workspace_root;Obj.repr G.allow]
let values(module G:Q.Getters)=G.cmd(),G.envs(),G.cwd(),G.rows(),G.cols(),G.keys(),G.console(),G.nameserver(),G.broker(),G.trace(),G.dumps(),G.timeout(),G.stdin_null(),G.workspace_backend(),G.workspace_token(),G.jj_init(),G.workspace_root(),G.allow()
let partial_getters getters=List.map(fun object_->
 try let getter=(Obj.obj object_:unit->Obj.t)in `Value(Marshal.to_string(getter())[])
 with Invalid_argument message when message=early_message->`Early|error->raise error)(getter_objects getters)
let count=ref 0
let observe original args=
 Q.events:=[];Q.enum_inputs:=[];Q.hook:=(fun _->());let rig=make_rig()in let getters=build original rig in
 check(List.length !(rig.terms)=18)"wrong registration count";
 List.iter2(fun value slot->check(match Weak.get slot 0 with Some expected->value==expected|None->false)"public getter was wrapped or copied")(getter_objects getters)!(rig.getters);
 (try let module G=(val getters:Q.Getters)in ignore(G.cmd());raise(Q.Driver_failure"getter read before parse succeeded")with Invalid_argument message->check(message=early_message)"early getter error changed");
 let registration=List.rev !Q.events in
 let outcome=rig.parse(Array.of_list("boot"::args))in
 let result=match outcome with "ok",_,_->Some(values getters)|_->None in
 incr count;registration,outcome,result,partial_getters getters
let compare args=
 let old=observe true args and current=observe false args in
 check(old=current)("boot argument parse mismatch: "^String.concat"|"args)
let corpus()=
 List.iter compare[[];["--cmd";"x"];["--cmd=x";"--cmd=y"];["--env";"A=1";"--env=B=2"];["--env=x";"--dump=a";"--allow=b"];["--console=raw"];["--console=screen"];["--console=quiet"];["--console=s"];["--console=bad"];["--trace"];["--trace";"--trace"];["--trace=true"];["--stdin-null"];["--rows=-1";"--cols=0x80";"--timeout=1_000"];["--rows=bad"];["--rows"];["--wat"];["--workspace-token=secret"];["--help=plain"];["--help=bad"];["--"];["--";"operand"]];
 let random=Random.State.make[|4401;590|]in
 let atoms=[|"--cmd";"--cmd=x";"--env=X";"--env";"V";"--cwd=/tmp";"--rows";"--rows=-8";"--cols=999";"--keys=a;;b";"--console";"raw";"screen";"quiet";"--nameserver=9.9.9.9";"--broker=x";"--trace";"--trace=no";"--dump=p";"--timeout=-1";"--stdin-null";"--workspace-backend=ip:1";"--workspace-token=t";"--jj-init=x";"--workspace-root=/x";"--allow=1";"--allow=2";"--";"";"\000";"--unknown"|]in
 for _=1 to 4000 do compare(List.init(Random.State.int random 10)(fun _->atoms.(Random.State.int random(Array.length atoms))))done;
 List.iter(fun value->compare["--rows="^value];compare["--cols="^value];compare["--timeout="^value])
 [string_of_int min_int;string_of_int max_int;"4611686018427387904";"-4611686018427387905";"+1";"0xff";"0b11";"1e3";"nan";"inf"]
let identity original=
 Q.hook:=(fun _->());let rig=make_rig()in let packed=build original rig in
 check(rig.parse[|"boot"|]=("ok","",""))"identity default parse";
 let module G=(val packed:Q.Getters)in
 let strings=[G.cmd;G.cwd;G.keys;G.nameserver;G.broker;G.workspace_backend;G.workspace_token;G.jj_init;G.workspace_root]in
 let data=List.map(fun getter->let first=getter()in check(first==getter())"getter rebuilt a default string";first)strings in
 let matrix=List.map(fun first->List.map((==)first)data)data in
 let empty=[G.keys();G.broker();G.workspace_backend();G.workspace_token();G.jj_init()]in
 let empty_matrix=List.map(fun first->List.map((==)first)empty)empty in
 let first_empty=List.hd empty in
 let buffer=Bytes.unsafe_of_string first_empty in
 let capacity=Obj.size(Obj.repr first_empty)*(Sys.word_size/8)in
 check(capacity>=2&&String.length first_empty=0)"empty string backing representation changed";
 let previous=Array.init capacity(fun index->Bytes.unsafe_get buffer index)in
 Fun.protect ~finally:(fun()->Array.iteri(Bytes.unsafe_set buffer)previous)(fun()->
  Bytes.unsafe_set buffer 0 'Q';Bytes.unsafe_set buffer(capacity-1)(Char.chr(capacity-2));
  List.iter2(fun actual shared->check((if shared then actual="Q"else String.length actual=0))"empty-default alias mutation changed")
   [G.keys();G.broker();G.workspace_backend();G.workspace_token();G.jj_init()](List.hd empty_matrix));
 let lists=[G.envs();G.dumps();G.allow()]in check(List.for_all((==)[])lists)"repeatable default list lost empty identity";
 List.iter(fun getter->let value=getter()in if value<>""then
  let buffer=Bytes.unsafe_of_string value in let before=Bytes.get buffer 0 in
  Fun.protect ~finally:(fun()->Bytes.set buffer 0 before)(fun()->Bytes.set buffer 0 'Q';check(getter()==value&&String.get(getter())0='Q')"mutable default literal lost getter alias"))strings;
 (* Native string conversion and opt_all retain the exact parsed value/list. *)
 let rig=make_rig()in let packed=build original rig in
 let value=Bytes.to_string(Bytes.of_string"ENV=borrowed")in
 check(rig.parse[|"boot";"--env";value|]=("ok","",""))"parsed list identity parse";
 let module H=(val packed:Q.Getters)in let first=H.envs()in
 check(first==H.envs())"getter remapped parsed opt_all list";
 (match first with [found]->check(found==value)"native string conversion stopped borrowing argv"|_->raise(Q.Driver_failure"parsed list shape"));
 matrix,empty_matrix
let identities()=
 let old,empty_old=identity true and current,empty_current=identity false in
 check(old=current)"default-literal sharing matrix changed";
 check(empty_old=empty_current)"empty-default occurrence sharing changed";
 Printf.printf"boot arguments empty defaults: shared first/second=%b backend=%s\n%!"(List.nth(List.hd empty_old)1)(match Sys.backend_type with Sys.Native->"native"|Sys.Bytecode->"bytecode"|Sys.Other name->name)
let registration_faults()=
 let observe original fault=
  Q.events:=[];let left=ref fault in let expected=Q.Fault(Sys.opaque_identity 71)in
  Q.hook:=(fun _->match !left with None->()|Some 0->raise expected|Some n->left:=Some(n-1));
  let rig=make_rig()in
  let result=try ignore(build original rig);"ok"with error->check(error==expected)"registration wrapped an exception";"fault"in
  Q.hook:=(fun _->());result,List.rev !Q.events,List.length !(rig.terms),List.length !(rig.getters)in
 for index=0 to 65 do let old=observe true(Some index)and current=observe false(Some index)in
 check(old=current)("registration fault prefix mismatch "^string_of_int index)done;
 let trace=let result,trace,_,_=observe true None in check(result="ok")"registration order observation";trace in
 let rec locate index wanted=function []->raise(Q.Driver_failure"missing registration marker")|value::rest->if value=wanted then index else locate(index+1)wanted rest in
 check(locate 0 "gap-before-allow"trace<locate 0 "register:18:allow"trace)"allow moved before intervening definitions"
let opaque_enum()=
 let raw=ref 1 and screen=ref 2 and quiet=ref 3 in
 let occurrence=ref 51 in let schema=Boot_arguments.console_choices raw screen quiet occurrence in
 check(schema.Boot_arguments.console_values==occurrence)"opaque native table was reconstructed";
 check(schema.Boot_arguments.console_default==raw)"opaque enum default changed";
 List.iter2(fun(_,value)expected->check(value==expected)"opaque enum case was copied")schema.console_description[raw;screen;quiet]
let lifecycle()=
 let observe original=
  Q.events:=[];let rig=make_rig()in let checks=ref[]in
  Q.hook:=(fun event->if String.starts_with ~prefix:"registered:"event then begin
   Gc.full_major();
   List.iter(fun slot->match Weak.get slot 0 with
    |None->raise(Q.Driver_failure"registered getter disappeared before next binding")
    |Some object_->let getter=(Obj.obj object_:unit->Obj.t)in
     (try ignore(getter());raise(Q.Driver_failure"registration invoked/initialized a getter early")
      with Invalid_argument message->check(message=early_message)"registration-time getter error changed"))!(rig.getters);
   checks:=(event,List.length !(rig.getters))::!checks
  end);
  let packed=build original rig in Q.hook:=(fun _->());
  check(List.length !checks=18)"registration callback timing witnesses missing";
  check(rig.parse[|"boot"|]=("ok","",""))"runtime lifecycle parse";
  let before=List.length !(rig.terms)in Q.events:=[];
  let error=try ignore(build original rig);raise(Q.Driver_failure"late registration succeeded")with Invalid_argument message->message in
  check(List.length !(rig.terms)=before)"late registration published a term";
  ignore(Sys.opaque_identity packed);List.rev !checks,error,List.rev !Q.events
 in check(observe true=observe false)"native registration callback timing/late exception changed"
let large_inputs()=
 compare["--cmd";String.make(1024*1024)'x'];
 compare(List.init 200000(fun _->"--env=V"));
 compare(List.init 200000(fun _->"--allow=1.2.3.4"))
let enum_occurrence original=
 Q.hook:=(fun _->());Q.enum_inputs:=[];
 let first_rig=make_rig()in let first=build original first_rig in
 let table=match !Q.enum_inputs with [table]->table|_->raise(Q.Driver_failure"first native enum occurrence not observed")in
 let values=(Obj.obj table:(string*[ `Raw|`Screen|`Quiet])list)in
 let pair=List.hd values in
 check(values=["raw",`Raw;"screen",`Screen;"quiet",`Quiet])"native enum occurrence violated Source recipe";
 let saved=Obj.field(Obj.repr pair)1 in
 Fun.protect ~finally:(fun()->Obj.set_field(Obj.repr pair)1 saved;Q.enum_inputs:=[])(fun()->
  Obj.set_field(Obj.repr pair)1(Obj.repr `Quiet);
  let second_rig=make_rig()in let second=build original second_rig in
  let second_table=match !Q.enum_inputs with table::_->table|_->raise(Q.Driver_failure"second native enum occurrence not observed")in
  let second_values=(Obj.obj second_table:(string*[ `Raw|`Screen|`Quiet])list)in
  check(table==second_table&&pair==List.hd second_values)"native console list/pair occurrence was reconstructed";
  check(first_rig.parse[|"boot";"--console=raw"|]=("ok","",""))"first console converter stopped parsing";
  check(second_rig.parse[|"boot";"--console=raw"|]=("ok","",""))"second console converter stopped parsing";
  let module First=(val first:Q.Getters)in let module Second=(val second:Q.Getters)in
  check(First.console()=`Raw)"existing native enum trie changed after pair mutation";
  check(Second.console()=`Quiet)"reinitialized native parser lost mutated console pair";
  First.console(),Second.console())
let enum_occurrences()=
 let old=enum_occurrence true and current=enum_occurrence false in
 check(old=current)"repeated initialization changed native console parser semantics";
 Printf.printf"boot arguments repeated enum occurrence: shared list/pair, existing Raw and new Quiet parsers preserved\n%!"
let ()=corpus();identities();registration_faults();opaque_enum();lifecycle();large_inputs();enum_occurrences();Printf.printf"boot arguments: %d actual Cmdliner parsing/registration observations plus identity/fault-prefix contracts passed\n%!"!count
