open Lwt.Infix
module R=Ocaml_textutil_reference
module O=Ocaml_textutil_date_reference
module P=Textutil_date
module A=Textutil_date_adapter
module N=Textutil_date_native
let _,(_,(_, (native,_)))=N.commands
let checked=ref 0
let same label expected actual=incr checked;if expected<>actual then begin
 Printf.eprintf "Date mismatch #%d: %s\n" !checked label;failwith "date differs from original"end
let float_view = Int64.bits_of_float
let capture f=try `Result(f())with O.Fault->`Fault|Invalid_argument m->`Invalid m|Failure m->`Failure m|Stack_overflow->`Stack
let shape_format=function P.Absolute_seconds->"%d-%d-%d %d:%d:%d"|P.Absolute_minutes->"%d-%d-%d %d:%d"|P.Absolute_day->"%d-%d-%d%!"
let observe_native (native : float P.date_intrinsics) absolute = {native with
  P.native_float=O.float_of_string_opt;
  absolute=(fun shape text->try O.emit "scan" [text;shape_format shape];absolute shape text with _->None);
  day_name=(fun i->O.Array.get O.days i);month_name=(fun i->O.Array.get O.months_long i);
}
let observed=observe_native native N.absolute
let frozen=observe_native A.native A.absolute
let parse ?fault now text =
 let run parse=O.reset ?fault();
   let result=capture(fun()->Option.map float_view(parse now text))in result,List.rev !(O.events)in
 let original=run O.parse_date in
 same("frozen parse "^String.escaped text)original(run(P.parse_date frozen));
 same("parse "^String.escaped text)original(run(P.parse_date observed))
let format ?fault fmt time=
 let run render=O.reset ?fault();let result=capture(fun()->render fmt time)in
   result,List.rev !(O.events)in
 let expected=run O.strftime and actual=run(P.strftime observed) in
 same "frozen date rendering" expected (run(P.strftime frozen));
 incr checked;if expected<>actual then begin
  Printf.eprintf "Date format mismatch #%d fmt=%S time=%g\n" !checked fmt time;
  let dump(result,events)=Printf.eprintf "result=%s\n"(match result with `Result s->Printf.sprintf "%S"s|`Fault->"fault"|`Invalid m->"invalid:"^m|`Failure m->"failure:"^m|`Stack->"stack");
   List.iter(fun(k,vs)->Printf.eprintf "%s %s\n"k(String.concat ","(List.map(Printf.sprintf "%S")vs)))events in
  dump expected;dump actual;failwith "date formatting differs"
 end
let setup () =
 Vfs.now:=(fun()->0.);
 Hashtbl.reset(Vfs.entries Vfs.root);ignore(Vfs.mkdir_p "/work");ignore(Vfs.mkdir_p "/work/dir");
 List.iter(fun(path,time)->let n=Vfs.new_file ""in n.Vfs.mtime<-time;Vfs.install path n)
   ["/work/a",0.;"/work/b",1700000000.123;"/work/nan",nan]
let command_capture ?fault ?(async=false) observed_native original args =
 setup();O.reset ?fault();let tick=ref 0 in
 Vfs.now:=(fun()->O.emit "clock"[];let i= !tick in incr tick;1700000000.+.float_of_int i);
 let write_event name text=O.emit name[text];if async then Lwt.pause()else Lwt.return_unit in
 let ctx:Cmd.ctx={cwd="/work";env=[];piped=true;out=(write_event "out");err=(write_event "err");stdin=(fun()->assert false);run=(fun _ ~stdin:_ ~out:_->assert false)}in
 let run()=if original then O.date ctx args else
   match N.options_with observed_native ~clock:(fun()-> !Vfs.now())
     ~reference:(fun path->Option.map(fun n->n.Vfs.mtime)(O.Vfs.lookup ~cwd:ctx.cwd path))args with
   |Error error->Cmd.usage ctx "date" error 1
   |Ok(fmt,time)->ctx.out(P.strftime observed_native fmt time^"\n")>|=fun()->0 in
 let result=capture(fun()->Lwt_main.run(run()))in result,List.rev !(O.events),!tick
