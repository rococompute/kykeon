module P=Find_format
module A=Find_format_adapter
module R=Ocaml_find_format_reference
let checks=ref 0
let check label a b=incr checks;if a<>b then failwith label
let observe f=try Ok(f())with
 |Findx.Bad s|R.Bad s->Error("Bad:"^s)
 |e->Error(Printexc.to_string e)
let native_args={A.arguments with P.argument_int=R.int_of_string_opt}
let numeric fn oldfn s=
 R.calls:=[];R.fault_after:=None;
 let expected=observe(fun()->oldfn s)in let old_calls=List.rev !R.calls in
 R.calls:=[];
 let actual=observe(fun()->fn s)in let new_calls=List.rev !R.calls in
 check(Printf.sprintf "numeric %S" s)(expected,old_calls)(actual,new_calls);
 for fault=0 to List.length old_calls-1 do
  R.calls:=[];R.fault_after:=Some fault;let expected=observe(fun()->oldfn s)in let old_calls=List.rev !R.calls in
  R.calls:=[];R.fault_after:=Some fault;let actual=observe(fun()->fn s)in let new_calls=List.rev !R.calls in
  check "numeric fault prefix" (expected,old_calls)(actual,new_calls)
 done;R.fault_after:=None
let size s=match A.size_units_with native_args s with Ok value->value|Error message->raise(R.Bad message)
let number s=match A.num_cmp_with native_args s with Ok value->value|Error message->raise(R.Bad message)
let perm=A.parse_perm_with native_args
let native={A.intrinsics with
 P.format_int=R.int_of_string_opt;
 format_integer=(fun style n->match style with
  |P.Decimal->R.string_of_int n|P.Octal->R.Printf.sprintf "%o" n|P.Two_digits->R.Printf.sprintf "%02d" n
  |P.Four_digits->R.Printf.sprintf "%04d" n|P.Space_two->R.Printf.sprintf "%2d" n);
 format_raw_time=R.Printf.sprintf "%.10f";
 format_calendar=(fun t->let(y,mo,d),((h,mi,s),_)=R.tm_of t in {P.year=y;month=mo;day=d;hour=h;minute=mi;second=s});
 format_date=(fun style cal->let y=cal.P.year and mo=cal.P.month and d=cal.P.day and h=cal.P.hour and mi=cal.P.minute and sec=cal.P.second in
  match style with P.Date->R.Printf.sprintf "%04d-%02d-%02d" y mo d
  |P.Clock->R.Printf.sprintf "%02d:%02d:%02d" h mi sec
  |P.Date_clock->R.Printf.sprintf "%04d-%02d-%02d+%02d:%02d:%02d" y mo d h mi sec);
 format_ls=(fun name cal->R.Printf.sprintf "%s %2d %02d:%02d" name cal.P.day cal.P.hour cal.P.minute);
 format_ctime=(fun name cal->R.Printf.sprintf "%s %s %2d %02d:%02d:%02d %d" "Thu" name cal.P.day cal.P.hour cal.P.minute cal.P.second cal.P.year);
 format_size=(fun(e:A.entry)->R.Vfs.size e.node);
 format_basename=R.Filename.basename;format_dirname=R.Filename.dirname
}
let make_entries display start depth mode time size kind lkind=
 let node={Vfs.ino=77;kind=(match kind with 0->Vfs.File{data=Vfs.Disk{off=0;size}}|1->Vfs.Dir(Hashtbl.create 1)|2->Vfs.Symlink "target"|3->Vfs.Chr "null"|_->Vfs.Builtin "echo");mode;mtime=time;nlink=3}in
 let lnode=if lkind then {node with Vfs.ino=78;kind=Vfs.Symlink "link-target";mode=0o777}else node in
 let old={R.display;rel="sub/relative";node;lnode;depth;start;pruned=false}in
 let current={A.display;rel="sub/relative";node;lnode;depth;start;pruned=false}in old,current
let format ?(faults=false) ?(mutate=false) display start depth mode time size kind lkind fmt=
 let run old fault=
  let e,n=make_entries display start depth mode time size kind lkind in
  R.calls:=[];R.fault_after:=fault;
  R.hook:=(fun name->if mutate && name="size" then (e.node.mode<-0o642;e.node.mtime<-1234567890.;e.node.nlink<-42));
  let outcome=observe(fun()->if old then R.printf_directive e fmt else A.format_with native n fmt)in
  let trace=List.rev !R.calls in R.fault_after:=None;R.hook:=(fun _->());outcome,trace in
 let expected=run true None and actual=run false None in
 check(Printf.sprintf "format %S" fmt)expected actual;
 if faults then for fault=0 to List.length(snd expected)-1 do
  check(Printf.sprintf "format %S fault %d" fmt fault)(run true(Some fault))(run false(Some fault))done
