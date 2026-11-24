let observe = ref (fun (_ : string) (_ : Obj.t list) -> ())
let emit event values = !observe event values

module String = struct
  include String
  let index_opt text byte =
    emit (Printf.sprintf "index:%S:%C" text byte) [Obj.repr text];
    String.index_opt text byte
  let for_all predicate text =
    emit (Printf.sprintf "for-all:%S" text) [Obj.repr text];
    String.for_all predicate text
end

module Char = struct
  include Char
  let code byte =
    emit (Printf.sprintf "byte:%C" byte) [];
    Char.code byte
end

module List = struct
  include List
  let rev_map map values =
    emit "reverse-map" [Obj.repr values];
    List.rev_map (fun value -> emit "map-entry" [Obj.repr value]; map value) values
  let rev values =
    emit "reverse" [];
    List.rev values
end

let ( == ) a b =
  emit "physical-equality" [Obj.repr a; Obj.repr b];
  Stdlib.(a == b)
