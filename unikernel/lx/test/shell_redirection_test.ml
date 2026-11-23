open Lwt.Infix
module P=Shell_redirection
module A=Shell_redirection
module O=Ocaml_shell_redirection_reference
let native_redirect effects ~persist ~delimiter tokens=A.redirect effects persist delimiter tokens
module S=Shell.Syntax
let ()=
 if Array.length Sys.argv=3 && Sys.argv.(1)="--heap-read"then begin
  let size=int_of_string Sys.argv.(2)in
  let bytes=Bytes.make size 'x'in Bytes.set bytes(size-1)'\n';let text=Bytes.unsafe_to_string bytes in
  let buffer=Buffer.create 16 and checks=ref 0 in
  let contains text delimiter=incr checks;String.contains text delimiter in
  Gc.full_major();let before=Gc.allocated_bytes()in
  let action=match P.read_step contains buffer 0 (Some '\n')with P.Read_descriptor(_,_,next)->next text|_->assert false in
  if !checks<>0 then failwith"descriptor delimiter was tested before append";
  (match action with P.Read_append(buffer,text,next)->Buffer.add_string buffer text;(match next()with P.Read_contents same when same==buffer->()|_->assert false)|_->assert false);
  let result=Buffer.contents buffer in
  if result<>text || !checks<>1 then failwith"large descriptor result/check count changed";
  let allocated=Gc.allocated_bytes()-.before in
  if allocated>float_of_int(4*size+4194304)then failwith"descriptor read allocated a byte-list-sized heap";
  Printf.printf"descriptor heap probe: bytes=%d allocated=%.0f\n%!"size allocated;exit 0
 end
let context=Lwt.new_key()
let checked=ref 0
let make_effects ~mode ~fault ~kind slots =
 let events=ref[]and remaining=ref fault and buffers=ref[]and serial=ref 0 and pending=Queue.create()in
 let log event=events:=(Printf.sprintf"%d:%s"(Option.value~default:(-1)(Lwt.get context))event)::!events;
  match !remaining with None->()|Some 0->if kind mod 2=0 then failwith"redirection primitive fault"else invalid_arg"redirection primitive fault"|Some n->remaining:=Some(n-1)in
 let effects={A.view=(function S.W text->P.Word text|S.Redir op->P.Redirect op|S.Heredoc slot->P.Heredoc slot|_->P.Other);
  parse=(fun text->log("parse:"^text);int_of_string_opt text);
  buffer=(fun()->log"buffer";incr serial;let buffer= !serial,Buffer.create 8 in buffers:=buffer::!buffers;if kind>=2 then log"buffer-created";buffer);
  expand=(fun text->
   log("expand:"^text);List.iter(fun slot->slot:= !slot^"!")slots;List.iter(fun(_,buffer)->Buffer.add_string buffer "+")!buffers;
   let words=if text="joined"then["two";"words"]else[text]in
   match mode with
   |0->Lwt.return words
   |1->let promise,waiter=Lwt.wait()in Queue.add(fun()->Lwt.wakeup waiter words)pending;promise
   |2->Lwt.fail(Failure"expansion rejected")
   |3->raise(Failure"expansion thrown")
   |_->let promise,waiter=Lwt.wait()in Queue.add(fun()->Lwt.wakeup_exn waiter(Failure"expansion rejected"))pending;promise)
 }in effects,events,buffers,pending
let normalize slots buffers plan=
 let input=plan.P.plan_input and output=plan.P.plan_output in
 input.P.input_file,
 Option.map(fun(slot,expand)->
  let rec find n=function[]->failwith"heredoc handle identity changed"|value::rest->if value==slot then n else find(n+1)rest in find 0 slots,expand) (input.P.input_here),
 input.P.input_descriptor,output.P.output_one,output.P.output_two,
 List.map(fun(name,(append,(id,buffer)))->if List.assoc id buffers != buffer then failwith"file buffer handle identity changed";name,append,id,Buffer.contents buffer)(P.ordered_files plan),plan.P.plan_aliases
let observe slots start events buffers pending=
 let result=try`Promise(Lwt.with_value context(Some 777)start)with error->`Thrown error in
 let snapshot()=
  let result=match result with`Thrown e->`Throw(Printexc.to_string e)|`Promise p->match Lwt.state p with
    Lwt.Return plan->`Return(normalize slots !buffers plan)|Lwt.Fail error->`Fail(Printexc.to_string error)|Lwt.Sleep->`Sleep in
  result,List.rev !events,List.map(fun(id,b)->id,Buffer.contents b)!buffers,List.map(fun slot-> !slot)slots,Queue.length pending
 in
 let states=ref[snapshot()]in
 while not(Queue.is_empty pending)do let resolve=Queue.take pending in
  Lwt.with_value context(Some 999)resolve;states:=snapshot()::!states done;
 List.rev !states
let check ?(mode=0) ?fault ?(kind=0) tokens=
 incr checked;
 let slots=List.filter_map(function S.Heredoc slot->Some slot|_->None)tokens in
 let original=List.map(fun slot-> !slot)slots in
 let old,oe,ob,op=make_effects~mode~fault~kind slots in
 let expected=observe slots(fun()->O.scan old tokens)oe ob op in
 List.iter2(fun slot text->slot:=text)slots original;
 let fresh,ne,nb,np=make_effects~mode~fault~kind slots in
 let actual=observe slots(fun()->A.scan fresh tokens)ne nb np in
 if expected<>actual then failwith(Printf.sprintf"redirection mismatch case=%d mode=%d fault=%s old=%s new=%s"!checked mode
  (match fault with None->"none"|Some n->string_of_int n)(Marshal.to_string expected[]|>String.escaped)(Marshal.to_string actual[]|>String.escaped))
