(* Observe native combinators and registration without changing their terms. *)
exception Fault of int
exception Driver_failure of string
let hook=ref(fun(_ : string)->())
let last_info=ref([]:string list)
let events=ref[]
let enum_inputs:Obj.t list ref=ref[]
let event text=events:=text::!events;!hook text
module Arg=struct
 include Cmdliner.Arg
 let info ?doc names=last_info:=names;event("info:"^String.concat","names^":"^(match doc with None->"<none>"|Some text->text));Cmdliner.Arg.info ?doc names
 let enum values=enum_inputs:=Obj.repr values::!enum_inputs;event("enum:"^String.concat","(List.map fst values));Cmdliner.Arg.enum values
end
module Lx=struct module Boot_arguments=Boot_arguments module Boot_arguments_adapter=Boot_arguments_adapter end
module type Runtime=sig val register_arg:'a Cmdliner.Term.t->(unit->'a)end
let gap()=event"gap-before-allow"
module type Getters=sig
 val cmd:unit->string val envs:unit->string list val cwd:unit->string val rows:unit->int val cols:unit->int
 val keys:unit->string val console:unit->[ `Raw|`Screen|`Quiet]val nameserver:unit->string val broker:unit->string
 val trace:unit->bool val dumps:unit->string list val timeout:unit->int val stdin_null:unit->bool
 val workspace_backend:unit->string val workspace_token:unit->string val jj_init:unit->string val workspace_root:unit->string val allow:unit->string list
end
