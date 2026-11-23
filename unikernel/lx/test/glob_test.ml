(* Original fnmatch implementation is an independent test-only oracle. *)
module R = Ocaml_glob_reference
let matches_checked = ref 0
let strips_checked = ref 0
let check pattern text =
  List.iter (fun slash -> List.iter (fun icase ->
    let expected = R.matches ~slash ~icase pattern text in
    let actual = Glob.matches ~slash ~icase pattern text in
    if expected <> actual then failwith (Printf.sprintf "glob mismatch slash=%b icase=%b %S %S" slash icase pattern text);
    incr matches_checked) [false; true]) [false; true];
  assert (R.is_pattern pattern = Glob.is_pattern pattern);
  List.iter (fun longest ->
    let expected = R.strip_prefix ~longest pattern text and actual = Glob.strip_prefix ~longest pattern text in
    if expected <> actual then failwith (Printf.sprintf "prefix mismatch longest=%b %S %S" longest pattern text);
    let expected = R.strip_suffix ~longest pattern text and actual = Glob.strip_suffix ~longest pattern text in
    if expected <> actual then failwith (Printf.sprintf "suffix mismatch longest=%b %S %S" longest pattern text);
    strips_checked := !strips_checked + 2) [false; true]
let () =
  let patterns = [""; "a"; "*"; "?"; "**"; "**/a"; "a/**/b"; "**/*.ml"; "a/*/b";
    "[abc]"; "[a-z]"; "[!x]"; "[^a]"; "[!]]"; "[]a]"; "[[:alpha:]_]";
    "[[:digit:]]*"; "[[:word:]]"; "[[:unknown:]]"; "["; "[x*"; "\\*"; "\\";
    "a\\?b"; "[a\\-z]"; "[z-a]"; "*a*a*"; "\000*"; "\255?"] in
  let texts = [""; "a"; "A"; "abc"; "1"; "_"; "]"; "["; "a/b"; "a/x/b";
    "a/x/y/b"; "a/test.ml"; "test.ml"; "*"; "a?b"; "\000"; "\255x"] in
  List.iter (fun pat -> List.iter (check pat) texts) patterns;
  List.iter (fun name ->
    match R.class_pred name, Glob.class_pred name with
    | None, None -> ()
    | Some expected, Some actual -> for byte = 0 to 255 do assert (expected (Char.chr byte) = actual (Char.chr byte)) done
    | _ -> failwith ("class mismatch: " ^ name))
    ["alpha"; "digit"; "alnum"; "upper"; "lower"; "space"; "blank"; "punct";
     "print"; "graph"; "cntrl"; "xdigit"; "word"; "unknown"];
  List.iter (fun pattern ->
    if pattern <> "" && pattern.[0] = '[' then
      match R.bracket pattern 0, Glob.bracket pattern 0 with
      | None, None -> ()
      | Some (expected, e), Some (actual, a) ->
          assert (e = a && a <= String.length pattern);
          for byte = 0 to 255 do assert (expected (Char.chr byte) = actual (Char.chr byte)) done
      | _ -> failwith ("bracket mismatch: " ^ pattern)) patterns;
  let rng = Random.State.make [|0x474c4f42; 0x534f4d41|] in
  let alphabet = "abAZ09/[]!?*\\:-_^.\000\255" in
  for _ = 1 to 6000 do
    let word length = String.init length (fun _ -> alphabet.[Random.State.int rng (String.length alphabet)]) in
    check (word (Random.State.int rng 12)) (word (Random.State.int rng 14))
  done;
  assert (Glob.bracket "[a]" max_int = None);
  Printf.printf "PASS: %d glob matches and %d prefix/suffix strips match OCaml; all byte classes and bracket predicates checked.\n"
    !matches_checked !strips_checked
