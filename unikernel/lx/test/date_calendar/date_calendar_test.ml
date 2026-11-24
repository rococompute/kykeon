open Date_fixture
module Old=Ocaml_date_calendar_reference
module New=struct
 let _,(_, (calendar, _))=Date_production.commands
 let absolute=Date_production.absolute
end
module Frozen=Date_frozen
let days,(months_long,(_,(_, (strftime,(parse_date,_)))))=Textutil_date_native.commands
module P=Textutil_date
let checks=ref 0
let check label condition=incr checks;if not condition then raise(Driver_failure label)
let fields(c:P.calendar)=c.year,c.month,c.day,c.hour,c.minute,c.second,c.weekday,c.yearday
let observe f=try `Value(f())with Fault n->`Fault n|Invalid_argument text->`Invalid text|Failure text->`Failure text
let bits=Option.map(Option.map Int64.bits_of_float)
let times=[neg_infinity;infinity;nan;Int64.float_of_bits 0x7ff8000000000001L;-1e300;1e300;
 -62167219201.;-62167219200.;-1.;-0.;0.;0.25;86400.;1700000000.125;253402300799.;253402300800.]
let shapes=[P.Absolute_seconds;P.Absolute_minutes;P.Absolute_day]
let texts=["";"bad";"2000-01-01";"2000-01-01 12:34";"2000-01-01 12:34:56";
 "2000-01-01 12:34:56trailing";"2000-01-01 25:00:00";"2024-02-29 00:00:60";"2000-99-99 12:00:00";
 "0000-01-01";"9999-12-31 23:59:59";"10000-01-01";"-1-01-01";"2000-01-01\000\255"]
let run fault configure f=
 reset();configure();remaining:=fault;
 let result=observe f in let events=List.rev !events in reset();result,events
