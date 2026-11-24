module O=Ocaml_shell_scanner_api_reference
module N=Shell_scanner_api_production
module A=Shell_scanner_api
module P=Shell_scanner_api
exception Token
let cases=ref 0
let ensure message value=if not value then failwith message
let observe f=try Ok(f())with Invalid_argument text->Error(`Invalid text)|error->Error(`Other(Printexc.to_string error))
let compare text position=
 let equal label old current=incr cases;ensure(Printf.sprintf "%s at %d in %S"label position text)(observe old=observe current)in
 equal "paren"(fun()->O.close_paren text position)(fun()->Shell.close_paren text position);
 equal "brace"(fun()->O.close_brace text position)(fun()->Shell.close_brace text position);
 List.iter(fun assignment->equal "tilde"(fun()->O.tilde_prefix text position~assignment)(fun()->Shell.tilde_prefix text position~assignment))[false;true];
 List.iter(fun quoted->
  let run scan fault=
   let events=ref[]in
   let emit event=events:=event:: !events;if fault then raise Token in
   let result=observe(fun()->scan text position~quoted~mark:(fun kind payload->emit(`Mark(kind,payload)))~add:(fun text->emit(`Add text)))in
   result,List.rev !events in
  List.iter(fun fault->incr cases;ensure "public dollar emission, callback throw or return differs"(run O.scan_dollar fault=run Shell.scan_dollar fault))[false;true]
 )[false;true]
let ()=
 List.iter(fun text->List.iter(compare text)[min_int;-1;0;1;2;String.length text;max_int])
  ["";"x";"()";"${x}";"$((1+2))";"$(echo x)";"$'a\\n'";"~name/file";"~+/x";"~a+b/x";"${x:-${y}}";"(\"(x)\")";"\\}";"${unterminated";"'quoted'"];
 for first=0 to 255 do for second=0 to 255 do
  let text=String.init 2(fun i->Char.chr(if i=0 then first else second))in
  compare text 0;compare text 1
 done done;
 Printf.printf "PASS: %d public scanner guard/value/emission/fault comparisons, including every two-byte input.\n%!" !cases
let length_trace original operation position sequence fail_at=
 let trace=ref[]and left=ref sequence and calls=ref 0 in
 let hook text=incr calls;trace:=text:: !trace;
  if !calls=fail_at then raise Token;
  match !left with value::rest->left:=rest;value|[]->String.length text in
 let previous=if original then !O.String.length_hook else !N.String.length_hook in
 if original then O.String.length_hook:=hook else N.String.length_hook:=hook;
 let result=observe(fun()->match operation with
  |0->`Int((if original then O.close_paren else N.close_paren)"x"position)
  |1->`Option((if original then O.close_brace else N.close_brace)"x"position)
  |2->`Int((if original then O.scan_dollar else N.scan_dollar)"x"position~quoted:false~mark:(fun _ _->())~add:(fun _->()))
  |_->`Tilde((if original then O.tilde_prefix else N.tilde_prefix)"x"position~assignment:false))in
 if original then O.String.length_hook:=previous else N.String.length_hook:=previous;
 result,List.rev !trace
let ()=
 for operation=0 to 3 do
  List.iter(fun position->List.iter(fun lengths->for fault=0 to 2 do
   incr cases;ensure "native length read count/order, short circuit or fault changed"
    (length_trace true operation position lengths fault=length_trace false operation position lengths fault)
  done)[[0;7];[0;0];[1;1];[min_int;max_int];[-1;2];[0;min_int];[max_int;-1];[1;max_int]])[min_int;-1;0;1;2;max_int]
 done;
 (* The checked leaf results stay borrowed: no reconstruction of option,
    payload or scanner result records at this boundary. *)
 let brace=Some 7 and tilde=Some("user",9)in
 let result={Shell_scan.dollar_next=4;dollar_output=Shell_scan.Dollar_marker('v',"payload")}in
 let e={Shell.scanner_api_native with A.brace=(fun _ _->brace);tilde=(fun _ _ _->tilde);dollar=(fun _ _ _->result)}in
 ensure "brace option reconstructed"(A.close_brace e "x"0==brace);
 ensure "tilde option reconstructed"(A.tilde_prefix e "x" 0 true==tilde);
 let seen=ref false in
 let next=A.scan_dollar e "$x" 0 true (fun kind payload->
  seen:=kind='v'&&payload==(match result.dollar_output with Shell_scan.Dollar_marker(_,text)->text|_->assert false);
  (* The original reads dollar_next after invoking the selected callback. *)
  Obj.set_field(Obj.repr result)0(Obj.repr 19)) (fun _->failwith "wrong emission")in
 ensure "next index was snapshotted before callback or payload copied"(!seen&&next=19);
 Printf.printf "PASS: primitive fault/read order and borrowed results; dollar next remains a post-callback read (%d total).\n%!" !cases
