(* Frozen pre-migration cat/head/tail/wc control. Observation-only wrappers
   retain the original algorithms and library phase boundaries. *)
include Ocaml_textutil_reference
open Lwt.Infix
open Cmd
exception Fault
let events=ref [] and failure=ref None and calls=ref 0
let delayed=ref false
let emit name args=events:=(name,args)::!events;let i= !calls in incr calls;if Some i= !failure then raise Fault
let reset ?fault ~delay ()=events:=[];failure:=fault;calls:=0;delayed:=delay
let read_path ctx path=
 let perform()=emit "read.start"[path];Cmd.read_path ctx path >|=fun result->emit "read.end"[path;(match result with Ok text->text|Error error->error)];result in
 if !delayed then Lwt.pause() >>=perform else perform()
let read_inputs ctx name files f=
 let files=if files=[]then["-"]else files in
 Lwt_list.fold_left_s(fun rc file->read_path ctx file >>=function
 |Ok text->f file text >|=fun code->max rc code
 |Error error->ctx.err(Printf.sprintf "%s: %s: %s\n"name file error)>|=fun()->1)0 files
let string_of_int value=emit "decimal"[Stdlib.string_of_int value];Stdlib.string_of_int value
let padded width value=emit "padded"[Stdlib.string_of_int width;Stdlib.string_of_int value];Printf.sprintf "%*d"width value
module P=struct
 include Textutil_core
 let cat_text native options counter blank text=
  emit "cat"[Stdlib.string_of_int counter;Stdlib.string_of_bool blank;text];Textutil_core.cat_text native options counter blank text
 let head_tail_text native tail bytes start negative count sep text=
  emit "head"[Stdlib.string_of_bool tail;Stdlib.string_of_bool bytes;Stdlib.string_of_bool start;Stdlib.string_of_bool negative;Stdlib.string_of_int count;String.make 1 sep;text];
  Textutil_core.head_tail_text native tail bytes start negative count sep text
 let wc_count native selected text=emit "count"[String.concat ""selected;text];Textutil_core.wc_count native selected text
end
module A=Textutil_core_adapter
let cat ctx args =
  match getopt [ ([ "n"; "number" ], No); ([ "b"; "number-nonblank" ], No); ([ "s"; "squeeze-blank" ], No); ([ "E"; "show-ends" ], No);
                 ([ "T"; "show-tabs" ], No); ([ "v"; "show-nonprinting" ], No); ([ "A"; "show-all" ], No); ([ "e" ], No); ([ "t" ], No); ([ "u" ], No) ] args with
  | Error e -> usage ctx "cat" e 1
  | Ok (opts, files) ->
      let plain = List.for_all (fun (k, _) -> k = "u") opts in
      let policy : P.cat_options = {
        cat_number = has opts "n"; cat_nonblank = has opts "b";
        cat_squeeze = has opts "s"; cat_ends = has opts "E" || has opts "A" || has opts "e";
        cat_tabs = has opts "T" || has opts "A" || has opts "t";
        cat_nonprint = has opts "v" || has opts "A" || has opts "e" || has opts "t";
      } in
      let counter = ref 0 and last_blank = ref false in
      read_inputs ctx "cat" files (fun _ s ->
          if plain then ctx.out s >|= fun () -> 0
          else
            let (next, blank), text = P.cat_text A.native policy !counter !last_blank s in
            counter := next; last_blank := blank;
            ctx.out text >|= fun () -> 0)

(* ---------- head / tail ---------- *)

