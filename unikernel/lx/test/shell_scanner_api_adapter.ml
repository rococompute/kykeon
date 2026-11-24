(* Checked scanner calls and callback application; Source owns public guards
   and emission choice. The original error literals stay in Shell. *)
module P=Shell_scanner_api
type ('d,'u) effects={length:string->int;paren:string->int->int;brace:string->int->int option;
 dollar:bool->string->int->'d;tilde:bool->string->int->(string*int)option;
 output:'d->'u;view:'u->P.emission;next:'d->int;message:P.site->string}
let rec execute:'d 'u 'a. ('d,'u) effects->('d,'a)P.action->'a=fun e current->match current with
 |P.Done value->value
 |P.Invalid site->invalid_arg(e.message site)
 |P.Length(text,next)->execute e(next(e.length text))
 |P.Call_paren(text,position,next)->execute e(next(e.paren text position))
 |P.Call_brace(text,position,next)->execute e(next(e.brace text position))
 |P.Call_dollar(quoted,text,position,next)->execute e(next(e.dollar quoted text position))
 |P.Call_tilde(assignment,text,position,next)->execute e(next(e.tilde assignment text position))
let close_paren e text position=execute e(P.paren_start text position)
let close_brace e text position=execute e(P.brace_start text position)
let literal next add text result=add text;next result
let marker next mark kind payload result=mark kind payload;next result
let finish e ~mark ~add result=
 let borrowed=e.output result in
 let selected=P.finish result(e.view borrowed)in
 Fun.id(match selected with
 |P.Emit_literal(text,result)->literal e.next add text result
 |P.Emit_marker(kind,payload,result)->marker e.next mark kind payload result)
let scan_dollar e text position ~quoted ~mark ~add=
 let result=execute e(P.dollar_start quoted text position)in finish e ~mark ~add result
let tilde_prefix e text position ~assignment=execute e(P.tilde_start assignment text position)
