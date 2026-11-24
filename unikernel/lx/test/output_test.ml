module R=Ocaml_output_reference
module P=Shell_output_native
module A=Shell_output_adapter
let checked=ref 0
let same label expected actual=incr checked;if expected<>actual then begin
 Printf.eprintf "Output mismatch #%d: %s\n" !checked label;failwith "output policy differs"end
let intrinsics={P.intrinsics with
 P.native_int=R.int_of_string_opt;native_strict_int=R.int_of_string;
 native_format_int=(fun kind value->match kind with P.Integer_decimal->R.string_of_int value
 |P.Integer_octal->R.octal value|P.Integer_hex->R.hex value|P.Integer_upper_hex->R.upper_hex value);
 native_float=R.float_of_string_opt;native_float_of_word=R.float_of_int;
 native_format_float=(fun kind precision value->match kind with P.Floating_fixed->R.fixed precision value
 |P.Floating_scientific->R.scientific precision value|P.Floating_general->R.general precision value)
}
let capture f=R.calls:=[];
 let result=try `Result(f())with Invalid_argument m->`Invalid m|Failure m->`Failure m in
 result,List.rev !(R.calls)
let printf format args=
 let expected=capture(fun()->R.printf_format format args)in
 let actual=capture(fun()->P.format_with intrinsics format args)in
 incr checked;if expected<>actual then begin
  Printf.eprintf "Printf mismatch #%d format=%s args=%s\n" !checked(String.escaped format)(String.concat ","(List.map String.escaped args));
  let dump(result,calls)=Printf.eprintf "result=%s\n"(match result with `Result(text,errors)->Printf.sprintf "%S [%s]"text(String.concat ";" errors)|`Invalid m->"invalid:"^m|`Failure m->"failure:"^m);
   List.iter(fun(name,args)->Printf.eprintf "%s %s\n"name(String.concat ","(List.map String.escaped args)))calls in
  dump expected;dump actual;failwith "printf policy differs"
 end
let echo text=same("echo "^String.escaped text)(R.echo_escapes text)(Shell.echo_escapes text)
let options args=same "options"(R.opt_flags args)(Shell.opt_flags args)
let ()=
 for a=0 to 255 do
  let text=String.make 1(Char.chr a)in echo text;printf text["3";"bad"];options[text;"--";"rest"];
  for b=0 to 255 do
   let text=String.init 2(function 0->Char.chr a|_->Char.chr b)in
   echo text;printf text["3";"bad"];options["-ab";text;"--";"rest"];
   let escaped="\\"^text in echo escaped;printf escaped[]
  done
 done;
 List.iter(fun format->List.iter(printf format)[[];["x"];["bad";"second"];["one";"two";"three"]])
  ["";"literal";"%";"%*";"%.*";"%*.*";"%hl";"%*hl";"%Q";"%5Q";"%*Q";"%s%s";"%c%c";
   "\\c%s";"%b%s";"\\x";"\\0";"\\123";"\\0123";"\\777";"\\xFf";"\\xfg";"\\'\\\"";
   "%999999999999999999999999999999999999999999999s";"%999999999999999999999999999999999999999999999"];
 let values=["";"0";"1";"-1";"08";"010";"0x10";"0o17";"0b11";"0u1";"1_000";"+3";
  string_of_int min_int;string_of_int max_int;"'a";"\"z";"' ";"'\\";"'\255";"1.25";"-0.";"nan";"-nan";"inf";"-inf";
  "1e300";"1e-300";"  7\t";"\0111\011";"\0122\012";"bad";"a b\\c";"stop\\cignored";"\\0123\\xFF"]in
 List.iter(fun conversion->List.iter(fun flags->List.iter(fun width->List.iter(fun precision->
  let format="<%"^flags^width^precision^String.make 1 conversion^">"in
  List.iter(fun value->printf format[value])values
 )["";".0";".1";".4"])["";"1";"8"])["";"-";"+";" ";"#";"0";"+0";"-0";"#0";"+-#"])
 ['s';'b';'q';'c';'d';'i';'u';'o';'x';'X';'f';'F';'e';'E';'g';'G';'z';'\255'];
 List.iter(fun args->List.iter(fun format->printf format args)["%*s";"%.*s";"%*.*s";"%.*d";"%0*x";"%*b";"%.*f";"%.*g"])
  [["-4";"xy"];["4";"xy"];["0";"xy"];["bad";"xy"];["3";"2";"abc"];["'a";"1"]];
 printf "%*s"[string_of_int min_int;"x"];
 printf "%.*s"[string_of_int min_int;"x"];
 printf "%*s"[string_of_int max_int;"x"];
 printf "%.*d"[string_of_int max_int;"1"];
 let rng=Random.State.make[|0x4f555450;0x534f4d41|]in
 let safe_args=["";"0";"1";"-4";"3";"10";"1.5";"-0.";"nan";"inf";"bad";"a b";"'z";"x\\cignored"]in
 let parts=["plain";"\000\255";"%%";"%s";"%*s";"%.*s";"%*.*s";"%d";"%08d";"%+05d";"%#.4x";"%o";"%q";"%b";
  "%c";"%f";"%.2F";"%+g";"%10.3G";"%.*e";"%.*f";"%Q";"\\x";"\\xFF";"\\0123";"\\c"]in
 for _=1 to 10000 do
  let format=String.concat ""(List.init(Random.State.int rng 8)(fun _->List.nth parts(Random.State.int rng(List.length parts))))in
  let args=List.init(Random.State.int rng 9)(fun _->List.nth safe_args(Random.State.int rng(List.length safe_args)))in
  printf format args;
  let text=String.init(Random.State.int rng 128)(fun _->Char.chr(Random.State.int rng 256))in echo text;
  options[text;"-a";"--";"tail"]
 done;
 List.iter(fun text->echo text;printf "%s"[text];printf text[])
  [String.make(1024*1024)'a';String.init 65536(fun i->Char.chr(i mod 256))];
 printf "%s"(List.init 50000(fun _->"x"));
 Printf.printf "PASS: %d output/option result, diagnostic, conversion-trace and exception comparisons match original OCaml, including byte escapes, dynamic widths/precision, signed/float edges, repetition and large inputs.\n" !checked

let () =
  let observe f = fst (capture f) in
  let values=["";"0";"010";"-17";"1.25";"-0.";"nan";"-nan";"inf";"-inf";
    string_of_int min_int;string_of_int max_int;"'a";"bad";"a\\cignored"] in
  List.iter (fun format -> List.iter (fun value ->
    let args=[value] in
    let expected=observe(fun()->A.printf_format format args) in
    let actual=observe(fun()->Shell.printf_format format args) in
    same ("checked native formatting "^format) expected actual) values)
    ["%d";"%o";"%x";"%X";"%+f";"%+e";"%+g";"%E";"%G";"%08.3f";"%q";"%b";"%s"];
  Printf.printf "PASS: 195 actual native conversion and formatting comparisons match the frozen adapter.\n"
