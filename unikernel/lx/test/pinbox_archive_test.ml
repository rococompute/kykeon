module O=Ocaml_pinbox_archive_reference
module A=Pinbox_archive_adapter
module P=Pinbox_archive
let native = P.native_with Pinbox.skipped
let checks=ref 0
let show= function O.Failed message|Pinbox.Failed message->"Failed:"^message
 | Invalid_argument message->"Invalid:"^message|O.Primitive_fault->"primitive fault"|exn->Printexc.to_string exn
let capture f=try `Value(f())with exn->`Error(show exn)
let same label expected actual=incr checks;if expected<>actual then begin Printf.eprintf "archive mismatch #%d %s\n" !checks label;failwith "archive mismatch"end
let compare ?fault select text=
 let run original driver native=
  O.reset ?at:fault();
  let value=capture(fun()->if original then
   List.map(fun(e:O.entry)->e.path,e.mode,e.data)((if select then O.files_of else O.untar)text)
  else let native={native with P.native_parse=O.int_of_string_opt}in
   List.map(fun(e:P.entry)->e.path,e.mode,e.data)
    (driver native(fun message->Pinbox.Failed message)((if select then P.files_of else P.untar)native text)))in
  value,List.rev !(O.events)in
 let expected=run true A.run_with A.native in
 let frozen=run false A.run_with A.native in
 let actual=run false P.run_with native in
 same "frozen archive adapter result and native number trace" frozen actual;
 incr checks;if expected<>actual then begin
  Printf.eprintf "archive mismatch #%d select=%b bytes=%d\n" !checks select(String.length text);
  let dump(value,events)=Printf.eprintf "value %s, conversions %s\n"(match value with `Error e->e|`Value values->String.concat ";"(List.map(fun(p,m,d)->Printf.sprintf "%S:%o:%d"p m(String.length d))values))(String.concat ","(List.map(Printf.sprintf "%S")events))in
  dump expected;dump actual;failwith "archive mismatch"end
let header ?(typ='0') ?(mode="0000644") ?size ?(prefix="") ?(ustar=true) name data=
 let h=Bytes.make 512 '\000'in
 let set offset limit text=String.iteri(fun i c->if i<limit then Bytes.set h(offset+i)c)text in
 set 0 100 name;set 100 8 mode;set 124 12(Option.value size ~default:(Printf.sprintf "%011o"(String.length data)));
 Bytes.set h 156 typ;if ustar then set 257 5 "ustar";set 345 155 prefix;
 Bytes.to_string h^data^String.make((512-String.length data mod 512)mod 512)'\000'
let pax text=
 let rec fix n=let record=string_of_int n^" "^text^"\n"in if String.length record=n then record else fix(String.length record)in fix 1
let inspect text=
 List.iter(fun select->compare select text;
  O.reset();ignore(capture(fun()->(if select then O.files_of else O.untar)text));
  let count=List.length !(O.events)in for fault=0 to count do compare ~fault select text done)[false;true]
let ()=
 List.iter inspect["";String.make 511 'x';String.make 512 '\000';header "a""abc";header ~prefix:"root""a""";
  header ~ustar:false ~prefix:"ignored""a""x";header ~mode:"invalid""a""";
  header ~size:"00000000077""a""";String.sub(header "a""abc")0 513;
  header ~typ:'L'"ignored""checkout/a-long\000"^header "short""data";
  header ~typ:'x'"ignored"(pax "path=checkout/pax")^header "short""data";
  header ~typ:'g'"ignored"(pax "path=ignored")^header "short""data";
  header ~typ:'L'"ignored""long\000"^header ~typ:'g'"global"""^header "short""data";
  header ~typ:'L'"ignored""long\000"^header ~typ:'x'"extended"(pax "key=value")^header "short""data";
  header ~typ:'x'"ignored""1 "^header "short""data";
  header ~typ:'x'"ignored"(pax "key=value"^"4611686018427387903 ")^header "short""data"];
 List.iter(fun name->inspect(header name "data"))["";"checkout/";"checkout/a";"checkout//a";"/absolute";"..";"a/../b";".git";".git/config";".git/../bad";".jj";"a/.git/b";"a//b";"a/.";".gitignore";"checkout/.."];
 for typ=0 to 255 do inspect(header ~typ:(Char.chr typ)"checkout/a""bytes")done;
 List.iter(fun mode->List.iter(fun size->inspect(header ~mode ~size "checkout/a""data"))
  ["";"0";"1";"00000000004";"0o4";"+4";"-1";"77777777777";"40000000000";"invalid";"_4";" 4\t"])
 ["";"0";"7777777";"+1";"-1";"invalid";" _7 "];
 let rng=Random.State.make[|0x544152;0x504158|]in
 let names=["a";"checkout/a";".git/x";"dir/b";"../unsafe";"a\000tail";"a//b"]in
 for _=1 to 3000 do
  let count=Random.State.int rng 8 in
  let tar=String.concat ""(List.init count(fun _->
    let name=List.nth names(Random.State.int rng(List.length names))in
    let data=String.init(Random.State.int rng 700)(fun _->Char.chr(Random.State.int rng 256))in
    header ~typ:(List.nth['0';'7';'\000';'1';'2';'L';'x';'g'](Random.State.int rng 8))
      ~prefix:(if Random.State.bool rng then ""else "root")name data))in
  let tar=if Random.State.bool rng then tar else String.sub tar 0(Random.State.int rng(String.length tar+1))in
  compare false tar;compare true tar
 done;
 let many=String.concat ""(List.init 10000(fun i->header("checkout/"^string_of_int i)""))in compare false many;compare true many;
 let long_name=String.make(1024*1024)'a'in
 inspect(header ~typ:'L'"ignored"(long_name^"\000")^header "short""data");
 Printf.printf "PASS: %d inbox tar/PAX/long-name/path result, conversion-order and fault comparisons match original OCaml.\n" !checks