let ()=
 let slot1=ref"same"and slot2=ref"same"in
 let words=["";"file";"other";"joined";"/dev/null";"/dev/stdout";"/dev/stderr";"-";"0";"1";"2";"3";"01";"0x3";"bad";string_of_int min_int;string_of_int max_int]in
 let operators=[">";"1>";">>";"1>>";"2>";"2>>";"&>";"&>>";"<";"0<";"<<<";"<&";"0<&";">&";"2>&";"3>&";"3<&";"-1>&";"01>&";"0x3>&";"bad>&";"0<&";"";"unknown";"x";"&"]in
 check[];
 List.iter(fun op->List.iter(fun word->check[S.Redir op;S.W word])words)operators;
 let chunks=List.concat_map(fun op->List.map(fun word->[S.Redir op;S.W word])["file";"other";"1";"2";"3";"-";"bad"])[">";">>";"2>";"&>";"<&";"3>&";"4>&";"1>&";"2>&";"9<&"]in
 List.iter(fun first->List.iter(fun second->check(first@second))chunks)chunks;
 List.iter(fun tokens->List.iter(fun mode->check~mode tokens)[0;1;2;3;4];List.iter(fun kind->for fault=0 to 14 do List.iter(fun mode->check~mode~kind~fault tokens)[0;1]done)[0;1;2;3])
  [[S.Redir">";S.W"file";S.Redir">>";S.W"file";S.Redir"2>&";S.W"1"];
   [S.Redir"3>&";S.W"1";S.Redir">";S.W"file";S.Redir"2>&";S.W"3";S.Redir"3>&";S.W"2"];
   [S.Redir"9<&";S.W"0";S.Redir"0<";S.W"file";S.Redir"10>&";S.W"9"];
   [S.Redir"<&";S.W"3";S.Redir"<&";S.W"bad"];
   [S.Heredoc slot1;S.W"\001H\002";S.Redir">";S.W"file";S.Heredoc slot2];
   [S.Heredoc slot1;S.W"notmarker";S.Heredoc slot2;S.W"\001H\002"];
   [S.Redir"unknown";S.W"bad";S.Redir"3>&";S.W"0x3"]];
 let alphabet=[S.W"x";S.W"\001H\002";S.Redir">";S.Redir"3>&";S.Redir"unknown";S.Op"|";S.Heredoc slot1;S.Heredoc slot2]in
 let rec sequences n reversed=check(List.rev reversed);if n>0 then List.iter(fun token->sequences(n-1)(token::reversed))alphabet in sequences 4[];
 let random=Random.State.make[|1729;42|]in
 for _=1 to 10000 do
  let items=List.concat(List.init(Random.State.int random 15)(fun _->if Random.State.int random 5=0 then[List.nth alphabet(Random.State.int random(List.length alphabet))]else[S.Redir(List.nth operators(Random.State.int random(List.length operators)));S.W(List.nth words(Random.State.int random(List.length words)))]))in
  check~mode:(Random.State.int random 2)items
 done;
 for byte=0 to 255 do let prefix=String.make 1(Char.chr byte)in
  List.iter(fun ending->List.iter(fun word->check[S.Redir(prefix^ending);S.W word])["1";"2";"3";"-";"bad"])[">&";"<&"]
 done;
 check(List.concat(List.init 1000(fun id->[S.Redir ">";S.W("file"^string_of_int id)]))@List.concat(List.init 10000(fun _->[S.Redir ">>";S.W"file0"])));
 check(List.init 100000(fun _->S.W"ignored"));
 Printf.printf"shell redirection scans: %d plans/handle identities/ordered primitive effects/async phases passed\n%!"!checked

