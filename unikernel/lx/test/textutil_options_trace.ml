(* Observe configuration at the actual parser/usage boundary, then stop before
   invoking the separately checked command body. Arity values stay Cmd.arg. *)
module Raw=Cmd
exception Stop
type call={spec:(string list*Raw.arg)list;numeric:string option;stop_at_operand:bool;
 args:string list;parsed:((string*string option)list*string list,string)result}
let calls:call list ref=ref[]
let usages:(string*string*int)list ref=ref[]
let stop=ref false
module Cmd=struct
 include Cmd
 let getopt ?(stop_at_operand=false) ?numeric spec args=
  if !stop then raise Stop;
  let parsed=Raw.getopt ~stop_at_operand ?numeric spec args in
  calls:={spec;numeric;stop_at_operand;args;parsed}::!calls;
  Error "configuration probe"
 let usage ctx name message code=
  usages:=(name,message,code)::!usages;Raw.usage ctx name message code
end
let reset()=calls:=[];usages:=[];stop:=false
let view call=
 let canonical key=List.exists(fun(names,_)->match names with first::_->first==key|[]->false)call.spec in
 let parsed=match call.parsed with Error error->Error error|Ok(options,args)->
  Ok(List.map(fun(key,value)->key,value,canonical key)options,args)in
 let numeric_alias=Option.map(fun key->canonical key)call.numeric in
 call.spec,call.numeric,numeric_alias,call.stop_at_operand,call.args,parsed
