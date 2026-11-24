open Lwt.Infix
module H=Textutil_frontend_probe
module Old=Ocaml_textutil_frontend_reference
module New=Textutil_frontend_production
module Raw=Ocaml_textutil_frontend_original
exception Driver_failure=H.Driver_failure
let checks=ref 0
let api old kind algorithm ctx args=
 let cat,head,wc,sort,uniq,cut,tr,seq,tac,rev,paste,comm,diff,cmp,mktemp,checksum,date,formatter=
  if old then Old.cat,Old.head_tail,Old.wc,Old.sort,Old.uniq,Old.cut,Old.tr,Old.seq,Old.tac,Old.rev,Old.paste,Old.comm,Old.diff,Old.cmp,Old.mktemp,Old.checksum,Old.date,Old.iso_time
  else New.cat,New.head_tail,New.wc,New.sort,New.uniq,New.cut,New.tr,New.seq,New.tac,New.rev,New.paste,New.comm,New.diff,New.cmp,New.mktemp,New.checksum,New.date,New.iso_time in
 H.expected_formatter:=Some(Obj.repr formatter);
 match kind with 0->cat ctx args|1->head~tail:false ctx args|2->head~tail:true ctx args|3->wc ctx args|4->sort ctx args|5->uniq ctx args|6->cut ctx args|7->tr ctx args|8->seq ctx args|9->tac ctx args|10->rev ctx args|11->paste ctx args|12->comm ctx args|13->diff ctx args|14->cmp ctx args|15->mktemp ctx args|16->checksum algorithm ctx args|_->date ctx args
let reset_fs()=
 Vfs.root.Vfs.kind<-Vfs.Dir(Hashtbl.create 16);Vfs.next_ino:=Vfs.root.Vfs.ino;Vfs.now:=(fun()->15.);
 Vfs.install"/file"(Vfs.new_file"a\nb\n");Vfs.install"/other"(Vfs.new_file"b\na\n")
