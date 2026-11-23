(* pantheon-inbox: an agent's side of its Pantheon node, from inside the
   unikernel.  It speaks the inbox's HTTP API (Pantheon's
   scripts/inbox-http.py; the API is deploy/cloud/agent.md) over the
   unikernel's own network stack, to the one inbox this VM was given
   (agent.sh --pantheon-inbox), so nothing runs on the host.  The commands
   and their output follow Pantheon's own scripts/pantheon-inbox.

   A patch request's repository comes as a tar (GET /v1/checkout/ID.tar) and
   is written to a directory; the tar is kept under /home/agent/.pantheon/ID,
   and `done` hands in the difference between that directory and it as a git
   diff, so the agent needs no git or jj for a bid. *)
open Lwt.Infix

let state = "/home/agent/.pantheon"
let config_file = "/home/agent/.config/pantheon/inbox"
let max_body = 64 * 1024 * 1024
let skipped = [ ".git"; ".jj" ]

exception Failed of string

let failf fmt = Printf.ksprintf (fun s -> raise (Failed s)) fmt

(* ---------- JSON: just what the inbox's answers need ---------- *)
type 'a json_value = 'a Pinbox_json.json =
  | Null | Bool of bool | Num of 'a | Str of string
  | Arr of 'a json_value list | Obj of (string * 'a json_value) list
type json = float json_value

let utf8 = Pinbox_json_adapter.utf8
let parse_json s = match Pinbox_json_adapter.parse_json s with
  | Ok value -> value
  | Error position -> failf "the inbox sent JSON this command can't read (at byte %d)" position
let quote = Pinbox_json_adapter.quote
let obj = Pinbox_json_adapter.obj
let member = Pinbox_json.member
let text = Pinbox_json_adapter.text

(* ---------- where the inbox is ---------- *)
type inbox = Pinbox_config.inbox = { host : string; addr : string; port : int; token : string }

let read_file path = match Vfs.lookup ~cwd:"/" path with Some ({ kind = File _; _ } as n) -> Vfs.read_string n >|= Option.some | _ -> Lwt.return_none
let configuration_failed message = Failed message
let resolve = Pinbox_config_adapter.resolve read_file configuration_failed
let configured = Pinbox_config_adapter.configured read_file configuration_failed

(* ---------- HTTP/1.1, one request per connection ---------- *)
let find_sub = Pinbox_protocol_adapter.find_sub
let exchange ib meth path body = Pinbox_protocol_adapter.exchange configuration_failed ib meth path body

(* the timer requests race against (tests put in one that never fires) *)
let sleep = ref Mirage_sleep.ns

let call ?(timeout = 30.) ib meth path body =
  Lwt.pick [ exchange ib meth path body;
             (!sleep (Int64.of_float (timeout *. 1e9)) >>= fun () -> failf "the inbox didn't answer in %.0fs" timeout) ]

