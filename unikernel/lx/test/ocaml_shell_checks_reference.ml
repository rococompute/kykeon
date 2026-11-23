(* Exact wrapper bodies at0337857. Generic list/evaluator primitives are
   instrumented; raw public output record is passed directly, not rebuilt. *)
open Lwt.Infix
module P=Shell_checks
exception Fault of int
exception Harness_failure of string
exception Arith_error=Shell.Arith_error
let context:string Lwt.key=Lwt.new_key()
let events=ref[]and ordinal=ref 0 and failure=ref None
let injected:exn ref=ref(Fault 0)
let hook=ref(fun (_:string)->())
let record name args=
 events:=(name,Stdlib.List.map(fun text->Bytes.to_string(Bytes.of_string text))args,Lwt.get context)::!events;
 let i= !ordinal in incr ordinal;if Some i= !failure then raise !injected;(!hook)name
let borrowed_args:string list option ref=ref None
let last_pairs:(string*string)list option ref=ref None
module List=struct include List
 let rev values=record"reverse"values;List.rev values
 let map f values=record"pairs"values;borrowed_args:=Some values;List.map f values
 let fold_left f initial values=record"fold"values;List.fold_left f initial values
end
module String=struct include String
 let concat separator values=record"join"(separator::values);String.concat separator values
end
let boolean=ref(Ok true)
let expression=ref(Ok"value")
let arithmetic_values:int list ref=ref[]
let test_hook:(bool->(string*string)list->unit)ref=ref(fun _ _->())
let arithmetic_hook:(string->unit)ref=ref(fun _->())
let test_eval _ ~dbl pairs=record(if dbl then "test-double"else"test-single")(Stdlib.List.map fst pairs);last_pairs:=Some pairs;(!test_hook)dbl pairs;!boolean
let arith_io _ text=record"arithmetic"[text];(!arithmetic_hook)text;match !arithmetic_values with []->0|value::rest->arithmetic_values:=rest;value
let expr_eval args=record"expression"args;!expression

let run io operation name args (out:Shell.out)=
 let fail ?(rc=1) text=out.e text>|=fun()->rc in
 match operation with
 |P.Check_double -> (
          let args = match List.rev args with "]]" :: r -> List.rev r | _ -> args in
          match test_eval io ~dbl:true (List.map (fun a -> (a, a)) args) with Ok b -> Lwt.return (if b then 0 else 1) | Error m -> fail ~rc:2 ("sh: [[: " ^ m ^ "\n"))
 |P.Check_arithmetic -> Lwt.return (match args with [] -> 1 | l -> if (try arith_io io (String.concat " " l) with Arith_error _ -> 0) <> 0 then 0 else 1)
 |P.Check_let -> (
          match args with
          | [] -> fail ~rc:2 "sh: let: expression expected\n"
          | l -> (match List.fold_left (fun _ a -> arith_io io a) 0 l with v -> Lwt.return (if v <> 0 then 0 else 1) | exception Arith_error m -> fail ("sh: let: " ^ m ^ "\n")))
 |P.Check_test -> (
          let args = if name = "[" then (match List.rev args with "]" :: r -> Ok (List.rev r) | _ -> Error "[: missing `]'") else Ok args in
          match args with
          | Error m -> fail ~rc:2 ("sh: " ^ m ^ "\n")
          | Ok args -> (
              match test_eval io ~dbl:false (List.map (fun a -> (a, a)) args) with
              | Ok b -> Lwt.return (if b then 0 else 1)
              | Error m -> fail ~rc:2 ("sh: " ^ name ^ ": " ^ m ^ "\n")))
 |P.Check_expr -> (
          match expr_eval args with
          | Ok v -> out.o (v ^ "\n") >|= fun () -> if v = "" || v = "0" then 1 else 0
          | Error m -> fail ~rc:2 ("expr: " ^ m ^ "\n"))

(* Raw actual-IO/public-output branch bodies use the same checked primitives
   as Shell.command, with no injected record retaining their capabilities. *)
let actual_run (io:Shell.io) operation name args (out:Shell.out)=
 let module List=Stdlib.List in let module String=Stdlib.String in
 let test_eval=Shell.test_eval and arith_io=Shell.arith_io and expr_eval=Shell.expr_eval in
 let fail ?(rc=1) text=out.e text>|=fun()->rc in
 match operation with
 |P.Check_double -> (
          let args = match List.rev args with "]]" :: r -> List.rev r | _ -> args in
          match test_eval io ~dbl:true (List.map (fun a -> (a, a)) args) with Ok b -> Lwt.return (if b then 0 else 1) | Error m -> fail ~rc:2 ("sh: [[: " ^ m ^ "\n"))
 |P.Check_arithmetic -> Lwt.return (match args with [] -> 1 | l -> if (try arith_io io (String.concat " " l) with Arith_error _ -> 0) <> 0 then 0 else 1)
 |P.Check_let -> (
          match args with
          | [] -> fail ~rc:2 "sh: let: expression expected\n"
          | l -> (match List.fold_left (fun _ a -> arith_io io a) 0 l with v -> Lwt.return (if v <> 0 then 0 else 1) | exception Arith_error m -> fail ("sh: let: " ^ m ^ "\n")))
 |P.Check_test -> (
          let args = if name = "[" then (match List.rev args with "]" :: r -> Ok (List.rev r) | _ -> Error "[: missing `]'") else Ok args in
          match args with
          | Error m -> fail ~rc:2 ("sh: " ^ m ^ "\n")
          | Ok args -> (
              match test_eval io ~dbl:false (List.map (fun a -> (a, a)) args) with
              | Ok b -> Lwt.return (if b then 0 else 1)
              | Error m -> fail ~rc:2 ("sh: " ^ name ^ ": " ^ m ^ "\n")))
 |P.Check_expr -> (
          match expr_eval args with
          | Ok v -> out.o (v ^ "\n") >|= fun () -> if v = "" || v = "0" then 1 else 0
          | Error m -> fail ~rc:2 ("expr: " ^ m ^ "\n"))
