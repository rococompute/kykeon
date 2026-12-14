(* Exact b10edaf configuration body using actual public file/resolve APIs. *)
open Lwt.Infix
exception Failed of string
let failf fmt=Printf.ksprintf(fun text->raise(Failed text))fmt
let config_file=Pinbox.config_file
let read_file=Pinbox.read_file
let resolve=Pinbox.resolve
type inbox={host:string;addr:string;port:int;token:string}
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

