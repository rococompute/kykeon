module C = Shell_command
module R = Ocaml_shell_command_reference
let label = function
  | C.Builtin_true -> "Builtin_true"
  | C.Builtin_false -> "Builtin_false"
  | C.Builtin_builtin -> "Builtin_builtin"
  | C.Builtin_git -> "Builtin_git"
  | C.Builtin_pantheon_inbox -> "Builtin_pantheon_inbox"
  | C.Builtin_eval -> "Builtin_eval"
  | C.Builtin_source -> "Builtin_source"
  | C.Builtin_unset -> "Builtin_unset"
  | C.Builtin_export -> "Builtin_export"
  | C.Builtin_set -> "Builtin_set"
  | C.Builtin_shift -> "Builtin_shift"
  | C.Builtin_exit -> "Builtin_exit"
  | C.Builtin_return -> "Builtin_return"
  | C.Builtin_break -> "Builtin_break"
  | C.Builtin_continue -> "Builtin_continue"
  | C.Builtin_read -> "Builtin_read"
  | C.Builtin_double_test -> "Builtin_double_test"
  | C.Builtin_arithmetic -> "Builtin_arithmetic"
  | C.Builtin_let -> "Builtin_let"
  | C.Builtin_trap -> "Builtin_trap"
  | C.Builtin_compgen -> "Builtin_compgen"
  | C.Builtin_shopt -> "Builtin_shopt"
  | C.Builtin_sh -> "Builtin_sh"
  | C.Builtin_echo -> "Builtin_echo"
  | C.Builtin_printf -> "Builtin_printf"
  | C.Builtin_pwd -> "Builtin_pwd"
  | C.Builtin_cd -> "Builtin_cd"
  | C.Builtin_tee -> "Builtin_tee"
  | C.Builtin_ls -> "Builtin_ls"
  | C.Builtin_mkdir -> "Builtin_mkdir"
  | C.Builtin_rm -> "Builtin_rm"
  | C.Builtin_touch -> "Builtin_touch"
  | C.Builtin_test -> "Builtin_test"
  | C.Builtin_cat -> "Builtin_cat"
  | C.Builtin_head -> "Builtin_head"
  | C.Builtin_tail -> "Builtin_tail"
  | C.Builtin_wc -> "Builtin_wc"
  | C.Builtin_grep -> "Builtin_grep"
  | C.Builtin_egrep -> "Builtin_egrep"
  | C.Builtin_fgrep -> "Builtin_fgrep"
  | C.Builtin_rg -> "Builtin_rg"
  | C.Builtin_ugrep -> "Builtin_ugrep"
  | C.Builtin_bfs -> "Builtin_bfs"
  | C.Builtin_sed -> "Builtin_sed"
  | C.Builtin_find -> "Builtin_find"
  | C.Builtin_xargs -> "Builtin_xargs"
  | C.Builtin_sort -> "Builtin_sort"
  | C.Builtin_uniq -> "Builtin_uniq"
  | C.Builtin_cut -> "Builtin_cut"
  | C.Builtin_tr -> "Builtin_tr"
  | C.Builtin_seq -> "Builtin_seq"
  | C.Builtin_tac -> "Builtin_tac"
  | C.Builtin_rev -> "Builtin_rev"
  | C.Builtin_paste -> "Builtin_paste"
  | C.Builtin_comm -> "Builtin_comm"
  | C.Builtin_diff -> "Builtin_diff"
  | C.Builtin_cmp -> "Builtin_cmp"
  | C.Builtin_mktemp -> "Builtin_mktemp"
  | C.Builtin_md5sum -> "Builtin_md5sum"
  | C.Builtin_date -> "Builtin_date"
  | C.Builtin_nl -> "Builtin_nl"
  | C.Builtin_cp -> "Builtin_cp"
  | C.Builtin_type -> "Builtin_type"
  | C.Builtin_command_args -> "Builtin_command_args"
  | C.Builtin_command_path -> "Builtin_command_path"
  | C.Builtin_which -> "Builtin_which"
  | C.Builtin_env -> "Builtin_env"
  | C.Builtin_printenv -> "Builtin_printenv"
  | C.Builtin_uname -> "Builtin_uname"
  | C.Builtin_whoami -> "Builtin_whoami"
  | C.Builtin_hostname -> "Builtin_hostname"
  | C.Builtin_nproc -> "Builtin_nproc"
  | C.Builtin_id -> "Builtin_id"
  | C.Builtin_sleep -> "Builtin_sleep"
  | C.Builtin_timeout -> "Builtin_timeout"
  | C.Builtin_time -> "Builtin_time"
  | C.Builtin_expr -> "Builtin_expr"
  | C.Builtin_basename -> "Builtin_basename"
  | C.Builtin_dirname -> "Builtin_dirname"
  | C.Builtin_realpath -> "Builtin_realpath"
  | C.Builtin_chmod -> "Builtin_chmod"
  | C.Builtin_apply_patch -> "Builtin_apply_patch"
  | C.Builtin_stat -> "Builtin_stat"
  | C.Builtin_ln -> "Builtin_ln"
  | C.Builtin_file -> "Builtin_file"
  | C.Builtin_yes -> "Builtin_yes"
  | C.Builtin_external -> "Builtin_external"
