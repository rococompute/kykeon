(* Civil-time and floating-point library operations. No option, directive,
   unit, parse-fallback or clock/reference selection policy lives here. *)
module P=Textutil_date
let days=[|"Sunday";"Monday";"Tuesday";"Wednesday";"Thursday";"Friday";"Saturday"|]
let months_long=[|"January";"February";"March";"April";"May";"June";"July";"August";"September";"October";"November";"December"|]
let day_index p jan1=int_of_float(Ptime.Span.to_float_s(Ptime.diff p jan1)/.86400.)
let calendar t =
  let p=P.calendar_time Ptime.epoch(Ptime.of_float_s t)in
  let (y,mo,d),((h,mi,s),_)=Ptime.to_date_time p in
  let wd=match Ptime.weekday p with
    |`Sun->P.weekdays.P.sunday_code|`Mon->P.weekdays.P.monday_code|`Tue->P.weekdays.P.tuesday_code
    |`Wed->P.weekdays.P.wednesday_code|`Thu->P.weekdays.P.thursday_code|`Fri->P.weekdays.P.friday_code|`Sat->P.weekdays.P.saturday_code in
  let yday=P.calendar_yearday day_index p(Ptime.of_date(y,1,1))in
  {P.year=y;month=mo;day=d;hour=h;minute=mi;second=s;weekday=wd;yearday=yday}
let scan_seconds text=Scanf.sscanf text "%d-%d-%d %d:%d:%d"(fun y mo d h mi sec->Option.map Ptime.to_float_s(Ptime.of_date_time((y,mo,d),((h,mi,sec),0))))
let scan_minutes text=Scanf.sscanf text "%d-%d-%d %d:%d"(fun y mo d h mi->Option.map Ptime.to_float_s(Ptime.of_date_time((y,mo,d),((h,mi,0),0))))
let scan_day text=Scanf.sscanf text "%d-%d-%d%!"(fun y mo d->Option.map Ptime.to_float_s(Ptime.of_date_time((y,mo,d),((0,0,0),0))))
let absolute shape text =
  try Some(P.absolute_select scan_seconds scan_minutes scan_day shape text)
  with _->None
let native : float P.date_intrinsics = {
  P.civil=calendar;
  integer=(fun padding width value->match padding with P.Plain->string_of_int value|P.Spaces->Printf.sprintf "%*d" width value|P.Zeroes->Printf.sprintf "%0*d" width value);
  nanoseconds=(fun t->Printf.sprintf "%09d"(int_of_float((t-.floor t)*.1e9)));
  epoch_seconds=(fun t->Printf.sprintf "%.0f"(floor t));
  day_name=(fun i->days.(i));month_name=(fun i->months_long.(i));native_substring=String.sub;
  native_float=float_of_string_opt;float_word=float_of_int;float_add=(+.);float_subtract=(-.);relative_value=(fun ago now number multiplier->if ago then now-.(number*.multiplier)else now+.(number*.multiplier));absolute;
}
let strftime_with native format time = P.strftime native format time
let strftime = strftime_with native
let parse_date_with native now text = P.parse_date native now text
let parse_date = parse_date_with native
let options_with native ~clock ~reference args =
  let rec loop = function
    |P.Date_done(format,time)->Ok(format,time)
    |P.Date_error message->Error message
    |P.Date_clock next->loop(next(clock()))
    |P.Date_reference(path,next)->loop(next(reference path))
  in loop(P.date_start native args)
let options = options_with native