module Full=struct
 exception Vfs of int
 type writer={name:string;write:string->unit Lwt.t}
 type channel={id:int;input_id:int;read:int->string Lwt.t;output:writer}
 type world={mutable channels:(int*channel)list;initial:(int*channel)list;mutable piped:bool;files:(string,string)Hashtbl.t;
  events:string list ref;buffers:(int*Buffer.t)list ref;pending:(unit->unit)Queue.t;output:Buffer.t;mutable bodies:int;counts:(string,int)Hashtbl.t;mutable source:(unit->string Lwt.t)option}
 let make ~mode ~body_mode ~fault ~kind ~piped ~vfs slots=
  let events=ref[]and remaining=ref fault and pending=Queue.create()and buffers=ref[]and next_buffer=ref 0 and next_channel=ref 10 and output=Buffer.create 32 in
  let error ()=if vfs then Vfs 5 else if kind mod 2=0 then Failure"post primitive fault"else Invalid_argument"post primitive fault"in
  let log event=events:=(Printf.sprintf"%d:%s"(Option.value~default:(-1)(Lwt.get context))event)::!events;
   match !remaining with None->()|Some 0->raise(error())|Some n->remaining:=Some(n-1)in
  let io event action=
   log event;
   let active=if mode=5 then (if String.starts_with~prefix:"write-file:"event then 5 else 0)else mode in
   match active with
   |0->Lwt.return(action())
   |1->let p,w=Lwt.wait()in Queue.add(fun()->try let value=action()in Lwt.wakeup w value with error->Lwt.wakeup_exn w error)pending;p
   |2->Lwt.fail(error())|3->raise(error())
   |5->fst(Lwt.task())
   |_->let p,w=Lwt.wait()in Queue.add(fun()->Lwt.wakeup_exn w(error()))pending;p
  in
  let raw_writer name={name;write=(fun text->io("write:"^name^":"^text)(fun()->Buffer.add_string output(name^"="^text^";")))}in
  let stdout=raw_writer"out"and stderr=raw_writer"err"and null={name="null";write=(fun text->log("write:null:"^text);Lwt.return_unit)}in
  let closed={id=0;input_id=0;read=(fun n->log("read:closed:"^string_of_int n);Lwt.return"");output=null}in
  let input text id=
   let offset=ref 0 in
   fun count->io(Printf.sprintf"read:initial%d:%d"id count)(fun()->let n=min count(max 0(String.length text- !offset))in let chunk=String.sub text !offset n in offset:= !offset+n;chunk)
  in
  let first={id=1;input_id=1;read=input"OLD\n"1;output=stdout}and second={id=2;input_id=2;read=input"SIDE\n"2;output=stderr}in
  let initial=[0,first;1,first;2,second;3,second]in
  let files=Hashtbl.create 8 in List.iter(fun(p,s)->Hashtbl.add files p s)["in","abcdef\n";"in1","FIRST";"in2","SECOND";"existing","OLD";"read-error",""];
  let world={channels=initial;initial;piped;files;events;buffers;pending;output;bodies=0;counts=Hashtbl.create 8;source=None}in
  let get fd=log("channel:"^string_of_int fd);Option.value~default:closed(List.assoc_opt fd world.channels)in
  let put fd channel=log(Printf.sprintf"set-channel:%d:%d"fd channel.id);world.channels<-(fd,channel)::List.remove_assoc fd world.channels;if kind>=2 then log"channel-written"in
  let buffer()=log"buffer";incr next_buffer;let buffer= !next_buffer,Buffer.create 16 in buffers:=buffer::!buffers;if kind>=2 then log"buffer-created";buffer in
  let expand word=
   let count=Option.value~default:0(Hashtbl.find_opt world.counts word)in Hashtbl.replace world.counts word(count+1);
   io(Printf.sprintf"expand:%s:%d"word count)(fun()->List.iter(fun slot->slot:= !slot^"!")slots;
    if word="dynamic"then[if count mod 2=0 then"in1"else"in2"]else if word="join"then["two";"words"]else[word])
  in
  let scanner={A.view=(function S.W text->P.Word text|S.Redir op->P.Redirect op|S.Heredoc slot->P.Heredoc slot|_->P.Other);
   expand;buffer;parse=(fun text->log("parse:"^text);int_of_string_opt text)}in
  let effects={A.scanner;
   channels=(fun()->log"channels";world.channels);put_channels=(fun channels->log("put-channels:"^string_of_bool(channels==world.initial));world.channels<-channels;if kind>=2 then log"channels-written");
   piped=(fun()->log"piped";world.piped);put_piped=(fun value->log("put-piped:"^string_of_bool value);world.piped<-value;if kind>=2 then log"piped-written");
   channel=get;put_channel=put;closed=(fun()->log"closed";closed);
   channel_output=(fun channel output->log(Printf.sprintf"channel-output:%d:%s"channel.id output.name);incr next_channel;{channel with id= !next_channel;output});
   stdout=(fun()->log"stdout";stdout);stderr=(fun()->log"stderr";stderr);null_writer=(fun()->log"null";null);
   descriptor_writer=(fun fd->log("descriptor-writer:"^string_of_int fd);{name="fd"^string_of_int fd;write=(fun text->(get fd).output.write text)});
   buffer_writer=(fun(id,b)->log("buffer-writer:"^string_of_int id);{name="buffer"^string_of_int id;write=(fun text->log("write-buffer:"^string_of_int id^":"^text);Buffer.add_string b text;Lwt.return_unit)});
   stdin=(fun()->io"outer-stdin"(fun()->"OUTER\n"));
   read_file=(fun path->io("read-file:"^path)(fun()->if path="read-error"then Error"read failure"else match Hashtbl.find_opt files path with Some text->Ok text|None->Error"missing"));
   write_file=(fun append path text->io(Printf.sprintf"write-file:%b:%s:%s"append path text)(fun()->if String.starts_with~prefix:"write-vfs"path then raise(Vfs 5);
    Hashtbl.replace files path((if append then Option.value~default:""(Hashtbl.find_opt files path)else"")^text);if kind>=2 then log"file-written"));
   present=(fun path->log("present:"^path);Hashtbl.mem files path);
   parent=(fun path->log("parent:"^path);if String.starts_with~prefix:"missing/"path then raise(Vfs 2));is_vfs_error=(function Vfs _->true|_->false);
   slot=(fun slot->log"slot"; !slot);encode=(fun text->log("encode:"^text);text);
   read_descriptor=(fun fd count->log(Printf.sprintf"read-fd:%d:%d"fd count);(get fd).read count);
   append=(fun(id,b)text->log("append:"^string_of_int id^":"^text);Buffer.add_string b text);
   contents=(fun(id,b)->log("contents:"^string_of_int id);Buffer.contents b);
   contains=(fun text delimiter->log("contains:"^string_of_int(Char.code delimiter));String.contains text delimiter);
   read_channel=(fun read->log"read-channel";incr next_channel;{id= !next_channel;input_id= !next_channel;read;output=null});
   report=(fun text->io("report:"^text)(fun()->Buffer.add_string output("report="^text^";")));
   body=(fun source out err->log("body:"^out.name^":"^err.name);world.bodies<-world.bodies+1;world.source<-Some source;
    let action()=out.write"O">>=fun()->err.write"E">>=fun()->
      (if body_mode=1 then source()>>=fun a->source()>|=fun b->a^"|"^b
       else if body_mode=2 then(get 0).read 2>>=fun a->(get 0).read 3>>=fun b->(get 9).read 2>|=fun c->a^"|"^b^"|"^c
       else if body_mode=7 then(get 0).read(-1)
       else Lwt.return"")>>=fun text->out.write text>|=fun()->7
    in
    if body_mode=3 then Lwt.fail(Failure"body failed")else if body_mode=4 then raise(Failure"body threw")
    else if body_mode=5 then let p,w=Lwt.wait()in Queue.add(fun()->Lwt.wakeup_exn w(Failure"body rejected"))pending;p
    else if body_mode=6 then fst(Lwt.task())else (if body_mode=8 then(world.piped<-not world.piped;put 99 (get 0);put 3 closed);action()));
  }in world,effects
 let snapshot world result=
  let status=match result with`Thrown error->"Throw:"^Printexc.to_string error|`Promise p->match Lwt.state p with
   Lwt.Return status->"Return:"^string_of_int status|Lwt.Fail error->"Fail:"^Printexc.to_string error|Lwt.Sleep->"Sleep"in
  status,world.piped,world.channels==world.initial,List.map(fun(fd,c)->fd,c.id,c.input_id,c.output.name)world.channels,
   Hashtbl.to_seq world.files|>List.of_seq|>List.sort compare,
   List.rev !(world.events),List.map(fun(id,b)->id,Buffer.contents b)!(world.buffers),Buffer.contents world.output,world.bodies,
   Hashtbl.to_seq world.counts|>List.of_seq|>List.sort compare,Queue.length world.pending
 let observe world start=
  let result=try`Promise(Lwt.with_value context(Some 777)start)with error->`Thrown error in
  let states=ref[snapshot world result]in
  while not(Queue.is_empty world.pending)do
   let resolve=Queue.take world.pending in
   (try Lwt.with_value context(Some 999)resolve with error->world.events:=("resolver-error:"^Printexc.to_string error)::!(world.events));
   states:=snapshot world result::!states
  done;
  (match result with`Promise p when Lwt.state p=Lwt.Sleep->Lwt.cancel p;states:=snapshot world result::!states|_->());
  List.rev !states
 let checked=ref 0
 let check ?(mode=0)?(body_mode=0)?fault?(kind=0)?(piped=false)?(vfs=false) ~persist ~delimiter tokens=
  incr checked;
  let slots=List.filter_map(function S.Heredoc slot->Some slot|_->None)tokens in
  let original=List.map(fun slot-> !slot)slots in
  let old,oe=make~mode~body_mode~fault~kind~piped~vfs slots in
  let expected=observe old(fun()->O.redirect oe~persist~delimiter tokens)in
  List.iter2(fun slot value->slot:=value)slots original;
  let fresh,ne=make~mode~body_mode~fault~kind~piped~vfs slots in
  let actual=observe fresh(fun()->native_redirect ne~persist~delimiter tokens)in
  if expected<>actual then failwith(Printf.sprintf"post mismatch case=%d mode=%d body=%d fault=%s old=%s new=%s"!checked mode body_mode
   (match fault with None->"none"|Some n->string_of_int n)(Marshal.to_string expected[]|>String.escaped)(Marshal.to_string actual[]|>String.escaped))
end

let ()=
 let h1=ref"H\n"and h2=ref"other"in
 let fixtures=[[];
  [S.Redir">";S.W"out"];
  [S.Redir">>";S.W"existing";S.Redir"2>&";S.W"1"];
  [S.Redir"3>&";S.W"1";S.Redir">";S.W"out";S.Redir"2>&";S.W"3"];
  [S.Redir"9<&";S.W"0";S.Redir"0<";S.W"in"];
  [S.Redir"9<&";S.W"0";S.Redir"0<";S.W"dynamic"];
  [S.Redir"<";S.W"in";S.Redir">";S.W"out"];
  [S.Redir"<";S.W"existing";S.Redir">";S.W"existing"];
  [S.Redir"<";S.W"read-error"];
  [S.Redir"2>&";S.W"3"];
  [S.Redir"<";S.W"missing";S.Redir">";S.W"out"];
  [S.Redir"<";S.W"missing";S.Redir">";S.W"missing/out"];
  [S.Redir">";S.W"missing/out"];
  [S.Redir">";S.W"write-vfs-out"];
  [S.Redir"<<<";S.W"join"];
  [S.Redir"<&";S.W"0"];
  [S.Heredoc h1];[S.Heredoc h1;S.W"\001H\002"];
  [S.Redir"<";S.W"in";S.Heredoc h2;S.Redir">";S.W"out"];
  [S.Redir"3>&";S.W"-";S.Redir"4>&";S.W"3";S.Redir"2>&";S.W"4"];
  [S.Redir"&>";S.W"out";S.Redir">>";S.W"other";S.Redir"2>";S.W"out"]]
 in
 List.iter(fun tokens->List.iter(fun persist->List.iter(fun delimiter->List.iter(fun body_mode->List.iter(fun mode->
  Full.check~mode~body_mode~persist~delimiter tokens
  )[0;1;2;3;4;5])[0;1;2;3;4;5;6;7;8])[None;Some '\n';Some '\000'])[false;true])fixtures;
 List.iter(fun tokens->List.iter(fun kind->for fault=0 to 70 do List.iter(fun mode->
  Full.check~mode~body_mode:1~kind~fault~persist:true~delimiter:(Some '\n')tokens
 )[0;1]done)[0;1;2;3])fixtures;
 let random=Random.State.make[|2026;11;23|]in
 let operators=[">";">>";"2>";"2>&";"3>&";"9<&";"<";"<<<";"<&"]and words=["out";"in";"existing";"missing";"missing/out";"dynamic";"1";"2";"3";"-";"0"]in
 for _=1 to 3000 do
  let tokens=List.concat(List.init(Random.State.int random 6)(fun _->[S.Redir(List.nth operators(Random.State.int random(List.length operators)));S.W(List.nth words(Random.State.int random(List.length words)))]))in
  Full.check~mode:(Random.State.int random 2)~body_mode:(Random.State.int random 9)~piped:(Random.State.bool random)~persist:(Random.State.bool random)~delimiter:None tokens
 done;
 Printf.printf"shell redirection orchestration: %d values/states/ordered primitive effects/async phases passed\n%!"!(Full.checked)

let ()=
 let tested=ref 0 in
 let old native count text=
  let count=min count(max 0(String.length text-native.A.get_offset()))in
  let chunk=native.A.substring text(native.A.get_offset())count in
  native.A.put_offset(native.A.get_offset()+count);chunk
 in
 let check text initial count mutation fault mapped=
  incr tested;
  let run operation=
   let offset=ref initial and events=ref[]and remaining=ref fault in
   let log event=events:=event::!events;match !remaining with None->()|Some 0->failwith"slice primitive fault"|Some n->remaining:=Some(n-1)in
   let native={A.get_offset=(fun()->log("get:"^string_of_int !offset);let value= !offset in if mutation=2 then incr offset;value);
    put_offset=(fun value->log("put:"^string_of_int value);offset:=value);
    substring=(fun text start count->log(Printf.sprintf"substring:%d:%d"start count);if mutation=1 then offset:= !offset+7;String.sub text start count)}in
   let result=if mapped then
     let p=Lwt.return text>|=fun text->operation native count text in
     (match Lwt.state p with Lwt.Return text->`Return text|Lwt.Fail e->`Fail(Printexc.to_string e)|Lwt.Sleep->`Sleep)
    else try`Return(operation native count text)with e->`Throw(Printexc.to_string e)in
   result,!offset,List.rev !events
  in
  let expected=run old and actual=run(fun native count text->A.run_slice native(P.persistent_slice Fun.id count text))in
  if expected<>actual then failwith"persistent slice result/offset/effect order differed"
 in
 List.iter(fun text->List.iter(fun offset->List.iter(fun count->List.iter(fun mutation->List.iter(fun mapped->
  check text offset count mutation None mapped;
  for fault=0 to 5 do check text offset count mutation(Some fault)mapped done
 )[false;true])[0;1;2])[min_int;-1;0;1;2;3;8;max_int])[min_int;-1;0;1;3;4;max_int])["";"abc";"a\000b"];
 Printf.printf"shell redirection persistent slices: %d results/offsets/effect-prefix/map-boundary comparisons passed\n%!"!tested

