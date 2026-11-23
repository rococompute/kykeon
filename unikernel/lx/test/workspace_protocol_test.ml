module O=Ocaml_workspace_protocol_reference
module A=Workspace_protocol_adapter
module P=Workspace_protocol
module T=Workspace_protocol_trace
let checked=ref 0
let observe f=try Ok(f())with e->Error(Printexc.to_string e)
let same label old fresh=incr checked;if old<>fresh then failwith(Printf.sprintf"Workspace protocol mismatch #%d: %s" !checked label)
let encode fields=same"encode"(observe(fun()->O.encode fields))(observe(fun()->A.encode fields))
let decode text=same"decode"(observe(fun()->O.decode text))(observe(fun()->A.decode text))
let parts path=same"parts"(observe(fun()->O.parts path))(observe(fun()->A.parts path))
let entries bytes=
 let old=observe(fun()->O.entries bytes|>List.map(fun(e:O.entry)->e.path,e.mode,e.data))
 and fresh=observe(fun()->A.entries bytes|>List.map(fun(e:P.entry)->e.path,e.mode,e.data))in same"entries"old fresh
let raw fields=O.encode fields
let native={A.native with P.create=T.Buffer.create;
 add_byte=(fun b c->T.Buffer.add_char b c;b);add_text=(fun b s->T.Buffer.add_string b s;b);
 buffer_length=T.Buffer.length;contents=T.Buffer.contents}
let source_encode fields=match P.encode native fields with P.Encoded s->s|P.Encode_failed e->failwith e
let traced ?fault original fields=
 T.reset ?after:fault();let result=observe(fun()->if original then O.encode fields else source_encode fields)in T.enabled:=false;result,List.rev !(T.events)
let traced_entries ?fault original fields=
 T.reset ?after:fault();let bytes=A.encode fields in T.events:=[];T.count:=0;
 let result=observe(fun()->if original then O.entries bytes|>List.map(fun(e:O.entry)->e.path,e.mode,e.data)
  else A.entries_with ~integer:T.integer ~length:String.length bytes|>List.map(fun(e:P.entry)->e.path,e.mode,e.data))in T.enabled:=false;result,List.rev !(T.events)
let fault_checks fields=
 let _,events=traced true fields in for fault=0 to List.length events do
  same"encode ordered fault"(traced ~fault true fields)(traced ~fault false fields)done
let mode_fields mode=["workspace-v1";"path";mode;"file";"bytes"]
let allocation_regressions ()=
 let measure f input=Gc.full_major();let start=Gc.allocated_bytes()and time=Sys.time()in
  let result=observe(fun()->f input)in result,Gc.allocated_bytes()-.start,Sys.time()-.time in
 List.iter(fun mib->List.iter(fun byte->let input=String.make(mib*1024*1024)byte in
  let old,old_bytes,old_time=measure O.parts input and fresh,new_bytes,new_time=measure A.parts input in
  same "large parts"old fresh;
  if new_bytes>2.*.old_bytes+.4096. then failwith "workspace path allocation regression";
  Printf.printf "Workspace parts %d MiB %C: old %.0f B %.4fs; Source %.0f B %.4fs\n%!"mib byte old_bytes old_time new_bytes new_time
 )['x';'/'])[16;64];
 let input=Bytes.to_string(Bytes.of_string "heap-workspace-component")in
 let identity parts=match parts input with [part]->part==input|_->false in
 if not(identity O.parts && identity A.parts)then failwith "workspace component identity changed"
