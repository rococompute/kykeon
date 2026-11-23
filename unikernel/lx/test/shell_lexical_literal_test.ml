module O=Ocaml_shell_runtime_full_reference
module S=Shell_parser
let value promise=match Lwt.state promise with Lwt.Return value->value|_->failwith"expected completed host-fake promise"
let slots tokens=List.filter_map(function S.Heredoc slot->Some slot|_->None)tokens
let timed original=
 let pending,_=Lwt.task()in let received=ref None in
 let action~cwd:_ _~stdin=Lwt.map(fun text->received:=Some text;Some(0,"",""))(stdin())in
 let result=if original then
  let io=O.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action()in
  O.external_ io["probe"]~stdin:(fun()->pending){O.o=(fun _->Lwt.return_unit);e=(fun _->Lwt.return_unit)}
 else
  let io=Shell.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action()in
  Shell.external_ io["probe"]~stdin:(fun()->pending){Shell.o=(fun _->Lwt.return_unit);e=(fun _->Lwt.return_unit)}in
 if value result<>0 then failwith"timeout action changed";Option.get !received
let observe original=
 let lex=if original then O.lex else Shell.lex in
 let first=slots(lex"cat <<A <<B")in
 let second=slots(lex"cat <<EOF")in
 let filled=slots(lex"cat <<EOF\nEOF\n")in
 let closed=value(if original then O.closed_channel.input 1 else Shell.closed_channel.input 1)in
 let read path=if original then
  let io=O.make_io~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()in
  value(O.read_path io path)
 else
  let io=Shell.make_io~read:(fun _ _->Lwt.return "")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()in
  value(Shell.read_path io path)in
 let content path=match read path with Ok text->text|Error _->failwith "literal read fixture failed"in
 let null=content "/lexical-literal-null"and other=content "/lexical-literal-other"in
 let timeout=timed original in
 let strings=closed::timeout::null::other::List.map(!)(first@second@filled)in
 if List.exists((<>)"")strings||List.length first<>2||List.length second<>1||List.length filled<>1 then failwith"empty-slot fixture changed";
 let cells=first@second@filled in
 let cell_alias=List.map(fun a->List.map(fun b->a==b)cells)cells in
 let string_alias=List.map(fun a->List.map(fun b->a==b)strings)strings in
 cell_alias,string_alias
let ()=
 Vfs.install "/lexical-literal-null"(Vfs.mk(Vfs.Chr "null")0o666);
 Vfs.install "/lexical-literal-other"(Vfs.mk(Vfs.Chr "tty")0o666);
 let old=observe true and fresh=observe false in
 let _,matrix=old in
 let expected=match Sys.backend_type with Sys.Native->true|Sys.Bytecode->false|Sys.Other _->List.nth(List.nth matrix 0)4 in
 if List.nth(List.nth matrix 0)4<>expected then failwith "complete frozen Shell fixture lost backend literal sensitivity";
 Printf.printf"Lexical literal backend=%s old-unfilled/closed=%b Source=%b old-unfilled/timeout=%b Source=%b\n%!"
  (match Sys.backend_type with Sys.Native->"native"|Sys.Bytecode->"bytecode"|_->"other")
  (List.nth(List.nth matrix 0)4)(List.nth(List.nth(snd fresh)0)4)
  (List.nth(List.nth matrix 1)4)(List.nth(List.nth(snd fresh)1)4);
 if old<>fresh then failwith"public heredoc slot literal origin changed complete-shell alias matrix"
