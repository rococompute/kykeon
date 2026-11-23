(* Grammar/evaluation frozen verbatim from bf6f6aa, with primary effects supplied by tests. *)
open Lwt.Infix
exception Bad of string
type 'a expr = And of 'a expr * 'a expr | Or of 'a expr * 'a expr | Not of 'a expr | Comma of 'a expr * 'a expr | Prim of 'a
let initial args =
  (* -H -L -P before the paths *)
  let rec leading follow = function
    | "-L" :: r -> leading true r
    | ("-H" | "-P") :: r -> leading (follow && false) r
    | "-O0" :: r | "-O1" :: r | "-O2" :: r | "-O3" :: r -> leading follow r
    | "-D" :: _ :: r -> leading follow r
    | r -> (follow, r)
  in
  let follow, args = leading false args in
  let is_expr_start a = a = "(" || a = "!" || a = "," || (String.length a > 1 && a.[0] = '-') in
  let rec split_paths acc = function a :: r when not (is_expr_start a) -> split_paths (a :: acc) r | r -> (List.rev acc, r) in
  let paths, toks = split_paths [] args in
  let paths = if paths = [] then [ "." ] else paths in
  follow,paths,toks
let parse primary stream =
 let next () = match !stream with t::r->stream:=r;Some t|[]->None in
 let peek () = match !stream with t::_->Some t|[]->None in
  let rec p_or () =
    let l = p_and () in
    match peek () with
    | Some ("-o" | "-or") -> ignore (next ()); Or (l, p_or ())
    | Some "," -> ignore (next ()); Comma (l, p_or ())
    | _ -> l
  and p_and () =
    let l = p_not () in
    match peek () with
    | Some ("-a" | "-and") -> ignore (next ()); And (l, p_and ())
    | Some t when t <> ")" && t <> "-o" && t <> "-or" && t <> "," -> And (l, p_and ())
    | _ -> l
  and p_not () =
    match peek () with
    | Some ("!" | "-not") -> ignore (next ()); Not (p_not ())
    | Some "(" ->
        ignore (next ());
        let e = p_or () in
        if next () <> Some ")" then raise (Bad "invalid expression; I was expecting to find a ')' somewhere but did not see one.");
        e
    | _ -> primary ()
  in
  let e=p_or()in
  if !stream<>[]then raise(Bad("unexpected `"^List.hd !stream^"'"))else e
let rec evaluate x e =
        match x with
        | And (a, b) -> evaluate a e >>= fun r -> if r then evaluate b e else Lwt.return false
        | Or (a, b) -> evaluate a e >>= fun r -> if r then Lwt.return true else evaluate b e
        | Not a -> evaluate a e >|= not
        | Comma (a, b) -> evaluate a e >>= fun _ -> evaluate b e
        | Prim f -> f e
      
