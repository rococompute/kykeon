module A(X:module type of Before)=struct end
module B(X:module type of After)=struct end
module AB=A(After)
module BA=B(Before)
let require name value=if not value then failwith name
let[@inline never] allocated make=
 Gc.full_major();let start=Gc.allocated_bytes()in
 for _=1 to 1000 do ignore(Sys.opaque_identity(make()))done;
 Gc.allocated_bytes()-.start
let allocation label old fresh=
 let a=allocated old and b=allocated fresh in
 Printf.printf "%s allocation %.0f/%.0f B\n%!" label a b;require label(a=b)
let arguments=["a";"b"]
let key:Before.key={f1=1;c1=1;f2=None;c2=0;kopts="n"}
let edits=Before.myers [|"a";"b"|][|"a";"c"|]
let blocks=Before.blocks edits
let file label lines:Before.dfile={label;lines;missing_nl=false;time=0.}
let left=file "a" [|"a";"b"|]and right=file "b"[|"a";"c"|]
let clock()=0.
let reference _=None
let ctx:Cmd.ctx={cwd="/";env=[];piped=true;out=(fun _->Lwt.return_unit);err=(fun _->Lwt.return_unit);
 stdin=(fun()->Lwt.return "");run=(fun _~stdin:_~out:_->Lwt.return 0)}
let owner_window command=
 let weak=Weak.create 1 and kept=ref None in
 let[@inline never] create()=
  let owner=Bytes.make 1048576 'x'in Weak.set weak 0(Some owner);
  let ctx={ctx with Cmd.out=(fun _->require"original context owner"(Bytes.length owner=1048576);Lwt.return_unit)}in
  kept:=Some(command ctx)
 in
 create();Gc.full_major();Gc.full_major();let live=Weak.check weak 0 in
 let[@inline never] invoke()=match !kept with Some f->ignore(f [])|None->assert false in
 invoke();kept:=None;Gc.full_major();Gc.full_major();live,Weak.check weak 0
let ()=
 Vfs.now:=(fun()->0.);
 require"original direct aliases"(
  Before.split_keep_last==After.split_keep_last && Before.parse_key==After.parse_key && Before.is_blank==After.is_blank &&
  Before.fields==After.fields && Before.key_text==After.key_text && Before.leading_number==After.leading_number &&
  Before.human==After.human && Before.version_compare==After.version_compare && Before.compare_by==After.compare_by &&
  Before.tr_set==After.tr_set && Before.myers==After.myers && Before.blocks==After.blocks && Before.iso_time==After.iso_time &&
  Before.range_u==After.range_u && Before.range_n==After.range_n && Before.format_normal==After.format_normal && Before.digest==After.digest);
 require"original public tables/cells"(Before.days==After.days && Before.months_long==After.months_long && Before.rng==After.rng && Before.read_inputs==After.read_inputs);
 require"generic integer Myers"(Before.myers[|1;2|][|2;3|]=After.myers[|1;2|][|2;3|]);
 require"generic bytes Myers"(Before.myers[|Bytes.of_string"x"|][|Bytes.of_string"y"|]=After.myers[|Bytes.of_string"x"|][|Bytes.of_string"y"|]);
 let old=owner_window Before.cat and fresh=owner_window After.cat in
 require"natural partial context ownership"(old=fresh && fst old && not(snd old));
 allocation"split"(fun()->Before.split_keep_last '\n' "a\nb\n")(fun()->After.split_keep_last '\n' "a\nb\n");
 allocation"key parse"(fun()->Before.parse_key "2.1,4.2n")(fun()->After.parse_key "2.1,4.2n");
 allocation"blank"(fun()->Before.is_blank '\t')(fun()->After.is_blank '\t');
 allocation"fields default"(fun()->Before.fields "a b")(fun()->After.fields "a b");
 allocation"fields optional"(fun()->Before.fields ~tab:',' "a,b")(fun()->After.fields ~tab:',' "a,b");
 allocation"key text"(fun()->Before.key_text ~tab:',' key "12,34")(fun()->After.key_text ~tab:',' key "12,34");
 allocation"leading number"(fun()->Before.leading_number " 42.5x")(fun()->After.leading_number " 42.5x");
 allocation"human"(fun()->Before.human "1.2k")(fun()->After.human "1.2k");
 allocation"version"(fun()->Before.version_compare "v1.9" "v1.12")(fun()->After.version_compare "v1.9" "v1.12");
 allocation"comparison"(fun()->Before.compare_by "n" "10" "2")(fun()->After.compare_by "n" "10" "2");
 allocation"tr set"(fun()->Before.tr_set "a-c")(fun()->After.tr_set "a-c");
 allocation"generic Myers"(fun()->Before.myers[|1;2|][|2;3|])(fun()->After.myers[|1;2|][|2;3|]);
 allocation"blocks"(fun()->Before.blocks edits)(fun()->After.blocks edits);
 allocation"timestamp"(fun()->Before.iso_time 0.)(fun()->After.iso_time 0.);
 allocation"range u"(fun()->Before.range_u 1 4)(fun()->After.range_u 1 4);
 allocation"range n"(fun()->Before.range_n 1 4)(fun()->After.range_n 1 4);
 allocation"normal diff"(fun()->Before.format_normal left right blocks)(fun()->After.format_normal left right blocks);
 allocation"digest"(fun()->Before.digest "sha256" "payload")(fun()->After.digest "sha256" "payload");
 allocation"join labels"(fun()->Before.join_lines ~sep:'\n'~final:true arguments)(fun()->After.join_lines ~sep:'\n'~final:true arguments);
 allocation"range parser"(fun()->Before.parse_list "1,3-5")(fun()->After.parse_list "1,3-5");
 allocation"unified diff"(fun()->Before.format_unified ~context:3 left right blocks)(fun()->After.format_unified ~context:3 left right blocks);
 allocation"strftime"(fun()->Before.strftime "%Y-%m-%d" 0.)(fun()->After.strftime "%Y-%m-%d" 0.);
 allocation"parse date"(fun()->Before.parse_date 0. "1970-01-01")(fun()->After.parse_date 0. "1970-01-01");
 allocation"date options"(fun()->Before.date_options ~clock ~reference ["+%s"])(fun()->After.date_options ~clock ~reference ["+%s"]);
 allocation"cat"(fun()->Before.cat ctx [])(fun()->After.cat ctx []);
 allocation"word count"(fun()->Before.wc ctx [])(fun()->After.wc ctx []);
 allocation"head optional"(fun()->Before.head_tail ~tail:false ctx [])(fun()->After.head_tail ~tail:false ctx []);
 allocation"facade initialization"(fun()->let module M=Before_build.Make()in M.cat)
  (fun()->let module M=After_build.Make()in M.cat);
 print_endline"PASS: complete Textutil API, direct aliases, generic inputs, original tables/cells, natural partial context ownership and exact allocation."