let command ?fault ?async args =
 same("options "^String.concat " "args)
  (command_capture ?fault ?async observed true args)(command_capture ?fault ?async observed false args)
let public_command original args =
 setup();O.reset();let tick=ref 0 in
 Vfs.now:=(fun()->O.emit "clock"[];incr tick;1700000000.+.float_of_int !tick);
 let write name text=O.emit name[text];Lwt.pause()in
 let ctx:Cmd.ctx={cwd="/work";env=[];piped=true;out=write "out";err=write "err";stdin=(fun()->assert false);run=(fun _ ~stdin:_ ~out:_->assert false)}in
 let result=capture(fun()->Lwt_main.run((if original then R.date else Textutil.date)ctx args))in
 result,List.rev !(O.events),!tick
let times=[0.;-0.;0.25;-0.25;1.;-1.;86400.;-86400.;1700000000.1234567;
  -62167219200.;253402300799.999;253402300800.;-62167219201.;nan;Int64.float_of_bits 0xfff8000000000000L;Int64.float_of_bits 0x7ff8000000000001L;Int64.float_of_bits 0xfff8000000000002L;neg_infinity;infinity;1e300;-1e300]
let dates=["";"now";"today";"yesterday";"tomorrow";"  ToDaY\t";"@0";"@-0.5";"@NaN";"@inf";"@1e300";"@bad";
 "1 day";"-2 hours";"2 hours ago";"nan days";"-nan days";"nan days ago";"-nan days ago";"inf years ago";"1 months";"1 monthss";"bad day";"1 unknown";"1 unknown ago";
 "2000-01-01";"2000-01-01 12:34";"2000-01-01T12:34:56Z";"2000-01-01 12:34:56trailing";
 "2000-01-01 25:00:00";"2000-99-99 12:00:00";"2000-01-01 12:34junk";"2000-01-01 junk";
 "0000-01-01";"9999-12-31 23:59:59";"10000-01-01";"-1-01-01";"2024-02-29 00:00:60";
 "2000-01-01\t12:34:56";"2000-01-01 12:34:56 +01:00";"2000-01-01z";"2000-01-01zz";"\011now\011";"\000\255"]
let args_examples=[[];["-u"];["--utc";"--universal"];["-d"];["--date"];["-r"];["--reference"];
 ["-d";"now"];["-d";"today";"-d";"tomorrow"];["--date=@nan";"+%N %s %F"];
 ["-r";""];["-r";"a"];["-r";"b";"-d";"now"];["-d";"now";"-r";"b"];["-r";"dir"];["-r";"missing"];
 ["-r";"nan";"+%F %N %s"];["-I"];["-Iseconds"];["-Ins"];["--iso-8601=hours"];
 ["--iso-8601junk=minutes"];["-R"];["--rfc-email"];["--rfc-3339=date"];["--rfc-3339=ns"];["--rfc-3339=bad"];
 ["+%Y";"+%m"];["+";"-d";"bad"];["--"];["bad"];["--date=2000-01-01T12:34:56Z";"-u";"+%c"]]
