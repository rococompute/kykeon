module N = Sed
module O = Ocaml_sed_runtime_reference
module R = Sed_runtime
let checked = ref 0
let error = function N.Sed_error message | O.Sed_error message -> "sed:" ^ message | e -> Printexc.to_string e
let phase mode f =
  try
    let promise = f () in
    let initial = match Lwt.state promise with Lwt.Sleep -> "pending" | Lwt.Return _ -> "resolved" | Lwt.Fail _ -> "rejected" in
    if mode = 5 then Lwt.cancel promise;
    let result = if mode = 5 && Lwt.state promise = Lwt.Sleep then Error "uncancelled" else
      try Ok (Lwt_main.run promise) with e -> Error (error e) in
    initial,result
  with e -> "thrown",Error (error e)
let command args mode fault =
  let execute old =
    let trace = ref [] and calls = ref 0 and reads = ref 0 in
    let files = Hashtbl.create 8 in
    List.iter (fun (name,text) -> Hashtbl.replace files name text)
      ["data","a\nb\na";"other","b\na\n";"empty","";"/dir/data","a\nb\n";
       "script","s/a/A/g\np\n";"broken","{";"rfile","first read\n";"-","stdin\na\n"];
    let log event = trace := event :: !trace; let n= !calls in incr calls;n in
    let fault_error () = if mode = 6 || mode = 7 || mode = 8 then
      if old then O.Sed_error "injected callback Sed_error" else N.Sed_error "injected callback Sed_error"
      else Failure "injected command fault" in
    let invoke event work =
      let n=log event in
      if n <> fault then Lwt.return (work ()) else match mode with
      | 1 | 6 -> raise (fault_error ())
      | 2 | 7 -> Lwt.fail (fault_error ())
      | 3 -> Lwt.bind (Lwt.pause ()) (fun () -> Lwt.return (work ()))
      | 4 | 8 -> Lwt.bind (Lwt.pause ()) (fun () -> Lwt.fail (fault_error ()))
      | 5 -> let p,_ = Lwt.task () in Lwt.on_cancel p (fun () -> trace := ("cancel:" ^ event) :: !trace);p
      | _ -> Lwt.return (work ()) in
    let getopt spec args =
      let n=log "getopt" in
      if n=fault && mode<>0 then raise (fault_error ()); Cmd.getopt spec args in
    let read file = invoke ("read:" ^ file) (fun () ->
      let result=match Hashtbl.find_opt files file with Some s -> Ok s | None -> Error "absent" in
      if file="rfile" then (incr reads;Hashtbl.replace files file ("later " ^ string_of_int !reads ^ "\n"));result) in
    let write file text = invoke ("write:" ^ file ^ ":" ^ text) (fun () ->
      if file="readonly" then Error "denied" else (Hashtbl.replace files file text; Ok ())) in
    let out text=invoke ("out:" ^ text) (fun () -> ()) and err text=invoke ("err:" ^ text) (fun () -> ()) in
    let ctx={Cmd.cwd="/";env=[];out;err;stdin=(fun()->failwith "unexpected stdin primitive");piped=false;
      run=(fun _ ~stdin:_ ~out:_->failwith "unexpected run primitive")} in
    let result=phase mode (fun () -> if old then
      O.run_with ~getopt ~read_path:(fun _->read) ~write_path:(fun _->write) ctx args
      else N.run_with {Sed_runtime.CommandIO.getopt=(fun args -> match getopt N.spec args with
        | Ok (opts,operands)->R.Options_ok(opts,operands)|Error message->R.Options_error message);read;write;out;error=err} args) in
    result,List.rev !trace,List.sort compare (Hashtbl.fold (fun k v acc->(k,v)::acc) files []) in
  let old=execute true and fresh=execute false in
  incr checked;
  if old<>fresh then (
    let show (result,trace,_) = Printf.sprintf "%s %s\n%s" (fst result) (match snd result with Ok n->string_of_int n|Error e->e) (String.concat " | " trace) in
    failwith (Printf.sprintf "sed command args=%S mode=%d fault=%d\nOLD %s\nNEW %s" (String.concat " " args) mode fault (show old) (show fresh)))
