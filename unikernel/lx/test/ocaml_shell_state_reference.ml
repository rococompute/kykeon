(* Logical state and builtin implementations frozen at 977db02. The
   independently preserved word oracle supplies assignment recognition. *)
type io = {
 mutable cwd:string;mutable env:(string*string)list;mutable pos:string list;
 mutable arg0:string;mutable funcs:(string*int)list;mutable status:int;
 mutable errexit:bool;mutable nounset:bool;mutable xtrace:bool;mutable pipefail:bool;
 mutable cond:int;mutable locals:(string*string option)list list;
 mutable subst_status:int;mutable exit_trap:string option;
}
let assign_parts=Ocaml_words_reference.assign_parts
let is_name=Ocaml_words_reference.is_name
let io_get io k =
  match k with
  | "?" -> Some (string_of_int io.status)
  | "#" -> Some (string_of_int (List.length io.pos))
  | "@" | "*" -> Some (String.concat " " io.pos)
  | "$" -> Some "1"
  | "!" -> Some "0"
  | "-" -> Some ((if io.errexit then "e" else "") ^ (if io.nounset then "u" else "") ^ (if io.xtrace then "x" else "") ^ "hB")
  | "0" -> Some io.arg0
  | k when k <> "" && String.for_all (function '0' .. '9' -> true | _ -> false) k -> List.nth_opt io.pos (int_of_string k - 1)
  | k -> List.assoc_opt k io.env

let set_var io k v = io.env <- (k, v) :: List.remove_assoc k io.env
let unset_var io k = io.env <- List.remove_assoc k io.env

(* `local NAME` in a function: remember the global it shadows *)
let make_local io k =
  match io.locals with
  | frame :: rest when not (List.mem_assoc k frame) -> io.locals <- ((k, List.assoc_opt k io.env) :: frame) :: rest
  | _ -> ()

(* export/local/readonly/declare/typeset NAME[=VALUE]... *)
let assign_builtin io name args =
  List.iter
    (fun a ->
      if a <> "" && a.[0] <> '-' && a.[0] <> '+' then
        match assign_parts a with
        | Some (k, append, v) ->
            if name = "local" || ((name = "declare" || name = "typeset") && io.locals <> []) then make_local io k;
            set_var io k (if append then Option.value (List.assoc_opt k io.env) ~default:"" ^ v else v)
        | None -> if (name = "local" || name = "declare" || name = "typeset") && io.locals <> [] && is_name a then (make_local io a; if not (List.mem_assoc a io.env) then ()))
    args

let set_options io args =
          let setopt on nm = match nm with "errexit" -> io.errexit <- on | "nounset" -> io.nounset <- on | "xtrace" -> io.xtrace <- on | "pipefail" -> io.pipefail <- on | _ -> () in
          let rec go = function
            | [] -> ()
            | "--" :: r -> io.pos <- r
            | ("-o" | "+o") :: [] -> ()
            | (("-o" | "+o") as f) :: nm :: r -> setopt (f.[0] = '-') nm; go r
            | a :: r when String.length a > 1 && (a.[0] = '-' || a.[0] = '+') ->
                let on = a.[0] = '-' in
                let r = ref r in
                String.iteri (fun i ch -> if i > 0 then match ch with 'e' -> io.errexit <- on | 'u' -> io.nounset <- on | 'x' -> io.xtrace <- on | 'o' -> (match !r with nm :: rest -> setopt on nm; r := rest | [] -> ()) | _ -> ()) a;
                go !r
            | r -> io.pos <- r
          in
          go args
let shift io args =

          let k = match args with x :: _ -> Option.value ~default:1 (int_of_string_opt x) | [] -> 1 in
          if k > List.length io.pos then 1
          else (let rec drop k l = if k <= 0 then l else match l with _ :: r -> drop (k - 1) r | [] -> [] in io.pos <- drop k io.pos; 0)

let unset io args =

          let funcs = List.mem "-f" args in
          List.iter (fun k -> if funcs then io.funcs <- List.remove_assoc k io.funcs else (unset_var io k; if not (List.mem "-v" args) then io.funcs <- List.remove_assoc k io.funcs)) (List.filter (fun a -> a <> "" && a.[0] <> '-') args);
          0

let trap io args =

          match args with
          | [] | [ "-p" ] | [ "-l" ] -> 0
          | action :: sigs ->
              if List.exists (fun s -> List.mem (String.uppercase_ascii s) [ "EXIT"; "0"; "SIGEXIT" ]) sigs then io.exit_trap <- (if action = "-" || action = "" then None else Some action);
              0

let exit_status io args = match args with x::_ -> Option.value ~default:2 (int_of_string_opt x) land 255 | [] -> io.status
let loop_levels args = match args with x::_ -> max 1 (Option.value ~default:1 (int_of_string_opt x)) | [] -> 1
let restore_scope saved io =
 io.cwd<-saved.cwd;io.env<-saved.env;io.pos<-saved.pos;io.arg0<-saved.arg0;io.funcs<-saved.funcs;
 io.errexit<-saved.errexit;io.nounset<-saved.nounset;io.xtrace<-saved.xtrace;io.pipefail<-saved.pipefail;
 io.locals<-saved.locals;io.exit_trap<-saved.exit_trap;io.cond<-saved.cond