let ()=
 let integers=[min_int;min_int+1;-1073741824;-1025;-1024;-513;-512;-1;0;1;511;512;1023;1024;1073741824;max_int-1;max_int]in
 let specs=["";"+";"-";"/";"c";"w";"b";"k";"M";"G";"+c";"-G";"u+x";"g=r";"a+rwx";"ug+rw,o=x";
 "u-rwx";"ugoa";",,";"+0";"-0";"0o777";"0x1f";" 3";"3 ";"1_2";"+1_2k";"-.";"nan"]in
 List.iter(fun s->numeric size R.size_units s;numeric number R.num_cmp s;numeric perm R.parse_perm s)specs;
 List.iter(fun n->List.iter(fun prefix->List.iter(fun suffix->let spec=prefix^string_of_int n^suffix in
  numeric size R.size_units spec;numeric number R.num_cmp spec;numeric perm R.parse_perm spec)["";"c";"w";"b";"k";"M";"G"])["";"+";"-"])integers;
 for mode=0 to 8191 do
  for kind=0 to 4 do let old,current=make_entries "p" "p" 0 mode 0. 0 kind false in
   check "permission text"(R.perm_string old.node)(Findx.perm_string current.node);
   check "kind character"(R.kind_char old.node)(Findx.kind_char current.node)
  done
 done;
 List.iter(fun value->List.iter(fun count->List.iter(fun cmp->check "signed comparison"(R.cmp_ok cmp value count)(Findx.cmp_ok cmp value count))[`Eq;`Gt;`Lt])integers)integers;
 let times=[0.;-1.;1234567890.;nan;infinity;neg_infinity;1e99;-1e99;253402300799.;-62167219200.]in
 List.iter(fun time->
  R.calls:=[];let old=observe(fun()->R.ls_time time)in let trace=List.rev !R.calls in
  R.calls:=[];let current=observe(fun()->P.ls_time native time)in
  check "ls time conversion/render order"(old,trace)(current,List.rev !R.calls))times;
 for code=0 to 255 do
  List.iter(fun width->let fmt="x%"^width^String.make 1(Char.chr code)^"|tail" in
   format ~faults:true "./a/file" "./a" (-1) 0o6751 1234567890. max_int 0 true fmt)
   ["";"0";"10";"-12";".3";"2.3";"--3"];
  format "x" "x" 0 0 0. 0 0 false ("\\"^String.make 1(Char.chr code))
 done;
 List.iter(fun suffix->List.iter(fun prefix->format ~faults:true ~mutate:true "a" "a" max_int min_int nan min_int 0 true(prefix^suffix))
  ["";"%s%M%n%T@";"%h%p%f";"%k%b%s"])
  ["%T@ %AY %Cm %Td %TH %TM %TS %TF %TT %T+ %T?";"%t %a %c";"%";"%---";"%10";"\\";"%99999999999999999999999p";
   "%4611686018427387903p"];
 let rng=Random.State.make[|479;155|]in
 let alphabet="%\\pPfhHsmbkdyYMuUgGiTACta@FY+HMSnrl0123456789.-q "in
 let random n=String.init(Random.State.int rng n)(fun _->alphabet.[Random.State.int rng(String.length alphabet)])in
 for _=1 to 15000 do
  let fmt=random 90 in
  format ~mutate:(Random.State.bool rng) (random 25) (random 12) (List.nth integers(Random.State.int rng(List.length integers)))
   (Random.State.bits rng) (List.nth times(Random.State.int rng(List.length times)))
   (List.nth integers(Random.State.int rng(List.length integers))) (Random.State.int rng 5)(Random.State.bool rng)fmt;
  let spec=random 35 in numeric size R.size_units spec;numeric number R.num_cmp spec;numeric perm R.parse_perm spec
 done;
 format "a" "a" 0 0o644 0. 0 0 false(String.make 1000000 'x');
 Printf.printf "Find formatting: %d numeric/permission/printf results, ordered primitive and fault-prefix comparisons passed\n" !checks