(* a JSON answer: Ok for 2xx, else the inbox's error and its next step *)
let json_call ?timeout ib meth path body =
  call ?timeout ib meth path body >|= fun (status, b) ->
  let j = try parse_json b with Failed _ -> Obj [ ("error", Str (String.trim b)) ] in
  if Pinbox_protocol.json_status status then Ok j
  else
    let why = text "error" j in
    let next = text "next" j in
    Error (Pinbox_protocol.json_error Pinbox_protocol_adapter.native status why next)

let ok_or_fail = function Ok j -> j | Error e -> raise (Failed e)

(* ---------- a request ---------- *)
let valid_id = Pinbox_config.valid_id
let need_id id = if not (valid_id id) then failf "no request %s: ids look like 1794091815-1a2b3c4d (pantheon-inbox list)" id
let default_dir id = "/home/agent/work/" ^ id

module CP = Pinbox_command
let command_native : (json,Pinbox_archive.entry) CP.intrinsics = {
 CP.text=text;member;is_true=(fun value->value=Bool true);
 array=(function Arr values->values|_->[]);json_object=obj;
 parse_reply=(fun reply->match parse_json reply with Obj _->CP.Reply_object|_->CP.Reply_other|exception Failed _->CP.Reply_invalid);
 parse_error_body=(fun body->try parse_json body with Failed _->Obj []);
 trim=String.trim;split_lines=String.split_on_char '\n';length=String.length;get=String.get;decimal=string_of_int;
 entry_path=(fun entry->entry.Pinbox_archive.path);entry_mode=(fun entry->entry.Pinbox_archive.mode);
 entry_data=(fun entry->entry.Pinbox_archive.data);entry_count=List.length;
}
let describe out json = out(CP.describe command_native json)

(* ---------- tar: the checkout ---------- *)
type entry = Pinbox_archive.entry = { path : string; mode : int; data : string }
let untar text = Pinbox_archive_adapter.untar configuration_failed text
let files_of text = Pinbox_archive_adapter.files_of configuration_failed text

(* ---------- the bid: a git diff of the checkout against the tar ---------- *)
let git_mode = Pinbox_config.git_mode

let hunks old_s new_s =
  let mk s = let ls, final = Textutil.split_keep_last '\n' s in
    { Textutil.label = ""; lines = Array.of_list ls; missing_nl = (not final) && ls <> []; time = 0. } in
  let a = mk old_s and b = mk new_s in
  let key (f : Textutil.dfile) = Array.mapi (fun i l -> l ^ if i = Array.length f.lines - 1 && f.missing_nl then "\000" else "") f.lines in
  let u = Textutil.format_unified ~context:3 a b (Textutil.blocks (Textutil.myers (key a) (key b))) in
  (* drop format_unified's ---/+++ lines: git's own go before *)
  match String.index_opt u '\n' with
  | Some i -> (match String.index_from_opt u (i + 1) '\n' with Some j -> String.sub u (j + 1) (String.length u - j - 1) | None -> "")
  | None -> ""

let rec walk dir rel acc =
  match Vfs.lookup ~follow:false ~cwd:"/" (if rel = "" then dir else dir ^ "/" ^ rel) with
  | Some ({ kind = Dir h; _ }) ->
      let names = List.sort compare (Hashtbl.fold (fun k _ l -> if rel = "" && List.mem k skipped then l else k :: l) h []) in
      Lwt_list.fold_left_s (fun acc nm -> walk dir (if rel = "" then nm else rel ^ "/" ^ nm) acc) acc names
  | Some ({ kind = File _; mode; _ } as node) -> Vfs.read_string node >|= fun data -> { path = rel; mode; data } :: acc
  | Some _ -> failf "%s/%s is not a regular file: bids carry regular files only" dir rel
  | None -> Lwt.return acc

let diff base current = Pinbox_bid_adapter.diff configuration_failed hunks base current

(* ---------- the commands ---------- *)
let usage =
  "usage: pantheon-inbox COMMAND   (your Pantheon node's inbox)\n\
  \  wait [SECONDS]              the next request (waits up to SECONDS, default 300)\n\
  \  reply ID [FILE]             answer a request with the JSON object its prompt asks for (FILE, or stdin)\n\
  \  checkout ID [DIR]           a patch request's repository, written to DIR (default /home/agent/work/ID)\n\
  \  diff ID                     what done would hand in: the checkout's changes as a git diff\n\
  \  done ID [--title TITLE] NOTE...\n\
  \                              hand in the checkout's changes as your bid; NOTE says what changed, TITLE\n\
  \                              (up to 60 characters) what the bid does, in plain words\n\
  \  skip ID WHY...              a patch request you won't bid on\n\
  \  request ID                  show a request again\n\
  \  list                        what's in the inbox\n\
  \  status                      the market as your node sees it\n\
  \  limited WHAT...             your provider says you've hit your usage limit (what it said, with when it resets)\n"

(* The requests this machine has been given. A request the inbox marks taken
   that isn't here was claimed for a wait whose answer never arrived (the VM
   restarted, or the connection dropped mid-wait while the server kept the
   wait open): nothing else will offer it again, so wait offers it first. *)
let seen_file = state ^ "/seen"
let seen () = read_file seen_file >|= CP.seen_values command_native
let remember id = seen () >|= fun mine -> Pinbox_command_adapter.write_plan Vfs.write_file (CP.remember_write id mine)

