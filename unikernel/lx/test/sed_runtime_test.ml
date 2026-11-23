module N = Sed
module O = Ocaml_sed_runtime_reference
let count = ref 0
let observe f = try Ok (f ()) with
  | N.Sed_error s | O.Sed_error s -> Error ("sed:" ^ s)
  | e -> Error (Printexc.to_string e)
let check label old fresh = incr count; if old <> fresh then failwith ("sed runtime: " ^ label)
let rec old_state xs = List.concat_map (fun i -> (i.O.active,i.range_end) :: (match i.cmd with O.Block b -> old_state b | _ -> [])) xs
let rec new_state xs = List.concat_map (fun i -> (i.N.active,i.range_end) :: (match i.cmd with N.Block b -> new_state b | _ -> [])) xs
let old_result r = r.O.output,r.status,r.writes
let new_result r = r.N.output,r.status,r.writes
let compare script text quiet sep =
  let old = O.parse ~ere:true script and fresh = N.parse ~ere:true script in
  for _ = 1 to 3 do
    let ot = ref [] and nt = ref [] in
    let read trace file = trace := file :: !trace; if file = "missing" then None else Some ("<" ^ file ^ ">") in
    let a = observe (fun () -> old_result (O.execute old ~quiet ~sep ~read_file:(read ot) ~filename:"fixture" (O.split_input ~sep text))) in
    let b = observe (fun () -> new_result (N.execute fresh ~quiet ~sep ~read_file:(read nt) ~filename:"fixture" (N.split_input ~sep text))) in
    check script (a,!ot,old_state old) (b,!nt,new_state fresh)
  done
let callback_case script fault =
  let old = O.parse ~ere:true script and fresh = N.parse ~ere:true script in
  let oi = O.split_input ~sep:'\n' "a\nb\na" and ni = N.split_input ~sep:'\n' "a\nb\na" in
  let ot = ref [] and nt = ref [] and oc = ref 0 and nc = ref 0 in
  let event trace counter lines state name =
    trace := (name,Array.to_list lines,state ()) :: !trace;
    if !counter = fault then failwith "injected runtime fault";
    incr counter;
    (* A regex/read callback can replace future input elements. *)
    lines.(min 2 !counter) <- "a changed"
  in
  let orx regex text = event ot oc oi.lines (fun () -> old_state old) ("match:" ^ text); Regex.matches regex text in
  let nrx regex text = event nt nc ni.lines (fun () -> new_state fresh) ("match:" ^ text); Regex.matches regex text in
  let ord file = event ot oc oi.lines (fun () -> old_state old) ("read:" ^ file); Some "raw" in
  let nrd file = event nt nc ni.lines (fun () -> new_state fresh) ("read:" ^ file); Some "raw" in
  let os regex parts ~global ~nth text = event ot oc oi.lines (fun () -> old_state old) ("sub:" ^ text); O.substitute regex parts ~global ~nth text in
  let ns regex parts ~global ~nth text = event nt nc ni.lines (fun () -> new_state fresh) ("sub:" ^ text); N.substitute regex parts ~global ~nth text in
  let a = observe (fun () -> old_result (O.execute_with ~regex_matches:orx ~substitute:os old ~quiet:false ~sep:'\n' ~read_file:ord ~filename:"x" oi)) in
  let b = observe (fun () -> new_result (N.execute_with ~regex_matches:nrx ~substitute:ns fresh ~quiet:false ~sep:'\n' ~read_file:nrd ~filename:"x" ni)) in
  check ("callbacks " ^ script) (a,!ot,old_state old,Array.to_list oi.lines) (b,!nt,new_state fresh,Array.to_list ni.lines)
