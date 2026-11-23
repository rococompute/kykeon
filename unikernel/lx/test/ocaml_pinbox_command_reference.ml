(* Original command implementation with primitive effect/fault instrumentation. *)
exception Primitive_fault of string
let events = ref []
let fault = ref None
let serial = ref 0
let delayed = ref false
let reset ?at ?(async=false) () = events:=[];fault:=at;serial:=0;delayed:=async
let emit name args=events:=(name,args)::!events;let i= !serial in incr serial;
 if !fault=Some i then raise(Primitive_fault name)
module Vfs=struct include Vfs
 let lookup ?(follow=true) ~cwd path=emit "lookup"[string_of_bool follow;cwd;path];Vfs.lookup ~follow ~cwd path
 let read_string node=emit "read"[string_of_int node.Vfs.ino];let read=Vfs.read_string node in
  if !delayed then Lwt.bind(Lwt.pause())(fun()->read)else read
 let normalize ~cwd path=emit "normalize"[cwd;path];Vfs.normalize ~cwd path
 let mkdir_p path=emit "mkdir"[path];Vfs.mkdir_p path
 let new_file ?(mode=0o644) data=emit "newfile"[string_of_int mode;data];Vfs.new_file ~mode data
 let install path node=emit "install"[path;string_of_int node.Vfs.ino];Vfs.install path node
 let write_file path data=emit "writefile"[path;data];Vfs.write_file path data
end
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
let find_sub s sub from =
  let n = String.length s and m = String.length sub in
  let rec go i = if i + m > n then None else if String.sub s i m = sub then Some i else go (i + 1) in
  go from

