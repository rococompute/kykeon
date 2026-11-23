(* Exact original0337857 compatibility/time/sleep command arms. *)
open Shell_clock_native
let rec run io stdin out kind args =
 let fail ?(rc=1) message=out.e message >|= fun ()->rc in
 let command io args ~stdin out=delegate io args ~stdin out in
 let opt_flags=Shell_output.opt_flags in let has flags c=List.mem c flags in let starts_with=Cmd.starts_with in let drop=Cmd.drop in
 match kind with
      | Command.Builtin_uname ->
          let fl, _ = opt_flags args in
          let fl = if fl = [] then [ 's' ] else if has fl 'a' then [ 's'; 'n'; 'r'; 'v'; 'm'; 'o' ] else fl in
          let part = function 's' -> Some "Linux" | 'n' -> Some "mirage" | 'r' -> Some "6.8.0-mirage" | 'v' -> Some "#1 SMP" | 'm' | 'p' | 'i' -> Some "aarch64" | 'o' -> Some "GNU/Linux" | _ -> None in
          out.o (String.concat " " (List.filter_map part (List.filter (fun c -> List.mem c fl) [ 's'; 'n'; 'r'; 'v'; 'm'; 'p'; 'i'; 'o' ])) ^ "\n") >|= fun () -> 0
      | Command.Builtin_whoami -> out.o "agent\n" >|= fun () -> 0
      | Command.Builtin_hostname -> out.o "mirage\n" >|= fun () -> 0
      | Command.Builtin_nproc -> out.o "1\n" >|= fun () -> 0
      | Command.Builtin_id ->
          let fl, _ = opt_flags args in
          out.o ((if has fl 'u' then (if has fl 'n' then "agent" else "1000") else if has fl 'g' then (if has fl 'n' then "agent" else "1000") else if has fl 'G' then (if has fl 'n' then "agent" else "1000") else "uid=1000(agent) gid=1000(agent) groups=1000(agent)") ^ "\n") >|= fun () -> 0
      | Command.Builtin_sleep ->
          let s = List.fold_left (fun acc x -> let v = try float_of_string (let k = String.length x in if k > 1 && String.contains "smhd" x.[k - 1] then String.sub x 0 (k - 1) else x) with _ -> 0. in let mult = let k = String.length x in if k > 0 then (match x.[k - 1] with 'm' -> 60. | 'h' -> 3600. | 'd' -> 86400. | _ -> 1.) else 1. in acc +. (v *. mult)) 0. args in
          Mirage_sleep.ns (Int64.of_float (s *. 1e9)) >|= fun () -> 0
      | Command.Builtin_timeout -> (
          let rec strip = function ("-s" | "--signal" | "-k" | "--kill-after") :: _ :: r -> strip r | a :: r when starts_with "-" a && String.length a > 1 && not (String.for_all (function '0' .. '9' | '.' -> true | _ -> false) (drop 1 a)) -> strip r | r -> r in
          match strip args with
          | _duration :: (_ :: _ as cmd) -> command io cmd ~stdin out
          | _ -> fail ~rc:125 "timeout: missing operand\n")
      | Command.Builtin_time -> (
          let t0 = !Vfs.now () in
          let cmd = match args with "-p" :: r -> r | r -> r in
          (if cmd = [] then Lwt.return 0 else command io cmd ~stdin out) >>= fun rc ->
          let dt = !Vfs.now () -. t0 in
          out.e (Printf.sprintf "\nreal\t%dm%.3fs\nuser\t0m0.000s\nsys\t0m0.000s\n" (int_of_float (dt /. 60.)) (Float.rem dt 60.)) >|= fun () -> rc)
      | _ -> invalid_arg "clock reference category"
