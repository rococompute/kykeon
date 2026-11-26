module State=struct
 let events=ref []
 let fault=ref None
 let failure=Failure "coordinator original fault"
 let key:int Lwt.key=Lwt.new_key()
 let observed=ref None
 let (pending,wake) : unit Lwt.t * unit Lwt.u =Lwt.task()
 let note event=events:=event:: !events;observed:=Lwt.get key;if !fault=Some event then raise failure
end
module Mirage_block=struct type info=unit module type S=sig type t type error end end
module Tcpip=struct module Stack=struct module type V4V6=sig type t end end end
module Lx=struct
 module Net=struct type t=bytes end
 module Blk=struct type t=bytes end
 module Workspace=struct type t=bytes end
 module Tty=struct type t=bytes end
 module Boot_arguments=struct
  type ('s,'l,'i,'b,'c,'v,'e)registration={stage:int ref}
  type ('s,'l,'i,'b,'c)public_getters={getter_cmd:'s;getter_envs:'l;getter_cwd:'s;getter_rows:'i;getter_cols:'i;getter_keys:'s;getter_console:'c;getter_nameserver:'s;getter_broker:'s;getter_trace:'b;getter_dumps:'l;getter_timeout:'i;getter_stdin_null:'b;getter_workspace_backend:'s;getter_workspace_token:'s;getter_jj_init:'s;getter_workspace_root:'s}
  let register runner name value=State.note("register:"^name);incr runner.stage;fun()->State.note("get:"^name);value
  let register_public runner : (unit->string,unit->string list,unit->int,unit->bool,unit->[ `Raw|`Screen|`Quiet ])public_getters =
   let getter_cmd=register runner "cmd" "cmd"in
   let getter_envs=register runner "envs"["ENV=1"]in
   let getter_cwd=register runner "cwd" "/"in
   let getter_rows=register runner "rows" 24 in
   let getter_cols=register runner "cols" 80 in
   let getter_keys=register runner "keys" "keys"in
   let getter_console=register runner "console" `Raw in
   let getter_nameserver=register runner "nameserver" "1.2.3.4"in
   let getter_broker=register runner "broker" "broker"in
   let getter_trace=register runner "trace" true in
   let getter_dumps=register runner "dumps"[]in
   let getter_timeout=register runner "timeout" 0 in
   let getter_stdin_null=register runner "stdin_null" false in
   let getter_workspace_backend=register runner "backend" "backend"in
   let getter_workspace_token=register runner "token" "token"in
   let getter_jj_init=register runner "jj" "/work"in
   let getter_workspace_root=register runner "root" "/work"in
   {getter_cmd;getter_envs;getter_cwd;getter_rows;getter_cols;getter_keys;getter_console;getter_nameserver;getter_broker;getter_trace;getter_dumps;getter_timeout;getter_stdin_null;getter_workspace_backend;getter_workspace_token;getter_jj_init;getter_workspace_root}
  let register_strings runner=register runner "allow"["127.0.0.1"]
 end
 module Boot_policy=struct
  type 'b strings=unit
  let native_strings=()
  let words_with() (text:string)=State.note"words";[text]
  let default_env=["DEFAULT=1"]
  let merge_env() defaults env=State.note"merge";defaults@env
  let key_name (value:string)=value
  let unescape_with() (value:string)=value
 end
 module Boot_setup=struct
  type ('n,'a,'i,'d,'w,'u,'e)operations={finish:(int->int->'w option->unit Lwt.t)->unit Lwt.t}
  let run ops complete=ops.finish complete
 end
 module Boot_outer_flow=struct
  let start setup getenv merge jj run=State.note"flow";
   setup(fun pid ctx workspace->let env=merge(getenv())in Lwt.bind(jj env)(fun()->run pid ctx env workspace))
 end
end
module Boot_outer_arguments=struct
 let create() : (unit->string,unit->string list,unit->int,unit->bool,unit->[ `Raw|`Screen|`Quiet ],[ `Raw|`Screen|`Quiet ],(string*[ `Raw|`Screen|`Quiet ])list)Lx.Boot_arguments.registration = State.note"create";{Lx.Boot_arguments.stage=ref 0}
end
module Boot_outer_logging=struct
 let unknown _=State.note"unknown"
 let missing _=State.note"missing"
 let failed _ _ _=State.note"failed"
 let ready _ _=State.note"ready"
 let summary _ _ _=State.note"summary"
 let exec _=State.note"exec"
 let exited _ _=State.note"exit"
 let timeout _=State.note"timeout"
 let checkpoint _=State.note"checkpoint"
 let dump _ _=State.note"dump"
 let absent _=State.note"absent"
end
module Boot_outer_services=struct
 let lay_down_system broker nameserver()=State.note"system";assert(broker()="broker"&&nameserver()="1.2.3.4")
 let show_screen (_:bytes) (_:string)=State.note"screen"
 let drive unknown (_:bytes) (_:string)=State.note"drive";unknown"key";Lwt.return()
 let egress_policy (entries:string list) (_:string) (_:int)=State.note"egress";entries<>[]
 let initialize_jj worktree missing failed ready env=State.note"jj";ignore(worktree());missing"x";failed"x"1"e";ready"x"0;ignore env;Lwt.return()
end
module Boot_outer_net=struct
 module Make(S:Tcpip.Stack.V4V6)=struct
  exception Token
  let ()=State.note"instantiate-network"
  let make (_:S.t)=State.note"network";Bytes.empty
 end
end
module Boot_outer_setup=struct
 module Make(B:Mirage_block.S)=struct
  let ()=State.note"instantiate-setup"
  let operations (_:B.t)network allow egress trace system backend root token=
   State.note"operations";
   {Lx.Boot_setup.finish=(fun complete->State.note"setup";ignore(network());let allowed=allow()in ignore(egress allowed "127.0.0.1" 80);ignore(trace());system();ignore(backend());ignore(root());ignore(token());complete 1 2 None)}
 end
end
module Boot_outer_execution=struct
 let start config words drive screen summary exec exited timeout checkpoint dump missing pid ctx env workspace=
  State.note"execution";ignore(config.Lx.Boot_arguments.getter_cmd());ignore(words"cmd");
  ignore(drive Bytes.empty "keys");screen Bytes.empty "screen";summary pid ctx 3;exec env;exited 0 1.;timeout 1.;checkpoint State.failure;dump"a""b";missing"m";
  ignore workspace;State.pending
end
module Device=struct type t=bytes type error=unit let value=Bytes.make 8192 'd' end
module Stack=struct type t=bytes let value=Bytes.make 8192 's' end
