(* Frozen exec_simple from 744b68e, with individual runtime primitives hooked. *)
open Lwt.Infix
module A=Shell_simple_adapter
module Syntax=Shell.Syntax
let is_assign=Shell.is_assign
let assign_parts=Shell.assign_parts
let display=Shell.display
let shell_quote=Shell.shell_quote
let run effects items context =
 let words = List.filter_map (function Syntax.W w -> Some w | _ -> None) (let rec strip = function Syntax.Redir _ :: Syntax.W _ :: r -> strip r | Syntax.Heredoc _ :: Syntax.W "\001H\002" :: r -> strip r | x :: r -> x :: strip r | [] -> [] in strip items) in
 let rec split_assigns acc = function
 | w :: r when is_assign w -> split_assigns (w :: acc) r
 | r -> (List.rev acc, r)
 in
 let assigns, cmd = split_assigns [] words in
 effects.A.reset();
 let trace argv=if effects.A.xtrace()then effects.A.trace_output("+ "^String.concat" "(List.map shell_quote argv)^"\n")else Lwt.return_unit in
 match cmd with
 |w::rest when display w="[["->
  let rest=match List.rev rest with "]]"::r->List.rev r|_->rest in
  Lwt_list.map_s effects.A.expand_test rest >>=fun args->
  effects.A.redirect~persist:false~delimiter:None items context(fun context->
   trace("[["::List.map fst args@["]]"])>>=fun()->
   match effects.A.test args with
   |Ok b->Lwt.return(if b then 0 else 1)
   |Error m->effects.A.report context("sh: [[: "^m^"\n")>|=fun()->2)
 |_->
 Lwt_list.map_s effects.A.expand cmd >|=List.concat >>=fun argv->
 Lwt_list.map_s(fun w->match assign_parts w with
  |Some(k,append,value)->let value=if String.length value>0 && false then value else value in
   effects.A.expand_assignment value>|=fun v->(k,append,String.concat" "v)
  |None->Lwt.return("_",false,""))assigns >>=fun assignments->
 let assign(k,append,v)=effects.A.set k(if append then Option.value(effects.A.variable k)~default:""^v else v)in
 let line_delim=match argv with
 |"read"::args->let rec delimiter=function "-d"::d::_->if d=""then '\000'else d.[0]|_::rest->delimiter rest|[]->'\n'in Some(delimiter args)
 |_->None in
 if argv=[]then begin
  List.iter assign assignments;
  trace(List.map(fun(k,a,v)->k^(if a then "+="else"=")^v)assignments)>>=fun()->
  effects.A.redirect~persist:false~delimiter:None items context(fun _->Lwt.return(effects.A.substitution_status()))
 end else begin
  let saved=List.map(fun(k,_,_)->(k,List.assoc_opt k(effects.A.environment())))assignments in
  List.iter assign assignments;
  trace argv>>=fun()->
  let restore()=List.iter(fun(k,old)->match old with Some v->effects.A.set k v|None->effects.A.unset k)saved;Lwt.return_unit in
  Lwt.finalize(fun()->
   effects.A.redirect~persist:(argv=["exec"])~delimiter:line_delim items context(fun context->
    match argv with
    |[]->Lwt.return(effects.A.status())
    |("export"|"readonly")::r when saved<>[]->effects.A.assign_builtin(List.hd argv)r;Lwt.return 0
    |"exec"::[]->Lwt.return 0
    |"exec"::r->
     let rec opts argv0=function
     |"-a"::n::r->opts(Some n)r
     |("-c"|"-l"|"-cl"|"-lc")::r->opts argv0 r
     |"--"::r->argv0,r
     |r->argv0,r in
     let argv=match opts None r with
     |Some n,_::args when List.mem n effects.A.builtins || List.mem n["ugrep";"bfs"]->n::args
     |_,argv->argv in
     if argv=[]then Lwt.return 0 else effects.A.command argv context>>=fun rc->Lwt.fail(effects.A.exit rc)
    |name::args when List.mem_assoc name(effects.A.functions())->
     let saved_pos=effects.A.positions()in
     effects.A.put_positions args;
     effects.A.put_locals([]::effects.A.locals());
     Lwt.finalize
      (fun()->Lwt.catch(fun()->effects.A.run_function(List.assoc name(effects.A.functions()))context)
       (fun e->match effects.A.return_status e with Some rc->Lwt.return rc|None->Lwt.fail e))
      (fun()->effects.A.put_positions saved_pos;
       (match effects.A.locals()with frame::rest->List.iter(fun(k,old)->match old with Some v->effects.A.set k v|None->effects.A.unset k)frame;effects.A.put_locals rest|[]->());Lwt.return_unit)
    |argv->effects.A.command argv context))restore
 end
