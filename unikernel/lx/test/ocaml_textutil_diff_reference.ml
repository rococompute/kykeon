(* The original Myers implementation, lifted without algorithm changes.
   Array wrappers observe native operations and inject deterministic faults. *)
include Ocaml_textutil_reference
exception Fault
let events = ref []
let failure = ref None
let calls = ref 0
let objects : (Obj.t * int) list ref = ref []
let fresh = ref 0
let register value = let id= !fresh in incr fresh;objects := (Obj.repr value,id)::!objects; value
let identity value = let key=Obj.repr value in
  match List.find_opt (fun (object_,_) -> object_ == key) !objects with
  | Some(_,id)->id | None->failwith "unregistered diff array"
let emit name args =
  events := (name,args)::!events;
  let call= !calls in incr calls;
  if Some call = !failure then raise Fault
let reset ?fault a b =
  events:=[];failure:=fault;calls:=0;objects:=[];fresh:=0;
  ignore(register a);ignore(register b)
module Array = struct
  include Stdlib.Array
  let length value = emit "length" [identity value];Stdlib.Array.length value
  let get value pos = emit "get" [identity value;pos];Stdlib.Array.get value pos
  let set value pos item = emit "set" [identity value;pos;item];Stdlib.Array.set value pos item
  let make count value = emit "make" [count;value];register(Stdlib.Array.make count value)
  let sub value start count = emit "sub" [identity value;start;count];register(Stdlib.Array.sub value start count)
end
let myers a b =
  let n = Array.length a and m = Array.length b in
  (* common prefix and suffix first *)
  let pre = ref 0 in
  while !pre < n && !pre < m && a.(!pre) = b.(!pre) do incr pre done;
  let suf = ref 0 in
  while !suf < n - !pre && !suf < m - !pre && a.(n - 1 - !suf) = b.(m - 1 - !suf) do incr suf done;
  let a' = Array.sub a !pre (n - !pre - !suf) and b' = Array.sub b !pre (m - !pre - !suf) in
  let n' = Array.length a' and m' = Array.length b' in
  let max = n' + m' in
  let mid =
    if n' = 0 then List.init m' (fun j -> Ins j)
    else if m' = 0 then List.init n' (fun i -> Del i)
    else begin
      let off = max + 1 in
      let v = Array.make ((2 * max) + 3) 0 in
      let trace = ref [] in
      let d_end = ref (-1) in
      let d = ref 0 in
      while !d_end < 0 && !d <= max do
        let dd = !d in
        trace := Array.sub v (off - dd - 1) ((2 * dd) + 3) :: !trace;
        let k = ref (-dd) in
        while !d_end < 0 && !k <= dd do
          let kk = !k in
          let x = if kk = -dd || (kk <> dd && v.(off + kk - 1) < v.(off + kk + 1)) then v.(off + kk + 1) else v.(off + kk - 1) + 1 in
          let x = ref x in
          let y = ref (!x - kk) in
          while !x < n' && !y < m' && a'.(!x) = b'.(!y) do incr x; incr y done;
          v.(off + kk) <- !x;
          if !x >= n' && !y >= m' then d_end := dd;
          k := !k + 2
        done;
        incr d
      done;
      (* backtrack *)
      let edits = ref [] in
      let x = ref n' and y = ref m' in
      List.iteri
        (fun i snap ->
          let dd = !d_end - i in
          let get k = snap.(k + dd + 1) in
          if dd > 0 then begin
            let k = !x - !y in
            let prev_k = if k = -dd || (k <> dd && get (k - 1) < get (k + 1)) then k + 1 else k - 1 in
            let px = get prev_k in
            let py = px - prev_k in
            while !x > px && !y > py do decr x; decr y; edits := Keep (!x, !y) :: !edits done;
            if prev_k = k + 1 then (decr y; edits := Ins !y :: !edits) else (decr x; edits := Del !x :: !edits);
            x := px; y := py
          end
          else
            while !x > 0 && !y > 0 do decr x; decr y; edits := Keep (!x, !y) :: !edits done)
        !trace;
      !edits
    end
  in
  let shift = List.map (function Keep (i, j) -> Keep (i + !pre, j + !pre) | Del i -> Del (i + !pre) | Ins j -> Ins (j + !pre)) mid in
  List.init !pre (fun i -> Keep (i, i)) @ shift @ List.init !suf (fun k -> Keep (n - !suf + k, m - !suf + k))

