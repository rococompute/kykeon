module L=Shell_lexer
module S=Shell_parser
module P=Shell_lexical
module A=Shell_lexical_adapter
module Source=Shell_lexical_native
module O=Ocaml_shell_lexical_reference
module R=Ocaml_shell_lexical_production_reference
let checked=ref 0
let ensure label value=incr checked;if not value then failwith label
let error_text=function O.Harness_failure _ as error->raise error|error->Printexc.to_string error
let native={A.native with P.initialize=O.Array.init;empty_reference=(fun()->O.reference "");
 iterate=(fun callback bodies slots->O.List.iter(fun entry->ignore(callback entry))bodies;slots);
 get=O.Array.get;assign=(fun slot text->O.assign slot text;slot);mapping=O.List.map}
let capture original count indices token_indices mutation fail_at fault=
 O.events:=[];O.ordinal:=0;O.fail_at:=None;O.error:=fault;O.hook:=(fun _->());O.slots:=None;O.slot_pool:=[];O.retained_body:=None;O.retained_token:=None;
 let bytes=Bytes.of_string"payload\000\255"in let payload=Bytes.unsafe_to_string bytes in
 let values=[L.Lex_word payload;L.Lex_op";";L.Lex_redir"<<"]@List.map(fun index->L.Lex_heredoc index)token_indices in
 let result={L.lexical_slots=count;lexical_bodies=List.mapi(fun n index->index,(if n mod 2=0 then payload else"other"))indices;lexical_tokens=values}in
 let gets=ref 0 in
 O.hook:=(fun name->match mutation,name with
 |1,"reference"->Bytes.set bytes 0 'R'
 |2,"get"->incr gets;if !gets=2 then Bytes.set bytes 1 'G'
 |3,"mapping"->Bytes.set bytes 0 'M'
 |4,"assign"->Bytes.set bytes 2 'A'
 |_->());
 let lexer _=O.emit"lexer"[];Some result in
 O.fail_at:=fail_at;
 let output=try Ok(if original then O.using lexer"source"else P.run_with invalid_arg lexer native"source")with error->Error(error_text error)in
 O.fail_at:=None;O.hook:=(fun _->());
 let array= !(O.slots)in
 let id slot=match array with None-> -1|Some values->let rec find n=if n=Array.length values then -1 else if values.(n)==slot then n else find(n+1)in find 0 in
 let normalize=function S.W text->`Word(text,text==payload)|S.Op text->`Op text|S.Redir text->`Redirect text|S.Heredoc slot->`Heredoc(id slot,!slot)in
 let output=Result.map(List.map normalize)output in
 let trace=List.rev !(O.events)in
 let before=Option.map(Array.to_list)array|>Option.map(List.map(fun slot-> !slot))in
 (match !(O.retained_body),array with Some callback,Some values when Array.length values>0->callback(0,"after")|_->());
 let later=match !(O.retained_token),array with Some callback,Some values when Array.length values>0->Some(normalize(callback(L.Lex_heredoc 0)))|_->None in
 output,trace,before,later,Bytes.to_string bytes
let check count indices token_indices mutation fail_at fault=
 let old=capture true count indices token_indices mutation fail_at fault and fresh=capture false count indices token_indices mutation fail_at fault in
 incr checked;if old<>fresh then failwith(Printf.sprintf"lexical#%d slots%d mutation%d fault%s" !checked count mutation(Option.fold~none:"none"~some:string_of_int fail_at));old
let shape tokens=
 let slots=ref[]in let id value=let rec find n=function []->slots:= !slots@[value];n|slot::rest->if slot==value then n else find(n+1)rest in find 0 !slots in
 List.map(function S.W text->`Word text|S.Op text->`Op text|S.Redir text->`Redirect text|S.Heredoc slot->`Heredoc(id slot,!slot))tokens
let actual text=
 let run f=try Ok(shape(f text))with error->Error(error_text error)in
 ensure"actual public lex materialization differs"(run R.lex=run Shell.lex)