let differential()=
 List.iter(fun time->List.iter(fun failed->List.iter(fun year->List.iter(fun weekday->
  for fault=(-1)to 8 do
   let fault=if fault<0 then None else Some fault in
   let configure()=fail_date:=failed;year_override:=year;weekday_override:=weekday in
   check"calendar result/order/full fault prefix"
    (let expected=run fault configure(fun()->fields(Old.calendar time))in
     expected=run fault configure(fun()->fields(Frozen.calendar time))&&
     expected=run fault configure(fun()->fields(New.calendar time)))
  done)[None;Some `Sun;Some `Mon;Some `Tue;Some `Wed;Some `Thu;Some `Fri;Some `Sat])
 [None;Some min_int;Some max_int;Some(-1);Some 10000])[false;true])times;
 List.iter(fun shape->List.iter(fun text->for fault=(-1)to 5 do
  let fault=if fault<0 then None else Some fault in
  check"absolute choice/catch/result/order/fault"
   (let expected=run fault(fun()->())(fun()->bits(Old.absolute shape text))in
    expected=run fault(fun()->())(fun()->bits(Frozen.absolute shape text))&&
    expected=run fault(fun()->())(fun()->bits(New.absolute shape text)))
 done)texts)shapes
let collect()=Gc.full_major();Gc.full_major()
let calendar_phases calendar=
 reset();let states=ref[]in
 mutation:=(fun phase->collect();states:=(phase,Weak.check weak_p 0,Weak.check weak_jan1 0,Weak.check weak_date 0,Weak.check weak_box 0)::!states);
 ignore(calendar 1700000000.125);reset();List.rev !states
let absolute_phases absolute shape=
 reset();let states=ref[]in
 mutation:=(fun phase->collect();states:=(phase,Weak.check weak_text 0)::!states);
 let[@inline never] invoke()=let text=Bytes.to_string(Bytes.of_string"2000-01-01 12:34:56")in Weak.set weak_text 0(Some text);absolute shape text in
 ignore(invoke());reset();List.rev !states
let lifetime()=
 let old=calendar_phases Old.calendar and fresh=calendar_phases New.calendar in
 List.iter(fun(phase,p,jan1,date,box)->Printf.printf"calendar phase %s: p=%b jan1=%b date=%b box=%b\n"phase p jan1 date box)old;
 check"calendar exact primitive-stage GC"(old=fresh&&old=calendar_phases Frozen.calendar);
 List.iter(fun shape->let before=absolute_phases Old.absolute shape in
  check"absolute exact primitive-stage input GC"(before=absolute_phases New.absolute shape&&before=absolute_phases Frozen.absolute shape))shapes
let identity_and_policy()=
 let handle=ref 1 and epoch=ref 2 in
 check"Source epoch handle borrowed"(P.calendar_time epoch None==epoch);
 check"Source present handle borrowed"(P.calendar_time epoch(Some handle)==handle);
 check"Source missing jan1 never invokes scalar"(P.calendar_yearday(fun _ _->raise(Driver_failure"unexpected index"))handle None=1);
 check"Source jan1 wrapping increment"(P.calendar_yearday(fun _ _->max_int)handle(Some epoch)=min_int);
 let callbacks=ref[]in
 let call tag x=callbacks:=tag::!callbacks;x in
 List.iter(fun shape->callbacks:=[];let input=ref 3 in
  let result=P.absolute_select(call"seconds")(call"minutes")(call"day")shape input in
  check"shape selector borrows exact callback result"(result==input);
  check"shape selector invokes exactly one callback"(!callbacks=[match shape with P.Absolute_seconds->"seconds"|P.Absolute_minutes->"minutes"|P.Absolute_day->"day"]))shapes;
 List.iter(fun absolute->reset();let first=absolute P.Absolute_seconds"2000-99-99 12:00:00"in
  check"successful invalid Ptime preserves Some None"(first=Some None);
  check"successful invalid Ptime outer wrapper remains fresh"(first!=absolute P.Absolute_seconds"2000-99-99 12:00:00");
  let first=absolute P.Absolute_seconds"2000-01-01 12:00:00"in
  let second=absolute P.Absolute_seconds"2000-01-01 12:00:00"in
  check"successful outer optional wrappers fresh"(first!=second);
  check"failed scanner outer option immediate None"(absolute P.Absolute_seconds"bad"==None)) [Old.absolute;Frozen.absolute;New.absolute];
 (* Catch-all is deliberate: it includes exceptions not classified as parse
    failures, both before Scanf and inside the successful scanner callback. *)
 List.iter(fun absolute->List.iter(fun phase->reset();mutation:=(fun event->if event=phase then raise Exit);
  check"absolute catches exact original all-exception scope"(absolute P.Absolute_seconds"2000-01-01 12:00:00"=None))
 ["scan:%d-%d-%d %d:%d:%d";"of_date_time";"to_float"]) [Old.absolute;Frozen.absolute;New.absolute];
 reset()
let scanner_identity absolute shape=
 reset();let captured=ref[]in
 scan_observer:=(fun format callback->captured:=(format,callback)::!captured);
 ignore(absolute shape"2000-01-01 12:34:56");ignore(absolute shape"2000-01-01 12:34:56");
 let result=match !captured with [(f,c);(f2,c2)]->f==f2,c==c2|_->raise(Driver_failure"scanner observer count")in
 reset();result
let native_identity()=
 List.iter(fun shape->
  let old=scanner_identity Old.absolute shape and source=scanner_identity New.absolute shape in
  let report label (format,callback)=Printf.printf "%s scanner shared format=%b callback=%b\n" label format callback in
  report "original" old;report "Source" source;
  check"original scanner format/callback occurrence identities"(old=source&&old=scanner_identity Frozen.absolute shape))shapes;
 List.iter(fun calendar->
  reset();ignore(calendar nan);check"actual missing time borrows canonical epoch"(Option.get(Weak.get last_time 0)==Native_ptime.epoch);
  let time=Option.get(Native_ptime.of_float_s 1234567.)in
  reset();input_override:=Some(Some time);ignore(calendar 0.);
  check"actual present time borrows canonical handle"(Option.get(Weak.get last_time 0)==time);
  reset()) [Old.calendar;Frozen.calendar;New.calendar]
let public_rendering()=
 List.iter(fun time->List.iter(fun fmt->
  let old=observe(fun()->Old.strftime fmt time)and fresh=observe(fun()->strftime fmt time)in
  check"actual public native rendering"(old=fresh))
 ["";"%F %T %j %u %w %s %N";"%a %A %b %B";"%c|%x|%X|%r|%D";"literal\000\255"])times;
 List.iter(fun text->check"actual public absolute parse"(Option.map Int64.bits_of_float(Old.parse_date 0. text)=Option.map Int64.bits_of_float(parse_date 0. text)))texts;
 (* Preserve the existing mutable name pools used by every render. *)
 check"public weekday and month arrays preserve physical identity"(days==Textutil.days&&months_long==Textutil.months_long);
 let original=days.(0)in
 Fun.protect ~finally:(fun()->days.(0)<-original)(fun()->
  days.(0)<-"changed";
  check"public weekday name pool remains live"(strftime"%A"259200.="changed"))
let allocation()=
 let calendar_bytes calendar=
  reset();collect();let before=Gc.allocated_bytes()in
  for _=1 to 10000 do ignore(Sys.opaque_identity(calendar 1700000000.125))done;
  let bytes=Gc.allocated_bytes()-.before in reset();bytes in
 let old=calendar_bytes Old.calendar and fresh=calendar_bytes New.calendar in
 Printf.printf"calendar 10000 calls: old %.0fB Source %.0fB\n%!"old fresh;
 check"calendar no per-call allocation amplification"(abs_float(old-.fresh)<4096.);

 let measure absolute text=
  reset();collect();let before=Gc.allocated_bytes()in let result=absolute P.Absolute_seconds text in
  let bytes=Gc.allocated_bytes()-.before in ignore(Sys.opaque_identity result);reset();bytes in
 List.iter(fun size->let text="2000-01-01 12:34:56"^String.make size 'x'in
  let old=measure Old.absolute text and fresh=measure New.absolute text in
  Printf.printf"absolute input %d bytes: old %.0fB Source %.0fB\n%!"size old fresh;
  check"absolute long input no amplification"(abs_float(old-.fresh)<4096.)) [16777216;67108864]
let ()=
 if Array.length Sys.argv=2 && Sys.argv.(1)="--allocation" then (allocation();exit 0);
 differential();lifetime();identity_and_policy();native_identity();public_rendering();allocation();
 Printf.printf"date calendar: %d strict comparisons/contracts passed (%s)\n%!"!checks(match Sys.backend_type with Native->"native"|Bytecode->"bytecode"|Other name->name)
