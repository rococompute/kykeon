open Lwt.Infix
module R=Ocaml_textutil_reference
module O=Ocaml_textutil_checksum_reference
module P=Textutil_checksum
module A=Textutil_checksum_adapter
let checked=ref 0
let capture f=try `Result(f())with O.Fault->`Fault|Invalid_argument m->`Invalid m|Failure m->`Failure m|Stack_overflow->`Stack
let same label expected actual=incr checked;if expected<>actual then begin Printf.eprintf "Checksum mismatch #%d: %s\n" !checked label;failwith "checksum differs"end
let spec=[(["c";"check"],Cmd.No);(["b";"binary"],No);(["t";"text"],No);(["tag"],No);(["quiet"],No);(["status"],No);
 (["strict"],No);(["w";"warn"],No);(["z";"zero"],No);(["ignore-missing"],No);(["l";"length"],Req)]
let files_view()=List.map(fun path->path,match Vfs.lookup ~cwd:"/work"path with None->None|Some n->Some(Lwt_main.run(Vfs.read_string n))) ["a";"b";"checks"]
let setup files=
 Vfs.now:=(fun()->0.);Hashtbl.reset(Vfs.entries Vfs.root);ignore(Vfs.mkdir_p "/work");ignore(Vfs.mkdir_p "/work/dir");
 List.iter(fun(path,text)->Vfs.install("/work/"^path)(Vfs.new_file text))files
let run ?fault ?(mutate=false) original algo args stdin files =
 setup files;O.reset ?fault();let input=ref stdin and writes=ref 0 in
 let write kind text=O.emit kind[text];incr writes;
  (if mutate && !writes=1 then Vfs.write_file "/work/b" "changed");Lwt.pause()in
 let ctx:Cmd.ctx={cwd="/work";env=[];piped=true;out=write "out";err=write "err";
  stdin=(fun()->O.emit "stdin"[];let text=match !input with []->""|s::rest->input:=rest;s in Lwt.pause()>|=fun()->text);
  run=(fun _ ~stdin:_ ~out:_->assert false)}in
 let action()=if original then O.checksum algo ctx args else
  match Cmd.getopt spec args with Error e->Cmd.usage ctx (algo^"sum")e 1|Ok(opts,files)->
  P.run_with {P.read=O.read_path ctx;digest_text=(fun kind text->O.emit "digest"[algo;text];P.native_digest kind text);out=ctx.out;error=ctx.err}
    algo(P.options opts)files in
 let result=capture(fun()->Lwt_main.run(action()))in result,List.rev !(O.events),!input,files_view()
let check ?fault ?mutate algo args stdin files =
 let expected=run ?fault ?mutate true algo args stdin files in
 let actual=run ?fault ?mutate false algo args stdin files in
 incr checked;if expected<>actual then begin
  Printf.eprintf "Checksum mismatch #%d algo=%S args=%s\n" !checked algo(String.concat " "(List.map(Printf.sprintf "%S")args));
  let dump(result,events,_,_)=Printf.eprintf "result=%s\n"(match result with `Result n->string_of_int n|`Fault->"fault"|`Invalid m->"invalid:"^m|`Failure m->"failure:"^m|`Stack->"stack");
   List.iter(fun(k,vs)->Printf.eprintf "%s %s\n"k(String.concat ","(List.map(Printf.sprintf "%S")vs)))events in
  dump expected;dump actual;failwith "checksum differs"
 end
let public original algo args stdin files =
 setup files;let output=Buffer.create 256 and errors=Buffer.create 256 in
 let ctx:Cmd.ctx={cwd="/work";env=[];piped=true;out=(fun s->Buffer.add_string output s;Lwt.return_unit);err=(fun s->Buffer.add_string errors s;Lwt.return_unit);
 stdin=(fun()->Lwt.return stdin);run=(fun _ ~stdin:_ ~out:_->assert false)}in
 capture(fun()->Lwt_main.run((if original then R.checksum else Textutil.checksum)algo ctx args)),Buffer.contents output,Buffer.contents errors
let legacy_listing line=
 let line=String.trim line in if line=""then None else match String.index_opt line ' ' with
 |Some i when i+1<String.length line->Some(String.sub line 0 i,let rest=Cmd.drop(i+1)line in if rest<>""&&(rest.[0]=' '||rest.[0]='*')then Cmd.drop 1 rest else rest)
 |_ -> None
