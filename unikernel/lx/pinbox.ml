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

let state = Pinbox_command.state
let config_file = Pinbox_config.config_file
let max_body = Pinbox_protocol.max_body
let skipped = Pinbox_walk.skipped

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
  | Error position -> raise(Failed(Pinbox_protocol.json_parse_error string_of_int position))
let quote = Pinbox_json_adapter.quote
let obj = Pinbox_json_adapter.obj
let member = Pinbox_json.member
let text = Pinbox_json_adapter.text

(* ---------- where the inbox is ---------- *)
type inbox = Pinbox_config.inbox = { host : string; addr : string; port : int; token : string }

let read_file = Pinbox_command_adapter.read_file_with Pinbox_command_adapter.lookup Vfs.read_string
let configuration_failed message = Failed message
let resolve = Pinbox_config_adapter.resolve read_file configuration_failed
let configured = Pinbox_config_adapter.configured read_file configuration_failed

(* ---------- HTTP/1.1, one request per connection ---------- *)
let protocol_native : Buffer.t Pinbox_protocol.intrinsics = {
  native_length = String.length; native_get = String.get; native_sub = String.sub;
  native_parse = int_of_string_opt; native_code = Char.code; native_chr = Char.chr;
  native_decimal = string_of_int; native_buffer = Buffer.create;
  native_append = Pinbox_protocol.append_buffer;
  native_byte = Pinbox_protocol.append_byte;
  native_contents = Buffer.contents; native_size = Buffer.length;
  native_clear = Pinbox_protocol.reset_buffer;
}

let protocol_operations = Pinbox_protocol.network_operations ()
let find_sub = Pinbox_protocol.find_sub protocol_native
let exchange (ib : inbox) meth path body =
  Pinbox_protocol.exchange_with protocol_native protocol_operations configuration_failed
    ib.addr ib.host ib.port ib.token meth path body

(* the timer requests race against (tests put in one that never fires) *)
let sleep = ref Mirage_sleep.ns

let timer_native : (float, int64) Pinbox_protocol.race_intrinsics = {
  native_duration = (fun timeout -> Int64.of_float (timeout *. 1e9));
  native_timeout_format = Printf.sprintf "%.0f";
}

let call ?(timeout = 30.) ib meth path body =
  Pinbox_protocol.call_with timer_native {
    Pinbox_protocol.sleep = (fun duration -> !sleep duration);
    start_exchange = (fun () -> exchange ib meth path body);
  } configuration_failed Lwt.pick timeout

(* a JSON answer: Ok for 2xx, else the inbox's error and its next step *)
let reply_native : json Pinbox_protocol.reply_intrinsics = {
 Pinbox_protocol.native_reply_decode=(fun body->try Some(parse_json body)with Failed _->None);
 native_reply_error=(fun message->Obj["error",Str message]);native_reply_trim=String.trim;
 native_reply_text=text;native_reply_decimal=string_of_int;
}
let json_call ?timeout ib meth path body =
  call ?timeout ib meth path body >|= fun (status,body) ->
  match Pinbox_protocol.json_reply reply_native status body with
  |Pinbox_protocol.Inl json->Ok json|Pinbox_protocol.Inr message->Error message

let ok_or_fail = function Ok j -> j | Error e -> raise (Failed e)

(* ---------- a request ---------- *)
let valid_id = Pinbox_config.valid_id
let need_id = Pinbox_command_adapter.need_id configuration_failed
let default_dir = Pinbox_command.default_dir

module CP = Pinbox_command
let command_native : (json,Pinbox_archive.entry) CP.intrinsics = {
 CP.text=text;member;is_true=(fun value->value=Bool true);
 array=(function Arr values->values|_->[]);json_object=obj;
 parse_reply=(fun reply->match parse_json reply with Obj _->CP.Reply_object|_->CP.Reply_other|exception Failed _->CP.Reply_invalid);
 parse_error_body=reply_native.Pinbox_protocol.native_reply_decode;empty_object=(fun()->Obj []);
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

let hunks = Pinbox_hunks_adapter.hunks

let walk = Pinbox_walk_adapter.walk configuration_failed

let diff base current = Pinbox_bid_adapter.diff configuration_failed hunks base current

(* ---------- the commands ---------- *)
let usage = CP.usage

(* The requests this machine has been given. A request the inbox marks taken
   that isn't here was claimed for a wait whose answer never arrived (the VM
   restarted, or the connection dropped mid-wait while the server kept the
   wait open): nothing else will offer it again, so wait offers it first. *)
let seen_file = CP.seen_file
let seen = Pinbox_persistence_adapter.seen_with seen_file (String.split_on_char '\n') read_file
let remember = Pinbox_persistence_adapter.remember_with seen_file CP.remember_write (String.split_on_char '\n') read_file Vfs.write_file
let checkout_of = Pinbox_persistence_adapter.checkout_with state read_file files_of command_native.CP.trim configuration_failed

module WP = Pinbox_wait
let wait_native : (json,float) WP.intrinsics = {
 WP.text=text;member;is_null=(fun value->value=Null);is_true=(fun value->value=Bool true);
 array=(function Arr values->values|_->[]);split_lines=String.split_on_char '\n';
 description=CP.describe command_native;parse_limit=float_of_string_opt;nonnegative=(fun value->value>=0.);
 seconds=float_of_int;add=(+.);subtract=(-.);ceiling_integer=(fun value->int_of_float(Float.ceil value));
 greater_equal=(>=);timeout=(fun seconds->float_of_int seconds+.30.);
 format_limit=Printf.sprintf "%.0f";decimal=string_of_int;
}

let run (c : Cmd.ctx) args =
  let out = c.out in
  let body () = c.stdin () in
  Pinbox_frontend_adapter.run_with {
    Pinbox_frontend_adapter.configure=(fun()->configured c.env);out;
    wait=(fun ib rest->Pinbox_wait_adapter.run_with wait_native {
        Pinbox_wait_adapter.clock=(fun()-> !Vfs.now());
        json=(fun ib timeout meth path body->json_call ?timeout ib meth path body);
        seen;remember;out;
      } configuration_failed ib rest);
    command=(fun ib args->Pinbox_command_adapter.run_with command_native {
        Pinbox_command_adapter.out=out;json=(fun ib meth path body->json_call ib meth path body);
        raw=(fun ib timeout meth path body->call ~timeout:(float_of_int timeout)ib meth path body);
        remember;stdin=body;
        lookup=Pinbox_command_adapter.lookup;
        read=Vfs.read_string;normalize=(fun cwd path->Vfs.normalize ~cwd path);
        directory_size=(fun node->Hashtbl.length(Vfs.entries node));
        archive=files_of;mkdir=(fun path->ignore(Vfs.mkdir_p path));
        new_file=(fun mode data->Vfs.new_file ~mode data);install=Vfs.install;write=Vfs.write_file;
        checkout=checkout_of;walk=(fun directory->walk directory "" []);diff;
      } configuration_failed usage c.cwd ib args);
    err=(fun text->c.err text);caught=CP.caught;
    classify=(function Failed message->Pinbox_frontend.Frontend_failed message|error->Pinbox_frontend.Frontend_other error);
  } usage args
