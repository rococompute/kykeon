module P=Tar_fields
module A=Tar_fields_adapter
module O=Ocaml_tar_fields_reference
let checked=ref 0
let show=function O.Fault message->"fault:"^message|exn->Printexc.to_string exn
let native={P.native_length=O.String.length;native_sub=O.String.sub;native_index=O.String.index_opt;
 native_index_from=O.String.index_from_opt;native_map=O.String.map;native_trim=O.String.trim;native_int=O.int_of_string}
let run ?fault original task text=
 O.events:=[];O.serial:=0;O.fault:=fault;
 let result=try `Value(match task with
 |`Octal->`Int(if original then O.octal text else P.octal native text)
 |`Cstr->`Text(if original then O.cstr text else P.cstr native text)
 |`Pax->`Pairs(if original then O.pax text else Tar_fields_native.pax_with native text))with exn->`Error(show exn)in result,List.rev !(O.events)
let compare ?fault task text=
 let expected=run ?fault true task text and actual=run ?fault false task text in incr checked;
 if expected<>actual then begin Printf.eprintf"TAR fields mismatch #%d input=%S\n" !checked text;
 let dump(result,events)=Printf.eprintf"%s\n"(match result with `Value _->"value"|`Error e->e);
 List.iter(fun(name,args,text)->Printf.eprintf"%s %s %S\n"name(String.concat","(List.map string_of_int args))text)events in dump expected;dump actual;failwith"TAR fields differ"end
let inspect task text=compare task text;let _,events=run true task text in for fault=0 to List.length events do compare ~fault task text done
let record key value=
 let body=key^"="^value^"\n"in let rec length n=let next=String.length(string_of_int n)+1+String.length body in if n=next then string_of_int n^" "^body else length next in length 0
let allocation_check()=
 let measure f text=Gc.full_major();let before=Gc.allocated_bytes()in
  ignore(Sys.opaque_identity(f text));Gc.allocated_bytes()-.before in
 List.iter(fun byte->let text=String.make(1024*1024)byte in
  let octal,_,_ = Tar_fields_native.entries in
  let original=measure O.octal text and extracted=measure octal text in
  if extracted>original*.2.+.65536. then failwith "TAR octal per-byte allocation regression"
 )['\000';'0'];
 Printf.printf "PASS: TAR octal NUL/numeric 1MiB allocation remains within native-sized bounds.\n"
let ()=
 allocation_check();
 List.iter(fun text->inspect `Octal text;inspect `Cstr text)
 ["";"\000";"0";"000777";" \000 0777\000 ";"\t\n12\012\r";"\01112\011";"-1";"+1";"1_000";"8";"0o77";"0777\000123";string_of_int max_int;string_of_int min_int];
 for a=0 to 255 do let text=String.make 1(Char.chr a)in compare `Octal text;compare `Cstr text;
 for b=0 to 255 do let text=String.init 2(fun i->Char.chr(if i=0 then a else b))in compare `Octal text;compare `Cstr text done done;
 let corpus=["";"abc";"0 ";"-1 ";"1 ";"2 ";"3 \n";"4 x\n";"5 x=\n";"6 =x\n";"7 a=b\n";
 "999 a=b\n";string_of_int max_int^" a=b\n";string_of_int min_int^" a=b\n";
 record"path""a";record"path""a"^record"path""b";record"path""with spaces"^record"linkpath""x"^record"size""19"]in
 List.iter(inspect `Pax)corpus;
 let rng=Random.State.make[|0x544152;0x504158|]in
 for _=1 to 3000 do let text=String.init(Random.State.int rng 100)(fun _->Char.chr(Random.State.int rng 256))in compare `Pax text;compare `Octal text;compare `Cstr text done;
 for _=1 to 1000 do let text=String.concat""(List.init(Random.State.int rng 8)(fun _->record(List.nth["path";"linkpath";"size";"x"](Random.State.int rng 4))(string_of_int(Random.State.int rng 1000))))in compare `Pax text done;
 compare `Pax(String.concat""(List.init 20000(fun i->record"path"(string_of_int i))));
 compare `Octal(String.make(1024*1024)'0');compare `Cstr(String.make(1024*1024)'a');
 Printf.printf"PASS: %d strict TAR octal/C-string/PAX result/effect/fault comparisons match original OCaml.\n" !checked

let () =
 let octal, cstr, pax = Tar_fields_native.entries in
 let input = Bytes.to_string (Bytes.of_string "borrowed") in
 assert (A.cstr input == input && cstr input == input);
 assert (octal "000777" = A.octal "000777");
 assert (pax (record "path" input) = A.pax (record "path" input));
 Printf.printf "PASS: public TAR field callbacks preserve raw string borrowing and results.\n%!"
