(* Frozen sed.ml from caa504f, with observational primitive hooks only. *)
let primitive_trace = ref []
let fault_after = ref None
let trace event =
  primitive_trace := event :: !primitive_trace;
  match !fault_after with
  | Some 0 -> failwith "injected sed primitive fault"
  | Some n -> fault_after := Some (n - 1)
  | None -> ()
let int_of_string source = trace ("integer:" ^ source); int_of_string source
module String = struct
  include String
  let trim source = trace ("trim:" ^ source); trim source
end
module Stubs = struct
  include Stubs
  let unescape source = trace ("unescape:" ^ source); unescape source
end
module Regex = struct
  include Regex
  let compile ?(icase=false) syntax source =
    trace (Printf.sprintf "compile:%b:%s:%s" icase (match syntax with Bre->"bre"|Ere->"ere"|Rust->"rust") source);
    compile ~icase syntax source
  let exec ~pos regex text = trace ("exec:" ^ string_of_int pos); exec ~pos regex text
  let matches regex text = trace "matches"; matches regex text
end
module Re = struct
  include Re
  module Group = struct
    include Re.Group
    let offset groups number = trace ("offset:" ^ string_of_int number); offset groups number
    let get groups number = trace ("group:" ^ string_of_int number); get groups number
  end
end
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

type addr = Line of int | Last | Re of Regex.t option (* None: the last regex used *) | Step of int * int | Zero

type addr2 = A of addr | Plus of int | Mult of int

type piece = Lit of string | Group of int | Case of char (* U L u l E *)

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
  let parts = String.split_on_char sep s in
  match List.rev parts with
  | "" :: r -> { lines = Array.of_list (List.rev r); last_missing_nl = false }
  | _ -> { lines = Array.of_list parts; last_missing_nl = s <> "" }

let visual s width =
  let b = Buffer.create (String.length s) in
  let col = ref 0 in
  let add t = if width > 1 && !col + String.length t > width - 1 then (Buffer.add_string b "\\\n"; col := 0); Buffer.add_string b t; col := !col + String.length t in
  String.iter
    (fun c ->
      add
        (match c with
        | '\\' -> "\\\\" | '\007' -> "\\a" | '\b' -> "\\b" | '\012' -> "\\f" | '\n' -> "\\n" | '\r' -> "\\r" | '\t' -> "\\t" | '\011' -> "\\v"
        | c when Char.code c < 32 || Char.code c >= 127 -> Printf.sprintf "\\%03o" (Char.code c)
        | c -> String.make 1 c))
    s;
  Buffer.add_string b "$";
  Buffer.contents b

