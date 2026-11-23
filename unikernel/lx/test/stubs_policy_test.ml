module O=Ocaml_stubs_reference
module A=Stubs_policy_adapter
module P=Stubs_policy
let checked=ref 0
let native:P.intrinsics={length=O.String.length;code=(fun text position->Char.code(O.String.get text position));
 substring=O.String.sub;trim=O.String.trim;split=O.String.split_on_char;integer=O.integer;contains=O.String.contains}
let storage={A.buffer=O.Buffer.create;add=(fun buffer code->O.Buffer.add_char buffer(Char.chr code));contents=O.Buffer.contents}
let observe f=try Ok(f())with e->Error(match e with O.Fault->"fault"|_->Printexc.to_string e)
let compare name old fresh=
 let run f at=O.reset ?at();let result=observe f in result,List.rev !(O.events),O.buffer_state()in
 let expected=run old None and actual=run fresh None in
 incr checked;if expected<>actual then begin
  let show(label,(_,events,_))=Printf.eprintf "%s %s\n"name label;List.iter(fun(n,vs)->Printf.eprintf "%s %s\n"n(String.concat ","(List.map(Printf.sprintf "%S")vs)))events in
  List.iter show["old",expected;"new",actual];failwith("stubs differs: "^name)
 end;
 let _,events,_=expected in
 for at=0 to List.length events do incr checked;if run old(Some at)<>run fresh(Some at)then failwith(Printf.sprintf "stubs fault prefix differs: %s at %d"name at)done
let shape(r:O.rule)=r.prefix,r.rc,r.out,r.err
let new_shape(r:P.rule)=r.prefix,r.rc,r.out,r.err
let unescape text=compare "unescape"(fun()->O.unescape text)(fun()->A.unescape_with ~native storage text)
let cut sep text=compare "cut"(fun()->O.cut sep text)(fun()->A.cut_with ~native storage sep text)
let parse line=compare "parse"(fun()->Option.map shape(O.parse_line line))(fun()->Option.map new_shape(A.parse_line_with ~native storage line))
let matching patterns argv=
 List.iter(fun pattern->incr checked;if O.matches pattern argv<>P.matches pattern argv then failwith "matches differs")patterns;
 let rules=List.mapi(fun rc prefix->{O.prefix;rc;out="out";err="err"})patterns in
 let fresh=List.map(fun(r:O.rule)->{P.prefix=r.prefix;rc=r.rc;out=r.out;err=r.err})rules in
 let identify list result=Option.map(fun item->let rec go i=function []->failwith "find copied rule"|r::rest->if r==item then i else go(i+1)rest in go 0 list)result in
 incr checked;if identify rules(O.find rules argv)<>identify fresh(P.find fresh argv)then failwith "longest stable find differs"
let git argv=
 compare "git_args"(fun()->O.git_args argv)(fun()->P.git_args native argv);
 O.reset();let old=O.git_args argv and fresh=P.git_args native argv in
 let rec suffix index tail=if tail==old then index else match tail with []->failwith "original copied argv"|_::rest->suffix(index+1)rest in
 let rec drop n tail=if n=0 then tail else match tail with []->assert false|_::rest->drop(n-1)rest in
 incr checked;if fresh!=drop(suffix 0 argv)argv then failwith "git_args copied suffix"
let resources amount=
 O.reset();O.observing:=false;
 let prefix=List.init amount(fun _->"x")in
 let old_first:O.rule={prefix;rc=1;out="";err=""}and old_second:O.rule={prefix;rc=2;out="";err=""}in
 let first:P.rule={prefix;rc=1;out="";err=""}and second:P.rule={prefix;rc=2;out="";err=""}in
 if O.find[old_first;old_second]prefix<>Some old_first || P.find[first;second]prefix<>Some first then failwith "long prefix count differs";
 let long=String.make(64*1024*1024)'x'in
 let allocated f=Gc.full_major();let before=Gc.allocated_bytes()in let result=f()in result,Gc.allocated_bytes()-.before in
 let old,old_bytes=allocated(fun()->O.git_args[long])and fresh,fresh_bytes=allocated(fun()->A.git_args[long])in
 if old<>fresh || fresh_bytes>old_bytes+.4096. then failwith "large non-option argument copied";
 let flags=List.init amount(fun _->"--no-pager")@["status"]in
 let old=O.git_args flags and fresh=A.git_args flags in if old<>fresh then failwith "long git flags differ";
 let line=String.concat " "prefix^" => 0"in
 let old=Option.map shape(O.parse_line line)and fresh=Option.map new_shape(A.parse_line line)in
 if old<>fresh then failwith "long parsed prefix differs";
 O.observing:=true;
 Printf.printf "PASS: %d-word matching/count/normalization/parsed-prefix stress and 64 MiB argv preserve results (git bytes %.0f/%.0f).\n%!"amount old_bytes fresh_bytes
let ()=if Array.length Sys.argv=3&&Sys.argv.(1)="--resources"then begin resources(int_of_string Sys.argv.(2));exit 0 end
let ()=
 List.iter unescape["";"a";"\\";"\\n\\t\\e\\\\\\q";"a\\\000b";"\\\\n"];
 for byte=0 to 255 do unescape(String.make 1(Char.chr byte));unescape("\\"^String.make 1(Char.chr byte))done;
 List.iter(fun sep->List.iter(cut sep)["";"a";"=>";"a=>b=>c";"a||b";"a\000b";"abcabc"])["";"=";"=>";"|";"abc";"\000"];
 List.iter parse["";" # comment";"=>0";"git=>0";"git  status => 0 | out ";"npm test=>1|| err\\n";"x=>0 | one | two |three";"x=>bad | o | e";"x=>0x7f |\\t|\\e";"x=>-1 |   x   |   y  ";"x\targ => 0";"x=>+1";"x=>0 | tail\\";"x=>99999999999999999999999999"];
 let rng=Random.State.make[|0x53545542|]in
 let alphabet="ab =>|#\\nt e01-\t\000"in
 for _=1 to 1200 do let text=String.init(Random.State.int rng 55)(fun _->alphabet.[Random.State.int rng(String.length alphabet)])in parse text;unescape text done;
 let words=["git";"*";"status";"";"--version";"a"]in
 for _=1 to 1500 do
  let make()=List.init(Random.State.int rng 7)(fun _->List.nth words(Random.State.int rng(List.length words)))in
  matching(List.init(Random.State.int rng 12)(fun _->make()))(make())
 done;
 List.iter git[[];["-c"];["-c";"key=value";"status"];["-C";"dir";"--no-pager";"status"];["--git-dir=x";"--bare";"version"];["--unknown";"status"];["-";"status"];["--namespace";"a";"--work-tree";"b";"-p";"status"]];
 Printf.printf "PASS: %d stub grammar/match/selection/git comparisons preserve results, rule/suffix identity and every primitive fault prefix.\n%!" !checked