let ()=
 let tokens=[S.Redir"9<&";S.W"0";S.Redir"0<";S.W"dynamic"]in
 let run engine persist=
  let world,effects=Full.make~mode:0~body_mode:0~fault:None~kind:0~piped:false~vfs:false[]in
  let before=Full.observe world(fun()->engine effects~persist~delimiter:None tokens)in
  if List.exists(fun event->String.contains event ':' && String.ends_with~suffix:"read-file:in1"event)!(world.Full.events)then failwith"persistent file read was not lazy";
  let follow()=
   let channel=List.assoc 0 world.Full.channels in
   channel.Full.read 2>>=fun a->channel.Full.read 3>>=fun b->channel.Full.read 2>|=fun c->
   Buffer.add_string world.Full.output("follow="^a^"|"^b^"|"^c);0
  in before,Full.observe world follow
 in
 List.iter(fun persist->if run O.redirect persist<>run native_redirect persist then failwith"persistent input after-return lazy data/offsets differed")[false;true];
 List.iter(fun engine->
  let world,effects=Full.make~mode:0~body_mode:0~fault:None~kind:0~piped:false~vfs:false[]in
  ignore(Full.observe world(fun()->engine effects~persist:false~delimiter:None[]));
  match world.Full.source with Some source when source==effects.A.stdin->()|_->failwith"outer stdin closure identity changed"
 )[O.redirect;native_redirect];
 Printf.printf"shell redirection: after-return lazy persistent input/offsets and outer stdin identity passed\n%!"