let run_runtime () =
  let commands = ["";"p";"n;p";"N;P;D";"N;D";"h;H;g;G;x;p";"z;=";"l;F";"q 7";"Q 9";
    "a appended";"i inserted";"c changed";"r file\nr missing\nw result";"w /dev/stdout";
    "s/a/A/gp";"s/(a*)/\\u\\1&/g";"s/a/A/;t yes;d;:yes;p";"b done;d;:done;p";
    "b absent";"{p;{s/a/A/g;p};p}";"1,2{p;d}";"0,/a/{p;w result\n}";"2,+1c changed";
    ":x;p;b end;:x;d;:end";"s/a/x/;s//y/g";"/a/r file\n/a/a tail"] in
  let addresses = ["";"1";"$";"/a/";"//";"0";"0~2";"1,2";"2,1";"1,$";"0,/a/";"1,//";"1,+2";"2,~3";"0,//"] in
  let inputs = ["";"a";"a\n";"b\na\nb\na\n";"a\nb\nc";"\000a\000b\000";"\na\n\n"] in
  List.iter (fun script -> List.iter (fun text -> List.iter (fun quiet -> List.iter (fun sep -> compare script text quiet sep) ['\n';'\000']) [true;false]) inputs) commands;
  List.iter (fun address -> List.iter (fun text -> compare (address ^ "{s/a/A/;p}") text false '\n'; compare (address ^ "!c changed") text true '\n') inputs) addresses;
  List.iter (fun script -> for fault = 0 to 20 do callback_case script fault done)
    ["0,/a/{p;s/a/A/;r file\n};p";"/a/,/b/{r file\na tail\nN;P;D}";"s/a/x/;t yes;:yes;r file\nw first\nw second"];
  let shared_old = O.parse ~ere:true "1,2p" and shared_new = N.parse ~ere:true "1,2p" in
  let oi=List.hd shared_old and ni=List.hd shared_new in
  let a=O.execute [oi;oi] ~quiet:true ~sep:'\n' ~read_file:(fun _->None) ~filename:"x" (O.split_input ~sep:'\n' "a\nb\nc") in
  let b=N.execute [ni;ni] ~quiet:true ~sep:'\n' ~read_file:(fun _->None) ~filename:"x" (N.split_input ~sep:'\n' "a\nb\nc") in
  check "aliased instruction" (old_result a,old_state [oi;oi]) (new_result b,new_state [ni;ni]);
  let looping_old=O.parse ~ere:true ":loop;s/a/a/;t loop;p" and looping_new=N.parse ~ere:true ":loop;s/a/a/;t loop;p" in
  let oc=ref 0 and nc=ref 0 in
  let original_old = match (List.nth looping_old 1).O.cmd with O.Subst s -> s.repl | _ -> assert false in
  let original_new = match (List.nth looping_new 1).N.cmd with N.Subst s -> s.repl | _ -> assert false in
  let os _ parts ~global:_ ~nth:_ text = if parts != original_old then failwith "oracle replacement identity"; incr oc; text, !oc <= 150000 in
  let ns _ parts ~global:_ ~nth:_ text = if parts != original_new then failwith "runtime replacement identity"; incr nc; text, !nc <= 150000 in
  let a=O.execute_with ~regex_matches:Regex.matches ~substitute:os looping_old ~quiet:true ~sep:'\n' ~read_file:(fun _->None) ~filename:"x" (O.split_input ~sep:'\n' "a\n") in
  let b=N.execute_with ~regex_matches:Regex.matches ~substitute:ns looping_new ~quiet:true ~sep:'\n' ~read_file:(fun _->None) ~filename:"x" (N.split_input ~sep:'\n' "a\n") in
  check "unbounded branch loop and replacement identity" (old_result a,!oc) (new_result b,!nc);
  (* Large linear paths: labels/PC, cycles, writes and queued append flushing. *)
  let label = List.hd (N.parse ~ere:true ":label") in
  let code = List.init 200000 (fun _ -> label) in
  let r=N.execute code ~quiet:true ~sep:'\n' ~read_file:(fun _->None) ~filename:"x" (N.split_input ~sep:'\n' "a") in
  check "large label program" ("",0,[]) (new_result r);
  let text = String.make 1048576 'a' in
  compare "s/a/x/g" text false '\n';
  let lines=Array.make 200000 "a" in
  let r=N.execute [] ~quiet:false ~sep:'\n' ~read_file:(fun _->None) ~filename:"x" {N.lines;last_missing_nl=false} in
  check "large cycle stream" 400000 (String.length r.output);
  let append = List.hd (N.parse ~ere:true "a tail") in
  let r=N.execute (List.init 200000 (fun _ -> append)) ~quiet:true ~sep:'\n' ~read_file:(fun _->None) ~filename:"x" (N.split_input ~sep:'\n' "a\n") in
  check "large append queue" 1000000 (String.length r.output);
  let writes=List.init 50000 (fun n -> {N.a1=None;a2=None;neg=false;cmd=N.WriteFile ("file" ^ string_of_int n);active=false;range_end=0}) in
  let r=N.execute writes ~quiet:true ~sep:'\n' ~read_file:(fun _->None) ~filename:"x" (N.split_input ~sep:'\n' "a\n") in
  check "large write list" 50000 (List.length r.writes);
  check "large writes order" ("file0","a\n") (List.hd r.writes);
  check "large writes tail" ("file49999","a\n") (List.hd (List.rev r.writes));
  Printf.printf "sed runtime: %d state/trace/result/fault comparisons passed\n" !count

let () = match Array.to_list Sys.argv with
  | [_;"--suffix-benchmark";kind;size] -> Sed_runtime_command_checks.benchmark_backup kind (int_of_string size)
  | _ -> run_runtime (); Sed_runtime_command_checks.run ()
