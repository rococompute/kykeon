open Lwt.Infix
module Real_cmd=Cmd
module Real_options=Textutil_options_adapter
module Real_stream=Textutil_stream_command_native
module Real_sort=Textutil_sort_command_native
module Real_transform=Textutil_transform_command_adapter
module Real_transform_source=Textutil_transform_command
module Real_diff=Textutil_diff_command_adapter
module Real_mktemp=Textutil_mktemp_adapter
module Real_mktemp_source=Textutil_mktemp
module Real_checksum=Textutil_checksum_adapter
module Real_seq=Textutil_seq_adapter
module Real_date=Textutil_date_adapter
module Real_date_native=Textutil_date_native
module Real_core=Textutil_core
module Real_vfs=Vfs
exception Fault of int
exception Driver_failure of string
let context:int Lwt.key=Lwt.new_key()
let events=ref[]and remaining=ref None and fault_kind=ref 0 and mode=ref 0 and simulated=ref true
let pending:(unit->unit)Queue.t=Queue.create()
let last_promise=ref None
let expected_context=ref None and expected_formatter=ref None and expected_algorithm=ref None
let expected_parser_arguments:Obj.t option ref=ref None
let expected_arguments=ref None and parsed_options=ref None and parsed_operands=ref None
let format_time=ref None and format_text=ref None
let mutation=ref 0 and algorithm_bytes=ref None
let parse_override=ref None and seq_override=ref None and date_override=ref None
let date_lifetime_probe=ref false
let date_lifetime_observed:(bool*bool)option ref=ref None
let date_result_slot:Obj.t Weak.t ref=ref(Weak.create 1)
let date_pair_slot:Obj.t Weak.t ref=ref(Weak.create 1)
let[@inline never] weak_object value=let slot=Weak.create 1 in Weak.set slot 0(Some(Obj.repr value));slot
let transforms_override=ref None
let emit name arguments=
 events:=(name,arguments,Lwt.get context)::!events;
 match !remaining with None->()|Some 0->raise(match !fault_kind mod 3 with 0->Fault 7|1->Real_vfs.Err 5|_->Invalid_argument"leaf fault")|Some n->remaining:=Some(n-1)
let alias expected value=match !expected with None->"unset"|Some object_->string_of_bool(object_==Obj.repr value)
let save promise=last_promise:=Some(Obj.repr promise);promise
let promise label status=
 let result=match !mode with
 |0->Lwt.return status|1->raise(Fault 31)|2->Lwt.fail(Fault 32)|9->fst(Lwt.task())
 |_->let promise,wake=Lwt.task()in
  Lwt.on_cancel promise(fun()->emit("cancel:"^label)[]);
  if !mode<>5 then Queue.add(fun()->if Lwt.is_sleeping promise then
   try emit("complete:"^label)[];if !mode=4 then Lwt.wakeup_exn wake(Fault 34)else Lwt.wakeup wake status
   with Driver_failure _ as error->raise error|error->if Lwt.is_sleeping promise then Lwt.wakeup_exn wake error else raise error)pending;
  promise in save result
let words arguments=List.map String.escaped arguments
let spec_name spec=
 let candidates=["cat",Real_options.cat;"head",Real_options.head_tail;"wc",Real_options.wc;"sort",Real_options.sort;"uniq",Real_options.uniq;"cut",Real_options.cut;"tr",Real_options.tr;"paste",Real_options.paste;"comm",Real_options.comm;"diff",Real_options.diff;"cmp",Real_options.cmp;"mktemp",Real_options.mktemp;"checksum",Real_options.checksum]
   @ (let t = Textutil_options.native_tables in
      ["cat",t.cat_table;"head",t.head_tail_table;"wc",t.wc_table;"sort",t.sort_table;"uniq",t.uniq_table;
       "cut",t.cut_table;"tr",t.tr_table;"paste",t.paste_table;"comm",t.comm_table;"diff",t.diff_table;
       "cmp",t.cmp_table;"mktemp",t.mktemp_table;"checksum",t.checksum_table])in
 match List.find_opt(fun(_,table)->table.Textutil_options.options==spec)candidates with Some(name,table)->name,table|None->raise(Driver_failure"noncanonical option table")
