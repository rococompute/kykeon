open Lwt.Infix
module P=Shell_read
module A=Shell_read_adapter
let checked_run (ops : (_,_) A.effects) =
 Shell_read.run {
  io_strings=ops.strings;consumable=ops.consumable;get_cache=ops.get_cache;
  put_cache=ops.put_cache;stdin=ops.stdin;make_buffer=ops.buffer;iter=ops.iter;
  append=ops.append;contents=ops.contents;environment=ops.environment;set=ops.set
 }
module O=Ocaml_shell_read_reference
let ()=if Array.length Sys.argv=3 && (Sys.argv.(1)="--heap-read"||Sys.argv.(1)="--heap-span")then begin
 let size=int_of_string Sys.argv.(2)in let text=String.make size 'x'and result=ref None in
 let effects={A.strings=Shell_read_native.strings;consumable=(fun()->None);get_cache=(fun _->None);put_cache=(fun _ _->());stdin=(fun()->Lwt.return text);
  buffer=Buffer.create;iter=String.iter;append=Buffer.add_char;contents=Buffer.contents;environment=(fun()->[]);set=(fun _ value->if !result=None then result:=Some value)}in
 Gc.full_major();let before=Gc.allocated_bytes()in let arguments=if Sys.argv.(1)="--heap-span"then["-r";"first";"rest"]else["value"]in let status=Lwt_main.run(checked_run effects arguments)in
 let allocated=Gc.allocated_bytes()-.before in
 if status<>1 || !result<>Some text || allocated>float_of_int((if Sys.argv.(1)="--heap-span"then 2 else 6)*size+1048576)then failwith"read allocated per-byte lists or changed large record";
 Printf.printf"read heap probe: kind=%s bytes=%d allocated=%.0f\n%!"Sys.argv.(1)size allocated;exit 0
end
let[@inline never] pending_provider engine registered=
 let marker=Bytes.make(1024*1024)'a'in let weak=Weak.create 1 in Weak.set weak 0(Some marker);
 let pending,resolver=Lwt.wait()in
 let stdin()=if Bytes.length(Sys.opaque_identity marker)=1024*1024 then pending else Lwt.return"bad"in
 if registered then O.raw_consumable:=(stdin,ref None)::!(O.raw_consumable);
 let io:O.raw_io={env=[]}in let promise=engine io~stdin["-r";"value"]in weak,promise,resolver,io
let provider_retention ()=
 let source io~stdin args=
  let effects={A.strings=Shell_read_native.strings;consumable=(fun()->List.assq_opt stdin !(O.raw_consumable));get_cache=(fun state-> !state);put_cache=(fun state value->state:=value);stdin;
   buffer=Buffer.create;iter=String.iter;append=Buffer.add_char;contents=Buffer.contents;environment=(fun()->io.O.env);set=(O.raw_set_var io)}in checked_run effects args in
 List.iter(fun registered->
  O.raw_consumable:=[];
  let old,op,ow,oi=pending_provider O.raw_native registered and fresh,np,nw,ni=pending_provider source registered in
  Gc.full_major();Gc.full_major();
  if not(Lwt.is_sleeping op && Lwt.is_sleeping np) || Weak.check old 0<>registered || Weak.check fresh 0<>registered then failwith"pending read provider lifetime differs from raw original";
  O.raw_consumable:=[];Gc.full_major();Gc.full_major();
  if Weak.check old 0 || Weak.check fresh 0 then failwith"read retained provider after registry release";
  Lwt.wakeup ow"value\n";Lwt.wakeup nw"value\n";Gc.full_major();Gc.full_major();
  if Weak.check old 0 || Weak.check fresh 0 || oi.O.env<>ni.O.env then failwith"provider release changed resolved state"
 )[false;true];
 Printf.printf"shell read: raw-original pending provider release, intentional registry retention and post-resolution state matched\n%!"

let ()=if Array.length Sys.argv=2 && Sys.argv.(1)="--provider-retention"then(provider_retention();exit 0)

