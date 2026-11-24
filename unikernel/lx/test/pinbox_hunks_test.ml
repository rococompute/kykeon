module O=Ocaml_pinbox_hunks_reference
module A=Pinbox_hunks_adapter
module P=Pinbox_hunks
let checked=ref 0
let show=function O.Primitive_fault name->"fault:"^name|Invalid_argument message->"invalid:"^message|exn->Printexc.to_string exn
let capture f=try `Value(f())with exn->`Error(show exn)
let native={A.native with
 P.native_split=O.Textutil.split_keep_last;native_array=O.Array.of_list;
 native_map=O.Array.mapi;native_size=O.Array.length;native_myers=O.Textutil.myers;
 native_blocks=O.Textutil.blocks;native_format=(fun context a b blocks->O.Textutil.format_unified ~context a b blocks);
 native_index=O.String.index_from_opt;native_length=O.String.length;native_sub=O.String.sub;
}
let run ?fault original old_text new_text=
 O.reset ?at:fault();let result=capture(fun()->if original then O.hunks old_text new_text else P.hunks native old_text new_text)in
 result,List.rev !(O.events)
let compare ?fault old_text new_text=
 let expected=run ?fault true old_text new_text in let actual=run ?fault false old_text new_text in
 incr checked;if expected<>actual then begin
  Printf.eprintf "hunk preparation mismatch #%d old=%S new=%S\n" !checked old_text new_text;
  let dump(result,events)=Printf.eprintf "result %s\n"(match result with `Value text->Printf.sprintf "%S"text|`Error error->error);
   List.iter(fun(name,args)->Printf.eprintf "%s %s\n"name(String.concat ","(List.map(Printf.sprintf "%S")args)))events in
  dump expected;dump actual;failwith "hunk preparation differs"end
let inspect old_text new_text=
 compare old_text new_text;let _,events=run true old_text new_text in
 for fault=0 to List.length events do compare ~fault old_text new_text done
let strip_original raw=match O.String.index_opt raw '\n'with None->""|Some first->
 match O.String.index_from_opt raw(first+1)'\n'with None->""|Some second->O.String.sub raw(second+1)(O.String.length raw-second-1)
let ()=
 List.iter(fun old_text->List.iter(inspect old_text)["";"a";"a\n";"b\n";"a\nb\n";"\000";"\255\n"])
 ["";"a";"a\n";"a\nb";"a\nb\n";"\000";"\255"];
 for old_byte=0 to 255 do for new_byte=0 to 255 do compare(String.make 1(Char.chr old_byte))(String.make 1(Char.chr new_byte))done done;
 let rng=Random.State.make[|0x48554e4b;0x50494e|]in
 let sample()=String.init(Random.State.int rng 200)(fun _->List.nth['a';'b';' ';'\n';'\000';'\255'](Random.State.int rng 6))in
 for _=1 to 1000 do inspect(sample())(sample())done;
 List.iter(fun raw->
  let run original=O.reset();let result=capture(fun()->if original then strip_original raw else P.strip_headers native raw)in result,List.rev !(O.events)in
  incr checked;if run true<>run false then failwith "header strip differs"
 )["";"one";"one\n";"one\ntwo\n";"one\ntwo\nrest";"\000\n\255\npayload\000"];
 let region=String.concat ""(List.init 100000(fun _->"unchanged\n"))in
 compare region region;compare(region^"old\n")(region^"new\n");
 Printf.printf "PASS: %d inbox hunk preparation/marker/stage/context/header-strip result and ordered API/fault comparisons match original OCaml.\n" !checked

let () =
 let native = Pinbox_hunks_native.native in
 let original = Pinbox_hunks_adapter.native in
 assert (native.native_split == original.native_split && native.native_array == original.native_array);
 assert (native.native_myers == original.native_myers && native.native_blocks == original.native_blocks);
 let path = Bytes.to_string (Bytes.of_string "file") in
 let contents = [|"borrowed"|] in
 let stamp = Sys.opaque_identity (float_of_int 42) in
 let previous = original.native_file path contents true stamp in
 let actual = native.native_file path contents true stamp in
 let borrowed (file : Textutil.dfile) =
   file.label == path && file.lines == contents && file.time == stamp && file.missing_nl in
 assert (borrowed previous && borrowed actual);
 assert (native.native_lines actual == contents && native.native_missing actual);
 List.iter (fun (before, after) ->
   assert (Pinbox.hunks before after = Pinbox_hunks_adapter.hunks before after)
 ) ["",""; "before\n","after"; "a\000\nb","a\255\nb"; "one\ntwo\n","one\nnew\ntwo\n"];
 print_endline "PASS: public inbox diff preparation shares borrowed raw files and checked formatter outputs."