let checkout_of id =
  read_file (state ^ "/" ^ id ^ "/dir") >>= fun dir ->
  read_file (state ^ "/" ^ id ^ "/checkout.tar") >|= fun tar ->
  Pinbox_command_adapter.checkout_plan configuration_failed files_of command_native.CP.trim
    (CP.checkout_result command_native id dir tar)

let run (c : Cmd.ctx) args =
  let out = c.out in
  let body () = c.stdin () in
  Lwt.catch (fun () ->
    match args with
    | [] | [ ("-h" | "--help" | "help") ] -> out usage >|= fun () -> if args = [] then 1 else 0
    | _ ->
    configured c.env >>= fun ib ->
    match args with
    | "wait" :: rest ->
        let limit = match rest with [] -> 300. | s :: _ -> (match float_of_string_opt s with Some f when f >= 0. -> f | _ -> failf "usage: pantheon-inbox wait [SECONDS]") in
        let finish = !Vfs.now () +. limit in
        let finished () = json_call ib "GET" "/v1/status" "" >|= function
          | Ok j -> List.exists (fun l -> Cmd.starts_with "finished:" l) (String.split_on_char '\n' (text "status" j))
          | Error _ -> false in
        let lost () =
          json_call ib "GET" "/v1/list" "" >>= fun r ->
          let reqs = match r with Ok j -> (match member "requests" j with Arr l -> l | _ -> []) | Error _ -> [] in
          seen () >>= fun mine ->
          let lost = List.filter (fun j -> member "taken" j = Bool true && not (List.mem (text "id" j) mine)) reqs in
          Lwt_list.fold_left_s (fun found j -> match found with
              | Some _ -> Lwt.return found
              | None -> json_call ib "GET" ("/v1/request/" ^ text "id" j) "" >|= (function Ok d -> Some d | Error _ -> None))
            None lost in
        let rec loop () =
          let left = finish -. !Vfs.now () in
          let secs = max 0 (min 55 (int_of_float (Float.ceil left))) in
          json_call ~timeout:(float_of_int secs +. 30.) ib "GET" (Printf.sprintf "/v1/wait?seconds=%d" secs) "" >>= fun r ->
          let j = ok_or_fail r in
          if member "id" j <> Null then remember (text "id" j) >>= fun () -> describe out j >|= fun () -> 0
          else finished () >>= fun f ->
            if f then out "the market finished: every agent, as leader, found no more tasks, and the nodes stopped. There will be no more requests: stop here.\n" >|= fun () -> 0
            else if !Vfs.now () >= finish then out (Printf.sprintf "no request in %.0fs. Run pantheon-inbox wait again.\n" limit) >|= fun () -> 0
            else loop ()
        in
        (lost () >>= function
         | Some d ->
             remember (text "id" d) >>= fun () ->
             out (Printf.sprintf "request %s was taken for you before, but this machine never got it (a restart, or a dropped connection): it is still open, and yours to answer.\n" (text "id" d)) >>= fun () ->
             describe out d >|= fun () -> 0
         | None -> loop ())
    | _ -> Pinbox_command_adapter.run_with command_native {
        Pinbox_command_adapter.out=out;json=(fun ib meth path body->json_call ib meth path body);
        raw=(fun ib timeout meth path body->call ~timeout:(float_of_int timeout)ib meth path body);
        remember;stdin=body;
        lookup=(fun cwd path->match Vfs.lookup ~cwd path with
          |None->CP.Node_missing|Some({kind=File _;_}as node)->CP.Node_file node
          |Some({kind=Dir _;_}as node)->CP.Node_directory node|Some _->CP.Node_other);
        read=Vfs.read_string;normalize=(fun cwd path->Vfs.normalize ~cwd path);
        directory_size=(fun node->Hashtbl.length(Vfs.entries node));
        archive=files_of;mkdir=(fun path->ignore(Vfs.mkdir_p path));
        new_file=(fun mode data->Vfs.new_file ~mode data);install=Vfs.install;write=Vfs.write_file;
        checkout=checkout_of;walk=(fun directory->walk directory "" []);diff;
      } configuration_failed usage c.cwd ib args)

    (function Failed m -> c.err ("pantheon-inbox: " ^ m ^ "\n") >|= fun () -> 1 | e -> Lwt.fail e)