exception Native_error of int
let context=Lwt.new_key()
type world={mutable env:(string*string)list;cache:string option ref;input:Bytes.t;ifs:Bytes.t option;
 events:string list ref;pending:(unit->unit)Queue.t;buffers:(int*Buffer.t)list ref;mutable sets:int}
let make ~mode ~fault ~kind ~mutation ~cache ~ifs text=
 let input=Bytes.of_string text and ifs=Option.map Bytes.of_string ifs in
 let text=Bytes.unsafe_to_string input and environment=match ifs with None->["old","before"]|Some bytes->["IFS",Bytes.unsafe_to_string bytes;"old","before"]in
 let state=ref(if cache=2 then Some text else None)and events=ref[]and remaining=ref fault and pending=Queue.create()and buffers=ref[]and serial=ref 0 in
 let world={env=environment;cache=state;input;ifs;events;pending;buffers;sets=0}in
 let failure()=if kind mod 3=0 then Failure"read primitive fault"else if kind mod 3=1 then Invalid_argument"read primitive fault"else Native_error 5 in
 let log event=events:=(Printf.sprintf"%d:%s"(Option.value~default:(-1)(Lwt.get context))event)::!events;
  match !remaining with None->()|Some 0->raise(failure())|Some n->remaining:=Some(n-1)in
 let after event=if kind>=3 then log(event^":written")in
 let seen_line=ref None and changed=ref false in
 let identify buffer=fst(List.find(fun(_,known)->known==buffer)!buffers)in
 let native=Shell_read_native.strings in
 let strings={native with
  P.native_length=(fun text->log("length:"^text);seen_line:=Some text;native.P.native_length text);
  native_at=(fun text index->log(Printf.sprintf"at:%d:%s"index text);native.P.native_at text index);
  native_sub=(fun text start count->log(Printf.sprintf"sub:%d:%d:%s"start count text);seen_line:=Some text;native.P.native_sub text start count);
  native_drop=(fun count text->log(Printf.sprintf"drop:%d:%s"count text);let remaining=native.P.native_drop count text in if mutation=10 && String.length text>0 then Bytes.set(Bytes.unsafe_of_string text)0 'X';remaining);
  native_contains=(fun text c->log("contains:"^text^":"^string_of_int(Char.code c));let found=native.P.native_contains text c in
   (match world.ifs with Some bytes when mutation=6 && Bytes.unsafe_to_string bytes==text && not !changed->changed:=true;Bytes.fill bytes 0(Bytes.length bytes)':'|_->());found);
  native_index=(fun text c->log("index:"^text^":"^string_of_int(Char.code c));native.P.native_index text c);
  native_parse=(fun text->log("parse:"^text);if mutation=9 then world.env<-("IFS","|")::List.remove_assoc"IFS"world.env;native.P.native_parse text);
 }in
 let effects={A.strings;
  consumable=(fun()->log"consumable";if cache=0 then None else Some state);
  get_cache=(fun handle->if handle!=state then failwith"cache handle identity changed";log"get-cache";let old= !handle in if mutation=7 then handle:=Some"getter-mutated";old);
  put_cache=(fun handle value->if handle!=state then failwith"cache store handle identity changed";log("put-cache:"^Option.value~default:"none"value);handle:=value;if mutation=2 then world.env<-("IFS","")::List.remove_assoc"IFS"world.env;if mutation=8 then raise(Native_error 11);after"put-cache");
  stdin=(fun()->log"stdin";let action()=if mutation=1 then world.env<-("IFS","|")::List.remove_assoc"IFS"world.env;text in
   match mode with 0->Lwt.return(action())|1->let p,w=Lwt.wait()in Queue.add(fun()->try Lwt.wakeup w(action())with error->Lwt.wakeup_exn w error)pending;p
   |2->Lwt.fail(Failure"stdin rejected")|3->raise(Failure"stdin threw")|4->let p,w=Lwt.wait()in Queue.add(fun()->Lwt.wakeup_exn w(Failure"stdin rejected"))pending;p|_->Lwt.fail Lwt.Canceled);
  buffer=(fun size->log("buffer:"^string_of_int size);incr serial;let buffer=Buffer.create size in buffers:=(!serial,buffer)::!buffers;after"buffer";buffer);
  iter=String.iter;
  append=(fun buffer c->log("append:"^string_of_int(identify buffer)^":"^string_of_int(Char.code c));Buffer.add_char buffer c;
   (match !seen_line with Some text when mutation=5 && not !changed && String.length text>1->changed:=true;Bytes.set(Bytes.unsafe_of_string text)(String.length text-1)'Z'|_->());after"append");
  contents=(fun buffer->log("contents:"^string_of_int(identify buffer));Buffer.contents buffer);
  environment=(fun()->log"environment";world.env);
  set=(fun name value->log("set:"^name^":"^value);world.env<-(name,value)::List.remove_assoc name world.env;world.sets<-world.sets+1;
   if world.sets=1 then begin
    (match world.ifs with Some bytes when mutation=3->Bytes.fill bytes 0(Bytes.length bytes)':'|_->());
    if mutation=4 then world.env<-("IFS",":")::List.remove_assoc"IFS"world.env;
    (match !seen_line with Some text when mutation=11 && String.length text>0->Bytes.fill(Bytes.unsafe_of_string text)0(String.length text)'z'|_->())
   end;after"set");
 }in world,effects
