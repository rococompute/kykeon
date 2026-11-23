(* Isolated native RSS benchmark: run each mode as a fresh process under time -l. *)
let () =
 let mode=Sys.argv.(1) and size=int_of_string Sys.argv.(2) in
 let input=String.make size 'x' in
 let result=match mode with
 | "old-parse" -> (match Ocaml_pinbox_json_reference.parse_json ("\""^input^"\"") with Ocaml_pinbox_json_reference.Str s->s|_->assert false)
 | "new-parse" -> (match Pinbox.parse_json ("\""^input^"\"") with Pinbox.Str s->s|_->assert false)
 | "old-quote" -> Ocaml_pinbox_json_reference.quote input
 | "new-quote" -> Pinbox.quote input
 | _ -> invalid_arg "mode" in
 Printf.printf "%s %d -> %d bytes\n%!" mode size (String.length result)
