(* The oracle is the unchanged pre-migration textutil module. Compare the
   production commands, including their native adapters, effects and failures. *)
open Lwt.Infix
module R = Ocaml_textutil_reference
module T = Textutil
module P = Textutil_core
let checked = ref 0
let same label expected actual =
  incr checked;
  if expected <> actual then begin
    Printf.eprintf "Textutil mismatch #%d: %s\n" !checked label;
    failwith "textutil differs from original OCaml"
  end
let capture f = try `Result (f ()) with
  | Invalid_argument msg -> `Invalid msg | Failure msg -> `Failure msg
  | Stack_overflow -> `Stack_overflow
exception Fault
let execute ?fault ?(async=false) command args input files =
  Hashtbl.reset (Vfs.entries Vfs.root);
  List.iter (fun d -> ignore (Vfs.mkdir_p d)) ["/work";"/work/dir"];
  Vfs.now := (fun () -> 1700000000.);
  List.iter (fun (name,text) -> Vfs.install ("/work/" ^ name) (Vfs.new_file text)) files;
  let events = ref [] and calls = ref 0 in
  let event name text =
    events := (name,text)::!events;
    let i = !calls in incr calls;
    if Some i = fault then raise Fault;
    if async then Lwt.pause () else Lwt.return_unit in
  let ctx : Cmd.ctx = {
    cwd="/work"; env=[]; piped=true;
    out=(fun text -> event "out" text); err=(fun text -> event "err" text);
    stdin=(fun () -> event "stdin" "" >|= fun () -> input);
    run=(fun _ ~stdin:_ ~out:_ -> assert false);
  } in
  let result = try capture (fun () -> Lwt_main.run (command ctx args)) with Fault -> `Fault in
  let output = match Vfs.lookup ~cwd:"/work" "output" with
    | Some node -> Some (Lwt_main.run (Vfs.read_string node)) | None -> None in
  result,List.rev !events,output
let command ?fault ?async name original migrated args input files =
  let expected = execute ?fault ?async original args input files in
  let actual = execute ?fault ?async migrated args input files in
  incr checked;
  if expected <> actual then begin
    Printf.eprintf "Textutil command mismatch #%d: %s %s stdin=%S\n" !checked name
      (String.concat " " (List.map (Printf.sprintf "%S") args)) input;
    let dump (rc,events,output) =
      Printf.eprintf "result=%s output=%s\n" (match rc with
      |`Result n->string_of_int n|`Invalid s->"invalid:"^s|`Failure s->"failure:"^s|`Stack_overflow->"stack"|`Fault->"fault")
      (match output with None->"none"|Some s->Printf.sprintf "%S" s);
      List.iter (fun (k,v) -> Printf.eprintf "%s %S\n" k v) events in
    dump expected;dump actual;
    failwith "textutil command differs"
  end
let families = [
  "cat",R.cat,T.cat,[[];["-n"];["-b"];["-s"];["-A"];["-e"];["-t"];["-vT"];["-nsbE"];["-u"];["-bad"]];
  "head",R.head_tail ~tail:false,T.head_tail ~tail:false,[[];["-n0"];["-n1"];["-n-1"];["-n+2"];["-c2"];["-c-2"];["-z"];["-n";"0x10"];["-n";"bad"];["-qv"]];
  "tail",R.head_tail ~tail:true,T.head_tail ~tail:true,[[];["-n0"];["-n1"];["-n-1"];["+2"];["-c2"];["-c+2"];["-z"];["-n";"0x10"];["-n";"bad"];["-qv"]];
  "wc",R.wc,T.wc,[[];["-l"];["-m"];["-w"];["-c"];["-L"];["-lwmcL"];["--total=never"];["--bad"]];
  "sort",R.sort,T.sort,[[];["-n"];["-g"];["-h"];["-V"];["-f"];["-d"];["-r"];["-R"];["-u"];["-s"];
    ["-nru"];["-k1"];["-k2.1,2.3nr"];["-k0"];["-k1,0.1"];["-k1,2"];["-t:";"-k2"];["-t:";"-k1.2,2.1"];
    ["-t";""];["-kbad"];["-c"];["-C"];["-cu"];["-cV"];["-ooutput"];["--sort=version"];["--bad"]];
  "uniq",R.uniq,T.uniq,[[];["-c"];["-d"];["-D"];["-u"];["-i"];["-f1"];["-s2"];["-w1"];["-w-1"];["-s-1"];["-z"];["-cDdiu"];["-f2";"-s1";"-w3"];["--bad"]];
  "cut",R.cut,T.cut,[[];["-b1"];["-c1-3"];["-b-2,4-"];["-f1"];["-f2";"-d:"];["-f2";"-d:";"-s"];["-f2-";"-d:";"--output-delimiter=~"];["-c2-";"--complement"];["-z";"-b1"];["-b0"];["-b2-1"];["-f1," ];["--bad"]];
  "tac",R.tac,T.tac,[[]];
  "rev",R.rev,T.rev,[[]];
  "paste",R.paste,T.paste,[[];["-s"];["-d:"];["-d:,"];["-d";"\\0"];["-d";"\\t\\n"];["-z"];["-sd:,\\0"];["--bad"]];
]
let data = ["";"\n";"\n\n";"a";"a\n";"a\nb";"a\n\nb\n\n";"a:a\nb:b\nc\n";
  " a\tB\n a\tb\n a\tb\nZ\n";"a\000b\000\000c";"\t\r\011\012 \n\128\191\192\255\n"]
