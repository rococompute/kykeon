(* Native VFS/string/Buffer/time/number primitives and unbounded policy drivers. *)
module P = Find_format
type entry = {
 display : string; rel : string; node : Vfs.node; lnode : Vfs.node;
 depth : int; start : string; mutable pruned : bool
}
let kind_view (node:Vfs.node) = match node.kind with
 | Dir _ -> P.Directory | Symlink target -> P.Link target | Chr _ -> P.Character
 | File _ -> P.Ordinary | Builtin _ -> P.Builtin
let kind_char node = P.kind_char (kind_view node)
let perm_string (node:Vfs.node) = let mode=node.mode in let kind=kind_view node in P.permission_text mode kind
let months = [|"Jan";"Feb";"Mar";"Apr";"May";"Jun";"Jul";"Aug";"Sep";"Oct";"Nov";"Dec"|]
let tm_of time=match Ptime.of_float_s time with Some p->Ptime.to_date_time p | None->((1970,1,1),((0,0,0),0))
let arguments : P.argument_intrinsics = {
 P.argument_int=int_of_string_opt;argument_first=(fun s->s.[0]);argument_last=(fun s->s.[String.length s-1]);
 argument_drop=Cmd.drop;argument_init=(fun s->String.sub s 0 (String.length s-1));
 argument_length=String.length;argument_get=String.get;argument_code=Char.code
}
let comparison = function P.Equal->`Eq|P.Greater->`Gt|P.Less->`Lt
let native_comparison = function `Eq->P.Equal|`Gt->P.Greater|`Lt->P.Less
let permission = function P.Exact->`Exact|P.All->`All|P.Any->`Any
let size_units_with native spec=match P.size_units native spec with
 | P.Inl((c,n),unit)->Ok(comparison c,n,unit)|P.Inr message->Error message
let num_cmp_with native spec=match P.num_cmp native spec with
 | P.Inl(c,n)->Ok(comparison c,n)|P.Inr message->Error message
let parse_perm_with native spec=
 let rec loop=function P.Permission_done(mode,bits)->permission mode,bits|P.Permission_more state->loop(P.permission_step native state) in
 loop(P.permission_start native spec)
let size_units=size_units_with arguments
let num_cmp=num_cmp_with arguments
let parse_perm=parse_perm_with arguments
let cmp_ok comparison value count=P.cmp_ok(native_comparison comparison)value count
let intrinsics : (entry,Buffer.t,float) P.format_intrinsics = {
 P.format_int=int_of_string_opt;
 format_integer=(fun style n->match style with
  |P.Decimal->string_of_int n|P.Octal->Printf.sprintf "%o" n|P.Two_digits->Printf.sprintf "%02d" n
  |P.Four_digits->Printf.sprintf "%04d" n|P.Space_two->Printf.sprintf "%2d" n);
 format_raw_time=(Printf.sprintf "%.10f");
 format_date=(fun style cal->let y=cal.P.year and mo=cal.P.month and d=cal.P.day and h=cal.P.hour and mi=cal.P.minute and sec=cal.P.second in
  match style with P.Date->Printf.sprintf "%04d-%02d-%02d" y mo d
  |P.Clock->Printf.sprintf "%02d:%02d:%02d" h mi sec
  |P.Date_clock->Printf.sprintf "%04d-%02d-%02d+%02d:%02d:%02d" y mo d h mi sec);
 format_ls=(fun name cal->Printf.sprintf "%s %2d %02d:%02d" name cal.P.day cal.P.hour cal.P.minute);
 format_ctime=(fun name cal->Printf.sprintf "%s %s %2d %02d:%02d:%02d %d" "Thu" name cal.P.day cal.P.hour cal.P.minute cal.P.second cal.P.year);
 format_calendar=(fun time->let (year,month,day),((hour,minute,second),_)=tm_of time in {P.year;month;day;hour;minute;second});
 format_month=(fun month->months.(month-1));
 format_display=(fun e->e.display);format_rel=(fun e->e.rel);format_start_path=(fun e->e.start);
 format_basename=Filename.basename;format_dirname=Filename.dirname;format_contains=String.contains;
 format_size=(fun e->Vfs.size e.node);format_depth=(fun e->e.depth);format_mode=(fun e->e.node.mode);
 format_ino=(fun e->e.node.ino);format_nlink=(fun e->e.node.nlink);format_mtime=(fun e->e.node.mtime);
 format_kind=(fun e link->kind_view(if link then e.lnode else e.node));
 format_length=String.length;format_get=String.get;format_sub=String.sub;format_code=Char.code;
 format_make=String.make;format_word=Fun.id;
 format_buffer=Buffer.create;format_add=(fun b c->Buffer.add_char b c;b);
 format_append=(fun b s->Buffer.add_string b s;b);format_contents=Buffer.contents
}
let format_with native entry text=
 let rec loop state=match P.format_step native entry state with
 |P.Format_done text->text|P.Format_more next->loop next in loop(P.format_start native text)
let printf_directive=format_with intrinsics
let ls_time=P.ls_time intrinsics
