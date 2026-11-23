let calls = ref []
let fault_after = ref None
let call name arg =
 calls := (name,arg)::!calls;
 match !fault_after with
 | Some 0 -> failwith "injected native conversion fault"
 | Some n -> fault_after := Some (n-1)
 | None -> ()
let int_of_string_opt s = call "hex" s; Stdlib.int_of_string_opt s
let float_of_string_opt s = call "float" s; Stdlib.float_of_string_opt s
module Char = struct
 include Char
 let chr n = call "chr" (string_of_int n); Char.chr n
end
(* Frozen Pinbox JSON helpers from 1c16d74. Test oracle only. *)
exception Failed of string
let failf fmt = Printf.ksprintf (fun s -> raise (Failed s)) fmt
type json = Null | Bool of bool | Num of float | Str of string | Arr of json list | Obj of (string * json) list

let utf8 b c =
  let add n = Buffer.add_char b (Char.chr n) in
  if c < 0x80 then add c
  else if c < 0x800 then (add (0xc0 lor (c lsr 6)); add (0x80 lor (c land 0x3f)))
  else if c < 0x10000 then (add (0xe0 lor (c lsr 12)); add (0x80 lor ((c lsr 6) land 0x3f)); add (0x80 lor (c land 0x3f)))
  else (add (0xf0 lor (c lsr 18)); add (0x80 lor ((c lsr 12) land 0x3f)); add (0x80 lor ((c lsr 6) land 0x3f)); add (0x80 lor (c land 0x3f)))

let parse_json s =
  let n = String.length s and i = ref 0 in
  let bad () = failf "the inbox sent JSON this command can't read (at byte %d)" !i in
  let rec ws () = if !i < n && (s.[!i] = ' ' || s.[!i] = '\n' || s.[!i] = '\r' || s.[!i] = '\t') then (incr i; ws ()) in
  let lit w v = if !i + String.length w <= n && String.sub s !i (String.length w) = w then (i := !i + String.length w; v) else bad () in
  let hex4 () =
    if !i + 4 > n then bad ();
    let v = int_of_string_opt ("0x" ^ String.sub s !i 4) in
    i := !i + 4; match v with Some v -> v | None -> bad ()
  in
  let str () =
    incr i;
    let b = Buffer.create 64 in
    let rec go () =
      if !i >= n then bad ();
      match s.[!i] with
      | '"' -> incr i
      | '\\' ->
          if !i + 1 >= n then bad ();
          let c = s.[!i + 1] in
          i := !i + 2;
          (match c with
          | 'n' -> Buffer.add_char b '\n' | 't' -> Buffer.add_char b '\t' | 'r' -> Buffer.add_char b '\r'
          | 'b' -> Buffer.add_char b '\b' | 'f' -> Buffer.add_char b '\012'
          | 'u' ->
              let c = hex4 () in
              let c =
                if c >= 0xd800 && c < 0xdc00 && !i + 6 <= n && s.[!i] = '\\' && s.[!i + 1] = 'u' then (
                  i := !i + 2;
                  let lo = hex4 () in
                  0x10000 + ((c - 0xd800) lsl 10) + (lo - 0xdc00))
                else c
              in
              utf8 b c
          | c -> Buffer.add_char b c);
          go ()
      | c -> Buffer.add_char b c; incr i; go ()
    in
    go (); Buffer.contents b
  in
  let rec value () =
    ws ();
    if !i >= n then bad ();
    match s.[!i] with
    | '{' ->
        incr i; ws ();
        if !i < n && s.[!i] = '}' then (incr i; Obj [])
        else
          let rec fields acc =
            ws ();
            if !i >= n || s.[!i] <> '"' then bad ();
            let k = str () in
            ws ();
            if !i >= n || s.[!i] <> ':' then bad ();
            incr i;
            let v = value () in
            ws ();
            if !i < n && s.[!i] = ',' then (incr i; fields ((k, v) :: acc))
            else if !i < n && s.[!i] = '}' then (incr i; Obj (List.rev ((k, v) :: acc)))
            else bad ()
          in
          fields []
    | '[' ->
        incr i; ws ();
        if !i < n && s.[!i] = ']' then (incr i; Arr [])
        else
          let rec items acc =
            let v = value () in
            ws ();
            if !i < n && s.[!i] = ',' then (incr i; items (v :: acc))
            else if !i < n && s.[!i] = ']' then (incr i; Arr (List.rev (v :: acc)))
            else bad ()
          in
          items []
    | '"' -> Str (str ())
    | 't' -> lit "true" (Bool true)
    | 'f' -> lit "false" (Bool false)
    | 'n' -> lit "null" Null
    | _ ->
        let st = !i in
        while !i < n && (match s.[!i] with '0' .. '9' | '-' | '+' | '.' | 'e' | 'E' -> true | _ -> false) do incr i done;
        (match float_of_string_opt (String.sub s st (!i - st)) with Some f -> Num f | None -> bad ())
  in
  let v = value () in
  ws ();
  if !i <> n then bad ();
  v

let quote s =
  let b = Buffer.create (String.length s + 16) in
  Buffer.add_char b '"';
  String.iter
    (fun c ->
      match c with
      | '"' -> Buffer.add_string b "\\\"" | '\\' -> Buffer.add_string b "\\\\"
      | '\n' -> Buffer.add_string b "\\n" | '\r' -> Buffer.add_string b "\\r" | '\t' -> Buffer.add_string b "\\t"
      | c when Char.code c < 0x20 -> Buffer.add_string b (Printf.sprintf "\\u%04x" (Char.code c))
      | c -> Buffer.add_char b c)
    s;
  Buffer.add_char b '"';
  Buffer.contents b

let obj fields = "{" ^ String.concat ", " (List.map (fun (k, v) -> quote k ^ ": " ^ quote v) fields) ^ "}"
let member k = function Obj l -> (match List.assoc_opt k l with Some v -> v | None -> Null) | _ -> Null
let text k j = match member k j with Str s -> s | Num f -> Printf.sprintf "%.0f" f | Bool b -> string_of_bool b | _ -> ""

