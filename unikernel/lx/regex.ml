(* Regular expressions for the dummy shell's grep, sed, rg, [[ =~ ]], find
   -regex: a parser for three syntaxes, compiled with ocaml-re (a lazy DFA,
   so no exponential backtracking).

   Bre   POSIX basic (grep, sed) with the GNU extensions: \( \) \{m,n\} \|
         \+ \? \w \W \s \S \b \B \< \> \` \'
   Ere   POSIX extended (grep -E, sed -E, [[ =~ ]]) with the same escapes
   Rust  the ripgrep syntax (also grep -P): ERE plus \d \D \A \z, lazy
         quantifiers ( *?  +?  ??  {m,n}? ), non-capturing and named groups,
         inline flags such as (?i), \xHH \x{H..}, and \d \w \s in classes

   Not supported: backreferences (\1 in a pattern) and lookaround; compile
   says so instead of matching the wrong thing.  POSIX syntaxes use
   leftmost-longest matching, Rust leftmost-first, like the real tools. *)

type syntax = Bre | Ere | Rust

type t = { re : Re.re; groups : int }

exception Bad of string

let word_char = function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' -> true | _ -> false

let posix_class name =
  match name with
  | "alpha" -> Re.alpha | "digit" -> Re.digit | "alnum" -> Re.alnum | "upper" -> Re.upper
  | "lower" -> Re.lower | "space" -> Re.space | "blank" -> Re.blank | "punct" -> Re.punct
  | "print" -> Re.print | "graph" -> Re.graph | "cntrl" -> Re.cntrl | "xdigit" -> Re.xdigit
  | "word" -> Re.wordc
  | _ -> raise (Bad ("unknown character class [:" ^ name ^ ":]"))

let hexval c = match c with '0' .. '9' -> Char.code c - 48 | 'a' .. 'f' -> Char.code c - 87 | 'A' .. 'F' -> Char.code c - 55 | _ -> -1

let parse syntax pat =
  let n = String.length pat in
  let pos = ref 0 in
  let groups = ref 0 in
  let peek k = if !pos + k < n then Some pat.[!pos + k] else None in
  let eof () = !pos >= n in
  let adv k = pos := !pos + k in
  let rust = syntax = Rust and bre = syntax = Bre in
  let any = if rust then Re.notnl else Re.any in
  (* an escape that stands for a set (\w \d ...), usable inside brackets in Rust *)
  let class_escape c =
    match c with
    | 'w' -> Some Re.wordc
    | 'W' -> Some (Re.compl [ Re.wordc ])
    | 's' -> Some Re.space
    | 'S' -> Some (Re.compl [ Re.space ])
    | 'd' when rust -> Some Re.digit
    | 'D' when rust -> Some (Re.compl [ Re.digit ])
    | _ -> None
  in
  let simple_escape c =
    match c with
    | 'n' -> Some '\n' | 't' -> Some '\t' | 'r' when rust -> Some '\r'
    | 'f' when rust -> Some '\012' | 'v' when rust -> Some '\011' | 'a' when rust -> Some '\007'
    | _ -> None
  in
  let hex_escape () =
    (* at the char after \x *)
    if peek 0 = Some '{' then (
      match String.index_from_opt pat !pos '}' with
      | Some e ->
          let v = int_of_string_opt ("0x" ^ String.sub pat (!pos + 1) (e - !pos - 1)) in
          pos := e + 1;
          (match v with Some v when v < 256 -> Char.chr v | _ -> raise (Bad "\\x{...} beyond one byte is not supported"))
      | None -> raise (Bad "unclosed \\x{"))
    else
      let h1 = match peek 0 with Some c -> hexval c | None -> -1 in
      let h2 = match peek 1 with Some c -> hexval c | None -> -1 in
      if h1 < 0 then 'x'
      else if h2 < 0 then (adv 1; Char.chr h1)
      else (adv 2; Char.chr ((h1 * 16) + h2))
  in
  let bracket () =
    (* at the char after '[' *)
    let neg = if peek 0 = Some '^' then (adv 1; true) else false in
    let items = ref [] in
    let add x = items := x :: !items in
    let first = ref true in
    let single () =
      (* one bracket element as a char, or a set *)
      match peek 0 with
      | None -> raise (Bad "unterminated [")
      | Some '[' when peek 1 = Some ':' -> (
          match String.index_from_opt pat (!pos + 2) ':' with
          | Some e when e + 1 < n && pat.[e + 1] = ']' ->
              let name = String.sub pat (!pos + 2) (e - !pos - 2) in
              pos := e + 2;
              `Set (posix_class name)
          | _ -> adv 1; `Char '[')
      | Some '[' when peek 1 = Some '=' || peek 1 = Some '.' -> (
          let d = Option.get (peek 1) in
          match String.index_from_opt pat (!pos + 2) d with
          | Some e when e + 1 < n && pat.[e + 1] = ']' && e = !pos + 3 -> let c = pat.[!pos + 2] in pos := e + 2; `Char c
          | _ -> adv 1; `Char '[')
      | Some '\\' when rust -> (
          adv 1;
          match peek 0 with
          | None -> raise (Bad "trailing \\ in [")
          | Some c -> (
              adv 1;
              match class_escape c with
              | Some s -> `Set s
              | None -> (match simple_escape c with Some ch -> `Char ch | None -> if c = 'x' then `Char (hex_escape ()) else `Char c)))
      | Some c -> adv 1; `Char c
    in
    let rec loop () =
      match peek 0 with
      | None -> raise (Bad "unterminated [")
      | Some ']' when not !first -> adv 1
      | _ ->
          first := false;
          (match single () with
          | `Set s -> add s
          | `Char c ->
              if peek 0 = Some '-' && peek 1 <> Some ']' && peek 1 <> None then (
                adv 1;
                match single () with
                | `Char d -> if d < c then raise (Bad "invalid range end") else add (Re.rg c d)
                | `Set s -> add (Re.char c); add (Re.char '-'); add s)
              else add (Re.char c));
          loop ()
    in
    loop ();
    let items = List.rev !items in
    if neg then Re.compl items else Re.alt items
  in
  (* interval {m}, {m,}, {m,n}, {,n} at pos (after the opening brace) *)
  let interval close =
    let start = !pos in
    let num () = let s = !pos in while (match peek 0 with Some '0' .. '9' -> true | _ -> false) do adv 1 done; if !pos > s then Some (int_of_string (String.sub pat s (!pos - s))) else None in
    let m = num () in
    let mx = if peek 0 = Some ',' then (adv 1; `Upto (num ())) else `Exact in
    let closed = if close = "}" then (if peek 0 = Some '}' then (adv 1; true) else false) else if peek 0 = Some '\\' && peek 1 = Some '}' then (adv 2; true) else false in
    if not closed then (pos := start; None)
    else
      let m = Option.value m ~default:0 in
      match mx with
      | `Exact -> Some (m, Some m)
      | `Upto (Some x) -> if x < m then raise (Bad "invalid interval") else Some (m, Some x)
      | `Upto None -> Some (m, None)
  in
  let rec alternation () =
    let first = sequence () in
    let rec more acc =
      if (not bre) && peek 0 = Some '|' then (adv 1; more (sequence () :: acc))
      else if bre && peek 0 = Some '\\' && peek 1 = Some '|' then (adv 2; more (sequence () :: acc))
      else List.rev acc
    in
    match more [ first ] with [ x ] -> x | l -> Re.alt l
  and sequence () =
    let items = ref [] in
    let at_start = ref true in
    let rec loop () =
      let stop =
        eof ()
        || ((not bre) && (peek 0 = Some '|' || peek 0 = Some ')'))
        || (bre && peek 0 = Some '\\' && (peek 1 = Some '|' || peek 1 = Some ')'))
      in
      if not stop then begin
        let a = atom !at_start in
        at_start := false;
        (match a with
        | `Anchor r -> items := r :: !items
        | `Atom r -> items := quantify r :: !items);
        loop ()
      end
    in
    loop ();
    Re.seq (List.rev !items)
  and quantify r =
    let lazy_ () = if rust && peek 0 = Some '?' then (adv 1; true) else false in
    let apply q = let q = if lazy_ () then Re.non_greedy q else Re.greedy q in quantify q in
    match peek 0 with
    | Some '*' -> adv 1; apply (Re.rep r)
    | Some '+' when not bre -> adv 1; apply (Re.rep1 r)
    | Some '?' when not bre -> adv 1; apply (Re.opt r)
    | Some '\\' when bre && peek 1 = Some '+' -> adv 2; apply (Re.rep1 r)
    | Some '\\' when bre && peek 1 = Some '?' -> adv 2; apply (Re.opt r)
    | Some '{' when not bre -> (
        adv 1;
        match interval "}" with
        | Some (m, x) -> apply (Re.repn r m x)
        | None -> pos := !pos - 1; r (* a literal { follows *))
    | Some '\\' when bre && peek 1 = Some '{' -> (
        adv 2;
        match interval "\\}" with Some (m, x) -> apply (Re.repn r m x) | None -> raise (Bad "invalid \\{ interval"))
    | _ -> r
  and group_body () =
    incr groups;
    let r = alternation () in
    r
  and atom at_start =
    match peek 0 with
    | None -> raise (Bad "unexpected end")
    | Some '^' when (not bre) || at_start -> adv 1; `Anchor Re.bos
    | Some '$' ->
        let at_end = !pos + 1 = n || (bre && peek 1 = Some '\\' && (peek 2 = Some ')' || peek 2 = Some '|')) in
        adv 1;
        if (not bre) || at_end then `Anchor Re.eos else `Atom (Re.char '$')
    | Some '*' when at_start -> adv 1; `Atom (Re.char '*')
    | Some '.' -> adv 1; `Atom any
    | Some '[' -> adv 1; `Atom (bracket ())
    | Some '(' when not bre ->
        adv 1;
        if rust && peek 0 = Some '?' then begin
          adv 1;
          (* (?:...) (?i) (?i:...) (?P<name>...) (?<name>...) *)
          let flags = Buffer.create 4 in
          while (match peek 0 with Some ('a' .. 'z' | '-') -> true | _ -> false) do Buffer.add_char flags (Option.get (peek 0)); adv 1 done;
          let fl = Buffer.contents flags in
          let icase = String.contains fl 'i' && not (String.contains fl '-') in
          match peek 0 with
          | Some ')' when fl <> "" ->
              adv 1;
              (* flags for the rest of the enclosing group *)
              let rest = alternation () in
              `Atom (if icase then Re.no_case rest else rest)
          | Some ':' ->
              adv 1;
              let r = alternation () in
              if peek 0 <> Some ')' then raise (Bad "missing )");
              adv 1;
              `Atom (if icase then Re.no_case r else r)
          | Some ('P' | '<') when fl = "" -> (
              if peek 0 = Some 'P' then adv 1;
              if peek 0 = Some '=' || peek 0 = Some '!' then raise (Bad "lookbehind is not supported");
              if peek 0 <> Some '<' then raise (Bad "bad group");
              match String.index_from_opt pat !pos '>' with
              | Some e ->
                  pos := e + 1;
                  let r = group_body () in
                  if peek 0 <> Some ')' then raise (Bad "missing )");
                  adv 1;
                  `Atom (Re.group r)
              | None -> raise (Bad "bad group name"))
          | Some ('=' | '!') -> raise (Bad "lookahead is not supported")
          | _ -> raise (Bad "unsupported group")
        end
        else begin
          let r = group_body () in
          if peek 0 <> Some ')' then raise (Bad "missing )");
          adv 1;
          `Atom (Re.group r)
        end
    | Some ')' when not bre -> raise (Bad "unmatched )")
    | Some '\\' -> (
        match peek 1 with
        | None -> raise (Bad "trailing backslash")
        | Some c -> (
            adv 2;
            match c with
            | '(' when bre ->
                let r = group_body () in
                if not (peek 0 = Some '\\' && peek 1 = Some ')') then raise (Bad "missing \\)");
                adv 2;
                `Atom (Re.group r)
            | '{' when bre && at_start -> `Atom (Re.char '{')
            | '1' .. '9' -> raise (Bad "backreferences (\\1-\\9) are not supported")
            | '<' when not rust -> `Anchor Re.bow
            | '>' when not rust -> `Anchor Re.eow
            | 'b' -> `Anchor (Re.alt [ Re.bow; Re.eow ])
            | 'B' -> `Anchor Re.not_boundary
            | '`' when not rust -> `Anchor Re.bos
            | '\'' when not rust -> `Anchor Re.eos
            | 'A' when rust -> `Anchor Re.bos
            | 'z' when rust -> `Anchor Re.eos
            | 'x' when rust -> `Atom (Re.char (hex_escape ()))
            | 'p' | 'P' when rust -> raise (Bad "Unicode classes (\\p) are not supported")
            | c -> (
                match class_escape c with
                | Some s -> `Atom s
                | None -> (match simple_escape c with Some ch -> `Atom (Re.char ch) | None -> `Atom (Re.char c)))))
    | Some c -> adv 1; `Atom (Re.char c)
  in
  let r = alternation () in
  if not (eof ()) then raise (Bad (if peek 0 = Some ')' then "unmatched )" else "trailing characters"));
  (r, !groups)

(* the Re.t for a pattern, for embedding in a larger expression *)
let to_re ?(icase = false) syntax pat =
  match parse syntax pat with
  | r, g -> Ok ((if icase then Re.no_case r else r), g)
  | exception Bad m -> Error m

let compile ?(icase = false) syntax pat =
  match to_re ~icase syntax pat with
  | Ok (r, groups) -> Ok { re = Re.compile (if syntax = Rust then r else Re.longest r); groups }
  | Error m -> Error m

let fixed ?(icase = false) s =
  let r = Re.str s in
  { re = Re.compile (if icase then Re.no_case r else r); groups = 0 }

let exec ?(pos = 0) t s = Re.exec_opt ~pos t.re s

let matches t s = Re.execp t.re s

(* all non-overlapping matches as (start, end) *)
let all t s = List.map (fun g -> Re.Group.offset g 0) (Re.all t.re s)
