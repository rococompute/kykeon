(* Frozen e5202d4 public body; only the checked leaf can be observed. *)
module Scan=struct
 include Shell_scan
 let dollar=ref scan_dollar
 let scan_dollar quoted text position=(!dollar)quoted text position
end
let scan_dollar src i ~quoted ~mark ~add =
  if i < 0 || i >= String.length src then invalid_arg "shell dollar index";
  let result = Scan.scan_dollar quoted src i in
  (match result.Scan.dollar_output with
  | Scan.Dollar_literal text -> add text
  | Scan.Dollar_marker (kind, payload) -> mark kind payload);
  result.Scan.dollar_next