let () =
  List.iter (fun sep -> for a=0 to 255 do
    let text=String.make 1 (Char.chr a) in
    same "split1" (R.split_keep_last sep text) (T.split_keep_last sep text);
    same "tr-set1" (R.tr_set text) (T.tr_set text);
    for b=0 to 255 do
      let text=String.init 2 (function 0->Char.chr a|_->Char.chr b) in
      same "split2" (R.split_keep_last sep text) (T.split_keep_last sep text);
      if sep='\n' then same "tr-set2" (R.tr_set text) (T.tr_set text)
    done
  done) ['\n';'\000';':'];
  List.iter (fun spec ->
    let range module_parse = match module_parse spec with Error e -> Error e | Ok f ->
      Ok(List.map (fun n->n,f n) [min_int;-1;0;1;2;3;10;255;256;max_int]) in
    same ("range "^spec) (range R.parse_list) (range T.parse_list)
  ) ["";"-";"1";"-1";"1-";"0";"1-0";"0x10";"1_0";"1,2-4,9-";"1-3-5";"2,0,invalid";
     string_of_int max_int;string_of_int min_int;"1-"^string_of_int max_int;"99999999999999999999999999999"];
  List.iter (fun (name,r,t,options) -> List.iter (fun input -> List.iter (fun opts ->
    List.iter (fun operands -> command name r t (opts@operands) input ["a",input;"b","b\n\n";"output","old"])
      (if name="uniq" then [[];["a"];["a";"output"];["missing"];["dir"];["a";"dir"];["a";"missing/path"]]
       else [[];["a"];["missing";"a"];["a";"-";"b"];["dir"];["a";"missing";"-"]])
  ) options) data) families;
  let key_view key = key.R.f1,key.R.c1,key.R.f2,key.R.c2,key.R.kopts in
  let migrated_key_view key = key.T.f1,key.T.c1,key.T.f2,key.T.c2,key.T.kopts in
  let key_specs=["";"0";"1";"2";"1.2";"1.2,2.1";"0.0,0.0";"1,0";"1,2";"2,1";"2.9,1.2b";
    "1,invalid.3r";"1.f,2.b";"2b,3n";"1.99999999999999999999999";"9999999999999999999999";"1,2,3";
    "1.0,2.0r";"1.1b,1.0";"1.1n,1.5r";"1.";"1,2.";"1.0";"1.1nf";
    "1."^string_of_int max_int;string_of_int max_int] in
  let sort_data=["";" ";"a";"a b";" a  b ";"a:b::c:";"0";"000";"0012x";"12x";"1,234.56K";
    "-.5M";" +,2.3e9";" +3. ";"x2";"x10";"x0002";"X\255";"NAN";"-nan";"inf";"-infinity";"1e300";"1e-300";"\128A\t\000"] in
  List.iter (fun spec ->
    same ("parse-key "^spec) (Option.map key_view (R.parse_key spec)) (Option.map migrated_key_view (T.parse_key spec));
    match R.parse_key spec,T.parse_key spec with
    |Some r,Some t -> List.iter (fun line -> List.iter (fun tab ->
      same ("key-text "^spec^" "^String.escaped line)
        (capture(fun()->R.key_text ?tab r line)) (capture(fun()->T.key_text ?tab t line))
    ) [None;Some ':';Some ' ';Some '\000']) sort_data
    | _ -> ()
  ) key_specs;
  List.iter (fun text ->
    same "sort-leading" (R.leading_number text) (T.leading_number text);
    same "sort-human" (R.human text) (T.human text);
    List.iter(fun tab -> same "sort-fields" (R.fields ?tab text) (T.fields ?tab text)) [None;Some ':';Some '\000'];
    List.iter (fun right ->
      same "sort-version" (R.version_compare text right) (T.version_compare text right);
      List.iter (fun opts -> same ("sort-compare "^opts) (R.compare_by opts text right) (T.compare_by opts text right))
        ["";"r";"f";"d";"n";"g";"h";"V";"dnr";"fg";"rn";"ndghV";"M";"b"]
    ) sort_data
  ) sort_data;
  let sort_input=String.concat "\n" sort_data^"\n" in
  List.iter (fun opts -> command "sort complex" R.sort T.sort opts sort_input [])
    [["-g"];["-n"];["-h"];["-V"];["-k1.1n"];["-k1.1n";"-r"];["-k1.1r";"-n"];["-n";"-k1b"];["-s";"-n"];["-u";"-n"]];
  let tr_options=[[];["-d"];["-s"];["-ds"];["-c"];["-cs"];["-ct"];["-dst"];["-C"];["--bad"]] in
  let tr_sets=[[];["a"];["a";"b"];["aab";"xyz"];["a-z";"A-Z"];["a-b";"x"];["abc";""];["";"xyz"];["[:space:]";"_"];
    ["[:bad:]";"Q"];["\\000-\\377";"\\377-\\000"];["abc";"xy"];["a";"b";"c"]] in
  let allbytes=String.init 256 Char.chr in
  List.iter (fun input -> List.iter (fun opts -> List.iter (fun sets -> command "tr" R.tr T.tr (opts@sets) input []) tr_sets) tr_options)
    (allbytes::data);
  List.iter (fun left -> List.iter (fun right -> List.iter (fun opts ->
    command "comm" R.comm T.comm (opts@["a";"b"]) "" ["a",left;"b",right];
    command "cmp" R.cmp T.cmp (opts@["a";"b"]) "" ["a",left;"b",right]
  ) [[];["-1"];["-2"];["-3"];["-123"];["-s"];["-l"];["-b"];["--output-delimiter=~"];["-n0"];["-i2"]]) data) data;
  List.iter (fun n -> List.iter (fun suffix -> List.iter (fun sign ->
    let spec=sign^n^suffix in
    List.iter (fun bytes -> List.iter (fun tail ->
      command "head-tail edges" (R.head_tail ~tail) (T.head_tail ~tail) [(if bytes then "-c" else "-n");spec] "a\nb\nc\n" []
    ) [false;true]) [false;true]
  ) ["";"+";"-"]) ["";"k";"K";"M";"b"])
    ["";"0";"1";"10";" 3 ";"\0112\011";"0x10";"1_000";"+3";"-3";string_of_int max_int;string_of_int min_int;"99999999999999999999999"];
  let rng=Random.State.make[|0x54455854;0x534f4d41|] in
  let alphabet="abAB \t\r\n\000\128\255:,-01239[]\\" in
  let random_text ()=String.init (Random.State.int rng 150) (fun _->alphabet.[Random.State.int rng(String.length alphabet)]) in
  for i=0 to 4999 do
    let input=random_text () in
    let name,r,t,options=List.nth families (Random.State.int rng (List.length families)) in
    let opts=List.nth options(Random.State.int rng(List.length options)) in
    command name r t (opts@(if name="uniq" then ["a";"output"] else ["a";"missing";"-"])) input ["a",input;"output","old"];
    let spec=random_text() in same ("tr random "^String.escaped spec) (R.tr_set spec) (T.tr_set spec);
    command "tr random" R.tr T.tr ((List.nth tr_options(Random.State.int rng(List.length tr_options)))@[spec;random_text()]) input [];
    if i mod 20=0 then for fault=0 to 4 do
      command ~fault ~async:true name r t opts input []
    done
  done;
  (* Repeated set bytes must keep bounded per-input-byte lookup work. The old
     implementation used 256-entry arrays, independent of operand length. *)
  let repeated=String.make 200000 'a'^"b" in
  let replacement=String.make 199999 'x'^"yz" in
  let substantial=String.make 400000 'q'^"aabbaa" in
  List.iter (fun opts -> command "tr repeated-set stress" R.tr T.tr (opts@[repeated;replacement]) substantial [])
    [[];["-s"];["-t"];["-ds"];["-cs"]];
  List.iter (fun (name,r,t,opts) -> List.iter (fun input ->
    command name r t opts input []
  ) [String.make (1024*1024) 'a';String.init 65536(fun i->Char.chr(i mod 256));String.make 50000 '\n'])
  ["cat",R.cat,T.cat,["-A"];"head",R.head_tail ~tail:false,T.head_tail ~tail:false,["-n2"];
   "wc",R.wc,T.wc,["-lwmcL"];"rev",R.rev,T.rev,[];"cut",R.cut,T.cut,["-c1-"];
   "tr",R.tr,T.tr,["-s";"a"]];
  let diff_options=[[];["-u"];["-u0"];["-U";"2"];["-U";"-1"];["-U";string_of_int max_int];["-U";string_of_int min_int];
    ["-q"];["-s"];["-i"];["-w"];["-b"];["-Z"];["-B"];["--strip-trailing-cr"];["-iwu"];
    ["-U";"2";"--label";"old label";"--label";"new label"];["-c"];["-y"];["-e"];["--version"];["--bad"]]in
  List.iter(fun left->List.iter(fun right->List.iter(fun opts->
    List.iter(fun operands->command "diff" R.diff T.diff (opts@operands) left
      ["a",left;"b",right;"dir/a",left;"other/a",right;"other/b","extra\n"])
      [["a";"b"];["-";"b"];["a";"missing"];["dir";"b"];["dir";"other"]]
  )diff_options)data)data;
  List.iter(fun opts->List.iter(fun operands->
    command "diff dirs" R.diff T.diff (opts@operands) "" ["dir/a","a\nb\nc\n";"other/a","a\nB\nc";"other/b","extra\n"];
    for fault=0 to 4 do command ~fault ~async:true "diff effects" R.diff T.diff (opts@operands) "x\ny\n"
      ["dir/a","a\nb\nc\n";"other/a","a\nB\nc";"other/b","extra\n"]done
  )[["dir";"other"];["dir";"missing"];["-";"other/a"];[];["a"];["a";"b";"c"]])
    [["-r"];["-ru"];["-Nru"];["-qNr"];["-Bsru"];["-U";"0";"-r"]];
  Printf.printf "PASS: %d textutil differential comparisons match the original OCaml, including byte sets, range/count overflow, native exceptions, command effects, asynchronous faults, file errors and large inputs.\n" !checked