let report_check mode opts rc bad missing =
 let run original=O.reset();
  let write kind text=O.emit kind[text];Lwt.return_unit in
  let ctx:Cmd.ctx={cwd="/";env=[];piped=true;out=write "out";err=write "err";stdin=(fun()->assert false);run=(fun _ ~stdin:_ ~out:_->assert false)}in
  let action()=if original then
    let bad=if mode="bad"then bad+1 else bad and missing=if mode="missing"then missing+1 else missing in
    (if mode="bad"&&not(Cmd.has opts "status")then ctx.out "f: FAILED\n"
     else if mode="missing"&&not(Cmd.has opts "ignore-missing")then ctx.out "f: FAILED open or read\n"else Lwt.return_unit)
     >>=fun()->O.report "sha256" ctx opts rc bad missing
   else let policy=P.options opts in
    let action=if mode="bad"then P.verified_result "sha256"policy[][]rc bad missing "f" "wrong" "actual"
      else if mode="missing"then P.missing_result "sha256"policy[][]rc bad missing "f"
      else P.Checksum_files("sha256",policy,[],rc,bad,missing)in
    P.run_from {P.read=(fun _->assert false);digest_text=(fun _ _->assert false);out=ctx.out;error=ctx.err}action in
  capture(fun()->Lwt_main.run(action())),List.rev !(O.events)in
 same "signed warning/status counters"(run true)(run false)
let ()=
 for a=0 to 255 do for b=0 to 255 do
  let text=String.init 2(function 0->Char.chr a|_->Char.chr b)in
  same "listing byte-pair"(legacy_listing text)(P.parse_listing text)
 done done;
 List.iter(fun flags->let opts=List.map(fun flag->flag,None)("c"::flags)in
  List.iter(fun rc->List.iter(fun bad->List.iter(fun missing->
   List.iter(fun mode->report_check mode opts rc bad missing)["report";"bad";"missing"]
  )[min_int;-1;0;1;2;max_int])[min_int;-1;0;1;2;max_int])[min_int;0;1;max_int]
 )[[];["quiet"];["status"];["ignore-missing"];["status";"ignore-missing"]];
 let algorithms=["md5";"sha1";"sha224";"sha256";"sha384";"sha512";"b2";"unknown";"MD5";"\255"]in
 let modes=[[];["-b"];["-t"];["--tag"];["-bz"];["--quiet"];["--status"];["--bad"]]in
 List.iter(fun algo->List.iter(fun opts->List.iter(fun operands->
  check algo(opts@operands)["stdin";"next"]["a","hello\n";"b","world\000\255"];
  same "public generation"(public true algo(opts@operands)"stdin"["a","hello\n";"b","world\000\255"])
    (public false algo(opts@operands)"stdin"["a","hello\n";"b","world\000\255"])
 )[[];["a"];["missing";"a"];["a";"-";"b";"-"];["dir"];["a";"missing";"-"]])modes)algorithms;
 List.iter(fun algo->
  let good_a=R.digest algo "hello\n"and good_b=R.digest algo "world"in
  let lines=["";"invalid";"hash ";good_a^"  a";String.uppercase_ascii good_b^" *b";"BAD  a";"BAD *missing";"hash *";
   good_a^"   a";good_b^"\tb";" \t"^good_a^"  a\r";"abc\000\255  missing"]in
  let listing=String.concat "\n"lines^"\n"in
  List.iter(fun flags->let args="-c"::flags@["checks";"-";"missing-list";"checks"]in
   let files=["a","hello\n";"b","world";"checks",listing]in
   check algo args[listing;"ignored"]files;check ~mutate:true algo args[listing]files;
   same "public verification"(public true algo args listing files)(public false algo args listing files);
   let _,events,_,_=run true algo args[listing]files in
   for fault=0 to List.length events do check ~fault algo args[listing]files done
  )[[];["--quiet"];["--status"];["--ignore-missing"];["--status";"--ignore-missing"];["--strict";"--warn";"-z"]]
 )algorithms;
 let rng=Random.State.make[|0x53554d;0x534f4d41|]in
 let alphabet="abcABC0123456789 \t\r\n*-/\000\255"in
 for _=1 to 3000 do
  let listing=String.init(Random.State.int rng 200)(fun _->alphabet.[Random.State.int rng(String.length alphabet)])in
  let algo=List.nth algorithms(Random.State.int rng(List.length algorithms))in
  same "listing random"(legacy_listing listing)(P.parse_listing listing);
  check algo["-c";"--quiet";"checks";"-"][listing]["a","hello\n";"checks",listing]
 done;
 List.iter(fun algo->let text=String.make(1024*1024)'a'in
  check algo["a"][]["a",text];check algo["-c";"checks"][]["a",text;"checks",R.digest algo text^"  a\n"]
 )["md5";"sha256";"b2"];
 check "sha256"["-c";"checks"][]["checks",String.make(1024*1024)'x'];
 check "md5"["-c";"--quiet";"checks"][]["checks",String.concat ""(List.init 50000(fun _->"invalid\n"))];
 Printf.printf "PASS: %d checksum listing/crypto/result/effect/fault comparisons match original OCaml, including all algorithms, ignored flags, missing-status output, async file mutation, warnings and large inputs.\n" !checked