let snapshot world result=
 let outcome=match result with`Thrown error->"Throw:"^Printexc.to_string error|`Promise p->match Lwt.state p with Lwt.Return status->"Return:"^string_of_int status|Lwt.Fail error->"Fail:"^Printexc.to_string error|Lwt.Sleep->"Sleep"in
 outcome,world.env,!(world.cache),Bytes.to_string world.input,Option.map Bytes.to_string world.ifs,world.sets,List.rev !(world.events),List.map(fun(id,buffer)->id,Buffer.contents buffer)!(world.buffers),Queue.length world.pending
let observe world start=
 let result=try`Promise(Lwt.with_value context(Some 777)start)with error->`Thrown error in
 let states=ref[snapshot world result]in
 while not(Queue.is_empty world.pending)do let resolve=Queue.take world.pending in
  (try Lwt.with_value context(Some 999)resolve with error->world.events:=("resolver:"^Printexc.to_string error)::!(world.events));states:=snapshot world result::!states done;
 List.rev !states
let checked=ref 0
let check ?(mode=0)?fault?(kind=0)?(mutation=0)?(cache=0)?ifs args text=
 incr checked;
 let old,oe=make~mode~fault~kind~mutation~cache~ifs text and fresh,ne=make~mode~fault~kind~mutation~cache~ifs text in
 let expected=observe old(fun()->O.run oe args)and actual=observe fresh(fun()->checked_run ne args)in
 if expected<>actual then failwith(Printf.sprintf"read mismatch #%d mode=%d cache=%d fault=%s kind=%d mutation=%d args=%s text=%S ifs=%s old=%s new=%s"!checked mode cache(match fault with None->"none"|Some n->string_of_int n)kind mutation(String.concat"|"args)text(Option.value~default:"default"ifs)(Marshal.to_string expected[]|>String.escaped)(Marshal.to_string actual[]|>String.escaped))