let head_tail ~tail ctx args =
  let name = if tail then "tail" else "head" in
  (* tail +N and -N obsolete forms *)
  let args =
    let rec fix prev = function
      | a :: r when tail && String.length a > 1 && a.[0] = '+' && String.for_all (function '0' .. '9' -> true | _ -> false) (drop 1 a)
                    && not (List.mem prev [ "-n"; "-c"; "--lines"; "--bytes" ]) -> ("-n" ^ a) :: fix a r
      | a :: r -> a :: fix a r
      | [] -> []
    in
    fix "" args
  in
  match getopt ~numeric:"n" [ ([ "n"; "lines" ], Req); ([ "c"; "bytes" ], Req); ([ "q"; "quiet"; "silent" ], No); ([ "v"; "verbose" ], No);
                              ([ "f"; "follow" ], Opt); ([ "F" ], No); ([ "s"; "sleep-interval" ], Req); ([ "pid" ], Req); ([ "retry" ], No); ([ "z"; "zero-terminated" ], No) ] args with
  | Error e -> usage ctx name e 1
  | Ok (opts, files) -> (
      let bytes = has opts "c" && (match List.rev opts with (k, _) :: _ -> true | [] -> true) in
      let spec = if has opts "c" then Option.get (value opts "c") else Option.value (value opts "n") ~default:"10" in
      let mode = if has opts "c" then `Bytes else `Lines in
      ignore bytes;
      let sep = if has opts "z" then '\000' else '\n' in
      let (from_start, neg), n = P.parse_count A.native spec in
      if n < 0 then usage ctx name ("invalid number of " ^ (if mode = `Bytes then "bytes" else "lines") ^ ": '" ^ spec ^ "'") 1
      else
        let files' = if files = [] then [ "-" ] else files in
        let headers = has opts "v" || (List.length files' > 1 && not (has opts "q")) in
        let first = ref true in
        read_inputs ctx name files (fun f s ->
            let hdr = if headers then (if !first then "" else "\n") ^ "==> " ^ (if f = "-" then "standard input" else f) ^ " <==\n" else "" in
            first := false;
            let body = P.head_tail_text A.native tail (mode = `Bytes) from_start neg n sep s in
            ctx.out (hdr ^ body) >|= fun () -> 0))

(* ---------- wc ---------- *)

let wc ctx args =
  match getopt [ ([ "l"; "lines" ], No); ([ "w"; "words" ], No); ([ "c"; "bytes" ], No); ([ "m"; "chars" ], No); ([ "L"; "max-line-length" ], No); ([ "files0-from" ], Req); ([ "total" ], Req) ] args with
  | Error e -> usage ctx "wc" e 1
  | Ok (opts, files) ->
      let sel = List.filter (fun k -> has opts k) [ "l"; "w"; "m"; "c"; "L" ] in
      let sel = if sel = [] then [ "l"; "w"; "c" ] else sel in
      let count = P.wc_count A.native sel in
      let files' = if files = [] then [ "-" ] else files in
      Lwt_list.map_s (fun f -> read_path ctx f >|= fun r -> (f, r)) files' >>= fun results ->
      let ok = List.filter_map (fun (f, r) -> match r with Ok s -> Some (f, count s) | Error _ -> None) results in
      let total = match ok with [] -> List.map (fun _ -> 0) sel | (_, c) :: _ -> List.fold_left (fun acc (_, c) -> List.map2 ( + ) acc c) (List.map (fun _ -> 0) c) ok in
      let rows = List.map (fun (f, c) -> (c, if f = "-" && files = [] then "" else f)) ok @ (if List.length files' > 1 then [ (total, "total") ] else []) in
      (* GNU sizes the columns from the files' total byte count (at least 7
         wide with standard input), except a lone count of a lone file *)
      let stdin_only = List.exists (fun f -> f = "-") files' in
      let total_bytes = List.fold_left (fun a (_, r) -> match r with Ok s -> a + String.length s | Error _ -> a) 0 results in
      let width =
        if List.length sel = 1 && List.length files' = 1 then 0
        else let w = String.length (string_of_int total_bytes) in if stdin_only then max w 7 else w
      in
      Lwt_list.iter_s (fun (f, r) -> match r with Error e -> ctx.err (Printf.sprintf "wc: %s: %s\n" f e) | Ok _ -> Lwt.return_unit) results >>= fun () ->
      ctx.out (String.concat "" (List.map (fun (c, f) -> String.concat " " (List.map (fun v -> padded width v) c) ^ (if f = "" then "" else " " ^ f) ^ "\n") rows))
      >|= fun () -> if List.length ok = List.length files' then 0 else 1
