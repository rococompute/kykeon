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

type syntax = Regex_parser.syntax = Bre | Ere | Rust

type t = { re : Re.re; groups : int }

exception Bad of string

let word_char = Regex_parser.word_char
let posix_class name = Regex_parser_adapter.posix_class_with Regex_parser_adapter.intrinsics ~fail:(fun message -> raise (Bad message)) name
let hexval = Regex_parser.hexval

let parse_with native syntax pat =
  let n = String.length pat in
  let pos = ref 0 in
  let groups = ref 0 in
  let peek k = if !pos + k < n then Some pat.[!pos + k] else None in
  let eof () = !pos >= n in
  let adv k = pos := !pos + k in
  let rust = syntax = Rust and bre = syntax = Bre in
  let any = if rust then native.Regex_parser.r_notnl else native.Regex_parser.r_any in
  let fail message = raise (Bad message) in
  let class_escape c = Regex_parser.class_escape native syntax c in
  let simple_escape c = Regex_parser.simple_escape syntax c in
  let hex_escape () = Regex_parser_adapter.hex_escape_with native pat ~position:pos ~fail in
  let bracket () = Regex_parser_adapter.bracket_with native syntax pat ~position:pos ~fail in
  let interval close = Regex_parser_adapter.interval_with native pat ~escaped:(close <> "}") ~position:pos ~fail in
  let rec alternation () =
    let first = sequence () in
    let rec more acc =
      if (not bre) && peek 0 = Some '|' then (adv 1; more (sequence () :: acc))
      else if bre && peek 0 = Some '\\' && peek 1 = Some '|' then (adv 2; more (sequence () :: acc))
      else List.rev acc
    in
    match more [ first ] with [ x ] -> x | l -> native.Regex_parser.r_alt l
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
    native.Regex_parser.r_sequence (List.rev !items)
  and quantify r =
    let lazy_ () = if rust && peek 0 = Some '?' then (adv 1; true) else false in
    let apply q = let q = if lazy_ () then native.Regex_parser.r_nongreedy q else native.Regex_parser.r_greedy q in quantify q in
    match peek 0 with
    | Some '*' -> adv 1; apply (native.Regex_parser.r_repeat r)
    | Some '+' when not bre -> adv 1; apply (native.Regex_parser.r_repeat_one r)
    | Some '?' when not bre -> adv 1; apply (native.Regex_parser.r_optional r)
    | Some '\\' when bre && peek 1 = Some '+' -> adv 2; apply (native.Regex_parser.r_repeat_one r)
    | Some '\\' when bre && peek 1 = Some '?' -> adv 2; apply (native.Regex_parser.r_optional r)
    | Some '{' when not bre -> (
        adv 1;
        match interval "}" with
        | Some (m, x) -> apply (native.Regex_parser.r_repeat_count r m x)
        | None -> pos := !pos - 1; r (* a literal { follows *))
    | Some '\\' when bre && peek 1 = Some '{' -> (
        adv 2;
        match interval "\\}" with Some (m, x) -> apply (native.Regex_parser.r_repeat_count r m x) | None -> raise (Bad "invalid \\{ interval"))
    | _ -> r
  and group_body () =
    incr groups;
    let r = alternation () in
    r
  and atom at_start =
    match peek 0 with
    | None -> raise (Bad "unexpected end")
    | Some '^' when (not bre) || at_start -> adv 1; `Anchor native.Regex_parser.r_bos
    | Some '$' ->
        let at_end = !pos + 1 = n || (bre && peek 1 = Some '\\' && (peek 2 = Some ')' || peek 2 = Some '|')) in
        adv 1;
        if (not bre) || at_end then `Anchor native.Regex_parser.r_eos else `Atom (native.Regex_parser.r_char '$')
    | Some '*' when at_start -> adv 1; `Atom (native.Regex_parser.r_char '*')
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
              `Atom (if icase then native.Regex_parser.r_nocase rest else rest)
          | Some ':' ->
              adv 1;
              let r = alternation () in
              if peek 0 <> Some ')' then raise (Bad "missing )");
              adv 1;
              `Atom (if icase then native.Regex_parser.r_nocase r else r)
          | Some ('P' | '<') when fl = "" -> (
              if peek 0 = Some 'P' then adv 1;
              if peek 0 = Some '=' || peek 0 = Some '!' then raise (Bad "lookbehind is not supported");
              if peek 0 <> Some '<' then raise (Bad "bad group");
              match native.Regex_parser.native_find pat !pos '>' with
              | Some e ->
                  pos := e + 1;
                  let r = group_body () in
                  if peek 0 <> Some ')' then raise (Bad "missing )");
                  adv 1;
                  `Atom (native.Regex_parser.r_group r)
              | None -> raise (Bad "bad group name"))
          | Some ('=' | '!') -> raise (Bad "lookahead is not supported")
          | _ -> raise (Bad "unsupported group")
        end
        else begin
          let r = group_body () in
          if peek 0 <> Some ')' then raise (Bad "missing )");
          adv 1;
          `Atom (native.Regex_parser.r_group r)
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
                `Atom (native.Regex_parser.r_group r)
            | '{' when bre && at_start -> `Atom (native.Regex_parser.r_char '{')
            | '1' .. '9' -> raise (Bad "backreferences (\\1-\\9) are not supported")
            | '<' when not rust -> `Anchor native.Regex_parser.r_bow
            | '>' when not rust -> `Anchor native.Regex_parser.r_eow
            | 'b' -> `Anchor (native.Regex_parser.r_alt [ native.Regex_parser.r_bow; native.Regex_parser.r_eow ])
            | 'B' -> `Anchor native.Regex_parser.r_not_boundary
            | '`' when not rust -> `Anchor native.Regex_parser.r_bos
            | '\'' when not rust -> `Anchor native.Regex_parser.r_eos
            | 'A' when rust -> `Anchor native.Regex_parser.r_bos
            | 'z' when rust -> `Anchor native.Regex_parser.r_eos
            | 'x' when rust -> `Atom (native.Regex_parser.r_char (hex_escape ()))
            | 'p' | 'P' when rust -> raise (Bad "Unicode classes (\\p) are not supported")
            | c -> (
                match class_escape c with
                | Some s -> `Atom s
                | None -> (match simple_escape c with Some ch -> `Atom (native.Regex_parser.r_char ch) | None -> `Atom (native.Regex_parser.r_char c)))))
    | Some c -> adv 1; `Atom (native.Regex_parser.r_char c)
  in
  let r = alternation () in
  if not (eof ()) then raise (Bad (if peek 0 = Some ')' then "unmatched )" else "trailing characters"));
  (r, !groups)

let parse = parse_with Regex_parser_adapter.intrinsics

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
