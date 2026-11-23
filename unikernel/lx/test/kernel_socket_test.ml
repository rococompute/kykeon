module S = Kernel_socket
module R = Ocaml_kernel_socket_reference
module Native = Kernel_socket_adapter.Make(R.Guest)
let checks = ref 0
let compare_case label expected actual =
  incr checks;
  if expected <> actual then failwith ("socket policy differs: " ^ label ^ " #" ^ string_of_int !checks)
let capture ?failure ?(initial=[]) ?(reader=fun _ -> 0) f = R.capture ?failure ~initial ~reader f
let write ?failure domain address lenp ip port =
  compare_case ("write " ^ ip ^ ":" ^ string_of_int port)
    (capture ?failure (fun () -> R.write_sockaddr domain address lenp ip port))
    (capture ?failure (fun () -> Native.perform ~parse:R.Guest.parse (S.write_sockaddr domain address lenp ip port)))
let read ?failure address family bytes =
  let initial = [address+2, "\031\144"; address+4, bytes] in
  let reader _ = family in
  compare_case "read"
    (capture ?failure ~initial ~reader (fun () -> R.read_sockaddr address))
    (capture ?failure ~initial ~reader (fun () -> Native.perform (S.read_sockaddr string_of_int address)))
let option ?failure tag creator kind error level opt datap lenp length =
  let view = match tag with 0 -> R.Missing | 1 -> R.Pair {creator_pid=creator}
    | 2 -> R.Internet {stype=kind;serr=error} | _ -> R.Other in
  let model = match tag with 0 -> S.Socket_missing | 1 -> S.Socket_pair creator
    | 2 -> S.Socket_internet(kind,error) | _ -> S.Socket_other in
  let reader _ = length in
  compare_case "option"
    (capture ?failure ~reader (fun () -> R.get_option view level opt datap lenp))
    (capture ?failure ~reader (fun () -> Native.perform ~clear_error:R.Guest.clear_error
      (S.get_option model level opt datap lenp)))
let () =
  let words = [min_int; min_int+1; -65536; -1; 0; 1; 2; 10; 255; 256; 65535; 65536; max_int] in
  let ips = ["";"1";"127.0.0.1";"1.2.3.4.5";"0xff.0o10.+3.1_2";"1..2";
    ".1.2.3";"1.2.3.";"-1.256.2.3";"256.1.2.3";"a.1";"99999999999999999999999.1";
    " 1.2.3.4";"1\000.2.3.4"] in
  List.iter (fun domain -> List.iter (fun address -> List.iter (fun lenp ->
    List.iter (fun ip -> List.iter (fun port -> write domain address lenp ip port) words) ips
  ) [0; 128]) [0; 64; max_int]) [2; 10; -1];
  List.iter (fun failure -> List.iter (fun ip -> write ~failure 10 max_int 128 ip 12345) ips) (List.init 12 Fun.id);
  List.iter (fun address -> List.iter (fun family ->
    List.iter (fun bytes -> read address family bytes;
      List.iter (fun failure -> read ~failure address family bytes) (List.init 4 Fun.id))
    [String.make 20 '\000'; String.make 19 '\000'^"\001";
     String.make 14 '\000'^"\255\255\127\000\000\001";
     String.init 20 (fun i -> Char.chr ((i*23) land 255))]
  ) [0; 2; 10; 65538; 65546; -1]) [0; 64; max_int];
  List.iter (fun tag -> List.iter (fun level -> List.iter (fun opt -> List.iter (fun datap ->
    List.iter (fun lenp -> List.iter (fun length ->
      option tag max_int 2 111 level opt datap lenp length;
      List.iter (fun failure -> option ~failure tag min_int 1 14 level opt datap lenp length) [0;1;2]
    ) [-1;0;1;3;4;5;11;12;13;max_int]) [0;128]) [0;64])
    [0;3;4;7;8;17;30;38;39;max_int]) [0;1;2]) [0;1;2;3];
  let rng=Random.State.make [|0x534f434b;0x534f4d41|] in
  let word () = Random.State.bits rng lxor (Random.State.bits rng lsl 30) lxor (Random.State.int rng 8 lsl 60) in
  for _=1 to 10000 do
    let address=word () in
    read address (if Random.State.bool rng then 2 else 10) (String.init 20 (fun _ -> Char.chr (Random.State.int rng 256)));
    let ip=String.concat "." (List.init (Random.State.int rng 7) (fun _ -> string_of_int (Random.State.int rng 270 - 7))) in
    write (if Random.State.bool rng then 10 else 2) address (word ()) ip (Random.State.int rng 66000 - 100);
    let opts=[|3;4;7;8;17;30;38;39|] in
    option (Random.State.int rng 4) (word ()) (word ()) (word ()) 1 opts.(Random.State.int rng 8)
      (word ()) (word ()) (Random.State.int rng 24 - 3)
  done;
  Printf.printf "PASS: %d socket result/primitive traces and final memory states match original OCaml, including null pointers, malformed IPs, signed edges, option errors and injected faults.\n" !checks
