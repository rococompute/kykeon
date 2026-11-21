(* Runs the dummy shell's test cases.

     shell_test.exe [--bash] [-k TEXT] CASES...

   Each CASES file holds cases:

     === [bash] title
     script lines (run as sh -c SCRIPT in /work of a fresh in-memory VFS)
     --- stdout
     expected standard output (omitted: must be empty)
     --- stderr
     expected standard error (omitted: not checked)
     --- status N
     expected exit status (omitted: 0)

   `--- stdin open` makes standard input a pipe that never ends.
   `--- stdout -n` drops the final newline of the expected output.  Lines
   before the first === are comments.

   --bash runs the cases tagged [bash] under the host's /bin/bash in a
   temporary directory instead, and checks stdout and status: a check of the
   expected outputs themselves, for behavior bash and the dummy shell share.
   -k TEXT runs only the cases whose title contains TEXT. *)

type case = {
  title : string;
  line : int;
  bash : bool;
  script : string;
  stdout : string;
  stderr : string option;
  status : int;
  open_stdin : bool; (* `--- stdin open`: fd 0 never reaches its end, like a coding agent's tool pipe *)
}

let starts_with p s = String.length s >= String.length p && String.sub s 0 (String.length p) = p

let after p s = String.trim (String.sub s (String.length p) (String.length s - String.length p))

let parse file =
  let ic = open_in_bin file in
  let rec read acc = match input_line ic with l -> read (l :: acc) | exception End_of_file -> close_in ic; List.rev acc in
  let lines = read [] in
  let cases = ref [] in
  let cur = ref None in
  let section = ref `Script and buf = Buffer.create 256 in
  let flush_section () =
    (* blank lines between cases are not part of a section *)
    let rec trim () =
      let n = Buffer.length buf in
      if n >= 2 && Buffer.nth buf (n - 1) = '\n' && Buffer.nth buf (n - 2) = '\n' then (Buffer.truncate buf (n - 1); trim ())
      else if n = 1 && Buffer.nth buf 0 = '\n' then Buffer.clear buf
    in
    trim ();
    (match (!cur, !section) with
    | Some c, `Script -> cur := Some { c with script = Buffer.contents buf }
    | Some c, `Stdout trim ->
        let s = Buffer.contents buf in
        let s = if trim && s <> "" then String.sub s 0 (String.length s - 1) else s in
        cur := Some { c with stdout = s }
    | Some c, `Stderr -> cur := Some { c with stderr = Some (Buffer.contents buf) }
    | _ -> ());
    Buffer.clear buf
  in
  let finish () = flush_section (); Option.iter (fun c -> cases := c :: !cases) !cur; cur := None in
  List.iteri
    (fun i l ->
      if starts_with "=== " l then begin
        finish ();
        let t = after "===" l in
        let bash = starts_with "[bash]" t in
        let title = if bash then after "[bash]" t else t in
        cur := Some { title; line = i + 1; bash; script = ""; stdout = ""; stderr = None; status = 0; open_stdin = false };
        section := `Script
      end
      else if !cur = None then ()
      else if starts_with "--- stdout" l then (flush_section (); section := `Stdout (after "--- stdout" l = "-n"))
      else if starts_with "--- stdin open" l then (flush_section (); section := `None; match !cur with Some c -> cur := Some { c with open_stdin = true } | None -> ())
      else if starts_with "--- stderr" l then (flush_section (); section := `Stderr)
      else if starts_with "--- status" l then (
        flush_section ();
        section := `None;
        match !cur with Some c -> cur := Some { c with status = int_of_string (after "--- status" l) } | None -> ())
      else if !section <> `None then (Buffer.add_string buf l; Buffer.add_char buf '\n'))
    lines;
  finish ();
  List.rev !cases

