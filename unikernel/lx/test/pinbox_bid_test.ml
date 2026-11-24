module O=Ocaml_pinbox_bid_reference
module A=Pinbox_bid_adapter
module P=Pinbox_bid
let checks=ref 0
let show=function O.Failed message|Pinbox.Failed message->"Failed:"^message|O.Primitive_fault->"fault"|Invalid_argument message->"Invalid:"^message|exn->Printexc.to_string exn
let capture f=try `Value(f())with exn->`Error(show exn)
let old_entries entries=List.map(fun(path,mode,data)->{O.path;mode;data})entries
let new_entries entries=List.map(fun(path,mode,data)->{P.path;mode;data})entries
type implementation = Original | Frozen | Generated
let run ?fault implementation base current=
 O.reset ?at:fault();
 let value=capture(fun()->if implementation = Original then O.diff(old_entries base)(old_entries current)
 else let native={A.native with P.native_sort=(fun values->O.emit "sort" values;List.sort_uniq compare values);
  native_exists=(fun f text->O.emit "exists" [text];String.exists f text);
  native_contains=(fun text byte->O.emit "contains"[text;String.make 1 byte];String.contains text byte)}in
 (if implementation=Frozen then A.run_with else Pinbox_bid_runtime.run_with) native
  (fun message->Pinbox.Failed message)
  (fun old_text new_text->O.emit "hunks"[old_text;new_text];Pinbox.hunks old_text new_text)
  (P.start native(new_entries base)(new_entries current)))in
 value,List.rev !(O.events)
let compare ?fault base current=
 let expected=run ?fault Original base current and frozen=run ?fault Frozen base current in
 let actual=run ?fault Generated base current in
 incr checks;if expected<>actual || frozen<>actual then begin
  Printf.eprintf "bid mismatch #%d\n" !checks;
  let dump(value,events)=Printf.eprintf "value %s\n"(match value with `Value text->Printf.sprintf "%S"text|`Error e->e);
  List.iter(fun(name,args)->Printf.eprintf "%s %s\n"name(String.concat ","(List.map(Printf.sprintf "%S")args)))events in
  dump expected;dump actual;failwith "bid mismatch"end
let inspect base current=
 compare base current;let _,events=run Original base current in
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

let () =
 let convert entries = List.map (fun (path,mode,data) -> { Pinbox_archive.path; mode; data }) entries in
 let data text = Bytes.to_string (Bytes.of_string text) in
 let base = [data "kept",0o644,data "before";data "gone",0o755,data "gone\n"] in
 let current = [data "kept",0o755,data "after";data "new",0o644,data "new\n"] in
 List.iter (fun (base,current) ->
   O.reset ();
   let expected = capture (fun () -> O.diff (old_entries base) (old_entries current)) in
   let actual = capture (fun () -> Pinbox.diff (convert base) (convert current)) in
   assert (actual = expected))
   [(base,current);(current,base);([],current);(base,[]);(base,base);
    ([],[data "bad\tname",0o644,data "text"]);([],["binary",0o644,data "\000"])];
 let left = data "aliased left" and right = data "aliased right" in
 let scope = Lwt.new_key () in
 let sentinel = Failure (data "hunk sentinel") in
 let hunks old_text new_text =
   assert (old_text == left && new_text == right && Lwt.get scope = Some 7);
   raise sentinel in
 (match Lwt.with_value scope (Some 7) (fun () ->
    Pinbox_bid_runtime.diff (fun _ -> assert false) hunks
      (convert ["borrowed",0o644,left]) (convert ["borrowed",0o755,right])) with
  | exception actual when actual == sentinel -> ()
  | _ -> failwith "checked bid native hunk fault identity");
 print_endline "PASS: production bid results and validation faults, borrowed hunk strings and callback scopes."

let () =
 let run diff =
  let old_owner = Weak.create 1 and new_owner = Weak.create 1 in
  let events = ref [] in
  let inspect () =
   Gc.full_major (); Gc.full_major ();
   events := (Weak.check old_owner 0, Weak.check new_owner 0) :: !events in
  let[@inline never] start () =
   let entry data = { Pinbox_archive.path = "/same"; mode=0o644;
                      data = Bytes.to_string (Bytes.of_string data) } in
   let old = entry "old" and fresh = entry "new" in
   Weak.set old_owner 0 (Some old); Weak.set new_owner 0 (Some fresh);
   diff (fun reason -> Pinbox.Failed reason)
     (fun old_text new_text ->
      inspect (); assert (old_text = "old" && new_text = "new"); "hunk\n")
     [old] [fresh] in
  let result = start () in
  inspect (); result,List.rev !events in
 let frozen = run Pinbox_bid_adapter.diff and checked = run Pinbox_bid_runtime.diff in
 assert (checked = frozen);
 print_endline "PASS: bid releases mapped archive entries in the same callback stages."
