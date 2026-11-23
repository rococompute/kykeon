(* Test-only typed String.concat boundary for comparing complete-unit literal
   occurrence sharing. It preserves the standard implementation and API. *)
let enabled=ref false
let separators:string list ref=ref[]
module String=struct
 include String
 let concat separator items=Shell_lines_frame_probe.observe(if separator=" "then"word-join"else"final-join");if !enabled then separators:=separator::!separators;String.concat separator items
end