(* a fresh filesystem, like the unikernel's at boot *)
let reset () =
  Hashtbl.reset (Vfs.entries Vfs.root);
  List.iter (fun d -> ignore (Vfs.mkdir_p d)) [ "/work"; "/tmp"; "/home/agent"; "/bin"; "/usr/bin"; "/etc" ];
  List.iter
    (fun name -> List.iter (fun dir -> Vfs.install (dir ^ "/" ^ name) (Vfs.mk (Vfs.Builtin name) 0o755)) [ "/bin"; "/usr/bin" ])
    Shell.builtins;
  Vfs.install "/dev/null" (Vfs.mk (Vfs.Chr "null") 0o666)

let clock = ref 1_700_000_000.

let run_dummy c =
  reset ();
  (Vfs.now := fun () -> clock := !clock +. 1.; !clock);
  let out = Buffer.create 256 and err = Buffer.create 64 in
  let write fd s = (if fd = 1 then Buffer.add_string out s else if fd = 2 then Buffer.add_string err s); Lwt.return_unit in
  let never, _ = Lwt.task () in
  let read fd _ = if fd = 0 && c.open_stdin then never else Lwt.return "" in
  let env = [ ("PATH", "/usr/bin:/bin"); ("HOME", "/home/agent"); ("USER", "agent") ] in
  (* like the workspace hook, read all of stdin before running the command *)
  let action ~cwd argv ~stdin = Lwt.bind (stdin ()) (fun input -> Stubs.run ~cwd argv ~stdin:(fun () -> Lwt.return input)) in
  let io = Shell.make_io ~read ~write ~cwd:"/work" ~env ~action () in
  let p = Shell.run io [ "sh"; "-c"; c.script ] in
  let rec drive n =
    match Lwt.state p with
    | Lwt.Return rc -> rc
    | Lwt.Fail e -> Buffer.add_string err ("test: exception " ^ Printexc.to_string e ^ "\n"); 255
    | Lwt.Sleep ->
        if Lwt.paused_count () = 0 then (Buffer.add_string err "test: the shell blocked\n"; 254)
        else if n > 10_000_000 then (Buffer.add_string err "test: no progress\n"; 253)
        else (Lwt.wakeup_paused (); drive (n + 1))
  in
  let rc = drive 0 in
  (Buffer.contents out, Buffer.contents err, rc)

let read_file f = let ic = open_in_bin f in let s = really_input_string ic (in_channel_length ic) in close_in ic; s

let run_bash c =
  let dir = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "shell-test-%d-%d" (Unix.getpid ()) c.line) in
  Unix.mkdir dir 0o700;
  let o = Filename.concat dir ".out" and e = Filename.concat dir ".err" in
  let cmd = Printf.sprintf "cd %s && HOME=/home/agent /bin/bash -c %s >%s 2>%s </dev/null" (Filename.quote dir) (Filename.quote c.script) (Filename.quote o) (Filename.quote e) in
  let rc = Sys.command cmd in
  let out = read_file o and err = read_file e in
  ignore (Sys.command ("rm -rf " ^ Filename.quote dir));
  (* the temporary directory stands in for /work *)
  let real = try Unix.realpath dir with _ -> dir in
  let rec replace s =
    let n = String.length real in
    let rec find i = if i + n > String.length s then None else if String.sub s i n = real then Some i else find (i + 1) in
    match find 0 with Some i -> String.sub s 0 i ^ "/work" ^ replace (String.sub s (i + n) (String.length s - i - n)) | None -> s
  in
  let out = replace out in
  (out, err, rc)

let show s = String.concat "\n" (List.map (fun l -> "    | " ^ l) (String.split_on_char '\n' s))

let () =
  let bash = ref false and filter = ref "" and files = ref [] in
  Arg.parse [ ("--bash", Arg.Set bash, " check [bash] cases against /bin/bash"); ("-k", Arg.Set_string filter, "TEXT only titles containing TEXT") ] (fun f -> files := !files @ [ f ]) "shell_test.exe [--bash] [-k TEXT] CASES...";
  let contains s sub =
    let n = String.length sub in
    let rec go i = i + n <= String.length s && (String.sub s i n = sub || go (i + 1)) in
    n = 0 || go 0
  in
  let failed = ref 0 and total = ref 0 in
  List.iter (fun file ->
  let cases = List.filter (fun c -> contains c.title !filter && ((not !bash) || c.bash)) (parse file) in
  total := !total + List.length cases;
  List.iter
    (fun c ->
      let out, err, rc = if !bash then run_bash c else run_dummy c in
      let bad_out = out <> c.stdout and bad_rc = rc <> c.status in
      let bad_err = match c.stderr with Some e when not !bash -> e <> err | _ -> false in
      if bad_out || bad_rc || bad_err then begin
        incr failed;
        Printf.printf "FAIL %s:%d %s\n" file c.line c.title;
        if bad_out then Printf.printf "  stdout expected:\n%s\n  got:\n%s\n" (show c.stdout) (show out);
        if bad_err then Printf.printf "  stderr expected:\n%s\n  got:\n%s\n" (show (Option.get c.stderr)) (show err)
        else if err <> "" then Printf.printf "  stderr:\n%s\n" (show err);
        if bad_rc then Printf.printf "  status expected %d, got %d\n" c.status rc
      end)
    cases) !files;
  Printf.printf "%d/%d passed%s\n" (!total - !failed) !total (if !bash then " under /bin/bash" else "");
  exit (if !failed = 0 then 0 else 1)
