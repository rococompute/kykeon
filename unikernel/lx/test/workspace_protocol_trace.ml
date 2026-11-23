exception Fault
let enabled=ref false
let events=ref [] and count=ref 0 and fault=ref None and inject=ref(fun()->raise Fault)
let emit text=if !enabled then begin events:=text::!events;let n= !count in incr count;if Some n= !fault then(!inject)()end
let reset ?after ()=enabled:=true;events:=[];count:=0;fault:=after
let integer text=(if !enabled then emit("integer:"^text));int_of_string text
module Buffer=struct
 include Buffer
 let create n=emit("create:"^string_of_int n);Buffer.create n
 let add_char b c=emit("byte:"^string_of_int(Char.code c));Buffer.add_char b c
 let add_string b s=(if !enabled then emit("text:"^s));Buffer.add_string b s
 let length b=emit"length";Buffer.length b
 let contents b=emit"contents";Buffer.contents b
end
