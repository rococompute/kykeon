module S=Shell_state
module R=Ocaml_shell_state_reference
let model (io:R.io) : int S.shell_state={
 S.state_cwd=io.cwd;state_env=io.env;state_pos=io.pos;state_arg0=io.arg0;state_funcs=io.funcs;
 state_status=io.status;state_errexit=io.errexit;state_nounset=io.nounset;state_xtrace=io.xtrace;
 state_pipefail=io.pipefail;state_cond=io.cond;state_locals=io.locals;state_subst_status=io.subst_status;state_exit_trap=io.exit_trap}
let make mode word = {
 R.cwd="/work";env=["a","first";"a","second";"empty","";"1","shadow";"-bad","x";"+bad","y"];
 pos=["one";"two words";""];arg0="runner";funcs=["a",11;"a",22;"f",33];status=word;
 errexit=mode land 1<>0;nounset=mode land 2<>0;xtrace=mode land 4<>0;pipefail=mode land 8<>0;
 cond=word;locals=(if mode land 16=0 then []else[["a",Some"original";"missing",None]]);
 subst_status=word lxor 57;exit_trap=(if mode land 32<>0 then Some"original trap"else None)
}
let checked=ref 0
let same label expected actual=incr checked;if expected<>actual then failwith("shell state differs: "^label^" #"^string_of_int !checked)
let outcome f=try Ok(f())with Failure message->Error("failure:"^message)|Invalid_argument message->Error("invalid:"^message)
let get state key=match S.value_get int_of_string_opt string_of_int Fun.id Shell.natural_index state key with
 | S.Value_found value->value|S.Value_failure message->failwith message|S.Value_invalid message->invalid_arg message
let check mode word arguments =
 let io=make mode word in let initial=model io in
 List.iter(fun key->same ("get "^String.escaped key)(outcome(fun()->R.io_get io key))(outcome(fun()->get initial key)))
   ["?";"#";"@";"*";"$";"!";"-";"0";"00";"000";"1";"2";"3";"4";"9999999999999999999999999";"a";"empty";"missing";""];
 List.iter(fun name->
   let io=make mode word in R.assign_builtin io name arguments;
   same ("assign "^name)(model io)(S.assign_builtin initial name arguments)
 ) ["export";"local";"readonly";"declare";"typeset";"unknown"];
 let io=make mode word in ignore(R.unset io arguments);same "unset"(model io)(S.unset_builtin initial arguments);
 let io=make mode word in R.set_options io arguments;same "set"(model io)(S.set_arguments initial arguments);
 let io=make mode word in let rc=R.shift io arguments in same "shift"(model io,rc)(S.shift_positions int_of_string_opt Fun.id initial arguments);
 same "exit"(R.exit_status(make mode word)arguments)(S.exit_status int_of_string_opt word arguments);
 same "levels"(R.loop_levels arguments)(S.loop_levels int_of_string_opt arguments);
 let io=make mode word in ignore(R.trap io arguments);same "trap"(model io)(S.trap initial arguments);
 List.iter(fun key->
   let io=make mode word in R.set_var io key "value";same "set var"(model io)(S.set_var initial key "value");
   let io=make mode word in R.unset_var io key;same "unset var"(model io)(S.unset_var initial key);
   let io=make mode word in R.make_local io key;same "local"(model io)(S.make_local initial key)
 ) ["a";"missing";"new";""];
 let saved=make (mode lxor 63)(word lxor 17)in saved.env<-["saved","yes"];saved.pos<-["saved"];
 let io=make mode word in R.restore_scope saved io;same "scope"(model io)(S.restore_scope(model saved)initial)
let () =
 let arguments=[[];[""];["a"];["a=changed"];["a+=tail";"a+=end"];["new=one";"new+=two";"empty="];
  ["-p"];["-f";"a"];["-v";"a"];["-f";"-v";"a";"a"];["-";"+bad";"-bad";"a";"a"];
  ["--";"new";"-e"];["-o"];["+o"];["-o";"pipefail";"+eux";"--";"rest"];
  ["-eoxo";"xtrace";"nounset";"next"];["-oooo";"errexit";"unknown";"nounset";"pipefail"];
  ["+o";"xtrace";"-exu"];["-o";"--";"end"];["7"];["-1"];["bad"];["99999999999999999999999"];
  ["echo action";"exit"];["-";"SIGEXIT"];["";"0"];["-p";"EXIT"];["-l"];["other";"INT"]]in
 List.iter(fun mode->List.iter(fun word->List.iter(check mode word)arguments)
   [min_int;-1;0;1;255;256;max_int]) [0;1;2;3;7;15;16;31;32;63];
 let initial=model(make 63 max_int)in
 for n=0 to 255 do let key=String.make 1(Char.chr n)in
   same "byte key"(outcome(fun()->R.io_get(make 63 max_int)key))(outcome(fun()->get initial key));
   check (n mod 64) max_int ["action";key];check(n mod 64)(-1)["-"^key;"errexit";"next"]
 done;
 let rng=Random.State.make[|0x53544154;0x534f4d41|]in
 let word()=Random.State.bits rng lxor(Random.State.bits rng lsl 30)lxor(Random.State.int rng 8 lsl 60)in
 let vocabulary=[|"a";"f";"missing";"new";"a=x";"a+=y";"--";"-e";"+u";"-o";"+o";"-exoo";
   "errexit";"nounset";"xtrace";"pipefail";"EXIT";"-f";"-v";"";"00";"-1";"9999999999999999999999"|]in
 for _=1 to 10000 do
   let arguments=List.init(Random.State.int rng 16)(fun _->if Random.State.int rng 5=0 then
      String.init(Random.State.int rng 16)(fun _->Char.chr(Random.State.int rng 256))else vocabulary.(Random.State.int rng(Array.length vocabulary)))in
   check(Random.State.int rng 64)(word())arguments
 done;
 let huge=String.make 1048576 '9'in same "oversize numeric key"(outcome(fun()->R.io_get(make 0 0)huge))(outcome(fun()->get initial huge));
 check 0 0 ["-"^String.make 1048576 'e'];
 Printf.printf "PASS: %d shell-state values/errors and complete state transitions match original OCaml, including bindings, locals, scopes, option bundles, numeric boundaries and trap updates.\n" !checked

let () =
  let io = Shell.make_io ~read:(fun _ _ -> Lwt.return "")
    ~write:(fun _ _ -> Lwt.return_unit) ~cwd:"/" ~env:[("old", "value")]
    ~action:(fun ~cwd:_ _ ~stdin:_ -> Lwt.return_none) () in
  let out = { Shell.o = (fun _ -> Lwt.return_unit); e = (fun _ -> Lwt.return_unit) } in
  let run args = Lwt.state (Shell.command io args ~stdin:Cmd.no_input out) in
  same "public unset status" (Lwt.Return 0) (run ["unset"; "old"]);
  same "public unset writes before return" None (List.assoc_opt "old" io.state.S.state_env);
  let trap = Bytes.to_string (Bytes.of_string "echo trap") in
  same "public trap status" (Lwt.Return 0) (run ["trap"; trap; "EXIT"]);
  same "public trap writes original value before return" true
    (match io.state.S.state_exit_trap with Some value -> value == trap | None -> false);
  let suffix = ["next"; "last"] in
  io.state <- S.with_pos io.state ("first" :: suffix);
  same "public shift status" (Lwt.Return 0) (run ["shift"; "1"]);
  same "public shift writes borrowed suffix before return" true (io.state.S.state_pos == suffix);
  Printf.printf "PASS: public unset, trap and shift publish their native state before returning.\n"
