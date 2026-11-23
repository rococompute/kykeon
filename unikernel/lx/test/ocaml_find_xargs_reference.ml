(* Xargs frozen from bf6f6aa, with test-only native observations. *)
open Lwt.Infix
open Cmd
let calls=ref[]
let fault_after=ref None
let call event=calls:=event::!calls;match !fault_after with Some 0->failwith"injected xargs primitive fault"|Some n->fault_after:=Some(n-1)|None->()
let getopt ?(stop_at_operand=false) spec args=call("getopt:"^string_of_bool stop_at_operand^":"^String.concat"|"args);Cmd.getopt ~stop_at_operand spec args
let has opts key=call("has:"^key);Cmd.has opts key
let value opts key=call("value:"^key);Cmd.value opts key
let int_value opts key ~default=call("int-value:"^key^":"^string_of_int default);Cmd.int_value opts key ~default
let int_of_string_opt text=call("integer:"^text);Stdlib.int_of_string_opt text
let reader=ref Cmd.read_path
let read_path ctx path=call("read-file:"^path);!reader ctx path
module String=struct
 include String
 let trim text=call("trim:"^text);String.trim text
 let index_from_opt text pos c=call("quote-index:"^string_of_int pos^":"^string_of_int(Char.code c)^":"^text);String.index_from_opt text pos c
end
module Stubs=struct
 include Stubs
 let cut sub text=call("cut:"^sub^":"^text);Stubs.cut sub text
 let unescape text=call("unescape:"^text);Stubs.unescape text
end
let replace_all sub by s =
  let rec parts s = match Stubs.cut sub s with Some (x, y) -> x :: parts y | None -> [ s ] in
  String.concat by (parts s)
let xargs_spec =
  [ ([ "0"; "null" ], No); ([ "d"; "delimiter" ], Req); ([ "n"; "max-args" ], Req); ([ "L"; "max-lines" ], Req); ([ "l" ], Opt);
    ([ "I"; "replace" ], Req); ([ "i" ], Opt); ([ "r"; "no-run-if-empty" ], No); ([ "t"; "verbose" ], No); ([ "a"; "arg-file" ], Req);
    ([ "P"; "max-procs" ], Req); ([ "s"; "max-chars" ], Req); ([ "x"; "exit" ], No); ([ "p"; "interactive" ], No); ([ "o"; "open-tty" ], No);
    ([ "E" ], Req); ([ "e"; "eof" ], Opt); ([ "process-slot-var" ], Req); ([ "show-limits" ], No); ([ "help" ], No); ([ "version" ], No) ]

(* default input: words separated by blanks/newlines, with '...' "..." and \ quoting *)
let split_quoted s =
  let words = ref [] and b = Buffer.create 32 and have = ref false and n = String.length s in
  let push () = if !have then (words := Buffer.contents b :: !words; Buffer.clear b; have := false) in
  let rec go i =
    if i < n then
      match s.[i] with
      | ' ' | '\t' | '\n' -> push (); go (i + 1)
      | ('\'' | '"') as q -> (
          have := true;
          match String.index_from_opt s (i + 1) q with
          | Some j -> Buffer.add_string b (String.sub s (i + 1) (j - i - 1)); go (j + 1)
          | None -> Error (Printf.sprintf "unmatched %s quote; by default quotes are special to xargs unless you use the -0 option" (if q = '"' then "double" else "single")))
      | '\\' when i + 1 < n -> have := true; Buffer.add_char b s.[i + 1]; go (i + 2)
      | c -> have := true; Buffer.add_char b c; go (i + 1)
    else (push (); Ok (List.rev !words))
  in
  go 0

let delim_of s = if s = "\\0" then '\000' else match Stubs.unescape s with "" -> '\000' | u -> u.[0]