let ()=
 let arguments=[[];["value"];["a";"b";"c"];["-r";"a";"b"];["-d";"|";"a";"b"];["-d";"";"a";"b"];
  ["-n";"0";"value"];["-n";"2";"a";"b"];["-N";"2";"a"];["-n";"-1"];["-n";"bad"];["-n";"2";"-n";"bad"];
  ["-p";"prompt";"-t";"1";"-u";"0";"-a";"array";"-i";"initial"];["-d"];["-n"];["-N"];["-p"];["-t"];["-a"];["-i"];["--";"a"];["--raw";"a"];["-rr";"a"];["a";"a"]]in
 let texts=["";"one";"one\nrest";" one two three \nrest";"a,b,,c\n";"a|b|c";"a\000b";"a\\ b\\c\\\nrest";"\\";"\\\\";"\t \n";" |a: b, c| "]in
 List.iter(fun args->List.iter(fun text->List.iter(fun ifs->List.iter(fun cache->check~cache ?ifs args text)[0;1;2])[None;Some"";Some" \t\n";Some",";Some"|,: "] )texts)arguments;
 List.iter(fun args->List.iter(fun mutation->List.iter(fun mode->List.iter(fun cache->check~mode~mutation~cache~ifs:"|, "args" one,two|three\\ four\nrest")[0;1;2])[0;1;2;3;4;5])[0;1;2;3;4;5;6;7;8;9;10;11])arguments;
 List.iter(fun(args,text)->List.iter(fun kind->List.iter(fun cache->for fault=0 to 65 do List.iter(fun mode->check~mode~fault~kind~cache~ifs:"|, "args text)[0;1]done)[0;1;2])[0;1;2;3;4;5])
 [ ["-r";"a";"b"]," a,b|c\nrest";["a";"b";"c"],"a\\ b,c\nrest";["-n";"-1"],"abc\n";["-d";"|"],"abc|rest" ];
 List.iter(fun count->List.iter(fun text->List.iter(fun cache->check~cache["-n";string_of_int count;"a";"b"]text)[0;1;2])["";"a";"abc\nrest";"\n";"a\000b"])[min_int;min_int+1;-1;0;1;3;max_int];
 for byte=0 to 255 do let value=String.make 1(Char.chr byte)in check~cache:1["-r";"-d";value;"a";"b"](value^"rest");check["a";"b"]("\\"^value)done;
 let random=Random.State.make[|837;53|]in let atoms=["";"a";"b";"a";"-r";"-n";"-d";"-p";"--";"-N";"0";"-1";"2";"|";"bad";"--raw"]in
 for _=1 to 5000 do let args=List.init(Random.State.int random 8)(fun _->List.nth atoms(Random.State.int random(List.length atoms)))in
  let text=String.init(Random.State.int random 16)(fun _->Char.chr(Random.State.int random 256))in
  check~mode:(Random.State.int random 2)~cache:(Random.State.int random 3)~mutation:(Random.State.int random 12)~ifs:(List.nth["";" ";" \t\n";"|, "] (Random.State.int random 4))args text
 done;
 Printf.printf"shell read: %d outcomes/environment/cache/buffer/effect/async phase comparisons passed\n%!"!checked

let ()=
 let io input=
  let output=Buffer.create 32 and errors=Buffer.create 32 and calls=ref 0 in
  let source()=incr calls;Lwt.return input in
  let shell=Shell.make_io~read:(fun _ _->Lwt.return"")~write:(fun fd text->Buffer.add_string(if fd=2 then errors else output)text;Lwt.return_unit)
   ~cwd:"/"~env:[]~action:(fun~cwd:_ _~stdin:_->Lwt.return_none)()in
  let out={Shell.o=(fun text->Buffer.add_string output text;Lwt.return_unit);e=(fun text->Buffer.add_string errors text;Lwt.return_unit)}in
  shell,source,out,output,errors,calls in
 let shell,source,out,output,errors,calls=io"one\ntwo\n"in
 let rc=Lwt_main.run(Shell.run_script shell"while IFS= read -r line; do printf '<%s>' \"$line\"; done"~stdin:source out)in
 if rc<>0 || Buffer.contents output<>"<one><two>" || Buffer.contents errors<>"" || !calls<>1 then failwith"production consumable closure/ref input was not cached";
 let shell,source,out,output,errors,_=io"one,two,,three \nrest"in
 let rc=Lwt_main.run(Shell.run_script shell"IFS=, read -r a b c; printf '%s|%s|%s' \"$a\" \"$b\" \"$c\""~stdin:source out)in
 if rc<>0 || Buffer.contents output<>"one|two|,three " || Buffer.contents errors<>""then failwith"production captured IFS/final-field behavior changed";
 let shell,source,out,output,errors,_=io"a\\ b c\\d\\\nrest"in
 let rc=Lwt_main.run(Shell.run_script shell"read a b; printf '%s|%s' \"$a\" \"$b\""~stdin:source out)in
 if rc<>0 || Buffer.contents output<>"a|b cd" || Buffer.contents errors<>""then failwith"production backslash/trailing escape behavior changed";
 let shell,source,out,output,errors,_=io"one\000rest"in
 let rc=Lwt_main.run(Shell.run_script shell"read -d '' value; printf '%s' \"$value\""~stdin:source out)in
 if rc<>0 || Buffer.contents output<>"one" || Buffer.contents errors<>""then failwith"production NUL delimiter changed";
 Printf.printf"shell read: production consumable identity/cache, IFS, escapes and NUL delimiter passed\n%!"

