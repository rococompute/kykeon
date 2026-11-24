module P=Elf_stack
module A=Elf_stack_adapter
module O=Ocaml_elf_stack_reference
let checked=ref 0
let show=function O.Bad message->"bad:"^message|O.Fault message->"fault:"^message|exn->Printexc.to_string exn
let generated (ops : 'image A.operations) bad image argv envp execfn =
 P.setup_stack_with {P.allocate=ops.allocate;poke=ops.poke;random=ops.random;
  image=ops.image;word=ops.word;length=ops.length} bad image argv envp execfn
let run ?fault ?base ?random ?changing engine fields argv envp execfn=
 let phdr,phnum,interp_base,prog_entry=fields in
 let image:O.image={phdr;phnum;interp_base;prog_entry}in O.reset ?at:fault ?base ?random ?changing image;
 let ops:O.image A.operations={A.allocate=O.Mem.alloc;poke=O.Guest.poke;random=O.Mirage_crypto_rng.generate;
  image=O.image_field;word=O.Guest.set_u64;length=O.String.length}in
 let bad message=O.Bad message in
 let result=try `Value(match engine with
  | `Original -> O.setup_stack image ~argv ~envp ~execfn
  | `Frozen -> A.setup_stack_with ops bad image argv envp execfn
  | `Generated -> generated ops bad image argv envp execfn)
  with exn->`Error(show exn)in
 let memory=List.sort compare(Hashtbl.fold(fun a v acc->(a,v)::acc)O.bytes[])
 and words=List.sort compare(Hashtbl.fold(fun a v acc->(a,v)::acc)O.words[])in
 result,List.rev !(O.events),memory,words,!(O.random_calls),(image.phdr,image.phnum,image.interp_base,image.prog_entry)
let compare ?fault ?base ?random ?changing fields argv envp execfn=
 let expected=run ?fault ?base ?random ?changing `Original fields argv envp execfn in
 let actual=run ?fault ?base ?random ?changing `Generated fields argv envp execfn in
 let frozen=run ?fault ?base ?random ?changing `Frozen fields argv envp execfn in
 if expected<>frozen then failwith "frozen ELF stack adapter differs from independent original";
 incr checked;if expected<>actual then begin
  Printf.eprintf "ELF stack mismatch #%d\n" !checked;
  let dump(result,events,_,_,_,_)=Printf.eprintf "result %s\n"(match result with `Value(p,(b,n))->Printf.sprintf "%d,(%d,%d)"p b n|`Error e->e);
   List.iter(fun(name,args,text)->Printf.eprintf "%s %s %S\n"name(String.concat ","(List.map string_of_int args))text)events in
  dump expected;dump actual;failwith "ELF stack differs"end
let inspect ?base ?random ?changing fields argv envp execfn=
 compare ?base ?random ?changing fields argv envp execfn;
 let _,events,_,_,_,_=run ?base ?random ?changing `Original fields argv envp execfn in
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

let () =
 let fields=(1,2,3,4) in
 let random=Bytes.to_string(Bytes.of_string "borrowed entropy") in
 let borrowed=Bytes.to_string(Bytes.of_string "same argument and environment") in
 let copied_strings engine =
  let _,events,_,_,_,_=run ~random engine fields [borrowed;borrowed] [borrowed] borrowed in
  let rec pushes before = function
   | ("length",[],measured)::("poke",[_],written)::rest when measured==written ->
     pushes (written::before) rest
   | ("length",_,_)::_ -> failwith "ELF stack poke lost the measured string alias"
   | _::rest -> pushes before rest
   | [] -> List.rev before in
  match pushes [] events with
  | [execfn;_;entropy;arg1;arg2;env] ->
    if entropy!=random then failwith "ELF stack copied borrowed RNG bytes";
    let strings=[execfn;arg1;arg2;env] in
    List.iteri(fun index text->
     if text==borrowed || text<>borrowed^"\000" then failwith "ELF stack lost fresh NUL-terminated operand";
     List.iteri(fun other value->if index<>other && text==value then failwith "ELF stack shared separately allocated operands")strings
    )strings
  | _ -> failwith "unexpected number of ELF stack byte writes" in
 List.iter copied_strings [`Original;`Frozen;`Generated];
 let marker=O.Fault(Bytes.to_string(Bytes.of_string "borrowed exception")) in
 let snapshot engine fault =
  let image=ref 2 in
  let writes=ref [] in
  let events=ref [] in
  let serial=ref 0 in
  let operation name =
   events:=name::!events;
   let position= !serial in incr serial;
   if fault=Some position then raise marker in
  let ops: int ref A.operations={
   allocate=(fun length->operation "allocate"; if length<>P.stack_size then failwith "unexpected allocation size"; Some 0x100000);
   poke=(fun address data->operation "poke"; writes:=(address,data)::!writes);
   random=(fun length->operation "random"; if length<>16 then failwith "unexpected RNG count"; random);
   image=(fun borrowed_image _->operation "image"; if borrowed_image!=image then failwith "ELF stack copied the native image"; incr image; !image);
   word=(fun _ _->operation "word");
   length=(fun data->operation "length"; String.length data)
  } in
  let bad _=failwith "unexpected ELF stack allocation failure" in
  let result=try `Value(engine ops bad image [borrowed] [] borrowed)with exn when exn==marker->`Exact_fault in
  result,List.rev !events,!writes,!image in
 let _,events,_,_=snapshot A.setup_stack_with None in
 List.iter(fun fault->
  if snapshot A.setup_stack_with fault <> snapshot generated fault then failwith "ELF stack changed an exact fault prefix"
 )(None::List.init(List.length events)(fun position->Some position));
 let check_oom engine =
  let calls=ref 0 in
  let unused _=failwith "ELF stack performed work after allocation failure" in
  let ops={A.allocate=(fun size->incr calls; if size<>P.stack_size then failwith "incorrect stack allocation length"; None);
   poke=unused;random=unused;image=unused;word=unused;length=unused} in
  let result=try ignore(engine ops (fun message->incr calls;if message<>"out of memory for stack" then failwith "wrong stack failure";marker)
      (ref 0) [] [] borrowed);false with exn when exn==marker->true in
  if not result || !calls<>2 then failwith "allocation failure did not raise the supplied exception" in
 List.iter check_oom [A.setup_stack_with;generated];
 Printf.printf "PASS: ELF stack fresh and borrowed byte identities, borrowed image, exact exception and partial-write prefixes (%d fault boundaries).\n" (List.length events)