let ()=
 List.iter(fun fields->encode fields;decode(raw fields);fault_checks fields)
 [ [];[""];["a";"\000\255";"longer"];["ok";"data"];["workspace-v1"];mode_fields"0o755"];
 List.iter(fun value->let old=Buffer.create 8 and fresh=Buffer.create 8 in
  O.put_int old value;A.put_int fresh value;same"word bytes"(Buffer.contents old)(Buffer.contents fresh))
 [min_int;min_int+1;-1;0;1;255;256;65535;65536;0x7fffffff;0xffffffff;0x100000000;max_int];
 for value=0 to 65535 do
  let old=Buffer.create 4 and fresh=Buffer.create 4 in O.put_int old value;A.put_int fresh value;
  same"16-bit wire word"(Buffer.contents old)(Buffer.contents fresh)
 done;
 for a=0 to 255 do for b=0 to 255 do
  let text=String.init 2(function 0->Char.chr a|_->Char.chr b)in decode text;parts text
 done done;
 List.iter parts["";"/";"a/";"/a";"a//b";".";"..";"a/./b";"a/../b";"a/b";"...";"x\000y";"a/\000/b"];
 List.iter(fun fields->entries(raw fields))
 [ [];["unknown"];["workspace-v1"];["workspace-v1";"one"];
  ["workspace-v1";"one";"420";"file";"x";"one";"493";"directory";""];
  ["workspace-v1";"one";"420";"directory";"bad"];["workspace-v1";"../x";"bad-mode";"bad-kind";"bad"] ];
 List.iter(fun mode->entries(raw(mode_fields mode));
  let fields=mode_fields mode@ ["second";"420";"file";"next"]in
  let _,events=traced_entries true fields in for fault=0 to List.length events do
   same"integer order/fault"(traced_entries ~fault true fields)(traced_entries ~fault false fields)done)
 ["";"0";"511";"512";"-1";"+7";"0o755";"0x1ff";"0b111";"1_00";" 1";"1 ";"1x";string_of_int min_int;string_of_int max_int];
 for mode=0 to 65535 do entries(raw(mode_fields(string_of_int mode)))done;
 let random=Random.State.make[|0x574952;1729|]in
 for _=1 to 5000 do
  let bytes()=String.init(Random.State.int random 100)(fun _->Char.chr(Random.State.int random 256))in
  let fields=List.init(Random.State.int random 12)(fun _->bytes())in encode fields;decode(raw fields);decode(bytes());parts(bytes());
  entries(raw["workspace-v1";bytes();bytes();bytes();bytes()])
 done;
 List.iter(fun count->let fields=List.init count(fun _->"")in encode fields;decode(raw fields))[32768;32769];
 List.iter(fun count->let fields="workspace-v1"::List.concat_map(fun i->["p"^string_of_int i;"493";"directory";""])(List.init count Fun.id)in entries(raw fields))[4096;4097];
 List.iter(fun size->let data=String.make size 'x'in entries(raw["workspace-v1";"file";"420";"file";data]))[8*1024*1024;8*1024*1024+1];
 List.iter(fun count->let data=String.make(8*1024*1024)'x'in let fields="workspace-v1"::List.concat_map(fun i->["p"^string_of_int i;"420";"file";data])(List.init count Fun.id)in entries(raw fields))[6;7];
 List.iter(fun delta->let field=String.make(P.frame_limit-8+delta)'x'in encode[field])[-1;0;1];
 parts(String.make(1024*1024)'x');parts(String.concat"/"(List.init 20000(fun _->"component")));
 let base=raw["workspace-v1";"path";"420";"file";"contents"]in
 for cut=0 to String.length base do decode(String.sub base 0 cut);entries(String.sub base 0 cut)done;
 for offset=0 to String.length base-1 do for value=0 to 255 do
  let changed=Bytes.of_string base in Bytes.set changed offset(Char.chr value);
  decode(Bytes.to_string changed);entries(Bytes.to_string changed)
 done done;
 List.iter(fun value->let header=Buffer.create 4 in O.put_int header value;decode(Buffer.contents header))
 [min_int;-1;0;1;32768;32769;P.frame_limit;P.frame_limit+1;0xffffffff;max_int];
 List.iter(fun size->let b=Buffer.create 16 in O.put_int b 1;O.put_int b size;Buffer.add_string b "abc";decode(Buffer.contents b))
 [-1;0;1;2;3;4;P.frame_limit;P.frame_limit+1];
 allocation_regressions();
 Printf.printf"PASS: %d workspace frame/path/entry/wire/limit/ordered-fault comparisons matched\n" !checked
