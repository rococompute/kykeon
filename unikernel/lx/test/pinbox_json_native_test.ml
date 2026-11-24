module P = Pinbox_json
module Frozen = Pinbox_json_adapter
module Fresh = Pinbox_json_native

let check ok label = if not ok then failwith label
let providers, (utf8, (parse, (quote, (object_, text)))) = Fresh.commands
let context = Lwt.new_key ()
let marker = Failure (Bytes.to_string (Bytes.of_string "JSON raw provider fault"))

let instrument (raw : (float, Buffer.t) P.intrinsics) input fault =
  let traces = ref [] and count = ref 0 and buffers = ref [] in
  let event tag =
    traces := (Lwt.get context, tag) :: !traces;
    let position = !count in
    incr count;
    if fault = Some position then raise marker in
  let borrowed text =
    check (text == input) "JSON provider received a copied input"
  in
  let identify buffer =
    match List.find_opt (fun (original, _) -> original == buffer) !buffers with
    | Some (_, index) -> string_of_int index
    | None -> failwith "JSON provider received a rebuilt buffer"
  in
  let native = {
    raw with
    P.native_hex = (fun text -> event ("hex:" ^ text); raw.native_hex text);
    native_float = (fun text -> event ("float:" ^ text); raw.native_float text);
    native_chr = (fun value -> event ("chr:" ^ string_of_int value); raw.native_chr value);
    native_code = (fun byte -> event (Printf.sprintf "code:%C" byte); raw.native_code byte);
    native_length = (fun text -> borrowed text; event "length"; raw.native_length text);
    native_get = (fun text index -> borrowed text; event ("get:" ^ string_of_int index); raw.native_get text index);
    native_sub = (fun text at len ->
      borrowed text; event (Printf.sprintf "sub:%d:%d" at len); raw.native_sub text at len);
    native_buffer = (fun capacity ->
      event ("new:" ^ string_of_int capacity);
      let buffer = raw.native_buffer capacity in
      buffers := (buffer, List.length !buffers) :: !buffers;
      buffer);
    native_add = (fun buffer byte ->
      event (Printf.sprintf "add:%s:%C" (identify buffer) byte);
      let returned = raw.native_add buffer byte in
      check (returned == buffer) "add_char changed the owning buffer";
      returned);
    native_append = (fun buffer text ->
      event (Printf.sprintf "append:%s:%S" (identify buffer) text);
      let returned = raw.native_append buffer text in
      check (returned == buffer) "add_string changed the owning buffer";
      returned);
    native_contents = (fun buffer -> event ("contents:" ^ identify buffer); raw.native_contents buffer);
  } in
  native, traces

let phases label frozen fresh inputs =
  let observe run provider input fault =
    let native, events = instrument provider input fault in
    let result =
      try `Result (Lwt.with_value context (Some 72) (fun () -> run native input))
      with exn when exn == marker -> `Exact_fault
         | Invalid_argument message -> `Invalid_argument message
    in
    result, List.rev !events
  in
  List.iter (fun input ->
    let input = Bytes.to_string (Bytes.of_string input) in
    let old fault = observe frozen Frozen.intrinsics input fault in
    let current fault = observe fresh providers input fault in
    let expected, events = old None in
    check (current None = (expected, events)) (label ^ " raw operation trace");
    List.iteri (fun index _ ->
      check (old (Some index) = current (Some index)) (label ^ " exact exception and prefix")) events
  ) inputs

let produced_values () =
  check (Pinbox.utf8 == utf8 && Pinbox.quote == quote && Pinbox.obj == object_ && Pinbox.text == text)
    "Pinbox changed its generated provider aliases";
  check (Pinbox.parse_native_json == parse) "Pinbox wrapped the raw parse provider";
  let number = Sys.opaque_identity (Int64.float_of_bits 0xfff8000000000042L) in
  let contents = Bytes.to_string (Bytes.of_string "provider output") in
  let native = {providers with
    P.native_float = (fun _ -> Some number);
    native_contents = (fun _ -> contents);
  } in
  (match Fresh.parse_with native "1" with
   | Ok (P.Num amount) -> check (amount == number) "parser rebuilt the provider float"
   | _ -> failwith "numeric result changed");
  (match Fresh.parse_with native "\"test\"" with
   | Ok (P.Str text) -> check (text == contents) "parser rebuilt the buffer contents"
   | _ -> failwith "string result changed");
  check (Fresh.quote_with native "test" == contents) "quote rebuilt the buffer contents";
  check (Pinbox.text "key" (P.Obj ["key", P.Str contents]) == contents) "JSON text copied an existing string";
  let buffer = Buffer.create 8 in
  check (providers.native_add buffer 'a' == buffer) "production add_char lost buffer identity";
  check (providers.native_append buffer "bc" == buffer && Buffer.contents buffer = "abc")
    "production add_string changed buffer identity or contents"

let[@inline never] allocated run x =
  Gc.full_major ();
  let before = Gc.allocated_bytes () in
  let result = run x in
  result, Gc.allocated_bytes () -. before

let resource_checks () =
  let compare label old current input =
    let expected, baseline = allocated old input in
    let actual, generated = allocated current input in
    check (expected = actual) (label ^ " semantic result");
    check (generated <= baseline +. 4096.) (label ^ " allocation amplification");
    Printf.printf "Pinbox JSON %s: %.0f/%.0f bytes (frozen/generated)\n" label baseline generated
  in
  let body = String.make 250000 'a' in
  compare "250k parse" Frozen.parse_json parse ("\"" ^ body ^ "\"");
  compare "250k quote" Frozen.quote quote body;
  List.iter (fun size ->
    let ignored_tail = "]" ^ String.make size 'x' in
    compare (Printf.sprintf "%d MiB malformed tail" (size / 1024 / 1024)) Frozen.parse_json parse ignored_tail
  ) [16 * 1024 * 1024; 64 * 1024 * 1024]

let () =
  phases "parse" Frozen.parse_with Fresh.parse_with
    ["[]"; "{\"x\":[1.25,true,\"a\\n\\u0080\\ud800\\udc00\"]}";
     "\"\\ud800\\uzzzz\""; "\"\\u-fff\""; "[1,]"];
  phases "quote" Frozen.quote_with Fresh.quote_with [""; "a\"b\\c\n\t\000\255"];
  produced_values ();
  resource_checks ();
  print_endline "Pinbox JSON native providers preserve raw identities, phases, exact faults and bounded allocation."
