(* Frozen with_redirs scan/file plan from 5e41d23; only primitive expansion,
   integer parsing and buffer allocation are hooked. Result conversion exposes
   the original private plan for comparison; it makes no policy decisions. *)
open Lwt.Infix
module Syntax=Shell.Syntax
module A=Shell_redirection_adapter
module P=Shell_redirection
let scan effects items =
    let aliases = ref [] in
    let infile = ref None and here = ref None and infd = ref None in
    (* where fds 1 and 2 point, updated left to right like a shell's
       descriptor table: in `2>&1 >/dev/null`, 2 takes 1's terminal and
       then 1 goes to /dev/null *)
    let fd1 = ref `Out and fd2 = ref `Err in
    let files = ref [] in (* (name, append) in order, each with one buffer *)
    let file w append =
      effects.A.expand w >|= fun l ->
      match String.concat " " l with
      | "/dev/null" -> `Null
      | "/dev/stdout" -> !fd1
      | "/dev/stderr" -> !fd2
      | f ->
          if not (List.mem_assoc f !files) then files := !files @ [ (f, (append, effects.A.buffer ())) ];
          `File f
    in
    let set fd v = if fd = 1 then fd1 := v else if fd = 2 then fd2 := v in
    let rec go = function
      | Syntax.W _ :: r -> go r
      | Syntax.Redir (">" | "1>" | ">>" | "1>>" | "2>" | "2>>" as op) :: Syntax.W f :: r ->
          file f (Filename.check_suffix op ">>") >>= fun v -> set (if op.[0] = '2' then 2 else 1) v; go r
      | Syntax.Redir ("&>" | "&>>" as op) :: Syntax.W f :: r -> file f (op = "&>>") >>= fun v -> fd1 := v; fd2 := v; go r
      | Syntax.Redir ("<" | "0<") :: Syntax.W f :: r -> infile := Some (`File f); go r
      | Syntax.Redir "<<<" :: Syntax.W s :: r -> infile := Some (`Str s); go r
      | Syntax.Redir ("<&" | "0<&") :: Syntax.W fd :: r -> (match effects.A.parse fd with Some fd -> infd := Some fd | None -> ()); go r
      | Syntax.Redir op :: Syntax.W source :: r when Filename.check_suffix op ">&" || Filename.check_suffix op "<&" ->
          let prefix = String.sub op 0 (String.length op - 2) in
          let fd = Option.value ~default:(if op.[String.length op - 2] = '<' then 0 else 1) (effects.A.parse prefix) in
          let current = function
            | "1" -> Some !fd1
            | "2" -> Some !fd2
            | "-" -> Some `Null
            | src -> (
                match effects.A.parse src with
                | Some m -> (match List.assoc_opt m !aliases with Some (`Val v) -> Some v | _ -> Some (`Fd m))
                | None -> None)
          in
          (match (fd, current source) with
          | (1 | 2), Some v -> set fd v
          | (1 | 2), None -> ()
          | _, Some (`Fd _) | _, None -> aliases := (fd, `Src source) :: !aliases
          | _, Some v -> aliases := (fd, `Val v) :: !aliases);
          go r
      | Syntax.Heredoc slot :: Syntax.W "\001H\002" :: r -> here := Some (slot, true); go r
      | Syntax.Heredoc slot :: r -> here := Some (slot, false); go r
      | _ :: r -> go r
      | [] -> Lwt.return_unit
    in
    go items >|= fun () ->
    let sink = function `Out->P.Sink_out|`Err->P.Sink_err|`Null->P.Sink_null|`Fd fd->P.Sink_descriptor fd|`File name->P.Sink_file name in
    {P.plan_input={P.input_file=Option.map(function`File name->P.Input_file name|`Str text->P.Input_string text)!infile;
      input_here= !here;input_descriptor= !infd};
     plan_output={P.output_one=sink !fd1;output_two=sink !fd2;file_buffers= !files};
     plan_aliases=List.map(fun(fd,value)->fd,(match value with`Val value->P.Alias_value(sink value)|`Src text->P.Alias_source text))!aliases}