let checked_parse ?stop_at_operand ?numeric spec arguments=
 let name,table=spec_name spec in
 emit("getopt:"^name)(alias expected_parser_arguments arguments::string_of_bool(numeric==table.Textutil_options.numeric)::words arguments);
 if !mutation=1 then Option.iter(fun bytes->if Bytes.length bytes>0 then Bytes.set bytes 0 'X')!algorithm_bytes;
 let result=match !parse_override with Some result->result|None->Real_cmd.getopt ?stop_at_operand ?numeric spec arguments in
 (match result with Ok(options,operands)->parsed_options:=Some(Obj.repr options);parsed_operands:=Some(Obj.repr operands)|Error _->());result
module Cmd=struct
 include Real_cmd
 let getopt=checked_parse
 let usage ctx name message code=
  emit"usage"[alias expected_context ctx;name;message;string_of_int code];
  if !simulated then promise"usage"code else save(Real_cmd.usage ctx name message code)
end
module Options=struct
 include Real_options
 let head_name tail=emit"head-name"[string_of_bool tail];Real_options.head_name tail
 let checksum_name algorithm=emit"checksum-name"[alias expected_algorithm algorithm;algorithm];Real_options.checksum_name algorithm
end
module Options_source=struct
 include Textutil_options
 let head_name tail=emit"head-name"[string_of_bool tail];Textutil_options.head_name tail
 let checksum_name algorithm=emit"checksum-name"[alias expected_algorithm algorithm;algorithm];Textutil_options.checksum_name algorithm
end
let runner label actual ctx options operands=
 emit label[alias expected_context ctx;alias parsed_options options;alias parsed_operands operands;String.concat","operands];
 if !simulated then promise label(-71)else save(actual ctx options operands)
let traced_head_arguments actual tail args=
 emit"head-arguments"[string_of_bool tail;alias expected_arguments args];
 let rewritten=actual tail args in expected_parser_arguments:=Some(Obj.repr rewritten);rewritten
module Frozen_stream=struct
 module Real=Textutil_stream_command_adapter
 include Real
 let head_arguments tail args=traced_head_arguments Real.head_arguments tail args
 let run_cat ctx opts files=runner"cat"Real.run_cat ctx opts files
 let run_wc ctx opts files=runner"wc"Real.run_wc ctx opts files
 let run_head ctx tail opts files=runner("head:"^string_of_bool tail)(fun ctx opts files->Real.run_head ctx tail opts files)ctx opts files
end
module Stream=struct
 include Real_stream
 let head_arguments tail args=traced_head_arguments Real_stream.head_arguments tail args
 let run_cat ctx opts files=runner"cat"Real_stream.run_cat ctx opts files
 let run_wc ctx opts files=runner"wc"Real_stream.run_wc ctx opts files
 let run_head ctx tail opts files=runner("head:"^string_of_bool tail)(fun ctx opts files->Real_stream.run_head ctx tail opts files)ctx opts files
end
let sort_inputs read ctx name files process=
 emit"inputs"[alias expected_context ctx;name;String.concat","files];
 save(read ctx name files process)
module Frozen_sort=struct
 include Textutil_sort_command_adapter
 let run ctx opts files=runner"sort"run ctx opts files
 let read_inputs ctx name files process=sort_inputs read_inputs ctx name files process
end
module Sort=struct
 include Real_sort
 let run ctx opts files=runner"sort"Real_sort.run ctx opts files
 let read_inputs ctx name files process=sort_inputs Real_sort.read_inputs ctx name files process
end
module Transform=struct
 include Real_transform
 let run ctx command opts files=
  let name=match command with Textutil_transform_command.Uniq->"uniq"|Cut->"cut"|Tr->"tr"|Paste->"paste"|Comm->"comm"|Cmp->"cmp"in
  runner name(fun ctx opts files->Real_transform.run ctx command opts files)ctx opts files
end
module Transform_source=struct
 include Real_transform_source
 let run native ctx command opts files =
  let name=match command with Textutil_transform_command.Uniq->"uniq"|Cut->"cut"|Tr->"tr"|Paste->"paste"|Comm->"comm"|Cmp->"cmp" in
  runner name (fun ctx opts files -> Real_transform_source.run native ctx command opts files) ctx opts files
