module P=Elf_load
module A=Elf_load_adapter
module O=Ocaml_elf_load_reference
let checked=ref 0
let show=function O.Bad message->"bad:"^message|O.Fault message->"fault:"^message|exn->Printexc.to_string exn
let ops claim={A.parse=O.parse;
 map_main=(fun node etype offset headers->O.map_segments ?claim node etype offset headers);
 map_interpreter=(fun node etype offset headers->O.map_segments node etype offset headers);
 field=O.field;range=(fun s n w->s,n,w);head=O.head;sub=O.String.sub;resolve=O.resolve;sync=O.Guest.sync_icache;
 image=(fun image->({O.entry=image.P.image_entry;prog_entry=image.image_prog_entry;phdr=image.image_phdr;
 phnum=image.image_phnum;interp_base=image.image_interp_base;brk=image.image_break;maps=image.image_maps;fixed=image.image_fixed}:O.image))}
type implementation=Original|Frozen|Source
let load_source (ops : (_,_,_,_) A.operations) bad node =
 P.load_with {P.parse=ops.parse;map_main=ops.map_main;map_interpreter=ops.map_interpreter;
  header_field=ops.field;range=ops.range;head=ops.head;sub_text=ops.sub;
  resolve=ops.resolve;sync=ops.sync;build_image=ops.image} bad node
let run_adapter implementation = match implementation with
 | Frozen->A.load_with
 | Source->load_source
 | Original->invalid_arg "use original loader directly"
let state promise=match Lwt.state promise with Lwt.Return value->`Value value|Lwt.Fail exn->`Fail(show exn)|Lwt.Sleep->`Sleep
let header id typ flags off filesz:O.phdr={id;typ;flags;off;filesz}
let run ?fault ?(modes=[]) ?(changing=false) ?(target=Some 2) ?(claim=false) ?(scalar=100) implementation etype specs ranges=
 let old_hook= !Lwt.async_exception_hook in let async_errors=ref []in Lwt.async_exception_hook:=(fun exn->async_errors:=show exn::!async_errors);
 O.events:=[];O.serial:=0;O.fault:=fault;O.modes:=modes;O.calls:=0;O.wakes:=[];
 O.target:=target;O.changing:=changing;
 let headers=List.mapi(fun id(typ,flags,off,filesz)->header id typ flags off filesz)specs in
 O.path_header:=List.find_opt(fun h->h.O.typ=3)headers;
 O.main:=(etype,scalar,64,List.length headers,headers);O.interpreter:=(42,scalar+200,96,8,[]);
 O.main_map:=(scalar+10,scalar+20,ranges,scalar+30);O.interp_map:=(scalar+40,scalar+50,[(scalar+60,4096);(scalar+70,8192)],scalar+80);
 let claim=if claim then Some(fun()->())else None in
 let invoked=try `Promise(if implementation=Original then O.load ?claim ~resolve:O.resolve 1 else run_adapter implementation(ops claim)(fun message->O.Bad message)1)with exn->`Throw(show exn)in
 let snap()=(match invoked with `Throw error->`Throw error|`Promise promise->`Promise(state promise)),List.rev !(O.events),List.map(fun h->h.O.id,h.typ,h.flags,h.off,h.filesz)headers in
 let before=snap()in
 let rec wake()=match !(O.wakes)with []->()|next::rest->O.wakes:=rest;next();wake()in wake();let after=snap()in
 (match invoked with `Promise promise when Lwt.is_sleeping promise->Lwt.cancel promise|_->());
 let cancelled=snap()in Lwt.async_exception_hook:=old_hook;before,after,cancelled,List.rev !async_errors
