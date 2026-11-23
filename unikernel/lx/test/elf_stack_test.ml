module P=Elf_stack
module A=Elf_stack_adapter
module O=Ocaml_elf_stack_reference
let checked=ref 0
let show=function O.Bad message->"bad:"^message|O.Fault message->"fault:"^message|exn->Printexc.to_string exn
let run ?fault ?base ?random ?changing original fields argv envp execfn=
 let phdr,phnum,interp_base,prog_entry=fields in
 let image:O.image={phdr;phnum;interp_base;prog_entry}in O.reset ?at:fault ?base ?random ?changing image;
 let ops:O.image A.operations={A.allocate=O.Mem.alloc;poke=O.Guest.poke;random=O.Mirage_crypto_rng.generate;
  image=O.image_field;word=O.Guest.set_u64;length=O.String.length}in
 let result=try `Value(if original then O.setup_stack image ~argv ~envp ~execfn else A.setup_stack_with ops(fun message->O.Bad message)image argv envp execfn)with exn->`Error(show exn)in
 let memory=List.sort compare(Hashtbl.fold(fun a v acc->(a,v)::acc)O.bytes[])
 and words=List.sort compare(Hashtbl.fold(fun a v acc->(a,v)::acc)O.words[])in
 result,List.rev !(O.events),memory,words,!(O.random_calls),(image.phdr,image.phnum,image.interp_base,image.prog_entry)
let compare ?fault ?base ?random ?changing fields argv envp execfn=
 let expected=run ?fault ?base ?random ?changing true fields argv envp execfn in
 let actual=run ?fault ?base ?random ?changing false fields argv envp execfn in
 incr checked;if expected<>actual then begin
  Printf.eprintf "ELF stack mismatch #%d\n" !checked;
  let dump(result,events,_,_,_,_)=Printf.eprintf "result %s\n"(match result with `Value(p,(b,n))->Printf.sprintf "%d,(%d,%d)"p b n|`Error e->e);
   List.iter(fun(name,args,text)->Printf.eprintf "%s %s %S\n"name(String.concat ","(List.map string_of_int args))text)events in
  dump expected;dump actual;failwith "ELF stack differs"end
let inspect ?base ?random ?changing fields argv envp execfn=
 compare ?base ?random ?changing fields argv envp execfn;
 let _,events,_,_,_,_=run ?base ?random ?changing true fields argv envp execfn in
 for fault=0 to List.length events do compare ~fault ?base ?random ?changing fields argv envp execfn done
let ()=
 if P.hwcap<>O.hwcap||P.stack_size<>O.stack_size then failwith "stack constants differ";
 List.iter(fun argv->List.iter(fun envp->inspect(0x400040,3,0x20000,0x401000)argv envp "/bin/program")
 [ [];["PATH=/bin"];["A=1";"B=two"];["";"X=\000\255"]])
 [ [];["program"];["program";"arg";""];["a\000b";"\255\n"]];
 inspect ~base:None(0,0,0,0)[] [] "";
 inspect ~changing:true(1,2,3,4)["a";"b"]["C=d"]"program";
 List.iter(fun random->inspect ~random(1,2,3,4)["p"]["E=v"]"exec")["";"x";String.make 31 '\255'];
 let words=[min_int;min_int+1;-1;0;1;4095;4096;max_int]in
 List.iter(fun base->List.iter(fun value->compare ~base:(Some base)(value,value,value,value)["p";"arg"]["E=v"]"exec")words)words;
 let rng=Random.State.make[|0x53544143;0x454c46|]in
 let text()=String.init(Random.State.int rng 50)(fun _->Char.chr(Random.State.int rng 256))in
 for _=1 to 1000 do
  let argv=List.init(Random.State.int rng 8)(fun _->text())and envp=List.init(Random.State.int rng 8)(fun _->text())in
  let word()=List.nth words(Random.State.int rng(List.length words))in
  compare ~base:(Some(word()))~changing:(Random.State.bool rng)(word(),word(),word(),word())argv envp(text())
 done;
 compare(1,2,3,4)[String.make(1024*1024)'a'][]"exec";
 compare(1,2,3,4)(List.init 20000(fun _->"arg"))(List.init 20000(fun _->"E=v"))"exec";
 Printf.printf "PASS: %d ELF initial-stack pointer/auxv/word/memory/RNG/image-order/fault comparisons match original OCaml.\n" !checked
