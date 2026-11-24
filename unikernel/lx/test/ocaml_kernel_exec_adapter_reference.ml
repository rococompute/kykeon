(* Native resource and Lwt primitives for executable replacement. Policy,
   including recursive dispatch and scoped catch boundaries, lives in Soma. *)
open Lwt.Infix
module E=Kernel_exec
type ('p,'n) search_effects={
 cwd:'p->string;
 lookup:cwd:string->string->'n option;
 normalize:cwd:string->string->string;
}
let rec find e=function
 |E.Find_done value->value
 |E.Find_cwd(p,next)->find e(next(e.cwd p))
 |E.Find_lookup(cwd,path,next)->find e(next(e.lookup ~cwd path))
 |E.Find_normalize(cwd,path,next)->find e(next(e.normalize ~cwd path))
 |E.Find_directories(path,directories)->find e(E.directories_step path directories)
let find_exec e p env path=find e(E.find_exec p env path)
type ('p,'t,'n,'i) effects={
 search:('p,'n)search_effects;
 sp_register:int;pc_register:int;pstate_register:int;tls_register:int;
 parent:'t->'p;
 builtin:'n->string option;
 threads:'p->'t list;
 same_thread:'t->'t->bool;
 alive:'t->bool->unit;
 set_threads:'p->'t list->unit;
 close:'p->unit;
 text:'p->E.exec_text->string->unit;
 texts:'p->E.exec_texts->string list->unit;
 word:'p->E.exec_word->int->unit;
 brk_read:'p->int;
 release:'p->unit;
 run_builtin:'p->string->string list->string list->unit;
 classify:exn->exn E.exec_error;
 head:'n->int->string Lwt.t;
 clear_maps:'p->unit;
 leave_fixed:'p->unit;
 drop_space:'p->unit;
 without_translation:(unit->int Lwt.t)->int Lwt.t;
 load:'p->'n->'i Lwt.t;
 image:'i->E.image_view;
 add_map:'p->int->int->unit;
 file_maps:'p->(int*int)list->unit;
 stack:'i->string list->string list->string->int*(int*int);
 allocate:int->int option;
 bad:string->exn;
 poke:int->string->unit;
 sync:unit->unit;
 register:'t->int->int->unit;
 warn:string->string->unit;
}
let rec perform e=function
 |E.Exec_done value->Lwt.return value
 |E.Exec_parent(t,next)->perform e(next(e.parent t))
 |E.Exec_find(p,env,path,next)->perform e(next(find_exec e.search p env path))
 |E.Exec_builtin(node,next)->perform e(next(e.builtin node))
 |E.Exec_threads(p,next)->perform e(next(e.threads p))
 |E.Exec_end_threads(keep,threads,next)->perform e(E.end_threads_step keep threads next)
 |E.Exec_same_thread(first,second,next)->perform e(next(e.same_thread first second))
 |E.Exec_alive(t,value,next)->e.alive t value;perform e next
 |E.Exec_set_threads(p,threads,next)->e.set_threads p threads;perform e next
 |E.Exec_close(p,next)->e.close p;perform e next
 |E.Exec_text(p,field,value,next)->e.text p field value;perform e next
 |E.Exec_texts(p,field,value,next)->e.texts p field value;perform e next
 |E.Exec_word(p,field,value,next)->e.word p field value;perform e next
 |E.Exec_brk_read(p,next)->perform e(next(e.brk_read p))
 |E.Exec_release(p,next)->e.release p;perform e next
 |E.Exec_run_builtin(p,name,argv,env,next)->e.run_builtin p name argv env;perform e next
 |E.Exec_catch(body,handler)->Lwt.catch(fun()->perform e(body()))(fun error->perform e(handler(e.classify error)))
 |E.Exec_head(node,length,next)->e.head node length >>=fun head->perform e(next head)
 |E.Exec_recur(t,path,argv,env)->perform e(E.begin_exec e.sp_register e.pc_register e.pstate_register e.tls_register t path argv env)
 |E.Exec_tl_failure->failwith "tl"
 |E.Exec_clear_maps(p,next)->e.clear_maps p;perform e next
 |E.Exec_leave_fixed(p,next)->e.leave_fixed p;perform e next
 |E.Exec_drop_space(p,next)->e.drop_space p;perform e next
 |E.Exec_without_translation body->e.without_translation(fun()->perform e body)
 |E.Exec_load(p,node,next)->e.load p node >>=fun image->perform e(next image)
 |E.Exec_image(image,next)->perform e(next(e.image image))
 |E.Exec_map_list(p,maps,next)->perform e(E.maps_step p maps next)
 |E.Exec_add_map(p,address,length,next)->e.add_map p address length;perform e next
 |E.Exec_file_maps(p,maps,next)->e.file_maps p maps;perform e next
 |E.Exec_stack(image,argv,env,full,next)->let sp,(sb,sl)=e.stack image argv env full in perform e(next sp sb sl)
 |E.Exec_allocate(length,next)->perform e(next(e.allocate length))
 |E.Exec_bad message->raise(e.bad message)
 |E.Exec_poke(address,data,next)->e.poke address data;perform e next
 |E.Exec_sync next->e.sync();perform e next
 |E.Exec_register(t,index,value,next)->e.register t index value;perform e next
 |E.Exec_warn(full,message,next)->e.warn full message;perform e next
 |E.Exec_fail error->Lwt.fail error
let execute e t path argv env=perform e(E.begin_exec e.sp_register e.pc_register e.pstate_register e.tls_register t path argv env)
