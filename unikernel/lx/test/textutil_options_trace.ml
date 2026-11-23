(* Observe configuration at the actual parser/usage boundary, then stop before
   invoking the separately checked command body. Arity values stay Cmd.arg. *)
module Raw=Cmd
exception Stop
exception Configuration_changed of string
type call={spec:(string list*Raw.arg)list;numeric:string option;stop_at_operand:bool;
 args:string list;parsed:((string*string option)list*string list,string)result}
let calls:call list ref=ref[]
let usages:(string*string*int)list ref=ref[]
let stop=ref false
let stopped_sample:((string list*Raw.arg)list*string option)option ref=ref None
let stopped_calls=ref 0
let expected_stopped:((string list*Raw.arg)list*string option)option ref=ref None
let observe_stopped spec numeric=
 incr stopped_calls;
 (match !expected_stopped with
 |None->()
 |Some(expected_spec,expected_numeric)->
  if spec!=expected_spec then raise(Configuration_changed"parser spec differs from expected canonical first-call object");
  if numeric!=expected_numeric then raise(Configuration_changed"numeric option differs from expected canonical first-call object"));
 match !stopped_sample with
 |None->stopped_sample:=Some(spec,numeric)
 |Some(first_spec,first_numeric)->
  if spec!=first_spec then raise(Configuration_changed"parser spec was reconstructed between calls");
  if numeric!=first_numeric then raise(Configuration_changed"numeric option was reconstructed between calls")
module Cmd=struct
 include Cmd
 let getopt ?(stop_at_operand=false) ?numeric spec args=
  if !stop then(observe_stopped spec numeric;raise Stop);
  let parsed=Raw.getopt ~stop_at_operand ?numeric spec args in
  calls:={spec;numeric;stop_at_operand;args;parsed}::!calls;
  Error "configuration probe"
 let usage ctx name message code=
  usages:=(name,message,code)::!usages;Raw.usage ctx name message code
end
let reset()=calls:=[];usages:=[];stop:=false;stopped_sample:=None;stopped_calls:=0;expected_stopped:=None
let view call=
 let canonical key=List.exists(fun(names,_)->match names with first::_->first==key|[]->false)call.spec in
 let parsed=match call.parsed with Error error->Error error|Ok(options,args)->
  Ok(List.map(fun(key,value)->key,value,canonical key)options,args)in
 let numeric_alias=Option.map(fun key->canonical key)call.numeric in
 call.spec,call.numeric,numeric_alias,call.stop_at_operand,call.args,parsed