let ()=
 List.iter(fun count->List.iter(fun indices->List.iter(fun tokens->for mutation=0 to 4 do
 let _,trace,_,_,_=check count indices tokens mutation None(O.Fault 99)in
 List.iteri(fun n _->ignore(check count indices tokens mutation(Some n)(O.Fault n));ignore(check count indices tokens mutation(Some n)(Failure"unknown")))trace
 done)[[];[0];[0;0];[1;0;1];[-1];[8]])[[];[0];[1;0];[0;0];[-1];[8]])[-1;0;1;2;3];
 let samples=["";"echo hi";"a\000b\255";"cat <<EOF\nx\nEOF\n";"cat <<A <<B\nfirst\nA\nsecond\nB\n";"echo \"$x $(printf a)\"";"echo 'ä𐍈'";"if true;then :;fi"]in
 List.iter actual samples;
 let random=Random.State.make[|1729;59|]in
 for _=1 to 3000 do actual(String.init(Random.State.int random 64)(fun _->Char.chr(Random.State.int random 256)))done;
 let check_error run=try ignore(run());"none"with error->error_text error in
 ensure"canonical lexer budget exception changed"(check_error(fun()->Source.with_lexer (fun _->None) "x")="Invalid_argument(\"shell lexer budget exhausted\")");
 let fault=Failure"same object"in let thrown run=try ignore(run());false with error->error==fault in
 ensure"lexer invocation exception identity changed"(thrown(fun()->Source.with_lexer (fun _->raise fault) "x")&&thrown(fun()->R.using(fun _->raise fault)"x"));
 Printf.printf"PASS: %d lexical materialization canonical/slot-alias/byte/mutation/primitive-fault comparisons\n%!" !checked
let weak value=let slot=Weak.create 1 in Weak.set slot 0(Some value);slot
let[@inline never] lifetime original=
 O.events:=[];O.ordinal:=0;O.fail_at:=None;O.hook:=(fun _->());O.slots:=None;O.slot_pool:=[];O.retained_body:=None;O.retained_token:=None;
 let input=Bytes.make(1024*1024)'i'and provider=Bytes.make(1024*1024)'p'and used=Bytes.of_string"kept"and unused=Bytes.make(1024*1024)'u'in
 let record={L.lexical_slots=3;lexical_bodies=[0,Bytes.unsafe_to_string used;1,Bytes.unsafe_to_string unused];lexical_tokens=[L.Lex_word"word";L.Lex_heredoc 0;L.Lex_heredoc 0]}in
 let lexer text=if String.length text<>1024*1024||Bytes.length(Sys.opaque_identity provider)<>1024*1024 then raise(O.Harness_failure"lexer provider");Some record in
 let weak_input=weak input and weak_provider=weak provider and weak_result=weak record and weak_used=weak used and weak_unused=weak unused in
 let result=if original then O.using lexer(Bytes.unsafe_to_string input)else P.run_with invalid_arg lexer native(Bytes.unsafe_to_string input)in
 let refs=List.rev !(O.slot_pool)and array=weak(Option.get !(O.slots))in
 O.slots:=None;O.events:=[];O.slot_pool:=[];O.retained_body:=None;O.retained_token:=None;
 ref(Some result),weak_input,weak_provider,weak_result,weak_used,weak_unused,refs,array
let ()=
 let old,oi,op,orr,ou,ox,os,oa=lifetime true and fresh,ni,np,nr,nu,nx,ns,na=lifetime false in
 Gc.full_major();Gc.full_major();
 let observed input provider record used unused refs array=Weak.check input 0,Weak.check provider 0,Weak.check record 0,Weak.check used 0,Weak.check unused 0,List.map(fun slot->Weak.check slot 0)refs,Weak.check array 0 in
 let ov=observed oi op orr ou ox os oa and nv=observed ni np nr nu nx ns na in
 ensure"raw materialization capability/slot lifetimes changed"(ov=nv&&ov=(false,false,false,true,false,[true;false;false],false));
 old:=None;fresh:=None;Gc.full_major();Gc.full_major();
 ensure"dropped tokens kept slot/body references"(not(Weak.check ou 0)&&not(Weak.check nu 0)&&List.for_all(fun slot->not(Weak.check slot 0))(os@ns));
 let escape=try ignore(check 1[0][0]0(Some 0)(O.Harness_failure"guard"));false with O.Harness_failure"guard"->true in
 ensure"lexical driver exception became native outcome"escape
