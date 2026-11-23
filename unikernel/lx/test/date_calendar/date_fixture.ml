(* Library calls remain native and nominal. Only their invocation boundaries
   are observable here; failures injected by the test are distinct from the
   strict test harness's own assertions. *)
exception Fault of int
exception Driver_failure of string
let events=ref[]
let remaining=ref None
let mutation=ref(fun(_ : string)->())
let event phase=
 events:=phase::!events;!mutation phase;
 match !remaining with None->()|Some 0->raise(Fault 42)|Some n->remaining:=Some(n-1)
module Native_ptime=Ptime
let fail_date=ref false
let weekday_override=ref None
let input_override:Ptime.t option option ref=ref None
let year_override=ref None
let weak_p:Native_ptime.t Weak.t=Weak.create 1
let weak_jan1:Native_ptime.t Weak.t=Weak.create 1
let weak_date:Native_ptime.date Weak.t=Weak.create 1
let weak_box:Native_ptime.t option Weak.t=Weak.create 1
let weak_text:string Weak.t=Weak.create 1
let last_time:Native_ptime.t Weak.t=Weak.create 1
let scan_observer=ref(fun(_ : Obj.t)(_ : Obj.t)->())
module Ptime=struct
 include Native_ptime
 let of_float_s t=
  event"of_float";
  let result=match !input_override with Some value->value|None->Native_ptime.of_float_s t in
  Weak.set weak_p 0 result;result
 let to_date_time p=
  Weak.set last_time 0(Some p);event"date_time";
  let date,time=Native_ptime.to_date_time p in
  let date=match !year_override with None->date|Some y->let _,m,d=date in y,m,d in
  Weak.set weak_date 0(Some date);date,time
 let weekday p=event"weekday";match !weekday_override with None->Native_ptime.weekday p|Some value->value
 let of_date date=
  event"jan1";
  let result=if !fail_date then None else Native_ptime.of_date date in
  Weak.set weak_jan1 0 result;Weak.set weak_box 0(Some result);result
 let diff p first=event"diff";Native_ptime.diff p first
 module Span=struct include Native_ptime.Span
  let to_float_s value=event"span_float";Native_ptime.Span.to_float_s value end
 let of_date_time value=event"of_date_time";Native_ptime.of_date_time value
 let to_float_s value=event"to_float";Native_ptime.to_float_s value
end
module Native_scanf=Scanf
module Scanf=struct
 let sscanf text format callback=
  event("scan:"^string_of_format format);
  !scan_observer(Obj.repr format)(Obj.repr callback);
  Native_scanf.sscanf text format callback
end
let reset()=
 events:=[];remaining:=None;mutation:=(fun _->());fail_date:=false;Weak.set last_time 0 None;scan_observer:=(fun _ _->());
 weekday_override:=None;input_override:=None;year_override:=None;
 Weak.set weak_p 0 None;Weak.set weak_jan1 0 None;Weak.set weak_date 0 None;Weak.set weak_box 0 None;Weak.set weak_text 0 None
