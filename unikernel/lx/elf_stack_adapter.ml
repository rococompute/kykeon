(* Individual scalar, memory and RNG operations for the Source stack plan. *)
module P=Elf_stack
type 'image operations={
 allocate:int->int option;poke:int->string->unit;random:int->string;
 image:'image->P.image_field->int;word:int->int->unit;length:string->int;
}
let setup_stack_with ops bad image argv envp execfn=
 let native=ops.length in
 let rec run=function
 |P.Stack_raise message->raise(bad message)
 |P.Stack_allocate(length,next)->run(next(ops.allocate length))
 |P.Stack_poke(address,data,next)->ops.poke address data;run(next())
 |P.Stack_random(length,next)->run(next(ops.random length))
 |P.Stack_image(image,field,next)->run(next(ops.image image field))
 |P.Stack_word(address,value,next)->ops.word address value;run(next())
 |P.Stack_done(pointer,base,length)->pointer,(base,length)
 |action->run(P.step native action)
 in run(P.start native image argv envp execfn)
