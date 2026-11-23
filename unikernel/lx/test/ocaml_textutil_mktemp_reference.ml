(* Original mktemp body with observation-only RNG/VFS/assignment wrappers. *)
open Lwt.Infix
open Cmd
exception Fault
let events=ref [] and failure=ref None and calls=ref 0
let forced=ref None
let emit name args=events:=(name,args)::!events;let i= !calls in incr calls;if Some i= !failure then raise Fault
let reset ?fault ?force ()=events:=[];failure:=fault;calls:=0;forced:=force
let getenv ctx name=emit "getenv"[name];Cmd.getenv ctx name
module Random=struct
 module State=struct
  include Random.State
  let make seed=emit "seed"(List.map string_of_int(Array.to_list seed));Random.State.make seed
  let int state bound=emit "random"[string_of_int bound];let actual=Random.State.int state bound in match !forced with Some value->value|None->actual
 end
end
module Vfs=struct
 include Vfs
 let lookup ~cwd path=emit "lookup"[path];Vfs.lookup ~cwd path
 let parent ~cwd path=emit "parent"[path];Vfs.parent ~cwd path
 let mk kind mode=emit "newdir"[string_of_int mode];Vfs.mk kind mode
 let new_file ~mode contents=emit "newfile"[string_of_int mode;contents];Vfs.new_file ~mode contents
 let add dir name node=emit "install"[name];Vfs.add dir name node
end
let rng = ref None

let mktemp ctx args =
  match getopt [ ([ "d"; "directory" ], No); ([ "u"; "dry-run" ], No); ([ "q"; "quiet" ], No); ([ "p" ], Req); ([ "tmpdir" ], Opt); ([ "t" ], No); ([ "suffix" ], Req) ] args with
  | Error e -> usage ctx "mktemp" e 1
  | Ok (opts, operands) -> (
      emit "getrng" [];
      let st = match !rng with Some s -> s | None -> let s = Random.State.make [| int_of_float (!Vfs.now () *. 1000.) land 0x3fffffff; 1729 |] in emit "setrng" []; rng := Some s; s in
      let tmpdir = match (value opts "p", value opts "tmpdir") with Some d, _ | None, Some d when d <> "" -> d | _ -> Option.value (getenv ctx "TMPDIR") ~default:"/tmp" in
      let template, in_tmp =
        match operands with
        | [] -> ("tmp.XXXXXXXXXX", true)
        | [ t ] -> (t, has opts "p" || has opts "tmpdir" || has opts "t")
        | _ -> ("", false)
      in
      let suffix = Option.value (value opts "suffix") ~default:"" in
      let xs = let n = String.length template in let k = ref n in while !k > 0 && template.[!k - 1] = 'X' do decr k done; n - !k in
      if template = "" then usage ctx "mktemp" "too many templates" 1
      else if xs < 3 then usage ctx "mktemp" ("too few X's in template '" ^ template ^ "'") 1
      else
        let alphabet = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789" in
        let rec attempt k =
          let name = String.sub template 0 (String.length template - xs) ^ String.init xs (fun _ -> alphabet.[Random.State.int st (String.length alphabet)]) ^ suffix in
          let path = if in_tmp then join tmpdir name else name in
          if Vfs.lookup ~cwd:ctx.cwd path <> None && k < 100 then attempt (k + 1) else path
        in
        let path = attempt 0 in
        if has opts "u" then ctx.out (path ^ "\n") >|= fun () -> 0
        else
          match Vfs.parent ~cwd:ctx.cwd path with
          | exception Vfs.Err _ -> if has opts "q" then Lwt.return 1 else usage ctx "mktemp" ("failed to create " ^ (if has opts "d" then "directory" else "file") ^ " via template '" ^ path ^ "': No such file or directory") 1
          | dir, name ->
              let node = if has opts "d" then Vfs.mk (Dir (Hashtbl.create 8)) 0o700 else Vfs.new_file ~mode:0o600 "" in
              let time = !Vfs.now () in emit "settime" [Int64.to_string(Int64.bits_of_float time)]; node.mtime <- time;
              Vfs.add dir name node;
              ctx.out (path ^ "\n") >|= fun () -> 0)

