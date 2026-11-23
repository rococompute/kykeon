(* Exact persistent helper from pre-port 5b9abda; canonical effects and checked slice bridge. *)
open Lwt.Infix
include Ocaml_shell_redirection_adapter_reference
let persistent_channel effects path=
 let data=lazy(file_data effects(path()))and offset=ref 0 in
 let native={get_offset=(fun()-> !offset);put_offset=(fun value->offset:=value);substring=String.sub}in
 let read count=Lazy.force data >|=fun text->run_slice native(P.persistent_slice Fun.id count text)in
 effects.read_channel read
