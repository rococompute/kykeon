module Frozen = Textutil_sort_adapter
module Source = Textutil_sort_native

let same_value label equal old current =
  let outcome f = try Ok (f ()) with error -> Error error in
  match outcome old, outcome current with
  | Ok left, Ok right when equal left right -> ()
  | Error (Invalid_argument lhs), Error (Invalid_argument rhs) when lhs = rhs -> ()
  | Error lhs, Error rhs when lhs == rhs -> ()
  | _ -> failwith label

let source_key (key : Frozen.key) : Textutil.key =
  { f1 = key.f1; c1 = key.c1; f2 = key.f2; c2 = key.c2; kopts = key.kopts }

let source_view (key : Textutil.key) =
  (key.f1, key.c1, key.f2, key.c2, key.kopts)

let frozen_view (key : Frozen.key) =
  (key.f1, key.c1, key.f2, key.c2, key.kopts)

let labels_and_values () =
  let raw = [""; " "; "alpha beta"; "a::b"; "::"; "\x00\t\xff"; "3.9x";
    "+00000000000002"; "-1e4"; "3.5K"; "-4Q"; "10N"; "a02b"; "a2b"; "x -0";
    "nan"; "infinity"; "-inf"; "  1.2M "; "12.130.9"; "01aTT"; "11";
    "10000000000000000000000000000000000000000000000"] in
  let keys = [""; "1"; "2,3"; "3,1"; "0"; "0,0"; "1.0"; "1.2,2.4";
    "1.11b,1.1h"; "1,2r"; "1,2,3"; "1nm"; "4.1f"; "99999999999999999999999999999999";
    "a"; "1.1,0.0"; "2r,1.2n"] in
  let same = same_value in
  let float_bits left right = Int64.bits_of_float left = Int64.bits_of_float right in
  let parse_key = Source.parse_key in
  let leading = Source.leading_number in
  let human = Source.human in
  let compare_by = Source.compare_by in
  let version_compare = Source.version_compare in
  let fields = Source.fields in
  let key_text = Source.key_text in
  let compare_lines = Source.compare_lines in
  List.iter (fun text ->
    same "parse key" ( = )
      (fun () -> Option.map frozen_view (Frozen.parse_key text))
      (fun () -> Option.map source_view (parse_key text));
    List.iter (fun line ->
      same "leading numeric bits" (fun (l, i) (r, j) -> float_bits l r && i = j)
        (fun () -> Frozen.leading_number line) (fun () -> leading line);
      same "human numeric bits" float_bits
        (fun () -> Frozen.human line) (fun () -> human line);
      same "version comparison sign and magnitude" ( = )
        (fun () -> Frozen.version_compare line text) (fun () -> version_compare line text);
      List.iter (fun tab ->
        same "labelled field array and public route" ( = )
          (fun () -> Frozen.fields ?tab line) (fun () -> fields ?tab line);
        same "public field alias" ( = )
          (fun () -> Frozen.fields ?tab line) (fun () -> Textutil.fields ?tab line);
        match Frozen.parse_key text with
        | None -> ()
        | Some k ->
            let key = source_key k in
            same "key text or original bad-index exception" ( = )
              (fun () -> Frozen.key_text ?tab k line)
              (fun () -> key_text ?tab key line);
            same "public key text" ( = )
              (fun () -> Frozen.key_text ?tab k line)
              (fun () -> Textutil.key_text ?tab key line);
            List.iter (fun (stable, unique) ->
              let old = Frozen.compare_lines ~stable ~unique ~global:"nf" ?tab [k] in
              let current = compare_lines ~stable ~unique ~global:"nf" ?tab [key] in
              same "labelled order comparator or exception" ( = )
                (fun () -> old line text) (fun () -> current line text))
              [false, false; true, false; false, true; true, true])
        [None; Some ':'; Some '\t'];
      List.iter (fun opts ->
        same "global mode comparator" ( = )
          (fun () -> Frozen.compare_by opts line text)
          (fun () -> compare_by opts line text))
        [""; "n"; "g"; "h"; "r"; "V"; "d"; "f"; "b"; "fg"; "rnd"])
      raw)
    keys

