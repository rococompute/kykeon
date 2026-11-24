(* Canonical process states stay opaque to extraction; native record/table/ref
   operations are applied exactly where the Source action requests them. *)
module P=Kernel_creation
type ('p,'t,'s,'f,'h,'c)effects={
 counter:unit->int;next_identifier:int->int;set_counter:int->unit;
 signal_table:int->'h;descriptor_table:int->'f;snapshot:'p->'s;
 initial:int->'s option->'f->'h->'s;process_record:'s->'p;register:int->'p->unit;
 thread_record:P.thread_defaults->int->'p->'c->'t;threads:'p->'t list;publish:'p->'t list->unit}
let rec execute:type p t s f h c r.(p,t,s,f,h,c)effects->(p,t,s,f,h,c,r)P.action->r=fun effects->function
 |P.Done value->value
 |P.Counter next->let value=effects.counter()in execute effects(next value)
 |P.Next_identifier(value,next)->let value=effects.next_identifier value in execute effects(next value)
 |P.Set_counter(value,next)->effects.set_counter value;execute effects next
 |P.Signal_table(capacity,next)->let table=effects.signal_table capacity in execute effects(next table)
 |P.Descriptor_table(capacity,next)->let table=effects.descriptor_table capacity in execute effects(next table)
 |P.Snapshot(parent,next)->let state=effects.snapshot parent in execute effects(next state)
 |P.Initial(identifier,parent,descriptors,signals,next)->let state=effects.initial identifier parent descriptors signals in execute effects(next state)
 |P.Process_record(state,next)->let process=effects.process_record state in execute effects(next process)
 |P.Register(identifier,process,next)->effects.register identifier process;execute effects next
 |P.Thread_record(defaults,identifier,process,context,next)->let thread=effects.thread_record defaults identifier process context in execute effects(next thread)
 |P.Threads(process,next)->let threads=effects.threads process in execute effects(next threads)
 |P.Publish(process,threads,next)->effects.publish process threads;execute effects next
(* The native compiler drops consumed arguments; bytecode retains the original
   entry frame until the constructor/publication sequence returns. Keeping the
   ordinary identity return boundary reproduces both without retaining native parents. *)
let process effects parent=Fun.id(execute effects(P.process_start parent))
let thread effects identifier process context=Fun.id(execute effects(P.thread_start identifier process context))