let ()=
 let output=Buffer.create 32 and errors=Buffer.create 32 and original=ref"OLD\n"in
 Vfs.root.Vfs.kind<-Vfs.Dir(Hashtbl.create 8);
 Vfs.add Vfs.root"in"(Vfs.new_file"a\nb\n");
 let read fd count=if fd<>0 then Lwt.return""else
  let n=min count(String.length !original)in let chunk=String.sub !original 0 n in original:=String.sub !original n(String.length !original-n);Lwt.return chunk in
 let write fd text=Buffer.add_string(if fd=2 then errors else output)text;Lwt.return_unit in
 let io=Shell.make_io~read~write~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()in
 let script="exec 9<&0 0</in; IFS= read -r first <&0; IFS= read -r second <&0; IFS= read -r old <&9; printf '%s:%s:%s' \"$first\" \"$second\" \"$old\""in
 let status=Lwt_main.run(Shell.run io["sh";"-c";script])in
 if status<>0 || Buffer.contents output<>"a:b:OLD" || Buffer.contents errors<>""then failwith"production persistent-input offsets or saved alias identity changed";
 let direct=Shell.make_io~read~write~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()in
 let out={Shell.o=(fun text->write 1 text);e=(fun text->write 2 text)}in
 let status=Lwt_main.run(Shell.run_script direct "printf ignored </missing >/missing/out"~stdin:Cmd.no_input out)in
 if status<>1 || not direct.Shell.piped || direct.Shell.channels<>[]then failwith"production missing-parent restoration precedence changed";
 Printf.printf"shell redirection: production persistent stdin, saved descriptor alias and missing-parent restoration passed\n%!"

let ()=
 let _,effects=Full.make~mode:0~body_mode:0~fault:None~kind:0~piped:false~vfs:false[]in
 let words=ref["prefix";"before"]and paths=ref[]and joins=ref 0 in
 let effects={effects with A.read_file=(fun path->paths:=path::!paths;Lwt.return(Ok path))}in
 let channel=A.persistent_channel effects(fun()->incr joins;P.words_path !words)in
 if !joins<>0 || !paths<>[]then failwith"unused persistent channel allocated its path";
 words:=["prefix";"after"];
 let first=Lwt_main.run(channel.Full.read 4)and second=Lwt_main.run(channel.Full.read 100)in
 if first^second<>"prefix after" || !joins<>1 || !paths<>["prefix after"]then failwith"after-return persistent path was not joined lazily once";
 let joins=ref 0 in
 let never=A.persistent_channel effects(fun()->incr joins;raise(Invalid_argument"simulated path allocation failure"))in
 if !joins<>0 then failwith"unused persistent path failure was evaluated";
 List.iter(fun()->
  let error=try ignore(never.Full.read 1);None with error->Some(Printexc.to_string error)in
  if error<>Some"Invalid_argument(\"simulated path allocation failure\")"then failwith"lazy path failure moved across its native call boundary"
 )[();()];
 if !joins<>1 then failwith"lazy path failure was not memoized";
 let bytes=Bytes.of_string"before"in
 let words=["prefix";Bytes.unsafe_to_string bytes]in
 let channel=A.persistent_channel effects(fun()->P.words_path words)in
 Bytes.blit_string"AFTER!"0 bytes 0 6;
 let observed=Lwt_main.run(channel.Full.read 100)in
 if observed<>"prefix AFTER!"then failwith"path words were copied before lazy construction";
 Printf.printf"shell redirection: unused/after-return path construction, allocation failure memoization and word identity passed\n%!"