let joined_alias_regressions () =
  List.iter (fun initial -> List.iter (fun failed -> List.iter (fun delayed ->
    let execute old =
      let earlier=Bytes.of_string initial in let raw=Bytes.unsafe_to_string earlier in
      let outputs=ref [] in
      let read path =
        let result () = if path="a" then Ok raw else (
          Bytes.fill earlier 0 (Bytes.length earlier) 'x';
          if failed then Error "absent" else Ok "b") in
        if delayed then Lwt.bind (Lwt.pause ()) (fun () -> Lwt.return (result ())) else Lwt.return (result ()) in
      let out text=outputs:=text::!outputs;Lwt.return_unit in
      let ctx={Cmd.cwd="/";env=[];out;err=out;stdin=(fun()->assert false);piped=false;
        run=(fun _ ~stdin:_ ~out:_->assert false)} in
      let status=Lwt_main.run (if old then O.run_with ~getopt:Cmd.getopt ~read_path:(fun _->read)
        ~write_path:(fun _ _ _->assert false) ctx ["p";"a";"b"] else
        N.run_with {Sed_runtime.CommandIO.getopt=(fun args->match Cmd.getopt N.spec args with
          |Ok(opts,operands)->R.Options_ok(opts,operands)|Error message->R.Options_error message);
          read;write=(fun _ _->assert false);out;error=out} ["p";"a";"b"]) in
      status,!outputs,List.map (fun text->text==raw) !outputs in
    incr checked;
    if execute true<>execute false then failwith "joined input retained earlier returned string"
  ) [false;true]) [false;true]) ["";"a";"a\n";"a\000";"a\nb"];
  List.iter (fun prefix -> List.iter (fun text -> List.iter (fun sep ->
    let previous_bytes=Bytes.of_string prefix and raw_bytes=Bytes.of_string text in
    let previous=Bytes.unsafe_to_string previous_bytes and raw=Bytes.unsafe_to_string raw_bytes in
    let separator=if previous<>"" && not (Cmd.ends_with (String.make 1 sep) previous) then String.make 1 sep else "" in
    (* Compiler AST and an operator-order probe establish right association. *)
    let old=previous ^ separator ^ raw in
    let fresh=R.join_input sep previous raw in
    incr checked;
    if (old,old==raw,old==previous)<>(fresh,fresh==raw,fresh==previous) then failwith "joined input copy identity";
    Bytes.fill previous_bytes 0 (Bytes.length previous_bytes) 'y';
    Bytes.fill raw_bytes 0 (Bytes.length raw_bytes) 'x';
    if old<>fresh then failwith "joined input copied accumulator alias"
  ) ['\n';'\000']) ["";"a";"b\n"]) ["";"prior";"prior\n"]
let source_backup suffix =
  let rec drive = function
    | R.Command_again work -> drive (R.command_step work)
    | R.Command_return (R.Command_text text) -> text
    | _ -> assert false in
  drive (R.Command_again (R.Work_backup (suffix,"file",0,0,[],fun text -> R.Command_return (R.Command_text text))))
let native_backup suffix = String.concat "file" (String.split_on_char '*' suffix)
let measure_backup operation suffix =
  Gc.full_major ();
  let before=Gc.allocated_bytes () and started=Sys.time () in
  let result=operation suffix in
  result,Gc.allocated_bytes () -. before,Sys.time () -. started
let backup_allocation_guard () =
  (* A leading star forces Work_backup to scan the long ordinary suffix.
     The former byte_is/nat_of_ascii path allocated >600 bytes per input
     byte in native code. This bound permits the explicit action cells but
     rejects that numeric-conversion regression. *)
  let size=1048576 in let suffix="*" ^ String.make size 'x' in
  let expected=native_backup suffix in
  let result,allocated,_=measure_backup source_backup suffix in
  incr checked;
  if result<>expected then failwith "backup suffix allocation fixture result";
  if allocated > float_of_int (128 * size) then
    failwith (Printf.sprintf "backup suffix allocated %.0f bytes for %d bytes" allocated size)
let benchmark_backup kind size =
  let operation=match kind with "native" -> native_backup | "source" -> source_backup | _ -> invalid_arg "suffix benchmark kind" in
  let suffix="*" ^ String.make size 'x' in
  let result,allocated,elapsed=measure_backup operation suffix in
  if String.length result<>size+4 then failwith "suffix benchmark output length";
  Printf.printf "sed suffix %s: input=%d output=%d allocated=%.0f seconds=%.4f\n%!" kind size (String.length result) allocated elapsed
let run () =
  backup_allocation_guard ();
  joined_alias_regressions ();
  let scenarios =
   [[];["--bad"];["--help"];["--version"];["--version";"--bad"];
    ["p"];["#n\np";"data"];["#n";"data"];["s/a/A/g";"data";"empty";"other"];
    ["p";"empty";"data"];["p";"data";"empty";"empty";"other"];
    ["-e";"p";"-f";"script";"data"];["-f";"missing";"-f";"script";"data"];
    ["-f";"script";"-f";"missing";"-e";"p";"data"];["-f";"broken";"data"];
    ["-e";"";"data"];["-e";"{";"data"];["-e";"s/[a/x/";"data"];
    ["-s";"p";"data";"missing";"other"];["-s";"q 1";"data";"other"];
    ["-s";"q 7";"data";"missing";"other"];["-s";"s//x/";"data";"other"];
    ["s//x/";"data";"other"];["p";"missing";"data"];["-s";"1,2p";"data";"other"];
    ["-z";"N;p";"data";"other"];["-i";"s/a/A/g";"data";"other"];
    ["-i.bak";"w output\ns/a/A/g";"/dir/data"];
    ["-i*.bak";"p";"/dir/data"];["-i*.*";"p";"/dir/data"];
    ["-idir/*";"p";"/dir/data"];["-i**";"p";"/dir/data"];
    ["r rfile\n{r rfile\n};w first\nw readonly\np";"data";"other"];
    ["-s";"r rfile\na tail\nw result\nw /dev/stdout";"data";"other"];
    ["-i.bak";"r rfile\nw result\nq 2";"data";"other"]] in
  List.iter (fun args -> for mode=0 to 8 do for fault=0 to 14 do command args mode fault done done) scenarios;
  (* Long joined-input folds and resumable suffix scans. *)
  command (["p"] @ List.init 10000 (fun _->"data")) 0 (-1);
  command ["-i" ^ String.make 1048576 'x';"p";"data"] 0 (-1);
  Printf.printf "sed command: %d results/bytes/state/primitive/fault/async/cancel comparisons passed\n" !checked
