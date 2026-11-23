(* Resource operations only. Source chooses callback/bind/map/finalize scope;
   the two evaluators keep synchronous map continuations synchronous. *)
open Lwt.Infix
module S=Kernel_program
type ('p,'t,'n,'b,'o,'c,'i,'k,'d,'h) effects={
 find:'p->string->string list->string->('n*string)option;mode:'n->int option;
 head:'n->int->string Lwt.t;input:'i->string Lwt.t;make_sink:(string->unit Lwt.t)->'k;
 new_process:'p option->'p;pid:'p->int;space:'p->int->unit;reset:'p->S.program_reset->unit;cwd:'p->string->unit;
 normalize:string->string->string;length:string->int;buffer:int->'b;pipe:int->int->int->int->'b;
 append:'b->string->unit;object_new:int->'b S.program_object->'o;install:'p->'o->unit;
 fd:'p->int->'o option;open_object:'o->unit;context:unit->'c;thread:'p->int->'c->'t;
 trace:unit->bool;log_spawn:'p->string list->'p->unit;exec:'t->string->string list->string list->int Lwt.t;
 exit:'p->int->unit;reaped:'p->unit;remove:int->unit;error_text:string->int->string;sink:'k->string->unit Lwt.t;
 threads:'p->'t list;spawn:'t->unit;contents:'b->string;size:'b->int;clear:'b->unit;writers:'b->int;readers:'b->int->unit;
 status:'p->int option;set_status:'p->int->unit;notify:unit->unit;wait:unit->unit Lwt.t;
 index:string->int option;slice:string->int->int->string;
 read_view:'o->('n,'b,'d)S.program_read_view;buffer_slice:'b->int->int->string;
 tty_readable:'d->bool;tty_read:'d->int->string;read_string:'n->string Lwt.t;
 position:'o->int;set_position:'o->int->unit;write:'t->'o->string->int Lwt.t;
 dummy:'p->'c->S.program_thread_spec->'t;
 make_io:'p->(string->(string*string)list->string list->'i option->'k->'k->int option Lwt.t)->
  (int->int->string Lwt.t)->(int->string->unit Lwt.t)->(string*string)list->'h;
 shell_run:'h->string list->int Lwt.t;log_builtin:'p->string->int->unit;async:(unit->unit Lwt.t)->unit;
}
let step:type p t n b o c i k d h a r.(p,t,n,b,o,c,i,k,d,h)effects->(a->r)->((p,t,n,b,o,c,i,k,d,h,a)S.program_action->r)->(p,t,n,b,o,c,i,k,d,h,a)S.program_action->r=
 fun e finish next->function
 |S.Program_done value->finish value
 |S.Program_find(p,cwd,env,path,k)->next(k(e.find p cwd env path))
 |S.Program_mode(node,k)->next(k(e.mode node))
 |S.Program_new(parent,k)->next(k(e.new_process parent))
 |S.Program_pid(p,k)->next(k(e.pid p))
 |S.Program_space_set(p,value,k)->e.space p value;next k
 |S.Program_reset(p,field,k)->e.reset p field;next k
 |S.Program_cwd(p,cwd,k)->e.cwd p cwd;next k
 |S.Program_normalize(cwd,path,k)->next(k(e.normalize cwd path))
 |S.Program_length(text,k)->next(k(e.length text))
 |S.Program_buffer(capacity,k)->next(k(e.buffer capacity))
 |S.Program_pipe(capacity,readers,writers,generation,k)->next(k(e.pipe capacity readers writers generation))
 |S.Program_append(buffer,text,k)->e.append buffer text;next k
 |S.Program_object_new(flags,kind,k)->next(k(e.object_new flags kind))
 |S.Program_install(p,o,k)->e.install p o;next k
 |S.Program_fd(p,number,k)->next(k(e.fd p number))
 |S.Program_open(o,k)->e.open_object o;next k
 |S.Program_context k->next(k(e.context()))
 |S.Program_thread(p,id,context,k)->next(k(e.thread p id context))
 |S.Program_trace k->next(k(e.trace()))
 |S.Program_log_spawn(p,argv,child,k)->e.log_spawn p argv child;next k
 |S.Program_exit(p,status,k)->e.exit p status;next k
 |S.Program_reaped(p,k)->e.reaped p;next k
 |S.Program_remove(id,k)->e.remove id;next k
 |S.Program_error_text(path,errno,k)->next(k(e.error_text path errno))
 |S.Program_threads(p,k)->next(k(e.threads p))
 |S.Program_spawn(t,k)->e.spawn t;next k
 |S.Program_contents(buffer,k)->next(k(e.contents buffer))
 |S.Program_size(buffer,k)->next(k(e.size buffer))
 |S.Program_clear(buffer,k)->e.clear buffer;next k
 |S.Program_writers(pipe,k)->next(k(e.writers pipe))
 |S.Program_readers_set(pipe,value,k)->e.readers pipe value;next k
 |S.Program_status(p,k)->next(k(e.status p))
 |S.Program_status_set(p,status,k)->e.set_status p status;next k
 |S.Program_notify k->e.notify();next k
 |S.Program_drain(pipe,sink,k)->next(S.drain_step pipe sink k)
 |S.Program_exited(p,k)->next(S.exited_step p k)
 |S.Program_index(text,k)->next(k(e.index text))
 |S.Program_slice(text,offset,length,k)->next(k(e.slice text offset length))
 |S.Program_env(entries,rev,k)->next(S.env_step entries rev k)
 |S.Program_read_view(o,k)->next(k(e.read_view o))
 |S.Program_buffer_slice(buffer,offset,length,k)->next(k(e.buffer_slice buffer offset length))
 |S.Program_tty_readable(tty,k)->next(k(e.tty_readable tty))
 |S.Program_tty_read(tty,maximum,k)->next(k(e.tty_read tty maximum))
 |S.Program_position(o,k)->next(k(e.position o))
 |S.Program_position_set(o,position,k)->e.set_position o position;next k
 |S.Program_read_loop(o,maximum,k)->next(S.read_loop_step o maximum k)
 |S.Program_write_loop(t,o,text,k)->next(S.write_loop_step t o text k)
 |S.Program_dummy(p,context,spec,k)->next(k(e.dummy p context spec))
 |S.Program_tl_failure->failwith "tl"
 |S.Program_log_builtin(p,name,status,k)->e.log_builtin p name status;next k
 |_->assert false