let ()=
 (* Canonical payload objects and shared slots stay unchanged by wrappers. *)
 let payload=Bytes.unsafe_to_string(Bytes.of_string"UTF8 ä𐍈\000\255")in
 let token=L.Lex_word payload in
 let record={L.lexical_slots=2;lexical_bodies=[0,payload;0,payload;1,"other"];lexical_tokens=[token;token;L.Lex_heredoc 0;L.Lex_heredoc 0;L.Lex_heredoc 1]}in
 let output=Source.with_lexer (fun _->Some record) "input"in
 (match output with[S.W a;S.W b;S.Heredoc first;S.Heredoc second;S.Heredoc third]->
  ensure"canonical payload/shared-ref/distinct-ref identities"(a==payload&&b==payload&&first==second&&first!=third&& !first==payload)
 |_->raise(O.Harness_failure"canonical constructor fixture"));
 let mutable_body=Bytes.of_string"body"in
 let record={record with L.lexical_bodies=[0,Bytes.unsafe_to_string mutable_body]}in
 let old=R.using(fun _->Some record)"input"and fresh=Source.with_lexer (fun _->Some record) "input"in
 Bytes.set mutable_body 0 'X';ensure"unsafe body payload alias was copied"(shape old=shape fresh&&match fresh with _::_::S.Heredoc slot::_-> !slot==Bytes.unsafe_to_string mutable_body&& !slot="Xody"|_->false)
let ()=
 let payload="word"in let tokens=List.init 1000000(fun _->L.Lex_word payload)in
 let record={L.lexical_slots=0;lexical_bodies=[];lexical_tokens=tokens}in
 let measure label run =
  Gc.full_major();let before=Gc.allocated_bytes()and time=Sys.time()in
  let output=run (fun _->Some record) "input"in
  let allocated=Gc.allocated_bytes()-.before in
  ensure"million token TMC mapping length/constructor"(List.length output=1000000&&match List.hd output with S.W text->text==payload|_->false);
  Printf.printf"Lexical %s 1M tokens: %.0fB,%.6fs\n%!" label allocated(Sys.time()-.time);
  allocated in
 let frozen lexer src=A.run~lexer A.native src in
 let current lexer src=Source.with_lexer lexer src in
 let old=measure "raw original" R.using in
 let baseline=measure "frozen" frozen and fresh=measure "Source" current in
 ensure"token materialization allocated input-sized copies"(fresh<=old+.float_of_int(32*1000000)+.8192.);
 ensure"typed lexical case changed the frozen per-token allocation" (abs_float(fresh-.baseline)<=8192.);
 let bodies=List.init 1000000(fun _->0,payload)in
 let record={L.lexical_slots=1;lexical_bodies=bodies;lexical_tokens=[L.Lex_heredoc 0;L.Lex_heredoc 0]}in
 let measure_body run =
  let before=Gc.allocated_bytes()in
  let output=run (fun _->Some record) "input"in
  output,Gc.allocated_bytes()-.before in
 let baseline,old_bytes=measure_body frozen in
 let fresh,new_bytes=measure_body current in
 ensure"million body writes lost order/shared ref"(shape baseline=shape fresh&&match fresh with [S.Heredoc a;S.Heredoc b]->a==b&& !a==payload|_->false);
 Printf.printf"Lexical 1M bodies: frozen %.0fB Source %.0fB\n%!" old_bytes new_bytes;
 ensure"body assignments changed the frozen per-body allocation" (abs_float(new_bytes-.old_bytes)<=8192.);
 Printf.printf"PASS: %d lexical checks including raw GC leases,canonical aliases and1M native-list map/body passes\n%!" !checked

