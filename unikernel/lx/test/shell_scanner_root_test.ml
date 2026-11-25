module F=Shell_scanner_root_frozen
module S=Shell_scanner_root_production
let require name value=if not value then failwith name
module type Root=sig
 val close_paren:string->int->int
 val close_brace:string->int->int option
 val ansi_c:string->string
 val scan_dollar:string->int->quoted:bool->mark:(char->string->unit)->add:(string->unit)->int
 val tilde_prefix:string->int->assignment:bool->(string*int)option
 val in_assignment:string->bool
 val encode:string->string
 val display:string->string
 val to_pattern:string->string
 val glob_paths:string->string->string list
end
let initialize before failure=
 let events,fail=if before then F.stages,F.failure else S.stages,S.failure in
 events:=[];fail:=failure;
 let result=try
  if before then let module V=F.Build()in Ok(module V:Root)
  else let module V=S.Build()in Ok(module V:Root)
 with error->require "exact initialization fault"(error==(if before then F.fault else S.fault));Error()in
 fail:=None;result,List.rev !events
let observed f=try Ok(f())with Invalid_argument message->Error message
let ()=
 List.iter(fun failure->let old,a=initialize true failure and current,b=initialize false failure in
  require "initialization and failure prefix"(a=b&&a=["scanner"]&&Result.is_ok old=Result.is_ok current)) [None;Some "scanner"]
let old,_=initialize true None and current,_=initialize false None
module O=(val Result.get_ok old:Root)
module N=(val Result.get_ok current:Root)
let ()=
 let texts=["";"x";"(x)";"${name}";"$name";"$'a\\nb'";"~user/path";"~+/path";"a=b";"a\000\255";"${a:-${b}}"]in
 List.iter(fun text->
  List.iter(fun index->
   require "paren output"(observed(fun()->O.close_paren text index)=observed(fun()->N.close_paren text index));
   require "brace output"(observed(fun()->O.close_brace text index)=observed(fun()->N.close_brace text index));
   List.iter(fun assignment->require "tilde labelled partial application"
    (observed(fun()->let f=O.tilde_prefix text index~assignment in f)=observed(fun()->let f=N.tilde_prefix text index~assignment in f)))[false;true];
   List.iter(fun quoted->
    let run (scan:string->int->quoted:bool->mark:(char->string->unit)->add:(string->unit)->int)=let events=ref []in
     let mark c text=events:=(`Mark(c,text)):: !events and add text=events:=(`Add text):: !events in
     let partial=scan text index~quoted in
     let result=observed(fun()->partial~add~mark)in result,List.rev !events in
    require "dollar labelled partial application"(run O.scan_dollar=run N.scan_dollar)
   )[false;true]
  )[min_int;-1;0;1;String.length text;max_int];
  require "word aliases and encoding"(O.ansi_c text=N.ansi_c text&&O.in_assignment text=N.in_assignment text&&O.display text=N.display text&&O.to_pattern text=N.to_pattern text&&O.encode text=N.encode text)
 )texts
let encoding_result=Some(Bytes.to_string(Bytes.of_string "borrowed encoding"))
let matrix values=List.map(fun a->List.map((==)a)values)values
let encode_checks before(module V:Root)=
 let events,fail,result,override,invalids,hook=if before then
  F.stages,F.failure,F.encoding_result,F.override_encoding,F.invalids,F.on_encoded
  else S.stages,S.failure,S.encoding_result,S.override_encoding,S.invalids,S.on_encoded in
 events:=[];invalids:=[];override:=true;result:=encoding_result;
 for _=1 to 3 do require "encoded result borrowed"(V.encode "input"==Option.get encoding_result)done;
 let callbacks=List.rev !invalids in
 let pools=List.map(fun callback->match observed callback with Error message->message|Ok _->failwith "invalid callback returned")callbacks in
 require "error diagnostic"(List.for_all((=)"shell word encoding budget exhausted")pools);
 let events_before=List.rev !events in
 List.iter(fun stage->events:=[];fail:=Some stage;
  (try ignore(V.encode "input");failwith "expected encoding leaf fault"with error->require "encoding exact fault identity"(error==(if before then F.fault else S.fault)));
  require "encoding leaf failure prefix"(List.rev !events=(if stage="encode"then["encode"]else["encode";"encoded"]))) ["encode";"encoded"];
 fail:=None;result:=None;hook:=(fun()->());
 require "encoding failure route"(observed(fun()->V.encode "input")=Error "shell word encoding budget exhausted");
 override:=false;
 matrix callbacks,matrix pools,events_before