end
module Diff=struct
 include Real_diff
 let run ctx formatter opts files=emit"diff-formatter"[alias expected_formatter formatter];runner"diff"(fun ctx opts files->Real_diff.run ctx formatter opts files)ctx opts files
 let error ctx formatter message=emit"diff-error"[alias expected_context ctx;alias expected_formatter formatter;message];if !simulated then promise"diff-error"2 else save(Real_diff.error ctx formatter message)
end
module Diff_policy=struct
 include Textutil_diff_command
 let native_run=Diff.run
 let native_error=Diff.error
 let rewrite_arguments args=emit"diff-arguments"[alias expected_arguments args];let rewritten=Textutil_diff_command.rewrite_arguments args in expected_parser_arguments:=Some(Obj.repr rewritten);rewritten
end
module Mktemp=struct include Real_mktemp let run ctx opts files=runner"mktemp"Real_mktemp.run ctx opts files end
module Mktemp_source=struct
 include Real_mktemp_source
 let native_services =
  let rng,run = Real_mktemp_source.native_services in
  rng,(fun ctx opts files -> runner "mktemp" run ctx opts files)
end
module Checksum=struct
 include Real_checksum
 let run ctx algorithm opts files=emit"checksum-algorithm"[alias expected_algorithm algorithm;algorithm];runner"checksum"(fun ctx opts files->Real_checksum.run ctx algorithm opts files)ctx opts files
end
module Checksum_source=struct
 include Textutil_checksum
 let run_native ctx algorithm opts files=emit"checksum-algorithm"[alias expected_algorithm algorithm;algorithm];runner"checksum"(fun ctx opts files->Textutil_checksum.run_native ctx algorithm opts files)ctx opts files
end
let observed_sequence run args =
 emit "sequence" [alias expected_arguments args];
 match !seq_override with Some result -> result | None -> run args
module Seq=struct
 include Real_seq
 let run = observed_sequence Real_seq.run
end
module Seq_source=struct
 include Textutil_seq
 let run_with native args = observed_sequence (Textutil_seq.run_with native) args
end
module Core=struct
 include Real_core
 let tac_text text=emit"tac-render"[String.escaped text];match !transforms_override with Some text->text|None->Real_core.tac_text text
 let reverse_text text=emit"rev-render"[String.escaped text];match !transforms_override with Some text->text|None->Real_core.reverse_text text
end
module Vfs=struct
 include Real_vfs
 let lookup ?follow ~cwd path=emit"date-reference"[cwd;path];Real_vfs.lookup ?follow ~cwd path
end
let[@inline never] same_box expected value=match expected with None->"unset"|Some object_->string_of_bool(object_==Obj.repr value)
module Date=struct
 include Real_date
 let observed_options run ~clock ~reference args=
  emit"date-options"[alias expected_arguments args];
  let result=match !date_override with Some result->result|None->run ~clock ~reference args in
  date_result_slot:=weak_object result;
  (match result with Ok pair->date_pair_slot:=weak_object pair;let format,time=pair in format_text:=Some(Obj.repr format);format_time:=Some(Obj.repr time)|Error _->());result
 let observed_strftime run format time=
  if !date_lifetime_probe then begin Gc.full_major();Gc.full_major();date_lifetime_observed:=Some(Weak.check !date_result_slot 0,Weak.check !date_pair_slot 0)end;
  emit"date-render"[same_box !format_text format;same_box !format_time time;format;Int64.to_string(Int64.bits_of_float time) ];run format time
 let options=observed_options Real_date.options
 let strftime=observed_strftime Real_date.strftime
 let commands=
  let days,(months,(calendar,(raw,(format,(parse,options)))))=Real_date_native.commands in
  days,(months,(calendar,(raw,(observed_strftime format,(parse,observed_options options)))))
end
let reset()=
 events:=[];remaining:=None;fault_kind:=0;mode:=0;simulated:=true;Queue.clear pending;last_promise:=None;
 expected_context:=None;expected_formatter:=None;expected_algorithm:=None;expected_arguments:=None;expected_parser_arguments:=None;
 parsed_options:=None;parsed_operands:=None;format_time:=None;format_text:=None;mutation:=0;algorithm_bytes:=None;
 parse_override:=None;seq_override:=None;date_override:=None;transforms_override:=None;date_lifetime_probe:=false;date_lifetime_observed:=None;date_result_slot:=Weak.create 1;date_pair_slot:=Weak.create 1
