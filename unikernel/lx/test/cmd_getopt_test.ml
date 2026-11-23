module O=Ocaml_cmd_getopt_reference
module N=Cmd
let checked=ref 0
let observe f=try Ok(f())with e->Error(Printexc.to_string e)
let convert spec=
 let cache=ref []in
 List.rev(List.rev_map(fun ((names,arg)as entry)->
  match List.find_opt(fun(old,_)->old==entry)!cache with Some(_,value)->value|None->
   let arg=match arg with O.No->N.No|O.Req->N.Req|O.Opt->N.Opt in
   let value=names,arg in cache:=(entry,value)::!cache;value)spec)
let check ?(stop=false) ?numeric spec args=
 let fresh=convert spec in
 let a=observe(fun()->O.getopt ~stop_at_operand:stop ?numeric spec args)and
 b=observe(fun()->N.getopt ~stop_at_operand:stop ?numeric fresh args)in
 incr checked;if a<>b then failwith(Printf.sprintf"getopt mismatch #%d args=%S" !checked(String.concat"|"args));
 (* Key and unconsumed operand strings retain their original identities. *)
 let known=List.concat_map fst spec @ args @ (match numeric with None->[]|Some n->[n])in
 let ids s=List.map(fun value->value==s)known in
 let shape=function Ok(Ok(opts,operands))->
   Some(List.map(fun(k,v)->ids k,Option.map ids v)opts,List.map ids operands)|_->None in
 if shape a<>shape b then failwith"getopt returned string identity changed"
let item names arg=List.map(fun s->Bytes.to_string(Bytes.of_string s))names,arg
let ()=
 let shared=item["x";"alpha";"alpine"]O.No in
 let distinct=item["x";"alpha";"alpine"]O.No in
 let base=[shared;item["n";"number"]O.Req;item["o";"optional"]O.Opt;item["v";"verbose"]O.No]in
 List.iter(fun spec->List.iter(fun args->List.iter(fun stop->
  List.iter(fun numeric->check ~stop ?numeric spec args)[None;Some"numeric"])[false;true])
  [[];["-"];["--"];["--";"-x"];["--a"];["--alpha"];["--alpha="];["--alpine=z"];["--=x"];
   ["--number"];["--number=2"];["--number";"-x"];["--optional";"value"];["--optional="];
   ["-xvn4"];["-n"];["-n";"--"];["-o"];["-ovalue"];["operand";"-v"];["-123"];["-1x"]])
  [[];base;shared::shared::base;shared::distinct::base;[item[]O.No];[item["";"x";"xx"]O.Req]];
 for c=0 to 255 do let byte=String.make 1(Char.chr c)in
  List.iter(fun arg->let spec=[item[byte;"long"]arg]in
   List.iter(fun args->check spec args;check ~numeric:"digits"spec args)
    [["-"^byte];["-"^byte^"z"];["--long="^byte];["--long";byte]])[O.No;O.Req;O.Opt]
 done;
 let rng=Random.State.make[|1729;0x434d44|]in
 let words=[|"";"a";"b";"n";"v";"alpha";"alpine";"beta";"number";"optional";"=";"-";"--";"\000";"\255"|]in
 let pick()=words.(Random.State.int rng(Array.length words))in
 let arg()=match Random.State.int rng 3 with 0->O.No|1->O.Req|_->O.Opt in
 let random_text()=String.init(Random.State.int rng 12)(fun _->Char.chr(Random.State.int rng 256))in
 for _=1 to 50000 do
  let pool=List.init(Random.State.int rng 8)(fun _->item(List.init(Random.State.int rng 6)(fun _->if Random.State.int rng 7=0 then random_text()else pick()))(arg()))in
  let spec=pool@(if pool=[]then[]else List.init(Random.State.int rng 4)(fun _->List.nth pool(Random.State.int rng(List.length pool))))in
  let args=List.init(Random.State.int rng 12)(fun _->match Random.State.int rng 6 with
   |0->"--"^pick()|1->"--"^pick()^"="^pick()|2->"-"^pick()|3->"-"^string_of_int(Random.State.int rng 10000)
   |4->random_text()|_->pick())in
  check ~stop:(Random.State.bool rng)?numeric:(if Random.State.bool rng then Some(pick())else None)spec args
 done;
 (* Stress compares complete summaries against the native combinators while
    avoiding a quadratic identity matrix in the harness. *)
 let summary=function Error e->Error e|Ok(opts,operands)->
  Ok(List.length opts,List.length operands,
   List.fold_left(fun n(k,v)->n+String.length k+Option.fold ~none:0 ~some:String.length v)0 opts,
   List.fold_left(fun n value->n+String.length value)0 operands)in
 let stress ?numeric old fresh args=
  let expected=summary(O.getopt ?numeric old args)and actual=summary(N.getopt ?numeric fresh args)in
  incr checked;if expected<>actual then failwith"large getopt result differed"in
 let million=1000000 in
 let operands=List.init million(fun _->"operand")in
 stress [] [] operands;
 let cluster="-"^String.make million 'a'in
 stress[(["a"],O.No)][(["a"],N.No)][cluster];
 let old=List.init 100000(fun n->(["long"^string_of_int n],O.No))in
 let fresh=List.map(fun(names,_)->names,N.No)old in
 stress old fresh ["--long"];
 let numeric="-"^String.make(16*1024*1024)'7'in
 stress ~numeric:"count" [] [] [numeric];
 let body="--"^String.make(16*1024*1024)'x'in
 stress [] [] [body];
 Printf.printf"PASS: %d Cmd getopt option/spec-identity/byte/error/large-input cases matched\n" !checked