let exchange ib meth path body =
  if not (!Net.allowed ib.addr ib.port) then failf "%s:%d is outside this VM's egress allow-list" ib.addr ib.port;
  let stack = match !Net.stack with Some s -> s | None -> failf "this VM has no network" in
  stack.Net.connect ib.addr ib.port >>= function
  | Error e -> failf "can't reach the inbox at %s:%d: %s" ib.addr ib.port e
  | Ok flow ->
      Lwt.finalize
        (fun () ->
          let req = Printf.sprintf "%s %s HTTP/1.1\r\nHost: %s:%d\r\nAuthorization: Bearer %s\r\nUser-Agent: kykeon-pantheon-inbox\r\nAccept: */*\r\nConnection: close\r\n%sContent-Length: %d\r\n\r\n%s"
              meth path ib.host ib.port ib.token (if body = "" then "" else "Content-Type: application/json\r\n") (String.length body) body in
          flow.Net.write req >>= function
          | Error e -> failf "the inbox connection failed: %s" e
          | Ok () ->
              let buf = Buffer.create 4096 in
              (* the body's length, once the headers are in *)
              let expected () = match find_sub (Buffer.contents buf) "\r\n\r\n" 0 with
                | None -> None
                | Some h ->
                    let head = String.lowercase_ascii (String.sub (Buffer.contents buf) 0 h) in
                    List.find_map (fun l -> if Cmd.starts_with "content-length:" l then int_of_string_opt (String.trim (String.sub l 15 (String.length l - 15))) |> Option.map (fun n -> h + 4 + n) else None)
                      (String.split_on_char '\n' (String.concat "" (String.split_on_char '\r' head))) in
              let rec read () =
                match expected () with
                | Some total when Buffer.length buf >= total -> Lwt.return_unit
                | _ -> flow.Net.read () >>= function
                    | `Data d -> if Buffer.length buf + String.length d > max_body then failf "the inbox's answer is over %d bytes" max_body;
                        Buffer.add_string buf d; read ()
                    | `Eof -> Lwt.return_unit
                    | `Error e -> failf "the inbox connection failed: %s" e in
              read () >|= fun () ->
              let r = Buffer.contents buf in
              match find_sub r "\r\n\r\n" 0 with
              | None -> failf "the inbox's answer was cut short"
              | Some h ->
                  let status = match String.split_on_char ' ' (String.sub r 0 (min h (String.length r))) with
                    | _ :: code :: _ -> Option.value (int_of_string_opt code) ~default:0 | _ -> 0 in
                  let total = match expected () with Some t -> min t (String.length r) | None -> String.length r in
                  (status, String.sub r (h + 4) (total - h - 4)))
        flow.Net.close

(* the timer requests race against (tests put in one that never fires) *)
let sleep = ref Mirage_sleep.ns

let call ?(timeout = 30.) ib meth path body =
  Lwt.pick [ exchange ib meth path body;
             (!sleep (Int64.of_float (timeout *. 1e9)) >>= fun () -> failf "the inbox didn't answer in %.0fs" timeout) ]

(* a JSON answer: Ok for 2xx, else the inbox's error and its next step *)
let json_call ?timeout ib meth path body =
  call ?timeout ib meth path body >|= fun (status, b) ->
  let j = try parse_json b with Failed _ -> Obj [ ("error", Str (String.trim b)) ] in
  if status >= 200 && status < 300 then Ok j
  else
    let why = match text "error" j with "" -> Printf.sprintf "the inbox answered %d" status | e -> e in
    Error (why ^ match text "next" j with "" -> "" | n -> "\nnext: " ^ n)

let ok_or_fail = function Ok j -> j | Error e -> raise (Failed e)

(* ---------- a request ---------- *)
let valid_id = Pinbox_config.valid_id
let need_id id = if not (valid_id id) then failf "no request %s: ids look like 1794091815-1a2b3c4d (pantheon-inbox list)" id
let default_dir id = "/home/agent/work/" ^ id

let describe (out : string -> unit Lwt.t) j =
  let id = text "id" j and kind = text "kind" j in
  let howto = if kind = "patch" then
      Printf.sprintf "get the repository: pantheon-inbox checkout %s   (into %s; edit the files there, then: pantheon-inbox done %s \"one line on what you changed\", or pantheon-inbox skip %s WHY)\n" id (default_dir id) id id
    else Printf.sprintf "answer with the JSON object the prompt asks for: pantheon-inbox reply %s < FILE   (or: echo '{...}' | pantheon-inbox reply %s)\n" id id in
  out (Printf.sprintf "request %s: %s, %ss left to answer\n%sprompt:\n%s%s" id kind (text "seconds_left" j) howto (text "prompt" j)
         (let p = text "prompt" j in if p = "" || p.[String.length p - 1] = '\n' then "" else "\n"))

(* ---------- tar: the checkout ---------- *)
type entry = { path : string; mode : int; data : string }

let untar s =
  let n = String.length s in
  let field off len = let f = String.sub s off len in match String.index_opt f '\000' with Some i -> String.sub f 0 i | None -> f in
  let octal off len = match int_of_string_opt ("0o" ^ String.trim (field off len)) with Some v -> v | None -> 0 in
  let pax data = (* "LEN key=value\n" records: the path *)
    let rec go i acc = if i >= String.length data then acc else
      match String.index_from_opt data i ' ' with
      | None -> acc
      | Some sp -> (match int_of_string_opt (String.sub data i (sp - i)) with
          | Some len when len > 0 && i + len <= String.length data ->
              let rec_ = String.sub data (sp + 1) (i + len - sp - 2) in
              let acc = if Cmd.starts_with "path=" rec_ then Some (String.sub rec_ 5 (String.length rec_ - 5)) else acc in
              go (i + len) acc
          | _ -> acc) in
    go 0 None in
  let rec go off long acc =
    if off + 512 > n || String.sub s off 512 = String.make 512 '\000' then List.rev acc
    else
      let size = octal (off + 124) 12 and typ = s.[off + 156] in
      if off + 512 + size > n then failf "the checkout tar is cut short";
      let data = String.sub s (off + 512) size in
      let next = off + 512 + ((size + 511) / 512 * 512) in
      let prefix = if String.sub s (off + 257) 5 = "ustar" then field (off + 345) 155 else "" in
      let name = match long with Some p -> p | None -> if prefix = "" then field off 100 else prefix ^ "/" ^ field off 100 in
      match typ with
      | 'x' -> go next (pax data) acc
      | 'L' -> go next (Some (field (off + 512) size)) acc
      | 'g' -> go next long acc
      | '0' | '\000' | '7' -> go next None ({ path = name; mode = octal (off + 100) 8; data } :: acc)
      | _ -> go next None acc (* directories (made as needed), and links: bids carry regular files only *)
  in
  go 0 None []

(* the paths under checkout/, checked: no absolute paths, no "..", no VCS state *)
let files_of tar =
  List.filter_map (fun e ->
      let p = if Cmd.starts_with "checkout/" e.path then String.sub e.path 9 (String.length e.path - 9) else e.path in
      let parts = String.split_on_char '/' p in
      if p = "" || p.[0] = '/' || List.mem ".." parts then failf "the checkout has an unsafe path: %s" e.path;
      if List.mem (List.hd parts) skipped then None else Some { e with path = p })
    (untar tar)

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

let diff base current =
  let paths = List.sort_uniq compare (List.map (fun e -> e.path) base @ List.map (fun e -> e.path) current) in
  let find l p = List.find_opt (fun e -> e.path = p) l in
  String.concat ""
    (List.filter_map (fun p ->
         if String.exists (fun c -> c = '\t' || c = '\n' || c = '"' || c = '\\') p then failf "%s: bids can't carry a path with tabs, newlines, quotes or backslashes" p;
         let text_only e = if String.contains e.data '\000' then failf "%s is binary: bids carry text files" p in
         let head = Printf.sprintf "diff --git a/%s b/%s\n" p p in
         match find base p, find current p with
         | Some o, Some n ->
             text_only n;
             let modes = if git_mode o.mode <> git_mode n.mode then Printf.sprintf "old mode %s\nnew mode %s\n" (git_mode o.mode) (git_mode n.mode) else "" in
             let body = if o.data = n.data then "" else Printf.sprintf "--- a/%s\n+++ b/%s\n%s" p p (hunks o.data n.data) in
             if modes = "" && body = "" then None else Some (head ^ modes ^ body)
         | None, Some n ->
             text_only n;
             Some (head ^ Printf.sprintf "new file mode %s\n" (git_mode n.mode) ^ if n.data = "" then "" else Printf.sprintf "--- /dev/null\n+++ b/%s\n%s" p (hunks "" n.data))
         | Some o, None ->
             Some (head ^ Printf.sprintf "deleted file mode %s\n" (git_mode o.mode) ^ if o.data = "" then "" else Printf.sprintf "--- a/%s\n+++ /dev/null\n%s" p (hunks o.data ""))
         | None, None -> None)
       paths)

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
let seen () = read_file seen_file >|= fun s -> String.split_on_char '\n' (Option.value s ~default:"")
let remember id = seen () >|= fun l -> if not (List.mem id l) then Vfs.write_file seen_file (String.concat "\n" (List.filter (( <> ) "") l @ [ id ]) ^ "\n")

let checkout_of id =
  read_file (state ^ "/" ^ id ^ "/dir") >>= fun dir ->
  read_file (state ^ "/" ^ id ^ "/checkout.tar") >|= fun tar ->
  match dir, tar with
  | Some d, Some t -> (String.trim d, files_of t)
  | _ -> failf "request %s has no checkout here: run pantheon-inbox checkout %s first" id id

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
    | [ "request"; id ] -> need_id id; json_call ib "GET" ("/v1/request/" ^ id) "" >>= fun r -> let j = ok_or_fail r in remember id >>= fun () -> describe out j >|= fun () -> 0
    | [ "list" ] ->
        json_call ib "GET" "/v1/list" "" >>= fun r ->
        let reqs = match member "requests" (ok_or_fail r) with Arr l -> l | _ -> [] in
        out (String.concat "" (List.map (fun j -> Printf.sprintf "%s %s %ss left%s\n" (text "id" j) (text "kind" j) (text "seconds_left" j)
                                            (if member "taken" j = Bool true then ", taken" else "")) reqs)) >|= fun () -> 0
    | [ "status" ] -> json_call ib "GET" "/v1/status" "" >>= fun r -> out (text "status" (ok_or_fail r)) >|= fun () -> 0
    | "reply" :: id :: file ->
        need_id id;
        (match file with
         | [] -> body ()
         | [ f ] -> (match Vfs.lookup ~cwd:c.cwd f with Some ({ kind = File _; _ } as n) -> Vfs.read_string n | _ -> failf "no file %s" f)
         | _ -> failf "usage: pantheon-inbox reply ID [FILE]") >>= fun reply ->
        if String.trim reply = "" then failf "the reply was empty: pipe in the JSON object (echo '{...}' | pantheon-inbox reply %s)" id;
        (match parse_json reply with Obj _ -> () | _ -> failf "the reply must be one JSON object, the one the prompt asks for" | exception Failed _ -> failf "the reply is not valid JSON: send the one JSON object the prompt asks for, and nothing else");
        json_call ib "POST" ("/v1/reply/" ^ id) reply >>= fun r -> ignore (ok_or_fail r);
        out (Printf.sprintf "answered %s. Next: pantheon-inbox wait\n" id) >|= fun () -> 0
    | "checkout" :: id :: rest ->
        need_id id;
        let dir = Vfs.normalize ~cwd:c.cwd (match rest with [] -> default_dir id | [ d ] -> d | _ -> failf "usage: pantheon-inbox checkout ID [DIR]") in
        (match Vfs.lookup ~cwd:"/" dir with
         | Some { kind = Dir h; _ } when Hashtbl.length h > 0 -> failf "%s is not empty: edit the checkout there, or remove it (rm -r %s) to start over" dir dir
         | Some { kind = Dir _; _ } | None -> ()
         | Some _ -> failf "%s is not a directory" dir);
        call ~timeout:120. ib "GET" ("/v1/checkout/" ^ id ^ ".tar") "" >>= fun (status, tar) ->
        if status <> 200 then begin
          let j = try parse_json tar with Failed _ -> Obj [] in
          failf "%s%s" (match text "error" j with "" -> Printf.sprintf "the inbox answered %d for the checkout" status | e -> e)
            (match text "next" j with "" -> "" | n -> "\nnext: " ^ n)
        end;
        let files = files_of tar in
        ignore (Vfs.mkdir_p dir);
        List.iter (fun e -> Vfs.install (dir ^ "/" ^ e.path) (Vfs.new_file ~mode:(if e.mode land 0o111 <> 0 then 0o755 else 0o644) e.data)) files;
        Vfs.write_file (state ^ "/" ^ id ^ "/checkout.tar") tar;
        Vfs.write_file (state ^ "/" ^ id ^ "/dir") (dir ^ "\n");
        out (Printf.sprintf "checked out %s: %d files in %s. Edit them there, then: pantheon-inbox done %s \"one line on what you changed\"\n" id (List.length files) dir id) >|= fun () -> 0
    | [ "diff"; id ] ->
        need_id id;
        checkout_of id >>= fun (dir, base) -> walk dir "" [] >>= fun cur ->
        out (diff base (List.rev cur)) >|= fun () -> 0
    | "done" :: id :: rest ->
        need_id id;
        let title, note = match rest with "--title" :: t :: note -> (String.concat " " (String.split_on_char '\n' t), note) | note -> ("", note) in
        let note = String.trim (String.concat " " note) in
        if note = "" then failf "usage: pantheon-inbox done ID [--title TITLE] NOTE...   (NOTE: one line on what you changed)";
        checkout_of id >>= fun (dir, base) -> walk dir "" [] >>= fun cur ->
        let d = diff base (List.rev cur) in
        if d = "" then failf "%s has no changes: edit the files there first, or pantheon-inbox skip %s WHY" dir id;
        json_call ib "POST" ("/v1/done/" ^ id) (obj [ ("note", note); ("title", title); ("diff", d) ]) >>= fun r -> ignore (ok_or_fail r);
        out (Printf.sprintf "handed in %s: your node turns it into your bid. Next: pantheon-inbox wait\n" id) >|= fun () -> 0
    | "skip" :: id :: why when why <> [] ->
        need_id id;
        json_call ib "POST" ("/v1/skip/" ^ id) (obj [ ("why", String.concat " " why) ]) >>= fun r -> ignore (ok_or_fail r);
        out (Printf.sprintf "skipped %s: your node bids nothing for it. Next: pantheon-inbox wait\n" id) >|= fun () -> 0
    | "limited" :: what when what <> [] ->
        json_call ib "POST" "/v1/limited" (String.concat " " what) >>= fun r -> ignore (ok_or_fail r);
        out "told your node: it holds its requests until the limit should have reset, then asks again. Stop until then.\n" >|= fun () -> 0
    | _ -> failf "%s" (String.trim usage))
    (function Failed m -> c.err ("pantheon-inbox: " ^ m ^ "\n") >|= fun () -> 1 | e -> Lwt.fail e)

let run_configured (c:Cmd.ctx) ib args =
 let out=c.out in let body ()=c.stdin()in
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
    | [ "request"; id ] -> need_id id; json_call ib "GET" ("/v1/request/" ^ id) "" >>= fun r -> let j = ok_or_fail r in remember id >>= fun () -> describe out j >|= fun () -> 0
    | [ "list" ] ->
        json_call ib "GET" "/v1/list" "" >>= fun r ->
        let reqs = match member "requests" (ok_or_fail r) with Arr l -> l | _ -> [] in
        out (String.concat "" (List.map (fun j -> Printf.sprintf "%s %s %ss left%s\n" (text "id" j) (text "kind" j) (text "seconds_left" j)
                                            (if member "taken" j = Bool true then ", taken" else "")) reqs)) >|= fun () -> 0
    | [ "status" ] -> json_call ib "GET" "/v1/status" "" >>= fun r -> out (text "status" (ok_or_fail r)) >|= fun () -> 0
    | "reply" :: id :: file ->
        need_id id;
        (match file with
         | [] -> body ()
         | [ f ] -> (match Vfs.lookup ~cwd:c.cwd f with Some ({ kind = File _; _ } as n) -> Vfs.read_string n | _ -> failf "no file %s" f)
         | _ -> failf "usage: pantheon-inbox reply ID [FILE]") >>= fun reply ->
        if String.trim reply = "" then failf "the reply was empty: pipe in the JSON object (echo '{...}' | pantheon-inbox reply %s)" id;
        (match parse_json reply with Obj _ -> () | _ -> failf "the reply must be one JSON object, the one the prompt asks for" | exception Failed _ -> failf "the reply is not valid JSON: send the one JSON object the prompt asks for, and nothing else");
        json_call ib "POST" ("/v1/reply/" ^ id) reply >>= fun r -> ignore (ok_or_fail r);
        out (Printf.sprintf "answered %s. Next: pantheon-inbox wait\n" id) >|= fun () -> 0
    | "checkout" :: id :: rest ->
        need_id id;
        let dir = Vfs.normalize ~cwd:c.cwd (match rest with [] -> default_dir id | [ d ] -> d | _ -> failf "usage: pantheon-inbox checkout ID [DIR]") in
        (match Vfs.lookup ~cwd:"/" dir with
         | Some { kind = Dir h; _ } when Hashtbl.length h > 0 -> failf "%s is not empty: edit the checkout there, or remove it (rm -r %s) to start over" dir dir
         | Some { kind = Dir _; _ } | None -> ()
         | Some _ -> failf "%s is not a directory" dir);
        call ~timeout:120. ib "GET" ("/v1/checkout/" ^ id ^ ".tar") "" >>= fun (status, tar) ->
        if status <> 200 then begin
          let j = try parse_json tar with Failed _ -> Obj [] in
          failf "%s%s" (match text "error" j with "" -> Printf.sprintf "the inbox answered %d for the checkout" status | e -> e)
            (match text "next" j with "" -> "" | n -> "\nnext: " ^ n)
        end;
        let files = files_of tar in
        ignore (Vfs.mkdir_p dir);
        List.iter (fun e -> Vfs.install (dir ^ "/" ^ e.path) (Vfs.new_file ~mode:(if e.mode land 0o111 <> 0 then 0o755 else 0o644) e.data)) files;
        Vfs.write_file (state ^ "/" ^ id ^ "/checkout.tar") tar;
        Vfs.write_file (state ^ "/" ^ id ^ "/dir") (dir ^ "\n");
        out (Printf.sprintf "checked out %s: %d files in %s. Edit them there, then: pantheon-inbox done %s \"one line on what you changed\"\n" id (List.length files) dir id) >|= fun () -> 0
    | [ "diff"; id ] ->
        need_id id;
        checkout_of id >>= fun (dir, base) -> walk dir "" [] >>= fun cur ->
        out (diff base (List.rev cur)) >|= fun () -> 0
    | "done" :: id :: rest ->
        need_id id;
        let title, note = match rest with "--title" :: t :: note -> (String.concat " " (String.split_on_char '\n' t), note) | note -> ("", note) in
        let note = String.trim (String.concat " " note) in
        if note = "" then failf "usage: pantheon-inbox done ID [--title TITLE] NOTE...   (NOTE: one line on what you changed)";
        checkout_of id >>= fun (dir, base) -> walk dir "" [] >>= fun cur ->
        let d = diff base (List.rev cur) in
        if d = "" then failf "%s has no changes: edit the files there first, or pantheon-inbox skip %s WHY" dir id;
        json_call ib "POST" ("/v1/done/" ^ id) (obj [ ("note", note); ("title", title); ("diff", d) ]) >>= fun r -> ignore (ok_or_fail r);
        out (Printf.sprintf "handed in %s: your node turns it into your bid. Next: pantheon-inbox wait\n" id) >|= fun () -> 0
    | "skip" :: id :: why when why <> [] ->
        need_id id;
        json_call ib "POST" ("/v1/skip/" ^ id) (obj [ ("why", String.concat " " why) ]) >>= fun r -> ignore (ok_or_fail r);
        out (Printf.sprintf "skipped %s: your node bids nothing for it. Next: pantheon-inbox wait\n" id) >|= fun () -> 0
    | "limited" :: what when what <> [] ->
        json_call ib "POST" "/v1/limited" (String.concat " " what) >>= fun r -> ignore (ok_or_fail r);
        out "told your node: it holds its requests until the limit should have reset, then asks again. Stop until then.\n" >|= fun () -> 0
    | _ -> failf "%s" (String.trim usage)
