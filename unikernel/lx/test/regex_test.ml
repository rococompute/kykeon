module O=Ocaml_regex_reference
module N=Regex
let checked=ref 0
let fail message=failwith("regex differential: "^message)
let error = function O.Bad message|N.Bad message->"Bad:"^message|e->Printexc.to_string e
let observe f=try Ok(f())with e->Error(error e)
let signature re text=
 match Re.exec_opt re text with None->None|Some group->Some(List.init 5(fun k->observe(fun()->Re.Group.offset group k,Re.Group.get group k)))
let native={Regex_parser_adapter.intrinsics with
 Regex_parser.r_char=O.Re.char;r_range=O.Re.rg;r_alt=O.Re.alt;r_complement=O.Re.compl;r_sequence=O.Re.seq;
 r_repeat=O.Re.rep;r_repeat_one=O.Re.rep1;r_optional=O.Re.opt;r_repeat_count=O.Re.repn;
 r_greedy=O.Re.greedy;r_nongreedy=O.Re.non_greedy;r_group=O.Re.group;r_nocase=O.Re.no_case;
 native_integer=O.native_integer;native_integer_option=O.native_integer_option;native_character=O.native_character;native_find=O.native_find}
let compare ?after ?(kind=0) syntax text=
 let old_syntax=match syntax with N.Bre->O.Bre|N.Ere->O.Ere|N.Rust->O.Rust in
 let reset old=O.reset ?after ~on_fault:(fun()->if kind=1 then(if old then raise(O.Bad "injected regex primitive fault")else raise(N.Bad "injected regex primitive fault"))else if kind=2 then invalid_arg "injected regex primitive fault"else failwith "injected regex primitive fault")()in
 reset true;
 let old=observe(fun()->O.parse old_syntax text)in let expected= !(O.primitive_trace)in
 reset false;
 let fresh=observe(fun()->N.parse_with native syntax text)in
 let trace= !(O.primitive_trace)in
 incr checked;
 if expected<>trace then fail(Printf.sprintf "constructor graph/order pattern=%S"text);
 let results=match old,fresh with
  |Error a,Error b->a=b
  |Ok(a,ga),Ok(b,gb)->ga=gb &&
   observe(fun()->List.map(signature(Re.compile a))["";"a";"b";"abc";"a\nb";"Aa0";"\000\255"]) =
   observe(fun()->List.map(signature(Re.compile b))["";"a";"b";"abc";"a\nb";"Aa0";"\000\255"])
  |_->false in
 if not results then fail(Printf.sprintf "pattern=%S syntax=%s"text(match syntax with N.Bre->"bre"|N.Ere->"ere"|N.Rust->"rust"))
let ()=
 let patterns=["";"a";"[a]";"[]a]";"[^]a]";"[a-z]";"[z-a]";"[a-\\d]";"[[:word:]]";"[[:bad:]]";"[[:bad]]";"[[.a.]]";"[[=a=]]";"[[.ab.]]";
 "\\x";"\\x1";"\\x1g";"\\x41";"\\x{41}";"\\x{}";"\\x{100}";"\\x{7fffffffffffffff}";"[\\x{7fffffffffffffff}]";
 "a{}";"a{,}";"a{1,2}";"a{2,1}";"a{99999999999999999999}";"a{99999999999999999999";"a\\{1,2\\}";"(a|b)+";"\\(a\\|b\\)\\+";
 "(?i)a";"(?i:a)";"(?P<x>a)";"(?<x>a)";"(?=a)";"[";"[^";"[\\";"[a-]"]in
 List.iter(fun syntax->List.iter(compare syntax)patterns)[N.Bre;N.Ere;N.Rust];
 let alphabet=['[';']';':';'=';'.';'-';'^';'\\';'a';'x';'1';'{';'}';',']in
 let rec cases depth text=List.iter(fun syntax->compare syntax ("["^text^"]"))[N.Bre;N.Ere;N.Rust];
  if depth>0 then List.iter(fun c->cases(depth-1)(text^String.make 1 c))alphabet in cases 3 "";
 for kind=0 to 2 do for after=0 to 35 do
  List.iter(fun pattern->List.iter(fun syntax->compare ~after ~kind syntax pattern)[N.Bre;N.Ere;N.Rust])
  ["[a-z-\\d[:space:]]";"[^a-\\W]";"[\\x{7f}-\\xFF]";"(a{2,3}|[[:word:]])+";"a{9999999999999999999999999}";"(?i:a)[[.b.]]"]
 done done;
 Printf.printf "regex: %d scanner/parser result and native fault comparisons passed\n%!" !checked