let xargs ctx args =
  match getopt ~stop_at_operand:true xargs_spec args with
  | Error e -> usage ctx "xargs" e 1
  | Ok (opts, _) when has opts "version" -> ctx.out "xargs (GNU findutils) 4.10.0 (kykeon dummy shell)\n" >|= fun () -> 0
  | Ok (opts, cmd) -> (
      let cmd = if cmd = [] then [ "echo" ] else cmd in
      let repl = match (value opts "I", has opts "i") with Some r, _ -> Some r | None, true -> Some (Option.value (value opts "i") ~default:"{}") | None, false -> None in
      (match value opts "a" with Some f -> read_path ctx f | None -> ctx.stdin () >|= fun s -> Ok s) >>= function
      | Error e -> usage ctx "xargs" e 1
      | Ok input -> (
          let eof = match (value opts "E", value opts "e") with Some e, _ | None, Some e -> Some e | _ -> None in
          let lines_in = lines input in
          let lines_in = match eof with Some e -> let rec upto = function l :: r when String.trim l <> e -> l :: upto r | _ -> [] in upto lines_in | None -> lines_in in
          let groups =
            (* each group is one command's arguments *)
            if has opts "0" || has opts "d" then
              let d = if has opts "0" then '\000' else delim_of (Option.get (value opts "d")) in
              let items = String.split_on_char d input in
              let items = match List.rev items with "" :: r -> List.rev r | _ -> items in
              let items = if d = '\000' then items else List.map (fun s -> if ends_with "\n" s && d <> '\n' then String.sub s 0 (String.length s - 1) else s) items in
              Ok (`Items items)
            else if repl <> None then Ok (`Lines (List.filter (fun l -> String.trim l <> "") (List.map (fun l -> let k = ref 0 in while !k < String.length l && (l.[!k] = ' ' || l.[!k] = '\t') do incr k done; drop !k l) lines_in)))
            else if has opts "L" || has opts "l" then
              let per = if has opts "L" then int_value opts "L" ~default:1 else int_value opts "l" ~default:1 in
              let ls = List.filter (fun l -> String.trim l <> "") lines_in in
              let rec chunk = function [] -> Ok [] | l -> let rec take k acc = function x :: r when k < per -> take (k + 1) (x :: acc) r | r -> (List.rev acc, r) in let c, r = take 0 [] l in (match (split_quoted (String.concat "\n" c), chunk r) with Ok w, Ok rest -> Ok (w :: rest) | Error e, _ | _, Error e -> Error e) in
              Result.map (fun g -> `Groups g) (chunk ls)
            else Result.map (fun w -> `Items w) (split_quoted (String.concat "\n" lines_in))
          in
          match groups with
          | Error e -> usage ctx "xargs" e 1
          | Ok g ->
              let max_args = Option.bind (value opts "n") int_of_string_opt in
              let invocations =
                match g with
                | `Lines ls -> List.map (fun l -> `Replace l) ls
                | `Groups gs -> List.map (fun w -> `Args w) gs
                | `Items items -> (
                    match max_args with
                    | Some k when k > 0 -> let rec chunk = function [] -> [] | l -> let rec take i acc = function x :: r when i < k -> take (i + 1) (x :: acc) r | r -> (List.rev acc, r) in let c, r = take 0 [] l in `Args c :: chunk r in chunk items
                    | _ -> if items = [] then [] else [ `Args items ])
              in
              let invocations = if invocations = [] && repl = None && not (has opts "r") then [ `Args [] ] else invocations in
              let worst = ref 0 in
              let rec go = function
                | [] -> Lwt.return !worst
                | inv :: rest -> (
                    let argv =
                      match (inv, repl) with
                      | `Replace l, Some r -> List.map (replace_all r l) cmd
                      | `Replace l, None -> cmd @ [ l ]
                      | `Args w, _ -> cmd @ w
                    in
                    (if has opts "t" then ctx.err (String.concat " " argv ^ "\n") else Lwt.return_unit) >>= fun () ->
                    ctx.run argv ~stdin:no_input ~out:ctx.out >>= fun rc ->
                    match rc with
                    | 0 -> go rest
                    | 127 -> Lwt.return 127
                    | 126 -> Lwt.return 126
                    | 255 -> ctx.err ("xargs: " ^ List.hd argv ^ ": exited with status 255; aborting\n") >|= fun () -> 124
                    | rc -> if rc < 126 then worst := 123; go rest)
              in
              go invocations))
