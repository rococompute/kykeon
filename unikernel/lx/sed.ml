(* sed for the dummy shell, following GNU sed 4.9.

   Options: -n -e -f -E/-r -i[SUFFIX] -s -z, long forms.  Addresses: N, $,
   /re/ and \cREc (flags I M), first~step, ranges a,b a,+N a,~N 0,/re/, and
   negation with !.  Commands: { } s y d D p P n N q Q = l a i c h H g G x
   z : b t T r w F #.  s takes g p N i I m M w FILE, and its replacement
   takes & \1..\9 \n and GNU's \U \L \u \l \E.  Regexes are BRE (or ERE with
   -E) via Regex; backreferences inside a regex are not supported. *)

open Lwt.Infix
open Cmd

exception Sed_error of string

type 'r address = 'r Sed_policy.address = Line of int | Last | Re of 'r option (* None: the last regex used *) | Step of int * int | Zero

type addr = Regex.t address

type 'r second_address = 'r Sed_policy.second_address = A of 'r address | Plus of int | Mult of int

type addr2 = Regex.t second_address

type piece = Sed_policy.piece = Lit of string | Group of int | Case of char (* U L u l E *)

type cmd =
  | Block of instr list
  | Subst of { re : Regex.t option; repl : piece list; global : bool; nth : int; print : bool; wfile : string option }
  | Trans of string * string
  | Text of char * string (* a i c *)
  | Simple of char (* d D p P n N h H g G x z = l F *)
  | Quit of bool * int (* q (prints) / Q *)
  | Label of string
  | Branch of char * string (* b t T, "" = end of script *)
  | ReadFile of string
  | WriteFile of string

and instr = { a1 : addr option; a2 : addr2 option; neg : bool; cmd : cmd; mutable active : bool; mutable range_end : int }

(* ---------- parsing ---------- *)

