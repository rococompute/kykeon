module type Old=module type of Before with module Checked:=Before.Checked
module type New=module type of After with module Checked:=After.Checked
module A(X:Old)=struct end
module B(X:New)=struct end
module AB=A(After)
module BA=B(Before)
let require label ok=if not ok then failwith label
let collect()=Gc.full_major();Gc.full_major()
let measure f=collect();let start=Gc.allocated_bytes()in
 for _=1 to 1000 do ignore(Sys.opaque_identity(f()))done;Gc.allocated_bytes()-.start
let same label old fresh=
 for _=1 to 10 do ignore(old());ignore(fresh())done;
 let a=measure old and b=measure fresh in
 Printf.printf"%s %.0f/%.0f B\n%!"label a b;require label(a=b)
let ()=
 require"original direct and generic function aliases"
  (Before.member==After.member&&Before.utf8==After.utf8&&Before.quote==After.quote&&Before.text==After.text&&Before.obj==After.obj&&Before.parse_native_json==After.parse_native_json&&After.failf==After.Checked.failf&&After.ok_or_fail==After.Checked.ok_or_fail&&After.sleep==After.Checked.sleep_cell);
 require"fresh root exception owner"(Printexc.exn_slot_name(After.configuration_failed"x")=Printexc.exn_slot_name(After.Failed"x"));
 let bytes=Bytes.make 4096 'p'in let fn()=bytes in
 require"independent generic success"(After.ok_or_fail(Ok bytes)==bytes&&After.ok_or_fail(Ok fn)==fn);
 let json=Pinbox_json.Obj["message",Pinbox_json.Str"hello"]in
 require"generic describe result"(After.describe(fun _->fn)json==fn);
 let parameter=Bytes.to_string(Bytes.make 2048 'e')in
 same"failure constructor"(fun()->Before.configuration_failed parameter)(fun()->After.configuration_failed parameter);
 same"formatted failure"(fun()->try Before.failf"%s:%d"parameter 7 with Before.Failed value->value)(fun()->try After.failf"%s:%d"parameter 7 with After.Failed value->value);
 same"parse_json"(fun()->Before.parse_json"{\"message\": [true,1.5]}")(fun()->After.parse_json"{\"message\": [true,1.5]}");
 same"quote"(fun()->Before.quote"a\nb")(fun()->After.quote"a\nb");
 same"json object"(fun()->Before.obj["a","1"])(fun()->After.obj["a","1"]);
 same"json text"(fun()->Before.text"message"json)(fun()->After.text"message"json);
 same"find_sub"(fun()->Before.find_sub"abcabc""bc"0)(fun()->After.find_sub"abcabc""bc"0);
 same"reply decode"(fun()->Before.reply_native.Pinbox_protocol.native_reply_decode"{}")(fun()->After.reply_native.Pinbox_protocol.native_reply_decode"{}");
 same"command classify"(fun()->Before.command_native.Pinbox_command.parse_reply"{}")(fun()->After.command_native.Pinbox_command.parse_reply"{}");
 same"describe"(fun()->Before.describe Fun.id json)(fun()->After.describe Fun.id json);
 same"untar"(fun()->Before.untar"")(fun()->After.untar"");
 same"files_of"(fun()->Before.files_of"")(fun()->After.files_of"");
 same"hunks"(fun()->Before.hunks"a\n""b\n")(fun()->After.hunks"a\n""b\n");
 same"diff"(fun()->Before.diff[][])(fun()->After.diff[][]);
 same"need_id"(fun()->Before.need_id"1794091815-1a2b3c4d")(fun()->After.need_id"1794091815-1a2b3c4d");
 same"resolve literal"(fun()->Before.resolve"127.0.0.1")(fun()->After.resolve"127.0.0.1");
 require"native reply decoder sharing"(After.command_native.Pinbox_command.parse_error_body==After.reply_native.Pinbox_protocol.native_reply_decode);
 require"splitter identity pattern"((Before.command_native.Pinbox_command.split_lines==Before.wait_native.Pinbox_wait.split_lines)=(After.command_native.Pinbox_command.split_lines==After.wait_native.Pinbox_wait.split_lines));
 print_endline"PASS: complete facade API (Checked implementation types compared separately), generic aliases, root exception and field/closure sharing, 16 exact public allocation comparisons."
