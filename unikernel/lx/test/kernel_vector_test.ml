module V=Kernel_vector
module R=Ocaml_kernel_vector_reference
module Native=Kernel_vector_adapter.Make(R.Guest)
open R
open Lwt.Infix
let capture ?failure ~reader f =
  events:=[];index:=0;R.failure:=failure;R.reader:=reader;
  let value=try Ok(Lwt_main.run(f())) with Fault->Error "fault"
    | Invalid_argument message->Error("invalid:"^message) in
  value,List.rev !events
let checked=ref 0
let same label expected actual = incr checked;
  if expected<>actual then begin
    Printf.eprintf "Vector mismatch %s #%d\n" label !checked;
    let dump (value,events) =
      Printf.eprintf "%s\n" (match value with Ok v->string_of_int v|Error s->s);
      List.iter(fun e->Printf.eprintf "%s\n" (match e with
        | `Read64 a->"read64:"^string_of_int a
        | `Peek(a,n)->Printf.sprintf "peek:%d,%d" a n
        | `Object_read(a,n)->Printf.sprintf "object.read:%d,%d" a n
        | `Object_write s->"object.write:"^String.escaped s
        | `Zero(a,v,n)->Printf.sprintf "zero:%d,%d,%d" a v n
        | `Store64(a,v)->Printf.sprintf "store64:%d,%d" a v
        | `Store16(a,v)->Printf.sprintf "store16:%d,%d" a v
        | `Poke(a,s)->Printf.sprintf "poke:%d:%s" a (String.escaped s))) events in
    dump expected;dump actual;failwith "vector policy differs"
  end
let vector ?failure write_mode iov count lengths results =
  let rows=Hashtbl.create 16 in
  List.iteri(fun i length->Hashtbl.replace rows (iov+16*i) (1000+31*i);Hashtbl.replace rows (iov+16*i+8) length)lengths;
  let reader a=match Hashtbl.find_opt rows a with Some v->v|None->raise Fault in
  let run model =
    let remaining=ref results in
    let read address length = emit (`Object_read(address,length));
      Lwt.pause() >|=fun ()->match !remaining with value::rest->remaining:=rest;value|[]->length in
    let write data = emit (`Object_write data);Lwt.pause() >|=fun ()->String.length data in
    capture ?failure ~reader (fun ()->if model then Native.perform {Native.read;write;entry=(fun _->assert false);set_position=(fun _->assert false)}
      (V.begin_vector write_mode iov count) else R.vector_io write_mode iov count read write) in
  same "iovec" (run false) (run true)
let directory ?failure address capacity start entries =
  let run model =
    let position=ref start in
    let value,events=capture ?failure ~reader:(fun _->assert false) (fun ()->
      if model then Native.perform {
        Native.read=(fun _ _->assert false);write=(fun _->assert false);
        entry=(fun index->let name,node=entries.(index) in name,node.Vfs.ino,Vfs.dtype node);
        set_position=(fun value->position:=value)
      }(V.begin_directory address capacity (Array.length entries) !position)
      else R.directory entries position address capacity) in
    (value,events),!position in
  let expected,position=run false and actual,other_position=run true in
  same "directory" expected actual;
  if position<>other_position then failwith "directory position differs"
let () =
  let edges=[min_int;min_int+1;-1;0;1;2;3;4;8;max_int] in
  let lengths=[[-1;0;7];[0;0;0];[1;2;3];[8;8;8];[min_int;max_int;0]] in
  List.iter(fun write_mode->List.iter(fun iov->List.iter(fun count->List.iter(fun lengths->
    List.iter(fun results->vector write_mode iov count lengths results;
      List.iter(fun failure->vector ~failure write_mode iov count lengths results)(List.init 10 Fun.id))
      [[];[-9];[0];[1;-4];[8;8;8];[max_int;max_int;min_int]]
  )lengths)edges) [0;64;max_int;min_int]) [false;true];
  let entries=[|".",{Vfs.ino=1;dtype=4};"..",{Vfs.ino=2;dtype=4};"file",{Vfs.ino=max_int;dtype=8};
    String.make 255 'x',{Vfs.ino=min_int;dtype=10}|] in
  List.iter(fun address->List.iter(fun capacity->List.iter(fun start->
    directory address capacity start entries;
    List.iter(fun failure->directory ~failure address capacity start entries)(List.init 28 Fun.id)
  ) [min_int;-1;0;1;2;3;4;max_int]) (edges@[23;24;25;47;48;49;79;80;81;4096])) [0;64;max_int;min_int];
  List.iter(fun dtype->List.iter(fun failure->directory ~failure max_int 4096 0 [|"name",{Vfs.ino=1;dtype}|]) (List.init 9 Fun.id)) [-1;0;255;256];
  directory 64 max_int 0 [|String.init 1048576 (fun i->Char.chr(i land 255)),{Vfs.ino=1;dtype=8}|];
  let rng=Random.State.make[|0x56454354;0x534f4d41|] in
  for _=1 to 5000 do
    let lengths=List.init (Random.State.int rng 12) (fun _->Random.State.int rng 20-2) in
    let results=List.init 12 (fun _->Random.State.int rng 24-8) in
    vector (Random.State.bool rng) (Random.State.bits rng) (Random.State.int rng 16-2) lengths results
  done;
  Printf.printf "PASS: %d vector/directory result and primitive-trace comparisons match original OCaml, including partial progress, atomic gathered writes, signed counter boundaries and directory fault positions.\n" !checked
