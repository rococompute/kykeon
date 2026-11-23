(* The complete original lexer is the behavioral oracle, including its
   permissive handling of incomplete shell input. No command is executed. *)
module P = Shell_parser
module R = Ocaml_lexer_reference
module L = Shell_lexer
let checked = ref 0
let check source =
  let expected = R.lex source and actual = Shell.lex source in
  if expected <> actual then
    failwith ("lexer differs for " ^ String.escaped (String.sub source 0 (min 512 (String.length source))));
  (match L.lex source with
  | None -> failwith "Soma lexer exhausted its budget"
  | Some result ->
      let seen = Array.make result.L.lexical_slots false in
      List.iter (function
        | L.Lex_heredoc index ->
            assert (index >= 0 && index < Array.length seen && not seen.(index)); seen.(index) <- true
        | _ -> ()) result.L.lexical_tokens;
      assert (Array.for_all Fun.id seen);
      Array.fill seen 0 (Array.length seen) false;
      List.iter (fun (index, _) ->
        assert (index >= 0 && index < Array.length seen && not seen.(index)); seen.(index) <- true)
        result.L.lexical_bodies);
  incr checked

let reference_body strip_tabs delim src start =
  let pos = ref start and body = Buffer.create 64 and done_ = ref false in
  while not !done_ && !pos < String.length src do
    let ending = Option.value (String.index_from_opt src !pos '\n') ~default:(String.length src) in
    let line = String.sub src !pos (ending - !pos) in
    pos := ending + 1;
    let line = if strip_tabs then (
      let k = ref 0 in
      while !k < String.length line && line.[!k] = '\t' do incr k done;
      String.sub line !k (String.length line - !k)) else line in
    if line = delim || (String.trim line = delim && not strip_tabs) then done_ := true
    else (Buffer.add_string body line; Buffer.add_char body '\n')
  done;
  !pos, Buffer.contents body

let bodies = ref 0
let check_body raw =
  let source = "prefix" ^ raw in
  List.iter (fun delim -> List.iter (fun strip_tabs ->
    let expected = reference_body strip_tabs delim source 6 in
    let actual = L.read_body strip_tabs delim source 6 in
    assert (expected = (actual.L.body_next, actual.L.body_text));
    assert (actual.L.body_next <= String.length source + 1);
    incr bodies) [false; true]) ["EOF"; ""; "end"]

let () =
  List.iter check [""; "echo hello"; "[[ x == y && z || a < b ]]";
    "cat <<EOF\nbody $x\nEOF\necho after";
    "cat <<'EOF' <<-MORE\nfirst\nEOF\n\tsecond\n\tMORE\n";
    "cat <<EOF\nbody\n EOF \n"; "cat <<-EOF\nbody\n EOF \n";
    "cat <<E\\OF\nbody\nEOF\n"; "cat <<\"EOF\"\nbody\nEOF";
    "cat <<EOF\nunterminated"; "cat <<EOF <<NEXT\nunterminated";
    "cat <<EOF\nEOF"; "cat <<\n\n"; "cat <<EOF";
    "echo x |& cat; echo x &>out &>>log"; "x=(); x=(a 'b c')";
    "((x+=1)); f() { :; }"; "echo \\\ncontinued"; "echo \"a\\\nb\"";
    "echo '\"$x' \"$x\" $'line\\n' `echo x`"; "if true"; "echo $'trailing\\" ];
  Array.iteri (fun i path -> if i > 0 then (
    let channel = open_in_bin path in
    let source = really_input_string channel (in_channel_length channel) in
    close_in channel; check source)) Sys.argv;
  for a = 0 to 255 do
    let c = Char.chr a in
    check (String.make 1 c);
    let raw = String.make 1 c in
    assert (L.trim_line (raw ^ "word" ^ raw) = String.trim (raw ^ "word" ^ raw));
    assert (L.delimiter_quoted raw = (c = '"' || c = '\'' || c = '\\'));
    assert (L.delimiter_text raw = (if c = '"' || c = '\'' || c = '\\' then "" else raw));
    check_body (raw ^ "\nEOF\n");
    for b = 0 to 255 do check (String.init 2 (function 0 -> c | _ -> Char.chr b)) done
  done;
  let rng = Random.State.make [|0x4c455845; 0x534f4d41|] in
  let alphabet = "ab19_=+-<>|&;(){}[]*?~$\\\"'`# \t\n\r\012\000\255" in
  for _ = 1 to 10000 do
    let raw = String.init (Random.State.int rng 192) (fun _ -> alphabet.[Random.State.int rng (String.length alphabet)]) in
    check raw; check_body raw
  done;
  for _ = 1 to 2000 do
    check (String.init (Random.State.int rng 192) (fun _ -> Char.chr (Random.State.int rng 256)))
  done;
  List.iter (fun value ->
    check value; check_body value;
    check ("cat <<'EOF'\n" ^ value ^ "\nEOF\n"))
    [String.make (1024 * 1024) 'a'; String.init 65536 (fun i -> Char.chr (i mod 256))];
  assert (L.lex_go 0 "echo" 0 L.initial_lexer = None);
  let slots = List.filter_map (function P.Heredoc slot -> Some slot | _ -> None)
      (Shell.lex "cat <<A <<B\nfirst\nA\nsecond\nB\n") in
  (match slots with [a; b] -> assert (a != b && !a = "first\n" && !b = "second\n") | _ -> assert false);
  Printf.printf "PASS: %d lexer streams and %d heredoc bodies match OCaml; all short byte strings, corpus scripts, malformed syntax, large words, slot bounds/uniqueness and zero-fuel rejection checked.\n"
    !checked !bodies