let blocks edits =
  let rec go acc cur = function
    | [] -> List.rev (match cur with Some c -> c :: acc | None -> acc)
    | Keep (i, j) :: r -> go (match cur with Some c -> c :: acc | None -> acc) None r |> fun res -> ignore i; ignore j; res
    | Del i :: r -> (match cur with Some (os, ol, ns, nl) -> go acc (Some (os, ol + 1, ns, nl)) r | None -> go acc (Some (i, 1, -1, 0)) r)
    | Ins j :: r -> (match cur with Some (os, ol, ns, nl) -> go acc (Some (os, ol, (if ns < 0 then j else ns), nl + 1)) r | None -> go acc (Some (-1, 0, j, 1)) r)
  in
  (* fill the missing starts from the neighbouring kept lines *)
  let rec fill pi pj acc = function
    | [] -> List.rev acc
    | Keep (i, j) :: r -> fill (i + 1) (j + 1) acc r
    | e :: _ as l ->
        let rec take ol nl = function Del _ :: r -> take (ol + 1) nl r | Ins _ :: r -> take ol (nl + 1) r | r -> (ol, nl, r) in
        let ol, nl, rest = take 0 0 l in
        ignore e;
        fill (pi + ol) (pj + nl) ((pi, ol, pj, nl) :: acc) rest
  in
  ignore go;
  fill 0 0 [] edits

let iso_time t = emit "time" [Int64.to_int (Int64.bits_of_float t)];Ocaml_textutil_reference.iso_time t

let range_u start len = if len = 1 then string_of_int (start + 1) else Printf.sprintf "%d,%d" (if len = 0 then start else start + 1) len

let range_n start len = if len <= 1 then string_of_int (start + if len = 0 then 0 else 1) else Printf.sprintf "%d,%d" (start + 1) (start + len)

let format_unified ~context a b bl =
  let out = Buffer.create 1024 in
  Buffer.add_string out (Printf.sprintf "--- %s\t%s\n+++ %s\t%s\n" a.label (iso_time a.time) b.label (iso_time b.time));
  let na = Array.length a.lines and nb = Array.length b.lines in
  let line prefix (f : dfile) i =
    Buffer.add_string out (prefix ^ f.lines.(i) ^ "\n");
    if i = Array.length f.lines - 1 && f.missing_nl then Buffer.add_string out "\\ No newline at end of file\n"
  in
  (* group blocks whose context overlaps into hunks *)
  let rec hunks acc cur = function
    | [] -> List.rev (match cur with Some h -> List.rev h :: acc | None -> acc)
    | ((os, ol, _, _) as blk) :: r -> (
        match cur with
        | Some ((pos, pol, _, _) :: _ as h) when os - (pos + pol) <= 2 * context -> hunks acc (Some (blk :: h)) r
        | Some h -> hunks (List.rev h :: acc) (Some [ blk ]) r
        | None -> hunks acc (Some [ blk ]) r)
  in
  List.iter
    (fun h ->
      let os0, _, ns0, _ = List.hd h in
      let osl, oll, nsl, nll = List.nth h (List.length h - 1) in
      let s1 = max 0 (os0 - context) and e1 = min na (osl + oll + context) in
      let s2 = max 0 (ns0 - context) and e2 = min nb (nsl + nll + context) in
      Buffer.add_string out (Printf.sprintf "@@ -%s +%s @@\n" (range_u s1 (e1 - s1)) (range_u s2 (e2 - s2)));
      let i = ref s1 and j = ref s2 in
      List.iter
        (fun (os, ol, ns, nl) ->
          while !i < os do line " " a !i; incr i; incr j done;
          for k = os to os + ol - 1 do line "-" a k done;
          for k = ns to ns + nl - 1 do line "+" b k done;
          i := os + ol; j := ns + nl)
        h;
      while !i < e1 do line " " a !i; incr i; incr j done)
    (hunks [] None bl);
  Buffer.contents out

let format_normal a b bl =
  let out = Buffer.create 1024 in
  let line prefix (f : dfile) i =
    Buffer.add_string out (prefix ^ f.lines.(i) ^ "\n");
    if i = Array.length f.lines - 1 && f.missing_nl then Buffer.add_string out "\\ No newline at end of file\n"
  in
  List.iter
    (fun (os, ol, ns, nl) ->
      let cmd = if ol > 0 && nl > 0 then 'c' else if ol > 0 then 'd' else 'a' in
      let left = if cmd = 'a' then string_of_int os else range_n os ol in
      let right = if cmd = 'd' then string_of_int ns else range_n ns nl in
      Buffer.add_string out (Printf.sprintf "%s%c%s\n" left cmd right);
      for k = os to os + ol - 1 do line "< " a k done;
      if cmd = 'c' then Buffer.add_string out "---\n";
      for k = ns to ns + nl - 1 do line "> " b k done)
    bl;
  Buffer.contents out


open Cmd
let normalize_key opts s =
            let s = if has opts "strip-trailing-cr" && ends_with "\r" s then String.sub s 0 (String.length s - 1) else s in
            let s = if has opts "i" then String.lowercase_ascii s else s in
            let s = if has opts "w" then String.concat "" (String.split_on_char ' ' (String.map (fun c -> if c = '\t' then ' ' else c) s)) else s in
            let s = if has opts "b" || has opts "Z" then (let words = List.filter (( <> ) "") (String.split_on_char ' ' (String.map (fun c -> if c = '\t' then ' ' else c) s)) in String.concat " " words ^ if has opts "b" && s <> "" && (s.[0] = ' ' || s.[0] = '\t') then "" else "") else s in
            s

