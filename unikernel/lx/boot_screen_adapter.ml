(* Terminal and buffer access; Source chooses byte translation and framing. *)
module P=Boot_screen
let native={P.length=String.length;get=String.get;create=Buffer.create;
 add=(fun buffer byte->Buffer.add_char buffer byte;buffer);contents=Buffer.contents}
type operations={screen:unit->string;write:string->unit}
let rec render state=match P.step native state with P.More next->render next|P.Done text->text
let show ops label=let text=ops.screen()in ops.write(render(P.start native label text))