let () =
 let module Old = Textutil_core_adapter in
 let module Source = Textutil_core_native in
 assert (Source.native.word == Old.native.word && Source.native.index == Old.native.index);
 assert (Source.native.parse_int == Old.native.parse_int && Source.native.substring == Old.native.substring);
 List.iter (fun spec -> assert (Source.parse_list spec = Old.parse_list spec))
   [""; "1-3,5"; "-4,8-"; "2-1"; "0"; "1,2,3,4"; "10000000000000000000000"];
 let raw_key icase fields chars width text =
   Old.uniq_key ~icase ~skip_fields:fields ~skip_chars:chars ~width text in
 let outcome call = try Ok (call ()) with Invalid_argument error -> Error error in
 List.iter (fun (icase,fields,chars,width,text) ->
   assert (outcome (fun () -> Source.uniq_key icase fields chars width text) =
           outcome (fun () -> raw_key icase fields chars width text)))
   [false,0,0,None,"left";
    true,1,0,Some 3,"LEAD TRAIL";
    false,9,2,Some 0,"short";
    true,3,min_int,None,"\tOne Two Three Four"];
 let measure key =
   Gc.full_major ();
   let before = Gc.allocated_bytes () in
   let result = key false 200000 0 None "word" in
   assert (result = "");
   Gc.allocated_bytes () -. before in
 let old = measure raw_key in
 let actual = measure Source.uniq_key in
 assert (actual <= old +. 32768.);
 Printf.printf "PASS: native core ranges, direct primitive aliases and 200,000 key cursor steps preserve results and allocation (%.0f/%.0f).\n"
   old actual