let ()=
 let _,base=Full.make~mode:0~body_mode:0~fault:None~kind:0~piped:false~vfs:false[]in
 let bytes=Bytes.of_string"abc"and reads=ref 0 and order=ref[]in
 let payload=Bytes.unsafe_to_string bytes in
 let effects={base with
  A.read_descriptor=(fun _ requested->incr reads;if requested<>1 || !reads<>1 then failwith"delimiter was checked against pre-append bytes";Lwt.return payload);
  append=(fun(_,buffer)text->order:= !order@["append"];Buffer.add_string buffer text;Bytes.set bytes 0 '\n');
  contains=(fun text delimiter->order:= !order@["contains"];String.contains text delimiter);
 }in
 let result=Lwt_main.run(A.run_read effects(P.Read_buffer(0,Some '\n')))in
 if result<>"abc" || !order<>["append";"contains"]then failwith"append/delimiter order or buffer snapshot changed";
 List.iter(fun bytes->
  let pid=Unix.create_process Sys.executable_name[|Sys.executable_name;"--heap-read";string_of_int bytes|]Unix.stdin Unix.stdout Unix.stderr in
  let rec wait()=try snd(Unix.waitpid[]pid)with Unix.Unix_error(Unix.EINTR,_,_)->wait()in
  match wait()with Unix.WEXITED 0->()|_->failwith"descriptor large heap probe failed"
 )[16777216;67108864];
 Printf.printf"shell redirection: append-before-delimiter mutation and large over-returning readers passed\n%!"

module F=Ocaml_shell_redirection_adapter_reference
module R=Ocaml_persistent_channel_reference
let frozen_scan effects={F.view=effects.A.view;expand=effects.A.expand;buffer=effects.A.buffer;parse=effects.A.parse}
let frozen_effects effects={F.scanner=frozen_scan effects.A.scanner;
 channels=effects.A.channels;put_channels=effects.A.put_channels;piped=effects.A.piped;put_piped=effects.A.put_piped;
 channel=effects.A.channel;set_channel=effects.A.put_channel;closed=effects.A.closed;channel_output=effects.A.channel_output;
 stdout=effects.A.stdout;stderr=effects.A.stderr;null_writer=effects.A.null_writer;
 descriptor_writer=effects.A.descriptor_writer;buffer_writer=effects.A.buffer_writer;
 stdin=effects.A.stdin;read_file=effects.A.read_file;write_file=effects.A.write_file;
 present=effects.A.present;parent=effects.A.parent;is_vfs_error=effects.A.is_vfs_error;
 slot=effects.A.slot;encode=effects.A.encode;read_descriptor=effects.A.read_descriptor;
 append=effects.A.append;contents=effects.A.contents;contains=effects.A.contains;
 read_channel=effects.A.read_channel;report=effects.A.report;body=effects.A.body}
