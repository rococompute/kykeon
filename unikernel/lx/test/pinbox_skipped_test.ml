module O=Ocaml_pinbox_skipped_reference
let fresh text=Bytes.to_string(Bytes.of_string text)
let entry path=
 let h=Bytes.make 512 '\000'in
 Bytes.blit_string path 0 h 0(String.length path);
 Bytes.blit_string"0000644"0 h 100 7;Bytes.blit_string"00000000001"0 h 124 11;
 Bytes.set h 156 '0';Bytes.blit_string"ustar"0 h 257 5;
 Bytes.to_string h^"x"^String.make 511 '\000'
let paths=[".git/f";".vcs/f";".jj/f";".hg/f";"src/.git/nested";"src/.vcs/nested"]
let archive=String.concat""(List.map(fun path->entry("checkout/"^path))paths)^String.make 512 '\000'
let setup()=
 Hashtbl.clear(Vfs.entries Vfs.root);
 ignore(Vfs.mkdir_p "/tree/src/.git");ignore(Vfs.mkdir_p "/tree/src/.vcs");
 List.iter(fun name->ignore(Vfs.mkdir_p("/tree/"^fresh name)))[".git";".vcs";".jj";".hg"];
 List.iter(fun path->Vfs.install("/tree/"^fresh path)(Vfs.new_file"x"))paths
let mutate skipped replacements body=
 let saved=List.map fresh skipped in
 Fun.protect ~finally:(fun()->List.iter2(fun target before->Bytes.blit_string before 0(Bytes.unsafe_of_string target)0(String.length before))skipped saved)
 (fun()->List.iter2(fun target text->Bytes.blit_string text 0(Bytes.unsafe_of_string target)0(String.length text))skipped replacements;body())
let run original replacements=
 setup();let skipped=if original then O.skipped else Pinbox.skipped in
 mutate skipped replacements(fun()->
 let walked=if original then List.map(fun entry->entry.O.path)(Lwt_main.run(O.walk "/tree"""[]))
  else List.map(fun entry->entry.Pinbox.path)(Lwt_main.run(Pinbox.walk "/tree"""[]))in
 let archived=if original then List.map(fun entry->entry.O.path)(O.files_of archive)
  else List.map(fun entry->entry.Pinbox.path)(Pinbox.files_of archive)in walked,archived)
let ()=
 if Pinbox.skipped != Pinbox_walk.skipped || Pinbox.skipped != Pinbox_archive_adapter.native.Pinbox_archive.native_skipped then
  failwith "public walk/archive skipped lists lost canonical alias";
 List.iter(fun replacements->
 let expected=run true replacements and actual=run false replacements in
 if expected<>actual then begin
  let dump label(walked,archived)=Printf.eprintf"%s walk=[%s] archive=[%s]\n"label(String.concat";"walked)(String.concat";"archived)in
  dump"old"expected;dump"current"actual;failwith"public skipped alias mutation changed behavior"end
 )[[".git";".jj"];[".vcs";".jj"];[".git";".hg"];[".vcs";".hg"]];
 Printf.printf"PASS: public Pinbox.skipped string aliases affect walk/archive together, matching exact b10edaf.\n"
