module O=Ocaml_pinbox_config_alias_reference
let copy text=Bytes.to_string(Bytes.of_string text)
let run original env=
 Hashtbl.clear(Vfs.entries Vfs.root);
 let target=Pinbox.config_file in let before=copy target in
 Fun.protect ~finally:(fun()->Bytes.blit_string before 0(Bytes.unsafe_of_string target)0(String.length before))
 (fun()->Bytes.set(Bytes.unsafe_of_string target)(String.length target-1)'z';
  ignore(Vfs.mkdir_p(Filename.dirname before));
  Vfs.write_file before "url http://127.0.0.1:80\ntoken OLD\n";
  Vfs.write_file target "url http://127.0.0.2:81\ntoken NEW\n";
  if original then let i=Lwt_main.run(O.configured env)in i.O.host,i.addr,i.port,i.token
  else let i=Lwt_main.run(Pinbox.configured env)in i.Pinbox.host,i.addr,i.port,i.token)
let ()=
 if Pinbox.config_file != Pinbox_config.config_file then failwith "configuration file lost canonical alias";
 List.iter(fun env->let expected=run true env and actual=run false env in
 if expected<>actual then begin
 let show(h,a,p,t)=Printf.sprintf"%s/%s:%d token=%s"h a p t in
 Printf.eprintf"old=%s current=%s\n"(show expected)(show actual);failwith "public config_file alias mutation changed behavior"end
 )[[];["PANTHEON_INBOX_TOKEN","ENV"];["PANTHEON_INBOX_URL","http://127.0.0.3:82"];
 ["PANTHEON_INBOX_TOKEN","ENV";"PANTHEON_INBOX_URL","http://127.0.0.3:82"]];
 Printf.printf"PASS: public Pinbox.config_file alias mutation and environment precedence match exact b10edaf.\n"
