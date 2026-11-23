(* Large diagnostic formatting is an allocation boundary: the original
   command/bind frame owns live values until formatting ends, then tailcalls
   the pruned reporter. These are actual complete-Shell public calls. *)
module O=Ocaml_shell_scope_reference
module N=Shell_scope_production
module T=Shell_scope_trace
let ensure message condition=if not condition then failwith message
let weak value=let handle=Weak.create 1 in Weak.set handle 0(Some value);fun()->Weak.check handle 0
let bytecode=match Sys.backend_type with Sys.Bytecode->true|Sys.Native->false|Sys.Other name->failwith("unsupported test backend: "^name)

module Formatting=struct
let rendering=ref false
let snapshots=ref[]
let handles=ref(fun()->false,false,false)
let[@inline never] invoke original source path=
 T.reset();Hashtbl.clear(Vfs.entries Vfs.root);
 let marker=Bytes.create 2048 in let wi=weak marker in
 let stdin()=ignore(Sys.opaque_identity marker);Lwt.return""in
 let stdout _=rendering:=false;Lwt.return_unit and stderr _=rendering:=false;Lwt.return_unit in
 let words=[(if source then "source"else"cd");path]in
 let run=if original then
  let io=O.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  let out={O.o=stdout;e=stderr}in let ws=weak io and wo=weak out in
  handles:=(fun()->wi(),wo(),ws());(fun()->O.command io words~stdin out)
 else
  let io=N.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  let out={N.o=stdout;e=stderr}in let ws=weak io and wo=weak out in
  handles:=(fun()->wi(),wo(),ws());(fun()->N.command io words~stdin out)in
 T.hook:=(fun name->if name="resolve"then rendering:=true);
 run()
let run original source path=
 Gc.full_major();rendering:=false;snapshots:=[];
 let alarm=Gc.create_alarm(fun()->if !rendering then snapshots:=(!handles)()::!snapshots)in
 Fun.protect~finally:(fun()->Gc.delete_alarm alarm;T.hook:=(fun _->()))(fun()->
  let promise=invoke original source path in
  (match Lwt.state promise with Lwt.Return 1->()|_->failwith"fixture expected return1");List.sort_uniq compare !snapshots)
let show xs=String.concat","(List.map(fun(a,b,c)->Printf.sprintf"%b/%b/%b"a b c)xs)
let check path=
 List.iter(fun source->for round=1 to 3 do
  let before=run true source path and after=run false source path in
  if before<>after then begin Printf.eprintf"error rendering source=%b round=%d raw=%s Source=%s\n%!"source round(show before)(show after);failwith"diagnostic formatting dropped the native callback context"end;
  let expected=if bytecode||source then[true,true,true]else[false,true,false;false,true,true]in
  ensure"raw large-error GC alarm lost backend sensitivity"(before=expected)
 done)[false;true];
 Printf.printf"PASS: 6 actual 8MiB diagnostic formatting GC-alarm context comparisons.\n%!"
end

module Borrowed_arguments=struct
let rendering=ref false
let snapshots=ref[]
let hooks=ref[]
let handles=ref(fun()->[||])
let[@inline never] invoke original path=
 T.reset();Hashtbl.clear(Vfs.entries Vfs.root);
 let marker=Bytes.create 2048 in let wi=weak marker in
 let unused=Bytes.to_string(Bytes.make 4096 'u')in let rest=[unused]in
 let argv="source"::path::rest in let wu=weak unused and wr=weak rest and wa=weak argv in
 let stdin()=ignore(Sys.opaque_identity marker);Lwt.return""in
 let stdout _=failwith"wrong output"in
 let stderr _=rendering:=false;Gc.full_major();Gc.full_major();hooks:=("stderr",(!handles)())::!hooks;fst(Lwt.task())in
 let run=if original then
  let io=O.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  let out={O.o=stdout;e=stderr}in let ws=weak io and wo=weak out in
  handles:=(fun()->[|wi();wo();ws();wu();wr();wa()|]);(fun()->O.command io argv~stdin out)
 else
  let io=N.make_io~read:(fun _ _->Lwt.return"")~write:(fun _ _->Lwt.return_unit)~cwd:"/"~env:[]~action:(fun ~cwd:_ _ ~stdin:_->Lwt.return_none)()in
  let out={N.o=stdout;e=stderr}in let ws=weak io and wo=weak out in
  handles:=(fun()->[|wi();wo();ws();wu();wr();wa()|]);(fun()->N.command io argv~stdin out)in
 T.hook:=(fun name->if name="resolve"then begin Gc.full_major();Gc.full_major();hooks:=("resolve",(!handles)())::!hooks;rendering:=true end);
 run()
let run original path=
 Gc.full_major();rendering:=false;snapshots:=[];hooks:=[];
 let alarm=Gc.create_alarm(fun()->if !rendering then snapshots:=(!handles)()::!snapshots)in
 Fun.protect~finally:(fun()->Gc.delete_alarm alarm;T.hook:=(fun _->()))(fun()->
 let promise=invoke original path in ensure"source error writer did not stay pending"(Lwt.is_sleeping promise);Gc.full_major();Gc.full_major();hooks:=("pending",(!handles)())::!hooks;
 Lwt.cancel promise;Gc.full_major();Gc.full_major();hooks:=("canceled",(!handles)())::!hooks;
 ignore(Sys.opaque_identity promise);List.sort_uniq compare !snapshots,List.rev !hooks)
let show flags=String.concat"/"(Array.to_list(Array.map string_of_bool flags))
let check path=
 let before=run true path and after=run false path in
 if before<>after then begin
  List.iter(fun(name,(gc,events))->Printf.eprintf"%s formatting=%s\n%!"name(String.concat","(List.map show gc));List.iter(fun(stage,flags)->Printf.eprintf"%s %s=%s\n%!"name stage(show flags))events)["raw",before;"Source",after];
  failwith"source callback retained/released borrowed rest or argv at the wrong phase"end;
 let during=[|true;true;true;true;true;false|]and all=[|true;true;true;true;true;true|]in
 let absent=[|false;false;false;false;false;false|]in
 let resolve=if bytecode then all else during in
 let stderr=if bytecode then[|false;true;false;false;false;false|]else absent in
 let expected_gc=if bytecode then[during;all]else[during]in
 ensure"raw source rest/argv GC fixture lost backend sensitivity"
  (before=(expected_gc,["resolve",resolve;"stderr",stderr;"pending",absent;"canceled",absent]));
 Printf.printf"PASS: actual source read/format/write/pending/cancel borrowed rest/word/argv GC matrix.\n%!"
end

let ()=
 let config=Gc.get()in
 Fun.protect~finally:(fun()->Gc.set config)(fun()->
  Gc.set{config with minor_heap_size=4096;space_overhead=1;major_heap_increment=1};
  (* This size/GC pressure is a test fixture, never a production limit. *)
  let path="/missing/"^String.make(8*1024*1024)'x'in
  Formatting.check path;Borrowed_arguments.check path)
