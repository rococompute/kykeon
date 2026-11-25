module Raw_state=Shell_state
module Raw_words=Shell_words
module Raw_vfs=Vfs
module Raw_cmd=Cmd
exception Fault of string
let context:int Lwt.key=Lwt.new_key()
let events:(string*string list*int option)list ref=ref[]
let serial=ref 0
let fault=ref None
let hook:(string->unit)ref=ref(fun _->())
let record name arguments=
 events:=(name,List.map(fun text->Bytes.to_string(Bytes.of_string text))arguments,Lwt.get context)::!events;
 !hook name;let index= !serial in incr serial;if !fault=Some index then raise(Fault name)
let read_hook:((Raw_vfs.node->string Lwt.t)->Raw_vfs.node->string Lwt.t)ref=ref(fun native node->native node)
let env values=List.map(fun(k,v)->k^"="^v)values
let reset ?at()=events:=[];serial:=0;fault:=at;hook:=(fun _->());read_hook:=(fun native node->native node)
module State=struct include Raw_state
 let set_var state key value=record "set variable"[key;value];let result=Raw_state.set_var state key value in record "set variable done"[];result
 let assign_builtin state name arguments=record "assign builtin"(name::arguments);let result=Raw_state.assign_builtin state name arguments in record "assign builtin done"[];result
 let set_arguments state arguments=record "set arguments"arguments;let result=Raw_state.set_arguments state arguments in record "set arguments done"[];result
 let with_env state values=record "put environment"(env values);let result=Raw_state.with_env state values in record "put environment done"[];result
 let with_cwd state value=record "put cwd"[value];let result=Raw_state.with_cwd state value in record "put cwd done"[];result
 let with_pos state values=record "put positions"values;let result=Raw_state.with_pos state values in record "put positions done"[];result
end
module Words=struct include Raw_words
 let is_assign text=record "is assignment"[text];Raw_words.is_assign text
 let assign_parts text=record "assignment parts"[text];Raw_words.assign_parts text
 let shell_quote text=record "quote"[text];Raw_words.shell_quote text
end
module Vfs=struct include Raw_vfs
 let read_string node= !read_hook Raw_vfs.read_string node
 let lookup ?(follow=true) ~cwd path=record "lookup"[string_of_bool follow;cwd;path];Raw_vfs.lookup ~follow ~cwd path
 let resolve ?(follow=true) ?depth ~cwd path=record "resolve"[string_of_bool follow;cwd;path];Raw_vfs.resolve ~follow ?depth ~cwd path
end

module Cmd=struct include Raw_cmd
 let unlines values=record "unlines"values;Raw_cmd.unlines values
end

module String=struct include Stdlib.String
 let get text index=record "string byte"[string_of_int index];Stdlib.String.get text index
end
