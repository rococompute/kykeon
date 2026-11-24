open Lwt.Infix
module O=Ocaml_textutil_options_reference
module N=Textutil_options_production
module T=Textutil_options_trace
let configurations=Textutil_options.native_tables
let checked=ref 0
let scope:int Lwt.key=Lwt.new_key()
type command=Cat|Head|Tail|Wc|Sort|Uniq|Cut|Tr|Paste|Comm|Diff|Cmp|Mktemp|Checksum of string|Seq|Date|Tac|Rev
let tables=[Cat;Head;Tail;Wc;Sort;Uniq;Cut;Tr;Paste;Comm;Diff;Cmp;Mktemp;Checksum"md5"]
let invoke old command=
 match command with
 |Cat->if old then O.cat else N.cat
 |Head->if old then O.head_tail ~tail:false else N.head_tail ~tail:false
 |Tail->if old then O.head_tail ~tail:true else N.head_tail ~tail:true
 |Wc->if old then O.wc else N.wc
 |Sort->if old then O.sort else N.sort
 |Uniq->if old then O.uniq else N.uniq
 |Cut->if old then O.cut else N.cut
 |Tr->if old then O.tr else N.tr
 |Paste->if old then O.paste else N.paste
 |Comm->if old then O.comm else N.comm
 |Diff->if old then O.diff else N.diff
 |Cmp->if old then O.cmp else N.cmp
 |Mktemp->if old then O.mktemp else N.mktemp
 |Checksum algorithm->if old then O.checksum algorithm else N.checksum algorithm
 |Seq->if old then O.seq else N.seq
 |Date->if old then O.date else N.date
 |Tac->if old then O.tac else N.tac
 |Rev->if old then O.rev else N.rev
let context mode events=
 let output name text=
  events:=(name,text,Lwt.get scope)::!events;
  match mode with
  |0->Lwt.return_unit|1->Lwt.fail(Failure"output failed")|2->failwith"output threw"
  |3->Lwt.pause()>|=fun()->events:=("after",name,Lwt.get scope)::!events
  |4->Lwt.pause()>>=fun()->Lwt.fail(Failure"output rejected")
  |_->fst(Lwt.task())in
 {Cmd.cwd="/";env=[];out=output"out";err=output"err";stdin=(fun()->events:=("stdin","",Lwt.get scope)::!events;Lwt.return"");
 piped=false;run=(fun _ ~stdin:_ ~out:_->Lwt.return 0)}
let capture old command args mode=
 T.reset();let events=ref[]in let ctx=context mode events in
 let result=Lwt.with_value scope(Some 700)(fun()->
  match try `Promise(invoke old command ctx args)with e->`Thrown(Printexc.to_string e)with
  |`Thrown error->"throw",Error error
  |`Promise promise->let phase=match Lwt.state promise with Lwt.Return _->"return"|Lwt.Fail e->"fail:"^Printexc.to_string e|Lwt.Sleep->"sleep"in
   if mode=5 then Lwt.cancel promise;
   phase,Lwt.with_value scope(Some 999)(fun()->try Ok(Lwt_main.run promise)with e->Error(Printexc.to_string e)))in
 result,List.map T.view(List.rev !(T.calls)),List.rev !(T.usages),List.rev !events
let check ?(mode=0)command args=
 let old=capture true command args mode and fresh=capture false command args mode in
 incr checked;if old<>fresh then failwith(Printf.sprintf"Textutil configuration mismatch #%d" !checked)
let spec old command=
 ignore(capture old command[]0);
 match !(T.calls)with [call]->call|_->failwith"missing configuration parser call"
let option_forms names arity=
 List.concat_map(fun name->let prefix=if String.length name=1 then"-"else"--"in
  let option=prefix^name in
  let forms=match arity with Cmd.No->[[option];[option^"=value"]]
  |Cmd.Req->[[option];[option;"value"];[option^(if String.length name=1 then"value"else"=value")]]
  |Cmd.Opt->[[option];[option;"value"];[option^(if String.length name=1 then"value"else"=value")]]in
  forms@(if String.length name>1 then List.init(String.length name)(fun n->["--"^String.sub name 0(n+1);"value"])else[])
 )names