let scope_and_errors () =
  let left = Bytes.to_string (Bytes.of_string "same") in
  let right = Bytes.to_string (Bytes.of_string "same") in
  let original = Frozen.native in
  let current = Source.native in
  assert (left != right);
  List.iter (fun (native : float Textutil_sort.sort_intrinsics) ->
    assert (native.get_field [left; right] 0 == left);
    let tail = native.slice_fields [left; right] 1 1 in
    assert (List.hd tail == right))
    [original; current];
  List.iter (fun pos ->
    same_value "raw Array.get exception" ( == )
      (fun () -> original.get_field [left] pos)
      (fun () -> current.get_field [left] pos);
    same_value "raw Array.sub exception and alias" (fun lhs rhs -> List.for_all2 ( == ) lhs rhs)
      (fun () -> original.slice_fields [left] pos 1)
      (fun () -> current.slice_fields [left] pos 1))
    [min_int; -1; 0; 1; max_int];
  let options = Bytes.to_string (Bytes.of_string "nr") in
  let field = Sys.opaque_identity (Some 2) in
  let key : Textutil.key = { f1 = 1; c1 = 1; f2 = field; c2 = 0; kopts = options } in
  let projected = Source.policy_key key in
  assert (projected.Textutil_sort.field2 == field);
  assert (projected.Textutil_sort.key_options == options);
  let disorder = Source.disorder in
  let check_unique run =
    let seen = ref [] in
    let compare a b = seen := (a, b) :: !seen; 0 in
    let result = run ~unique:true compare [left; right] in
    (match result with Some (2, line) -> assert (line == right) | _ -> assert false);
    match !seen with
    | [a, b; c, d] -> assert (a == left && b == right && c == left && d == right)
    | _ -> assert false
  in
  check_unique Frozen.disorder;
  check_unique disorder;
  let check_raise run =
    let error = Failure (Bytes.to_string (Bytes.of_string "compare")) in
    let comparator _ _ = raise error in
    let partial = run ~unique:false comparator in
    match partial [left; right] with
    | _ -> failwith "expected synchronous comparator exception"
    | exception caught -> assert (caught == error)
  in
  check_raise Frozen.disorder;
  check_raise disorder;
  let check_fields run =
    let one = run ~tab:',' "first,second" in
    let two = run ~tab:',' "first,second" in
    assert (one != two);
    one.(0) <- "mutated";
    assert (two.(0) = "first")
  in
  check_fields (fun ~tab text -> Frozen.fields ~tab text);
  check_fields (fun ~tab text -> Textutil.fields ~tab text)

let weak_key_lifetime () =
  let capture make run =
    let options = Bytes.to_string (Bytes.of_string "n") in
    let key = Sys.opaque_identity (make options) in
    let weak = Weak.create 1 in
    let options_ref = Weak.create 1 in
    Weak.set weak 0 (Some key);
    Weak.set options_ref 0 (Some options);
    (weak, options_ref, run key)
  in
  let check make run =
    let weak, options_ref, compare = capture make run in
    Gc.full_major ();
    let observed = (Weak.check weak 0, Weak.check options_ref 0) in
    assert (compare "1" "2" < 0);
    observed
  in
  let frozen = check
    (fun kopts -> Frozen.{f1 = 1; c1 = 1; f2 = None; c2 = 0; kopts})
    (fun key -> Frozen.compare_lines ~stable:true ~unique:false ~global:"" [key]) in
  let current = check
    (fun kopts -> Textutil.{f1 = 1; c1 = 1; f2 = None; c2 = 0; kopts})
    (fun key -> Source.compare_lines ~stable:true ~unique:false ~global:"" [key]) in
  if frozen <> current then
    failwith (Printf.sprintf "key lifetime frozen %b/%b source %b/%b"
      (fst frozen) (snd frozen) (fst current) (snd current))

let () =
  labels_and_values ();
  scope_and_errors ();
  weak_key_lifetime ();
  print_endline "PASS: sort keys, raw float bits, labelled ordering, array aliases and exact exception stages"
