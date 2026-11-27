module A(X:module type of Before)=struct end
module B(X:module type of After)=struct end
module AB=A(After)
module BA=B(Before)
let require name value=if not value then failwith name
let[@inline never] allocated make=
 Gc.full_major();let start=Gc.allocated_bytes()in
 for _=1 to 1000 do ignore(Sys.opaque_identity(make()))done;
 Gc.allocated_bytes()-.start
let allocation label old fresh=
 let a=allocated old and b=allocated fresh in
 Printf.printf "%s allocation %.0f/%.0f B\n%!" label a b;require label(a=b)
let ctx:Before.ctx={cwd="/";env=["KEY","value"];out=(fun _->Lwt.return_unit);err=(fun _->Lwt.return_unit);
 stdin=(fun()->Lwt.return "input");piped=true;run=(fun _~stdin:_~out:_->Lwt.return 0)}
let spec=[(["n";"number"],Before.Req);(["v";"verbose"],Before.No)]
let owner_window read=
 let weak=Weak.create 1 and kept=ref None in
 let[@inline never] create()=
  let owner=Bytes.make 1048576 'x'in Weak.set weak 0(Some owner);
  let ctx={ctx with Before.stdin=(fun()->require"original input owner"(Bytes.length owner=1048576);Lwt.return "input")}in
  kept:=Some(read ctx)
 in
 create();Gc.full_major();Gc.full_major();let live=Weak.check weak 0 in
 let[@inline never] invoke()=match !kept with Some f->ignore(f "-")|None->assert false in
 invoke();kept:=None;Gc.full_major();Gc.full_major();live,Weak.check weak 0
let ()=
 require"original direct function objects"(
  Before.no_input==After.no_input && Before.has==After.has && Before.value==After.value && Before.values==After.values &&
  Before.getenv==After.getenv && Before.abs==After.abs && Before.read_path==After.read_path && Before.write_path==After.write_path &&
  Before.int_value==After.int_value && Before.usage==After.usage && Before.builtin_image==After.builtin_image &&
  Before.sorted_entries==After.sorted_entries && Before.is_binary==After.is_binary && Before.getopt==After.getopt);
 require"original getopt tuple member"(After.getopt==snd Cmd_getopt_native.native_commands);
 let bytes=Bytes.make 64 'b'in
 require"generic option keys/payloads"(Before.has[bytes,7]bytes=After.has[bytes,7]bytes && After.value[7,Some bytes]7=Some bytes);
 require"generic payload identity"(Option.get(After.value[7,Some bytes]7)==bytes && List.hd(After.values[7,Some bytes]7)==bytes);
 require"generic usage result"(Lwt_main.run(After.usage ctx "cmd" "error" bytes)==bytes && Lwt_main.run(After.usage ctx "cmd" "error" 7)=7);
 let before=owner_window Before.read_path and after=owner_window After.read_path in
 require"natural partial input ownership"(before=after && fst before && not(snd before));
 allocation"lines"(fun()->Before.lines "a\nb\n")(fun()->After.lines "a\nb\n");
 allocation"unlines"(fun()->Before.unlines["a";"b"])(fun()->After.unlines["a";"b"]);
 allocation"starts"(fun()->Before.starts_with "a" "abc")(fun()->After.starts_with "a" "abc");
 allocation"ends"(fun()->Before.ends_with "c" "abc")(fun()->After.ends_with "c" "abc");
 allocation"drop"(fun()->Before.drop 1 "abc")(fun()->After.drop 1 "abc");
 allocation"join"(fun()->Before.join "/a" "b")(fun()->After.join "/a" "b");
 allocation"no input"(fun()->Before.no_input())(fun()->After.no_input());
 allocation"has"(fun()->Before.has[1,7]1)(fun()->After.has[1,7]1);
 allocation"value"(fun()->Before.value[1,Some bytes]1)(fun()->After.value[1,Some bytes]1);
 allocation"values"(fun()->Before.values[1,Some bytes]1)(fun()->After.values[1,Some bytes]1);
 allocation"getenv"(fun()->Before.getenv ctx "KEY")(fun()->After.getenv ctx "KEY");
 allocation"absolute"(fun()->Before.abs ctx "a/../b")(fun()->After.abs ctx "a/../b");
 allocation"read input"(fun()->Before.read_path ctx "-")(fun()->After.read_path ctx "-");
 allocation"read partial"(fun()->Before.read_path ctx)(fun()->After.read_path ctx);
 allocation"write partial"(fun()->Before.write_path ~append:true ctx)(fun()->After.write_path ~append:true ctx);
 allocation"integer value"(fun()->Before.int_value[1,Some"42"]1~default:7)(fun()->After.int_value[1,Some"42"]1~default:7);
 allocation"integer partial"(fun()->Before.int_value[1,Some"42"]1)(fun()->After.int_value[1,Some"42"]1);
 allocation"generic usage"(fun()->Before.usage ctx "cmd" "error" bytes)(fun()->After.usage ctx "cmd" "error" bytes);
 allocation"strerror"(fun()->Before.strerror 2)(fun()->After.strerror 2);
 allocation"builtin image"(fun()->Before.builtin_image "hello")(fun()->After.builtin_image "hello");
 allocation"sorted entries"(fun()->Before.sorted_entries Vfs.root)(fun()->After.sorted_entries Vfs.root);
 allocation"binary"(fun()->Before.is_binary "hello")(fun()->After.is_binary "hello");
 allocation"getopt"(fun()->Before.getopt spec["-v";"--number=7";"tail"])(fun()->After.getopt spec["-v";"--number=7";"tail"]);
 allocation"getopt labels"(fun()->Before.getopt~stop_at_operand:true~numeric:"n"spec["-7";"tail"])(fun()->After.getopt~stop_at_operand:true~numeric:"n"spec["-7";"tail"]);
 allocation"facade initialization"(fun()->let module M=Before_build.Make()in M.lines)
  (fun()->let module M=After_build.Make()in M.lines);
 print_endline"PASS: complete Cmd API, original function objects, generic aliases and payloads, getopt labels/member identity, natural input ownership and exact allocation."
