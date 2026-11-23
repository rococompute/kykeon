module O=Ocaml_regex_reference
module N=Regex
(* Standalone RSS probe: run this executable under /usr/bin/time -l. *)
let ()=if Array.length Sys.argv=4 && Sys.argv.(1)="--memory-benchmark" then begin
 let mode=Sys.argv.(2) and length=int_of_string Sys.argv.(3)in
 let bytes=Bytes.make(length+4)'i'in
 Bytes.set bytes 0 '(';Bytes.set bytes 1 '?';Bytes.set bytes(length+2)')';Bytes.set bytes(length+3)'a';
 let text=Bytes.unsafe_to_string bytes in O.tracing:=false;
 let groups=match mode with "old"->snd(O.parse O.Rust text)|"new"->snd(N.parse N.Rust text)|_->invalid_arg "benchmark mode"in
 Printf.printf "%s flags=%d groups=%d\n%!"mode length groups;exit 0
end
let checked=ref 0
let fail message=failwith("regex differential: "^message)
let error = function O.Bad message|N.Bad message->"Bad:"^message|e->Printexc.to_string e
let observe f=try Ok(f())with e->Error(error e)
let signature re text=
 match Re.exec_opt re text with None->None|Some group->Some(List.init 5(fun k->observe(fun()->Re.Group.offset group k,Re.Group.get group k)))
let native={Regex_parser_adapter.intrinsics with
 Regex_parser.r_literal=O.Re.str;r_longest=O.Re.longest;r_char=O.Re.char;r_range=O.Re.rg;r_alt=O.Re.alt;r_complement=O.Re.compl;r_sequence=O.Re.seq;
 r_repeat=O.Re.rep;r_repeat_one=O.Re.rep1;r_optional=O.Re.opt;r_repeat_count=O.Re.repn;
 r_greedy=O.Re.greedy;r_nongreedy=O.Re.non_greedy;r_group=O.Re.group;r_nocase=O.Re.no_case;
 native_integer=O.native_integer;native_integer_option=O.native_integer_option;native_character=O.native_character;native_find=O.native_find}
let compare ?after ?(kind=0) ?(semantics=true) syntax text=
 let old_syntax=match syntax with N.Bre->O.Bre|N.Ere->O.Ere|N.Rust->O.Rust in
 let reset old=O.reset ?after ~on_fault:(fun()->if kind=1 then(if old then raise(O.Bad "injected regex primitive fault")else raise(N.Bad "injected regex primitive fault"))else if kind=2 then invalid_arg "injected regex primitive fault"else failwith "injected regex primitive fault")()in
 reset true;
 let old=observe(fun()->let ast,groups=O.parse old_syntax text in ast,groups,O.token ast)in let expected= !(O.primitive_trace)in
 reset false;
 let fresh=observe(fun()->let ast,groups=N.parse_with native syntax text in ast,groups,O.token ast)in
 let trace= !(O.primitive_trace)in
 incr checked;
 if expected<>trace then fail(Printf.sprintf "constructor graph/order pattern=%S"text);
 let results=match old,fresh with
  |Error a,Error b->a=b
  |Ok(a,ga,ta),Ok(b,gb,tb)->ga=gb && ta=tb && (not semantics ||
   observe(fun()->List.map(signature(Re.compile a))["";"a";"b";"abc";"a\nb";"Aa0";"\000\255"]) =
   observe(fun()->List.map(signature(Re.compile b))["";"a";"b";"abc";"a\nb";"Aa0";"\000\255"]))
  |_->false in
 if not results then fail(Printf.sprintf "pattern=%S syntax=%s"text(match syntax with N.Bre->"bre"|N.Ere->"ere"|N.Rust->"rust"))
