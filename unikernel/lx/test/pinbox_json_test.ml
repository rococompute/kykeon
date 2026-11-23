module P = Pinbox_json
module R = Ocaml_pinbox_json_reference
let checks = ref 0
let fail s = failwith s
let check label a b = incr checks; if a <> b then fail label
let rec old_tree = function
 | R.Null -> `Null | R.Bool b -> `Bool b | R.Num f -> `Num (Int64.bits_of_float f)
 | R.Str s -> `Str s | R.Arr xs -> `Arr (List.map old_tree xs)
 | R.Obj xs -> `Obj (List.map (fun (k,v) -> k,old_tree v) xs)
let rec new_tree = function
 | P.Null -> `Null | P.Bool b -> `Bool b | P.Num f -> `Num (Int64.bits_of_float f)
 | P.Str s -> `Str s | P.Arr xs -> `Arr (List.map new_tree xs)
 | P.Obj xs -> `Obj (List.map (fun (k,v) -> k,new_tree v) xs)
let exception_name = function
 | Invalid_argument s -> "Invalid_argument:"^s | Failure s -> "Failure:"^s
 | exn -> Printexc.to_string exn
let old_parse s = try `Value (old_tree (R.parse_json s)) with
 | R.Failed s -> `Error s | exn -> `Exception (exception_name exn)
let native = {
 Pinbox_json_adapter.intrinsics with
 P.native_hex = R.int_of_string_opt;
 native_float = R.float_of_string_opt;
 native_chr = R.Char.chr;
}
let new_parse s = try match Pinbox_json_adapter.parse_with native s with
 | Ok v -> `Value (new_tree v)
 | Error pos -> `Error (Printf.sprintf "the inbox sent JSON this command can't read (at byte %d)" pos)
 with exn -> `Exception (exception_name exn)
let parse s =
 R.calls:=[]; let expected=old_parse s in let old_calls=List.rev !R.calls in
 R.calls:=[]; let actual=new_parse s in let new_calls=List.rev !R.calls in
 let label=Printf.sprintf "parse %S" s in
 check label actual expected; check (label^" primitive order") new_calls old_calls;
 let production=try `Value(new_tree(Pinbox.parse_json s)) with Pinbox.Failed s -> `Error s | exn -> `Exception(exception_name exn) in
 check (label^" production binding") production expected
let () =
 List.iter parse ["";" ";"null";"true";"false";"[ ]";"{}";"[true,false,null]";
 "{\"a\":1,\"a\":2}";"{\"a\" 1}";"[1,]";"{\"a\":1,}";"-";"+.1";"01";"1e9999";
 "1e-9999";"[1e9999,-1e9999]";"truefalse";"\"a\n\000\255b\"";"\"\\q\\/\\z\\'\"";
 "\"\\u0000\\u007f\\u0080\\u07ff\\u0800\\uffff\"";
 "\"\\ud800\\udc00\"";"\"\\ud800\\u0000\"";"\"\\ud800\\uffff\"";
 "\"\\udbff\\uffff\"";"\"\\udc00\"";"\"\\ud800\\uzzzz\"";
 "\"\\ud800\\u000\"";"\"\\u___1\"";"\"\\u1___\"";"\"\\u+123\"";"\"\\u-123\"";
 "\"\\u123\"";"\"\\uzzzz\"";"\"abc\\";"\"abc";"[\"\\u-fff\"]"];
 let rng=Random.State.make [|391;227|] in
 let alphabet="{}[],: \t\r\n\"\\ntfrbueE0123456789+-.az_" in
 for _=1 to 20000 do
  parse (String.init (Random.State.int rng 90) (fun _ -> alphabet.[Random.State.int rng (String.length alphabet)]))
 done;
 for code=0 to 65535 do
  let s=Printf.sprintf "\"\\u%04x\"" code in parse s
 done;
 for _=1 to 6000 do
  let hi=0xd800+Random.State.int rng 1024 and lo=Random.State.int rng 65536 in
  parse (Printf.sprintf "\"\\u%04x\\u%04x\"" hi lo)
 done;
 for _=1 to 4000 do
  let value=String.init (Random.State.int rng 120) (fun _ -> Char.chr(Random.State.int rng 256)) in
  check "quote" (Pinbox.quote value) (R.quote value);
  parse (Pinbox.quote value);
  check "obj" (Pinbox.obj [value,value;"x",value]) (R.obj [value,value;"x",value])
 done;
 List.iter (fun code ->
  let capture f = let b=Buffer.create 10 in
   let result=try f b code; "ok" with exn -> exception_name exn in result,Buffer.contents b in
  check (Printf.sprintf "utf8 %d including partial writes" code) (capture Pinbox.utf8) (capture R.utf8))
  [min_int;-1;0;1;127;128;2047;2048;0xd800;65535;65536;0x10ffff;0x3fffff;0x400000;max_int];
 List.iter (fun s -> let old=R.parse_json s and current=Pinbox.parse_json s in
  List.iter (fun key -> check "member" (new_tree(Pinbox.member key current)) (old_tree(R.member key old));
   check "text" (Pinbox.text key current) (R.text key old)) ["a";"b";"missing"])
  ["{}";"{\"a\":1.5,\"b\":-1.5}";"{\"a\":1e9999,\"b\":true}";"{\"a\":\"abc\",\"b\":null}";
  "{\"a\":[],\"b\":{}}";"{\"a\":false,\"a\":true}"];
 List.iter (fun s ->
  R.calls:=[]; ignore(old_parse s); let count=List.length !R.calls in
  for fault=0 to count-1 do
   R.calls:=[]; R.fault_after:=Some fault;
   let expected=old_parse s in let old_calls=List.rev !R.calls in
   R.calls:=[]; R.fault_after:=Some fault;
   let actual=new_parse s in let new_calls=List.rev !R.calls in
   R.fault_after:=None;
   check "injected primitive exception" actual expected;
   check "injected primitive trace prefix" new_calls old_calls
  done)
  ["[1,2,3]";"\"\\u0080\\u0800\\ud800\\udc00\"";
   "{\"\\u0061\":1.2,\"b\":[true,\"\\uzzzz\"]}";"\"\\ud800\\u0000\"";"\"\\u-fff\""];
 (* Long strings and broad/nested containers exercise the unbounded driver. *)
 parse ("\""^String.make 250000 'x'^"\"");
 parse ("["^String.concat "," (List.init 20000 (fun _ -> "true"))^"]");
 parse (String.make 500 '[' ^ "0" ^ String.make 500 ']');
 Printf.printf "Pinbox JSON: %d differential outcomes, primitive traces and helper checks passed\n" !checks
