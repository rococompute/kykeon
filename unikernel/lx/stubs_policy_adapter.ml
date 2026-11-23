(* Primitive strings and Buffer storage. Grammar, loops and matching are Source. *)
module P=Stubs_policy
type rule=P.rule={prefix:string list;rc:int;out:string;err:string}
let native:P.intrinsics={length=String.length;code=(fun text position->Char.code text.[position]);
 substring=String.sub;trim=String.trim;split=String.split_on_char;integer=int_of_string_opt;contains=String.contains}
type 'b operations={buffer:int->'b;add:'b->int->unit;contents:'b->string}
let storage={buffer=Buffer.create;add=(fun buffer code->Buffer.add_char buffer(Char.chr code));contents=Buffer.contents}
let run_with ?(native=native) ops action=
 let rec loop=function
 |P.Done result->result
 |P.Buffer(capacity,next)->loop(next(ops.buffer capacity))
 |P.Add(buffer,value,next)->ops.add buffer value;loop(next())
 |P.Contents(buffer,next)->loop(next(ops.contents buffer))
 |phase->loop(P.step native phase)
 in loop action
let unescape_with ?(native=native) ops text=match run_with ~native ops(P.unescape native text(fun text->P.Done(P.Text text)))with P.Text text->text|_->assert false
let cut_with ?(native=native) ops separator text=match run_with ~native ops(P.cut native separator text(fun value->P.Done(P.Cut value)))with P.Cut value->value|_->assert false
let parse_line_with ?(native=native) ops text=match run_with ~native ops(P.parse_line native text(fun value->P.Done(P.Parsed value)))with P.Parsed value->value|_->assert false
let unescape=unescape_with storage
let cut=cut_with storage
let parse_line=parse_line_with storage
let matches=P.matches
let find=P.find
let git_args=P.git_args native
