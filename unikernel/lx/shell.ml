(* The dummy shell.  When the agent executes /bin/sh, /bin/bash, ls, cat ...
   the kernel runs this OCaml code in place of an ELF.  It scaffolds the
   interactions an agent has with a host: a POSIX/bash-style `sh -c`
   interpreter (quotes, $VARS and the ${VAR...} operators, $(( )), && || ;
   |, redirections, here-documents, if/while/for/case, functions with local
   and return, subshells, break/continue, set -euxo pipefail, [[ ]], trap
   EXIT), common file commands over the VFS, and Codex's `apply_patch`
   format.  The larger commands have their own modules: grep and rg
   (search.ml), sed (sed.ml), find and xargs (findx.ml), and the text
   utilities (textutil.ml).  test/cases.sh holds the expected behavior;
   `make -C unikernel test` runs it on the host.

   Commands it does not know go to [io.action], the asynchronous action
   hook.  By default that is [Stubs.run]: canned answers, recorded in
   /var/log/kykeon/stubs.log (see stubs.ml).  A unikernel can install a hook
   that forwards them to a host instead (to run in a real sandbox, or ask a
   human); the agent's process simply stays "running" until the answer
   arrives. *)

open Lwt.Infix

(* Vfs's node types, so patterns can name their fields *)
type data = Vfs.data = Disk of { off : int; size : int } | Mem of { mutable b : Bytes.t; mutable size : int }

type kind = Vfs.kind =
  | File of { mutable data : data }
  | Dir of (string, node) Hashtbl.t
  | Symlink of string
  | Chr of string
  | Builtin of string

and node = Vfs.node = { ino : int; mutable kind : kind; mutable mode : int; mutable mtime : float; mutable nlink : int }

type tok = [ `W of string | `Op of string | `Redir of string | `Heredoc of string ref ]

(* a parsed command *)
type cmd =
  | Simple of tok list
  | Not of cmd
  | Group of andor list * tok list (* { ...; } with redirections *)
  | Subshell of andor list * tok list (* ( ... ): its variables, cwd and options do not last *)
  | If of (andor list * andor list) list * andor list * tok list
  | While of bool * andor list * andor list * tok list (* until?, condition, body *)
  | For of string * tok list option * andor list * tok list
  | Case of tok * (tok list * andor list) list * tok list
  | Func of string * cmd

and andor = cmd list * (string * cmd list) list (* pipeline, then && / || pipelines *)

type channel = { input : int -> string Lwt.t; output : string -> unit Lwt.t }

type io = {
  read : int -> int -> string Lwt.t; (* fd, max bytes; "" at EOF *)
  write : int -> string -> unit Lwt.t;
  mutable cwd : string;
  mutable env : (string * string) list;
  action : cwd:string -> string list -> stdin:(unit -> string Lwt.t) -> (int * string * string) option Lwt.t;
      (* commands the shell lacks; stdin is read on demand *)
  mutable pos : string list; (* $1 ... *)
  mutable arg0 : string; (* $0 *)
  mutable funcs : (string * cmd) list;
  mutable status : int; (* $? *)
  mutable channels : (int * channel) list; (* scoped shell descriptor aliases *)
  mutable errexit : bool; (* set -e *)
  mutable nounset : bool; (* set -u *)
  mutable xtrace : bool; (* set -x *)
  mutable pipefail : bool; (* set -o pipefail *)
  mutable cond : int; (* > 0 while running a condition, where set -e does not apply *)
  mutable locals : (string * string option) list list; (* globals that `local` shadows, a frame per function call *)
  mutable subst_status : int; (* status of the last command substitution *)
  mutable exit_trap : string option; (* trap '...' EXIT *)
  mutable piped : bool; (* stdin is a pipe, file or here-document rather than the terminal *)
  spawn : spawn option;
}

(* Running a real program from the guest's filesystem (an ELF such as jj):
   the kernel starts it as a child process.  [stdin] is None when the
   command's input is the shell's own (the child then inherits it, as a
   real shell's child would); its output streams to [out] and [err] as it
   is written.  The answer is None when argv.(0) is not such a program, and
   the command goes to [io.action] instead. *)
and spawn =
  cwd:string -> env:(string * string) list -> string list -> stdin:(unit -> string Lwt.t) option ->
  out:(string -> unit Lwt.t) -> err:(string -> unit Lwt.t) -> int option Lwt.t

let make_io ?spawn ~read ~write ~cwd ~env ~action () =
  { read; write; cwd; env; action; pos = []; arg0 = "sh"; funcs = []; status = 0; channels = []; errexit = false; nounset = false;
    xtrace = false; pipefail = false; cond = 0; locals = []; subst_status = 0; exit_trap = None; piped = false; spawn }

let channel io fd = Option.value ~default:{ input = io.read fd; output = io.write fd } (List.assoc_opt fd io.channels)
let read_fd io fd n = (channel io fd).input n
let write_fd io fd s = (channel io fd).output s
let set_channel io fd value = io.channels <- (fd, value) :: List.remove_assoc fd io.channels
let closed_channel = { input = (fun _ -> Lwt.return ""); output = (fun _ -> Lwt.return_unit) }

exception Exit_shell of int
exception Break of int
exception Continue of int
exception Return of int
exception Unbound of string (* set -u *)
exception Cmd_failed of int (* an expansion error: the command fails *)
exception Arith_error of string

let starts_with = Cmd.starts_with
let drop = Cmd.drop

let is_name s =
  s <> "" && (match s.[0] with 'A' .. 'Z' | 'a' .. 'z' | '_' -> true | _ -> false) && String.for_all (function 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' -> true | _ -> false) s

(* NAME=value or NAME+=value *)
let assign_parts w =
  match String.index_opt w '=' with
  | Some i when i > 0 ->
      let k = String.sub w 0 i in
      let k, append = if k.[String.length k - 1] = '+' then (String.sub k 0 (String.length k - 1), true) else (k, false) in
      if is_name k then Some (k, append, drop (i + 1) w) else None
  | _ -> None

let is_assign w = assign_parts w <> None

(* the shell's own parameters, then variables *)
let io_get io k =
  match k with
  | "?" -> Some (string_of_int io.status)
  | "#" -> Some (string_of_int (List.length io.pos))
  | "@" | "*" -> Some (String.concat " " io.pos)
  | "$" -> Some "1"
  | "!" -> Some "0"
  | "-" -> Some ((if io.errexit then "e" else "") ^ (if io.nounset then "u" else "") ^ (if io.xtrace then "x" else "") ^ "hB")
  | "0" -> Some io.arg0
  | k when k <> "" && String.for_all (function '0' .. '9' -> true | _ -> false) k -> List.nth_opt io.pos (int_of_string k - 1)
  | k -> List.assoc_opt k io.env

let set_var io k v = io.env <- (k, v) :: List.remove_assoc k io.env
let unset_var io k = io.env <- List.remove_assoc k io.env

(* `local NAME` in a function: remember the global it shadows *)
let make_local io k =
  match io.locals with
  | frame :: rest when not (List.mem_assoc k frame) -> io.locals <- ((k, List.assoc_opt k io.env) :: frame) :: rest
  | _ -> ()

(* export/local/readonly/declare/typeset NAME[=VALUE]... *)
let assign_builtin io name args =
  List.iter
    (fun a ->
      if a <> "" && a.[0] <> '-' && a.[0] <> '+' then
        match assign_parts a with
        | Some (k, append, v) ->
            if name = "local" || ((name = "declare" || name = "typeset") && io.locals <> []) then make_local io k;
            set_var io k (if append then Option.value (List.assoc_opt k io.env) ~default:"" ^ v else v)
        | None -> if (name = "local" || name = "declare" || name = "typeset") && io.locals <> [] && is_name a then (make_local io a; if not (List.mem_assoc a io.env) then ()))
    args

(* ---------- arithmetic: $(( )), (( )), let ---------- *)

let arith ~get ~set expr =
  let n = String.length expr in
  let toks = ref [] in
  let ops3 = [ "<<="; ">>=" ] and ops2 = [ "**"; "++"; "--"; "<="; ">="; "=="; "!="; "&&"; "||"; "+="; "-="; "*="; "/="; "%="; "&="; "|="; "^="; "<<"; ">>" ] in
  let i = ref 0 in
  let name_char c = match c with 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' -> true | _ -> false in
  while !i < n do
    let c = expr.[!i] in
    if c = ' ' || c = '\t' || c = '\n' then incr i
    else if c >= '0' && c <= '9' then begin
      let j = ref !i in
      while !j < n && (name_char expr.[!j] || expr.[!j] = '#' || expr.[!j] = '@') do incr j done;
      let s = String.sub expr !i (!j - !i) in
      let v =
        match String.index_opt s '#' with
        | Some k -> (
            match int_of_string_opt (String.sub s 0 k) with
            | Some base when base >= 2 && base <= 64 ->
                let digit c = match c with '0' .. '9' -> Char.code c - 48 | 'a' .. 'z' -> Char.code c - 87 | 'A' .. 'Z' -> if base <= 36 then Char.code c - 55 else Char.code c - 29 | '@' -> 62 | '_' -> 63 | _ -> 99 in
                String.fold_left (fun acc c -> match acc with Some a when digit c < base -> Some ((a * base) + digit c) | _ -> None) (Some 0) (drop (k + 1) s)
            | _ -> None)
        | None ->
            if String.length s > 2 && s.[0] = '0' && (s.[1] = 'x' || s.[1] = 'X') then int_of_string_opt s
            else if String.length s > 1 && s.[0] = '0' then int_of_string_opt ("0o" ^ drop 1 s)
            else int_of_string_opt s
      in
      (match v with Some v -> toks := `N v :: !toks | None -> raise (Arith_error (s ^ ": value too great for base (error token is \"" ^ s ^ "\")")));
      i := !j
    end
    else if c = '$' || c = '_' || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') then begin
      let i0 = if c = '$' then !i + 1 else !i in
      if c = '$' && i0 < n && expr.[i0] = '{' then (
        match String.index_from_opt expr i0 '}' with
        | Some e -> toks := `V (String.sub expr (i0 + 1) (e - i0 - 1)) :: !toks; i := e + 1
        | None -> raise (Arith_error "bad substitution"))
      else if c = '$' && i0 < n && (match expr.[i0] with '#' | '?' | '0' .. '9' -> true | _ -> false) then (toks := `V (String.make 1 expr.[i0]) :: !toks; i := i0 + 1)
      else begin
        let j = ref i0 in
        while !j < n && name_char expr.[!j] do incr j done;
        toks := `V (String.sub expr i0 (!j - i0)) :: !toks;
        i := !j
      end
    end
    else begin
      let op =
        if !i + 3 <= n && List.mem (String.sub expr !i 3) ops3 then String.sub expr !i 3
        else if !i + 2 <= n && List.mem (String.sub expr !i 2) ops2 then String.sub expr !i 2
        else String.make 1 c
      in
      toks := `O op :: !toks;
      i := !i + String.length op
    end
  done;
  let st = ref (List.rev !toks) in
  let peek () = match !st with t :: _ -> Some t | [] -> None in
  let adv () = match !st with _ :: r -> st := r | [] -> () in
  let b x = if x then 1 else 0 in
  let value live name =
    if not live then 0
    else
      match get name with
      | None -> 0
      | Some v -> (
          let v = String.trim v in
          if v = "" then 0
          else match int_of_string_opt v with Some x -> x | None -> (match get v with Some w -> Option.value (int_of_string_opt (String.trim w)) ~default:0 | None -> 0))
  in
  let div live a c f = if c = 0 then (if live then raise (Arith_error "division by 0 (error token is \"0\")") else 0) else f a c in
  let rec comma live =
    let v = ref (assign live) in
    while peek () = Some (`O ",") do adv (); v := assign live done;
    !v
  and assign live =
    match !st with
    | `V name :: `O (("=" | "+=" | "-=" | "*=" | "/=" | "%=" | "<<=" | ">>=" | "&=" | "|=" | "^=") as op) :: rest ->
        st := rest;
        let r = assign live in
        if not live then 0
        else
          let cur () = value live name in
          let v =
            match op with
            | "=" -> r | "+=" -> cur () + r | "-=" -> cur () - r | "*=" -> cur () * r
            | "/=" -> div live (cur ()) r ( / ) | "%=" -> div live (cur ()) r ( mod )
            | "<<=" -> cur () lsl r | ">>=" -> cur () asr r | "&=" -> cur () land r | "|=" -> cur () lor r | _ -> cur () lxor r
          in
          set name (string_of_int v);
          v
    | _ -> ternary live
  and ternary live =
    let c = lor_ live in
    if peek () = Some (`O "?") then begin
      adv ();
      let a = comma (live && c <> 0) in
      if peek () <> Some (`O ":") then raise (Arith_error "`:' expected for conditional expression");
      adv ();
      let e = ternary (live && c = 0) in
      if c <> 0 then a else e
    end
    else c
  and lor_ live = let l = ref (land_ live) in while peek () = Some (`O "||") do adv (); let r = land_ (live && !l = 0) in l := b (!l <> 0 || r <> 0) done; !l
  and land_ live = let l = ref (bitor live) in while peek () = Some (`O "&&") do adv (); let r = bitor (live && !l <> 0) in l := b (!l <> 0 && r <> 0) done; !l
  and binary ops next live =
    let l = ref (next live) in
    let rec loop () = match peek () with Some (`O o) when List.mem_assoc o ops -> adv (); let r = next live in l := (List.assoc o ops) live !l r; loop () | _ -> () in
    loop ();
    !l
  and bitor live = binary [ ("|", fun _ a c -> a lor c) ] bitxor live
  and bitxor live = binary [ ("^", fun _ a c -> a lxor c) ] bitand live
  and bitand live = binary [ ("&", fun _ a c -> a land c) ] equality live
  and equality live = binary [ ("==", fun _ a c -> b (a = c)); ("!=", fun _ a c -> b (a <> c)) ] relation live
  and relation live = binary [ ("<", fun _ a c -> b (a < c)); (">", fun _ a c -> b (a > c)); ("<=", fun _ a c -> b (a <= c)); (">=", fun _ a c -> b (a >= c)) ] shift live
  and shift live = binary [ ("<<", fun _ a c -> a lsl c); (">>", fun _ a c -> a asr c) ] additive live
  and additive live = binary [ ("+", fun _ a c -> a + c); ("-", fun _ a c -> a - c) ] multiplicative live
  and multiplicative live = binary [ ("*", fun _ a c -> a * c); ("/", fun lv a c -> div lv a c ( / )); ("%", fun lv a c -> div lv a c ( mod )) ] power live
  and power live =
    let base = unary live in
    if peek () = Some (`O "**") then (adv (); let e = power live in let rec pw a k = if k <= 0 then 1 else a * pw a (k - 1) in pw base e) else base
  and unary live =
    match peek () with
    | Some (`O "-") -> adv (); - unary live
    | Some (`O "+") -> adv (); unary live
    | Some (`O "!") -> adv (); b (unary live = 0)
    | Some (`O "~") -> adv (); lnot (unary live)
    | Some (`O (("++" | "--") as op)) -> (
        adv ();
        match peek () with
        | Some (`V name) -> adv (); let v = value live name + if op = "++" then 1 else -1 in if live then set name (string_of_int v); v
        | _ -> raise (Arith_error "syntax error: operand expected"))
    | _ -> postfix live
  and postfix live =
    match peek () with
    | Some (`V name) -> (
        adv ();
        match peek () with
        | Some (`O (("++" | "--") as op)) -> adv (); let v = value live name in if live then set name (string_of_int (v + if op = "++" then 1 else -1)); v
        | _ -> value live name)
    | Some (`N v) -> adv (); v
    | Some (`O "(") -> adv (); let v = comma live in if peek () <> Some (`O ")") then raise (Arith_error "missing `)'"); adv (); v
    | None -> raise (Arith_error "syntax error: operand expected (error token is \"\")")
    | Some (`O o) -> raise (Arith_error ("syntax error: operand expected (error token is \"" ^ o ^ "\")"))
  in
  if !st = [] then 0
  else
    let v = comma true in
    match !st with
    | [] -> v
    | `O o :: _ -> raise (Arith_error ("syntax error in expression (error token is \"" ^ o ^ "\")"))
    | _ -> raise (Arith_error "syntax error in expression")

let arith_io io expr = arith ~get:(io_get io) ~set:(set_var io) expr

(* ---------- words ----------

   The lexer keeps a word's expansions as markers, filled in when the
   command runs (so assignments, loops and $? see the current state):
     \001 K PAYLOAD \002   K = v/V variable spec, c/C command substitution
                           source, a/A arithmetic; lower case inside double
                           quotes, upper case unquoted (split, globbed)
     \003 X                X ('*' '?' '[') is an unquoted glob character
   Expansion adds, inside its buffer:
     \004 X                X is a quoted * ? [ or \ (a literal in patterns)
     \005                  a field separator from an unquoted expansion *)

(* index just past the ')' that closes the '(' at i, skipping quotes *)
let close_paren src i =
  let n = String.length src in
  let rec go j depth =
    if j >= n then n
    else
      match src.[j] with
      | '(' -> go (j + 1) (depth + 1)
      | ')' -> if depth = 1 then j + 1 else go (j + 1) (depth - 1)
      | '\'' -> (match String.index_from_opt src (j + 1) '\'' with Some k -> go (k + 1) depth | None -> n)
      | '"' -> let rec q k = if k >= n then n else if src.[k] = '\\' then q (k + 2) else if src.[k] = '"' then k + 1 else q (k + 1) in go (q (j + 1)) depth
      | '\\' -> go (j + 2) depth
      | _ -> go (j + 1) depth
  in
  go i 0

(* index of the '}' closing the "${" at i, past nested ${...} and quotes *)
let close_brace src i =
  let n = String.length src in
  let rec go j depth =
    if j >= n then None
    else
      match src.[j] with
      | '}' -> if depth = 0 then Some j else go (j + 1) (depth - 1)
      | '{' when j > 0 && src.[j - 1] = '$' -> go (j + 1) (depth + 1)
      | '\\' -> go (j + 2) depth
      | '"' -> let rec q k = if k >= n then n else if src.[k] = '\\' then q (k + 2) else if src.[k] = '"' then k + 1 else q (k + 1) in go (q (j + 1)) depth
      | _ -> go (j + 1) depth
  in
  go (i + 2) 0

(* $'...': ANSI-C quoting *)
let ansi_c s =
  let b = Buffer.create (String.length s) and n = String.length s in
  let rec go i =
    if i < n then
      if s.[i] = '\\' && i + 1 < n then begin
        let hex c = match c with '0' .. '9' -> Char.code c - 48 | 'a' .. 'f' -> Char.code c - 87 | 'A' .. 'F' -> Char.code c - 55 | _ -> -1 in
        match s.[i + 1] with
        | 'n' -> Buffer.add_char b '\n'; go (i + 2) | 't' -> Buffer.add_char b '\t'; go (i + 2) | 'r' -> Buffer.add_char b '\r'; go (i + 2)
        | 'a' -> Buffer.add_char b '\007'; go (i + 2) | 'b' -> Buffer.add_char b '\b'; go (i + 2) | 'e' | 'E' -> Buffer.add_char b '\027'; go (i + 2)
        | 'f' -> Buffer.add_char b '\012'; go (i + 2) | 'v' -> Buffer.add_char b '\011'; go (i + 2)
        | '\\' -> Buffer.add_char b '\\'; go (i + 2) | '\'' -> Buffer.add_char b '\''; go (i + 2) | '"' -> Buffer.add_char b '"'; go (i + 2)
        | 'x' ->
            let j = ref (i + 2) and v = ref 0 in
            while !j < n && !j < i + 4 && hex s.[!j] >= 0 do v := (!v * 16) + hex s.[!j]; incr j done;
            Buffer.add_char b (Char.chr (!v land 255)); go !j
        | '0' .. '7' ->
            let j = ref (i + 1) and v = ref 0 in
            while !j < n && !j < i + 4 && s.[!j] >= '0' && s.[!j] <= '7' do v := (!v * 8) + Char.code s.[!j] - 48; incr j done;
            Buffer.add_char b (Char.chr (!v land 255)); go !j
        | c -> Buffer.add_char b '\\'; Buffer.add_char b c; go (i + 2)
      end
      else (Buffer.add_char b s.[i]; go (i + 1))
  in
  go 0;
  Buffer.contents b

(* a $... expansion at src.[i]: [mark] adds a marker (or [add] the plain
   text); returns the index after it *)
let scan_dollar src i ~quoted ~mark ~add =
  let n = String.length src in
  let up c = if quoted then c else Char.uppercase_ascii c in
  if i + 2 < n && src.[i + 1] = '(' && src.[i + 2] = '(' then (
    let j = close_paren src (i + 1) in
    mark (up 'a') (String.sub src (i + 3) (max 0 (j - i - 5)));
    j)
  else if i + 1 < n && src.[i + 1] = '(' then (
    let j = close_paren src (i + 1) in
    mark (up 'c') (String.sub src (i + 2) (max 0 (j - i - 3)));
    j)
  else if i + 1 < n && src.[i + 1] = '{' then
    match close_brace src i with
    | Some j -> mark (up 'v') (String.sub src (i + 2) (j - i - 2)); j + 1
    | None -> add "$"; i + 1
  else if i + 1 < n && src.[i + 1] = '\'' && not quoted then (
    let rec close k = if k >= n then n else if src.[k] = '\\' then close (k + 2) else if src.[k] = '\'' then k else close (k + 1) in
    let j = close (i + 2) in
    add (ansi_c (String.sub src (i + 2) (max 0 (j - i - 2))));
    j + 1)
  else if i + 1 < n && (match src.[i + 1] with '?' | '@' | '*' | '#' | '$' | '!' | '-' | '0' .. '9' -> true | _ -> false) then (
    mark (up 'v') (String.make 1 src.[i + 1]);
    i + 2)
  else
    let j = ref (i + 1) in
    while !j < n && (match src.[!j] with 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' -> true | _ -> false) do incr j done;
    if !j = i + 1 then (add "$"; i + 1) else (mark (up 'v') (String.sub src (i + 1) (!j - i - 1)); !j)

(* a tilde-prefix at src.[i] = '~': the login name after it (often "")
   and where it ends, when it ends at a '/', the end of the word, or (in an
   assignment's value) a ':' *)
let tilde_prefix src i ~assignment =
  let n = String.length src in
  let j = ref (i + 1) in
  while !j < n && (match src.[!j] with 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' | '.' | '-' | '+' -> true | _ -> false) do incr j done;
  let user = String.sub src (i + 1) (!j - i - 1) in
  let ends = !j >= n || (match src.[!j] with '/' | ' ' | '\t' | '\n' | ';' | '|' | '&' | ')' | '<' | '>' -> true | ':' -> assignment | _ -> false) in
  if ends && (user = "" || user = "+" || user = "-" || not (String.contains user '+')) then Some (user, !j) else None

(* the word so far is NAME= or NAME=...: (tilde-prefixes follow its = and :) *)
let in_assignment so_far =
  let l = String.length so_far in
  l > 0 && (so_far.[l - 1] = '=' || so_far.[l - 1] = ':')
  && (match String.index_opt so_far '=' with Some e -> is_name (String.sub so_far 0 e) || (e > 0 && so_far.[e - 1] = '+' && is_name (String.sub so_far 0 (e - 1))) | None -> false)

(* text as one word, encoded like the lexer encodes words: for the
   operands of ${v:-word}, ${v#pattern} ... *)
let encode src =
  let n = String.length src in
  let b = Buffer.create n in
  let mark k p = Buffer.add_char b '\001'; Buffer.add_char b k; Buffer.add_string b p; Buffer.add_char b '\002' in
  let add s = Buffer.add_string b s in
  let rec dq i =
    if i >= n then n
    else if src.[i] = '"' then i + 1
    else if src.[i] = '\\' && i + 1 < n && (match src.[i + 1] with '"' | '\\' | '$' | '`' -> true | _ -> false) then (Buffer.add_char b src.[i + 1]; dq (i + 2))
    else if src.[i] = '$' then dq (scan_dollar src i ~quoted:true ~mark ~add)
    else if src.[i] = '`' then (let j = match String.index_from_opt src (i + 1) '`' with Some j -> j | None -> n in mark 'c' (String.sub src (i + 1) (max 0 (j - i - 1))); dq (j + 1))
    else (Buffer.add_char b src.[i]; dq (i + 1))
  in
  let rec go i =
    if i < n then
      match src.[i] with
      | '\'' -> (match String.index_from_opt src (i + 1) '\'' with Some j -> add (String.sub src (i + 1) (j - i - 1)); go (j + 1) | None -> add (drop (i + 1) src))
      | '"' -> go (dq (i + 1))
      | '\\' when i + 1 < n -> Buffer.add_char b src.[i + 1]; go (i + 2)
      | '$' -> go (scan_dollar src i ~quoted:false ~mark ~add)
      | '`' -> let j = match String.index_from_opt src (i + 1) '`' with Some j -> j | None -> n in mark 'C' (String.sub src (i + 1) (max 0 (j - i - 1))); go (j + 1)
      | ('*' | '?' | '[') as c -> Buffer.add_char b '\003'; Buffer.add_char b c; go (i + 1)
      | '~' when i = 0 -> (match tilde_prefix src i ~assignment:false with Some (u, j) -> mark 't' u; go j | None -> Buffer.add_char b '~'; go (i + 1))
      | c -> Buffer.add_char b c; go (i + 1)
  in
  go 0;
  Buffer.contents b

(* the plain text of an expanded word, and its glob pattern *)
let display s =
  let b = Buffer.create (String.length s) in
  String.iter (fun c -> if c <> '\003' && c <> '\004' then Buffer.add_char b (if c = '\005' then ' ' else c)) s;
  Buffer.contents b

let to_pattern s =
  let b = Buffer.create (String.length s) and n = String.length s in
  let rec go i =
    if i < n then
      match s.[i] with
      | '\003' when i + 1 < n -> Buffer.add_char b s.[i + 1]; go (i + 2)
      | '\004' when i + 1 < n -> Buffer.add_char b '\\'; Buffer.add_char b s.[i + 1]; go (i + 2)
      | '\005' -> Buffer.add_char b ' '; go (i + 1)
      | c -> Buffer.add_char b c; go (i + 1)
  in
  go 0;
  Buffer.contents b

(* pathname expansion; [pat] uses \ for literal characters *)
let glob_paths cwd pat =
  let absolute = pat <> "" && pat.[0] = '/' in
  let dir_only = Cmd.ends_with "/" pat in
  let comps = List.filter (( <> ) "") (String.split_on_char '/' pat) in
  let unescape s = let b = Buffer.create (String.length s) in let n = String.length s in let rec go i = if i < n then if s.[i] = '\\' && i + 1 < n then (Buffer.add_char b s.[i + 1]; go (i + 2)) else (Buffer.add_char b s.[i]; go (i + 1)) in go 0; Buffer.contents b in
  let node_at disp = Vfs.lookup ~cwd (if disp = "" then "." else disp) in
  let is_dir disp = match node_at disp with Some { kind = Dir _; _ } -> true | _ -> false in
  let join p name = if p = "" then name else if p = "/" then "/" ^ name else p ^ "/" ^ name in
  let rec go prefix = function
    | [] -> [ prefix ]
    | c :: rest ->
        if not (Glob.is_pattern c) then
          let disp = join prefix (unescape c) in
          if node_at disp = None || (rest <> [] && not (is_dir disp)) then [] else go disp rest
        else
          match node_at prefix with
          | Some ({ kind = Dir _; _ } as d) ->
              let names = List.map fst (Cmd.sorted_entries d) in
              let hidden_ok = c.[0] = '.' || starts_with "\\." c in
              List.concat_map
                (fun name ->
                  if (name.[0] = '.' && not hidden_ok) || not (Glob.matches c name) then []
                  else let disp = join prefix name in if rest = [] then [ disp ] else if is_dir disp then go disp rest else [])
                names
          | _ -> []
  in
  let found = go (if absolute then "/" else "") comps in
  if dir_only then List.filter_map (fun p -> if is_dir p then Some (p ^ "/") else None) found else found

let builtins =
  [ "sh"; "bash"; "dash"; "zsh"; "echo"; "printf"; "cat"; "ls"; "pwd"; "mkdir"; "rm"; "rmdir";
    "touch"; "true"; "false"; "test"; "["; "head"; "tail"; "wc"; "grep"; "egrep"; "fgrep"; "rg"; "sed"; "nl";
    "find"; "cp"; "mv"; "which"; "env"; "printenv"; "uname"; "whoami"; "id"; "date"; "sleep"; "basename";
    "dirname"; "apply_patch"; "applypatch"; "git"; "tee"; "sort"; "uniq"; "stat"; "realpath";
    "readlink"; "chmod"; "ln"; "xargs"; "tr"; "cut"; "seq"; "yes"; "hostname"; "file"; "diff"; "cmp";
    "mktemp"; "md5sum"; "sha1sum"; "sha224sum"; "sha256sum"; "sha384sum"; "sha512sum"; "b2sum";
    "tac"; "rev"; "paste"; "comm"; "nproc"; "timeout"; "expr"; "pantheon-inbox" ]

(* names `type` and `command -v` report as shell builtins *)
let shell_builtins =
  [ "cd"; "echo"; "printf"; "read"; "set"; "export"; "unset"; "source"; "."; "eval"; "exec"; "exit"; "return"; "shift"; "test"; "[";
    "true"; "false"; "pwd"; "type"; "command"; "builtin"; "let"; "local"; "declare"; "typeset"; "readonly"; "trap"; "wait"; "alias";
    "unalias"; "hash"; "ulimit"; "umask"; "break"; "continue"; ":"; "shopt"; "times"; "jobs"; "compgen" ]

(* ---------- output plumbing for one command ---------- *)

type out = { o : string -> unit Lwt.t; e : string -> unit Lwt.t }

let lines = Cmd.lines
let unlines = Cmd.unlines

let abs io p = Vfs.normalize ~cwd:io.cwd p

let read_path io p =
  match Vfs.resolve ~cwd:io.cwd p with
  | { kind = Chr "null"; _ }, _ -> Lwt.return (Ok "")
  | n, _ -> (match n.kind with Dir _ -> Lwt.return (Error "Is a directory") | Builtin b -> Lwt.return (Ok (Cmd.builtin_image b)) | Chr _ -> Lwt.return (Ok "") | _ -> Vfs.read_string n >|= fun s -> Ok s)
  | exception Vfs.Err e -> Lwt.return (Error (Cmd.strerror e))

let write_path ?(append = false) io p data =
  let open Vfs in
  match resolve ~cwd:io.cwd p with
  | { kind = Chr _; _ }, _ -> Lwt.return_unit
  | n, _ ->
      let pos = if append then size n else 0 in
      (if append then Lwt.return_unit else truncate n 0) >>= fun () ->
      write_bytes n pos (Bytes.of_string data) 0 (String.length data) >|= ignore
  | exception Err _ ->
      let dir, name = parent ~cwd:io.cwd p in
      add dir name (new_file data);
      Lwt.return_unit

let opt_flags args =
  let rec go fl = function
    | a :: r when String.length a > 1 && a.[0] = '-' && a <> "--" ->
        go (fl @ List.init (String.length a - 1) (fun i -> a.[i + 1])) r
    | "--" :: r -> (fl, r)
    | r -> (fl, r)
  in
  go [] args

let has fl c = List.mem c fl

(* echo -e / printf %b escapes; true if \c stopped the output *)
let echo_escapes s =
  let b = Buffer.create (String.length s) and n = String.length s in
  let rec go i =
    if i >= n then false
    else if s.[i] = '\\' && i + 1 < n then
      match s.[i + 1] with
      | 'c' -> true
      | '0' ->
          let j = ref (i + 2) and v = ref 0 in
          while !j < n && !j < i + 5 && s.[!j] >= '0' && s.[!j] <= '7' do v := (!v * 8) + Char.code s.[!j] - 48; incr j done;
          Buffer.add_char b (Char.chr (!v land 255)); go !j
      | 'x' ->
          let hex c = match c with '0' .. '9' -> Char.code c - 48 | 'a' .. 'f' -> Char.code c - 87 | 'A' .. 'F' -> Char.code c - 55 | _ -> -1 in
          let j = ref (i + 2) and v = ref 0 in
          while !j < n && !j < i + 4 && hex s.[!j] >= 0 do v := (!v * 16) + hex s.[!j]; incr j done;
          if !j = i + 2 then (Buffer.add_string b "\\x"; go (i + 2)) else (Buffer.add_char b (Char.chr (!v land 255)); go !j)
      | c ->
          (match c with
          | 'n' -> Buffer.add_char b '\n' | 't' -> Buffer.add_char b '\t' | 'r' -> Buffer.add_char b '\r' | 'a' -> Buffer.add_char b '\007'
          | 'b' -> Buffer.add_char b '\b' | 'e' | 'E' -> Buffer.add_char b '\027' | 'f' -> Buffer.add_char b '\012' | 'v' -> Buffer.add_char b '\011'
          | '\\' -> Buffer.add_char b '\\'
          | c -> Buffer.add_char b '\\'; Buffer.add_char b c);
          go (i + 2)
    else (Buffer.add_char b s.[i]; go (i + 1))
  in
  let stop = go 0 in
  (Buffer.contents b, stop)

(* quoting as bash's printf %q and set -x write it *)
let shell_quote s =
  if s = "" then "''"
  else if String.for_all (fun c -> match c with 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '-' | '.' | '/' | ',' | ':' | '=' | '+' | '@' | '%' -> true | _ -> false) s then s
  else "'" ^ String.concat "'\\''" (String.split_on_char '\'' s) ^ "'"

(* printf %q: backslashes, as bash writes it ($'...' for control characters) *)
let backslash_quote s =
  if s = "" then "''"
  else if String.exists (fun c -> Char.code c < 32 || Char.code c = 127) s then
    "$'" ^ String.concat "" (List.map (fun c -> match c with '\n' -> "\\n" | '\t' -> "\\t" | '\r' -> "\\r" | '\'' -> "\\'" | '\\' -> "\\\\" | c when Char.code c < 32 || Char.code c = 127 -> Printf.sprintf "\\%03o" (Char.code c) | c -> String.make 1 c) (List.of_seq (String.to_seq s))) ^ "'"
  else
    String.concat "" (List.map (fun c -> match c with 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '-' | '.' | '/' | ',' | ':' | '=' | '+' | '@' | '%' -> String.make 1 c | c -> "\\" ^ String.make 1 c) (List.of_seq (String.to_seq s)))

(* printf FORMAT ARGS: the format is reused while arguments remain *)
let printf_format fmt args =
  let b = Buffer.create 64 in
  let args = ref args and consumed = ref false and errors = ref [] and stop = ref false in
  let next () = match !args with x :: r -> args := r; consumed := true; Some x | [] -> None in
  let n = String.length fmt in
  let to_int s =
    let s = String.trim s in
    if s = "" then Some 0
    else if String.length s >= 2 && (s.[0] = '\'' || s.[0] = '"') then Some (Char.code s.[1])
    else match int_of_string_opt s with Some v -> Some v | None -> (match int_of_string_opt (if String.length s > 1 && s.[0] = '0' then "0o" ^ drop 1 s else s) with Some v -> Some v | None -> None)
  in
  let int_arg a = match a with None -> 0 | Some a -> (match to_int a with Some v -> v | None -> errors := (a ^ ": invalid number") :: !errors; 0) in
  let float_arg a = match a with None -> 0. | Some a -> (match float_of_string_opt (String.trim a) with Some v -> v | None -> (match to_int a with Some v -> float_of_int v | None -> errors := (a ^ ": invalid number") :: !errors; 0.)) in
  let pad ~left ~zero width s =
    let len = String.length s in
    if width <= len then s
    else if left then s ^ String.make (width - len) ' '
    else if zero then
      let sign, rest = if s <> "" && (s.[0] = '-' || s.[0] = '+' || s.[0] = ' ') then (String.make 1 s.[0], drop 1 s) else ("", s) in
      let pfx, rest = if starts_with "0x" rest || starts_with "0X" rest then (String.sub rest 0 2, drop 2 rest) else ("", rest) in
      sign ^ pfx ^ String.make (width - len) '0' ^ rest
    else String.make (width - len) ' ' ^ s
  in
  let pass () =
    let rec go i =
      if i < n && not !stop then
        if fmt.[i] = '\\' && i + 1 < n then begin
          let hex c = match c with '0' .. '9' -> Some (Char.code c - 48) | 'a' .. 'f' -> Some (Char.code c - 87) | 'A' .. 'F' -> Some (Char.code c - 55) | _ -> None in
          let oct c = match c with '0' .. '7' -> Some (Char.code c - 48) | _ -> None in
          let digits conv base maxd j =
            let rec go j v k = if k < maxd && j < n then (match conv fmt.[j] with Some d -> go (j + 1) ((v * base) + d) (k + 1) | None -> (v, j, k)) else (v, j, k) in
            go j 0 0
          in
          match fmt.[i + 1] with
          | 'n' -> Buffer.add_char b '\n'; go (i + 2)
          | 't' -> Buffer.add_char b '\t'; go (i + 2)
          | 'r' -> Buffer.add_char b '\r'; go (i + 2)
          | 'a' -> Buffer.add_char b '\007'; go (i + 2)
          | 'b' -> Buffer.add_char b '\b'; go (i + 2)
          | 'f' -> Buffer.add_char b '\012'; go (i + 2)
          | 'v' -> Buffer.add_char b '\011'; go (i + 2)
          | 'e' | 'E' -> Buffer.add_char b '\027'; go (i + 2)
          | '\\' -> Buffer.add_char b '\\'; go (i + 2)
          | '"' -> Buffer.add_char b '"'; go (i + 2)
          | 'c' -> stop := true
          | 'x' -> (
              match digits hex 16 2 (i + 2) with
              | v, j, k when k > 0 -> Buffer.add_char b (Char.chr (v land 255)); go j
              | _ -> Buffer.add_string b "\\x"; go (i + 2))
          | '0' .. '7' ->
              let start = if fmt.[i + 1] = '0' then i + 2 else i + 1 in
              let v, j, _ = digits oct 8 3 start in
              Buffer.add_char b (Char.chr (v land 255)); go j
          | c -> Buffer.add_char b '\\'; Buffer.add_char b c; go (i + 2)
        end
        else if fmt.[i] = '%' && i + 1 < n then begin
          if fmt.[i + 1] = '%' then (Buffer.add_char b '%'; go (i + 2))
          else begin
            let j = ref (i + 1) in
            let flags = Buffer.create 4 in
            while !j < n && String.contains "-+ #0" fmt.[!j] do Buffer.add_char flags fmt.[!j]; incr j done;
            let flags = Buffer.contents flags in
            let number () =
              if !j < n && fmt.[!j] = '*' then (incr j; Some (int_arg (next ())))
              else (let s = !j in while !j < n && fmt.[!j] >= '0' && fmt.[!j] <= '9' do incr j done; if !j > s then Some (int_of_string (String.sub fmt s (!j - s))) else None)
            in
            let width = number () in
            let prec = if !j < n && fmt.[!j] = '.' then (incr j; Some (Option.value (number ()) ~default:0)) else None in
            (* length modifiers are accepted and ignored *)
            while !j < n && String.contains "hlLjzt" fmt.[!j] do incr j done;
            if !j >= n then (Buffer.add_string b (String.sub fmt i (n - i)); go n)
            else begin
              let conv = fmt.[!j] in
              let left = String.contains flags '-' and zero = String.contains flags '0' in
              let width = match width with Some w when w < 0 -> -w | Some w -> w | None -> 0 in
              let left = left || (match width with _ -> false) in
              let signed v = if v >= 0 && String.contains flags '+' then "+" ^ string_of_int v else if v >= 0 && String.contains flags ' ' then " " ^ string_of_int v else string_of_int v in
              let min_digits s = match prec with Some p when String.length s < p -> String.make (p - String.length s) '0' ^ s | _ -> s in
              let body =
                match conv with
                | 's' -> let s = Option.value (next ()) ~default:"" in (match prec with Some p when p < String.length s -> String.sub s 0 p | _ -> s)
                | 'b' -> let s, st = echo_escapes (Option.value (next ()) ~default:"") in if st then stop := true; s
                | 'q' -> backslash_quote (Option.value (next ()) ~default:"")
                | 'c' -> (match next () with Some s when s <> "" -> String.make 1 s.[0] | _ -> "")
                | 'd' | 'i' | 'u' -> let v = int_arg (next ()) in let s = signed v in if v < 0 then "-" ^ min_digits (drop 1 s) else min_digits s
                | 'o' -> let v = int_arg (next ()) in (if String.contains flags '#' && v <> 0 then "0" else "") ^ min_digits (Printf.sprintf "%o" v)
                | 'x' -> let v = int_arg (next ()) in (if String.contains flags '#' && v <> 0 then "0x" else "") ^ min_digits (Printf.sprintf "%x" v)
                | 'X' -> let v = int_arg (next ()) in (if String.contains flags '#' && v <> 0 then "0X" else "") ^ min_digits (Printf.sprintf "%X" v)
                | 'f' | 'F' -> let v = float_arg (next ()) in let s = Printf.sprintf "%.*f" (Option.value prec ~default:6) v in if v >= 0. && String.contains flags '+' then "+" ^ s else s
                | 'e' | 'E' -> let v = float_arg (next ()) in let s = Printf.sprintf "%.*e" (Option.value prec ~default:6) v in if conv = 'E' then String.uppercase_ascii s else s
                | 'g' | 'G' -> let v = float_arg (next ()) in let s = Printf.sprintf "%.*g" (Option.value prec ~default:6) v in if conv = 'G' then String.uppercase_ascii s else s
                | c -> errors := Printf.sprintf "%%%c: invalid directive" c :: !errors; ""
              in
              let numeric = String.contains "diuoxXfFeEgG" conv in
              Buffer.add_string b (pad ~left ~zero:(zero && numeric && not left) width body);
              go (!j + 1)
            end
          end
        end
        else (Buffer.add_char b fmt.[i]; go (i + 1))
    in
    go 0
  in
  pass ();
  while !args <> [] && !consumed && not !stop do consumed := false; pass () done;
  (Buffer.contents b, List.rev !errors)

(* test / [ / [[ : args are (text, pattern) pairs *)
let test_eval io ~dbl (args : (string * string) list) =
  let st = ref args in
  let peek k = Option.map fst (List.nth_opt !st k) in
  let consume k = for _ = 1 to k do match !st with _ :: r -> st := r | [] -> () done in
  let lookup ?follow p = Vfs.lookup ?follow ~cwd:io.cwd p in
  let int_of ~op s =
    if dbl then (try arith_io io s with Arith_error m -> raise (Failure m))
    else match int_of_string_opt (String.trim s) with Some v -> v | None -> raise (Failure (s ^ ": integer expression expected"))
  in
  let unary op x =
    match op with
    | "-e" | "-a" -> lookup x <> None
    | "-f" -> (match lookup x with Some { kind = File _ | Builtin _; _ } -> true | _ -> false)
    | "-d" -> (match lookup x with Some { kind = Dir _; _ } -> true | _ -> false)
    | "-s" -> (match lookup x with Some ({ kind = File _; _ } as n) -> Vfs.size n > 0 | Some { kind = Dir _ | Builtin _; _ } -> true | _ -> false)
    | "-r" | "-w" | "-O" | "-G" | "-N" -> lookup x <> None
    | "-x" -> (match lookup x with Some ({ kind = File _; _ } as n) -> n.mode land 0o111 <> 0 | Some { kind = Dir _ | Builtin _; _ } -> true | _ -> false)
    | "-L" | "-h" -> (match lookup ~follow:false x with Some { kind = Symlink _; _ } -> true | _ -> false)
    | "-c" -> (match lookup x with Some { kind = Chr _; _ } -> true | _ -> false)
    | "-b" | "-p" | "-S" | "-t" | "-g" | "-u" | "-k" -> false
    | "-n" -> x <> ""
    | "-z" -> x = ""
    | "-v" -> io_get io x <> None
    | "-o" -> (match x with "errexit" -> io.errexit | "nounset" -> io.nounset | "xtrace" -> io.xtrace | "pipefail" -> io.pipefail | _ -> false)
    | _ -> false
  in
  let binary a op b bp =
    match op with
    | "=" | "==" -> if dbl then Glob.matches bp a else a = b
    | "!=" -> if dbl then not (Glob.matches bp a) else a <> b
    | "<" -> a < b
    | ">" -> a > b
    | "-eq" -> int_of ~op a = int_of ~op b
    | "-ne" -> int_of ~op a <> int_of ~op b
    | "-lt" -> int_of ~op a < int_of ~op b
    | "-gt" -> int_of ~op a > int_of ~op b
    | "-le" -> int_of ~op a <= int_of ~op b
    | "-ge" -> int_of ~op a >= int_of ~op b
    | "-nt" -> (match (lookup a, lookup b) with Some x, Some y -> x.mtime > y.mtime | Some _, None -> true | _ -> false)
    | "-ot" -> (match (lookup a, lookup b) with Some x, Some y -> x.mtime < y.mtime | None, Some _ -> true | _ -> false)
    | "-ef" -> (match (lookup a, lookup b) with Some x, Some y -> x == y | _ -> false)
    | "=~" -> (
        io.env <- List.filter (fun (k, _) -> not (starts_with "BASH_REMATCH" k)) io.env;
        match Regex.compile Regex.Ere b with
        | Error m -> raise (Failure ("invalid regular expression: " ^ m))
        | Ok re -> (
            match Regex.exec re a with
            | Some g ->
                set_var io "BASH_REMATCH" (Re.Group.get g 0);
                for k = 0 to re.groups do set_var io (Printf.sprintf "BASH_REMATCH[%d]" k) (try Re.Group.get g k with Not_found -> "") done;
                true
            | None -> false))
    | _ -> false
  in
  let unary_ops = [ "-e"; "-a"; "-f"; "-d"; "-s"; "-r"; "-w"; "-x"; "-L"; "-h"; "-n"; "-z"; "-b"; "-c"; "-p"; "-S"; "-t"; "-g"; "-u"; "-k"; "-O"; "-G"; "-N"; "-v"; "-o" ] in
  let binary_ops = [ "="; "=="; "!="; "<"; ">"; "-eq"; "-ne"; "-lt"; "-gt"; "-le"; "-ge"; "-nt"; "-ot"; "-ef" ] @ if dbl then [ "=~" ] else [] in
  let and_op = if dbl then "&&" else "-a" and or_op = if dbl then "||" else "-o" in
  let rec p_or () = let l = p_and () in if peek 0 = Some or_op && List.length !st > 1 then (consume 1; let r = p_or () in l || r) else l
  and p_and () = let l = p_not () in if peek 0 = Some and_op && List.length !st > 1 then (consume 1; let r = p_and () in l && r) else l
  and p_not () = if peek 0 = Some "!" && List.length !st > 1 then (consume 1; not (p_not ())) else primary ()
  and primary () =
    match !st with
    | ("(", _) :: _ :: _ when not (List.length !st >= 3 && List.mem (Option.get (peek 1)) binary_ops) ->
        consume 1;
        let v = p_or () in
        if peek 0 = Some ")" then consume 1 else raise (Failure "missing `)'");
        v
    | (a, _) :: (op, _) :: (b, bp) :: _ when List.mem op binary_ops -> consume 3; binary a op b bp
    | (op, _) :: (x, _) :: _ when List.mem op unary_ops -> consume 2; unary op x
    | (a, _) :: _ -> consume 1; a <> ""
    | [] -> false
  in
  match p_or () with
  | v -> if !st <> [] then Error (Option.get (peek 0) ^ ": unexpected operator") else Ok v
  | exception Failure m -> Error m

(* expr ARGS: GNU expr's grammar *)
let expr_eval args =
  let st = ref args in
  let peek () = match !st with t :: _ -> Some t | [] -> None in
  let adv () = match !st with _ :: r -> st := r | [] -> () in
  let num s = match int_of_string_opt (String.trim s) with Some v -> v | None -> raise (Failure "non-integer argument") in
  let is_num s = int_of_string_opt (String.trim s) <> None in
  let truth s = s <> "" && s <> "0" in
  let rec p_or () = let l = p_and () in if peek () = Some "|" then (adv (); let r = p_or () in if truth l then l else if truth r then r else "0") else l
  and p_and () = let l = p_cmp () in if peek () = Some "&" then (adv (); let r = p_and () in if truth l && truth r then l else "0") else l
  and p_cmp () =
    let l = p_add () in
    match peek () with
    | Some (("=" | "==" | "!=" | "<" | ">" | "<=" | ">=") as op) ->
        adv ();
        let r = p_add () in
        let c = if is_num l && is_num r then compare (num l) (num r) else compare l r in
        let v = match op with "=" | "==" -> c = 0 | "!=" -> c <> 0 | "<" -> c < 0 | ">" -> c > 0 | "<=" -> c <= 0 | _ -> c >= 0 in
        if v then "1" else "0"
    | _ -> l
  and p_add () =
    let l = ref (p_mul ()) in
    while peek () = Some "+" || peek () = Some "-" do let op = Option.get (peek ()) in adv (); let r = p_mul () in l := string_of_int (if op = "+" then num !l + num r else num !l - num r) done;
    !l
  and p_mul () =
    let l = ref (p_match ()) in
    while peek () = Some "*" || peek () = Some "/" || peek () = Some "%" do
      let op = Option.get (peek ()) in
      adv ();
      let r = num (p_match ()) in
      if r = 0 && op <> "*" then raise (Failure "division by zero");
      l := string_of_int (match op with "*" -> num !l * r | "/" -> num !l / r | _ -> num !l mod r)
    done;
    !l
  and p_match () =
    let l = p_prim () in
    if peek () = Some ":" then (adv (); let r = p_prim () in match_ l r) else l
  and match_ s re =
    match Regex.compile Regex.Bre re with
    | Error m -> raise (Failure m)
    | Ok r -> (
        match Regex.exec r s with
        | Some g when fst (Re.Group.offset g 0) = 0 -> if r.groups > 0 then (try Re.Group.get g 1 with Not_found -> "") else string_of_int (snd (Re.Group.offset g 0))
        | _ -> if r.groups > 0 then "" else "0")
  and p_prim () =
    match peek () with
    | Some "(" -> adv (); let v = p_or () in if peek () = Some ")" then adv () else raise (Failure "syntax error: expecting ')'"); v
    | Some "length" -> adv (); string_of_int (String.length (p_prim ()))
    | Some "substr" -> adv (); let s = p_prim () in let p = num (p_prim ()) and l = num (p_prim ()) in if p < 1 || l < 1 || p > String.length s then "" else String.sub s (p - 1) (min l (String.length s - p + 1))
    | Some "index" -> adv (); let s = p_prim () and chars = p_prim () in let rec f i = if i >= String.length s then 0 else if String.contains chars s.[i] then i + 1 else f (i + 1) in string_of_int (f 0)
    | Some "match" -> adv (); let s = p_prim () in let r = p_prim () in match_ s r
    | Some "+" -> adv (); (match peek () with Some t -> adv (); t | None -> raise (Failure "syntax error"))
    | Some t -> adv (); t
    | None -> raise (Failure "syntax error: missing argument")
  in
  match p_or () with
  | v -> if !st <> [] then Error ("syntax error: unexpected argument '" ^ List.hd !st ^ "'") else Ok v
  | exception Failure m -> Error m

(* ---------- apply_patch (Codex patch format) ---------- *)

let apply_patch io text out =
  let ls = lines text in
  let err m = out.e ("apply_patch: " ^ m ^ "\n") >|= fun () -> 1 in
  let rec find_start = function
    | l :: r when String.trim l = "*** Begin Patch" -> Some r
    | _ :: r -> find_start r
    | [] -> None
  in
  let starts_with p s = String.length s >= String.length p && String.sub s 0 (String.length p) = p in
  let after p s = String.trim (String.sub s (String.length p) (String.length s - String.length p)) in
  match find_start ls with
  | None -> err "missing *** Begin Patch"
  | Some body ->
      (* split into file operations *)
      let rec ops acc cur = function
        | [] -> List.rev (match cur with Some c -> c :: acc | None -> acc)
        | l :: r when starts_with "*** End Patch" l -> ops acc cur []
        | l :: r when starts_with "*** Add File:" l || starts_with "*** Update File:" l || starts_with "*** Delete File:" l ->
            let acc = match cur with Some c -> c :: acc | None -> acc in
            ops acc (Some (l, [])) r
        | l :: r -> (
            match cur with Some (h, b) -> ops acc (Some (h, b @ [ l ])) r | None -> ops acc cur r)
      in
      let changed = ref [] in
      Lwt_list.fold_left_s
        (fun rc (h, b) ->
          if rc <> 0 then Lwt.return rc
          else if starts_with "*** Add File:" h then begin
            let p = after "*** Add File:" h in
            let content = unlines (List.map (fun l -> if starts_with "+" l then String.sub l 1 (String.length l - 1) else l) b) in
            let dir = Filename.dirname (abs io p) in
            ignore (Vfs.mkdir_p dir);
            changed := ("A " ^ p) :: !changed;
            write_path io p content >|= fun () -> 0
          end
          else if starts_with "*** Delete File:" h then begin
            let p = after "*** Delete File:" h in
            (match Vfs.parent ~cwd:io.cwd p with
            | dir, name -> Hashtbl.remove (Vfs.entries dir) name
            | exception Vfs.Err _ -> ());
            changed := ("D " ^ p) :: !changed;
            Lwt.return 0
          end
          else begin
            let p = after "*** Update File:" h in
            let move_to, b =
              match b with
              | l :: r when starts_with "*** Move to:" l -> (Some (after "*** Move to:" l), r)
              | _ -> (None, b)
            in
            read_path io p >>= function
            | Error e -> err (p ^ ": " ^ e)
            | Ok orig ->
                let file = Array.of_list (lines orig) in
                (* hunks separated by @@ lines *)
                let hunks =
                  List.fold_left
                    (fun acc l ->
                      if starts_with "@@" l then [] :: acc
                      else if starts_with "*** End of File" l then acc
                      else match acc with h :: r -> (l :: h) :: r | [] -> [ [ l ] ])
                    [] b
                  |> List.rev_map List.rev |> List.filter (( <> ) [])
                in
                let cur = ref (Array.to_list file) and pos = ref 0 in
                let ok = ref true in
                List.iter
                  (fun hunk ->
                    let old_ = List.filter_map (fun l -> if starts_with "+" l then None else Some (if l = "" then "" else String.sub l 1 (String.length l - 1))) hunk in
                    let new_ = List.filter_map (fun l -> if starts_with "-" l then None else Some (if l = "" then "" else String.sub l 1 (String.length l - 1))) hunk in
                    let arr = Array.of_list !cur in
                    let n = List.length old_ in
                    let matches i trim =
                      let rec go j = function
                        | [] -> true
                        | x :: r -> i + j < Array.length arr && (if trim then String.trim arr.(i + j) = String.trim x else arr.(i + j) = x) && go (j + 1) r
                      in
                      go 0 old_
                    in
                    let rec search i trim = if i + n > Array.length arr then None else if matches i trim then Some i else search (i + 1) trim in
                    let found = match search !pos false with Some i -> Some i | None -> (match search 0 false with Some i -> Some i | None -> search 0 true) in
                    match found with
                    | None -> ok := false
                    | Some i ->
                        let before = Array.to_list (Array.sub arr 0 i) in
                        let rest = Array.to_list (Array.sub arr (i + n) (Array.length arr - i - n)) in
                        cur := before @ new_ @ rest;
                        pos := i + List.length new_)
                  hunks;
                if not !ok then err ("failed to find context in " ^ p)
                else begin
                  let target = Option.value move_to ~default:p in
                  if move_to <> None then (match Vfs.parent ~cwd:io.cwd p with dir, name -> Hashtbl.remove (Vfs.entries dir) name | exception Vfs.Err _ -> ());
                  changed := ("M " ^ target) :: !changed;
                  write_path io target (unlines !cur) >|= fun () -> 0
                end
          end)
        0 (ops [] None body)
      >>= fun rc ->
      if rc = 0 then
        out.o ("Success. Updated the following files:\n" ^ unlines (List.rev !changed)) >|= fun () -> 0
      else Lwt.return rc

(* ---------- file commands that stay here ---------- *)

let perm_bits (n : Vfs.node) =
  let m = n.mode in
  let b i c = if m land (1 lsl i) <> 0 then c else '-' in
  Printf.sprintf "%c%c%c%c%c%c%c%c%c" (b 8 'r') (b 7 'w') (b 6 'x') (b 5 'r') (b 4 'w') (b 3 'x') (b 2 'r') (b 1 'w') (b 0 'x')

(* chmod MODE: octal or symbolic ([ugoa]*[+-=][rwxX]*, comma separated) *)
let apply_mode spec (n : Vfs.node) =
  match int_of_string_opt ("0o" ^ spec) with
  | Some m -> n.mode <- m; true
  | None ->
      List.for_all
        (fun clause ->
          let i = ref 0 and who = ref 0 in
          while !i < String.length clause && String.contains "ugoa" clause.[!i] do
            (who := !who lor match clause.[!i] with 'u' -> 0o4700 | 'g' -> 0o2070 | 'o' -> 0o1007 | _ -> 0o7777);
            incr i
          done;
          let who = if !who = 0 then 0o7777 else !who in
          if !i >= String.length clause || not (String.contains "+-=" clause.[!i]) then false
          else
            let op = clause.[!i] in
            let perms = String.fold_left (fun a c -> a lor match c with 'r' -> 0o444 | 'w' -> 0o222 | 'x' -> 0o111 | 'X' -> (match n.kind with Dir _ -> 0o111 | _ -> if n.mode land 0o111 <> 0 then 0o111 else 0) | 's' -> 0o6000 | 't' -> 0o1000 | _ -> 0) 0 (drop (!i + 1) clause) in
            let bits = perms land who in
            (match op with '+' -> n.mode <- n.mode lor bits | '-' -> n.mode <- n.mode land lnot bits | _ -> n.mode <- (n.mode land lnot (who land 0o7777)) lor bits);
            true)
        (String.split_on_char ',' spec)

let rec copy_node (n : Vfs.node) =
  let c =
    match n.kind with
    | Dir h -> let h' = Hashtbl.create (Hashtbl.length h) in Hashtbl.iter (fun k v -> Hashtbl.replace h' k (copy_node v)) h; Vfs.mk (Dir h') n.mode
    | File { data = Vfs.Mem { b; size } } -> Vfs.mk (File { data = Vfs.Mem { b = Bytes.sub b 0 size; size } }) n.mode
    | File { data = Vfs.Disk d } -> Vfs.mk (File { data = Vfs.Disk d }) n.mode
    | k -> Vfs.mk k n.mode
  in
  c.mtime <- n.mtime;
  c

(* canonical path: [missing] components allowed at the end (0: none, 1: the last, max_int: any) *)
let canonical io ~missing p =
  let abs = Vfs.normalize ~cwd:io.cwd p in
  let parts = List.filter (( <> ) "") (String.split_on_char '/' abs) in
  let rec go resolved = function
    | [] -> Some resolved
    | name :: rest -> (
        let cand = if resolved = "/" then "/" ^ name else resolved ^ "/" ^ name in
        match Vfs.resolve ~cwd:"/" cand with
        | _, real -> go real rest
        | exception Vfs.Err _ -> if List.length rest < missing then Some (List.fold_left (fun acc x -> if acc = "/" then "/" ^ x else acc ^ "/" ^ x) cand rest) else None)
  in
  go "/" parts

let relative_to ~base p =
  let split s = List.filter (( <> ) "") (String.split_on_char '/' s) in
  let rec common a b = match (a, b) with x :: r, y :: s when x = y -> common r s | _ -> (a, b) in
  let a, b = common (split base) (split p) in
  match List.map (fun _ -> "..") a @ b with [] -> "." | l -> String.concat "/" l

(* ---------- commands ---------- *)

(* stdin sources that `read` consumes a line at a time (a while loop's
   input), keyed by the closure itself *)
let consumable : ((unit -> string Lwt.t) * string option ref) list ref = ref []

let script_exit f = Lwt.catch f (function Exit_shell rc -> Lwt.return rc | Return rc -> Lwt.return rc | Break _ | Continue _ -> Lwt.return 0 | e -> Lwt.fail e)

(* run [f] with the shell state it may change restored afterwards *)
let subshell io f =
  let cwd = io.cwd and env = io.env and pos = io.pos and arg0 = io.arg0 and funcs = io.funcs and channels = io.channels in
  let errexit = io.errexit and nounset = io.nounset and xtrace = io.xtrace and pipefail = io.pipefail in
  let locals = io.locals and trap = io.exit_trap and piped = io.piped and cond = io.cond in
  Lwt.finalize (fun () -> script_exit f) (fun () ->
      io.cwd <- cwd; io.env <- env; io.pos <- pos; io.arg0 <- arg0; io.funcs <- funcs; io.channels <- channels;
      io.errexit <- errexit; io.nounset <- nounset; io.xtrace <- xtrace; io.pipefail <- pipefail;
      io.locals <- locals; io.exit_trap <- trap; io.piped <- piped; io.cond <- cond;
      Lwt.return_unit)

(* Images that ship jj (/usr/bin/jj) have no git. The answer names the jj
   command for the git subcommand the agent ran, so it can switch at once. *)
let jj_for_git args =
  let rec sub = function
    | ("-C" | "-c" | "--git-dir" | "--work-tree") :: _ :: r -> sub r
    | a :: r when a <> "" && a.[0] = '-' -> sub r
    | a :: _ -> Some a
    | [] -> None
  in
  let instead = match sub args with
    | Some "status" -> "run `jj st`"
    | Some "diff" -> "run `jj diff --git`"
    | Some "log" -> "run `jj log`"
    | Some "show" -> "run `jj show --git`"
    | Some "ls-files" -> "run `jj file list`"
    | Some "rev-parse" -> "the commit the run began from is `jj log -r @- --no-graph -T commit_id`"
    | Some ("add" | "rm" | "mv" | "stage") -> "there is nothing to stage: jj tracks new, changed and deleted files by itself (see `jj st`)"
    | Some "commit" -> "run `jj commit -m MESSAGE`"
    | Some ("restore" | "checkout") -> "run `jj restore PATH` to undo changes to a file"
    | Some "blame" -> "run `jj file annotate PATH`"
    | Some "grep" -> "run `grep -rn PATTERN .`"
    | _ -> "run `jj st` to see what changed"
  in
  "Use `jj` not `git`: " ^ instead ^ ".\n"
  ^ "jj equivalents: jj st (status), jj diff --git (diff), jj log, jj show --git, jj file list (ls-files); no staging.\n"

(* how Grok Build's bash tool wrapper begins *)
let grok_wrapper = "IFS= builtin read -r -d '' __grok_user_cmd <&5;"

(* Lexing and parsing are explicit boundaries for the Soma migration.
   Heredoc slots remain shared with the executor. *)
let lex src =
  (* ---- lexing ---- (markers: see "words" above) *)
  let n = String.length src in
  let toks = ref [] and cur = Buffer.create 32 and have = ref false in
  let heredocs = ref [] in
  (* inside [[ ]]: && || < > ( ) are words *)
  let in_dbl = ref false in
  let push () =
    if !have then begin
      let w = Buffer.contents cur in
      if w = "\003[\003[" && not !in_dbl then in_dbl := true else if w = "]]" then in_dbl := false;
      toks := `W w :: !toks;
      Buffer.clear cur;
      have := false
    end
  in
  let mark k payload = Buffer.add_char cur '\001'; Buffer.add_char cur k; Buffer.add_string cur payload; Buffer.add_char cur '\002' in
  let add s = Buffer.add_string cur s in
  let dollar i ~quoted = scan_dollar src i ~quoted ~mark ~add in
  let backtick i ~quoted =
    let j = match String.index_from_opt src (i + 1) '`' with Some j -> j | None -> n in
    mark (if quoted then 'c' else 'C') (String.sub src (i + 1) (max 0 (j - i - 1)));
    j + 1
  in
  (* the next char ends a reserved word like { or } *)
  let ends_word j = j >= n || (match src.[j] with ' ' | '\t' | '\n' | ';' | ')' | '&' | '|' -> true | _ -> false) in
  let i = ref 0 in
  while !i < n do
    let c = src.[!i] in
    (match c with
    | ' ' | '\t' -> push (); incr i
    | '\n' -> push (); toks := `Op ";" :: !toks; incr i;
        (* collect pending heredoc bodies *)
        List.iter
          (fun (delim, strip_tabs, slot) ->
            let b = Buffer.create 256 in
            let fin = ref false in
            while (not !fin) && !i < n do
              let e = match String.index_from_opt src !i '\n' with Some e -> e | None -> n in
              let line = String.sub src !i (e - !i) in
              i := e + 1;
              let line = if strip_tabs then (let k = ref 0 in while !k < String.length line && line.[!k] = '\t' do incr k done; drop !k line) else line in
              if line = delim || (String.trim line = delim && not strip_tabs) then fin := true else (Buffer.add_string b line; Buffer.add_char b '\n')
            done;
            slot := Buffer.contents b)
          (List.rev !heredocs);
        heredocs := []
    | '\'' ->
        have := true;
        let j = try String.index_from src (!i + 1) '\'' with Not_found -> n in
        Buffer.add_string cur (String.sub src (!i + 1) (max 0 (j - !i - 1)));
        i := j + 1
    | '"' ->
        have := true;
        incr i;
        while !i < n && src.[!i] <> '"' do
          if src.[!i] = '\\' && !i + 1 < n && (match src.[!i + 1] with '"' | '\\' | '$' | '`' -> true | '\n' -> true | _ -> false) then (if src.[!i + 1] <> '\n' then Buffer.add_char cur src.[!i + 1]; i := !i + 2)
          else if src.[!i] = '$' then i := dollar !i ~quoted:true
          else if src.[!i] = '`' then i := backtick !i ~quoted:true
          else (Buffer.add_char cur src.[!i]; incr i)
        done;
        incr i
    | '\\' when !i + 1 < n -> if src.[!i + 1] <> '\n' then (have := true; Buffer.add_char cur src.[!i + 1]); i := !i + 2
    | '$' -> have := true; i := dollar !i ~quoted:false
    | '`' -> have := true; i := backtick !i ~quoted:false
    | ('*' | '?' | '[') -> have := true; Buffer.add_char cur '\003'; Buffer.add_char cur c; incr i
    | '~' when not !in_dbl && (not !have || in_assignment (Buffer.contents cur)) -> (
        let assignment = !have in
        have := true;
        match tilde_prefix src !i ~assignment with
        | Some (u, j) -> mark 't' u; i := j
        | None -> Buffer.add_char cur '~'; incr i)
    | '#' when not !have -> (match String.index_from_opt src !i '\n' with Some j -> i := j | None -> i := n)
    | ('&' | '|') when !in_dbl && !i + 1 < n && src.[!i + 1] = c -> push (); toks := `W (String.make 2 c) :: !toks; i := !i + 2
    | ('<' | '>' | '(' | ')' | '|') when !in_dbl -> have := true; Buffer.add_char cur c; incr i
    | ';' when !i + 1 < n && src.[!i + 1] = ';' -> push (); toks := `Op ";;" :: !toks; i := !i + 2
    | ';' -> push (); toks := `Op ";" :: !toks; incr i
    | '&' when !i + 1 < n && src.[!i + 1] = '&' -> push (); toks := `Op "&&" :: !toks; i := !i + 2
    | '|' when !i + 1 < n && src.[!i + 1] = '|' -> push (); toks := `Op "||" :: !toks; i := !i + 2
    | '|' when !i + 1 < n && src.[!i + 1] = '&' -> push (); toks := `Redir "2>&" :: !toks; toks := `W "1" :: List.tl !toks |> (fun l -> `Op "|" :: `W "1" :: `Redir "2>&" :: List.tl l) |> (fun l -> l); i := !i + 2
    | '|' -> push (); toks := `Op "|" :: !toks; incr i
    | '&' when !i + 1 < n && src.[!i + 1] = '>' -> push (); (if !i + 2 < n && src.[!i + 2] = '>' then (toks := `Redir "&>>" :: !toks; i := !i + 3) else (toks := `Redir "&>" :: !toks; i := !i + 2))
    | '&' -> push (); incr i (* background: run in the foreground *)
    | '<' when !i + 1 < n && src.[!i + 1] = '<' && not (!i + 2 < n && src.[!i + 2] = '<') ->
        push ();
        i := !i + 2;
        let strip_tabs = !i < n && src.[!i] = '-' in
        if strip_tabs then incr i;
        while !i < n && src.[!i] = ' ' do incr i done;
        let j = ref !i in
        while !j < n && src.[!j] <> '\n' && src.[!j] <> ' ' && src.[!j] <> ';' && src.[!j] <> '|' && src.[!j] <> '&' && src.[!j] <> ')' && src.[!j] <> '>' && src.[!j] <> '<' do incr j done;
        let raw = String.sub src !i (!j - !i) in
        let quoted = String.contains raw '\'' || String.contains raw '"' || String.contains raw '\\' in
        let delim = String.concat "" (String.split_on_char '\\' (String.concat "" (String.split_on_char '\'' (String.concat "" (String.split_on_char '"' raw))))) in
        let slot = ref "" in
        heredocs := (delim, strip_tabs, slot) :: !heredocs;
        toks := `Heredoc slot :: !toks;
        (* an unquoted delimiter means the body expands $ and ` *)
        if not quoted then toks := `W "\001H\002" :: !toks;
        i := !j
    | '<' when !i + 2 < n && src.[!i + 1] = '<' && src.[!i + 2] = '<' ->
        (* <<< here-string: the next word, plus a newline *)
        push (); i := !i + 3; toks := `Redir "<<<" :: !toks
    | '>' | '<' ->
        let fdpfx = if !have && (let s = Buffer.contents cur in String.length s = 1 && s.[0] >= '0' && s.[0] <= '9') then (let s = Buffer.contents cur in Buffer.clear cur; have := false; s) else "" in
        push ();
        let op =
          if c = '>' && !i + 1 < n && src.[!i + 1] = '>' then (i := !i + 2; ">>")
          else if c = '>' && !i + 1 < n && src.[!i + 1] = '|' then (i := !i + 2; ">") (* >| ignores noclobber *)
          else if !i + 1 < n && src.[!i + 1] = '&' then (i := !i + 2; String.make 1 c ^ "&")
          else (incr i; String.make 1 c)
        in
        toks := `Redir (fdpfx ^ op) :: !toks
    | '(' when !i + 1 < n && src.[!i + 1] = ')' && !have && Buffer.length cur > 0 && Buffer.nth cur (Buffer.length cur - 1) = '=' ->
        (* x=() : an empty array, kept as a word *)
        Buffer.add_string cur "()"; i := !i + 2
    | '(' when !have && Buffer.length cur > 0 && Buffer.nth cur (Buffer.length cur - 1) = '=' ->
        (* x=(a b c): an array, kept as the words' text *)
        let j = close_paren src !i in
        Buffer.add_string cur (String.sub src (!i + 1) (max 0 (j - !i - 2))); i := j
    | '(' when !i + 1 < n && src.[!i + 1] = ')' -> push (); toks := `Op "()" :: !toks; i := !i + 2
    | '(' when (not !have) && !i + 1 < n && src.[!i + 1] = '(' ->
        (* (( arithmetic )) as a command *)
        let j = close_paren src !i in
        toks := `W ("\001A" ^ String.sub src (!i + 2) (max 0 (j - !i - 4)) ^ "\002") :: `W "((" :: !toks;
        i := j
    | '(' | ')' -> push (); toks := `Op (String.make 1 c) :: !toks; incr i
    | '{' when (not !have) && ends_word (!i + 1) -> toks := `Op "{" :: !toks; incr i
    | '}' when (not !have) && ends_word (!i + 1) -> toks := `Op "}" :: !toks; incr i
    | c -> have := true; Buffer.add_char cur c; incr i)
  done;
  push ();
  List.rev !toks

let parse_tokens toks =
  let stream = ref toks in
  let peek () = match !stream with t :: _ -> Some t | [] -> None in
  let next () = match !stream with t :: r -> stream := r; Some t | [] -> None in
  let rec skip_seps () = match peek () with Some (`Op ";") -> ignore (next ()); skip_seps () | _ -> () in
  let expect_word w = skip_seps (); match peek () with Some (`W x) when x = w -> ignore (next ()) | _ -> () in
  let redirs () =
    let rec go acc =
      match peek () with
      | Some (`Redir _ as r) -> ignore (next ()); (match peek () with Some (`W _ as w) -> ignore (next ()); go (w :: r :: acc) | _ -> go (r :: acc))
      | Some (`Heredoc _ as h) -> ignore (next ()); (match peek () with Some (`W "\001H\002" as w) -> ignore (next ()); go (w :: h :: acc) | _ -> go (h :: acc))
      | _ -> List.rev acc
    in
    go []
  in
  let rec parse_list stops =
    (* andor lists separated by ; up to a reserved word in stops *)
    let rec go acc =
      skip_seps ();
      match peek () with
      | None -> List.rev acc
      | Some (`W w) when List.mem w stops -> List.rev acc
      | Some (`Op o) when List.mem o stops -> List.rev acc
      | Some (`Op (")" | "}" | ";;")) -> List.rev acc
      | _ ->
          let before = !stream in
          let a = parse_andor stops in
          (* always make progress: drop a token nothing could parse *)
          if !stream == before then (ignore (next ()); go acc) else go (a :: acc)
    in
    go []
  and parse_andor stops =
    let first = parse_pipeline stops in
    let rec go acc =
      match peek () with
      | Some (`Op (("&&" | "||") as o)) -> ignore (next ()); skip_seps (); let p = parse_pipeline stops in go ((o, p) :: acc)
      | _ -> List.rev acc
    in
    (first, go [])
  and parse_pipeline stops =
    let c = parse_cmd stops in
    match peek () with Some (`Op "|") -> ignore (next ()); skip_seps (); c :: parse_pipeline stops | _ -> [ c ]
  and parse_cmd stops =
    match peek () with
    | Some (`W "!") -> ignore (next ()); Not (parse_cmd stops)
    | Some (`W "time") when (match !stream with _ :: `W _ :: _ -> true | _ -> false) -> ignore (next ()); parse_cmd stops
    | Some (`W "if") ->
        ignore (next ());
        let rec arms acc =
          let cond = parse_list [ "then" ] in
          expect_word "then";
          let body = parse_list [ "elif"; "else"; "fi" ] in
          match next () with
          | Some (`W "elif") -> arms ((cond, body) :: acc)
          | Some (`W "else") -> let e = parse_list [ "fi" ] in expect_word "fi"; (List.rev ((cond, body) :: acc), e)
          | _ -> (List.rev ((cond, body) :: acc), [])
        in
        let a, e = arms [] in
        If (a, e, redirs ())
    | Some (`W (("while" | "until") as k)) ->
        ignore (next ());
        let cond = parse_list [ "do" ] in
        expect_word "do";
        let body = parse_list [ "done" ] in
        expect_word "done";
        While (k = "until", cond, body, redirs ())
    | Some (`W "for") ->
        ignore (next ());
        let var = match next () with Some (`W v) -> v | _ -> "_" in
        skip_seps ();
        let words =
          match peek () with
          | Some (`W "in") ->
              ignore (next ());
              let rec ws acc = match peek () with Some (`W w) when w <> "do" -> ignore (next ()); ws (`W w :: acc) | _ -> List.rev acc in
              Some (ws [])
          | _ -> None
        in
        expect_word "do";
        let body = parse_list [ "done" ] in
        expect_word "done";
        For (var, words, body, redirs ())
    | Some (`W "case") ->
        ignore (next ());
        let subject = match next () with Some (`W w) -> `W w | _ -> `W "" in
        expect_word "in";
        let rec arms acc =
          skip_seps ();
          match peek () with
          | Some (`W "esac") | None -> ignore (next ()); List.rev acc
          | _ ->
              (match peek () with Some (`Op "(") -> ignore (next ()) | _ -> ());
              let rec pats acc = match next () with Some (`W p) -> (match peek () with Some (`Op "|") -> ignore (next ()); pats (`W p :: acc) | _ -> List.rev (`W p :: acc)) | _ -> List.rev acc in
              let ps = pats [] in
              (match peek () with Some (`Op ")") -> ignore (next ()) | _ -> ());
              let body = parse_list [ "esac" ] in
              (match peek () with Some (`Op ";;") -> ignore (next ()) | _ -> ());
              arms ((ps, body) :: acc)
        in
        let a = arms [] in
        Case (subject, a, redirs ())
    | Some (`Op "{") ->
        ignore (next ());
        let body = parse_list [ "}" ] in
        (match peek () with Some (`Op "}") -> ignore (next ()) | _ -> ());
        Group (body, redirs ())
    | Some (`Op "(") ->
        ignore (next ());
        let body = parse_list [ ")" ] in
        (match peek () with Some (`Op ")") -> ignore (next ()) | _ -> ());
        Subshell (body, redirs ())
    | Some (`W "function") -> (
        ignore (next ());
        match next () with
        | Some (`W name) ->
            (match peek () with Some (`Op "()") -> ignore (next ()) | _ -> ());
            skip_seps ();
            Func (name, parse_cmd stops)
        | _ -> Simple [])
    | Some (`W name) when (match !stream with _ :: `Op "()" :: _ -> true | _ -> false) ->
        ignore (next ()); ignore (next ()); skip_seps ();
        Func (name, parse_cmd stops)
    | _ ->
        let rec simple acc =
          match peek () with
          | Some ((`W _ | `Redir _ | `Heredoc _) as t) -> ignore (next ()); simple (t :: acc)
          | _ -> List.rev acc
        in
        Simple (simple [])
  in
  parse_list []

let rec command io (argv : string list) ~(stdin : unit -> string Lwt.t) (out : out) : int Lwt.t =
  let fail ?(rc = 1) m = out.e m >|= fun () -> rc in
  let ctx () = { Cmd.cwd = io.cwd; env = io.env; out = out.o; err = out.e; stdin; piped = io.piped;
                 run = (fun argv ~stdin ~out:o -> command io argv ~stdin { o; e = out.e }) } in
  let path_lookup n =
    let path = try List.assoc "PATH" io.env with Not_found -> "/usr/bin:/bin" in
    List.find_map (fun d -> let p = (if d = "" then "." else d) ^ "/" ^ n in if Vfs.lookup ~cwd:io.cwd p <> None then Some p else None) (String.split_on_char ':' path)
  in
  match argv with
  | [] -> Lwt.return 0
  | name :: args -> (
      let name = if String.contains name '/' && Vfs.lookup ~cwd:io.cwd name <> None then Filename.basename name else if String.contains name '/' then name else name in
      let name = match Vfs.lookup ~cwd:io.cwd name with Some { kind = Builtin b; _ } when String.contains name '/' -> b | _ -> Filename.basename name in
      match name with
      | "true" | ":" -> Lwt.return 0
      | "false" -> Lwt.return 1
      | "builtin" -> command io args ~stdin out
      (* images that ship jj (/usr/bin/jj) have no git: point agents at jj *)
      | "git" when path_lookup "jj" <> None -> fail (jj_for_git args)
      (* the agent's side of its Pantheon node (lx/pinbox.ml) *)
      | "pantheon-inbox" -> Pinbox.run (ctx ()) args
      | "eval" -> run_script io (String.concat " " args) ~stdin out
      | "source" | "." -> (
          match args with
          | f :: rest -> (
              let f = if String.contains f '/' then f else match path_lookup f with Some p when Vfs.lookup ~cwd:io.cwd f = None -> p | _ -> f in
              read_path io f >>= function
              | Ok s ->
                  let saved = io.pos in
                  if rest <> [] then io.pos <- rest;
                  Lwt.finalize (fun () -> Lwt.catch (fun () -> run_script io s ~stdin out) (function Return rc -> Lwt.return rc | e -> Lwt.fail e)) (fun () -> if rest <> [] then io.pos <- saved; Lwt.return_unit)
              | Error e -> fail (name ^ ": " ^ f ^ ": " ^ e ^ "\n"))
          | [] -> fail ~rc:2 (name ^ ": filename argument required\n"))
      | "unset" ->
          let funcs = List.mem "-f" args in
          List.iter (fun k -> if funcs then io.funcs <- List.remove_assoc k io.funcs else (unset_var io k; if not (List.mem "-v" args) then io.funcs <- List.remove_assoc k io.funcs)) (List.filter (fun a -> a <> "" && a.[0] <> '-') args);
          Lwt.return 0
      | "export" | "local" | "readonly" | "declare" | "typeset" ->
          if name = "local" && io.locals = [] then fail "sh: local: can only be used in a function\n"
          else if args = [] || args = [ "-p" ] then out.o (unlines (List.map (fun (k, v) -> "declare -x " ^ k ^ "=\"" ^ v ^ "\"") (List.sort compare io.env))) >|= fun () -> 0
          else (assign_builtin io name args; Lwt.return 0)
      | "set" -> (
          let setopt on nm = match nm with "errexit" -> io.errexit <- on | "nounset" -> io.nounset <- on | "xtrace" -> io.xtrace <- on | "pipefail" -> io.pipefail <- on | _ -> () in
          let rec go = function
            | [] -> ()
            | "--" :: r -> io.pos <- r
            | ("-o" | "+o") :: [] -> ()
            | (("-o" | "+o") as f) :: nm :: r -> setopt (f.[0] = '-') nm; go r
            | a :: r when String.length a > 1 && (a.[0] = '-' || a.[0] = '+') ->
                let on = a.[0] = '-' in
                let r = ref r in
                String.iteri (fun i ch -> if i > 0 then match ch with 'e' -> io.errexit <- on | 'u' -> io.nounset <- on | 'x' -> io.xtrace <- on | 'o' -> (match !r with nm :: rest -> setopt on nm; r := rest | [] -> ()) | _ -> ()) a;
                go !r
            | r -> io.pos <- r
          in
          match args with
          | [] -> out.o (unlines (List.map (fun (k, v) -> k ^ "=" ^ shell_quote v) (List.sort compare io.env))) >|= fun () -> 0
          | _ -> go args; Lwt.return 0)
      | "shift" ->
          let k = match args with x :: _ -> Option.value ~default:1 (int_of_string_opt x) | [] -> 1 in
          if k > List.length io.pos then Lwt.return 1
          else (let rec drop k l = if k <= 0 then l else match l with _ :: r -> drop (k - 1) r | [] -> [] in io.pos <- drop k io.pos; Lwt.return 0)
      | "exit" -> Lwt.fail (Exit_shell (match args with x :: _ -> Option.value ~default:2 (int_of_string_opt x) land 255 | [] -> io.status))
      | "return" -> Lwt.fail (Return (match args with x :: _ -> Option.value ~default:2 (int_of_string_opt x) land 255 | [] -> io.status))
      | "break" -> Lwt.fail (Break (match args with x :: _ -> max 1 (Option.value ~default:1 (int_of_string_opt x)) | [] -> 1))
      | "continue" -> Lwt.fail (Continue (match args with x :: _ -> max 1 (Option.value ~default:1 (int_of_string_opt x)) | [] -> 1))
      | "read" ->
          let rec opts delim raw vars nchars = function
            | "-d" :: d :: r -> opts (if d = "" then '\000' else d.[0]) raw vars nchars r
            | ("-n" | "-N") :: k :: r -> opts delim raw vars (int_of_string_opt k) r
            | ("-p" | "-t" | "-u" | "-a" | "-i") :: _ :: r -> opts delim raw vars nchars r
            | a :: r when String.length a > 1 && a.[0] = '-' -> opts delim (raw || String.contains a 'r') vars nchars r
            | v :: r -> opts delim raw (v :: vars) nchars r
            | [] -> (delim, raw, List.rev vars, nchars)
          in
          let delim, raw, vars, nchars = opts '\n' false [] None args in
          let vars = if vars = [] then [ "REPLY" ] else vars in
          (* the record: up to the delimiter (or N characters) *)
          let take s =
            let stop = match String.index_opt s delim with Some i -> Some i | None -> None in
            match (nchars, stop) with
            | Some k, Some i when k <= i -> (String.sub s 0 (min k (String.length s)), drop (min k (String.length s)) s, true)
            | Some k, None -> let k = min k (String.length s) in (String.sub s 0 k, drop k s, k > 0)
            | _, Some i -> (String.sub s 0 i, drop (i + 1) s, true)
            | _, None -> (s, "", false)
          in
          (match List.assq_opt stdin !consumable with
          | Some st ->
              (match !st with Some s -> Lwt.return s | None -> stdin ()) >|= fun s ->
              let line, rest, found = take s in
              st := Some rest;
              (line, found)
          | None -> stdin () >|= fun s -> let line, _, found = take s in (line, found))
          >>= fun (line, found) ->
          let line = if raw then line else (let b = Buffer.create (String.length line) in let n = String.length line in let rec go i = if i < n then if line.[i] = '\\' && i + 1 < n then (Buffer.add_char b line.[i + 1]; go (i + 2)) else if line.[i] = '\\' then go (i + 1) else (Buffer.add_char b line.[i]; go (i + 1)) in go 0; Buffer.contents b) in
          let ifs = Option.value (List.assoc_opt "IFS" io.env) ~default:" \t\n" in
          let is_ifs c = String.contains ifs c and is_ws c = (c = ' ' || c = '\t' || c = '\n') && String.contains ifs c in
          let n = String.length line in
          let skip_ws i = let i = ref i in while !i < n && is_ws line.[!i] do incr i done; !i in
          let rtrim s = let k = ref (String.length s) in while !k > 0 && is_ws s.[!k - 1] do decr k done; String.sub s 0 !k in
          let rec assign i = function
            | [] -> ()
            | [ v ] -> set_var io v (if i >= n then "" else rtrim (drop i line))
            | v :: rest ->
                let j = ref i in
                while !j < n && not (is_ifs line.[!j]) do incr j done;
                set_var io v (String.sub line i (!j - i));
                let k = skip_ws !j in
                let k = if k < n && is_ifs line.[k] && not (is_ws line.[k]) then skip_ws (k + 1) else k in
                assign k rest
          in
          assign (skip_ws 0) vars;
          Lwt.return (if found then 0 else 1)
      | "[[" -> (
          let args = match List.rev args with "]]" :: r -> List.rev r | _ -> args in
          match test_eval io ~dbl:true (List.map (fun a -> (a, a)) args) with Ok b -> Lwt.return (if b then 0 else 1) | Error m -> fail ~rc:2 ("sh: [[: " ^ m ^ "\n"))
      | "((" -> Lwt.return (match args with [] -> 1 | l -> if (try arith_io io (String.concat " " l) with Arith_error _ -> 0) <> 0 then 0 else 1)
      | "let" -> (
          match args with
          | [] -> fail ~rc:2 "sh: let: expression expected\n"
          | l -> (match List.fold_left (fun _ a -> arith_io io a) 0 l with v -> Lwt.return (if v <> 0 then 0 else 1) | exception Arith_error m -> fail ("sh: let: " ^ m ^ "\n")))
      | "trap" -> (
          match args with
          | [] | [ "-p" ] | [ "-l" ] -> Lwt.return 0
          | action :: sigs ->
              if List.exists (fun s -> List.mem (String.uppercase_ascii s) [ "EXIT"; "0"; "SIGEXIT" ]) sigs then io.exit_trap <- (if action = "-" || action = "" then None else Some action);
              Lwt.return 0)
      | "compgen" ->
          (* the completion lists scripts read: Claude Code's snapshot runs
             compgen -e to save the exported variables *)
          let rec go acc prefix = function
            | ("-e" | "-v") :: r -> go (`Vars :: acc) prefix r
            | "-A" :: ("variable" | "export") :: r -> go (`Vars :: acc) prefix r
            | "-A" :: "function" :: r -> go (`Funcs :: acc) prefix r
            | "-A" :: ("builtin" | "command") :: r | ("-b" | "-c") :: r -> go (`Cmds :: acc) prefix r
            | "-k" :: r | "-A" :: "keyword" :: r -> go (`Keywords :: acc) prefix r
            | "-A" :: _ :: r -> go acc prefix r
            | "--" :: w :: _ -> (acc, w)
            | a :: r when a <> "" && a.[0] = '-' -> go acc prefix r
            | w :: _ -> (acc, w)
            | [] -> (acc, prefix)
          in
          let kinds, prefix = go [] "" args in
          let names = function
            | `Vars -> List.map fst io.env
            | `Funcs -> List.map fst io.funcs
            | `Cmds -> shell_builtins @ builtins @ List.map fst io.funcs
            | `Keywords -> [ "if"; "then"; "else"; "elif"; "fi"; "case"; "esac"; "for"; "select"; "while"; "until"; "do"; "done"; "in"; "function"; "time"; "{"; "}"; "!"; "[["; "]]" ]
          in
          let all = List.sort_uniq compare (List.filter (starts_with prefix) (List.concat_map names kinds)) in
          if all = [] then Lwt.return 1 else out.o (unlines all) >|= fun () -> 0
      | "shopt" | "unalias" | "alias" | "hash" | "ulimit" | "umask" | "wait" | "disown" | "setopt" | "unsetopt" | "compdef" | "jobs" | "bind" | "complete" | "enable" ->
          (* shell state this interpreter does not keep *)
          Lwt.return 0
      | "sh" | "bash" | "dash" | "zsh" -> (
          (* options as bash reads them: -c anywhere among them (bash -c -l
             CMD, bash -lc CMD), -o/+o take a value, -- ends them; then the
             command string and $0 $1..., or a script file and its
             arguments, or stdin *)
          let c = ref false and flags = ref [] and noexec = ref false in
          let rec opts = function
            | (("-o" | "+o") as f) :: nm :: r -> flags := (nm, f.[0] = '-') :: !flags; opts r
            | ("-O" | "+O") :: _ :: r -> opts r
            | "--" :: r -> r
            | a :: r when String.length a > 2 && String.sub a 0 2 = "--" -> opts r (* --login, --noprofile, --norc *)
            | a :: r when String.length a > 1 && (a.[0] = '-' || a.[0] = '+') && a.[1] <> '-' ->
                String.iteri
                  (fun i ch ->
                    if i > 0 then
                      match ch with
                      | 'c' when a.[0] = '-' -> c := true
                      | 'e' -> flags := ("errexit", a.[0] = '-') :: !flags
                      | 'u' -> flags := ("nounset", a.[0] = '-') :: !flags
                      | 'x' -> flags := ("xtrace", a.[0] = '-') :: !flags
                      | 'n' when a.[0] = '-' -> noexec := true
                      | _ -> ())
                  a;
                opts r
            | r -> r
          in
          let rest = opts args in
          let run_body src ~arg0 ~args ~stdin out =
            (* -n: read the commands without running them (a syntax check; this
               parser accepts what it cannot parse, so it always passes) *)
            if !noexec then Lwt.return 0 else
            subshell io (fun () ->
                io.arg0 <- arg0;
                io.pos <- args;
                (* a new shell process: the caller's functions are not
                   inherited (Claude Code's snapshot defines grep as one) *)
                io.funcs <- [];
                io.locals <- [];
                io.cond <- 0;
                io.exit_trap <- None;
                io.errexit <- false; io.nounset <- false; io.xtrace <- false; io.pipefail <- false;
                List.iter (fun (nm, on) -> match nm with "errexit" -> io.errexit <- on | "nounset" -> io.nounset <- on | "xtrace" -> io.xtrace <- on | "pipefail" -> io.pipefail <- on | _ -> ()) (List.rev !flags);
                script_exit (fun () -> run_script io src ~stdin out) >>= fun rc ->
                match io.exit_trap with
                | Some t ->
                    io.exit_trap <- None;
                    io.status <- rc;
                    script_exit (fun () -> run_script io t ~stdin:Cmd.no_input out) >|= fun _ -> rc
                | None -> Lwt.return rc)
          in
          match (!c, rest) with
          | true, cmd :: more when String.length cmd >= String.length grok_wrapper && String.sub cmd 0 (String.length grok_wrapper) = grok_wrapper ->
              ignore more;
              (* Grok Build's tool wrapper: real bash that reads the user's
                 command from fd 5 and its shell snapshot from fd 3, defines
                 find/grep shims, then evals the command with 2>&1.  Do just
                 the essential part: read fd 5 up to NUL, run it, merge
                 stderr into stdout. *)
              let b = Buffer.create 256 in
              let rec slurp () =
                read_fd io 5 65536 >>= fun s ->
                match String.index_opt s '\000' with
                | Some i -> Buffer.add_string b (String.sub s 0 i); Lwt.return_unit
                | None -> if s = "" then Lwt.return_unit else (Buffer.add_string b s; slurp ())
              in
              slurp () >>= fun () ->
              io.env <- ("GROK_AGENT", "1") :: List.remove_assoc "GROK_AGENT" io.env;
              run_script io (Buffer.contents b) ~stdin { o = out.o; e = out.o }
          | true, cmd :: more -> run_body cmd ~arg0:(match more with a :: _ -> a | [] -> name) ~args:(match more with _ :: r -> r | [] -> []) ~stdin out
          | true, [] -> fail ~rc:2 (name ^ ": -c: option requires an argument\n")
          | false, [] -> stdin () >>= fun s -> run_body s ~arg0:name ~args:[] ~stdin:Cmd.no_input out
          | false, script :: more -> (
              read_path io script >>= function
              | Ok s -> run_body s ~arg0:script ~args:more ~stdin out
              | Error e -> fail ~rc:127 (name ^ ": " ^ script ^ ": " ^ e ^ "\n")))
      | "echo" ->
          let rec flags n e = function
            | a :: r when String.length a > 1 && a.[0] = '-' && String.for_all (fun c -> c = 'n' || c = 'e' || c = 'E') (drop 1 a) ->
                flags (n || String.contains a 'n') (if String.contains a 'e' then true else if String.contains a 'E' then false else e) r
            | r -> (n, e, r)
          in
          let no_nl, esc, words = flags false false args in
          let s = String.concat " " words in
          let s, stop = if esc then echo_escapes s else (s, false) in
          out.o (s ^ if no_nl || stop then "" else "\n") >|= fun () -> 0
      | "printf" -> (
          let var, args = match args with "-v" :: v :: r -> (Some v, r) | r -> (None, r) in
          let args = match args with "--" :: r -> r | r -> r in
          match args with
          | [] -> fail ~rc:2 "printf: usage: printf [-v var] format [arguments]\n"
          | fmt :: rest ->
              let s, errors = printf_format fmt rest in
              (match var with Some v -> set_var io v s; Lwt.return_unit | None -> out.o s) >>= fun () ->
              Lwt_list.iter_s (fun e -> out.e ("printf: " ^ e ^ "\n")) errors >|= fun () -> if errors = [] then 0 else 1)
      | "pwd" -> out.o (io.cwd ^ "\n") >|= fun () -> 0
      | "cd" -> (
          let args = List.filter (fun a -> a <> "-L" && a <> "-P" && a <> "-e" && a <> "-@") args in
          let args = match args with "--" :: r -> r | r -> r in
          let back = args = [ "-" ] in
          let target = match args with [] -> (try List.assoc "HOME" io.env with Not_found -> "/") | "-" :: _ -> (try List.assoc "OLDPWD" io.env with Not_found -> io.cwd) | d :: _ -> d in
          match Vfs.resolve ~cwd:io.cwd target with
          | { kind = Dir _; _ }, p ->
              set_var io "OLDPWD" io.cwd;
              io.cwd <- p;
              set_var io "PWD" p;
              if back then out.o (p ^ "\n") >|= fun () -> 0 else Lwt.return 0
          | _ -> fail ("sh: cd: " ^ target ^ ": Not a directory\n")
          | exception Vfs.Err _ -> fail ("sh: cd: " ^ target ^ ": No such file or directory\n"))
      | "tee" ->
          stdin () >>= fun s ->
          let append = List.mem "-a" args || List.mem "--append" args in
          Lwt_list.iter_s (fun f -> write_path ~append io f s) (List.filter (fun a -> a <> "" && a.[0] <> '-') args) >>= fun () ->
          out.o s >|= fun () -> 0
      | "ls" ->
          let fl, paths = opt_flags args in
          let all = has fl 'a' and almost = has fl 'A' and long = has fl 'l' || has fl 'n' || has fl 'g' || has fl 'o' in
          let classify = has fl 'F' and slash = has fl 'p' and dir_itself = has fl 'd' and recursive = has fl 'R' in
          let human = has fl 'h' in
          let size_str n = if not human then string_of_int n else if n < 1024 then string_of_int n else if n < 1048576 then Printf.sprintf "%.1fK" (float_of_int n /. 1024.) else Printf.sprintf "%.1fM" (float_of_int n /. 1048576.) in
          let suffix (v : Vfs.node) = match v.kind with Dir _ when classify || slash -> "/" | Symlink _ when classify -> "@" | (File _ | Builtin _) when classify && v.mode land 0o111 <> 0 -> "*" | _ -> "" in
          let line (k, (v : Vfs.node)) =
            if long then
              let t = match v.kind with Dir _ -> 'd' | Symlink _ -> 'l' | Chr _ -> 'c' | _ -> '-' in
              Printf.sprintf "%c%s %d agent agent %5s %s %s%s%s\n" t (perm_bits v) v.nlink (size_str (Vfs.size v)) (Findx.ls_time v.mtime) k (suffix v) (match v.kind with Symlink s -> " -> " ^ s | _ -> "")
            else k ^ suffix v ^ "\n"
          in
          let order entries =
            let entries = if has fl 't' then List.stable_sort (fun (_, (a : Vfs.node)) (_, (b : Vfs.node)) -> compare b.mtime a.mtime) entries
              else if has fl 'S' then List.stable_sort (fun (_, a) (_, b) -> compare (Vfs.size b) (Vfs.size a)) entries else entries in
            if has fl 'r' then List.rev entries else entries
          in
          let listing display (n : Vfs.node) =
            let entries = List.filter (fun (k, _) -> all || almost || k.[0] <> '.') (Cmd.sorted_entries n) in
            let entries = if all then ("." , n) :: (".." , n) :: entries else entries in
            let entries = order entries in
            let total = if long then Printf.sprintf "total %d\n" (List.fold_left (fun a (_, v) -> a + ((Vfs.size v + 1023) / 1024)) 0 entries) else "" in
            (total ^ String.concat "" (List.map line entries), List.filter_map (fun (k, (v : Vfs.node)) -> match v.kind with Dir _ when k <> "." && k <> ".." -> Some (Cmd.join display k, v) | _ -> None) entries)
          in
          let paths = if paths = [] then [ "." ] else paths in
          let resolved = List.map (fun p -> (p, match Vfs.resolve ~cwd:io.cwd p with n, _ -> Some n | exception Vfs.Err _ -> None)) paths in
          let missing = List.filter (fun (_, n) -> n = None) resolved in
          let files = List.filter_map (fun (p, n) -> match n with Some ({ kind = Dir _; _ }) when not dir_itself -> None | Some n -> Some (p, n) | None -> None) resolved in
          let dirs = List.filter_map (fun (p, n) -> match n with Some ({ kind = Dir _; _ } as d) when not dir_itself -> Some (p, d) | _ -> None) resolved in
          Lwt_list.iter_s (fun (p, _) -> out.e ("ls: cannot access '" ^ p ^ "': No such file or directory\n")) missing >>= fun () ->
          out.o (String.concat "" (List.map line (order files))) >>= fun () ->
          let headers = List.length paths > 1 || recursive in
          let first = ref (files = []) in
          let rec show (display, n) =
            let text, subdirs = listing display n in
            let hdr = if headers then (if !first then "" else "\n") ^ display ^ ":\n" else "" in
            first := false;
            out.o (hdr ^ text) >>= fun () -> if recursive then Lwt_list.iter_s show subdirs else Lwt.return_unit
          in
          Lwt_list.iter_s show dirs >|= fun () -> if missing = [] then 0 else 2
      | "mkdir" ->
          let fl, paths = opt_flags (let rec strip = function "-m" :: _ :: r -> strip r | a :: r when starts_with "--mode=" a -> strip r | a :: r -> a :: strip r | [] -> [] in strip args) in
          if paths = [] then fail "mkdir: missing operand\n"
          else
          Lwt_list.fold_left_s
            (fun rc p ->
              if has fl 'p' then
                match Vfs.mkdir_p (abs io p) with
                | _ -> Lwt.return rc
                | exception Vfs.Err _ -> out.e ("mkdir: cannot create directory '" ^ p ^ "': Not a directory\n") >|= fun () -> 1
              else
                match Vfs.lookup ~cwd:io.cwd p with
                | Some _ -> out.e ("mkdir: cannot create directory '" ^ p ^ "': File exists\n") >|= fun () -> 1
                | None -> (
                    match Vfs.parent ~cwd:io.cwd p with
                    | dir, nm -> let d = Vfs.mk (Dir (Hashtbl.create 8)) 0o755 in d.mtime <- !Vfs.now (); Vfs.add dir nm d; Lwt.return rc
                    | exception Vfs.Err _ -> out.e ("mkdir: cannot create directory '" ^ p ^ "': No such file or directory\n") >|= fun () -> 1))
            0 paths
      | "rm" | "rmdir" ->
          let fl, paths = opt_flags args in
          if paths = [] && not (has fl 'f') then fail (name ^ ": missing operand\n")
          else
          Lwt_list.fold_left_s
            (fun rc p ->
              match Vfs.parent ~cwd:io.cwd p with
              | dir, nm when Hashtbl.mem (Vfs.entries dir) nm ->
                  let n = Hashtbl.find (Vfs.entries dir) nm in
                  (match n.kind with
                  | Dir h when name = "rm" && not (has fl 'r' || has fl 'R' || (has fl 'd' && Hashtbl.length h = 0)) -> out.e ("rm: cannot remove '" ^ p ^ "': Is a directory\n") >|= fun () -> 1
                  | Dir h when name = "rmdir" && Hashtbl.length h > 0 -> out.e ("rmdir: failed to remove '" ^ p ^ "': Directory not empty\n") >|= fun () -> 1
                  | Dir _ -> Hashtbl.remove (Vfs.entries dir) nm; Lwt.return rc
                  | _ when name = "rmdir" -> out.e ("rmdir: failed to remove '" ^ p ^ "': Not a directory\n") >|= fun () -> 1
                  | _ -> Hashtbl.remove (Vfs.entries dir) nm; Lwt.return rc)
              | _ -> if has fl 'f' then Lwt.return rc else out.e (name ^ ": cannot remove '" ^ p ^ "': No such file or directory\n") >|= fun () -> 1
              | exception Vfs.Err _ -> if has fl 'f' then Lwt.return rc else out.e (name ^ ": cannot remove '" ^ p ^ "': No such file or directory\n") >|= fun () -> 1)
            0 paths
      | "touch" ->
          let rec strip = function ("-d" | "-t" | "-r") :: _ :: r -> strip r | a :: r -> a :: strip r | [] -> [] in
          let fl, files = opt_flags (strip args) in
          Lwt_list.fold_left_s
            (fun rc p ->
              match Vfs.lookup ~cwd:io.cwd p with
              | Some n -> n.mtime <- !Vfs.now (); Lwt.return rc
              | None ->
                  if has fl 'c' then Lwt.return rc
                  else match Vfs.parent ~cwd:io.cwd p with
                    | _ -> write_path io p "" >|= fun () -> rc
                    | exception Vfs.Err _ -> out.e ("touch: cannot touch '" ^ p ^ "': No such file or directory\n") >|= fun () -> 1)
            0 files
      | "test" | "[" -> (
          let args = if name = "[" then (match List.rev args with "]" :: r -> Ok (List.rev r) | _ -> Error "[: missing `]'") else Ok args in
          match args with
          | Error m -> fail ~rc:2 ("sh: " ^ m ^ "\n")
          | Ok args -> (
              match test_eval io ~dbl:false (List.map (fun a -> (a, a)) args) with
              | Ok b -> Lwt.return (if b then 0 else 1)
              | Error m -> fail ~rc:2 ("sh: " ^ name ^ ": " ^ m ^ "\n")))
      | "cat" -> Textutil.cat (ctx ()) args
      | "head" -> Textutil.head_tail ~tail:false (ctx ()) args
      | "tail" -> Textutil.head_tail ~tail:true (ctx ()) args
      | "wc" -> Textutil.wc (ctx ()) args
      | "grep" -> Search.grep (ctx ()) args
      | "egrep" -> Search.grep (ctx ()) ("-E" :: args)
      | "fgrep" -> Search.grep (ctx ()) ("-F" :: args)
      | "rg" -> Search.rg (ctx ()) args
      (* Claude Code's shell snapshot runs grep and find as its embedded
         ugrep and bfs, (exec -a ugrep /usr/bin/claude -G --ignore-files
         ...): the same searches, with their extra options dropped *)
      | "ugrep" -> Search.grep (ctx ()) (List.filter (fun a -> a <> "--ignore-files" && a <> "--hidden" && not (starts_with "--encoding=" a)) args)
      | "bfs" ->
          let rec strip = function "-S" :: _ :: r -> strip r | "-regextype" :: "findutils-default" :: r -> strip r | r -> r in
          Findx.find (ctx ()) (strip args)
      | "sed" -> Sed.run (ctx ()) args
      | "find" -> Findx.find (ctx ()) args
      | "xargs" -> Findx.xargs (ctx ()) args
      | "sort" -> Textutil.sort (ctx ()) args
      | "uniq" -> Textutil.uniq (ctx ()) args
      | "cut" -> Textutil.cut (ctx ()) args
      | "tr" -> Textutil.tr (ctx ()) args
      | "seq" -> Textutil.seq (ctx ()) args
      | "tac" -> Textutil.tac (ctx ()) args
      | "rev" -> Textutil.rev (ctx ()) args
      | "paste" -> Textutil.paste (ctx ()) args
      | "comm" -> Textutil.comm (ctx ()) args
      | "diff" -> Textutil.diff (ctx ()) args
      | "cmp" -> Textutil.cmp (ctx ()) args
      | "mktemp" -> Textutil.mktemp (ctx ()) args
      | "md5sum" | "sha1sum" | "sha224sum" | "sha256sum" | "sha384sum" | "sha512sum" | "b2sum" -> Textutil.checksum (String.sub name 0 (String.length name - 3)) (ctx ()) args
      | "date" -> Textutil.date (ctx ()) args
      | "nl" -> (
          let files = List.filter (fun a -> a <> "" && a.[0] <> '-') args in
          (match files with [] -> stdin () >|= fun s -> Ok s | f :: _ -> read_path io f) >>= function
          | Ok s -> out.o (String.concat "" (List.mapi (fun i l -> Printf.sprintf "%6d\t%s\n" (i + 1) l) (lines s))) >|= fun () -> 0
          | Error e -> fail ("nl: " ^ e ^ "\n"))
      | "cp" | "mv" -> (
          let rec strip acc target = function
            | ("-t" | "--target-directory") :: d :: r -> strip acc (Some d) r
            | a :: r when starts_with "--target-directory=" a -> strip acc (Some (drop 19 a)) r
            | a :: r when starts_with "--" a -> strip acc target r
            | a :: r -> strip (a :: acc) target r
            | [] -> (List.rev acc, target)
          in
          let args, target = strip [] None args in
          let fl, rest = opt_flags args in
          let recursive = has fl 'r' || has fl 'R' || has fl 'a' in
          let no_clobber = has fl 'n' in
          let srcs, dst = match (target, List.rev rest) with Some t, _ -> (rest, Some t) | None, d :: s when s <> [] -> (List.rev s, Some d) | _ -> (rest, None) in
          match dst with
          | None -> fail (name ^ ": missing " ^ (if rest = [] then "file operand" else "destination file operand after '" ^ List.hd rest ^ "'") ^ "\n")
          | Some dst ->
              let dst_is_dir = (match Vfs.lookup ~cwd:io.cwd dst with Some { kind = Dir _; _ } -> true | _ -> false) && not (has fl 'T') in
              if List.length srcs > 1 && not dst_is_dir then fail (name ^ ": target '" ^ dst ^ "' is not a directory\n")
              else
                Lwt_list.fold_left_s
                  (fun rc src ->
                    let target = if dst_is_dir then Cmd.join dst (Filename.basename (if Cmd.ends_with "/" src && String.length src > 1 then String.sub src 0 (String.length src - 1) else src)) else dst in
                    match Vfs.resolve ~follow:(name = "cp") ~cwd:io.cwd src with
                    | exception Vfs.Err _ -> out.e (Printf.sprintf "%s: cannot stat '%s': No such file or directory\n" name src) >|= fun () -> 1
                    | node, src_abs ->
                        if no_clobber && Vfs.lookup ~cwd:io.cwd target <> None then Lwt.return rc
                        else (
                          match Vfs.parent ~cwd:io.cwd target with
                          | exception Vfs.Err _ -> out.e (Printf.sprintf "%s: cannot create '%s': No such file or directory\n" name target) >|= fun () -> 1
                          | tdir, tname -> (
                              let target_abs = abs io target in
                              match node.kind with
                              | Dir _ when name = "cp" && not recursive -> out.e (Printf.sprintf "cp: -r not specified; omitting directory '%s'\n" src) >|= fun () -> 1
                              | Dir _ when starts_with (src_abs ^ "/") (target_abs ^ "/") -> out.e (Printf.sprintf "%s: cannot %s a directory, '%s', into itself, '%s'\n" name (if name = "cp" then "copy" else "move") src target) >|= fun () -> 1
                              | _ ->
                                  (match (Hashtbl.find_opt (Vfs.entries tdir) tname, node.kind) with
                                  | Some { kind = Dir _; _ }, File _ -> Error "cannot overwrite directory"
                                  | _ -> Ok ())
                                  |> function
                                  | Error m -> out.e (Printf.sprintf "%s: %s '%s' with non-directory\n" name m target) >|= fun () -> 1
                                  | Ok () ->
                                      if name = "mv" then (
                                        (match Vfs.parent ~cwd:io.cwd src with d, nm -> Hashtbl.remove (Vfs.entries d) nm | exception Vfs.Err _ -> ());
                                        Vfs.add tdir tname node)
                                      else (
                                        let c = copy_node node in
                                        if not (has fl 'p' || has fl 'a') then c.mtime <- !Vfs.now ();
                                        Vfs.add tdir tname c);
                                      Lwt.return rc)))
                  0 srcs)
      | "type" ->
          let names = List.filter (fun a -> a <> "" && a.[0] <> '-') args in
          let tflag = List.mem "-t" args and pflag = List.mem "-p" args || List.mem "-P" args in
          Lwt_list.fold_left_s
            (fun rc n ->
              if List.mem_assoc n io.funcs && not pflag then out.o (if tflag then "function\n" else n ^ " is a function\n") >|= fun () -> rc
              else if List.mem n shell_builtins && not pflag then out.o (if tflag then "builtin\n" else n ^ " is a shell builtin\n") >|= fun () -> rc
              else match path_lookup n with
                | Some p -> out.o (if tflag then "file\n" else if pflag then p ^ "\n" else n ^ " is " ^ p ^ "\n") >|= fun () -> rc
                | None -> (if tflag || pflag then Lwt.return_unit else out.e ("sh: type: " ^ n ^ ": not found\n")) >|= fun () -> 1)
            0 names
      | "command" when (match args with a :: _ -> a <> "" && a.[0] <> '-' | [] -> false) -> command io args ~stdin out
      | "command" when (match args with "-p" :: _ :: _ -> true | _ -> false) -> command io (List.tl args) ~stdin out
      | "which" | "command" ->
          let names = List.filter (fun a -> a <> "" && a.[0] <> '-') args in
          let verbose = List.mem "-V" args in
          Lwt_list.fold_left_s
            (fun rc n ->
              if name = "command" && (List.mem_assoc n io.funcs || List.mem n shell_builtins) then out.o (if verbose then n ^ " is a shell builtin\n" else n ^ "\n") >|= fun () -> rc
              else match path_lookup n with
                | Some p -> out.o ((if verbose then n ^ " is " ^ p else p) ^ "\n") >|= fun () -> rc
                | None -> Lwt.return 1)
            0 names
      | "env" -> (
          let rec go ign unsets assigns = function
            | ("-i" | "-" | "--ignore-environment") :: r -> go true unsets assigns r
            | ("-u" | "--unset") :: v :: r -> go ign (v :: unsets) assigns r
            | "-0" :: r -> go ign unsets assigns r
            | "--" :: r -> (ign, unsets, List.rev assigns, r)
            | a :: r when is_assign a -> go ign unsets (a :: assigns) r
            | r -> (ign, unsets, List.rev assigns, r)
          in
          let ign, unsets, assigns, cmd = go false [] [] args in
          let saved = io.env in
          let env = if ign then [] else List.filter (fun (k, _) -> not (List.mem k unsets)) io.env in
          let env = List.fold_left (fun env a -> match assign_parts a with Some (k, _, v) -> (k, v) :: List.remove_assoc k env | None -> env) env assigns in
          match cmd with
          | [] -> out.o (String.concat "" (List.map (fun (k, v) -> k ^ "=" ^ v ^ if List.mem "-0" args then "\000" else "\n") (List.rev env))) >|= fun () -> 0
          | cmd -> io.env <- env; Lwt.finalize (fun () -> command io cmd ~stdin out) (fun () -> io.env <- saved; Lwt.return_unit))
      | "printenv" -> (
          match List.filter (fun a -> a <> "" && a.[0] <> '-') args with
          | [] -> out.o (unlines (List.rev_map (fun (k, v) -> k ^ "=" ^ v) io.env)) >|= fun () -> 0
          | names -> Lwt_list.fold_left_s (fun rc k -> match List.assoc_opt k io.env with Some v -> out.o (v ^ "\n") >|= fun () -> rc | None -> Lwt.return 1) 0 names)
      | "uname" ->
          let fl, _ = opt_flags args in
          let fl = if fl = [] then [ 's' ] else if has fl 'a' then [ 's'; 'n'; 'r'; 'v'; 'm'; 'o' ] else fl in
          let part = function 's' -> Some "Linux" | 'n' -> Some "mirage" | 'r' -> Some "6.8.0-mirage" | 'v' -> Some "#1 SMP" | 'm' | 'p' | 'i' -> Some "aarch64" | 'o' -> Some "GNU/Linux" | _ -> None in
          out.o (String.concat " " (List.filter_map part (List.filter (fun c -> List.mem c fl) [ 's'; 'n'; 'r'; 'v'; 'm'; 'p'; 'i'; 'o' ])) ^ "\n") >|= fun () -> 0
      | "whoami" -> out.o "agent\n" >|= fun () -> 0
      | "hostname" -> out.o "mirage\n" >|= fun () -> 0
      | "nproc" -> out.o "1\n" >|= fun () -> 0
      | "id" ->
          let fl, _ = opt_flags args in
          out.o ((if has fl 'u' then (if has fl 'n' then "agent" else "1000") else if has fl 'g' then (if has fl 'n' then "agent" else "1000") else if has fl 'G' then (if has fl 'n' then "agent" else "1000") else "uid=1000(agent) gid=1000(agent) groups=1000(agent)") ^ "\n") >|= fun () -> 0
      | "sleep" ->
          let s = List.fold_left (fun acc x -> let v = try float_of_string (let k = String.length x in if k > 1 && String.contains "smhd" x.[k - 1] then String.sub x 0 (k - 1) else x) with _ -> 0. in let mult = let k = String.length x in if k > 0 then (match x.[k - 1] with 'm' -> 60. | 'h' -> 3600. | 'd' -> 86400. | _ -> 1.) else 1. in acc +. (v *. mult)) 0. args in
          Mirage_sleep.ns (Int64.of_float (s *. 1e9)) >|= fun () -> 0
      | "timeout" -> (
          let rec strip = function ("-s" | "--signal" | "-k" | "--kill-after") :: _ :: r -> strip r | a :: r when starts_with "-" a && String.length a > 1 && not (String.for_all (function '0' .. '9' | '.' -> true | _ -> false) (drop 1 a)) -> strip r | r -> r in
          match strip args with
          | _duration :: (_ :: _ as cmd) -> command io cmd ~stdin out
          | _ -> fail ~rc:125 "timeout: missing operand\n")
      | "time" -> (
          let t0 = !Vfs.now () in
          let cmd = match args with "-p" :: r -> r | r -> r in
          (if cmd = [] then Lwt.return 0 else command io cmd ~stdin out) >>= fun rc ->
          let dt = !Vfs.now () -. t0 in
          out.e (Printf.sprintf "\nreal\t%dm%.3fs\nuser\t0m0.000s\nsys\t0m0.000s\n" (int_of_float (dt /. 60.)) (Float.rem dt 60.)) >|= fun () -> rc)
      | "expr" -> (
          match expr_eval args with
          | Ok v -> out.o (v ^ "\n") >|= fun () -> if v = "" || v = "0" then 1 else 0
          | Error m -> fail ~rc:2 ("expr: " ^ m ^ "\n"))
      | "basename" -> (
          let strip_slash s = let k = ref (String.length s) in while !k > 1 && s.[!k - 1] = '/' do decr k done; String.sub s 0 !k in
          let base s = let s = strip_slash s in if s = "/" then "/" else match String.rindex_opt s '/' with Some i -> drop (i + 1) s | None -> s in
          let cut_suffix sfx b = if sfx <> "" && b <> sfx && Cmd.ends_with sfx b then String.sub b 0 (String.length b - String.length sfx) else b in
          let rec opts multi sfx zero = function
            | "-a" :: r | "--multiple" :: r -> opts true sfx zero r
            | "-s" :: s :: r -> opts true s zero r
            | a :: r when starts_with "--suffix=" a -> opts true (drop 9 a) zero r
            | "-z" :: r -> opts multi sfx true r
            | "--" :: r -> (multi, sfx, zero, r)
            | r -> (multi, sfx, zero, r)
          in
          match opts false "" false args with
          | _, _, _, [] -> fail "basename: missing operand\n"
          | false, _, zero, [ n ] -> out.o (base n ^ if zero then "\000" else "\n") >|= fun () -> 0
          | false, _, zero, [ n; sfx ] -> out.o (cut_suffix sfx (base n) ^ if zero then "\000" else "\n") >|= fun () -> 0
          | false, _, _, _ :: _ :: extra :: _ -> fail ("basename: extra operand '" ^ extra ^ "'\n")
          | true, sfx, zero, names -> out.o (String.concat "" (List.map (fun n -> cut_suffix sfx (base n) ^ if zero then "\000" else "\n") names)) >|= fun () -> 0)
      | "dirname" -> (
          let dir s =
            let strip s = let k = ref (String.length s) in while !k > 1 && s.[!k - 1] = '/' do decr k done; String.sub s 0 !k in
            let s = strip s in
            match String.rindex_opt s '/' with None -> "." | Some 0 -> "/" | Some i -> strip (String.sub s 0 i)
          in
          match List.filter (fun a -> a <> "-z" && a <> "--zero" && a <> "--") args with
          | [] -> fail "dirname: missing operand\n"
          | names -> out.o (String.concat "" (List.map (fun n -> dir n ^ "\n") names)) >|= fun () -> 0)
      | "realpath" | "readlink" ->
          let fl, files = opt_flags (List.filter (fun a -> not (starts_with "--relative-to=" a || starts_with "--relative-base=" a)) args) in
          let rel = List.find_map (fun a -> if starts_with "--relative-to=" a then Some (drop 14 a) else None) args in
          let mode =
            if has fl 'm' then `Missing_any
            else if has fl 'e' then `Exist
            else if has fl 'f' || name = "realpath" then `Last
            else `Link
          in
          let quiet = has fl 'q' in
          Lwt_list.fold_left_s
            (fun rc f ->
              let res =
                match mode with
                | `Link -> (match Vfs.lookup ~follow:false ~cwd:io.cwd f with Some { kind = Symlink t; _ } -> Some t | _ -> None)
                | `Exist -> canonical io ~missing:0 f
                | `Last -> if has fl 's' then Some (Vfs.normalize ~cwd:io.cwd f) else canonical io ~missing:1 f
                | `Missing_any -> canonical io ~missing:max_int f
              in
              match res with
              | Some p -> let p = match rel with Some base -> relative_to ~base:(Option.value (canonical io ~missing:max_int base) ~default:base) p | None -> p in out.o (p ^ "\n") >|= fun () -> rc
              | None -> (if mode = `Link || quiet then Lwt.return_unit else out.e (name ^ ": " ^ f ^ ": No such file or directory\n")) >|= fun () -> 1)
            0 files
      | "chmod" -> (
          let fl, rest = opt_flags (List.filter (fun a -> a <> "-R" && a <> "--recursive" && a <> "-v" && a <> "-f" && a <> "-c") args) in
          ignore fl;
          let mode, files = match args |> List.filter (fun a -> a <> "-R" && a <> "--recursive" && a <> "-v" && a <> "-f" && a <> "-c") with m :: fs -> (m, fs) | [] -> ("", []) in
          ignore rest;
          let recursive = List.mem "-R" args || List.mem "--recursive" args in
          if mode = "" || files = [] then fail "chmod: missing operand\n"
          else
            Lwt_list.fold_left_s
              (fun rc f ->
                match Vfs.resolve ~cwd:io.cwd f with
                | n, _ ->
                    let rec apply (n : Vfs.node) = ignore (apply_mode mode n); if recursive then match n.kind with Dir h -> Hashtbl.iter (fun _ c -> apply c) h | _ -> () in
                    if apply_mode mode (Vfs.mk (File { data = Vfs.Mem { b = Bytes.empty; size = 0 } }) 0) then (apply n; Lwt.return rc)
                    else out.e ("chmod: invalid mode: '" ^ mode ^ "'\n") >|= fun () -> 1
                | exception Vfs.Err _ -> out.e ("chmod: cannot access '" ^ f ^ "': No such file or directory\n") >|= fun () -> 1)
              0 files)
      | "apply_patch" | "applypatch" -> (
          match args with
          | p :: _ -> apply_patch io p out
          | [] -> stdin () >>= fun s -> apply_patch io s out)
      | "stat" ->
          let fmt = let rec g = function ("-c" | "--format" | "--printf") :: f :: _ -> Some f | a :: r when starts_with "--format=" a -> Some (drop 9 a) | a :: r when starts_with "--printf=" a -> Some (drop 9 a) | _ :: r -> g r | [] -> None in g args in
          let rec files = function ("-c" | "--format" | "--printf") :: _ :: r -> files r | a :: r when a <> "" && a.[0] = '-' -> files r | a :: r -> a :: files r | [] -> [] in
          let follow = List.mem "-L" args in
          Lwt_list.fold_left_s
            (fun rc f ->
              match Vfs.resolve ~follow ~cwd:io.cwd f with
              | n, _ ->
                  let ty = match n.kind with Dir _ -> "directory" | Symlink _ -> "symbolic link" | Chr _ -> "character special file" | _ -> if Vfs.size n = 0 then "regular empty file" else "regular file" in
                  let t = Textutil.strftime "%Y-%m-%d %H:%M:%S.000000000 +0000" n.mtime in
                  let line =
                    match fmt with
                    | Some fmt_s ->
                        let b = Buffer.create 32 and k = String.length fmt_s in
                        let rec go i =
                          if i < k then
                            if fmt_s.[i] = '%' && i + 1 < k then begin
                              (match fmt_s.[i + 1] with
                              | 's' -> Buffer.add_string b (string_of_int (Vfs.size n)) | 'n' -> Buffer.add_string b f | 'N' -> Buffer.add_string b ("'" ^ f ^ "'")
                              | 'F' -> Buffer.add_string b ty | 'a' -> Buffer.add_string b (Printf.sprintf "%o" (n.mode land 0o7777))
                              | 'A' -> Buffer.add_string b ((match n.kind with Dir _ -> "d" | Symlink _ -> "l" | _ -> "-") ^ perm_bits n)
                              | 'Y' | 'X' | 'Z' | 'W' -> Buffer.add_string b (Printf.sprintf "%.0f" n.mtime)
                              | 'y' | 'x' | 'z' | 'w' -> Buffer.add_string b t
                              | 'U' | 'G' -> Buffer.add_string b "agent" | 'u' | 'g' -> Buffer.add_string b "1000"
                              | 'h' -> Buffer.add_string b (string_of_int n.nlink) | 'i' -> Buffer.add_string b (string_of_int n.ino)
                              | 'b' -> Buffer.add_string b (string_of_int ((Vfs.size n + 511) / 512)) | 'B' -> Buffer.add_string b "512"
                              | 'o' -> Buffer.add_string b "4096" | 'd' | 'D' -> Buffer.add_string b "0" | 't' | 'T' -> Buffer.add_string b "0"
                              | '%' -> Buffer.add_char b '%' | c -> Buffer.add_char b '%'; Buffer.add_char b c);
                              go (i + 2)
                            end
                            else if fmt_s.[i] = '\\' && i + 1 < k then (Buffer.add_char b (match fmt_s.[i + 1] with 'n' -> '\n' | 't' -> '\t' | c -> c); go (i + 2))
                            else (Buffer.add_char b fmt_s.[i]; go (i + 1))
                        in
                        go 0;
                        Buffer.contents b ^ if List.exists (fun a -> starts_with "--printf" a) args then "" else "\n"
                    | None ->
                        Printf.sprintf "  File: %s\n  Size: %d\tBlocks: %d\tIO Block: 4096   %s\nDevice: 0,0\tInode: %d\tLinks: %d\nAccess: (%04o/%s%s)  Uid: ( 1000/   agent)   Gid: ( 1000/   agent)\nAccess: %s\nModify: %s\nChange: %s\n Birth: -\n"
                          f (Vfs.size n) ((Vfs.size n + 511) / 512) ty n.ino n.nlink (n.mode land 0o7777) (match n.kind with Dir _ -> "d" | Symlink _ -> "l" | _ -> "-") (perm_bits n) t t t
                  in
                  out.o line >|= fun () -> rc
              | exception Vfs.Err _ -> out.e ("stat: cannot statx '" ^ f ^ "': No such file or directory\n") >|= fun () -> 1)
            0 (files args)
      | "ln" -> (
          let fl, rest = opt_flags args in
          match rest with
          | [ target; link ] | [ target; link; _ ] when List.length rest = 2 ->
              let link = match Vfs.lookup ~cwd:io.cwd link with Some { kind = Dir _; _ } when not (has fl 'n' || has fl 'T') -> Cmd.join link (Filename.basename target) | _ -> link in
              (match Vfs.parent ~cwd:io.cwd link with
              | dir, nm ->
                  if Hashtbl.mem (Vfs.entries dir) nm && not (has fl 'f') then fail ("ln: failed to create " ^ (if has fl 's' then "symbolic " else "hard ") ^ "link '" ^ link ^ "': File exists\n")
                  else if has fl 's' then (Vfs.add dir nm (Vfs.mk (Symlink target) 0o777); Lwt.return 0)
                  else (match Vfs.resolve ~cwd:io.cwd target with n, _ -> n.nlink <- n.nlink + 1; Vfs.add dir nm n; Lwt.return 0 | exception Vfs.Err _ -> fail ("ln: failed to access '" ^ target ^ "': No such file or directory\n"))
              | exception Vfs.Err _ -> fail ("ln: failed to create link '" ^ link ^ "': No such file or directory\n"))
          | [ target ] -> command io ("ln" :: args @ [ "." ]) ~stdin out
          | _ -> fail "ln: missing file operand\n")
      | "file" ->
          Lwt_list.iter_s
            (fun f ->
              match Vfs.resolve ~cwd:io.cwd f with
              | { kind = Dir _; _ }, _ -> out.o (f ^ ": directory\n")
              | { kind = Builtin _; _ }, _ -> out.o (f ^ ": ELF 64-bit LSB executable, ARM aarch64 (kykeon builtin)\n")
              | { kind = Chr _; _ }, _ -> out.o (f ^ ": character special\n")
              | n, _ ->
                  Vfs.read_string n >>= fun s ->
                  let kind =
                    if String.length s >= 4 && String.sub s 0 4 = "\127ELF" then "ELF 64-bit LSB executable, ARM aarch64"
                    else if s = "" then "empty"
                    else if starts_with "#!" s then (let l = List.hd (String.split_on_char '\n' s) in let interp = Filename.basename (List.hd (List.rev (String.split_on_char ' ' (String.trim (drop 2 l))))) in interp ^ " script, ASCII text executable")
                    else if String.exists (fun c -> Char.code c < 9 || (Char.code c > 13 && Char.code c < 32)) (String.sub s 0 (min 512 (String.length s))) then "data"
                    else "ASCII text"
                  in
                  out.o (f ^ ": " ^ kind ^ "\n")
              | exception Vfs.Err _ -> out.o (f ^ ": cannot open `" ^ f ^ "' (No such file or directory)\n"))
            (List.filter (fun a -> a <> "" && a.[0] <> '-') args)
          >|= fun () -> 0
      | "yes" ->
          (* a pipe here holds a command's whole output, so stop at 1000 lines *)
          let w = match args with [] -> "y" | l -> String.concat " " l in
          out.o (String.concat "" (List.init 1000 (fun _ -> w ^ "\n"))) >|= fun () -> 0
      | _ -> external_ io argv ~stdin out)

and external_ io argv ~stdin out =
  (* The hook may read all of stdin before it runs the command (the
     workspace hook sends it to the host with the request).  Unless stdin is
     a pipe, file or here-document, it is the agent's own: a terminal, or the
     pipe a coding agent's tool keeps open, whose end never comes.  Then the
     command gets only input that arrives promptly, as with a real program
     that does not read stdin at all (python3 -m json.tool FILE). *)
  let stdin =
    if io.piped then stdin
    else fun () ->
      let p = stdin () in
      match Lwt.state p with
      | Lwt.Return _ | Lwt.Fail _ -> p
      | Lwt.Sleep -> Lwt.pick [ p; (Mirage_sleep.ns 200_000_000L >|= fun () -> "") ]
  in
  let spawned =
    match io.spawn with
    | Some spawn -> spawn ~cwd:io.cwd ~env:io.env argv ~stdin:(if io.piped then Some stdin else None) ~out:out.o ~err:out.e
    | None -> Lwt.return_none
  in
  spawned >>= function
  | Some rc -> Lwt.return rc
  | None -> (
      io.action ~cwd:io.cwd argv ~stdin >>= function
      | Some (rc, o, e) -> out.o o >>= fun () -> out.e e >|= fun () -> rc
      | None ->
          out.e ("sh: " ^ List.hd argv ^ ": command not found\n") >|= fun () -> 127)

(* ---------- the interpreter ---------- *)

and run_script io (src : string) ~stdin out : int Lwt.t =
  let script = parse_tokens (lex src) in
  (* ---- running ---- *)
  let in_cond f = io.cond <- io.cond + 1; Lwt.finalize f (fun () -> io.cond <- io.cond - 1; Lwt.return_unit) in
  let rec run_list l ~stdin out =
    Lwt_list.fold_left_s (fun _ a -> run_andor a ~stdin out) io.status l
  and run_andor (first, rest) ~stdin out =
    (* set -e applies to the last pipeline of an && || list, unless negated *)
    let total = List.length rest in
    let negated = function [ Not _ ] -> true | _ -> false in
    (if total > 0 then in_cond (fun () -> run_pipeline first ~stdin out) else run_pipeline first ~stdin out) >>= fun rc ->
    io.status <- rc;
    let rec go rc idx last = function
      | [] -> Lwt.return (rc, last)
      | (op, p) :: r ->
          if (op = "&&" && rc = 0) || (op = "||" && rc <> 0) then
            (if idx = total then run_pipeline p ~stdin out else in_cond (fun () -> run_pipeline p ~stdin out)) >>= fun rc ->
            io.status <- rc;
            go rc (idx + 1) (Some (idx, p)) r
          else go rc (idx + 1) last r
    in
    go rc 1 (if total = 0 then Some (0, first) else None) rest >>= fun (rc, last) ->
    match last with
    | Some (idx, p) when rc <> 0 && io.errexit && io.cond = 0 && idx = total && not (negated p) -> Lwt.fail (Exit_shell rc)
    | _ -> Lwt.return rc
  and run_pipeline cmds ~stdin out =
    match cmds with
    | [] -> Lwt.return 0
    | [ c ] -> run_cmd c ~stdin out
    | _ ->
        (* each stage runs in a subshell; a stage's whole output is the next one's input *)
        let stage c input out =
          subshell io (fun () ->
              let stdin = match input with Some s -> io.piped <- true; (fun () -> Lwt.return s) | None -> stdin in
              run_cmd c ~stdin out)
        in
        let rec go input statuses = function
          | [] -> Lwt.return (List.rev statuses)
          | [ c ] -> stage c input out >|= fun rc -> List.rev (rc :: statuses)
          | c :: rest ->
              let b = Buffer.create 256 in
              stage c input { out with o = (fun s -> Buffer.add_string b s; Lwt.return_unit) } >>= fun rc ->
              go (Some (Buffer.contents b)) (rc :: statuses) rest
        in
        go None [] cmds >|= fun statuses ->
        let last = List.nth statuses (List.length statuses - 1) in
        if io.pipefail then List.fold_left (fun acc rc -> if rc <> 0 then rc else acc) 0 statuses else last
  and run_cmd c ~stdin out =
    Lwt.pause () >>= fun () ->
    Lwt.catch
      (fun () ->
        match c with
        | Simple items -> exec_simple items ~stdin out
        | Not c -> in_cond (fun () -> run_cmd c ~stdin out) >|= fun rc -> if rc = 0 then 1 else 0
        | Group (body, rd) -> with_redirs rd ~stdin out (fun ~stdin out -> run_list body ~stdin out)
        | Subshell (body, rd) -> with_redirs rd ~stdin out (fun ~stdin out -> subshell io (fun () -> run_list body ~stdin out))
        | If (arms, els, rd) ->
            with_redirs rd ~stdin out (fun ~stdin out ->
                let rec go = function
                  | (cond, body) :: r -> in_cond (fun () -> run_list cond ~stdin out) >>= fun rc -> if rc = 0 then run_list body ~stdin out else go r
                  | [] -> if els = [] then Lwt.return 0 else run_list els ~stdin out
                in
                go arms)
        | While (until, cond, body, rd) ->
            with_redirs rd ~stdin out (fun ~stdin out ->
                (* one input for the whole loop, consumed by read *)
                let st = ref None in
                let rec src () = match !st with Some s -> Lwt.return s | None -> stdin () >|= fun s -> st := Some s; ignore src; s in
                consumable := (src, st) :: !consumable;
                let stdin = src in
                Lwt.finalize (fun () ->
                let rec loop last k =
                  if k > 100_000 then Lwt.return last
                  else
                    in_cond (fun () -> run_list cond ~stdin out) >>= fun rc ->
                    if (rc = 0) <> until then
                      Lwt.catch (fun () -> run_list body ~stdin out >|= fun r -> `Next r) (function Break n -> Lwt.return (`Break n) | Continue n -> Lwt.return (`Cont n) | e -> Lwt.fail e) >>= function
                      | `Next r -> Lwt.pause () >>= fun () -> loop r (k + 1)
                      | `Break n -> if n > 1 then Lwt.fail (Break (n - 1)) else Lwt.return 0
                      | `Cont n -> if n > 1 then Lwt.fail (Continue (n - 1)) else loop 0 (k + 1)
                    else Lwt.return last
                in
                loop 0 0) (fun () -> consumable := List.filter (fun (f, _) -> f != src) !consumable; Lwt.return_unit))
        | For (var, words, body, rd) ->
            with_redirs rd ~stdin out (fun ~stdin out ->
                (match words with Some ws -> expand_all ws | None -> Lwt.return io.pos) >>= fun values ->
                let rec loop last = function
                  | [] -> Lwt.return last
                  | v :: rest -> (
                      set_var io var v;
                      Lwt.catch (fun () -> run_list body ~stdin out >|= fun r -> `Next r) (function Break n -> Lwt.return (`Break n) | Continue n -> Lwt.return (`Cont n) | e -> Lwt.fail e) >>= function
                      | `Next r -> loop r rest
                      | `Break n -> if n > 1 then Lwt.fail (Break (n - 1)) else Lwt.return 0
                      | `Cont n -> if n > 1 then Lwt.fail (Continue (n - 1)) else loop 0 rest)
                in
                loop 0 values)
        | Case (subject, arms, rd) ->
            with_redirs rd ~stdin out (fun ~stdin out ->
                expand ~glob:false ~split:false (match subject with `W w -> w | _ -> "") >>= fun s ->
                let s = String.concat " " s in
                let rec go = function
                  | (pats, body) :: r ->
                      Lwt_list.map_s (function `W w -> expand ~pattern:true w | _ -> Lwt.return []) pats >|= List.concat >>= fun ps ->
                      if List.exists (fun p -> Glob.matches p s) ps then run_list body ~stdin out else go r
                  | [] -> Lwt.return 0
                in
                go arms)
        | Func (name, body) ->
            io.funcs <- (name, body) :: List.remove_assoc name io.funcs;
            Lwt.return 0)
      (function
        | Unbound v -> out.e ("sh: " ^ v ^ ": unbound variable\n") >>= fun () -> Lwt.fail (Exit_shell 1)
        | Cmd_failed rc -> Lwt.return rc
        | Vfs.Err e ->
            (* a filesystem error a command did not report itself: the command fails, the shell goes on *)
            let name = match c with Simple (`W w :: _) -> display w ^ ": " | _ -> "" in
            out.e ("sh: " ^ name ^ Cmd.strerror e ^ "\n") >|= fun () -> 1
        | e -> Lwt.fail e)
  (* expansion of one word: its text with the markers above kept *)
  and expand_marked ?(split = true) w =
    let n = String.length w in
    let b = Buffer.create n in
    let had_unquoted = ref false and literal = ref false and quoted_at = ref false in
    let ifs = match List.assoc_opt "IFS" io.env with Some s -> s | None -> " \t\n" in
    let special c = c = '*' || c = '?' || c = '[' || c = '\\' in
    let add_value ~quoted v =
      String.iter
        (fun c ->
          if quoted then (if special c then Buffer.add_char b '\004'; Buffer.add_char b c)
          else if split && String.contains ifs c then Buffer.add_char b '\005'
          else if c = '\\' then (Buffer.add_char b '\004'; Buffer.add_char b c)
          else (if special c then Buffer.add_char b '\003'; Buffer.add_char b c))
        v
    in
    let rec go i =
      if i >= n then Lwt.return_unit
      else if w.[i] = '\001' && i + 1 < n then (
        let k = w.[i + 1] in
        let j = match String.index_from_opt w (i + 2) '\002' with Some j -> j | None -> n in
        let payload = String.sub w (i + 2) (max 0 (j - i - 2)) in
        let quoted = Char.lowercase_ascii k = k in
        if not quoted then had_unquoted := true else literal := true;
        (match Char.lowercase_ascii k with
        | 'v' ->
            if (payload = "@" || payload = "@}") && quoted && n = j + 1 && i = 0 then quoted_at := true;
            var_value payload
        | 'c' ->
            let cb = Buffer.create 256 in
            subshell io (fun () -> run_script io payload ~stdin:Cmd.no_input { o = (fun s -> Buffer.add_string cb s; Lwt.return_unit); e = out.e }) >|= fun rc ->
            io.subst_status <- rc;
            io.status <- rc;
            let s = Buffer.contents cb in
            let rec trim k = if k > 0 && s.[k - 1] = '\n' then trim (k - 1) else k in
            String.sub s 0 (trim (String.length s))
        | 't' ->
            let var k d = match List.assoc_opt k io.env with Some v -> v | None -> d in
            Lwt.return
              (match payload with
              | "" -> var "HOME" "/home/agent"
              | "+" -> io.cwd
              | "-" -> var "OLDPWD" "~-"
              | "agent" -> "/home/agent"
              | "root" -> "/root"
              | u -> "~" ^ u)
        | 'a' -> (
            expand ~glob:false ~split:false (encode payload) >>= fun parts ->
            match arith_io io (String.concat " " parts) with
            | v -> Lwt.return (string_of_int v)
            | exception Arith_error m -> out.e ("sh: " ^ String.trim payload ^ ": " ^ m ^ "\n") >>= fun () -> Lwt.fail (Cmd_failed 1))
        | _ -> Lwt.return "")
        >>= fun v ->
        add_value ~quoted v;
        go (j + 1))
      else if w.[i] = '\003' && i + 1 < n then (Buffer.add_char b '\003'; Buffer.add_char b w.[i + 1]; literal := true; go (i + 2))
      else (literal := true; if special w.[i] then Buffer.add_char b '\004'; Buffer.add_char b w.[i]; go (i + 1))
    in
    go 0 >|= fun () -> (Buffer.contents b, !had_unquoted, !literal, !quoted_at)
  and expand ?(glob = true) ?(split = true) ?(pattern = false) w =
    expand_marked ~split:(split && not pattern) w >|= fun (s, had_unquoted, literal, quoted_at) ->
    if quoted_at then io.pos
    else if pattern then [ to_pattern s ]
    else
      let fields =
        if had_unquoted && split then
          let ifs = match List.assoc_opt "IFS" io.env with Some s -> s | None -> " \t\n" in
          let ws_ifs = String.exists (fun c -> c = ' ' || c = '\t' || c = '\n') ifs in
          let parts = String.split_on_char '\005' s in
          let parts = if ws_ifs then List.filter (( <> ) "") parts else (match List.rev parts with "" :: r -> List.rev r | _ -> parts) in
          if parts = [] && literal then [ "" ] else parts
        else [ s ]
      in
      List.concat_map
        (fun f ->
          if glob && String.contains f '\003' then
            match glob_paths io.cwd (to_pattern f) with [] -> [ display f ] | l -> l
          else [ display f ])
        fields
  and expand_all ?glob ws = Lwt_list.map_s (function `W w -> expand ?glob w | _ -> Lwt.return []) ws >|= List.concat
  (* operands of ${...} operators: expanded words and patterns *)
  and word s = expand ~glob:false ~split:false (encode s) >|= String.concat " "
  and pattern s = expand ~pattern:true (encode s) >|= String.concat ""
  and var_value spec =
    let l = String.length spec in
    let unbound name = if io.nounset && not (List.mem name [ "@"; "*"; "#"; "?"; "-"; "$"; "!"; "0" ]) then raise (Unbound name) in
    if l > 1 && spec.[0] = '#' && spec <> "#" && not (l > 1 && (spec.[1] = '#' || spec.[1] = '%')) then
      (* ${#NAME} *)
      let name = drop 1 spec in
      let name = if Cmd.ends_with "[@]" name || Cmd.ends_with "[*]" name then String.sub name 0 (String.length name - 3) else name in
      match io_get io name with
      | Some v -> Lwt.return (string_of_int (String.length v))
      | None -> if name = "@" || name = "*" then Lwt.return (string_of_int (List.length io.pos)) else (unbound name; Lwt.return "0")
    else if l > 1 && spec.[0] = '!' then
      (* ${!NAME}: indirection *)
      match io_get io (drop 1 spec) with Some target -> Lwt.return (Option.value (io_get io target) ~default:"") | None -> Lwt.return ""
    else
      let name_end =
        if l = 0 then 0
        else match spec.[0] with
          | '0' .. '9' -> let k = ref 0 in while !k < l && spec.[!k] >= '0' && spec.[!k] <= '9' do incr k done; !k
          | '@' | '*' | '#' | '?' | '$' | '!' | '-' -> 1
          | _ -> let k = ref 0 in while !k < l && (match spec.[!k] with 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' -> true | _ -> false) do incr k done; !k
      in
      let name, e =
        let base = String.sub spec 0 name_end in
        if name_end < l && spec.[name_end] = '[' then (match String.index_from_opt spec name_end ']' with Some k -> (base ^ String.sub spec name_end (k - name_end + 1), k + 1) | None -> (base, name_end)) else (base, name_end)
      in
      let op = String.sub spec e (l - e) in
      let v =
        match io_get io name with
        | Some v -> Some v
        | None -> (
            (* NAME[0], NAME[@] and NAME[*] are NAME itself *)
            match String.index_opt name '[' with
            | Some k -> let idx = String.sub name (k + 1) (String.length name - k - 2) in if idx = "0" || idx = "@" || idx = "*" then io_get io (String.sub name 0 k) else None
            | None -> None)
      in
      let has p = starts_with p op in
      let after k = drop k op in
      let str = Option.value v ~default:"" in
      let set_null = match v with Some s -> s <> "" | None -> false in
      if op = "" then (if v = None then unbound name; Lwt.return str)
      else if has ":-" then (if set_null then Lwt.return str else word (after 2))
      else if has ":=" then (if set_null then Lwt.return str else word (after 2) >|= fun w -> set_var io name w; w)
      else if has ":+" then (if set_null then word (after 2) else Lwt.return "")
      else if has ":?" then (if set_null then Lwt.return str else word (after 2) >>= fun m -> out.e ("sh: " ^ name ^ ": " ^ (if m = "" then "parameter null or not set" else m) ^ "\n") >>= fun () -> Lwt.fail (Exit_shell 1))
      else if has ":" then begin
        (* ${v:offset} ${v:offset:length} *)
        let spec = after 1 in
        let off_s, len_s = match String.index_opt spec ':' with Some k -> (String.sub spec 0 k, Some (drop (k + 1) spec)) | None -> (spec, None) in
        let eval s = try arith_io io s with Arith_error _ -> 0 in
        let items_mode = name = "@" || name = "*" in
        if items_mode then
          let items = io.pos in
          let off = eval off_s in
          let off = if off > 0 then off - 1 else max 0 (List.length items + off) in
          let rest = List.filteri (fun i _ -> i >= off) items in
          let rest = match len_s with Some ls -> let k = eval ls in List.filteri (fun i _ -> i < k) rest | None -> rest in
          Lwt.return (String.concat " " rest)
        else
          let len = String.length str in
          let off = eval off_s in
          let off = if off < 0 then max 0 (len + off) else min off len in
          let cnt = match len_s with Some ls -> let k = eval ls in if k < 0 then max 0 (len + k - off) else min k (len - off) | None -> len - off in
          Lwt.return (String.sub str off (max 0 cnt))
      end
      else if has "-" then (match v with Some s -> Lwt.return s | None -> word (after 1))
      else if has "=" then (match v with Some s -> Lwt.return s | None -> word (after 1) >|= fun w -> set_var io name w; w)
      else if has "+" then (match v with Some _ -> word (after 1) | None -> Lwt.return "")
      else if has "?" then (match v with Some s -> Lwt.return s | None -> word (after 1) >>= fun m -> out.e ("sh: " ^ name ^ ": " ^ (if m = "" then "parameter not set" else m) ^ "\n") >>= fun () -> Lwt.fail (Exit_shell 1))
      else if has "##" then pattern (after 2) >|= fun p -> Glob.strip_prefix ~longest:true p str
      else if has "#" then pattern (after 1) >|= fun p -> Glob.strip_prefix ~longest:false p str
      else if has "%%" then pattern (after 2) >|= fun p -> Glob.strip_suffix ~longest:true p str
      else if has "%" then pattern (after 1) >|= fun p -> Glob.strip_suffix ~longest:false p str
      else if has "/" then begin
        (* ${v/pat/rep} ${v//pat/rep} ${v/#pat/rep} ${v/%pat/rep} *)
        let mode, body = if has "//" then (`All, after 2) else if has "/#" then (`Start, after 2) else if has "/%" then (`End, after 2) else (`First, after 1) in
        let rec split_at k = if k >= String.length body then (body, None) else if body.[k] = '\\' then split_at (k + 2) else if body.[k] = '/' then (String.sub body 0 k, Some (drop (k + 1) body)) else split_at (k + 1) in
        let pat_s, rep_s = split_at 0 in
        pattern pat_s >>= fun p ->
        (match rep_s with Some r -> word r | None -> Lwt.return "") >|= fun rep ->
        let n = String.length str in
        (* the longest match at position i, if any *)
        let match_at i = let rec go k = if k < i then None else if Glob.matches p (String.sub str i (k - i)) then Some k else go (k - 1) in go n in
        if p = "" then str
        else
          match mode with
          | `Start -> (match match_at 0 with Some k -> rep ^ drop k str | None -> str)
          | `End -> let rec go i = if i > n then str else if Glob.matches p (drop i str) then String.sub str 0 i ^ rep else go (i + 1) in go 0
          | `First | `All ->
              let b = Buffer.create n in
              let rec go i replaced =
                if i >= n then ()
                else if replaced && mode = `First then Buffer.add_string b (drop i str)
                else
                  match match_at i with
                  | Some k when k > i -> Buffer.add_string b rep; go k true
                  | _ -> Buffer.add_char b str.[i]; go (i + 1) replaced
              in
              go 0 false;
              Buffer.contents b
      end
      else if has "^^" then Lwt.return (String.uppercase_ascii str)
      else if has "^" then Lwt.return (String.capitalize_ascii str)
      else if has ",," then Lwt.return (String.lowercase_ascii str)
      else if has "," then Lwt.return (String.uncapitalize_ascii str)
      else if has "@Q" then Lwt.return (shell_quote str)
      else if String.contains name '[' then Lwt.return str
      else Lwt.return str
  and with_redirs ?(persist = false) ?line_delim items ~stdin out k =
    (* redirections of a command (simple or compound) *)
    let saved_channels = io.channels and saved_piped = io.piped and aliases = ref [] in
    let infile = ref None and here = ref None and infd = ref None in
    (* where fds 1 and 2 point, updated left to right like a shell's
       descriptor table: in `2>&1 >/dev/null`, 2 takes 1's terminal and
       then 1 goes to /dev/null *)
    let fd1 = ref `Out and fd2 = ref `Err in
    let files = ref [] in (* (name, append) in order, each with one buffer *)
    let file w append =
      expand ~glob:false ~split:false w >|= fun l ->
      match String.concat " " l with
      | "/dev/null" -> `Null
      | "/dev/stdout" -> !fd1
      | "/dev/stderr" -> !fd2
      | f ->
          if not (List.mem_assoc f !files) then files := !files @ [ (f, (append, Buffer.create 256)) ];
          `File f
    in
    let set fd v = if fd = 1 then fd1 := v else if fd = 2 then fd2 := v in
    let rec go = function
      | `W _ :: r -> go r
      | `Redir (">" | "1>" | ">>" | "1>>" | "2>" | "2>>" as op) :: `W f :: r ->
          file f (Filename.check_suffix op ">>") >>= fun v -> set (if op.[0] = '2' then 2 else 1) v; go r
      | `Redir ("&>" | "&>>" as op) :: `W f :: r -> file f (op = "&>>") >>= fun v -> fd1 := v; fd2 := v; go r
      | `Redir ("<" | "0<") :: `W f :: r -> infile := Some (`File f); go r
      | `Redir "<<<" :: `W s :: r -> infile := Some (`Str s); go r
      | `Redir ("<&" | "0<&") :: `W fd :: r -> (match int_of_string_opt fd with Some fd -> infd := Some fd | None -> ()); go r
      | `Redir op :: `W source :: r when Filename.check_suffix op ">&" || Filename.check_suffix op "<&" ->
          let prefix = String.sub op 0 (String.length op - 2) in
          let fd = Option.value ~default:(if op.[String.length op - 2] = '<' then 0 else 1) (int_of_string_opt prefix) in
          let current = function
            | "1" -> Some !fd1
            | "2" -> Some !fd2
            | "-" -> Some `Null
            | src -> (
                match int_of_string_opt src with
                | Some m -> (match List.assoc_opt m !aliases with Some (`Val v) -> Some v | _ -> Some (`Fd m))
                | None -> None)
          in
          (match (fd, current source) with
          | (1 | 2), Some v -> set fd v
          | (1 | 2), None -> ()
          | _, Some (`Fd _) | _, None -> aliases := (fd, `Src source) :: !aliases
          | _, Some v -> aliases := (fd, `Val v) :: !aliases);
          go r
      | `Heredoc slot :: `W "\001H\002" :: r -> here := Some (slot, true); go r
      | `Heredoc slot :: r -> here := Some (slot, false); go r
      | _ :: r -> go r
      | [] -> Lwt.return_unit
    in
    go items >>= fun () ->
    let writer = function
      | `Out -> out.o
      | `Err -> out.e
      | `Null -> fun _ -> Lwt.return_unit
      | `Fd m -> write_fd io m
      | `File f -> let _, b = List.assoc f !files in fun s -> Buffer.add_string b s; Lwt.return_unit
    in
    (* other descriptors (3>&1, 9<&0): shell channel aliases *)
    List.iter (fun (fd, a) ->
      match a with
      | `Val v -> set_channel io fd { (channel io fd) with output = writer v }
      | `Src "-" -> set_channel io fd closed_channel
      | `Src source -> Option.iter (fun src -> set_channel io fd (channel io src)) (int_of_string_opt source)) (List.rev !aliases);
    let cmd_out = { o = writer !fd1; e = writer !fd2 } in
    (* `exec 0<file` changes subsequent commands' input; aliases such as
       `exec 9>&0` retain the original pipe/socket after stdin is replaced. *)
    (if persist then match !infile with
      | Some (`File f) -> expand ~glob:false ~split:false f >|= fun words ->
          let data = lazy (read_path io (String.concat " " words) >|= function Ok s -> s | Error _ -> "") in
          let offset = ref 0 in
          set_channel io 0 { input = (fun n -> Lazy.force data >|= fun s ->
            let count = min n (max 0 (String.length s - !offset)) in
            let chunk = String.sub s !offset count in offset := !offset + count; chunk);
            output = closed_channel.output }
      | _ -> Lwt.return_unit else Lwt.return_unit) >>= fun () ->
    if !here <> None || !infile <> None then io.piped <- true;
    let stdin =
      match (!here, !infile, !infd) with
      | Some (slot, true), _, _ -> fun () -> expand ~glob:false ~split:false (encode_heredoc !slot) >|= String.concat ""
      | Some (slot, false), _, _ -> fun () -> Lwt.return !slot
      | None, Some (`File f), _ -> fun () -> expand ~glob:false ~split:false f >>= fun l -> (read_path io (String.concat " " l) >|= function Ok s -> s | Error _ -> "")
      | None, Some (`Str s), _ -> fun () -> expand ~glob:false ~split:false s >|= fun l -> String.concat " " l ^ "\n"
      | None, None, Some fd ->
          fun () ->
            let b = Buffer.create 256 in
            (* read must stop at its delimiter, not wait for the peer to
               close a full-duplex status socket (Prime's shell gate). *)
            let rec slurp () = read_fd io fd (if line_delim = None then 65536 else 1) >>= fun s ->
              if s = "" then Lwt.return (Buffer.contents b) else
              (Buffer.add_string b s;
               if Option.fold ~none:false ~some:(fun c -> String.contains s c) line_delim then Lwt.return (Buffer.contents b) else slurp ()) in
            slurp ()
      | None, None, None -> stdin
    in
    (* a missing input file fails the command *)
    (match !infile with
     | Some (`File f) -> expand ~glob:false ~split:false f >>= fun l -> let p = String.concat " " l in (match Vfs.lookup ~cwd:io.cwd p with None -> out.e ("sh: " ^ p ^ ": No such file or directory\n") >|= fun () -> false | Some _ -> Lwt.return true)
     | _ -> Lwt.return true)
    >>= fun input_ok ->
    let flush_all () = Lwt_list.iter_s (fun (f, (append, b)) -> write_path ~append io f (Buffer.contents b)) !files in
    (* an output file exists (empty) before the command runs, like a real shell *)
    let precreate () =
      Lwt_list.iter_s (fun (f, (append, _)) ->
        if append then Lwt.return_unit
        else match Vfs.lookup ~cwd:io.cwd f with None -> (try write_path io f "" with Vfs.Err _ -> Lwt.return_unit) | Some _ -> Lwt.return_unit) !files
    in
    let missing_dir = List.find_map (fun (f, _) -> match Vfs.parent ~cwd:io.cwd f with _ -> None | exception Vfs.Err _ -> Some f) !files in
    match missing_dir with
    | Some f -> io.channels <- saved_channels; out.e ("sh: " ^ f ^ ": No such file or directory\n") >|= fun () -> 1
    | None ->
        if not input_ok then (io.channels <- saved_channels; io.piped <- saved_piped; Lwt.return 1)
        else
        precreate () >>= fun () ->
        Lwt.finalize (fun () -> k ~stdin cmd_out >>= fun rc -> flush_all () >|= fun () -> rc)
          (fun () -> if not persist then io.channels <- saved_channels; io.piped <- saved_piped; Lwt.return_unit)
  (* a here-document body with an unquoted delimiter: $ ` and \ are special *)
  and encode_heredoc body =
    let n = String.length body in
    let b = Buffer.create n in
    let mark k p = Buffer.add_char b '\001'; Buffer.add_char b k; Buffer.add_string b p; Buffer.add_char b '\002' in
    let add s = Buffer.add_string b s in
    let rec go i =
      if i < n then
        if body.[i] = '\\' && i + 1 < n && (match body.[i + 1] with '$' | '`' | '\\' -> true | '\n' -> true | _ -> false) then ((if body.[i + 1] <> '\n' then Buffer.add_char b body.[i + 1]); go (i + 2))
        else if body.[i] = '$' then go (scan_dollar body i ~quoted:true ~mark ~add)
        else if body.[i] = '`' then (let j = match String.index_from_opt body (i + 1) '`' with Some j -> j | None -> n in mark 'c' (String.sub body (i + 1) (max 0 (j - i - 1))); go (j + 1))
        else (Buffer.add_char b body.[i]; go (i + 1))
    in
    go 0;
    Buffer.contents b
  and exec_simple items ~stdin out =
    let words = List.filter_map (function `W w -> Some w | _ -> None) (let rec strip = function `Redir _ :: `W _ :: r -> strip r | `Heredoc _ :: `W "\001H\002" :: r -> strip r | x :: r -> x :: strip r | [] -> [] in strip items) in
    (* VAR=value prefixes *)
    let rec split_assigns acc = function
      | w :: r when is_assign w -> split_assigns (w :: acc) r
      | r -> (List.rev acc, r)
    in
    let assigns, cmd = split_assigns [] words in
    io.subst_status <- 0;
    let trace argv = if io.xtrace then out.e ("+ " ^ String.concat " " (List.map shell_quote argv) ^ "\n") else Lwt.return_unit in
    match cmd with
    | w :: rest when display w = "[[" ->
        (* [[ ... ]]: no splitting or globbing; == and != take patterns *)
        let rest = match List.rev rest with "]]" :: r -> List.rev r | _ -> rest in
        Lwt_list.map_s (fun w -> expand_marked ~split:false w >|= fun (s, _, _, _) -> (display s, to_pattern s)) rest >>= fun args ->
        with_redirs items ~stdin out (fun ~stdin out ->
            trace ("[[" :: List.map fst args @ [ "]]" ]) >>= fun () ->
            match test_eval io ~dbl:true args with
            | Ok b -> Lwt.return (if b then 0 else 1)
            | Error m -> out.e ("sh: [[: " ^ m ^ "\n") >|= fun () -> 2)
    | _ ->
    (* the command's words expand before its assignments take effect *)
    Lwt_list.map_s (fun w -> expand w) cmd >|= List.concat >>= fun argv ->
    Lwt_list.map_s
      (fun w ->
        match assign_parts w with
        | Some (k, append, value) ->
            (* x=(a b c): the words, joined *)
            let value = if String.length value > 0 && false then value else value in
            expand ~glob:false ~split:false value >|= fun v -> (k, append, String.concat " " v)
        | None -> Lwt.return ("_", false, ""))
      assigns
    >>= fun assignments ->
    let assign (k, append, v) = set_var io k (if append then Option.value (io_get io k) ~default:"" ^ v else v) in
    let line_delim = match argv with
      | "read" :: args ->
          let rec delimiter = function "-d" :: d :: _ -> if d = "" then '\000' else d.[0] | _ :: rest -> delimiter rest | [] -> '\n' in
          Some (delimiter args)
      | _ -> None in
    if argv = [] then begin
      List.iter assign assignments;
      trace (List.map (fun (k, a, v) -> k ^ (if a then "+=" else "=") ^ v) assignments) >>= fun () ->
      with_redirs items ~stdin out (fun ~stdin out -> Lwt.return io.subst_status)
    end
    else begin
      (* NAME=value cmd: the assignment lasts for this command only *)
      let saved = List.map (fun (k, _, _) -> (k, List.assoc_opt k io.env)) assignments in
      List.iter assign assignments;
      trace argv >>= fun () ->
      let restore () = List.iter (fun (k, old) -> match old with Some v -> set_var io k v | None -> unset_var io k) saved; Lwt.return_unit in
      Lwt.finalize
        (fun () ->
          with_redirs ~persist:(argv = [ "exec" ]) ?line_delim items ~stdin out (fun ~stdin out ->
              match argv with
              | [] -> Lwt.return io.status
              | ("export" | "readonly") :: r when saved <> [] -> assign_builtin io (List.hd argv) r; Lwt.return 0
              | "exec" :: [] -> Lwt.return 0
              | "exec" :: r ->
                  (* the command replaces the shell: nothing after it runs.
                     -a NAME runs PROG as NAME: the dummy shell's own command
                     when it has one by that name (ugrep, bfs, rg) *)
                  let rec opts argv0 = function
                    | "-a" :: n :: r -> opts (Some n) r
                    | ("-c" | "-l" | "-cl" | "-lc") :: r -> opts argv0 r
                    | "--" :: r -> (argv0, r)
                    | r -> (argv0, r)
                  in
                  let argv =
                    match opts None r with
                    | Some n, _ :: args when List.mem n builtins || List.mem n [ "ugrep"; "bfs" ] -> n :: args
                    | _, argv -> argv
                  in
                  if argv = [] then Lwt.return 0
                  else command io argv ~stdin out >>= fun rc -> Lwt.fail (Exit_shell rc)
              | name :: args when List.mem_assoc name io.funcs ->
                  let saved_pos = io.pos in
                  io.pos <- args;
                  io.locals <- [] :: io.locals;
                  Lwt.finalize
                    (fun () -> Lwt.catch (fun () -> run_cmd (List.assoc name io.funcs) ~stdin out) (function Return rc -> Lwt.return rc | e -> Lwt.fail e))
                    (fun () ->
                      io.pos <- saved_pos;
                      (match io.locals with
                      | frame :: rest -> List.iter (fun (k, old) -> match old with Some v -> set_var io k v | None -> unset_var io k) frame; io.locals <- rest
                      | [] -> ());
                      Lwt.return_unit)
              | argv -> command io argv ~stdin out))
        restore
    end
  in
  run_list script ~stdin out

let run io argv =
  (* like bash, PWD names the working directory from the start *)
  io.env <- ("PWD", io.cwd) :: List.remove_assoc "PWD" io.env;
  let stdin () =
    let b = Buffer.create 256 in
    let rec go () = read_fd io 0 65536 >>= fun s -> if s = "" then Lwt.return (Buffer.contents b) else (Buffer.add_string b s; go ()) in
    go ()
  in
  Lwt.catch
    (fun () -> script_exit (fun () -> command io argv ~stdin { o = write_fd io 1; e = write_fd io 2 }))
    (fun e -> write_fd io 2 ("sh: internal error: " ^ Printexc.to_string e ^ "\n") >|= fun () -> 2)
