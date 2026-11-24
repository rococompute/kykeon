(* Test-only ABI names for the generated Soma filesystem executor. *)
module F=Kernel_filesystem
type ('p,'t,'n,'o,'d,'h,'f) effects=('p,'t,'n,'o,'d,'h,'f)F.NativeBindings.effects={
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
let result=F.native_result
let perform=F.native_perform
let syscall=F.native_syscall