let rec synchronous:type p t n b o c i k d h a.(p,t,n,b,o,c,i,k,d,h)effects->(p,t,n,b,o,c,i,k,d,h,a)S.program_action->a=
 fun e action->step e Fun.id(synchronous e)action
let rec perform:type p t n b o c i k d h a.(p,t,n,b,o,c,i,k,d,h)effects->(p,t,n,b,o,c,i,k,d,h,a)S.program_action->a Lwt.t=
 fun e->function
 |S.Program_read_string(node,k)->e.read_string node >>=fun text->perform e(k text)
 |S.Program_write(t,o,text,k)->e.write t o text >>=fun count->perform e(k count)
 |S.Program_shell_run(io,argv,k)->e.shell_run io argv >>=fun status->perform e(k status)
 |S.Program_map_int(body,k)->perform e body >|=fun status->synchronous e(k status)
 |S.Program_async(body,k)->e.async(fun()->perform e(body()));perform e k
 |S.Program_io(p,spawn,read,write,env,k)->
  let io=e.make_io p(fun cwd env argv input out err->perform e(spawn cwd env argv input out err))
   (fun number maximum->perform e(read number maximum))(fun number text->perform e(write number text))env in perform e(k io)
 |S.Program_head(node,length,k)->e.head node length >>=fun text->perform e(k text)
 |S.Program_input(input,k)->e.input input >>=fun text->perform e(k text)
 |S.Program_make_sink(body,k)->perform e(k(e.make_sink(fun text->perform e(body text))))
 |S.Program_exec(t,path,argv,env,k)->e.exec t path argv env >>=fun result->perform e(k result)
 |S.Program_sink(sink,text,k)->e.sink sink text >>=fun()->perform e(k())
 |S.Program_wait k->e.wait() >>=fun()->perform e(k())
 |S.Program_catch(body,handler)->Lwt.catch(fun()->perform e(body()))(fun _->perform e(handler()))
 |S.Program_bind_text(body,k)->perform e body >>=fun text->perform e(k text)
 |S.Program_bind_input(body,k)->perform e body >>=fun input->perform e(k input)
 |S.Program_map_text(body,k)->perform e body >|=fun text->synchronous e(k text)
 |S.Program_map_unit(body,k)->perform e body >|=fun()->synchronous e(k())
 |S.Program_map_result(body,k)->perform e body >|=fun result->synchronous e(k result)
 |S.Program_finalize(body,finish)->Lwt.finalize(fun()->perform e(body()))(fun()->perform e(finish()))
 |S.Program_join(out,err,status,k)->Lwt.both(Lwt.both(perform e out)(perform e err))(perform e status) >|=fun(_,status)->synchronous e(k status)
 |action->step e Lwt.return(perform e)action
let run_program e cwd env argv empty_input=
 perform e(S.run_program cwd env argv empty_input) >|=fun((code,out),err)->code,out,err
let run_builtin e p context name argv env=
 (* Source setup is synchronous and starts its body with Program_async. *)
 ignore(perform e(S.run_builtin p context name argv env))