let status promise=match Lwt.state promise with
 |Lwt.Return result->`Return result|Lwt.Fail(Driver_failure _ as error)->raise error|Lwt.Fail error->`Fail(Printexc.to_string error)|Lwt.Sleep->`Sleep
let observe old kind args ~mode ~fault ~fault_kind ~override ~mutation=
 reset_fs();H.reset();H.mode:=mode;H.remaining:=fault;H.fault_kind:=fault_kind;H.mutation:=mutation;
 let algorithm=Bytes.of_string"sha256"in H.algorithm_bytes:=Some algorithm;let algorithm=Bytes.unsafe_to_string algorithm in H.expected_algorithm:=Some(Obj.repr algorithm);
 H.expected_arguments:=Some(Obj.repr args);H.expected_parser_arguments:=Some(Obj.repr args);
 let text=Bytes.to_string(Bytes.of_string"rendered payload")and error=Bytes.to_string(Bytes.of_string"bad option")in
 (match override with
 |1->H.parse_override:=Some(Error error)
 |2->H.parse_override:=Some(Ok(["n",Some"1";"literal",None],["/file";"/other"]))
 |_->());
 H.seq_override:=Some(if override=1 then Error error else Ok text);
 H.date_override:=Some(if override=1 then Error error else Ok("+%s",Int64.float_of_bits 0x8000000000000000L));
 let output=Buffer.create 64 and errors=Buffer.create 64 in
 let write label buffer text=H.emit label[String.escaped text];Buffer.add_string buffer text;H.promise label()in
 let ctx={Cmd.cwd="/";env=["CTX","original"];out=write"stdout"output;err=write"stderr"errors;
  stdin=(fun()->H.emit"stdin"[];H.promise"stdin""a\nb\n");piped=true;run=(fun _~stdin:_~out:_->Lwt.return 0)}in
 H.expected_context:=Some(Obj.repr ctx);
 let previous= !Lwt.async_exception_hook and async=ref[]in
 Lwt.async_exception_hook:=(function Driver_failure _ as error->raise error|error->async:=(Printexc.to_string error,Lwt.get H.context)::!async);
 Fun.protect~finally:(fun()->Lwt.async_exception_hook:=previous)(fun()->
  let snapshots=ref[]in
  let alias promise=match !H.last_promise with Some provider->provider==Obj.repr promise|None->false in
  let outcome=try
   let promise=Lwt.with_value H.context(Some 17)(fun()->api old kind algorithm ctx args)in
   snapshots:=[status promise,alias promise];
   while Lwt.is_sleeping promise &&not(Queue.is_empty H.pending)do
    Lwt.with_value H.context(Some 83)(Queue.take H.pending);snapshots:=(status promise,alias promise)::!snapshots
   done;
   if Lwt.is_sleeping promise then if mode=5 then Lwt.with_value H.context(Some 44)(fun()->Lwt.cancel promise)else raise(Driver_failure"unscripted pending frontend");
   snapshots:=(status promise,alias promise)::!snapshots;`Promise(status promise)
  with Driver_failure _ as error->raise error|error->`Throw(Printexc.to_string error)in
  outcome,List.rev !snapshots,List.rev !H.events,List.rev !async,Buffer.contents output,Buffer.contents errors)
let compare ?(mode=0)?fault?(fault_kind=0)?(override=0)?(mutation=0)kind args=
 incr checks;let old=observe true kind args~mode~fault~fault_kind~override~mutation and fresh=observe false kind args~mode~fault~fault_kind~override~mutation in
 if old<>fresh then failwith(Printf.sprintf"frontend mismatch #%d kind%d args=%s mode%d fault%s override%d mut%d\nold=%s\nnew=%s"!checks kind(String.concat","args)mode(match fault with None->"none"|Some n->string_of_int n)override mutation(String.escaped(Marshal.to_string old[]))(String.escaped(Marshal.to_string fresh[])))
let public old kind ctx args=
 let cat,head,wc,sort,uniq,cut,tr,seq,tac,rev,paste,comm,diff,cmp,mktemp,checksum,date=
  if old then Raw.cat,Raw.head_tail,Raw.wc,Raw.sort,Raw.uniq,Raw.cut,Raw.tr,Raw.seq,Raw.tac,Raw.rev,Raw.paste,Raw.comm,Raw.diff,Raw.cmp,Raw.mktemp,Raw.checksum,Raw.date
  else Textutil.cat,Textutil.head_tail,Textutil.wc,Textutil.sort,Textutil.uniq,Textutil.cut,Textutil.tr,Textutil.seq,Textutil.tac,Textutil.rev,Textutil.paste,Textutil.comm,Textutil.diff,Textutil.cmp,Textutil.mktemp,Textutil.checksum,Textutil.date in
 match kind with 0->cat ctx args|1->head~tail:false ctx args|2->head~tail:true ctx args|3->wc ctx args|4->sort ctx args|5->uniq ctx args|6->cut ctx args|7->tr ctx args|8->seq ctx args|9->tac ctx args|10->rev ctx args|11->paste ctx args|12->comm ctx args|13->diff ctx args|14->cmp ctx args|15->mktemp ctx args|16->checksum"sha256"ctx args|_->date ctx args
let fixture kind=match kind with
 |1|2->["-n";"1";"/file"]|6->["-c";"1";"/file"]|7->["a";"x"]|8->["1";"3"]|11|12|13|14->["/file";"/other"]|15->["-p";"/tmp"]|17->["+%s"]|_->["/file"]
let fs_state()=
 let rec visit path node=
  let here=path,node.Vfs.ino,node.mode,node.nlink,Int64.bits_of_float node.mtime in
  match node.kind with
  |Vfs.Dir table->(here,`Dir)::List.concat_map(fun(name,child)->visit(path^"/"^name)child)(List.sort(fun(a,_)(b,_)->Stdlib.compare a b)(List.of_seq(Hashtbl.to_seq table)))
  |Vfs.File{data=Vfs.Mem{b;size}}->[here,`Memory(Bytes.to_string b,size)]
  |Vfs.File{data=Vfs.Disk{off;size}}->[here,`Disk(off,size)]
  |Vfs.Symlink text->[here,`Link text]|Vfs.Builtin text->[here,`Builtin text]|Vfs.Chr text->[here,`Character text]
 in visit""Vfs.root
let real_observe old kind args mode mutate=
 H.reset();reset_fs();ignore(Vfs.mkdir_p"/tmp");Textutil_mktemp_adapter.rng:=Some(Random.State.make[|77;128;3|]);
 (fst Textutil_mktemp.native_services):=Some(Random.State.make[|77;128;3|]);
 let queue=Queue.create()and trace=ref[]and out=Buffer.create 64 and err=Buffer.create 64 in
 let emit label text=trace:=(label,text,Lwt.get H.context)::!trace in
 let operation label value=
  emit label "";
  match mode with
  |0->Lwt.return value|1->raise(H.Fault 1)|2->Lwt.fail(H.Fault 2)
  |_->let promise,wake=Lwt.task()in
   Lwt.on_cancel promise(fun()->emit("cancel:"^label)"");
   if mode<>5 then Queue.add(fun()->emit("resume:"^label)"";if mode=4 then Lwt.wakeup_exn wake(H.Fault 4)else Lwt.wakeup wake value)queue;promise in
 let write label buffer text=emit label text;Buffer.add_string buffer text;
  if mutate then Vfs.write_file"/other""late\n";operation(label^":wait")()in
 let ctx={Cmd.cwd="/";env=[];out=write"out"out;err=write"err"err;stdin=(fun()->operation"stdin""a\nb\n");piped=true;run=(fun _~stdin:_~out:_->Lwt.return 0)}in
 let phases=ref[]in
 let final=try let promise=Lwt.with_value H.context(Some 11)(fun()->public old kind ctx args)in phases:=[status promise];
  while Lwt.is_sleeping promise&&not(Queue.is_empty queue)do Lwt.with_value H.context(Some 29)(Queue.take queue);phases:=status promise::!phases done;
  if Lwt.is_sleeping promise then if mode=5 then Lwt.with_value H.context(Some 43)(fun()->Lwt.cancel promise)else raise(Driver_failure"unexpected real primitive wait");
  status promise with Driver_failure _ as error->raise error|error->`Throw(Printexc.to_string error)in
 final,List.rev !phases,List.rev !trace,Buffer.contents out,Buffer.contents err,fs_state()
let real_cases()=
 for kind=0 to 17 do List.iter(fun args->for mode=0 to 5 do List.iter(fun mutate->incr checks;
  if real_observe true kind args mode mutate<>real_observe false kind args mode mutate then failwith(Printf.sprintf"actual full Textutil mismatch kind%d mode%d"kind mode)
 )[false;true]done)[fixture kind;["--not-an-option"];[]]done
let weak value=let slot=Weak.create 1 in Weak.set slot 0(Some value);slot
let live slot=Gc.full_major();Gc.full_major();Weak.check slot 0
let[@inline never] prepare_context old kind args=
 H.reset();reset_fs();
 let promise,wake=Lwt.task()and input_token=ref 17 and peer_token=ref 19 in
 let input()=ignore(Sys.opaque_identity !input_token);Lwt.return"a\nb\n"in
 let ctx={Cmd.cwd="/";env=[];out=(fun _->promise);err=(fun _->ignore(Sys.opaque_identity !peer_token);promise);stdin=input;piped=true;run=(fun _~stdin:_~out:_->Lwt.return 0)}in
 let slots=weak ctx,weak input,weak input_token,weak peer_token in
 let result=public old kind ctx args in slots,result,wake
let context_lifetimes()=
 List.iter(fun(kind,args)->List.iter(fun cancel->
  let inspect old=
   let (context,input,token,peer),promise,wake=prepare_context old kind args in
   if not(Lwt.is_sleeping promise)then failwith"borrowed context fixture did not reach pending output";
   let during=live context,live input,live token,live peer in
   if cancel then Lwt.cancel promise else Lwt.wakeup wake();
   if Lwt.is_sleeping promise then raise(Driver_failure"context completion did not finish");
   let after=live context,live input,live token,live peer in
   ignore(Sys.opaque_identity promise);during,after in
  let old=inspect true and fresh=inspect false in
  if old<>fresh then failwith(Printf.sprintf"public borrowed ctx lifetime changed kind%d"kind);
  (match snd old with false,false,false,false->()|_->failwith"original context cancellation guard lost sensitivity");
  (if kind=8||kind=17||kind=0&&args=["--bad"]then if fst old<>(false,false,false,false)then failwith"original terminal context release guard lost sensitivity");
  Printf.printf"frontend context kind%d cancel=%b: pending=%s; all released afterwards\n%!"kind cancel(String.concat","(let a,b,c,d=fst old in List.map string_of_bool[a;b;c;d]))
 )[false;true])[0,["--bad"];0,["/file"];8,["1";"2"];9,[];10,[];13,["--bad"];17,["+%s"]]
let canonical_leaves()=
 let api=Textutil.frontend_native.Textutil_frontend.api in
 let tables=api.Textutil_frontend.api_tables in
 let canonical=Textutil_options.native_tables in
 if tables.Textutil_frontend.table_cat!=canonical.cat_table||tables.table_head!=canonical.head_tail_table
    ||tables.table_diff!=canonical.diff_table||tables.table_checksum!=canonical.checksum_table then
   failwith"frontend reconstructed canonical configuration handles";
 if Textutil.diff_spec!=canonical.diff_table.options||Raw.diff_spec!=Textutil_options_adapter.diff.options then
   failwith"public diff spec does not share its canonical option list";
 let days,(months,(_,(_,(strftime,(_, _)))))=Textutil_date_native.commands in
 if Textutil.diff_spec<>Raw.diff_spec then failwith"canonical diff option list changed";
 if Textutil.strftime!=strftime||Textutil.days!=days||Textutil.months_long!=months then
   failwith"canonical native date alias changed";
 if Raw.strftime!=Textutil_date_adapter.strftime||Raw.days!=Textutil_date_adapter.days||Raw.months_long!=Textutil_date_adapter.months_long then failwith"frozen canonical helper/table alias changed";
 if api.Textutil_frontend.strftime!=Textutil.strftime then failwith"date callback identity was wrapped"
let driver_canaries()=
 List.iter(fun old->let escaped=try ignore(observe old 0["/file"]~mode:9~fault:None~fault_kind:0~override:2~mutation:0);false with Driver_failure _->true in
  if not escaped then failwith"driver guard was observed as program behavior")[false;true];
 let escaped=try ignore(status(Lwt.fail(Driver_failure"canary")));false with Driver_failure _->true in
 if not escaped then failwith"failed-promise driver guard did not escape"
let consumed_inputs old=
 H.reset();reset_fs();
 let prepare()=
  let first=Bytes.to_string(Bytes.of_string"/file")in let slot=weak first and observed=ref None and writes=ref 0 in
  let ctx={Cmd.cwd="/";env=[];out=(fun _->incr writes;if !writes=2 then observed:=Some(live slot);Lwt.return_unit);err=(fun _->assert false);stdin=Cmd.no_input;piped=true;run=(fun _~stdin:_~out:_->Lwt.return 0)}in
  let result=public old 9 ctx[first;"/other"]in
  if status result<>`Return 0 then failwith"consumed input fixture failed";!observed in
 prepare()
let input_progress()=
 let old=consumed_inputs true and current=consumed_inputs false in
 if old=None||old<>current then failwith"frontend retained consumed input filename";
 (match Sys.backend_type with Sys.Native->if old<>Some false then failwith"native consumed input guard lost sensitivity"|_->());
 Printf.printf"frontend consumed input path: old=%s Source=%s\n%!"(match old with Some b->string_of_bool b|_->"missing")(match current with Some b->string_of_bool b|_->"missing")
let resources()=
 let measure old kind arguments input=
  H.reset();reset_fs();let bytes=ref 0 and pointer=ref false in
  let ctx={Cmd.cwd="/";env=[];out=(fun text->bytes:= !bytes+String.length text;pointer:=text==input;Lwt.return_unit);err=(fun _->Lwt.return_unit);stdin=(fun()->Lwt.return input);piped=true;run=(fun _~stdin:_~out:_->Lwt.return 0)}in
  Gc.full_major();let before=Gc.allocated_bytes()in let promise=public old kind ctx arguments in
  let allocated=Gc.allocated_bytes()-.before in
  if Lwt.is_sleeping promise then raise(Driver_failure"resource fixture unexpectedly pending");status promise,!bytes,!pointer,allocated in
 let check label kind arguments input=
  let old_status,old_bytes,old_pointer,old=measure true kind arguments input in
  let next_status,next_bytes,next_pointer,current=measure false kind arguments input in
  if old_status<>next_status||old_bytes<>next_bytes||old_pointer<>next_pointer||current>old+.16384. then failwith("frontend allocation/identity amplification: "^label);
  Printf.printf"frontend resource %s: old=%.0f Source=%.0f B\n%!"label old current in
 check"1M-unused-arguments"0("--not-an-option"::List.init 1000000(fun _->"unused"))"";
 List.iter(fun size->let text=String.make size 'x'in
  check("unused-word-"^string_of_int size)0["--not-an-option";text]"";
  check("cat-input-"^string_of_int size)0[]text
 )[16777216;67108864]
let date_literal_roles()=
 let inspect old=
  H.reset();reset_fs();let outputs=ref[]in
  let ctx={Cmd.cwd="/";env=[];out=(fun text->outputs:=text::!outputs;Lwt.return_unit);err=(fun _->assert false);stdin=Cmd.no_input;piped=true;run=(fun _~stdin:_~out:_->Lwt.return 0)}in
  let invoke()=if status(public old 17 ctx["+"])<>`Return 0 then failwith"empty date-format fixture failed"in
  invoke();invoke();let latest,first=match !outputs with latest::first::_->latest,first|_->assert false in
  if first<>"\n"then failwith"empty date format did not yield newline";
  let repeated=latest==first and bytes=Bytes.unsafe_of_string first and saved=first.[0]in
  Fun.protect~finally:(fun()->Bytes.set bytes 0 saved)(fun()->Bytes.set bytes 0 'Q';invoke();match !outputs with third::_->repeated,third==first,Bytes.to_string(Bytes.of_string third)|_->assert false)in
 if inspect true<>inspect false then failwith"date output literal/allocation roles changed"
let date_result_lifetime()=
 let inspect old=
  H.reset();reset_fs();H.date_lifetime_probe:=true;
  let ctx={Cmd.cwd="/";env=[];out=(fun _->Lwt.return_unit);err=(fun _->assert false);stdin=Cmd.no_input;piped=true;run=(fun _~stdin:_~out:_->Lwt.return 0)}in
  let result=if old then Old.date ctx["+%s"]else New.date ctx["+%s"]in
  if status result<>`Return 0 then failwith"date result lifetime fixture failed";
  let observed= !H.date_lifetime_observed in H.reset();observed in
 let old=inspect true and current=inspect false in
 Printf.printf"frontend date wrappers at formatter: old=%s Source=%s\n%!"(match old with Some(a,b)->Printf.sprintf"%b,%b"a b|_->"missing")(match current with Some(a,b)->Printf.sprintf"%b,%b"a b|_->"missing");
 if old=None||old<>current then failwith"date retained consumed option result wrappers"
let diff_snapshot_and_live_numeric()=
 let tables=List.map Obj.repr [Textutil_options_adapter.diff; Textutil_options.native_tables.diff_table] in
 let saved=List.map (fun table -> table,Obj.field table 0,Obj.field table 1) tables in
 let run old arguments=
  H.reset();reset_fs();let output=Buffer.create 64 and errors=Buffer.create 64 in
  let ctx={Cmd.cwd="/";env=[];out=(fun text->Buffer.add_string output text;Lwt.return_unit);err=(fun text->Buffer.add_string errors text;Lwt.return_unit);stdin=Cmd.no_input;piped=true;run=(fun _~stdin:_~out:_->Lwt.return 0)}in
  let result=public old 13 ctx arguments in status result,Buffer.contents output,Buffer.contents errors in
 Fun.protect~finally:(fun()->List.iter(fun(table,options,numeric)->Obj.set_field table 0 options;Obj.set_field table 1 numeric)saved)(fun()->
  List.iter(fun table->Obj.set_field table 0(Obj.repr[]))tables;
  let old=run true["-u";"/file";"/other"]and current=run false["-u";"/file";"/other"]in
  if old<>current then failwith"diff reread mutated options instead of public snapshot";
  (match old with `Return 1,text,"" when String.length text>0->()|_->failwith"diff options-snapshot fixture lost sensitivity");
  List.iter(fun(table,options,_)->Obj.set_field table 0 options;Obj.set_field table 1(Obj.repr None))saved;
  let old=run true["-3";"/file";"/other"]and current=run false["-3";"/file";"/other"]in
  if old<>current then begin
   let show (status,out,error) =
     let result=match status with `Return n->string_of_int n|`Fail _->"fail"|`Sleep->"sleep" in
     Printf.sprintf "%s [%s] [%s]" result (String.escaped out) (String.escaped error) in
   failwith(Printf.sprintf "diff numeric projection changed old=%s Source=%s" (show old) (show current))
  end;
  (match Sys.backend_type,old with
   | Sys.Native,(`Return 1,text,"") when text<>"" -> ()
   | Sys.Bytecode,(`Return 2,"",diagnostic) when diagnostic<>"" -> ()
   | _ -> failwith"diff numeric mutation fixture failed"))
let genuine_phase_scopes()=
 let module W=Textutil_frontend_scope in
 let run old kind=
  H.reset();reset_fs();
  Fun.protect~finally:W.stop(fun()->
   let result=if old then Ocaml_textutil_frontend_plain.frontend_scope_start kind()else Textutil_frontend_plain.frontend_scope_start kind()in
   let outcome=status result in
   if kind>=6 then begin
    if outcome<>`Sleep then raise(Driver_failure"plain output witness did not stay pending");
    W.observe"pending-return";Lwt.cancel result;W.observe"cancelled-return"
   end else(match outcome with `Sleep->raise(Driver_failure"plain phase fixture unexpectedly pending")|_->());
   outcome,List.rev !W.sampled,List.rev !W.states)in
 for kind=0 to 7 do
  let old=run true kind and current=run false kind in
  if old<>current then failwith(Printf.sprintf"genuine frontend GC phase mismatch kind%d old=%s new=%s"kind(String.escaped(Marshal.to_string old[]))(String.escaped(Marshal.to_string current[])));
  let _,samples,callbacks=old in
  if samples=[]then failwith"plain phase fixture did not observe a natural GC alarm";
  (match Sys.backend_type with
  |Sys.Native->if not(List.exists(fun state->state=[true;true;true;false;false;true])samples)then failwith"native consumed-argv phase guard lost sensitivity"
  |Sys.Bytecode when kind=1||kind=2||kind>=6->if List.assoc_opt"public-out"callbacks<>Some[true;true;true;true;true;true]then failwith"bytecode terminal argv guard lost sensitivity"
  |Sys.Bytecode->if not(List.mem[true;true;true;true;true;true]samples)then failwith"bytecode parser argv guard lost sensitivity"
  |_->());
  if kind>=6 then List.iter(fun phase->if List.assoc_opt phase callbacks<>Some[false;false;false;false;false;false]then failwith"terminal promise retained consumed entry frame")["pending-return";"cancelled-return"];
  Printf.printf"frontend genuine phase kind%d: natural-GC and public callback vectors match\n%!"kind
 done
let contracts()=canonical_leaves();driver_canaries();context_lifetimes();input_progress();date_literal_roles();date_result_lifetime();diff_snapshot_and_live_numeric();genuine_phase_scopes()
let ()=if Array.length Sys.argv=2&&Sys.argv.(1)="--contracts"then(contracts();exit 0)
let ()=
 contracts();real_cases();resources();
 let corpus=[[];["--bad"];["--"];["-n";"1";"/file"];["+2"];["-2"];["-a";"/file"];["-C3"];["-U";"4"];["--check";"/file"];["-r";"/file"];["/file";"/other"];["-";"/missing"];[""];["\000";"\255"]]in
 for kind=0 to 17 do List.iter(fun args->for override=0 to 2 do for mode=0 to 5 do compare~override~mode kind args done done)corpus done;
 for kind=0 to 17 do for override=0 to 2 do for mode=0 to 5 do for fault_kind=0 to 2 do for fault=0 to 13 do compare~override~mode~fault_kind~fault kind["-n";"2";"/file"]done done done done done;
 for override=1 to 2 do compare~override~mutation:1 16["/file"]done;
 let random=Random.State.make[|51;771;94|]and atoms=[|"";"--bad";"--";"-n";"-c";"2";"-2";"+2";"-";"--check";"/file";"/missing";"-u";"--suffix=x";"-r";"+%s"|]in
 for _=1 to 3000 do let args=List.init(Random.State.int random 9)(fun _->atoms.(Random.State.int random(Array.length atoms)))in
  compare~override:(Random.State.int random 3)~mode:(Random.State.int random 6)(Random.State.int random 18)args done;
 for byte=0 to 255 do for kind=0 to 17 do List.iter(fun args->compare kind args)[["-"^String.make 1(Char.chr byte);"/file"];[String.make 1(Char.chr byte)]]done done;
 Printf.printf"textutil frontend: %d complete-original/actual-copy route/alias/effect/scope/fault comparisons passed\n%!"!checks

let () =
 let module Frozen = Textutil_frontend_adapter in
 let module Source = Textutil_frontend in
 let native = Textutil.frontend_native in
 let frozen = {
  Frozen.api=native.api;getopt=native.getopt;head_arguments=native.head_arguments;
  diff_arguments=native.diff_arguments;invoke=native.invoke;usage=native.usage;
  diff_error=native.diff_error;sequence=native.sequence;date_options=native.date_options;
  inputs=native.inputs;output=native.output
 } in
 let key = Lwt.new_key () in
 let marker = Failure "native sequence output" in
 let payload = Bytes.to_string (Bytes.make 4096 '3') in
 let trace perform =
  let pending, wake = Lwt.task () in
  let ctx : Cmd.ctx = {
   cwd="/";env=[];out=(fun _ -> Lwt.return_unit);err=(fun _ -> Lwt.return_unit);
   stdin=(fun () -> Lwt.return "");piped=false;run=(fun _ ~stdin:_ ~out:_ -> Lwt.return 0)
  } in
  let writes = ref [] in
  let output actual contents =
   if actual != ctx || contents != payload then failwith "frontend output lost borrowed identity";
   writes := Lwt.get key :: !writes;
   pending
  in
  let result = Lwt.with_value key (Some 51) (fun () -> perform output (fun _ -> Ok payload) ctx) in
  let sleeping = Lwt.is_sleeping result in
  Lwt.with_value key (Some 79) (fun () -> Lwt.wakeup_exn wake marker);
  sleeping, !writes, (match Lwt.state result with Lwt.Fail error -> error == marker | _ -> false)
 in
 let old = trace (fun output sequence ctx -> Frozen.run {frozen with output;sequence} Source.Seq ctx []) in
 let fresh = trace (fun output sequence ctx -> Source.run {native with output;sequence} Source.Seq ctx []) in
 if old <> (true,[Some 51],true) || fresh <> old then
  failwith "frontend changed frozen output scope or exact rejection";
 print_endline "PASS: exact frozen frontend context, borrowed output, and rejection identity."

let () =
 let original = Raw.iso_time in
 let current = Textutil.iso_time in
 let observe f value = try Ok (f value) with error -> Error (Printexc.to_string error) in
 List.iter (fun value -> assert (observe original value = observe current value))
  [0.; -0.; 1.; -1.; 0.999999999999; -0.999999999999; 1.000000000001;
   -1.000000000001; 86400.9999999; -86400.9999999; infinity; neg_infinity; nan;
   max_float; -.max_float; (Int64.float_of_bits 1L); -.(Int64.float_of_bits 1L);
   253402300799.999; -62167219200.998];
 let random = Random.State.make [|0x54494d45|] in
 for _ = 1 to 4096 do
  let bits = Random.State.int64 random Int64.max_int in
  List.iter (fun bits ->
   let value = Int64.float_of_bits bits in
   assert (observe original value = observe current value))
   [bits; Int64.logor bits Int64.min_int]
 done;
 print_endline "PASS: checked diff timestamps retain dates, fractional boundaries and native faults."

let () =
  let module Frozen = Ocaml_textutil_public_root_reference in
  assert (Textutil.days == Frozen.days && Textutil.months_long == Frozen.months_long);
  assert (Textutil.strftime == Frozen.strftime && Textutil.parse_date == Frozen.parse_date);
  assert (Textutil.rng == Frozen.rng && Textutil.diff_spec == Frozen.diff_spec);
  assert (Textutil.key_text == Frozen.key_text && Textutil.format_normal == Frozen.format_normal);
  List.iter (fun specification ->
    match Textutil.parse_list specification, Frozen.parse_list specification with
    | Ok actual, Ok expected ->
        for index = -2 to 20 do assert (actual index = expected index) done
    | Error actual, Error expected -> assert (actual = expected)
    | _ -> failwith "public range driver changed its result"
  ) [""; "1"; "1-2,5-8"; "5-"; "-4"; "4-1"; "7-7"; "1,$"; "999999999999999999999"];
  List.iter (fun sep ->
    List.iter (fun final ->
      assert (Textutil.join_lines ~sep ~final [""; "one"; "two\000"] =
              Frozen.join_lines ~sep ~final [""; "one"; "two\000"])
    ) [false; true]
  ) ['\000'; '\n'; ':'];
  print_endline "PASS: the Textutil public root retains borrowed calendar, RNG, option, and formatter handles."
