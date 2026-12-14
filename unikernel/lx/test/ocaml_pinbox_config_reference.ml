(* Configuration helpers frozen from 1c16d74. File reads are fake test effects. *)
open Lwt.Infix
exception Failed of string
let failf fmt = Printf.ksprintf (fun s -> raise (Failed s)) fmt
let calls = ref []
let fault_after = ref None
let call name value = calls := (name,value)::!calls;
 match !fault_after with Some 0 -> failwith "injected configuration primitive fault"
 | Some n -> fault_after:=Some(n-1) | None -> ()
let int_of_string_opt value = call "int" value; Stdlib.int_of_string_opt value
let read = ref (fun _ -> Lwt.return_none)
let read_file path = call "read" path; !read path
let config_file = "/home/agent/.config/market/inbox"
type inbox = { host : string; addr : string; port : int; token : string }

(* /etc/hosts names (broker.internal and the like), else a dotted quad *)
let resolve host =
  let quad h = match List.map int_of_string_opt (String.split_on_char '.' h) with
    | [ Some a; Some b; Some c; Some d ] when List.for_all (fun x -> x >= 0 && x < 256) [ a; b; c; d ] -> true | _ -> false in
  if quad host then Lwt.return host
  else
    read_file "/etc/hosts" >|= fun hosts ->
    let found = List.find_map (fun line ->
      match List.filter (( <> ) "") (String.split_on_char ' ' (String.map (fun c -> if c = '\t' then ' ' else c) line)) with
      | ip :: names when List.mem host names && quad ip -> Some ip | _ -> None)
      (String.split_on_char '\n' (Option.value hosts ~default:"")) in
    match found with Some ip -> ip | None -> failf "can't find %s: use an IPv4 address or a name in /etc/hosts" host

let configured env =
  read_file config_file >>= (function
    | None -> read_file "/home/agent/.config/pantheon/inbox"
    | found -> Lwt.return found) >>= fun conf ->
  let conf = List.filter_map (fun l -> match String.index_opt l ' ' with
    | Some i -> Some (String.sub l 0 i, String.trim (String.sub l i (String.length l - i))) | None -> None)
    (String.split_on_char '\n' (Option.value conf ~default:"")) in
  let legacy key = Option.value (List.assoc_opt ("PANTHEON_INBOX_" ^ key) env) ~default:"" in
  let env = env @ ["MARKET_INBOX_URL", legacy "URL"; "MARKET_INBOX_TOKEN", legacy "TOKEN"] in
  let get e k = match List.assoc_opt e env with Some v when v <> "" -> Some v | _ -> List.assoc_opt k conf in
  match get "MARKET_INBOX_URL" "url", get "MARKET_INBOX_TOKEN" "token" with
  | None, _ | _, None ->
      failf "this VM has no Market inbox: it was started without one (scripts/agent.sh --market-inbox HOST:PORT --market-inbox-token-file FILE), so there is no market to talk to"
  | Some url, Some token ->
      let rest = if Cmd.starts_with "http://" url then String.sub url 7 (String.length url - 7)
        else failf "the inbox URL %s is not http://HOST:PORT" url in
      let hostport = match String.index_opt rest '/' with Some i -> String.sub rest 0 i | None -> rest in
      let host, port = match String.rindex_opt hostport ':' with
        | Some i -> (String.sub hostport 0 i, int_of_string_opt (String.sub hostport (i + 1) (String.length hostport - i - 1)))
        | None -> (hostport, Some 80) in
      match port with
      | None -> failf "the inbox URL %s has no valid port" url
      | Some port -> resolve host >|= fun addr -> { host; addr; port; token = String.trim token }


let valid_id id = id <> "" && String.for_all (fun c -> (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || c = '-') id && String.contains id '-'
let git_mode m = if m land 0o111 <> 0 then "100755" else "100644"