let apply_case mode s =
  match mode with
  | `U -> String.uppercase_ascii s
  | `L -> String.lowercase_ascii s
  | `N -> s

(* replacement text for one match *)
let expand_repl repl g =
  let b = Buffer.create 32 in
  let mode = ref `N and once = ref None in
  let add s =
    let s = apply_case !mode s in
    match (!once, s) with
    | Some c, s when s <> "" ->
        once := None;
        Buffer.add_char b (if c = 'u' then Char.uppercase_ascii s.[0] else Char.lowercase_ascii s.[0]);
        Buffer.add_string b (String.sub s 1 (String.length s - 1))
    | _ -> Buffer.add_string b s
  in
  List.iter
    (function
      | Lit s -> add s
      | Group k -> add (try Re.Group.get g k with _ -> "")
      | Case 'U' -> mode := `U; once := None
      | Case 'L' -> mode := `L; once := None
      | Case 'E' -> mode := `N; once := None
      | Case c -> once := Some c)
    repl;
  Buffer.contents b

let substitute (re : Regex.t) repl ~global ~nth ps =
  let n = String.length ps in
  let b = Buffer.create (n + 16) in
  let rec go pos count replaced prev_end =
    if pos > n then (pos, replaced)
    else
      match Regex.exec ~pos re ps with
      | None -> (pos, replaced)
      | Some g ->
          let a, e = Re.Group.offset g 0 in
          if a = e && a = prev_end then begin
            (* no empty match right after the previous match *)
            if a < n then Buffer.add_char b ps.[a];
            go (a + 1) count replaced prev_end
          end
          else begin
            let count = count + 1 in
            Buffer.add_string b (String.sub ps pos (a - pos));
            let doit = count >= nth && (global || count = nth) in
            Buffer.add_string b (if doit then expand_repl repl g else String.sub ps a (e - a));
            let replaced = replaced || doit in
            if replaced && not global then (e, true)
            else if a = e then (if a < n then Buffer.add_char b ps.[a]; go (a + 1) count replaced e)
            else go e count replaced e
          end
  in
  let stop, replaced = go 0 0 false (-1) in
  if stop < n then Buffer.add_string b (String.sub ps stop (n - stop));
  (Buffer.contents b, replaced)

type result = { output : string; status : int; writes : (string * string) list }

(* run the program over one input stream; [filename] for F *)
let execute prog ~quiet ~sep ~read_file ~filename (inp : input) =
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
  let rec matches_addr ps = function
    | Line k -> !lineno = k
    | Last -> last_line ()
    | Re r -> Regex.matches (use_re r) ps
    | Step (f, s) -> if s <= 0 then !lineno = f else !lineno >= f && (!lineno - f) mod s = 0
    | Zero -> false
  in
  let selected ins ps =
    let hit =
      match (ins.a1, ins.a2) with
      | None, _ -> true
      | Some a, None -> matches_addr ps a
      | Some a1, Some a2 ->
          if ins.active then begin
            (match a2 with
            | A (Line k) -> if !lineno >= k then ins.active <- false
            | A Last -> if last_line () then ins.active <- false
            | A a -> if matches_addr ps a then ins.active <- false
            | Plus _ | Mult _ -> if !lineno >= ins.range_end then ins.active <- false);
            true
          end
          else if (a1 = Zero && (ins.range_end = 0)) || matches_addr ps a1 then begin
            (* 0,/re/ is active from the start and can end on line 1 *)
            if a1 = Zero then ins.range_end <- -1;
            (match a2 with
            | A (Line k) -> ins.active <- !lineno < k
            | A Last -> ins.active <- not (last_line ())
            | A a -> ins.active <- (if a1 = Zero then not (matches_addr ps a) else true)
            | Plus k -> ins.range_end <- !lineno + k; ins.active <- k > 0
            | Mult k -> ins.range_end <- (if k <= 0 then !lineno else ((!lineno + k - 1) / k) * k); ins.active <- !lineno < ins.range_end);
            true
          end
          else false
    in
    hit <> ins.neg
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
  let autoprint () = if not quiet then write_out !ps in
  (* one cycle: returns `Next (read a new line), `Restart (D: keep ps), `Stop *)
  let rec run pc =
    if pc >= Array.length code then `End
    else
      match code.(pc) with
      | Close -> run (pc + 1)
      | Open (ins, target) -> if selected ins !ps then run (pc + 1) else run !target
      | I ins ->
          if not (selected ins !ps) then run (pc + 1)
          else
            match ins.cmd with
            | Block _ | Label _ -> run (pc + 1)
            | Subst s ->
                let r = use_re s.re in
                let res, did = substitute r s.repl ~global:s.global ~nth:s.nth !ps in
                if did then begin
                  ps := res;
                  tflag := true;
                  if s.print then write_out !ps;
                  Option.iter (fun f -> wfile f !ps) s.wfile
                end;
                run (pc + 1)
            | Trans (a, b) -> ps := String.map (fun c -> match String.index_opt a c with Some k -> b.[k] | None -> c) !ps; run (pc + 1)
            | Text ('a', t) -> append_q := `Text t :: !append_q; run (pc + 1)
            | Text ('i', t) -> write_out t; run (pc + 1)
            | Text (_, t) ->
                (* c: at the end of a range (or without one) print the text *)
                if ins.a2 = None || not ins.active || ins.neg then write_out t;
                `Delete
            | ReadFile f -> append_q := `File f :: !append_q; run (pc + 1)
            | WriteFile f -> wfile f !ps; run (pc + 1)
            | Quit (print, c) -> status := c; quit := true; if print then `End else `Quit
            | Branch (k, l) ->
                let jump = match k with 'b' -> true | 't' -> let t = !tflag in tflag := false; t | _ -> let t = !tflag in tflag := false; not t in
                if not jump then run (pc + 1)
                else if l = "" then `End
                else (match List.assoc_opt l labels with Some t -> run t | None -> raise (Sed_error ("can't find label for jump to `" ^ l ^ "'")))
            | Simple c -> (
                match c with
                | 'd' -> `Delete
                | 'D' -> (match String.index_opt !ps '\n' with None -> `Delete | Some k -> ps := String.sub !ps (k + 1) (String.length !ps - k - 1); `Restart)
                | 'p' -> write_out !ps; run (pc + 1)
                | 'P' -> write_out (match String.index_opt !ps '\n' with Some k -> String.sub !ps 0 k | None -> !ps); run (pc + 1)
                | 'n' ->
                    if last_line () then (quit := true; `End)
                    else (autoprint (); flush_appends (); ignore (read_next ()); run (pc + 1))
                | 'N' ->
                    if last_line () then (quit := true; `End)
                    else (let cur = !ps in flush_appends (); ignore (read_next ()); ps := cur ^ "\n" ^ !ps; run (pc + 1))
                | 'h' -> hs := !ps; run (pc + 1)
                | 'H' -> hs := !hs ^ "\n" ^ !ps; run (pc + 1)
                | 'g' -> ps := !hs; run (pc + 1)
                | 'G' -> ps := !ps ^ "\n" ^ !hs; run (pc + 1)
                | 'x' -> let t = !ps in ps := !hs; hs := t; run (pc + 1)
                | 'z' -> ps := ""; run (pc + 1)
                | '=' -> Buffer.add_string out (string_of_int !lineno ^ "\n"); run (pc + 1)
                | 'l' -> write_out (visual !ps 70); run (pc + 1)
                | 'F' -> write_out filename; run (pc + 1)
                | _ -> run (pc + 1))
  in
  let rec cycle ~fresh =
    if !quit then ()
    else if fresh && not (read_next ()) then ()
    else begin
      tflag := (if fresh then false else !tflag);
      match run 0 with
      | `End -> autoprint (); flush_appends (); if not !quit then cycle ~fresh:true
      | `Delete -> flush_appends (); cycle ~fresh:true
      | `Restart -> flush_appends (); cycle ~fresh:false
      | `Quit -> flush_appends ()
    end
  in
  cycle ~fresh:true;
  if !pending_nl then ();
  { output = Buffer.contents out; status = !status; writes = List.rev_map (fun f -> (f, Buffer.contents (Hashtbl.find writes f))) !worder }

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
