(* Native strict failure/string access and the already checked bracket parser. *)
module P=Glob_api
let bracket_with length parse pattern index=match P.start index with
 |P.Invalid message->invalid_arg message
 |P.Length next->match next(length pattern)with
  |P.Beyond->None|P.Within index->parse pattern index
