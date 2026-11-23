(* Exact a688eac utility branches; only the enclosing invocation and test-only
   renderer facade differ. The frozen original text is retained alongside it. *)
open Shell
open Lwt.Infix
let printf_format=Shell_utilities_probe.printf_format
let echo_escapes=Shell_utilities_probe.echo_escapes
let run io out utility args=
 let fail ?(rc=1) text=out.e text >|=fun()->rc in
 match utility with
      | Command.Builtin_echo ->
          let rec flags n e = function
            | a :: r when String.length a > 1 && a.[0] = '-' && String.for_all (fun c -> c = 'n' || c = 'e' || c = 'E') (drop 1 a) ->
                flags (n || String.contains a 'n') (if String.contains a 'e' then true else if String.contains a 'E' then false else e) r
            | r -> (n, e, r)
          in
          let no_nl, esc, words = flags false false args in
          let s = String.concat " " words in
          let s, stop = if esc then echo_escapes s else (s, false) in
          out.o (s ^ if no_nl || stop then "" else "\n") >|= fun () -> 0
      | Command.Builtin_printf -> (
          let var, args = match args with "-v" :: v :: r -> (Some v, r) | r -> (None, r) in
          let args = match args with "--" :: r -> r | r -> r in
          match args with
          | [] -> fail ~rc:2 "printf: usage: printf [-v var] format [arguments]\n"
          | fmt :: rest ->
              let s, errors = printf_format fmt rest in
              (match var with Some v -> set_var io v s; Lwt.return_unit | None -> out.o s) >>= fun () ->
              Lwt_list.iter_s (fun e -> out.e ("printf: " ^ e ^ "\n")) errors >|= fun () -> if errors = [] then 0 else 1)
      | Command.Builtin_basename -> (
          let strip_slash s = let k = ref (String.length s) in while !k > 1 && s.[!k - 1] = '/' do decr k done; String.sub s 0 !k in
          let base s = let s = strip_slash s in if s = "/" then "/" else match String.rindex_opt s '/' with Some i -> drop (i + 1) s | None -> s in
          let cut_suffix sfx b = if sfx <> "" && b <> sfx && Cmd.ends_with sfx b then String.sub b 0 (String.length b - String.length sfx) else b in
          let rec opts multi sfx zero = function
            | "-a" :: r | "--multiple" :: r -> opts true sfx zero r
            | "-s" :: s :: r -> opts true s zero r
            | a :: r when starts_with "--suffix=" a -> opts true (drop 9 a) zero r
            | "-z" :: r -> opts multi sfx true r
            | "--" :: r -> (multi, sfx, zero, r)
            | r -> (multi, sfx, zero, r)
          in
          match opts false "" false args with
          | _, _, _, [] -> fail "basename: missing operand\n"
          | false, _, zero, [ n ] -> out.o (base n ^ if zero then "\000" else "\n") >|= fun () -> 0
          | false, _, zero, [ n; sfx ] -> out.o (cut_suffix sfx (base n) ^ if zero then "\000" else "\n") >|= fun () -> 0
          | false, _, _, _ :: _ :: extra :: _ -> fail ("basename: extra operand '" ^ extra ^ "'\n")
          | true, sfx, zero, names -> out.o (String.concat "" (List.map (fun n -> cut_suffix sfx (base n) ^ if zero then "\000" else "\n") names)) >|= fun () -> 0)
      | Command.Builtin_dirname -> (
          let dir s =
            let strip s = let k = ref (String.length s) in while !k > 1 && s.[!k - 1] = '/' do decr k done; String.sub s 0 !k in
            let s = strip s in
            match String.rindex_opt s '/' with None -> "." | Some 0 -> "/" | Some i -> strip (String.sub s 0 i)
          in
          match List.filter (fun a -> a <> "-z" && a <> "--zero" && a <> "--") args with
          | [] -> fail "dirname: missing operand\n"
          | names -> out.o (String.concat "" (List.map (fun n -> dir n ^ "\n") names)) >|= fun () -> 0)
      | _->invalid_arg "utility reference command"
