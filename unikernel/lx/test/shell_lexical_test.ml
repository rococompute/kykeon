module L=Shell_lexer
module S=Shell_parser
module P=Shell_lexical
module A=Shell_lexical_adapter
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
 let output=try Ok(if original then O.using lexer"source"else A.run~lexer native"source")with error->Error(error_text error)in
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
 ensure"canonical lexer budget exception changed"(check_error(fun()->A.run~lexer:(fun _->None)A.native"x")="Invalid_argument(\"shell lexer budget exhausted\")");
 let fault=Failure"same object"in let thrown run=try ignore(run());false with error->error==fault in
 ensure"lexer invocation exception identity changed"(thrown(fun()->A.run~lexer:(fun _->raise fault)A.native"x")&&thrown(fun()->R.using(fun _->raise fault)"x"));
 Printf.printf"PASS: %d lexical materialization canonical/slot-alias/byte/mutation/primitive-fault comparisons\n%!" !checked
let weak value=let slot=Weak.create 1 in Weak.set slot 0(Some value);slot
let[@inline never] lifetime original=
 O.events:=[];O.ordinal:=0;O.fail_at:=None;O.hook:=(fun _->());O.slots:=None;O.slot_pool:=[];O.retained_body:=None;O.retained_token:=None;
 let input=Bytes.make(1024*1024)'i'and provider=Bytes.make(1024*1024)'p'and used=Bytes.of_string"kept"and unused=Bytes.make(1024*1024)'u'in
 let record={L.lexical_slots=3;lexical_bodies=[0,Bytes.unsafe_to_string used;1,Bytes.unsafe_to_string unused];lexical_tokens=[L.Lex_word"word";L.Lex_heredoc 0;L.Lex_heredoc 0]}in
 let lexer text=if String.length text<>1024*1024||Bytes.length(Sys.opaque_identity provider)<>1024*1024 then raise(O.Harness_failure"lexer provider");Some record in
 let weak_input=weak input and weak_provider=weak provider and weak_result=weak record and weak_used=weak used and weak_unused=weak unused in
 let result=if original then O.using lexer(Bytes.unsafe_to_string input)else A.run~lexer native(Bytes.unsafe_to_string input)in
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
 let output=A.run~lexer:(fun _->Some record)A.native"input"in
 (match output with[S.W a;S.W b;S.Heredoc first;S.Heredoc second;S.Heredoc third]->
  ensure"canonical payload/shared-ref/distinct-ref identities"(a==payload&&b==payload&&first==second&&first!=third&& !first==payload)
 |_->raise(O.Harness_failure"canonical constructor fixture"));
 let mutable_body=Bytes.of_string"body"in
 let record={record with L.lexical_bodies=[0,Bytes.unsafe_to_string mutable_body]}in
 let old=R.using(fun _->Some record)"input"and fresh=A.run~lexer:(fun _->Some record)A.native"input"in
 Bytes.set mutable_body 0 'X';ensure"unsafe body payload alias was copied"(shape old=shape fresh&&match fresh with _::_::S.Heredoc slot::_-> !slot==Bytes.unsafe_to_string mutable_body&& !slot="Xody"|_->false)
let ()=
 let payload="word"in let tokens=List.init 1000000(fun _->L.Lex_word payload)in
 let record={L.lexical_slots=0;lexical_bodies=[];lexical_tokens=tokens}in
 let measure original=
  Gc.full_major();let before=Gc.allocated_bytes()and time=Sys.time()in
  let output=if original then R.using(fun _->Some record)"input"else A.run~lexer:(fun _->Some record)A.native"input"in
  let allocated=Gc.allocated_bytes()-.before in
  ensure"million token TMC mapping length/constructor"(List.length output=1000000&&match List.hd output with S.W text->text==payload|_->false);
  Printf.printf"Lexical %s1M tokens: %.0fB,%.6fs\n%!"(if original then"raw"else"Source")allocated(Sys.time()-.time);allocated in
 let old=measure true and fresh=measure false in ensure"token materialization allocated input-sized copies"(fresh<=old+.float_of_int(32*1000000)+.8192.);
 let bodies=List.init 1000000(fun _->0,payload)in
 let record={L.lexical_slots=1;lexical_bodies=bodies;lexical_tokens=[L.Lex_heredoc 0;L.Lex_heredoc 0]}in
 let old=R.using(fun _->Some record)"input"and fresh=A.run~lexer:(fun _->Some record)A.native"input"in
 ensure"million body writes lost order/shared ref"(shape old=shape fresh&&match fresh with [S.Heredoc a;S.Heredoc b]->a==b&& !a==payload|_->false);
 Printf.printf"PASS: %d lexical checks including raw GC leases,canonical aliases and1M native-list map/body passes\n%!" !checked
