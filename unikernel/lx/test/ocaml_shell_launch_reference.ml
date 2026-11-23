(* Frozen Builtin_sh at 14ddbc4, with individual runtime effects hooked. *)
open Lwt.Infix
module A=Shell_launch_adapter
module P=Shell_launch
let run effects name args context=
 let fail ?(rc=1)message=effects.A.report context message>|=fun()->rc in
 let c=ref false and flags=ref[]and noexec=ref false in
 let rec opts=function
 |(("-o"|"+o")as f)::nm::r->flags:=(nm,f.[0]='-')::!flags;opts r
 |("-O"|"+O")::_::r->opts r
 |"--"::r->r
 |a::r when String.length a>2 && String.sub a 0 2="--"->opts r
 |a::r when String.length a>1 &&(a.[0]='-'||a.[0]='+')&&a.[1]<>'-'->
  String.iteri(fun i ch->if i>0 then match ch with
   |'c'when a.[0]='-'->c:=true
   |'e'->flags:=("errexit",a.[0]='-')::!flags
   |'u'->flags:=("nounset",a.[0]='-')::!flags
   |'x'->flags:=("xtrace",a.[0]='-')::!flags
   |'n'when a.[0]='-'->noexec:=true|_->())a;opts r
 |r->r in
 let rest=opts args in
 let run_body src ~arg0 ~args context=
  if !noexec then Lwt.return 0 else effects.A.subshell(fun()->
   effects.A.arg0 arg0;effects.A.positions args;
   effects.A.clear_functions();effects.A.clear_locals();effects.A.condition 0;effects.A.put_trap None;
   effects.A.flag P.Flag_errexit false;effects.A.flag P.Flag_nounset false;effects.A.flag P.Flag_xtrace false;effects.A.flag P.Flag_pipefail false;
   List.iter(fun(nm,on)->match nm with"errexit"->effects.A.flag P.Flag_errexit on|"nounset"->effects.A.flag P.Flag_nounset on|"xtrace"->effects.A.flag P.Flag_xtrace on|"pipefail"->effects.A.flag P.Flag_pipefail on|_->())(List.rev !flags);
   effects.A.script_exit(fun()->effects.A.run_script src context)>>=fun rc->
   match effects.A.get_trap()with
   |Some t->effects.A.put_trap None;effects.A.status rc;
    effects.A.script_exit(fun()->effects.A.run_script t(effects.A.empty_input context))>|=fun _->rc
   |None->Lwt.return rc)
 in
 match !c,rest with
 |true,cmd::more when String.length cmd>=String.length effects.A.wrapper &&String.sub cmd 0(String.length effects.A.wrapper)=effects.A.wrapper->
  ignore more;
  let b=effects.A.buffer()in
  let rec slurp()=effects.A.read_descriptor 5 65536>>=fun s->match effects.A.index s '\000'with
   |Some i->effects.A.append b(effects.A.slice s 0 i);Lwt.return_unit
   |None->if s=""then Lwt.return_unit else(effects.A.append b s;slurp())in
  slurp()>>=fun()->
  effects.A.put_environment(("GROK_AGENT","1")::List.remove_assoc"GROK_AGENT"(effects.A.environment()));
  effects.A.run_script(effects.A.contents b)(effects.A.merged_output context)
 |true,cmd::more->run_body cmd~arg0:(match more with a::_->a|[]->name)~args:(match more with _::r->r|[]->[])context
 |true,[]->fail~rc:2(name^": -c: option requires an argument\n")
 |false,[]->effects.A.stdin context>>=fun src->run_body src~arg0:name~args:[](effects.A.empty_input context)
 |false,script::more->effects.A.read script>>=function
  |Ok src->run_body src~arg0:script~args:more context
  |Error error->fail~rc:127(name^": "^script^": "^error^"\n")