let ()=
 List.iter(fun now->List.iter(parse now)dates)times;
 List.iter(fun conversion->List.iter(fun padding->let fmt="<%"^padding^String.make 1 conversion^">"in
  List.iter(format fmt)times
 )["";"-";"_";"0"]) (List.init 256 Char.chr);
 List.iter(fun time->List.iter(fun fmt->format fmt time)["";"%";"%_";"%-";"%0";"%__";"%0-";"%--Y";"literal\000\255";
  "%a %b %e %H:%M:%S %Z %Y";"%c|%x|%X|%r|%F|%T|%D";"%Y %C %y %j %u %w %V %G";"%N %s"] )times;
 List.iter(fun args->command args;for fault=0 to 12 do command ~fault ~async:true args done)args_examples;
 List.iter(fun text->command["-d";text;"+%F %T %N %s"];
  for fault=0 to 8 do parse ~fault 1700000000. text done)dates;
 let rng=Random.State.make[|0x44415445;0x534f4d41|]in
 let alphabet="0123456789-.+@: TtZz/%_YaAbBcCDFGHhIjklmMnNpPrRsSTuUVwWxXyZ \t\r\n\000\255"in
 for _=1 to 10000 do
  let text=String.init(Random.State.int rng 60)(fun _->alphabet.[Random.State.int rng(String.length alphabet)])in
  parse (List.nth times(Random.State.int rng(List.length times)))text;
  format text (List.nth times(Random.State.int rng(List.length times)));
  if Random.State.bool rng then command["--date="^text;"+"^text]
 done;
 for i=1 to 20000 do
  let bits()=let x=Random.State.int64 rng Int64.max_int in if Random.State.bool rng then Int64.logor x Int64.min_int else x in
  let now=Int64.float_of_bits(bits())and number=Int64.float_of_bits(bits())in
  let text=Printf.sprintf "%.17g %s%s"number(List.nth["seconds";"days";"years"](i mod 3))(if i mod 2=0 then " ago"else "")in
  parse now text;
  same "production relative scalar bits"(capture(fun()->Option.map float_view(R.parse_date now text)))
    (capture(fun()->Option.map float_view(Textutil.parse_date now text)))
 done;
 (* The extracted provider and public wrappers, with the frozen oracle. *)
 List.iter(fun time->List.iter(fun fmt->
  same "production formatting"(capture(fun()->R.strftime fmt time))(capture(fun()->Textutil.strftime fmt time))
 )["";"%c %N %s";"%Y %C %y %j %V %G";"%a %A %b %B %h";"%_d %-m %0Y"] )times;
 List.iter(fun now->List.iter(fun text->same "production parse"
  (capture(fun()->Option.map float_view(R.parse_date now text)))
  (capture(fun()->Option.map float_view(Textutil.parse_date now text))))dates)times;
 List.iter(fun args->same "production date command"(public_command true args)(public_command false args))args_examples;
 command(List.init 100000(fun _->"-u")@["+%Y"]);
 command(List.concat(List.init 10000(fun _->["-d";"@0"]))@["+%F"]);
 List.iter(fun text->for fault=0 to 8 do parse ~fault 0. text done)
  ["2000-01-01 25:00:00";"2000-99-99 12:00:00";"10000-01-01 12:34";"999999999999999999999999-01-01 12:34:56"];
 let save_day=Array.copy O.days and save_month=Array.copy O.months_long in
 O.days.(4)<-"x";O.months_long.(0)<-"y";
 List.iter(fun fmt->format fmt 0.;for fault=0 to 2 do format ~fault fmt 0. done)["%a";"%b";"%c";"%A%B"];
 Array.blit save_day 0 O.days 0(Array.length save_day);Array.blit save_month 0 O.months_long 0(Array.length save_month);
 let old_day=R.days.(4)and old_native_day=Textutil.days.(4)in
 let old_month=R.months_long.(0)and old_native_month=Textutil.months_long.(0)in
 R.days.(4)<-"x";Textutil.days.(4)<-"x";R.months_long.(0)<-"y";Textutil.months_long.(0)<-"y";
 List.iter(fun fmt->same "public mutable names"(capture(fun()->R.strftime fmt 0.))(capture(fun()->Textutil.strftime fmt 0.)))["%a";"%b";"%c";"%A%B"];
 R.days.(4)<-old_day;Textutil.days.(4)<-old_native_day;R.months_long.(0)<-old_month;Textutil.months_long.(0)<-old_native_month;
 List.iter(fun s->format s 0.)[String.make(1024*1024)'x';String.concat ""(List.init 100000(fun _->"%Y"))];
 Printf.printf "PASS: %d date formatting/parsing/options and native conversion/clock/reference/fault trace comparisons match original OCaml, including byte directives, Scanf fallbacks, invalid calendars, NaNs and large formats.\n" !checked
