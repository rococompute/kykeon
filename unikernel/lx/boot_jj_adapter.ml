(* Preserve the original init bind and commit-or-return map boundaries. *)
open Lwt.Infix
module P=Boot_jj
type ('n,'e)operations={setting:unit->string;lookup:string->'n option;clock:unit->int;
 run:string->'e->string list->(int*string*string)Lwt.t;
 missing:string->unit;failed:string->int->string->unit;ready:string->int->unit}
let source_reply(status,output,error)={P.status;output;error}
let native_reply result=result.P.status,result.P.output,result.P.error
let command ops=function
 |P.Return_reply result->Lwt.return(native_reply result)
 |P.Execute(dir,env,argv)->ops.run dir env argv
let mapped ops=function
 |P.Failed(dir,status,error)->ops.failed dir status error
 |P.Ready(dir,start)->ops.ready dir start
let rec interpret ops=function
 |P.Return_unit->Lwt.return_unit
 |P.Setting next->interpret ops(next(ops.setting()))
 |P.Lookup(path,next)->interpret ops(next(ops.lookup path))
 |P.Missing dir->ops.missing dir;Lwt.return_unit
 |P.Clock next->interpret ops(next(ops.clock()))
 |P.Initial(dir,env,argv,next,map)->ops.run dir env argv >>=fun result->
  command ops(next(source_reply result)) >|=fun result->mapped ops(map(source_reply result))
let run ops env=interpret ops(P.start env)
