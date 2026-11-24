module Frozen = Ocaml_regex_root_reference

let generic_intrinsics empty literal sequence nocase =
  let keep value = value in
  let defaults = Regex_parser.native_intrinsics in
  { Regex_parser.r_alpha = empty; r_digit = empty; r_alnum = empty;
    r_upper = empty; r_lower = empty; r_space = empty; r_blank = empty;
    r_punct = empty; r_print = empty; r_graph = empty; r_cntrl = empty;
    r_xdigit = empty; r_word = empty; r_any = empty; r_notnl = empty;
    r_bos = empty; r_eos = empty; r_bow = empty; r_eow = empty;
    r_not_boundary = empty; r_literal = literal; r_longest = keep;
    r_char = (fun _ -> empty); r_range = (fun _ _ -> empty);
    r_alt = sequence; r_complement = sequence; r_sequence = sequence;
    r_repeat = keep; r_repeat_one = keep; r_optional = keep;
    r_repeat_count = (fun value _ _ -> value);
    r_greedy = keep; r_nongreedy = keep; r_group = keep; r_nocase = nocase;
    native_integer = defaults.native_integer;
    native_integer_option = defaults.native_integer_option;
    native_character = defaults.native_character; native_find = defaults.native_find }

let generic_tree_and_record () =
  let tree = Bytes.create 17 in
  let engine = Re.compile (Re.str "provided") in
  let phases = ref [] in
  let observe name = phases := name :: !phases; tree in
  let native = generic_intrinsics tree (fun _ -> observe "literal")
      (fun _ -> observe "sequence") (fun value -> assert (value == tree); observe "icase") in
  let compile value = assert (value == tree); phases := "compile" :: !phases; engine in
  let capture run =
    phases := [];
    let result = run () in
    result, List.rev !phases
  in
  let old_tree = Frozen.to_re_with native ~icase:true Regex.Ere in
  let new_tree = Regex.to_re_with native ~icase:true Regex.Ere in
  assert (!phases = []);
  let verify_tree = function Ok (value, 0) -> assert (value == tree) | _ -> assert false in
  let old_result, old_phases = capture (fun () -> old_tree "a") in
  let new_result, new_phases = capture (fun () -> new_tree "a") in
  verify_tree old_result;
  verify_tree new_result;
  assert (old_phases = new_phases);
  let old, old_phases = capture (fun () -> Frozen.fixed_with native ~compile ~icase:true "a") in
  let fresh, new_phases = capture (fun () -> Regex.fixed_with native ~compile ~icase:true "a") in
  assert (old.re == engine && fresh.re == engine && old.groups = fresh.groups);
  assert (old_phases = new_phases);
  let api = Regex.api native compile and next = Regex.api native compile in
  let prior = Frozen.api native compile and prior_next = Frozen.api native compile in
  assert (api.compile_tree == compile && (api.record_compiled engine 11).re == engine);
  let compare_alias name before actual =
    if before <> actual then
      failwith (Printf.sprintf "Regex api %s alias: original %b, checked %b" name before actual)
  in
  compare_alias "parse" (prior.parse == prior_next.parse) (api.parse == next.parse);
  compare_alias "classify" (prior.classify == prior_next.classify) (api.classify == next.classify);
  compare_alias "record" (prior.record_compiled == prior_next.record_compiled)
    (api.record_compiled == next.record_compiled);
  let message = Bytes.to_string (Bytes.create 160) in
  (match api.classify (Regex.Bad message) with
  | Regex_api.Pattern_bad detail -> assert (detail == message)
  | _ -> assert false);
  let foreign = Frozen.Bad message in
  (match api.classify foreign with
  | Regex_api.Pattern_other caught -> assert (caught == foreign)
  | _ -> assert false);
  let error = Regex.Bad message in
  (match Regex.compile_with native ~compile:(fun _ -> raise error) Regex.Ere "a" with
  | _ -> assert false
  | exception caught -> assert (caught == error))

let engine_positions () =
  let compiled = Re.compile (Re.group (Re.str "a")) in
  let old : Frozen.t = { re = compiled; groups = 1 } in
  let fresh : Regex.t = { re = compiled; groups = 1 } in
  let input = "ZaZaa" in
  let inspect run =
    match run () with
    | None -> `Miss
    | Some group -> `Match (Re.Group.all_offset group)
    | exception Invalid_argument message -> `Invalid message
  in
  List.iter (fun pos ->
    assert (inspect (fun () -> Frozen.exec ?pos old input) =
            inspect (fun () -> Regex.exec ?pos fresh input)))
    [None; Some (-1); Some 0; Some 2; Some 6; Some max_int];
  assert (Frozen.matches old input = Regex.matches fresh input);
  assert (Frozen.all old input = Regex.all fresh input);
  let borrowed_group = Re.exec_opt ~pos:2 compiled input in
  let returned =
    Regex_root_runtime.exec_with
      (fun (raw, (pos, (len, (engine, text)))) ->
        assert (raw == Re.exec_opt && pos = Some 2 && len = None);
        assert (engine == compiled && text == input);
        borrowed_group)
      (fun value -> value.Regex.re) Re.exec_opt (Some 2) fresh input in
  assert (returned == borrowed_group);
  let exec = Regex.exec ~pos:(-1) fresh in
  assert (inspect (fun () -> exec input) = inspect (fun () -> Frozen.exec ~pos:(-1) old input))

let allocation () =
  let compiled = Re.compile (Re.group (Re.str "a")) in
  let old : Frozen.t = { re = compiled; groups = 1 } in
  let fresh : Regex.t = { re = compiled; groups = 1 } in
  let text = String.make 32768 'a' in
  ignore (Frozen.all old "aa");
  let measure run =
    Gc.full_major ();
    let start = Gc.allocated_bytes () in
    let ranges = run () in
    let size = Gc.allocated_bytes () -. start in
    ranges, size
  in
  let old, baseline = measure (fun () -> Frozen.all old text) in
  let fresh, actual = measure (fun () -> Regex.all fresh text) in
  Printf.printf "Regex root all %d groups: frozen %.0f B, checked %.0f B\n%!"
    (List.length old) baseline actual;
  assert (List.length old = String.length text && fresh = old && actual <= baseline +. 2048.)

let () =
  assert (Regex.word_char == Frozen.word_char && Regex.hexval == Frozen.hexval);
  generic_tree_and_record ();
  engine_positions ();
  allocation ();
  print_endline "PASS: Regex root generic tree and record aliases, Bad identity, flags and match offsets"
