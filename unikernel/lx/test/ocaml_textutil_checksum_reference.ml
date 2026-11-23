(* Frozen original checksum policy with observable read/hash boundaries. *)
open Lwt.Infix
open Cmd
exception Fault
let events=ref [] and failure=ref None and calls=ref 0
let emit name args=events:=(name,args)::!events;let i= !calls in incr calls;if Some i= !failure then raise Fault
let reset ?fault ()=events:=[];failure:=fault;calls:=0
let read_path ctx path =
  emit "read.start"[path];Lwt.pause() >>=fun()->Cmd.read_path ctx path >|=fun result->
  emit "read.end"[path;(match result with Ok _->"ok"|Error e->e)];result
let read_inputs ctx name files f =
  let files = if files = [] then [ "-" ] else files in
  Lwt_list.fold_left_s
    (fun rc file ->
      read_path ctx file >>= function
      | Ok s -> f file s >|= fun r -> max rc r
      | Error e -> ctx.err (Printf.sprintf "%s: %s: %s\n" name file e) >|= fun () -> 1)
    0 files

let digest_native algo s =
  match algo with
  | "md5" -> Digestif.MD5.(to_hex (digest_string s))
  | "sha1" -> Digestif.SHA1.(to_hex (digest_string s))
  | "sha224" -> Digestif.SHA224.(to_hex (digest_string s))
  | "sha256" -> Digestif.SHA256.(to_hex (digest_string s))
  | "sha384" -> Digestif.SHA384.(to_hex (digest_string s))
  | "sha512" -> Digestif.SHA512.(to_hex (digest_string s))
  | _ -> Digestif.BLAKE2B.(to_hex (digest_string s))

let digest algo text=emit "digest"[algo;text];digest_native algo text
let checksum algo ctx args =
  let name = algo ^ "sum" in
  match getopt [ ([ "c"; "check" ], No); ([ "b"; "binary" ], No); ([ "t"; "text" ], No); ([ "tag" ], No); ([ "quiet" ], No); ([ "status" ], No);
                 ([ "strict" ], No); ([ "w"; "warn" ], No); ([ "z"; "zero" ], No); ([ "ignore-missing" ], No); ([ "l"; "length" ], Req) ] args with
  | Error e -> usage ctx name e 1
  | Ok (opts, files) ->
      let tag = String.uppercase_ascii (if algo = "b2" then "BLAKE2b" else algo) in
      if has opts "c" then begin
        let bad = ref 0 and missing = ref 0 in
        read_inputs ctx name files (fun _ s ->
            Lwt_list.iter_s
              (fun l ->
                let l = String.trim l in
                if l = "" then Lwt.return_unit
                else
                  let parsed =
                    match String.index_opt l ' ' with
                    | Some i when i + 1 < String.length l -> Some (String.sub l 0 i, let rest = drop (i + 1) l in if rest <> "" && (rest.[0] = ' ' || rest.[0] = '*') then drop 1 rest else rest)
                    | _ -> None
                  in
                  match parsed with
                  | None -> Lwt.return_unit
                  | Some (hash, f) -> (
                      read_path ctx f >>= function
                      | Error _ -> incr missing; if has opts "ignore-missing" then Lwt.return_unit else ctx.out (f ^ ": FAILED open or read\n")
                      | Ok content ->
                          let ok = String.lowercase_ascii hash = digest algo content in
                          if not ok then incr bad;
                          if has opts "status" || (ok && has opts "quiet") then Lwt.return_unit else ctx.out (f ^ ": " ^ (if ok then "OK" else "FAILED") ^ "\n")))
              (lines s)
            >|= fun () -> 0)
        >>= fun rc ->
        (if !bad > 0 && not (has opts "status") then ctx.err (Printf.sprintf "%s: WARNING: %d computed checksum%s did NOT match\n" name !bad (if !bad = 1 then "" else "s")) else Lwt.return_unit) >>= fun () ->
        (if !missing > 0 && not (has opts "status" || has opts "ignore-missing") then ctx.err (Printf.sprintf "%s: WARNING: %d listed file%s could not be read\n" name !missing (if !missing = 1 then "" else "s")) else Lwt.return_unit) >|= fun () ->
        if rc <> 0 || !bad > 0 || !missing > 0 then 1 else 0
      end
      else
        read_inputs ctx name files (fun f s ->
            let h = digest algo s in
            ctx.out ((if has opts "tag" then Printf.sprintf "%s (%s) = %s" tag f h else Printf.sprintf "%s %s%s" h (if has opts "b" then "*" else " ") f) ^ "\n") >|= fun () -> 0)


let report algo ctx opts rc bad missing =
 let name=algo^"sum"in
        (if bad > 0 && not (has opts "status") then ctx.err (Printf.sprintf "%s: WARNING: %d computed checksum%s did NOT match\n" name bad (if bad = 1 then "" else "s")) else Lwt.return_unit) >>= fun () ->
        (if missing > 0 && not (has opts "status" || has opts "ignore-missing") then ctx.err (Printf.sprintf "%s: WARNING: %d listed file%s could not be read\n" name missing (if missing = 1 then "" else "s")) else Lwt.return_unit) >|= fun () ->
        if rc <> 0 || bad > 0 || missing > 0 then 1 else 0