let names = ["((";".";":";"[";"[[";"alias";"apply_patch";"applypatch";"b2sum";"basename";"bash";"bfs";"bind";"break";"builtin";"cat";"cd";"chmod";"cmp";"comm";"command";"compdef";"compgen";"complete";"continue";"cp";"cut";"dash";"date";"declare";"diff";"dirname";"disown";"echo";"egrep";"enable";"env";"eval";"exit";"export";"expr";"false";"fgrep";"file";"find";"git";"grep";"hash";"head";"hostname";"id";"jobs";"let";"ln";"local";"ls";"md5sum";"mkdir";"mktemp";"mv";"nl";"nproc";"pantheon-inbox";"paste";"printenv";"printf";"pwd";"read";"readlink";"readonly";"realpath";"return";"rev";"rg";"rm";"rmdir";"sed";"seq";"set";"setopt";"sh";"sha1sum";"sha224sum";"sha256sum";"sha384sum";"sha512sum";"shift";"shopt";"sleep";"sort";"source";"stat";"tac";"tail";"tee";"test";"time";"timeout";"touch";"tr";"trap";"true";"type";"typeset";"ugrep";"ulimit";"umask";"unalias";"uname";"uniq";"unset";"unsetopt";"wait";"wc";"which";"whoami";"xargs";"yes";"zsh"]
exception Probe_failure
let checked = ref 0
let capture raises reply f =
  let calls = ref [] in
  let query name = calls := name :: !calls; if raises then raise Probe_failure else reply in
  let value = try Ok (f query) with Probe_failure -> Error () in
  value, List.rev !calls
let check name args =
  List.iter (fun (raises,reply) ->
    let expected = capture raises reply (fun query -> R.classify query name args) in
    let actual = capture raises reply (fun query -> label (C.classify (fun () -> query "jj") name args)) in
    incr checked;
    if expected <> actual then failwith ("shell command selection differs: " ^ String.escaped name)
  ) [false,false;false,true;true,false]
let () =
  let arguments = [[];[""];["echo"];["-p"];["-p";"echo"];["--";"echo"];["-";"x"];["-v"];["-V"];["-p";""];["\000"];["-p";"echo";"more"]] in
  List.iter (fun name -> List.iter (check name) arguments) (names @ ["";"unknown";"/bin/echo";"TRUE";"git\000";"command "]);
  for a = 0 to 255 do
    check (String.make 1 (Char.chr a)) ["-p";"echo"];
    for b = 0 to 255 do check (String.init 2 (function 0 -> Char.chr a | _ -> Char.chr b)) [] done
  done;
  let rng = Random.State.make [|0x434f4d4d;0x534f4d41|] in
  for _ = 1 to 20000 do
    let name = String.init (Random.State.int rng 64) (fun _ -> Char.chr (Random.State.int rng 256)) in
    let args = List.init (Random.State.int rng 8) (fun _ -> String.init (Random.State.int rng 12) (fun _ -> Char.chr (Random.State.int rng 256))) in
    check name args
  done;
  List.iter (fun arg -> check "command" [arg;"tail"]) (List.init 256 (fun n -> String.make 1 (Char.chr n)));
  check (String.make 1048576 'x') [];
  Printf.printf "PASS: %d shell command selections and ordered PATH-query traces match original OCaml, including guarded command options, every short byte string and query failures.\n" !checked
