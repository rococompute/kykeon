(* Original seq policy, lifted with observation-only primitive wrappers. *)
open Lwt.Infix
open Cmd
exception Fault
let events=ref [] and failure=ref None and calls=ref 0
let emit name args=events:=(name,args)::!events;let i= !calls in incr calls;if Some i= !failure then raise Fault
let reset ?fault ()=events:=[];failure:=fault;calls:=0
let float_of_string_opt text=emit "parse"[text];Stdlib.float_of_string_opt text
module Stubs=struct include Stubs let unescape text=emit "unescape"[text];Stubs.unescape text end
let seq ctx args =
  let rec opts sep fmt w = function
    | "-s" :: s :: r -> opts (Stubs.unescape s) fmt w r
    | "-f" :: f :: r -> opts sep (Some f) w r
    | "-w" :: r -> opts sep fmt true r
    | a :: r when starts_with "--separator=" a -> opts (Stubs.unescape (drop 12 a)) fmt w r
    | a :: r when starts_with "-s" a && String.length a > 2 -> opts (Stubs.unescape (drop 2 a)) fmt w r
    | "--equal-width" :: r -> opts sep fmt true r
    | r -> (sep, fmt, w, r)
  in
  let sep, fmt, width, nums = opts "\n" None false args in
  let parse s = float_of_string_opt s in
  let first, inc, last =
    match List.map parse nums with
    | [ Some l ] -> (Some 1., Some 1., Some l)
    | [ Some f; Some l ] -> (Some f, Some 1., Some l)
    | [ Some f; Some i; Some l ] -> (Some f, Some i, Some l)
    | _ -> (None, None, None)
  in
  match (first, inc, last) with
  | Some f, Some i, Some l when i <> 0. ->
      let decimals = List.fold_left (fun a s -> match String.index_opt s '.' with Some k -> max a (String.length s - k - 1) | None -> a) 0 nums in
      let show v =
        emit "render" [Int64.to_string(Int64.bits_of_float v)];
        match fmt with
        | Some f -> (try Printf.sprintf (Scanf.format_from_string f "%f") v with _ -> Printf.sprintf "%g" v)
        | None -> if decimals = 0 then Printf.sprintf "%.0f" v else Printf.sprintf "%.*f" decimals v
      in
      let vals = let rec go k acc = let v = f +. (float_of_int k *. i) in if (i > 0. && v > l +. 1e-9) || (i < 0. && v < l -. 1e-9) || k > 10_000_000 then List.rev acc else go (k + 1) (show v :: acc) in go 0 [] in
      let vals = if width then (let w = List.fold_left (fun a s -> max a (String.length s)) 0 vals in List.map (fun s -> if String.length s < w then (if s.[0] = '-' then "-" ^ String.make (w - String.length s) '0' ^ drop 1 s else String.make (w - String.length s) '0' ^ s) else s) vals) else vals in
      ctx.out (if vals = [] then "" else String.concat sep vals ^ "\n") >|= fun () -> 0
  | _ -> usage ctx "seq" ("invalid argument" ^ match nums with [] -> "s (usage: seq [OPTION]... [FIRST [INCREMENT]] LAST)" | _ -> ": " ^ String.concat " " nums) 1

let terminal ~separator:sep ~format:fmt ~width ~digits:decimals f i l counter acc =
  let show v =
    emit "render" [Int64.to_string(Int64.bits_of_float v)];
    match fmt with
    | Some f -> (try Printf.sprintf (Scanf.format_from_string f "%f") v with _ -> Printf.sprintf "%g" v)
    | None -> if decimals = 0 then Printf.sprintf "%.0f" v else Printf.sprintf "%.*f" decimals v
  in
  let vals = let rec go k acc = let v = f +. (float_of_int k *. i) in if (i > 0. && v > l +. 1e-9) || (i < 0. && v < l -. 1e-9) || k > 10_000_000 then List.rev acc else go (k + 1) (show v :: acc) in go counter acc in
  let vals = if width then (let w = List.fold_left (fun a s -> max a (String.length s)) 0 vals in List.map (fun s -> if String.length s < w then (if s.[0] = '-' then "-" ^ String.make (w - String.length s) '0' ^ drop 1 s else String.make (w - String.length s) '0' ^ s) else s) vals) else vals in
  if vals = [] then "" else String.concat sep vals ^ "\n"