let parse ~ere script =
  let n = String.length script in
  let i = ref 0 in
  let fail m = raise (Sed_error (Printf.sprintf "-e expression #1, char %d: %s" (min n (!i + 1)) m)) in
  let peek () = if !i < n then Some script.[!i] else None in
  let adv () = incr i in
  let skip_ws () = while !i < n && (script.[!i] = ' ' || script.[!i] = '\t') do adv () done in
  let skip_seps () = while !i < n && (match script.[!i] with ' ' | '\t' | '\n' | ';' -> true | _ -> false) do adv () done in
  (* text up to an unescaped delimiter; \delim becomes delim, \n a newline
     (outside brackets in a regex), other escapes stay for the regex *)
  let delimited ~regex d =
    let b = Buffer.create 16 in
    let rec go in_bracket =
      match peek () with
      | None -> fail ("unterminated `s' command")
      | Some '\\' when !i + 1 < n ->
          let c = script.[!i + 1] in
          i := !i + 2;
          (* an escaped delimiter is that character, literally *)
          let special = match c with '.' | '*' | '[' | ']' | '^' | '$' -> true | '+' | '?' | '(' | ')' | '{' | '}' | '|' -> ere | _ -> false in
          if c = d && d <> '\n' then (if regex && special then Buffer.add_char b '\\'; Buffer.add_char b c)
          else if c = 'n' then Buffer.add_char b '\n'
          else if c = 't' then Buffer.add_char b '\t'
          else if c = '\n' then Buffer.add_char b '\n'
          else (Buffer.add_char b '\\'; Buffer.add_char b c);
          go in_bracket
      | Some '[' when regex && not in_bracket ->
          adv (); Buffer.add_char b '[';
          (* a ] right after [ or [^ is literal *)
          if peek () = Some '^' then (adv (); Buffer.add_char b '^');
          if peek () = Some ']' then (adv (); Buffer.add_char b ']');
          go true
      | Some ']' when in_bracket -> adv (); Buffer.add_char b ']'; go false
      | Some c when c = d && not in_bracket -> adv (); Buffer.contents b
      | Some c -> adv (); Buffer.add_char b c; go in_bracket
    in
    go false
  in
  let compile_re ~icase src =
    if src = "" then None
    else match Regex.compile ~icase (if ere then Regex.Ere else Regex.Bre) src with Ok r -> Some r | Error m -> fail m
  in
  let number () =
    let s = !i in
    while !i < n && script.[!i] >= '0' && script.[!i] <= '9' do adv () done;
    int_of_string (String.sub script s (!i - s))
  in
  let regex_addr d =
    let src = delimited ~regex:true d in
    let icase = ref false in
    while (match peek () with Some ('I' | 'M') -> true | _ -> false) do (if peek () = Some 'I' then icase := true); adv () done;
    Re (compile_re ~icase:!icase src)
  in
  let address () =
    match peek () with
    | Some ('0' .. '9') ->
        let a = number () in
        if peek () = Some '~' then (adv (); let s = number () in Some (Step (a, s))) else Some (if a = 0 then Zero else Line a)
    | Some '$' -> adv (); Some Last
    | Some '/' -> adv (); Some (regex_addr '/')
    | Some '\\' -> adv (); (match peek () with Some d -> adv (); Some (regex_addr d) | None -> fail "unexpected end")
    | _ -> None
  in
  let rest_of_line () =
    let s = !i in
    while !i < n && script.[!i] <> '\n' do adv () done;
    String.sub script s (!i - s)
  in
  let label () =
    skip_ws ();
    let s = !i in
    while !i < n && script.[!i] <> '\n' && script.[!i] <> ';' do adv () done;
    String.trim (String.sub script s (!i - s))
  in
  (* a/i/c text: either the rest of the line (a text), or after a backslash
     and newline, lines of text where a trailing backslash continues *)
  let text_arg () =
    skip_ws ();
    let b = Buffer.create 32 in
    if peek () = Some '\\' then (adv (); if peek () = Some '\n' then adv () else skip_ws ());
    let rec go () =
      match peek () with
      | None -> ()
      | Some '\\' when !i + 1 < n && script.[!i + 1] = '\n' -> Buffer.add_char b '\n'; i := !i + 2; go ()
      | Some '\\' when !i + 1 < n -> Buffer.add_char b script.[!i + 1]; i := !i + 2; go ()
      | Some '\n' -> ()
      | Some c -> Buffer.add_char b c; adv (); go ()
    in
    go ();
    Buffer.contents b
  in
  let replacement d =
    let pieces = ref [] and b = Buffer.create 16 in
    let flush () = if Buffer.length b > 0 then (pieces := Lit (Buffer.contents b) :: !pieces; Buffer.clear b) in
    let rec go () =
      match peek () with
      | None -> fail "unterminated `s' command"
      | Some '\\' when !i + 1 < n ->
          let c = script.[!i + 1] in
          i := !i + 2;
          (match c with
          | '0' .. '9' -> flush (); pieces := Group (Char.code c - 48) :: !pieces
          | 'n' -> Buffer.add_char b '\n'
          | 't' -> Buffer.add_char b '\t'
          | '&' -> Buffer.add_char b '&'
          | 'U' | 'L' | 'u' | 'l' | 'E' -> flush (); pieces := Case c :: !pieces
          | '\n' -> Buffer.add_char b '\n'
          | c -> Buffer.add_char b c);
          go ()
      | Some '&' -> adv (); flush (); pieces := Group 0 :: !pieces; go ()
      | Some c when c = d -> adv (); flush (); List.rev !pieces
      | Some c -> adv (); Buffer.add_char b c; go ()
    in
    go ()
  in
  let rec commands ~in_block =
    let acc = ref [] in
    let rec loop () =
      skip_seps ();
      match peek () with
      | None -> if in_block then fail "unmatched `{'"
      | Some '}' -> if in_block then adv () else fail "unexpected `}'"
      | Some '#' -> ignore (rest_of_line ()); loop ()
      | Some _ ->
          let a1 = address () in
          let a2 =
            if a1 <> None && peek () = Some ',' then begin
              adv ();
              skip_ws ();
              match peek () with
              | Some '+' -> adv (); Some (Plus (number ()))
              | Some '~' -> adv (); Some (Mult (number ()))
              | _ -> (match address () with Some a -> Some (A a) | None -> fail "unexpected `,'")
            end
            else None
          in
          skip_ws ();
          let neg = ref false in
          while peek () = Some '!' do adv (); neg := true; skip_ws () done;
          let c = match peek () with Some c -> adv (); c | None -> fail "missing command" in
          let cmd =
            match c with
            | '{' -> Block (commands ~in_block:true)
            | 's' ->
                let d = match peek () with Some d when d <> '\n' && d <> '\\' -> adv (); d | _ -> fail "unterminated `s' command" in
                let src = delimited ~regex:true d in
                let repl = replacement d in
                let global = ref false and nth = ref 1 and print = ref false and icase = ref false and wfile = ref None in
                let rec flags () =
                  match peek () with
                  | Some 'g' -> adv (); global := true; flags ()
                  | Some 'p' -> adv (); print := true; flags ()
                  | Some ('i' | 'I') -> adv (); icase := true; flags ()
                  | Some ('m' | 'M') -> adv (); flags ()
                  | Some 'e' -> fail "the `e' flag is not supported"
                  | Some ('0' .. '9') -> nth := number (); flags ()
                  | Some 'w' -> adv (); skip_ws (); wfile := Some (rest_of_line ())
                  | _ -> ()
                in
                flags ();
                Subst { re = compile_re ~icase:!icase src; repl; global = !global; nth = max 1 !nth; print = !print; wfile = !wfile }
            | 'y' ->
                let d = match peek () with Some d -> adv (); d | None -> fail "unterminated `y' command" in
                let unesc s = Stubs.unescape s in
                let a = unesc (delimited ~regex:false d) in
                let b = unesc (delimited ~regex:false d) in
                if String.length a <> String.length b then fail "strings for `y' command are different lengths";
                Trans (a, b)
            | 'a' | 'i' | 'c' -> Text (c, text_arg ())
            | 'd' | 'D' | 'p' | 'P' | 'n' | 'N' | 'h' | 'H' | 'g' | 'G' | 'x' | 'z' | '=' | 'F' -> Simple c
            | 'l' -> skip_ws (); (match peek () with Some '0' .. '9' -> ignore (number ()) | _ -> ()); Simple 'l'
            | 'q' | 'Q' -> skip_ws (); let code = match peek () with Some '0' .. '9' -> number () | _ -> 0 in Quit (c = 'q', code)
            | ':' -> if a1 <> None then fail ": doesn't want any addresses"; let l = label () in if l = "" then fail "\":\" lacks a label"; Label l
            | 'b' | 't' | 'T' -> Branch (c, label ())
            | 'r' | 'R' -> skip_ws (); ReadFile (rest_of_line ())
            | 'w' | 'W' -> skip_ws (); WriteFile (rest_of_line ())
            | 'e' -> fail "the `e' command is not supported"
            | c -> fail (Printf.sprintf "unknown command: `%c'" c)
          in
          acc := { a1; a2; neg = !neg; cmd; active = false; range_end = 0 } :: !acc;
          (* after a command: ; } newline # or spaces *)
          skip_ws ();
          (match peek () with
          | None | Some (';' | '\n' | '}' | '#') -> ()
          | Some ch -> (match cmd with Block _ -> () | _ -> fail (Printf.sprintf "extra characters after command")));
          loop ()
    in
    loop ();
    List.rev !acc
  in
  let prog = commands ~in_block:false in
  if !i < n then fail "unexpected `}'";
  prog

(* ---------- running ---------- *)

(* the flattened program: blocks become jumps *)
type op = I of instr | Open of instr * int ref (* index after the matching close *) | Close

let flatten prog =
  let out = ref [] in
  let rec go l =
    List.iter
      (fun ins ->
        match ins.cmd with
        | Block body ->
            let target = ref 0 in
            out := Open (ins, target) :: !out;
            go body;
            out := Close :: !out;
            target := List.length !out
        | _ -> out := I ins :: !out)
      l
  in
  go prog;
  Array.of_list (List.rev !out)

type input = { lines : string array; last_missing_nl : bool }

let split_input ~sep s =
  let lines, last_missing_nl = Sed_policy.split_input sep s in
  { lines = Array.of_list lines; last_missing_nl }

let visual = Sed_policy.visual

let apply_case mode s =
  Sed_policy.apply_case (match mode with `U -> Sed_policy.Case_upper | `L -> Sed_policy.Case_lower | `N -> Sed_policy.Case_normal) s

let expand_repl repl g = Sed_adapter.expand_repl repl g
let substitute re repl ~global ~nth ps = Sed_adapter.substitute re repl ~global ~nth ps

type result = { output : string; status : int; writes : (string * string) list }

(* run the program over one input stream; [filename] for F *)
let execute_with ~regex_matches ~substitute prog ~quiet ~sep ~read_file ~filename (inp : input) =
  let code = flatten prog in
  let labels = Array.to_list code |> List.mapi (fun k op -> match op with I { cmd = Label l; _ } -> Some (l, k) | _ -> None) |> List.filter_map Fun.id in
  let out = Buffer.create 4096 in
  let pending_nl = ref false in
  let writes = Hashtbl.create 4 and worder = ref [] in
  let lines = inp.lines in
  let total = Array.length lines in
  let idx = ref 0 (* next line to read *) and lineno = ref 0 in
  let last_line () = !idx >= total in
  let write_out s =
    (* print one line; the last input line keeps its missing newline *)
    if !pending_nl then (Buffer.add_char out sep; pending_nl := false);
    Buffer.add_string out s;
    if last_line () && inp.last_missing_nl then pending_nl := true else Buffer.add_char out sep
  in
  let wfile f s =
    if f = "/dev/stdout" then write_out s
    else begin
      if not (Hashtbl.mem writes f) then (worder := f :: !worder; Hashtbl.replace writes f (Buffer.create 64));
      let b = Hashtbl.find writes f in
      Buffer.add_string b s; Buffer.add_char b sep
    end
  in
  let last_re = ref None in
  let use_re = function Some r -> last_re := Some r; r | None -> (match !last_re with Some r -> r | None -> raise (Sed_error "no previous regular expression")) in
  let selected ins ps =
    Sed_adapter.selected_with regex_matches ~a1:ins.a1 ~a2:ins.a2 ~neg:ins.neg
      ~line:!lineno ~last:(last_line ()) ~last_re
      ~state:{ Sed_policy.range_active = ins.active; range_end = ins.range_end }
      ~store:(fun state -> ins.active <- state.Sed_policy.range_active; ins.range_end <- state.range_end)
      ~fail:(fun message -> raise (Sed_error message)) ps
  in
  let status = ref 0 in
  let ps = ref "" and hs = ref "" in
  let append_q = ref [] in
  let flush_appends () =
    List.iter (function `Text t -> write_out t | `File f -> (match read_file f with Some s -> Buffer.add_string out s | None -> ())) (List.rev !append_q);
    append_q := []
  in
  let read_next () = if !idx < total then (ps := lines.(!idx); incr idx; incr lineno; true) else false in
  let quit = ref false in
  let tflag = ref false in
  let action = Sed_adapter.execute_action_with substitute ~ps ~hs ~tflag ~quit ~status
    ~write_out ~write_raw:(Buffer.add_string out) ~wfile
    ~append:(fun file text -> append_q := (if file then `File text else `Text text) :: !append_q)
    ~flush:flush_appends ~last_line ~read_next ~use_re ~line_number:(fun () -> !lineno) ~filename in
  let command = function
    | Block _ | Label _ -> Sed_policy.Execute_label
    | Subst s -> Sed_policy.Execute_substitute (s.re, s.repl, s.global, s.nth, s.print, s.wfile)
    | Trans (a, b) -> Sed_policy.Execute_translate (a, b)
    | Text (c, text) -> Sed_policy.Execute_text (c, text)
    | Simple c -> Sed_policy.Execute_simple c
    | Quit (print, status) -> Sed_policy.Execute_quit (print, status)
    | Branch (kind, label) -> Sed_policy.Execute_branch (kind, label)
    | ReadFile file -> Sed_policy.Execute_read file
    | WriteFile file -> Sed_policy.Execute_write file
  in
  let rec run pc =
    if pc >= Array.length code then Sed_policy.Cycle_end
    else match code.(pc) with
    | Close -> run (pc + 1)
    | Open (ins, target) -> if selected ins !ps then run (pc + 1) else run !target
    | I ins ->
        if not (selected ins !ps) then run (pc + 1)
        else match action (Sed_policy.execute_command (command ins.cmd) quiet (Option.is_some ins.a2) ins.active ins.neg) with
        | Sed_adapter.Outcome Sed_policy.Command_continue -> run (pc + 1)
        | Sed_adapter.Outcome outcome -> outcome
        | Sed_adapter.Jump label ->
            (match List.assoc_opt label labels with Some target -> run target
             | None -> raise (Sed_error ("can't find label for jump to `" ^ label ^ "'")))
  in
  let rec cycle ~fresh =
    if !quit then ()
    else if fresh && not (read_next ()) then ()
    else begin
      tflag := (if fresh then false else !tflag);
      let outcome = run 0 in
      ignore (action (Sed_policy.cycle_outcome quiet outcome));
      match outcome with
      | Sed_policy.Cycle_end -> if not !quit then cycle ~fresh:true
      | Sed_policy.Cycle_delete -> cycle ~fresh:true
      | Sed_policy.Cycle_restart -> cycle ~fresh:false
      | Sed_policy.Cycle_quit -> ()
      | Sed_policy.Command_continue -> assert false
    end
  in
  cycle ~fresh:true;
  if !pending_nl then ();
  { output = Buffer.contents out; status = !status; writes = List.rev_map (fun f -> (f, Buffer.contents (Hashtbl.find writes f))) !worder }

let execute = execute_with ~regex_matches:Regex.matches ~substitute:Sed_adapter.substitute

(* ---------- the command ---------- *)

let spec =
  [ ([ "n"; "quiet"; "silent" ], No); ([ "e"; "expression" ], Req); ([ "f"; "file" ], Req); ([ "E"; "r"; "regexp-extended" ], No);
    ([ "i"; "in-place" ], Opt); ([ "s"; "separate" ], No); ([ "z"; "null-data" ], No); ([ "u"; "unbuffered" ], No); ([ "l"; "line-length" ], Req);
    ([ "posix" ], No); ([ "debug" ], No); ([ "sandbox" ], No); ([ "follow-symlinks" ], No); ([ "b"; "binary" ], No); ([ "help" ], No); ([ "version" ], No) ]

let run ctx args =
  match getopt spec args with
  | Error e -> ctx.err ("sed: " ^ e ^ "\nUsage: sed [OPTION]... {script-only-if-no-other-script} [input-file]...\n") >|= fun () -> 1
  | Ok (opts, _) when has opts "version" -> ctx.out "sed (GNU sed) 4.9 (kykeon dummy shell)\n" >|= fun () -> 0
  | Ok (opts, _) when has opts "help" -> ctx.out "Usage: sed [OPTION]... {script-only-if-no-other-script} [input-file]...\n(kykeon dummy shell: see unikernel/lx/sed.ml)\n" >|= fun () -> 0
  | Ok (opts, operands) -> (
      (* scripts from -e and -f in order, else the first operand *)
      Lwt_list.fold_left_s
        (fun acc (k, v) ->
          match (acc, k, v) with
          | Ok l, "e", Some s -> Lwt.return (Ok (s :: l))
          | Ok l, "f", Some f -> (read_path ctx f >|= function Ok s -> Ok ((if ends_with "\n" s then String.sub s 0 (String.length s - 1) else s) :: l) | Error e -> Error ("couldn't open file " ^ f ^ ": " ^ e))
          | _ -> Lwt.return acc)
        (Ok []) opts
      >>= function
      | Error e -> usage ctx "sed" e 1
      | Ok scripts -> (
          let scripts, files = if scripts <> [] then (List.rev scripts, operands) else match operands with s :: r -> ([ s ], r) | [] -> ([], []) in
          if scripts = [] then ctx.err "Usage: sed [OPTION]... {script-only-if-no-other-script} [input-file]...\n" >|= fun () -> 1
          else
            let script = String.concat "\n" scripts in
            let quiet = has opts "n" || starts_with "#n\n" script || script = "#n" in
            match parse ~ere:(has opts "E") script with
            | exception Sed_error m -> usage ctx "sed" m 1
            | prog -> (
                let sep = if has opts "z" then '\000' else '\n' in
                let in_place = has opts "i" in
                let suffix = value opts "i" in
                let files = if files = [] then [ "-" ] else files in
                let status = ref 0 in
                let read_file f = None in
                ignore read_file;
                (* r FILE contents are read up front *)
                let rec rfiles l = List.concat_map (fun ins -> match ins.cmd with ReadFile f -> [ f ] | Block b -> rfiles b | _ -> []) l in
                Lwt_list.map_s (fun f -> read_path ctx f >|= function Ok s -> (f, Some s) | Error _ -> (f, None)) (rfiles prog) >>= fun rcontents ->
                let read_file f = Option.join (List.assoc_opt f rcontents) in
                let flush_writes writes = Lwt_list.iter_s (fun (f, s) -> write_path ctx f s >|= ignore) writes in
                let run_on ~filename text =
                  match execute prog ~quiet ~sep ~read_file ~filename (split_input ~sep text) with
                  | exception Sed_error m -> Error m
                  | r -> Ok r
                in
                if in_place || has opts "s" then
                  Lwt_list.iter_s
                    (fun f ->
                      if !status = 1 then Lwt.return_unit
                      else
                        read_path ctx f >>= function
                        | Error e -> status := 2; ctx.err (Printf.sprintf "sed: can't read %s: %s\n" f e)
                        | Ok text -> (
                            match run_on ~filename:f text with
                            | Error m -> status := 1; ctx.err ("sed: " ^ m ^ "\n")
                            | Ok r ->
                                if r.status <> 0 then status := r.status;
                                flush_writes r.writes >>= fun () ->
                                if in_place then
                                  (match suffix with
                                  | Some sfx when sfx <> "" ->
                                      let backup = if String.contains sfx '*' then String.concat (Filename.basename f) (String.split_on_char '*' sfx) else f ^ sfx in
                                      let backup = if String.contains sfx '*' && not (String.contains sfx '/') then Filename.concat (Filename.dirname f) backup else backup in
                                      write_path ctx backup text >|= ignore
                                  | _ -> Lwt.return_unit)
                                  >>= fun () -> write_path ctx f r.output >|= ignore
                                else ctx.out r.output))
                    files
                  >|= fun () -> !status
                else
                  (* one stream over all inputs: line numbers and $ span files *)
                  Lwt_list.fold_left_s
                    (fun acc f -> read_path ctx f >>= function Ok s -> Lwt.return (acc ^ (if acc <> "" && not (ends_with (String.make 1 sep) acc) then String.make 1 sep else "") ^ s) | Error e -> status := 2; ctx.err (Printf.sprintf "sed: can't read %s: %s\n" f e) >|= fun () -> acc)
                    "" files
                  >>= fun text ->
                  match run_on ~filename:(match files with [ f ] -> f | _ -> "-") text with
                  | Error m -> ctx.err ("sed: " ^ m ^ "\n") >|= fun () -> 4
                  | Ok r -> flush_writes r.writes >>= fun () -> ctx.out r.output >|= fun () -> if r.status <> 0 then r.status else !status)))