let message original operation=
 try (match operation with
 |0->ignore((if original then O.close_paren else Shell.close_paren)""(-1))
 |1->ignore((if original then O.close_brace else Shell.close_brace)""(-1))
 |2->ignore((if original then O.scan_dollar else Shell.scan_dollar)""(-1)~quoted:false~mark:(fun _ _->())~add:(fun _->()))
 |_->ignore((if original then O.tilde_prefix else Shell.tilde_prefix)""(-1)~assignment:false));failwith "missing scanner error"
 with Invalid_argument text->text
let ()=
 let matrix original=let samples=Array.init 8(fun i->message original(i mod 4))in
  Array.to_list(Array.map(fun a->Array.to_list(Array.map(fun b->a==b)samples))samples)in
 ensure "native/bytecode error literal occurrence sharing changed"(matrix true=matrix false);
 List.iter(fun original->for operation=0 to 3 do
  let first=message original operation in let saved=first.[0]in
  Bytes.set(Bytes.unsafe_of_string first)0 'X';
  let again=message original operation in let visible=again==first&&again.[0]='X'in
  Bytes.set(Bytes.unsafe_of_string first)0 saved;
  ensure "error message mutation lost canonical literal"visible
 done)[true;false];
 Printf.printf "PASS: complete-shell exception literal identity matrices and unsafe mutation match each backend.\n%!"
let weak value=let w=Weak.create 1 in Weak.set w 0(Some value);fun()->Weak.check w 0
let[@inline never] callback_lifetime original marker tail=
 let text=Bytes.to_string(Bytes.of_string(if marker then "$name"else"$'plain'"))in
 let mark_token=Bytes.create 4096 and add_token=Bytes.create 4096 in
 let wt=weak text and wm=weak mark_token and wa=weak add_token in
 let seen=ref None in
 let sample()=Gc.full_major();Gc.full_major();seen:=Some(wt(),wm(),wa())in
 let mark _ _=ignore(Sys.opaque_identity mark_token);sample()in
 let add _=ignore(Sys.opaque_identity add_token);sample()in
 let scan=if original then O.scan_dollar else Shell.scan_dollar in
 (if tail then ignore(scan text 0~quoted:false~mark~add)
 else let next=scan text 0~quoted:false~mark~add in ignore(Sys.opaque_identity next));
 Option.get !seen
let ()=
 List.iter(fun marker->List.iter(fun tail->
  let old=callback_lifetime true marker tail and current=callback_lifetime false marker tail in
  Printf.printf "scanner callback Weak marker=%b tail=%b old=(%b,%b,%b) Source=(%b,%b,%b)\n%!"marker tail
   (let a,_,_=old in a)(let _,b,_=old in b)(let _,_,c=old in c)
   (let a,_,_=current in a)(let _,b,_=current in b)(let _,_,c=current in c);
  ensure "raw public scanner callback retains consumed text or unused peer"(old=current)
 )[false;true])[false;true]
(* This entry genuinely tailcalls the public API. An ordinary caller keeps
   its own bytecode arguments alive and would mask a lost API entry frame. *)