let () =
 let complete slots bodies tokens =
  {L.lexical_slots=slots;lexical_bodies=bodies;lexical_tokens=tokens} in
 let reason=Failure(Bytes.to_string(Bytes.of_string"slot constructor fault")) in
 let observe run record stop =
  let calls=ref 0 and slots=ref [] in
  let make ()=
   incr calls;
   if Some !calls=stop then raise reason;
   let slot=ref "" in slots:=slot::!slots;slot in
  let outcome=try Ok(shape(run (fun _->Some record) make))with error->
   if error==reason then Error "same slot fault" else Error(error_text error) in
  outcome,!calls,List.rev_map (!) !slots in
 let frozen lexer empty_reference=A.run~lexer {A.native with P.empty_reference} "input" in
 let current lexer empty_reference=Source.with_lexer lexer ~empty_reference "input" in
 List.iter(fun record->List.iter(fun stop->
  ensure "raw Array phases, fault identity or partial initialization changed"
   (observe frozen record stop=observe current record stop))
   [None;Some 1;Some 2;Some 3])
   [complete (-1) [] [];
    complete 2 [0,"first";3,"bad"] [L.Lex_word "unreachable"];
    complete 2 [0,"first";1,"second"] [L.Lex_heredoc 3];
    complete 2 [0,"first";1,"second"] [L.Lex_heredoc 0;L.Lex_heredoc 1]];
 let during_scope run =
  let snapshot=ref None in
  let[@inline never] start () =
   let input=Bytes.make 8192 'i' and owner=Bytes.make 8192 'p' in
   let source=Bytes.unsafe_to_string input in
   let input_lease=weak input and owner_lease=weak owner in
   let record=complete 1 [] [L.Lex_heredoc 0] in
   let lexer text=
    if String.length text<>Bytes.length(Sys.opaque_identity owner) then
     raise(O.Harness_failure"phase provider");
    Some record in
   let empty_reference ()=
    Gc.full_major();Gc.full_major();
    snapshot:=Some(Weak.check input_lease 0,Weak.check owner_lease 0);
    ref "" in
   run lexer empty_reference source in
  ignore(start ());!snapshot in
 let old_phase=during_scope(fun lexer empty_reference src->A.run~lexer {A.native with P.empty_reference} src) in
 let new_phase=during_scope(fun lexer empty_reference src->Source.with_lexer lexer ~empty_reference src) in
 (match old_phase,new_phase with
  | Some (old_input,old_lexer),Some (new_input,new_lexer) ->
   Printf.printf "Lexical first-slot Weak input/lexer: frozen %b/%b Source %b/%b\n%!"
    old_input old_lexer new_input new_lexer
  | _ -> ());
 ensure "incoming lexer input/provider Weak scope changed at the first slot constructor"
  (old_phase=new_phase && old_phase<>None);
 let raw_scope run =
  let original=Bytes.make 8192 'i' and owner=Bytes.make 8192 'p' in
  let used=Bytes.of_string"kept" and unused=Bytes.make 8192 'u'in
  let record=complete 2 [0,Bytes.unsafe_to_string used;1,Bytes.unsafe_to_string unused]
   [L.Lex_heredoc 0;L.Lex_heredoc 0] in
  let leases=List.map weak [original;owner;used;unused] in
  let record_lease=weak record in
  let lexer src=
   if String.length src<>8192 || Bytes.length(Sys.opaque_identity owner)<>8192 then
    raise(O.Harness_failure"raw provider");
   Some record in
  let output=run lexer (Bytes.unsafe_to_string original) in
  ref(Some output),leases,record_lease in
 let old,old_bytes,old_record=raw_scope(fun lexer->A.run~lexer A.native) in
 let current,new_bytes,new_record=raw_scope(fun lexer src->Source.with_lexer lexer src) in
 Gc.full_major();Gc.full_major();
 let observe bytes record=List.map(fun w->Weak.check w 0)bytes,Weak.check record 0 in
 ensure "production raw lexical input, lexer, result or body lifetimes changed"
  (observe old_bytes old_record=([false;false;true;false],false) &&
   observe old_bytes old_record=observe new_bytes new_record);
 old:=None;current:=None;Gc.full_major();Gc.full_major();
 ensure "released raw lexical tokens retain body strings"
  (List.for_all(fun w->not(Weak.check w 0))(old_bytes@new_bytes));
 print_endline "PASS: actual typed lexical case/ref aliases, partial Array faults, and frozen Weak scopes"