let ()=
 let run engine=
  let world,effects=make~mode:0~fault:None~kind:0~mutation:0~cache:1~ifs:None"one\ntwo\n"in
  let pending,_=Lwt.task()in let effects={effects with A.stdin=(fun()->pending)}in
  let result=engine effects["-r";"value"]in let before=snapshot world(`Promise result)in Lwt.cancel result;before,snapshot world(`Promise result)in
 if run O.run<>run checked_run then failwith"pending input cancellation changed cache/env state";
 Printf.printf"shell read: pending input cancellation and cache/env effect prefix matched\n%!"

let ()=
 let bytes=Bytes.of_string"a b\n"in let input=Bytes.unsafe_to_string bytes in
 let cache=ref(Some input)and names=[Bytes.unsafe_to_string(Bytes.of_string"first");Bytes.unsafe_to_string(Bytes.of_string"second")]in
 List.iter(fun engine->
  cache:=Some input;let count=ref 0 in
  let effects={A.strings={Shell_read_native.strings with P.native_index=(fun text delimiter->if text!=input then failwith"cached source string identity changed";String.index_opt text delimiter)};
   consumable=(fun()->Some cache);get_cache=(fun handle->if handle!=cache then failwith"cache getter identity changed";!handle);put_cache=(fun handle value->if handle!=cache then failwith"cache setter identity changed";handle:=value);
   stdin=(fun()->failwith"cached input unexpectedly called stdin");buffer=Buffer.create;iter=String.iter;append=Buffer.add_char;contents=Buffer.contents;
   environment=(fun()->[]);set=(fun name _->if name!=List.nth names !count then failwith"variable argument string identity changed";incr count)}in
  ignore(Lwt_main.run(engine effects("-r"::names)));if !count<>2 then failwith"variable count changed"
 )[O.run;A.run;checked_run];
 Printf.printf"shell read: cache, input string and variable-name identities passed\n%!"

let ()=
 List.iter(fun size->let pid=Unix.create_process Sys.executable_name[|Sys.executable_name;"--heap-read";string_of_int size|]Unix.stdin Unix.stdout Unix.stderr in
  let rec wait()=try snd(Unix.waitpid[]pid)with Unix.Unix_error(Unix.EINTR,_,_)->wait()in
  match wait()with Unix.WEXITED 0->()|_->failwith"read heap probe failed"
 )[16777216;67108864]

let ()=
 List.iter(fun size->let pid=Unix.create_process Sys.executable_name[|Sys.executable_name;"--heap-span";string_of_int size|]Unix.stdin Unix.stdout Unix.stderr in
  let rec wait()=try snd(Unix.waitpid[]pid)with Unix.Unix_error(Unix.EINTR,_,_)->wait()in
  match wait()with Unix.WEXITED 0->()|_->failwith"read span heap probe failed"
 )[16777216;67108864]


let ()=provider_retention()