let tail_seen=ref None
let tail_weak=ref(fun()->false,false,false)
let[@inline never] mark_before token sample=fun _ _->ignore(Sys.opaque_identity token);sample()
let[@inline never] add_before token sample=fun _->ignore(Sys.opaque_identity token);sample()
let[@inline never] mark_after token sample=fun _ _->sample();ignore(Sys.opaque_identity token)
let[@inline never] add_after token sample=fun _->sample();ignore(Sys.opaque_identity token)
let[@inline never] tail_invoke original marker after=
 let text=Bytes.to_string(Bytes.of_string(if marker then "$name"else"$'plain'"))in
 let mark_token=Bytes.create 4096 and add_token=Bytes.create 4096 in
 let wt=weak text and wm=weak mark_token and wa=weak add_token in
 let state()=wt(),wm(),wa()in tail_weak:=state;
 let sample()=Gc.full_major();Gc.full_major();tail_seen:=Some(state())in
 let mark=(if after then mark_after else mark_before)mark_token sample in
 let add=(if after then add_after else add_before)add_token sample in
 let scan=if original then O.scan_dollar else Shell.scan_dollar in
 scan text 0~quoted:false~mark~add
let ()=
 List.iter(fun after->List.iter(fun marker->
  let run original=
   ignore(tail_invoke original marker after);
   let seen=Option.get !tail_seen in
   Gc.full_major();Gc.full_major();
   ensure "tail-called scanner leaks consumed capabilities after return"((!tail_weak)()=(false,false,false));seen in
  let old=run true and current=run false in
  let expected=match Sys.backend_type with
   |Sys.Native->false,(after&&marker),(after&&not marker)
   |Sys.Bytecode->true,true,true|Sys.Other _->old in
  ensure "raw tail-call scanner fixture lost backend/selected-token sensitivity"(old=expected);
  ensure "public scanner non-tail bytecode frame or native callback pruning changed"(old=current)
 )[false;true])[false;true];
 Printf.printf "PASS: genuine tail-called literal/marker callbacks retain the original backend frame and only required native tokens.\n%!"
module Observed=Ocaml_shell_scanner_api_observed_reference
let result_weaks=Weak.create 3
let result_seen=ref None
let[@inline never] result_leaf marker=
 let payload=Bytes.to_string(Bytes.of_string "payload")in
 let output=if marker then Shell_scan.Dollar_marker('v',payload)else Shell_scan.Dollar_literal payload in
 let result={Shell_scan.dollar_next=4;dollar_output=output}in
 List.iteri(fun i value->Weak.set result_weaks i(Some value))[Obj.repr result;Obj.repr output;Obj.repr payload];result
let[@inline never] replace_result_fields()=
 let result=Option.get(Weak.get result_weaks 0)in
 Obj.set_field result 0(Obj.repr 19);
 Obj.set_field result 1(Obj.repr(Shell_scan.Dollar_literal "replacement"))
let[@inline never] result_callback()=
 replace_result_fields();Gc.full_major();Gc.full_major();
 result_seen:=Some(Array.init 3(fun i->Weak.check result_weaks i))
let[@inline never] invoke_observed original marker=
 Observed.Scan.dollar:=(fun _ _ _->result_leaf marker);
 let scan=if original then Observed.scan_dollar else
  fun text index ~quoted ~mark ~add ->
   A.scan_dollar {Shell.scanner_api_native with A.dollar=Observed.Scan.scan_dollar} text index quoted mark add in
 scan "$x"0~quoted:false~mark:(fun _ _->result_callback())~add:(fun _->result_callback())
let ()=
 List.iter(fun marker->
  let run original=
   let next=invoke_observed original marker in
   ensure "raw scanner next field was not read after callback"(next=19);
   let seen=Array.to_list(Option.get !result_seen)in
   Gc.full_major();Gc.full_major();
   ensure "completed scanner leaks raw result/output/payload"(List.init 3(fun i->Weak.check result_weaks i)=[false;false;false]);seen in
  let old=run true and current=run false in
  let expected=match Sys.backend_type with Sys.Native->[true;false;false]|Sys.Bytecode->[true;true;true]|Sys.Other _->old in
  ensure "raw union fixture lost backend-sensitive rooting"(old=expected);
  let show bits = String.concat "" (List.map (fun live -> if live then "1" else "0") bits) in
  ensure (Printf.sprintf "borrowed emission/result/payload rooting changed marker=%b original=%s Source=%s"
    marker (show old) (show current)) (old=current)
 )[false;true];
 Printf.printf "PASS: raw native result/output/payload rooting survives output replacement, with post-callback next reread.\n%!"