let ()=require "encoding callback sharing, literal pooling and phases"(encode_checks true(module O)=encode_checks false(module N))
let weak value=let w=Weak.create 1 in Weak.set w 0(Some value);fun()->Weak.check w 0
let seen=ref None and source_weak=ref(fun()->false)
let[@inline never] invoke_encode before(module V:Root)=
 let source=Bytes.to_string(Bytes.make 4096 's')in source_weak:=weak source;
 let hook=if before then F.on_encoded else S.on_encoded in
 hook:=(fun()->Gc.full_major();Gc.full_major();seen:=Some((!source_weak)()));
 V.encode source
let ()=
 let run before root=
  let override,result,hook=if before then F.override_encoding,F.encoding_result,F.on_encoded else S.override_encoding,S.encoding_result,S.on_encoded in
  override:=true;result:=None;seen:=None;
  require "tail-called encoding failure"(observed(fun()->invoke_encode before root)=Error "shell word encoding budget exhausted");
  let value=Option.get !seen in hook:=(fun()->());override:=false;
  Gc.full_major();Gc.full_major();require "encoding source released after error"(not((!source_weak)()));value in
 let a=run true(module O)and b=run false(module N)in
 Printf.printf "encoding source Weak original=%b Source=%b\n%!"a b;
 require "original encoding frame sensitivity"(a=(match Sys.backend_type with Sys.Native->false|Sys.Bytecode->true|Sys.Other _->a));
 require "encoding non-tail caller frame"(a=b)
let glob_checks before(module V:Root)=
 let events,fail,callbacks,dots,args,result=if before then
  F.stages,F.failure,F.lookups,F.dots,F.lookup_arguments,F.glob_result
  else S.stages,S.failure,S.lookups,S.dots,S.lookup_arguments,S.glob_result in
 callbacks:=[];dots:=[];args:=[];events:=[];
 let borrowed=[Bytes.to_string(Bytes.of_string "one");"two"]and cwd=Bytes.to_string(Bytes.of_string "/")and pattern=Bytes.to_string(Bytes.of_string "nonexistent-scanner-root")in
 result:=Some borrowed;
 let partial=V.glob_paths cwd in require "glob partial has no leaf effects"(!events=[]&& !callbacks=[]);
 for _=1 to 3 do require "glob result borrowed"(partial pattern==borrowed)done;
 require "glob default follow, borrowed cwd/path"(List.for_all(fun(f,c,p)->f&&c==cwd&&p==pattern)!args);
 let sharing=matrix(List.rev !callbacks),matrix(List.rev !dots)in
 require "canonical dot"(List.for_all((=)".")!dots);
 let full_events=List.rev !events in
 List.iter(fun stage->events:=[];fail:=Some stage;
  (try ignore(V.glob_paths cwd pattern);failwith "expected glob fault"with error->require "glob exact fault identity"(error==(if before then F.fault else S.fault)));
  require "glob failure prefix"(List.rev !events=(if stage="glob"then["glob"]else["glob";"lookup"]))) ["glob";"lookup"];
 fail:=None;result:=None;
 sharing,full_events
let ()=require "glob per-call callback sharing, literals and stages"(glob_checks true(module O)=glob_checks false(module N))
let ()=
 let dir="/scanner-root-fixture"in
 let node=Vfs.mkdir_p dir in Vfs.add node "alpha"(Vfs.new_file "a");Vfs.add node "beta"(Vfs.new_file "b");
 List.iter(fun pattern->require "real glob expansion"(O.glob_paths dir pattern=N.glob_paths dir pattern))["";"*";"a*";"b?ta";"missing";"[ab]*"];
 let measure f=Gc.full_major();let before=Gc.allocated_bytes()in for _=1 to 1000 do ignore(Sys.opaque_identity(f()))done;Gc.allocated_bytes()-.before in
 let compare name old current=let a=measure old and b=measure current in
  Printf.printf "%s allocation %.0f/%.0f B\n%!"name a b;require(name^" exact allocation")(a=b)in
 compare "encoder"(fun()->O.encode "plain")(fun()->N.encode "plain");
 compare "glob"(fun()->O.glob_paths dir "*")(fun()->N.glob_paths dir "*");
 print_endline "PASS: complete scanner root aliases, labels/partials, encoding error/callback/source lifetimes, glob defaults/callbacks/faults and exact allocations."
