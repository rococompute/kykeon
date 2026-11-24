(* Native byte cursors and Buffer identity; Source owns every encoder choice. *)
module P=Shell_heredoc
let writes={P.put=(fun buffer char->Buffer.add_char buffer char;buffer);append=(fun buffer text->Buffer.add_string buffer text;buffer)}
type callbacks={mark:char->string->unit;add:string->unit}
let callbacks buffer={mark=(fun kind payload->ignore(P.marker writes buffer kind payload));add=(fun text->ignore(writes.P.append buffer text))}
let primitives scan={P.write_ops=writes;length=String.length;buffer=Buffer.create;make_callbacks=callbacks;
 get=String.get;index=String.index_from_opt;sub0=String.sub;contents=Buffer.contents;
 scan=(fun body position quoted callbacks->scan body position~quoted~mark:callbacks.mark~add:callbacks.add)}
let run native body=
 let state=P.start native body in
 let rec loop buffer position=match P.step native body state.P.limit buffer state.P.callbacks position with
 |P.Stop buffer->native.P.contents buffer
 |P.Continue(buffer,position)->loop buffer position in
 loop state.P.handle state.P.position
let encode scan body=run(primitives scan)body