let sharing old=
 T.reset();let ctx=context 0(ref[])in
 ignore(invoke old Head ctx[]);ignore(invoke old Tail ctx[]);
 let head_tail=match !(T.calls)with [tail;head]->head.T.spec==tail.T.spec|_->false in
 T.reset();ignore(invoke old(Checksum"md5")ctx[]);ignore(invoke old(Checksum"sha256")ctx[]);
 let checksum=match !(T.calls)with [b;a]->a.T.spec==b.T.spec|_->false in
 T.reset();ignore(invoke old Diff ctx[]);
 let public=if old then O.diff_spec else N.diff_spec in
 let diff=match !(T.calls)with [call]->call.T.spec==public|_->false in
 head_tail,checksum,diff
let public_alias_mutation()=
 let key table text=List.find(fun value->value=text)(List.concat_map fst table)in
 List.iter(fun(name,replacement,commands)->
  let old=key O.diff_spec name and fresh=key N.diff_spec name in
  let save_old=Bytes.of_string old and save_fresh=Bytes.of_string fresh in
  Fun.protect ~finally:(fun()->Bytes.blit save_old 0(Bytes.unsafe_of_string old)0(Bytes.length save_old);
   Bytes.blit save_fresh 0(Bytes.unsafe_of_string fresh)0(Bytes.length save_fresh))
  (fun()->Bytes.set(Bytes.unsafe_of_string old)0 replacement;Bytes.set(Bytes.unsafe_of_string fresh)0 replacement;
   List.iter(fun command->check command["-"^String.make 1 replacement];check command["-123"])commands)
 )[("i",'j',[Uniq;Sort;Diff]);("U",'X',[Diff])]
(* Source routing allocates small action/continuation values before getopt.
   Observe cache identities directly rather than interpreting every front-end
   allocation as an option-table reconstruction. *)
let canonical_configuration command=
 let tables=N.frontend_native.Textutil_frontend.api.Textutil_frontend.api_tables in
 let same actual expected=if actual!=expected then failwith"Textutil canonical configuration record changed"in
 match command with
 |Cat->same tables.Textutil_frontend.table_cat configurations.cat_table
 |Head|Tail->same tables.table_head configurations.head_tail_table
 |Wc->same tables.table_wc configurations.wc_table|Sort->same tables.table_sort configurations.sort_table
 |Uniq->same tables.table_uniq configurations.uniq_table|Cut->same tables.table_cut configurations.cut_table|Tr->same tables.table_tr configurations.tr_table
 |Paste->same tables.table_paste configurations.paste_table|Comm->same tables.table_comm configurations.comm_table
 |Diff->same tables.table_diff configurations.diff_table|Cmp->same tables.table_cmp configurations.cmp_table
 |Mktemp->same tables.table_mktemp configurations.mktemp_table|Checksum _->same tables.table_checksum configurations.checksum_table
 |_->invalid_arg"non-getopt cache command"
let expected_parser_objects command=
 let from table=table.Textutil_options.options,table.Textutil_options.numeric in
 match command with
 |Cat->from configurations.cat_table|Head|Tail->from configurations.head_tail_table|Wc->from configurations.wc_table|Sort->from configurations.sort_table
 |Uniq->from configurations.uniq_table|Cut->from configurations.cut_table|Tr->from configurations.tr_table|Paste->from configurations.paste_table|Comm->from configurations.comm_table
 |Diff->N.diff_spec,configurations.diff_table.Textutil_options.numeric
 |Cmp->from configurations.cmp_table|Mktemp->from configurations.mktemp_table|Checksum _->from configurations.checksum_table
 |_->invalid_arg"non-getopt canonical parser command"
let cache_guard_canaries()=
 let spec=configurations.head_tail_table.Textutil_options.options and numeric=configurations.head_tail_table.Textutil_options.numeric in
 let expect_change change=
  T.reset();T.stop:=true;
  Fun.protect~finally:T.reset(fun()->
   let call spec numeric=try ignore(T.Cmd.getopt ?numeric spec[]);failwith"cache canary parser did not stop"with T.Stop->()in
   call spec numeric;
   let escaped=try change call spec numeric;false with T.Configuration_changed _->true in
   if not escaped then failwith"cache identity guard failed to detect reconstruction")in
 expect_change(fun call spec numeric->call(List.map Fun.id spec)numeric);
 expect_change(fun call spec numeric->
  match numeric with None->failwith"numeric canary must have a boxed option"|Some _->
   let copy:string option=Obj.obj(Obj.dup(Obj.repr numeric))in call spec copy);
 let reject_first actual_spec actual_numeric=
  T.reset();T.stop:=true;T.expected_stopped:=Some(spec,numeric);
  Fun.protect~finally:T.reset(fun()->
   let rejected=try ignore(T.Cmd.getopt ?numeric:actual_numeric actual_spec[]);false with T.Configuration_changed _->true|T.Stop->false in
   if not rejected then failwith"canonical cache guard accepted a wrong first parser object")in
 reject_first(List.map Fun.id spec)numeric;
 let copied_numeric:string option=Obj.obj(Obj.dup(Obj.repr numeric))in reject_first spec copied_numeric