let api_compare ?after ?(kind=0) operation icase syntax text=
 let old_syntax=match syntax with N.Bre->O.Bre|N.Ere->O.Ere|N.Rust->O.Rust in
 let reset old=O.reset ?after ~on_fault:(fun()->if kind=1 then(if old then raise(O.Bad "injected regex primitive fault")else raise(N.Bad "injected regex primitive fault"))else if kind=2 then invalid_arg "injected regex primitive fault"else failwith "injected regex primitive fault")()in
 let samples=["";"a";"b";"Aa";"a\nb";"\000\255"]in
 reset true;
 let old=observe(fun()->match operation with
 |0->(match O.to_re ~icase old_syntax text with Error error->`Error error|Ok(ast,groups)->`Tree(groups,O.token ast))
 |1->(match O.compile ~icase old_syntax text with Error error->`Error error|Ok result->`Engine(result.O.groups,List.map(signature result.re)samples))
 |_->let result=O.fixed ~icase text in `Engine(result.O.groups,List.map(signature result.re)samples))in
 let expected= !(O.primitive_trace)in
 reset false;
 let fresh=observe(fun()->match operation with
 |0->(match N.to_re_with native ~icase syntax text with Error error->`Error error|Ok(ast,groups)->`Tree(groups,O.token ast))
 |1->(match N.compile_with native ~compile:O.Re.compile ~icase syntax text with Error error->`Error error|Ok result->`Engine(result.N.groups,List.map(signature result.re)samples))
 |_->let result=N.fixed_with native ~compile:O.Re.compile ~icase text in `Engine(result.N.groups,List.map(signature result.re)samples))in
 incr checked;if old<>fresh || expected<> !(O.primitive_trace)then fail("public API result/scope/order "^text)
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
 let grammar=['a';'(';')';'|';'\\';'*';'+';'?';'^';'$';'[';']']in
 let rec grammar_cases depth text=List.iter(fun syntax->compare syntax text)[N.Bre;N.Ere;N.Rust];
  if depth>0 then List.iter(fun c->grammar_cases(depth-1)(text^String.make 1 c))grammar in grammar_cases 4 "";
 let random=Random.State.make[|0x3e6e;0x2026|]in
 for _=1 to 3000 do let text=String.init(Random.State.int random 80)(fun _->Char.chr(Random.State.int random 256))in
  List.iter(fun syntax->compare syntax text)[N.Bre;N.Ere;N.Rust]done;
 List.iter(fun text->List.iter(fun syntax->compare syntax text)[N.Bre;N.Ere;N.Rust])
 ["(?abc)a";"(?-i)a";"(?i-s:a)";"(?i)a|b";"a(?i)b|c";"((?i)a)b";"(?P=name)";"(?<=a)";
  "(?<>a)";"(?<=>a)";"(?<name>a)(?:b)(c)";"(?i=)";"a{,2}?";"a{2,}?";"a{,}";"a{}";"a{3";"a{3x}";"^*+?";"a***??+";
  "\\)";"$\\|^a";"(a|b)|(c|d)";"((a)(b))";"[a-\\D]";"[[.a.]-z]"];
 List.iter(fun number->List.iter(fun syntax->compare ~semantics:false syntax("a{"^number^",}")) [N.Bre;N.Ere;N.Rust])
 ["4611686018427387903";"4611686018427387904";"999999999999999999999999"];
 for operation=0 to 2 do for kind=0 to 2 do for after=0 to 32 do
  List.iter(fun icase->List.iter(fun syntax->List.iter(fun text->api_compare ~after ~kind operation icase syntax text)
   ["a";"(a|b)+";"(?i:a)b";"[a-z]";"(";"a{2,1}"]) [N.Bre;N.Ere;N.Rust])[false;true]
 done done done;
 for code=0 to 255 do let c=Char.chr code in incr checked;
  if O.word_char c<>N.word_char c || O.hexval c<>N.hexval c then fail "byte helper" done;
 List.iter(fun name->incr checked;let old=observe(fun()->O.posix_class name)and fresh=observe(fun()->N.posix_class name)in
   match old,fresh with Ok a,Ok b when a==b->()|Error a,Error b when a=b->()|_->fail "named class")
  ["alpha";"digit";"alnum";"upper";"lower";"space";"blank";"punct";"print";"graph";"cntrl";"xdigit";"word";"";"Alpha";"\000"];
 List.iter(fun flags->compare N.Rust("(?"^flags^")a|b");
  compare N.Rust("(?"^flags^":a)b");compare N.Rust("(?"^flags^"P<x>a)"))
  ["";"i";"-";"-i";"i-";"ii-i";"aia";"unknown";"i-a";"a-i";"i--i"];
 O.tracing:=false;
 let large syntax text = let old_syntax=match syntax with N.Bre->O.Bre|N.Ere->O.Ere|N.Rust->O.Rust in
  let old=observe(fun()->snd(O.parse old_syntax text))in let fresh=observe(fun()->snd(N.parse syntax text))in
  incr checked;if old<>fresh then fail "large unbounded parser"in
 large N.Rust("(?i"^String.make 1048576 'i'^")a");
 large N.Ere("a{"^String.make 1048576 '1'^"}");
 large N.Ere(String.make 300 '('^"a"^String.make 300 ')');
 large N.Ere(String.concat "|"(List.init 20000(fun _->"a")));
 O.reset();
 Printf.printf "regex: %d scanner/parser result and native fault comparisons passed\n%!" !checked
