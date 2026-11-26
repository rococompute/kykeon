(* Direct expressions from the previous facade retain the original native
   producer visibility, independently of the new projection publication. *)
module Before=struct
 let create, (default_termios, (_flag, (_icanon, (_echo, (_icrnl, (_onlcr, (_screen_text, (_screen_contains, _readable)))))))) = Tty_policy.commands
 let resize=Tty_root_runtime.resize
 let feed_byte,(write,(type_,(read,(reply,(_,_)))))=Tty_stream_native.commands
 let csi=Tty_root_runtime.csi_with reply
 let osc=Tty_root_runtime.osc_with reply
end
let require label value=if not value then failwith label
let collect()=Gc.full_major();Gc.full_major()
let measure f=collect();let start=Gc.allocated_bytes()in
 for _=1 to 1000 do ignore(Sys.opaque_identity(f()))done;Gc.allocated_bytes()-.start
let same label before after=let a=measure before and b=measure after in
 Printf.printf "%s %.0f/%.0f B\n%!"label a b;require label(a=b)
let buffer text=let b=Buffer.create 16 in Buffer.add_string b text;b
let ()=
 require "same projected creation and stream callbacks"
  (Before.create==Tty.create&&Before.default_termios==Tty.default_termios&&Before.feed_byte==Tty.feed_byte&&Before.write==Tty.write&&Before.read==Tty.read&&Before.reply==Tty.reply);
 same "tty create"(fun()->Before.create ~rows:2 ~cols:8())(fun()->Tty.create ~rows:2 ~cols:8());
 same "tty default termios"Before.default_termios Tty.default_termios;
 let old=Before.create ~rows:2 ~cols:8()and fresh=Tty.create ~rows:2 ~cols:8()in
 same "tty resize"(fun()->Before.resize old 2 8)(fun()->Tty.resize fresh 2 8);
 let parameter=buffer "1;2"in
 same "tty CSI"(fun()->Before.csi old parameter 'H')(fun()->Tty.csi fresh parameter 'H');
 let contents=buffer "0;title"in
 same "tty OSC"(fun()->Before.osc old contents)(fun()->Tty.osc fresh contents);
 let old=Before.create ~rows:2 ~cols:8()and fresh=Tty.create ~rows:2 ~cols:8()in
 same "tty write"(fun()->Before.write old "same payload")(fun()->Tty.write fresh "same payload");
 same "tty read empty"(fun()->Before.read old 16)(fun()->Tty.read fresh 16);
 print_endline "PASS: original projected callback objects and exact allocation across direct and compiler-owned TTY publications."