let no_per_call_tables()=
 let ctx=context 0(ref[])in
 List.iter(fun command->
  let measure old=
   let expected=if old then let call=spec true command in call.T.spec,call.T.numeric else expected_parser_objects command in
   T.reset();T.expected_stopped:=Some expected;Gc.full_major();T.stop:=true;let before=Gc.allocated_bytes()in
   Fun.protect~finally:(fun()->T.stop:=false)(fun()->
    for _=1 to 10000 do
     if not old then canonical_configuration command;
     (try ignore(invoke old command ctx[]);failwith"configuration parser stop was swallowed"with T.Stop->())
    done);
   let bytes=Gc.allocated_bytes()-.before in
   if !(T.stopped_calls)<>10000 || !(T.stopped_sample)=None then failwith"configuration cache guard did not observe every parser call";
   bytes in
  let old=measure true and fresh=measure false in
  let name=match command with Cat->"cat"|Head->"head"|Tail->"tail"|Wc->"wc"|Sort->"sort"|Uniq->"uniq"|Cut->"cut"|Tr->"tr"|Paste->"paste"|Comm->"comm"|Diff->"diff"|Cmp->"cmp"|Mktemp->"mktemp"|Checksum algorithm->algorithm^"sum"|_->assert false in
  Printf.printf"Textutil cached config %s: 10000 stable spec/numeric identities, old=%.0f Source=%.0f B (routing delta %.1f B/call)\n%!"name old fresh((fresh-.old)/.10000.);
  checked:= !checked+1
 )tables
let ()=
 List.iter(fun command->
  let original=spec true command and fresh=spec false command in
  if original.T.spec<>fresh.T.spec||original.numeric<>fresh.numeric then failwith"frozen option declaration changed";
  incr checked;
  List.iter(fun(names,arity)->List.iter(check command)(option_forms names arity))original.spec;
  List.iter(check command)[[];["--"];["operand";"--";"-n"];["--unknown"];["-0"];["-123"];["+123"];["-nr"];["";"a\000b"];["--label="]];
  for byte=0 to 255 do check command["-"^String.make 1(Char.chr byte);"value"]done;
  for mode=0 to 5 do check ~mode command["--unknown"]done
 )tables;
 List.iter(fun algorithm->for mode=0 to 5 do check ~mode(Checksum algorithm)[]done)["";"sha256";"b2";"algo\000"];
 for mode=0 to 5 do check ~mode Seq["bad-number"];check ~mode Date["--unknown"];check ~mode Tac[];check ~mode Rev[]done;
 let old=sharing true and fresh=sharing false in
 if old<>fresh||fresh<>(true,true,true)||Textutil.diff_spec!=N.diff_spec then failwith"cached/public table identity changed";
 checked:= !checked+1;
 let flags=List.init 200000(fun n->if n land 1=0 then"-n"else"-r")in check Sort flags;
 let huge="--"^String.make(1024*1024)'x'in List.iter(fun command->check command[huge])tables;
 public_alias_mutation();cache_guard_canaries();no_per_call_tables();
 Printf.printf"PASS: %d Textutil configuration/frozen-table/parser/arity/numeric/alias/status/promise/sharing/resource comparisons\n" !checked

let () =
 let module Frozen = Textutil_options_adapter in
 let old = [Frozen.cat;Frozen.head_tail;Frozen.wc;Frozen.sort;Frozen.uniq;Frozen.cut;
  Frozen.tr;Frozen.paste;Frozen.comm;Frozen.cmp;Frozen.mktemp;Frozen.checksum;Frozen.diff] in
 let current = [configurations.cat_table;configurations.head_tail_table;configurations.wc_table;
  configurations.sort_table;configurations.uniq_table;configurations.cut_table;configurations.tr_table;
  configurations.paste_table;configurations.comm_table;configurations.cmp_table;configurations.mktemp_table;
  configurations.checksum_table;configurations.diff_table] in
 List.iter2 (fun a b ->
  if a <> b || not (List.for_all2 (fun (_,old) (_,checked) -> old == checked) a.Textutil_options.options b.options) then
   failwith "frozen option table changed values or native arity identity"
 ) old current;
 print_endline "PASS: all frozen option tables preserve physical native arities."
