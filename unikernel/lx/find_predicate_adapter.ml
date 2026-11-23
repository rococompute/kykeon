(* Native primary-predicate effects; all predicate policy is extracted. *)
module P=Find_predicate
type controls={follow:bool ref;maxdepth:int option ref;mindepth:int ref;depth_first:bool ref;regex_bre:bool ref}
let arguments : P.argument_intrinsics={
 P.argument_int=int_of_string_opt;argument_first=(fun s->s.[0]);argument_last=(fun s->s.[String.length s-1]);
 argument_drop=Cmd.drop;argument_init=(fun s->String.sub s 0(String.length s-1));argument_length=String.length;argument_get=String.get;argument_code=Char.code
}
let compilation arg lookup controls : (Vfs.node,Re.t,Re.re,float)P.compile_intrinsics={
 P.compile_argument=arg;compile_lookup=lookup;compile_reference_time=(fun n->n.Vfs.mtime);
 compile_bre=(fun()-> !(controls.regex_bre));
 compile_pattern=(fun icase bre pattern->match Regex.to_re ~icase (if bre then Regex.Bre else Regex.Ere)pattern with
  |Ok(raw,_)->P.Inl raw|Error message->P.Inr message);
 compile_regex=(fun raw->Re.compile(Re.longest(Re.seq[Re.bos;raw;Re.eos])));
 compile_split=String.split_on_char;compile_arguments=arguments
}
let update controls=function
 |P.Set_regex value->controls.regex_bre:=value|P.Set_follow->controls.follow:=true
 |P.Set_depth->controls.depth_first:=true|P.Set_maxdepth value->controls.maxdepth:=Some value|P.Set_mindepth value->controls.mindepth:=value
let compile_with native update token=
 let rec loop=function
 |P.Compiled test->Ok(Some test)|P.Unhandled->Ok None|P.Compile_error message->Error message
 |P.Mutate(change,next)->update change;loop next
 |P.Consume_argument(name,next)->ignore(native.P.compile_argument name);loop next
 |P.Compile_permission state->loop(P.permission_compilation(P.permission_step native.P.compile_arguments state))
 in loop(P.compile native token)
let kind_view(node:Vfs.node)=match node.kind with
 |Dir _->P.Directory|File _->P.Ordinary|Builtin _->P.Builtin|Chr _->P.Character|Symlink target->P.Link target
let evaluation ~now controls : (Find_format_adapter.entry,Vfs.node,Re.re,float)P.predicate_intrinsics={
 P.predicate_display=(fun e->e.Find_format_adapter.display);predicate_basename=Filename.basename;
 predicate_glob=(fun icase pattern text->Glob.matches ~icase pattern text);predicate_regex=Re.execp;
 predicate_kind=(fun e link->kind_view(if link then e.Find_format_adapter.lnode else e.node));
 predicate_follow=(fun()-> !(controls.follow));predicate_size=(fun e->Vfs.size e.Find_format_adapter.node);
 predicate_empty_directory=(fun e->match e.Find_format_adapter.node.kind with Dir h->Hashtbl.length h=0|_->false);
 predicate_mtime=(fun e->e.Find_format_adapter.node.mtime);predicate_newer=(fun (left:float) (right:float)->left>right);
 (* Keep this exact native scalar expression, including NaN/overflow conversion. *)
 predicate_age=(fun e days->let scale=if days then 86400. else 60. in int_of_float(floor((now-.e.Find_format_adapter.node.mtime)/.scale)));
 predicate_mode=(fun e->e.Find_format_adapter.node.mode);predicate_links=(fun e->e.Find_format_adapter.node.nlink);
 predicate_ino=(fun e->e.Find_format_adapter.node.ino);predicate_same=(fun e reference->e.Find_format_adapter.node==reference)
}
let build ~now ~arg ~lookup controls token=
 match compile_with(compilation arg lookup controls)(update controls)token with
 |Error message->Error message|Ok None->Ok None
 |Ok(Some test)->let native=evaluation ~now controls in Ok(Some(fun entry->Lwt.return(P.evaluate native test entry)))
