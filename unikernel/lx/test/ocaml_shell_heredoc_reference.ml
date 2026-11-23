(* Frozen encoder body from b0f138c, with observed native primitives. *)
exception Fault of int
exception Harness_failure of string
let events=ref[]and ordinal=ref 0 and fault=ref None
let error:exn ref=ref(Fault 0)
let hook=ref(fun (_:string)->())
let emit name args=events:=(name,args)::!events;let n= !ordinal in incr ordinal;
 if Some n= !fault then raise !error;(!hook)name
let last_buffer=ref None
module String=struct include String
 let length text=emit "length"[];String.length text
 let get text position=emit "get"[string_of_int position];String.get text position
 let index_from_opt text position char=emit "index"[string_of_int position;String.make 1 char];String.index_from_opt text position char
 let sub text position count=emit "sub"[string_of_int position;string_of_int count];String.sub text position count
end
module Buffer=struct include Buffer
 let create size=emit "buffer"[string_of_int size];let b=Buffer.create size in last_buffer:=Some b;b
 let check b=match !last_buffer with Some saved when saved==b->()|_->raise(Harness_failure "buffer identity")
 let add_char b char=check b;emit "put"[String.make 1 char];Buffer.add_char b char
 let add_string b text=check b;emit "append"[text];Buffer.add_string b text
 let contents b=check b;emit "contents"[];Buffer.contents b
end
let encode scan_dollar body =
    let n = String.length body in
    let b = Buffer.create n in
    let mark k p = Buffer.add_char b '\001'; Buffer.add_char b k; Buffer.add_string b p; Buffer.add_char b '\002' in
    let add s = Buffer.add_string b s in
    let rec go i =
      if i < n then
        if body.[i] = '\\' && i + 1 < n && (match body.[i + 1] with '$' | '`' | '\\' -> true | '\n' -> true | _ -> false) then ((if body.[i + 1] <> '\n' then Buffer.add_char b body.[i + 1]); go (i + 2))
        else if body.[i] = '$' then go (scan_dollar body i ~quoted:true ~mark ~add)
        else if body.[i] = '`' then (let j = match String.index_from_opt body (i + 1) '`' with Some j -> j | None -> n in mark 'c' (String.sub body (i + 1) (max 0 (j - i - 1))); go (j + 1))
        else (Buffer.add_char b body.[i]; go (i + 1))
    in
    go 0;
    Buffer.contents b