let persistent original effects path=if original then R.persistent_channel(frozen_effects effects)path else A.persistent_channel effects path
let lazy_cases=ref 0
let lazy_observe original mode counts=
 incr lazy_cases;
 let _,base=Full.make~mode:0~body_mode:0~fault:None~kind:0~piped:false~vfs:false[]in
 let error=Failure"exact persistent error"and paths=ref 0 and loads=ref 0 in
 let pending,wake=Lwt.task()in
 let data=match mode with 0->Lwt.return(Ok"abcdef")|2->Lwt.fail error|4->Lwt.cancel pending;pending|5->Lwt.return(Error"ignored")|_->pending in
 let effects={base with A.read_file=(fun _->incr loads;if mode=3 then raise error else data)}in
 let path()=incr paths;if mode=7 then raise error else"in"in
 let channel=persistent original effects path in
 if !paths<>0 || !loads<>0 then failwith"persistent construction forced a lazy provider";
 let classify=function
 |`Thrown actual->if actual!=error then failwith"persistent synchronous exception identity changed";`Thrown
 |`Promise promise->match Lwt.state promise with
   |Lwt.Return text->`Return text
   |Lwt.Fail actual when actual==error->`Failed
   |Lwt.Fail Lwt.Canceled->`Canceled
   |Lwt.Fail(Invalid_argument text)->`Invalid text
   |Lwt.Fail actual->failwith("unexpected persistent exception: "^Printexc.to_string actual)
   |Lwt.Sleep->`Pending
 in
 let read count=try`Promise(channel.Full.read count)with error->`Thrown error in
 let first=List.map read counts in
 let before=List.map classify first,!paths,!loads in
 (match mode with 1->Lwt.wakeup wake(Ok"abcdef")|6->Lwt.wakeup_exn wake error|8->(match first with`Promise promise::_->Lwt.cancel promise|_->assert false)|_->());
 let resolved=List.map classify first in
 let later=List.map(fun count->classify(read count))counts in
 before,resolved,later,!paths,!loads
let ()=
 List.iter(fun mode->List.iter(fun counts->
  let old=lazy_observe true mode counts and fresh=lazy_observe false mode counts in
  if old<>fresh then failwith(Printf.sprintf"persistent cache/offset/handler phases differed mode=%d"mode)
 )[[2;3;1];[-1;0;max_int;min_int]])[0;1;2;3;4;5;6;7;8];
 Printf.printf"shell redirection: %d lazy ready/pending/rejected/canceled/synchronous-error cases preserve offsets, signed counts and exact error identities\n%!"!lazy_cases

let weak_handles=ref(fun()->[||])
let weak_seen=ref[]
let weak value=let cell=Weak.create 1 in Weak.set cell 0(Some value);fun()->Weak.check cell 0
let weak_sample()=Gc.full_major();Gc.full_major();(!weak_handles)()
let weak_record phase=weak_seen:=(phase,weak_sample())::!weak_seen
let[@inline never] hold_primitive marker call ()=ignore(Sys.opaque_identity marker);call()
let[@inline never] weak_file marker promise path=
 weak_record"file";ignore(Sys.opaque_identity(marker,path));promise
let[@inline never] weak_path marker ()=
 weak_record"path";ignore(Sys.opaque_identity marker);"in"
let[@inline never] weak_persistent_construct original=
 let _,base=Full.make~mode:0~body_mode:0~fault:None~kind:0~piped:false~vfs:false[]in
 let unused=ref"unused provider"and file=ref"file provider"and path=ref"path provider"in
 let promise,wake=Lwt.task()in
 let roots=[weak unused;weak file;weak path]in
 weak_handles:=(fun()->Array.of_list(List.map(fun check->check())roots));
 let effects={base with A.channels=hold_primitive unused base.A.channels;read_file=weak_file file promise}in
 let channel=persistent original effects(weak_path path)in
 channel,wake
let weak_persistent_observe original finish=
 weak_seen:=[];let channel,wake=weak_persistent_construct original in
 let unforced=weak_sample()in
 let first=channel.Full.read 2 and second=channel.Full.read 3 in
 let pending=weak_sample()in
 if finish then Lwt.wakeup wake(Ok"abcdef")else Lwt.cancel first;
 let terminal=weak_sample()in
 ignore(Sys.opaque_identity(channel,first,second,wake));unforced,List.rev !weak_seen,pending,terminal
let ()=
 List.iter(fun finish->
  let old=weak_persistent_observe true finish and fresh=weak_persistent_observe false finish in
  if old<>fresh then begin
   let flags a=String.concat"/"(Array.to_list(Array.map string_of_bool a))in
   let show(before,rows,pending,terminal)=flags before^" observed="^String.concat","(List.map(fun(name,row)->name^":"^flags row)rows)^" pending="^flags pending^" terminal="^flags terminal in
   Printf.eprintf"persistent Weak finish=%b old=%s Source=%s\n%!"finish(show old)(show fresh);
   failwith"persistent provider/path/unused-context lifetimes changed"
  end;
  let unforced,rows,pending,terminal=old in
  if unforced<>[|true;true;true|]||List.map fst rows<>["path";"file"]||Array.exists Fun.id pending||Array.exists Fun.id terminal then
   failwith"persistent Weak oracle lost lazy retention/release sensitivity"
 )[false;true];
 Printf.printf"shell redirection: persistent path/file/unused-provider Weak lifetimes match through unforced/force/pending/finish/cancel phases\n%!"
let[@inline never] terminal_file marker promise path=
 weak_record"file";ignore(Sys.opaque_identity(marker,path));promise
let[@inline never] terminal_contents marker value=
 weak_record"contents";ignore(Sys.opaque_identity(marker,value));"contents"
let[@inline never] terminal_report marker promise text=
 weak_record"report";ignore(Sys.opaque_identity(marker,text));promise
let[@inline never] terminal_write marker promise append path text=
 weak_record"write";ignore(Sys.opaque_identity(marker,append,path,text));promise
let[@inline never] terminal_writer marker writer value=
 weak_record"writer";ignore(Sys.opaque_identity(marker,value));writer
let terminal_setup()=
 let _,base=Full.make~mode:0~body_mode:0~fault:None~kind:0~piped:false~vfs:false[]in
 let unused=ref"unused"and provider=ref"provider"in
 let text=String.make 65536 'p'and value=999,Buffer.create 64 in
 let data,_=Lwt.task()and output,_=Lwt.task()in
 let roots=[weak unused;weak provider;weak text;weak value]in
 weak_handles:=(fun()->Array.of_list(List.map(fun check->check())roots));
 let effects={base with A.channels=hold_primitive unused base.A.channels;
  read_file=terminal_file provider data;contents=terminal_contents provider;
  report=terminal_report provider output;write_file=terminal_write provider output;
  descriptor_writer=terminal_writer provider(base.A.stdout());buffer_writer=terminal_writer provider(base.A.stdout())}in
 effects,text,value
let[@inline never] terminal_read original branch=
 let effects,text,value=terminal_setup()in
 let action=if branch=0 then P.Read_file text else P.Read_contents value in
 if original then F.run_read(frozen_effects effects)action else A.run_read effects action
let[@inline never] terminal_post original branch=
 let effects,text,value=terminal_setup()in
 let action=match branch with
 |0->P.Post_report(text,7)
 |1->P.Post_flush_file(text,false,value,P.Post_done 7)
 |_->P.Post_precreate_file(text,P.Post_done 7)in
 if original then F.execute_post(frozen_effects effects)action else A.execute_post effects action
let[@inline never] terminal_precreate original ()=
 let effects,text,_=terminal_setup()in
 if original then F.precreate(frozen_effects effects)(P.Precreate_write text)else A.precreate effects(P.Precreate_write text)
let[@inline never] terminal_writer_call original branch=
 let effects,_,value=terminal_setup()in
 let sink,files=if branch=0 then P.Sink_descriptor 9,[]else P.Sink_file"file",["file",(false,value)]in
 if original then F.writer(frozen_effects effects)sink files else A.writer effects sink files
let terminal_observe construct original branch=
 weak_seen:=[];let promise=construct original branch in
 let pending=weak_sample()in Lwt.cancel promise;let terminal=weak_sample()in
 ignore(Sys.opaque_identity promise);List.rev !weak_seen,pending,terminal
let weak_compare label old fresh=
 if old<>fresh then begin
  let flags a=String.concat"/"(Array.to_list(Array.map string_of_bool a))in
  let show(rows,pending,terminal)=String.concat","(List.map(fun(name,row)->name^":"^flags row)rows)^" pending="^flags pending^" terminal="^flags terminal in
  Printf.eprintf"terminal Weak %s old=%s Source=%s\n%!"label(show old)(show fresh);
  failwith"redirection terminal provider/argument/frame lifetime changed"
 end;
 let rows,_,terminal=old in
 let expected=match label with"read0"->["file"]|"read1"->["contents"]|"post0"->["report"]|"post1"->["contents";"write"]|"post2"|"precreate"->["write"]|_->["writer"]in
 if List.map fst rows<>expected||not(List.for_all(fun(_,row)->row.(1))rows)||Array.exists Fun.id terminal then begin
  Printf.eprintf"terminal sensitivity %s rows=%d terminal=%s\n%!"label(List.length rows)(String.concat"/"(Array.to_list(Array.map string_of_bool terminal)));
  failwith"terminal Weak oracle lost provider/terminal sensitivity"end
let ()=
 List.iter(fun branch->weak_compare("read"^string_of_int branch)(terminal_observe terminal_read true branch)(terminal_observe terminal_read false branch))[0;1];
 List.iter(fun branch->weak_compare("post"^string_of_int branch)(terminal_observe terminal_post true branch)(terminal_observe terminal_post false branch))[0;1;2];
 weak_compare"precreate"(terminal_observe terminal_precreate true())(terminal_observe terminal_precreate false());
 List.iter(fun branch->
  let observe original=weak_seen:=[];let writer=terminal_writer_call original branch in let after=weak_sample()in ignore(Sys.opaque_identity writer);List.rev !weak_seen,after,after in
  weak_compare("writer"^string_of_int branch)(observe true)(observe false)
 )[0;1];
 Printf.printf"shell redirection: terminal file/contents/report/precreate/flush/descriptor-writer/buffer-writer Weak phases match each backend\n%!"
let reentrant_lazy_observe original cancel=
 let _,base=Full.make~mode:0~body_mode:0~fault:None~kind:0~piped:false~vfs:false[]in
 let bytes=Bytes.of_string"abcdef"and calls=ref 0 and path_calls=ref 0 and nested=ref[]in
 let data,wake=Lwt.task()in
 let read=ref(fun _->assert false)in
 let effects={base with A.read_file=(fun _->incr calls;data)}in
 let path()=
  incr path_calls;
  let recursive=try ignore(!read 1);false with Lazy.Undefined->true in
  if not recursive then failwith"recursive lazy read did not preserve Lazy.Undefined";
  if cancel then Lwt.cancel data;
  "in"
 in
 let channel=persistent original effects path in read:=channel.Full.read;
 let first=channel.Full.read 2 in
 let mapped=first>|=fun value->nested:=Lwt.state(channel.Full.read 1)::!nested;value in
 let second=channel.Full.read 3 in
 Bytes.blit_string"ABCDEF"0 bytes 0 6;
 if not cancel then Lwt.wakeup wake(Ok(Bytes.unsafe_to_string bytes));
 let state promise=match Lwt.state promise with Lwt.Return text->`Return text|Lwt.Fail Lwt.Canceled->`Canceled|_->failwith"reentrant lazy fixture did not resolve"in
 let nested=List.map(function Lwt.Return text->`Return text|Lwt.Fail Lwt.Canceled->`Canceled|_->failwith"nested lazy fixture stayed pending")!nested in
 state first,state mapped,state second,nested,!calls,!path_calls
let ()=
 List.iter(fun cancel->
  let old=reentrant_lazy_observe true cancel and fresh=reentrant_lazy_observe false cancel in
  if old<>fresh then failwith"lazy recursive-force/mutation/pending-map/cancel ordering changed";
  let _,_,_,_,loads,paths=old in if loads<>1||paths<>1 then failwith"reentrant lazy fixture lost one-load sensitivity"
 )[false;true];
 Printf.printf"shell redirection: recursive-force errors, mutable payloads, pending-map reentry and cancellation retain exact lazy/count ordering\n%!"
let ()=
 let _,base=Full.make~mode:0~body_mode:0~fault:None~kind:0~piped:false~vfs:false[]in
 List.iter(fun original->
  let run effects action=if original then F.precreate(frozen_effects effects)action else A.precreate effects action in
  let error=Failure"same precreate error"and handler_error=Failure"same classifier error"in
  List.iter(fun mode->
   let calls=ref 0 and pending,wake=Lwt.task()in
   let failed=Lwt.fail error in
   let effects={base with A.write_file=(fun _ _ _->if mode<2||mode=4 then raise error else if mode=2 then failed else pending);
    is_vfs_error=(fun actual->incr calls;if actual!=error then failwith"precreate classifier error identity changed";if mode=4 then raise handler_error else mode=1);
    present=(fun _->raise error)}in
   if mode=2||mode=3 then begin
    let actual=run effects(P.Precreate_write"path")in
    if actual!=(if mode=2 then failed else pending)|| !calls<>0 then failwith"precreate classified or wrapped a returned promise";
    if mode=3 then Lwt.wakeup_exn wake error;
    (match Lwt.state actual with Lwt.Fail actual when actual==error->()|_->failwith"precreate promise error identity changed")
   end else if mode=1 then begin
    (match Lwt.state(run effects(P.Precreate_write"path"))with Lwt.Return()->()|_->failwith"precreate did not suppress synchronous filesystem error");
    if !calls<>1 then failwith"precreate classified synchronous error more than once"
   end else begin
    let expected=if mode=4 then handler_error else error in
    let action=if mode=5 then P.precreate_start"path"else P.Precreate_write"path"in
    let same=try ignore(run effects action);false with actual->actual==expected in
    if not same || !calls<>(if mode=5 then 0 else 1)then failwith"precreate invocation-only catch or rethrow identity changed"
   end
  )[0;1;2;3;4;5];
  let same=try ignore(if original then F.writer(frozen_effects base)(P.Sink_file"missing")[]else A.writer base(P.Sink_file"missing")[]);false with error->error==Not_found in
  if not same then failwith"missing writer changed native Not_found identity"
 )[true;false];
 Printf.printf"shell redirection: precreate invocation-only catches preserve failed/pending promise identity, classifier timing, rethrows and native Not_found\n%!"
