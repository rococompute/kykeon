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

let redirect effects ~persist ~delimiter items =
 let saved_channels=effects.A.channels()and saved_piped=effects.A.piped()in
 scan effects.A.scanner items >>=fun state->
 let input=state.P.plan_input and output=state.P.plan_output in
 let infile=input.P.input_file and here=input.P.input_here and infd=input.P.input_descriptor in
 let files=output.P.file_buffers in
 let writer=function
 |P.Sink_out->effects.A.stdout()|P.Sink_err->effects.A.stderr()|P.Sink_null->effects.A.null_writer()
 |P.Sink_descriptor fd->effects.A.descriptor_writer fd
 |P.Sink_file name->let(_,buffer)=List.assoc name files in effects.A.buffer_writer buffer
 in
 List.iter(fun(fd,alias)->match alias with
 |P.Alias_value value->let channel=effects.A.channel fd in let output=writer value in effects.A.set_channel fd(effects.A.channel_output channel output)
 |P.Alias_source"-"->effects.A.set_channel fd(effects.A.closed())
 |P.Alias_source source->Option.iter(fun source->effects.A.set_channel fd(effects.A.channel source))(effects.A.scanner.parse source)) (List.rev state.P.plan_aliases);
 let stderr=writer output.P.output_two in let stdout=writer output.P.output_one in
 (if persist then match infile with
 |Some(P.Input_file word)->effects.A.scanner.expand word >|=fun words->
   let data=lazy(effects.A.read_file(String.concat" "words)>|=function Ok text->text|Error _->"")in
   let offset=ref 0 in
   let read count=Lazy.force data>|=fun text->
    let count=min count(max 0(String.length text- !offset))in
    let chunk=String.sub text !offset count in offset:= !offset+count;chunk
   in effects.A.set_channel 0(effects.A.read_channel read)
 |_ -> Lwt.return_unit else Lwt.return_unit)>>=fun()->
 if here<>None || infile<>None then effects.A.put_piped true;
 let source=match here,infile,infd with
 |Some(slot,true),_,_->(fun()->effects.A.scanner.expand(effects.A.encode(effects.A.slot slot))>|=String.concat"")
 |Some(slot,false),_,_->(fun()->Lwt.return(effects.A.slot slot))
 |None,Some(P.Input_file word),_->(fun()->effects.A.scanner.expand word >>=fun words->effects.A.read_file(String.concat" "words)>|=function Ok text->text|Error _->"")
 |None,Some(P.Input_string word),_->(fun()->effects.A.scanner.expand word>|=fun words->String.concat" "words^"\n")
 |None,None,Some fd->(fun()->let buffer=effects.A.scanner.buffer()in
   let rec slurp()=effects.A.read_descriptor fd (if delimiter=None then 65536 else 1)>>=fun text->
    if text=""then Lwt.return(effects.A.contents buffer)else
    (effects.A.append buffer text;
     if Option.fold~none:false~some:(fun delimiter->effects.A.contains text delimiter)delimiter then Lwt.return(effects.A.contents buffer)else slurp())
   in slurp())
 |None,None,None->effects.A.stdin
 in
 (match infile with
 |Some(P.Input_file word)->effects.A.scanner.expand word >>=fun words->let path=String.concat" "words in
   if effects.A.present path then Lwt.return true else effects.A.report("sh: "^path^": No such file or directory\n")>|=fun()->false
 |_ -> Lwt.return true)>>=fun input_ok->
 let flush_all()=Lwt_list.iter_s(fun(path,(append,buffer))->effects.A.write_file append path(effects.A.contents buffer))files in
 let precreate()=Lwt_list.iter_s(fun(path,(append,_))->
  if append then Lwt.return_unit else if effects.A.present path then Lwt.return_unit
  else try effects.A.write_file false path""with error->if effects.A.is_vfs_error error then Lwt.return_unit else raise error)files in
 let missing=List.find_map(fun(path,_)->try effects.A.parent path;None with error->if effects.A.is_vfs_error error then Some path else raise error)files in
 match missing with
 |Some path->effects.A.put_channels saved_channels;effects.A.report("sh: "^path^": No such file or directory\n")>|=fun()->1
 |None->if not input_ok then(effects.A.put_channels saved_channels;effects.A.put_piped saved_piped;Lwt.return 1)else
 precreate()>>=fun()->Lwt.finalize
  (fun()->effects.A.body source stdout stderr >>=fun status->flush_all()>|=fun()->status)
  (fun()->if not persist then effects.A.put_channels saved_channels;effects.A.put_piped saved_piped;Lwt.return_unit)
