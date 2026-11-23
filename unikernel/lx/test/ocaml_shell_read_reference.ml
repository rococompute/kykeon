(* Frozen Builtin_read from 9878598, with input/cache/string/buffer/env effects
   hooked. Byte indexing inside bounded loops stays a native primitive. *)
open Lwt.Infix
module A=Shell_read_adapter
module P=Shell_read
let run effects args=
 let native=effects.A.strings in
 let rec opts delim raw vars nchars=function
 |"-d"::d::r->opts(if d=""then '\000'else native.P.native_at d 0)raw vars nchars r
 |("-n"|"-N")::k::r->opts delim raw vars(native.P.native_parse k)r
 |("-p"|"-t"|"-u"|"-a"|"-i")::_::r->opts delim raw vars nchars r
 |a::r when native.P.native_length a>1 &&native.P.native_at a 0='-'->opts delim(raw||native.P.native_contains a 'r')vars nchars r
 |v::r->opts delim raw(v::vars)nchars r
 |[]->delim,raw,List.rev vars,nchars in
 let delim,raw,vars,nchars=opts '\n'false[]None args in let vars=if vars=[]then["REPLY"]else vars in
 let take s=
  let stop=match native.P.native_index s delim with Some i->Some i|None->None in
  match nchars,stop with
  |Some k,Some i when k<=i->native.P.native_sub s 0(min k(native.P.native_length s)),native.P.native_drop(min k(native.P.native_length s))s,true
  |Some k,None->let k=min k(native.P.native_length s)in native.P.native_sub s 0 k,native.P.native_drop k s,k>0
  |_,Some i->native.P.native_sub s 0 i,native.P.native_drop(i+1)s,true
  |_,None->s,"",false in
 (match effects.A.consumable()with
 |Some state->(match effects.A.get_cache state with Some text->Lwt.return text|None->effects.A.stdin())>|=fun text->let line,rest,found=take text in effects.A.put_cache state(Some rest);line,found
 |None->effects.A.stdin()>|=fun text->let line,_,found=take text in line,found)>>=fun(line,found)->
 let line=if raw then line else(
  let buffer=effects.A.buffer(native.P.native_length line)in let size=String.length line in
  let rec go i=if i<size then if line.[i]='\\'&&i+1<size then(effects.A.append buffer line.[i+1];go(i+2))else if line.[i]='\\'then go(i+1)else(effects.A.append buffer line.[i];go(i+1))in
  go 0;effects.A.contents buffer)in
 let ifs=Option.value(List.assoc_opt"IFS"(effects.A.environment()))~default:" \t\n"in
 let is_ifs c=native.P.native_contains ifs c and is_ws c=(c=' '||c='\t'||c='\n')&&native.P.native_contains ifs c in
 let size=native.P.native_length line in
 let skip_ws i=let index=ref i in while !index<size &&is_ws line.[!index]do incr index done;!index in
 let rtrim text=let stop=ref(native.P.native_length text)in while !stop>0 &&is_ws text.[!stop-1]do decr stop done;native.P.native_sub text 0 !stop in
 let rec assign i=function
 |[]->()
 |[name]->effects.A.set name(if i>=size then""else rtrim(native.P.native_drop i line))
 |name::rest->let stop=ref i in while !stop<size &&not(is_ifs line.[!stop])do incr stop done;
  effects.A.set name(native.P.native_sub line i(!stop-i));
  let start=skip_ws !stop in
  let start=if start<size &&is_ifs(native.P.native_at line start)&&not(is_ws(native.P.native_at line start))then skip_ws(start+1)else start in
  assign start rest in
 assign(skip_ws 0)vars;Lwt.return(if found then 0 else 1)


(* Exact unwrapped original, retaining only the environment alias and physical
   consumable registry it actually used; this detects facade-retention masking. *)
type raw_io={mutable env:(string*string)list}
let raw_consumable:((unit->string Lwt.t)*string option ref)list ref=ref[]
let raw_set_var io name value=io.env<-(name,value)::List.remove_assoc name io.env
let raw_drop=Cmd.drop
let raw_native io ~stdin args=
          let rec opts delim raw vars nchars = function
            | "-d" :: d :: r -> opts (if d = "" then '\000' else d.[0]) raw vars nchars r
            | ("-n" | "-N") :: k :: r -> opts delim raw vars (int_of_string_opt k) r
            | ("-p" | "-t" | "-u" | "-a" | "-i") :: _ :: r -> opts delim raw vars nchars r
            | a :: r when String.length a > 1 && a.[0] = '-' -> opts delim (raw || String.contains a 'r') vars nchars r
            | v :: r -> opts delim raw (v :: vars) nchars r
            | [] -> (delim, raw, List.rev vars, nchars)
          in
          let delim, raw, vars, nchars = opts '\n' false [] None args in
          let vars = if vars = [] then [ "REPLY" ] else vars in
          (* the record: up to the delimiter (or N characters) *)
          let take s =
            let stop = match String.index_opt s delim with Some i -> Some i | None -> None in
            match (nchars, stop) with
            | Some k, Some i when k <= i -> (String.sub s 0 (min k (String.length s)), raw_drop (min k (String.length s)) s, true)
            | Some k, None -> let k = min k (String.length s) in (String.sub s 0 k, raw_drop k s, k > 0)
            | _, Some i -> (String.sub s 0 i, raw_drop (i + 1) s, true)
            | _, None -> (s, "", false)
          in
          (match List.assq_opt stdin !raw_consumable with
          | Some st ->
              (match !st with Some s -> Lwt.return s | None -> stdin ()) >|= fun s ->
              let line, rest, found = take s in
              st := Some rest;
              (line, found)
          | None -> stdin () >|= fun s -> let line, _, found = take s in (line, found))
          >>= fun (line, found) ->
          let line = if raw then line else (let b = Buffer.create (String.length line) in let n = String.length line in let rec go i = if i < n then if line.[i] = '\\' && i + 1 < n then (Buffer.add_char b line.[i + 1]; go (i + 2)) else if line.[i] = '\\' then go (i + 1) else (Buffer.add_char b line.[i]; go (i + 1)) in go 0; Buffer.contents b) in
          let ifs = Option.value (List.assoc_opt "IFS" io.env) ~default:" \t\n" in
          let is_ifs c = String.contains ifs c and is_ws c = (c = ' ' || c = '\t' || c = '\n') && String.contains ifs c in
          let n = String.length line in
          let skip_ws i = let i = ref i in while !i < n && is_ws line.[!i] do incr i done; !i in
          let rtrim s = let k = ref (String.length s) in while !k > 0 && is_ws s.[!k - 1] do decr k done; String.sub s 0 !k in
          let rec assign i = function
            | [] -> ()
            | [ v ] -> raw_set_var io v (if i >= n then "" else rtrim (raw_drop i line))
            | v :: rest ->
                let j = ref i in
                while !j < n && not (is_ifs line.[!j]) do incr j done;
                raw_set_var io v (String.sub line i (!j - i));
                let k = skip_ws !j in
                let k = if k < n && is_ifs line.[k] && not (is_ws line.[k]) then skip_ws (k + 1) else k in
                assign k rest
          in
          assign (skip_ws 0) vars;
          Lwt.return (if found then 0 else 1)
