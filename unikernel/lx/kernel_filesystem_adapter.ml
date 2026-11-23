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
