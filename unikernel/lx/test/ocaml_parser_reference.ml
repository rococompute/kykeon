(* Original parser from shell.ml at 9811674; test oracle only. *)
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

let parse toks =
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
  let script = parse_list [] in
  (script, !stream)