let compare ?fault ?modes ?changing ?target ?claim ?scalar etype specs ranges=
 let expected=run ?fault ?modes ?changing ?target ?claim ?scalar Original etype specs ranges in
 let frozen=run ?fault ?modes ?changing ?target ?claim ?scalar Frozen etype specs ranges in
 let actual=run ?fault ?modes ?changing ?target ?claim ?scalar Source etype specs ranges in
 if expected<>frozen then failwith "frozen loader disagrees with the independent original";
 incr checked;if expected<>actual then begin
 Printf.eprintf "ELF load mismatch #%d fault=%s\n" !checked(match fault with None->"none"|Some n->string_of_int n);
 let dump(a,b,c,errors)=let one(status,events,_)=Printf.eprintf"status %s\n"(match status with `Throw e->"throw:"^e|`Promise(`Fail e)->"fail:"^e|`Promise `Sleep->"sleep"|`Promise(`Value _)->"value");
 List.iter(fun(name,args,text)->Printf.eprintf"%s %s %S\n"name(String.concat","(List.map string_of_int args))text)events in one a;one b;one c;List.iter(Printf.eprintf"async %s\n")errors in
 dump expected;dump actual;failwith"ELF load differs"end
let inspect ?modes ?changing ?target ?claim ?scalar etype specs ranges=
 compare ?modes ?changing ?target ?claim ?scalar etype specs ranges;
 let _,_,(_,events,_),_=run ?modes ?changing ?target ?claim ?scalar Original etype specs ranges in
 for fault=0 to List.length events do compare ~fault ?modes ?changing ?target ?claim ?scalar etype specs ranges done
let weak value=let handle=Weak.create 1 in Weak.set handle 0(Some value);fun()->Weak.check handle 0
let[@inline never] lifetime_prepare implementation etype stage=
 O.events:=[];O.serial:=0;O.fault:=None;O.calls:=0;O.wakes:=[];
 O.modes:=List.init(stage+1)(fun index->if index=stage then O.Pending else O.Value);
 O.target:=Some 2;O.changing:=false;
 let unused=header 10 0 0 0 0 and load=header 11 1 2 0 0 and ip=header 12 3 0 4 4 in
 let interpreter_header=header 20 1 2 0 0 in
 let main_headers=[unused;load;ip]and interpreter_headers=[interpreter_header]in
 let base=Sys.opaque_identity 4096 in let range=(base,base)in let ranges=List.init 1(fun _->range)in
 let claim_marker=ref 0 and resolver_marker=ref 0 in
 let claim()=incr claim_marker in
 let resolve path=incr resolver_marker;O.resolve path in
 let handles=["unused",weak unused;"load",weak load;"ip",weak ip;
  "main-list",weak main_headers;"interpreter-header",weak interpreter_header;
  "interpreter-list",weak interpreter_headers;"ranges",weak ranges;
  "range-pair",weak range;"claim",weak claim_marker;"resolver",weak resolver_marker]in
 O.main:=(etype,100,64,3,main_headers);O.main_map:=(10,20,ranges,30);
 O.interpreter:=(42,300,96,1,interpreter_headers);O.interp_map:=(40,50,[],60);
 O.path_header:=Some ip;
 let operations={(ops(Some claim))with A.resolve=resolve}in
 let promise=if implementation=Original then O.load ~claim ~resolve 1 else run_adapter implementation operations(fun message->O.Bad message)1 in
 O.main:=(0,0,0,0,[]);O.main_map:=(0,0,[],0);O.interpreter:=(0,0,0,0,[]);O.path_header:=None;
 handles,promise
let lifetime_check()=
 let cases=ref 0 in
 List.iter(fun etype->List.iter(fun stage->
  let old_handles,old_promise=lifetime_prepare Original etype stage in
  let frozen_handles,frozen_promise=lifetime_prepare Frozen etype stage in
  let new_handles,new_promise=lifetime_prepare Source etype stage in
  let snapshot handles=Gc.full_major();Gc.full_major();List.map(fun(name,check)->name,check())handles in
  let expected=snapshot old_handles and actual=snapshot new_handles in
  List.iter(fun(name,alive)->let retained=match name with
   |"ip"|"resolver"->stage=2|"ranges"->etype=3&&stage<> -1|"range-pair"->etype=3|_->false in
   if alive<>retained then failwith("original pending lifetime probe lost sensitivity: "^name))expected;
  if snapshot frozen_handles<>expected then failwith "frozen loader pending lifetime differs from the original";
  if expected<>actual then begin
   Printf.eprintf "ELF lifetime mismatch type=%d stage=%d\n"etype stage;
   List.iter(fun(name,alive)->Printf.eprintf "old %s=%b\n"name alive)expected;
   List.iter(fun(name,alive)->Printf.eprintf "new %s=%b\n"name alive)actual;
   failwith "ELF pending phase retains consumed state"end;
  Lwt.cancel old_promise;Lwt.cancel frozen_promise;Lwt.cancel new_promise;
  let expected=snapshot old_handles and actual=snapshot new_handles in
  if List.exists(fun(name,alive)->alive<>(stage= -1&&etype=3&&name="range-pair"))expected then failwith "original cancellation/completion probe unexpectedly retains state";
  if expected<>actual||snapshot frozen_handles<>expected then failwith "ELF cancelled phase retains consumed state";
  ignore(Sys.opaque_identity old_promise);ignore(Sys.opaque_identity frozen_promise);ignore(Sys.opaque_identity new_promise);
  incr cases
 )[-1;2;3;4])[2;3];
 Printf.printf "PASS: %d ELF pending/completed/cancelled phase header/range/claim/resolver Weak lifetime comparisons match original OCaml.\n" !cases
let ()=
 lifetime_check();
 let load=(1,2,0,0)and interp=(3,0,4,4)in
 let variants=[[];[load];[interp];[load;interp];[interp;load];[load;interp;interp];[(6,0,0,0);load;interp;load];[(42,3,0,0)]]in
 List.iter(fun specs->List.iter(fun etype->List.iter(fun ranges->List.iter(fun claim->List.iter(fun target->inspect ~claim ~target etype specs ranges)[None;Some 2])[false;true])
 [[];[(4096,4096)];[(4096,4096);(8192,8192)]])[0;2;3;42])variants;
 let modes=[O.Value;O.Throw;O.Reject;O.Later;O.Later_reject;O.Pending]in
 List.iter(fun mode->for index=0 to 4 do
 let selected=List.init 5(fun i->if i=index then mode else O.Value)in
 inspect ~modes:selected 2[load;interp][(4096,4096)];
 inspect ~modes:selected 3[load;interp][(4096,4096)]
 done)modes;
 List.iter(fun first->List.iter(fun second->inspect ~modes:[first;O.Value;second;O.Value;O.Value] 2[load;interp][(4096,4096)])modes)modes;
 inspect ~changing:true 2[load;interp][(4096,4096)];
 List.iter(fun off->List.iter(fun filesz->inspect 3[load;(3,0,off,filesz)][(4096,4096)])
 [min_int;-1;0;1;4;max_int]) [min_int;-1;0;1;4;max_int];
 List.iter(fun scalar->inspect ~scalar 2[load;interp][(scalar,scalar)];inspect ~scalar 3[load;interp][(scalar,scalar)]) [min_int;min_int+1;-1;0;1;max_int];
 let rng=Random.State.make[|0x4c4f4144;0x454c46|]in
 for _=1 to 2000 do
 let n=Random.State.int rng 12 in let specs=List.init n(fun _->List.nth[0;1;3;6;42](Random.State.int rng 5),Random.State.int rng 8,Random.State.int rng 18-3,Random.State.int rng 18-3)in
 let count=List.fold_left(fun n(t,_,_,_)->if t=1 then n+1 else n)0 specs in
 let ranges=List.init count(fun i->i*4096,4096)in
 compare ~modes:(List.init 5(fun _->List.nth modes(Random.State.int rng 6)))~claim:(Random.State.bool rng)
 (List.nth[0;2;3;42](Random.State.int rng 4))specs ranges
 done;
 compare 2(List.init 20000(fun _->load))(List.init 20000(fun i->i*4096,4096));
 Printf.printf"PASS: %d ELF load/interpreter state/effect/order/sync-map-bind/cancellation/fault comparisons match original OCaml.\n" !checked

let () =
 let fault=O.Fault(String.make 23 'x') in
 let trace load stage behavior =
  let key=Lwt.new_key () and events=ref [] and wake=ref None in
  let mark name=events:=(name,Lwt.get key):: !events in
  let respond index name value =
   mark name;
   if stage<>index then Lwt.return value else match behavior with
   |`Throw->raise fault
   |`Reject->Lwt.fail fault
   |`Pending->
     let pending,waker=Lwt.task () in
     wake:=Some(fun()->Lwt.wakeup waker value);
     pending in
  let ip=header 1 3 0 0 2 in
  let main=(3,100,64,1,[ip]) and interpreter=(3,200,96,0,[]) in
  let maps=(0,12,[],0) in
  let operations={ (ops None) with
   A.parse=(fun node->if node=1 then respond 0 "main parse" main else respond 3 "interpreter parse" interpreter);
   map_main=(fun _ _ _ _->respond 1 "main map" maps);
   head=(fun _ _->respond 2 "interpreter path" "x\000");
   resolve=(fun path->mark "resolve";if path="x"then Some 2 else None);
   map_interpreter=(fun _ _ _ _->respond 4 "interpreter map" maps);
   sync=(fun()->mark "sync");
  }in
  let result=Lwt.with_value key (Some "initial") (fun()->
   try Ok(load operations (fun message->O.Bad message) 1)with error->Error error)in
  let phase ()=match result with
   |Error error->if error==fault then `Exact_throw else `Other_error
   |Ok pending->match Lwt.state pending with
    |Lwt.Sleep->`Pending
    |Lwt.Return image->`Image image.O.entry
    |Lwt.Fail error->if error==fault then `Exact_failure else `Other_error in
  let before=phase(),List.rev !events in
  Lwt.with_value key (Some "wake") (fun()->Option.iter(fun ready->ready()) !wake);
  before,(phase(),List.rev !events) in
 for stage=0 to 4 do
  List.iter(fun behavior->
   let expected=trace A.load_with stage behavior in
   let actual=trace load_source stage behavior in
   if expected<>actual then failwith(Printf.sprintf "ELF callback phase, exception identity or Lwt context changed at stage %d" stage))
  [`Throw;`Reject;`Pending]
 done;
 print_endline "PASS: exact ELF callback exception identities, Lwt context and construction/wakeup stages"

let () =
 let scopes load located =
  let main_tuple=Weak.create 1 and main_headers=Weak.create 1 and interpreter_tuple=Weak.create 1
  and main_mapping=Weak.create 1 and main_claim=Weak.create 1 and resolver=Weak.create 1 in
  let marks=ref [] in
  let mark name =
   Gc.full_major ();
   marks:=(name,[Weak.check main_tuple 0;Weak.check main_headers 0;Weak.check interpreter_tuple 0;
    Weak.check main_mapping 0;Weak.check main_claim 0;Weak.check resolver 0]):: !marks in
  let parse node =
   mark (if node=1 then "main parse" else "interpreter parse");
   if node=1 then begin
    let headers=[header 10 3 0 0 2] in
    let tuple=(3,100,64,1,headers) in
    Weak.set main_headers 0 (Some headers);
    Weak.set main_tuple 0 (Some tuple);
    Lwt.return tuple
   end else begin
    let tuple=(3,200,96,1,[header 20 1 0 0 0]) in
    Weak.set interpreter_tuple 0 (Some tuple);
    Lwt.return tuple
   end in
  let begin_load () =
   let claim=ref 0 and resolved=ref 0 in
   Weak.set main_claim 0 (Some claim);
   Weak.set resolver 0 (Some resolved);
   let operations={ (ops None) with
    A.parse;
    map_main=(fun _ _ _ headers->
     incr claim;
     mark "main map";
     (match Weak.get main_headers 0 with Some received when received==headers->()|_->failwith "main headers copied");
     let start=Sys.opaque_identity 4096 in
     let mapped=(0,12,[(start,4096)],0) in
     Weak.set main_mapping 0 (Some mapped);
     Lwt.return mapped);
    head=(fun _ _->mark "interpreter path";Lwt.return "x\000");
    resolve=(fun _->incr resolved;mark "resolve";if located then Some 2 else None);
    map_interpreter=(fun _ _ _ _->mark "interpreter map";Lwt.return(0,14,[],0));
    sync=(fun()->mark "sync");
   }in
   load operations (fun message->mark "bad";O.Bad message) 1 in
  let loaded=begin_load () in
  mark "complete";
  state loaded,List.rev !marks in
 List.iter(fun located->
 let frozen=scopes A.load_with located and current=scopes load_source located in
 if frozen<>current then begin
  let print label (_,rows)=List.iter(fun(stage,live)->
   Printf.eprintf "%s %s %s\n" label stage (String.concat ","(List.map string_of_bool live)))rows in
  print "frozen" frozen;
  print "Source" current;
  failwith "ELF consumed provider/tuple scopes changed during callback construction"
 end)[true;false];
 print_endline "PASS: exact in-callback ELF Weak scopes and borrowed header list identity"

module Bounded_interpreter = struct
module P = Elf_header
let offset = 19_598_016
let path = "/lib/ld-linux-aarch64.so.1\000"
let raw = Bytes.of_string "1234567"
let calls = ref []
let ops = {
  P.inspect = (function 0 -> P.Back_disk (1024, offset + String.length path)
                      | _ -> P.Back_memory (raw, Bytes.length raw));
  disk = (fun () -> Some ());
  read = (fun () pos len -> calls := (pos, len) :: !calls; Lwt.return path);
  memory = Bytes.sub_string
}
let read node start count = P.window_with ops (fun s -> Failure s) node start count
let () =
  assert (Lwt.state (read 0 offset 27) = Lwt.Return path);
  assert (!calls = [1024 + offset, 27]);
  assert (Lwt.state (read 1 4 9) = Lwt.Return "567");
  assert (Lwt.state (read 1 7 1) = Lwt.Return "");
  List.iter (fun (pos,len) ->
    match read 1 pos len with
    | exception Invalid_argument _ -> ()
    | _ -> failwith "accepted invalid ELF window") [-1,1;8,1;0,-1];
  print_endline "PASS: bounded ELF disk and memory windows"
let () =
  let module E = Elf_load in
  let name = String.sub path 0 (String.length path - 1) in
  let window_calls = ref [] in
  let window node pos len =
    window_calls := (node, pos, len) :: !window_calls;
    read node pos len
  in
  let ops = {
    E.parse = (function 0 -> Lwt.return (3,200,64,1,[3]) | _ -> Lwt.return (3,5,64,0,[]));
    map_main = (fun _ _ _ _ -> Lwt.return (100,101,[],102));
    map_interpreter = (fun _ _ _ _ -> Lwt.return (1000,0,[],0));
    header_field = (fun _ -> function E.Header_type -> 3 | E.Header_offset -> offset
                                  | E.Header_filesz -> String.length path | _ -> 0);
    range = (fun s n w -> s,n,w);
    head = (fun _ _ -> failwith "unexpected ELF prefix read");
    sub_text = String.sub;
    resolve = (fun p -> if p=name then Some 1 else None);
    sync = (fun () -> ());
    build_image = (fun i -> i.E.image_entry, i.E.image_prog_entry)
  } in
  assert (Lwt.state (E.load_window_with ops window (fun s -> Failure s) 0) = Lwt.Return (1005,300));
  assert (!window_calls = [0,offset,String.length path]);
  print_endline "PASS: full ELF loader read a single distant PT_INTERP window"

end
