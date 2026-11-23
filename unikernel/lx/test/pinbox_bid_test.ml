module O=Ocaml_pinbox_bid_reference
module A=Pinbox_bid_adapter
module P=Pinbox_bid
let checks=ref 0
let show=function O.Failed message|Pinbox.Failed message->"Failed:"^message|O.Primitive_fault->"fault"|Invalid_argument message->"Invalid:"^message|exn->Printexc.to_string exn
let capture f=try `Value(f())with exn->`Error(show exn)
let old_entries entries=List.map(fun(path,mode,data)->{O.path;mode;data})entries
let new_entries entries=List.map(fun(path,mode,data)->{P.path;mode;data})entries
let run ?fault original base current=
 O.reset ?at:fault();
 let value=capture(fun()->if original then O.diff(old_entries base)(old_entries current)
 else let native={A.native with P.native_sort=(fun values->O.emit "sort" values;List.sort_uniq compare values);
  native_exists=(fun f text->O.emit "exists" [text];String.exists f text);
  native_contains=(fun text byte->O.emit "contains"[text;String.make 1 byte];String.contains text byte)}in
 A.run_with native(fun message->Pinbox.Failed message)
  (fun old_text new_text->O.emit "hunks"[old_text;new_text];Pinbox.hunks old_text new_text)
  (P.start native(new_entries base)(new_entries current)))in
 value,List.rev !(O.events)
let compare ?fault base current=
 let expected=run ?fault true base current in let actual=run ?fault false base current in
 incr checks;if expected<>actual then begin
  Printf.eprintf "bid mismatch #%d\n" !checks;
  let dump(value,events)=Printf.eprintf "value %s\n"(match value with `Value text->Printf.sprintf "%S"text|`Error e->e);
  List.iter(fun(name,args)->Printf.eprintf "%s %s\n"name(String.concat ","(List.map(Printf.sprintf "%S")args)))events in
  dump expected;dump actual;failwith "bid mismatch"end
let inspect base current=
 compare base current;let _,events=run true base current in
 for fault=0 to List.length events do compare ~fault base current done
let ()=
 let modes=[min_int;-1;0;0o600;0o644;0o700;0o755;max_int]in
 List.iter(fun old_mode->List.iter(fun new_mode->List.iter(fun old_text->List.iter(fun new_text->
  compare["a",old_mode,old_text]["a",new_mode,new_text]
 )["";"a";"a\n";"b\n";"\000"])["";"a";"a\n";"\000"] )modes)modes;
 List.iter(fun path->List.iter(fun base->List.iter(fun current->inspect base current)
  [[];[path,0o644,""];[path,0o755,"a\n"];[path,0o644,"\000"]])
  [[];[path,0o644,""];[path,0o600,"b\n"];[path,0o644,"\000"]])
 ["a";"";"dir/file";"a\tb";"a\nb";"a\"b";"a\\b";"\255"];
 inspect["b",0o644,"b\n";"a",0o644,"a\n";"a",0o777,"ignored\n"]
  ["c",0o755,"new\n";"a",0o644,"A\n";"a",0o600,"ignored\n"];
 let rng=Random.State.make[|0x424944;0x44494646|]in
 let make_entries()=List.init(Random.State.int rng 8)(fun _->
  let path=List.nth["a";"b";"dir/c";"d";"e\tbad"](Random.State.int rng 5)in
  let mode=List.nth modes(Random.State.int rng(List.length modes))in
  let data=String.init(Random.State.int rng 60)(fun _->List.nth['a';'b';' ';'\n';'\000';'\255'](Random.State.int rng 6))in path,mode,data)in
 for _=1 to 3000 do inspect(make_entries())(make_entries())done;
 let many=List.init 10000(fun i->string_of_int i,0o644,"unchanged\n")in compare many many;
 compare["old",0o644,String.make(1024*1024)'x']["new",0o755,""];
 Printf.printf "PASS: %d inbox bid union/selection/validation/mode/framing/hunk-effect and fault comparisons match original OCaml.\n" !checks
