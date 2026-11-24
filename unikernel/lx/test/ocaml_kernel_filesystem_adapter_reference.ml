(* Resource interpreter. Resolve/parent catch only the native call, leaving
   continuation failures outside the original pattern-exception boundaries. *)
module F=Kernel_filesystem
type ('p,'t,'n,'o,'d,'h,'f) effects={
 text:'p->F.process_text->string;
 texts:'p->F.process_texts->string list;
 word:'p->F.process_word->int;
 ranges:'p->bool->(int*int)list;
 threads:'p->'t list;
 sp:'t->int;
 fd:'p->int->'o option;
 view:'o->'n F.object_view;
 node:'n->'d F.node_kind;
 node_time:'n->'f;
 node_ino:'n->int;
 node_mode:'n->int;
 node_size:'n->int;
 node_type:'n->int;
 normalize:cwd:string->string->string;
 resolve:bool->string->string->(('n*string),int)result;
 parent:string->string->(('n*string),int)result;
 file:int option->string->'n;
 make:int->string->('n,'h)F.object_request->'o;
 console:unit->'h option;
 add:'n->string->'n->unit;
 arg:int->int;path_arg:int->string;
 lookup:bool->string->string->'n option;
 directory:int->'n;symlink:string->int->'n;
 entries:'n->'d;find:'d->string->'n option;table_length:'d->int;remove:'d->string->unit;
 now:unit->'f;mtime:'n->'f->unit;set_cwd:'p->string->unit;
 install:'p->'o->bool->int;
 poke:int->string->unit;zero:int->int->unit;write64:int->int->unit;
 write_stat:bool->int->'f F.stat_value->unit;
 truncate:'n->int->unit Lwt.t;
}
let result=function Ok value->F.Fs_ok value|Error error->F.Fs_error error
let rec perform:type p t n o d h f a.(p,t,n,o,d,h,f)effects->(p,t,n,o,d,h,f,a)F.filesystem_action->a=fun e->function
 |F.Fs_done value->value
 |F.Fs_text(p,field,next)->perform e(next(e.text p field))
 |F.Fs_texts(p,field,next)->perform e(next(e.texts p field))
 |F.Fs_word(p,field,next)->perform e(next(e.word p field))
 |F.Fs_ranges(p,files,next)->perform e(next(e.ranges p files))
 |F.Fs_threads(p,next)->perform e(next(e.threads p))
 |F.Fs_sp(t,next)->perform e(next(e.sp t))
 |F.Fs_fd(p,number,next)->perform e(next(e.fd p number))
 |F.Fs_object(o,next)->perform e(next(e.view o))
 |F.Fs_node(n,next)->perform e(next(e.node n))
 |F.Fs_node_time(n,next)->perform e(next(e.node_time n))
 |F.Fs_node_ino(n,next)->perform e(next(e.node_ino n))
 |F.Fs_node_mode(n,next)->perform e(next(e.node_mode n))
 |F.Fs_node_size(n,next)->perform e(next(e.node_size n))
 |F.Fs_node_type(n,next)->perform e(next(e.node_type n))
 |F.Fs_normalize(cwd,path,next)->perform e(next(e.normalize ~cwd path))
 |F.Fs_resolve(follow,cwd,path,next)->perform e(next(result(e.resolve follow cwd path)))
 |F.Fs_parent(cwd,path,next)->perform e(next(result(e.parent cwd path)))
 |F.Fs_file(mode,contents,next)->perform e(next(e.file mode contents))
 |F.Fs_make(flags,path,kind,next)->perform e(next(e.make flags path kind))
 |F.Fs_console next->perform e(next(e.console()))
 |F.Fs_add(dir,name,node,next)->e.add dir name node;perform e next
 |F.Fs_map_lines(native,p,ranges,lines,next)->perform e(F.lines_step native p ranges lines next)
 |F.Fs_stack_scan(low,high,threads,next)->perform e(F.stack_step low high threads next)
 |F.Fs_arg(i,next)->perform e(next(e.arg i))
 |F.Fs_path(i,next)->perform e(next(e.path_arg i))
 |F.Fs_lookup(follow,cwd,path,next)->perform e(next(e.lookup follow cwd path))
 |F.Fs_directory(mode,next)->perform e(next(e.directory mode))
 |F.Fs_symlink(target,mode,next)->perform e(next(e.symlink target mode))
 |F.Fs_entries(node,next)->perform e(next(e.entries node))
 |F.Fs_find(table,name,next)->perform e(next(e.find table name))
 |F.Fs_table_length(table,next)->perform e(next(e.table_length table))
 |F.Fs_remove(table,name,next)->e.remove table name;perform e next
 |F.Fs_now next->perform e(next(e.now()))
 |F.Fs_mtime(node,time,next)->e.mtime node time;perform e next
 |F.Fs_set_cwd(p,cwd,next)->e.set_cwd p cwd;perform e next
 |F.Fs_install(p,o,cloexec,next)->perform e(next(e.install p o cloexec))
 |F.Fs_poke(address,text,next)->e.poke address text;perform e next
 |F.Fs_zero(address,size,next)->e.zero address size;perform e next
 |F.Fs_write64(address,value,next)->e.write64 address value;perform e next
 |F.Fs_write_stat(legacy,address,value,next)->e.write_stat legacy address value;perform e next
(* A non-truncating open still requests the map boundary: installation
   faults must reject its promise, just as they do after a real truncate. *)
let syscall e action=match perform e action with
 |F.Fs_return value->Lwt.return value
 |F.Fs_after_unit(node,size,next)->
  let waiting=match node with None->Lwt.return_unit|Some node->e.truncate node size in
  Lwt.map(fun()->perform e next)waiting
