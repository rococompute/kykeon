(* Text and file utilities for the dummy shell, following GNU coreutils 9 /
   diffutils 3.10: cat head tail wc sort uniq cut tr seq tac rev paste comm
   diff cmp mktemp md5sum/sha*sum/b2sum date. *)

open Lwt.Infix
open Cmd

(* inputs: operands or stdin; "-" is stdin *)
let read_inputs ctx name files f =
  let files = if files = [] then [ "-" ] else files in
  Lwt_list.fold_left_s
    (fun rc file ->
      read_path ctx file >>= function
      | Ok s -> f file s >|= fun r -> max rc r
      | Error e -> ctx.err (Printf.sprintf "%s: %s: %s\n" name file e) >|= fun () -> 1)
    0 files

let split_keep_last sep s =
  (* lines and whether the last one ended with the separator *)
  let l = String.split_on_char sep s in
  match List.rev l with "" :: r -> (List.rev r, true) | _ -> (l, s = "")

let join_lines ~sep ~final l = String.concat (String.make 1 sep) l ^ (if l <> [] && final then String.make 1 sep else "")

(* ---------- cat ---------- *)

let cat ctx args =
  match getopt [ ([ "n"; "number" ], No); ([ "b"; "number-nonblank" ], No); ([ "s"; "squeeze-blank" ], No); ([ "E"; "show-ends" ], No);
                 ([ "T"; "show-tabs" ], No); ([ "v"; "show-nonprinting" ], No); ([ "A"; "show-all" ], No); ([ "e" ], No); ([ "t" ], No); ([ "u" ], No) ] args with
  | Error e -> usage ctx "cat" e 1
  | Ok (opts, files) ->
      let plain = List.for_all (fun (k, _) -> k = "u") opts in
      let ends = has opts "E" || has opts "A" || has opts "e" and tabs = has opts "T" || has opts "A" || has opts "t" in
      let nonprint = has opts "v" || has opts "A" || has opts "e" || has opts "t" in
      let counter = ref 0 and last_blank = ref false in
      read_inputs ctx "cat" files (fun _ s ->
          if plain then ctx.out s >|= fun () -> 0
          else
            let ls, final = split_keep_last '\n' s in
            let b = Buffer.create (String.length s + 64) in
            List.iteri
              (fun i l ->
                let blank = l = "" in
                if not (has opts "s" && blank && !last_blank) then begin
                  if (has opts "n" && not (has opts "b")) || (has opts "b" && not blank) then (incr counter; Buffer.add_string b (Printf.sprintf "%6d\t" !counter));
                  String.iter
                    (fun c ->
                      if c = '\t' && tabs then Buffer.add_string b "^I"
                      else if nonprint && c <> '\t' && (Char.code c < 32 || Char.code c = 127) then (Buffer.add_char b '^'; Buffer.add_char b (Char.chr (Char.code c lxor 64)))
                      else if nonprint && Char.code c > 127 then Buffer.add_string b ("M-" ^ String.make 1 (Char.chr (Char.code c land 127)))
                      else Buffer.add_char b c)
                    l;
                  if ends && (i < List.length ls - 1 || final) then Buffer.add_char b '$';
                  if i < List.length ls - 1 || final then Buffer.add_char b '\n'
                end;
                last_blank := blank)
              ls;
            ctx.out (Buffer.contents b) >|= fun () -> 0)

(* ---------- head / tail ---------- *)

let head_tail ~tail ctx args =
  let name = if tail then "tail" else "head" in
  (* tail +N and -N obsolete forms *)
  let args =
    let rec fix prev = function
      | a :: r when tail && String.length a > 1 && a.[0] = '+' && String.for_all (function '0' .. '9' -> true | _ -> false) (drop 1 a)
                    && not (List.mem prev [ "-n"; "-c"; "--lines"; "--bytes" ]) -> ("-n" ^ a) :: fix a r
      | a :: r -> a :: fix a r
      | [] -> []
    in
    fix "" args
  in
  match getopt ~numeric:"n" [ ([ "n"; "lines" ], Req); ([ "c"; "bytes" ], Req); ([ "q"; "quiet"; "silent" ], No); ([ "v"; "verbose" ], No);
                              ([ "f"; "follow" ], Opt); ([ "F" ], No); ([ "s"; "sleep-interval" ], Req); ([ "pid" ], Req); ([ "retry" ], No); ([ "z"; "zero-terminated" ], No) ] args with
  | Error e -> usage ctx name e 1
  | Ok (opts, files) -> (
      let bytes = has opts "c" && (match List.rev opts with (k, _) :: _ -> true | [] -> true) in
      let spec = if has opts "c" then Option.get (value opts "c") else Option.value (value opts "n") ~default:"10" in
      let mode = if has opts "c" then `Bytes else `Lines in
      ignore bytes;
      let sep = if has opts "z" then '\000' else '\n' in
      let from_start, neg, n =
        let s = String.trim spec in
        let suffix_mult s =
          let k = String.length s in
          if k > 0 then match s.[k - 1] with 'k' | 'K' -> (String.sub s 0 (k - 1), 1024) | 'M' -> (String.sub s 0 (k - 1), 1048576) | 'b' -> (String.sub s 0 (k - 1), 512) | _ -> (s, 1) else (s, 1)
        in
        let sign, s = if s <> "" && s.[0] = '+' then (`Plus, drop 1 s) else if s <> "" && s.[0] = '-' then (`Minus, drop 1 s) else (`None, s) in
        let s, mult = suffix_mult s in
        match int_of_string_opt s with
        | Some v -> (sign = `Plus, sign = `Minus, v * mult)
        | None -> (false, false, -1)
      in
      if n < 0 then usage ctx name ("invalid number of " ^ (if mode = `Bytes then "bytes" else "lines") ^ ": '" ^ spec ^ "'") 1
      else
        let files' = if files = [] then [ "-" ] else files in
        let headers = has opts "v" || (List.length files' > 1 && not (has opts "q")) in
        let first = ref true in
        read_inputs ctx name files (fun f s ->
            let hdr = if headers then (if !first then "" else "\n") ^ "==> " ^ (if f = "-" then "standard input" else f) ^ " <==\n" else "" in
            first := false;
            let body =
              match mode with
              | `Bytes ->
                  let len = String.length s in
                  if tail then (if from_start then String.sub s (min len (max 0 (n - 1))) (len - min len (max 0 (n - 1))) else String.sub s (max 0 (len - n)) (min len n))
                  else if neg then String.sub s 0 (max 0 (len - n))
                  else String.sub s 0 (min len n)
              | `Lines ->
                  let ls, final = split_keep_last sep s in
                  let len = List.length ls in
                  let pick =
                    if tail then (if from_start then List.filteri (fun i _ -> i >= n - 1) ls else List.filteri (fun i _ -> i >= len - n) ls)
                    else if neg then List.filteri (fun i _ -> i < len - n) ls
                    else List.filteri (fun i _ -> i < n) ls
                  in
                  (* the output keeps the input's missing final newline only if it ends with the last line *)
                  let includes_last = pick <> [] && (tail || List.length pick = len) in
                  let final' = if includes_last then final else true in
                  join_lines ~sep ~final:final' pick
            in
            ctx.out (hdr ^ body) >|= fun () -> 0))

(* ---------- wc ---------- *)

let wc ctx args =
  match getopt [ ([ "l"; "lines" ], No); ([ "w"; "words" ], No); ([ "c"; "bytes" ], No); ([ "m"; "chars" ], No); ([ "L"; "max-line-length" ], No); ([ "files0-from" ], Req); ([ "total" ], Req) ] args with
  | Error e -> usage ctx "wc" e 1
  | Ok (opts, files) ->
      let sel = List.filter (fun k -> has opts k) [ "l"; "w"; "m"; "c"; "L" ] in
      let sel = if sel = [] then [ "l"; "w"; "c" ] else sel in
      let count s =
        let lines = String.fold_left (fun a c -> if c = '\n' then a + 1 else a) 0 s in
        let words = List.length (List.filter (( <> ) "") (String.split_on_char ' ' (String.map (fun c -> match c with '\n' | '\t' | '\r' | '\011' | '\012' -> ' ' | c -> c) s))) in
        let chars = String.fold_left (fun a c -> if Char.code c land 0xC0 = 0x80 then a else a + 1) 0 s in
        let maxlen = List.fold_left (fun a l -> max a (String.length l)) 0 (String.split_on_char '\n' s) in
        List.map (function "l" -> lines | "w" -> words | "m" -> chars | "c" -> String.length s | _ -> maxlen) sel
      in
      let files' = if files = [] then [ "-" ] else files in
      Lwt_list.map_s (fun f -> read_path ctx f >|= fun r -> (f, r)) files' >>= fun results ->
      let ok = List.filter_map (fun (f, r) -> match r with Ok s -> Some (f, count s) | Error _ -> None) results in
      let total = match ok with [] -> List.map (fun _ -> 0) sel | (_, c) :: _ -> List.fold_left (fun acc (_, c) -> List.map2 ( + ) acc c) (List.map (fun _ -> 0) c) ok in
      let rows = List.map (fun (f, c) -> (c, if f = "-" && files = [] then "" else f)) ok @ (if List.length files' > 1 then [ (total, "total") ] else []) in
      (* GNU sizes the columns from the files' total byte count (at least 7
         wide with standard input), except a lone count of a lone file *)
      let stdin_only = List.exists (fun f -> f = "-") files' in
      let total_bytes = List.fold_left (fun a (_, r) -> match r with Ok s -> a + String.length s | Error _ -> a) 0 results in
      let width =
        if List.length sel = 1 && List.length files' = 1 then 0
        else let w = String.length (string_of_int total_bytes) in if stdin_only then max w 7 else w
      in
      Lwt_list.iter_s (fun (f, r) -> match r with Error e -> ctx.err (Printf.sprintf "wc: %s: %s\n" f e) | Ok _ -> Lwt.return_unit) results >>= fun () ->
      ctx.out (String.concat "" (List.map (fun (c, f) -> String.concat " " (List.map (fun v -> Printf.sprintf "%*d" width v) c) ^ (if f = "" then "" else " " ^ f) ^ "\n") rows))
      >|= fun () -> if List.length ok = List.length files' then 0 else 1

(* ---------- sort ---------- *)

type key = { f1 : int; c1 : int; f2 : int option; c2 : int; kopts : string }

let parse_key s =
  let field_part p = (* F[.C][opts] *)
    let i = ref 0 in
    while !i < String.length p && p.[!i] >= '0' && p.[!i] <= '9' do incr i done;
    let f = int_of_string_opt (String.sub p 0 !i) in
    let c, rest =
      if !i < String.length p && p.[!i] = '.' then (
        let j = ref (!i + 1) in
        while !j < String.length p && p.[!j] >= '0' && p.[!j] <= '9' do incr j done;
        (int_of_string_opt (String.sub p (!i + 1) (!j - !i - 1)), drop !j p))
      else (None, drop !i p)
    in
    (f, c, rest)
  in
  match String.split_on_char ',' s with
  | [ a ] -> let f, c, o = field_part a in (match f with Some f -> Some { f1 = f; c1 = Option.value c ~default:1; f2 = None; c2 = 0; kopts = o } | None -> None)
  | [ a; b ] -> (
      let f, c, o = field_part a and f2, c2, o2 = field_part b in
      match f with Some f -> Some { f1 = f; c1 = Option.value c ~default:1; f2; c2 = Option.value c2 ~default:0; kopts = o ^ o2 } | None -> None)
  | _ -> None

let is_blank c = c = ' ' || c = '\t'

(* fields: with -t, split on it; else each field starts with its leading blanks *)
let fields ?tab line =
  match tab with
  | Some t -> Array.of_list (String.split_on_char t line)
  | None ->
      let n = String.length line in
      let out = ref [] and i = ref 0 in
      while !i < n do
        let s = !i in
        while !i < n && is_blank line.[!i] do incr i done;
        while !i < n && not (is_blank line.[!i]) do incr i done;
        out := String.sub line s (!i - s) :: !out
      done;
      Array.of_list (List.rev !out)

let key_text ?tab k line =
  let fs = fields ?tab line in
  let nf = Array.length fs in
  let skip_blanks s = let i = ref 0 in while !i < String.length s && is_blank s.[!i] do incr i done; drop !i s in
  let b_start = String.contains k.kopts 'b' in
  if k.f1 > nf then ""
  else
    let start_field = fs.(k.f1 - 1) in
    let start_field = if b_start then skip_blanks start_field else start_field in
    let last = match k.f2 with Some f -> min f nf | None -> nf in
    let parts = Array.to_list (Array.sub fs (k.f1 - 1) (max 1 (last - k.f1 + 1))) in
    let parts = match parts with _ :: r -> start_field :: r | [] -> [] in
    let sep = match tab with Some t -> String.make 1 t | None -> "" in
    let s = String.concat sep parts in
    let s = if k.c1 > 1 then (if k.c1 - 1 < String.length s then drop (k.c1 - 1) s else "") else s in
    if k.c2 > 0 && k.f2 <> None && last = (match k.f2 with Some f -> f | None -> 0) then
      (* the end character within the last field *)
      let lastf = fs.(last - 1) in
      let cut = String.length lastf - min (String.length lastf) k.c2 in
      if cut > 0 && String.length s >= cut then String.sub s 0 (String.length s - cut) else s
    else s

let leading_number s =
  let n = String.length s in
  let i = ref 0 in
  while !i < n && is_blank s.[!i] do incr i done;
  let st = !i in
  if !i < n && (s.[!i] = '-' || s.[!i] = '+') then incr i;
  while !i < n && ((s.[!i] >= '0' && s.[!i] <= '9') || s.[!i] = ',') do incr i done;
  if !i < n && s.[!i] = '.' then (incr i; while !i < n && s.[!i] >= '0' && s.[!i] <= '9' do incr i done);
  let t = String.concat "" (String.split_on_char ',' (String.sub s st (!i - st))) in
  (Option.value (float_of_string_opt t) ~default:0., !i)

let human s =
  let v, i = leading_number s in
  let mult = if i < String.length s then (match s.[i] with 'K' | 'k' -> 1e3 | 'M' -> 1e6 | 'G' -> 1e9 | 'T' -> 1e12 | 'P' -> 1e15 | _ -> 1.) else 1. in
  v *. mult

(* version / natural order: digit runs compare as numbers *)
let version_compare a b =
  let la = String.length a and lb = String.length b in
  let rec go i j =
    if i >= la || j >= lb then compare (la - i) (lb - j)
    else if Glob.(class_pred "digit" |> Option.get) a.[i] && Glob.(class_pred "digit" |> Option.get) b.[j] then begin
      let ei = ref i and ej = ref j in
      while !ei < la && a.[!ei] >= '0' && a.[!ei] <= '9' do incr ei done;
      while !ej < lb && b.[!ej] >= '0' && b.[!ej] <= '9' do incr ej done;
      let na = String.sub a i (!ei - i) and nb = String.sub b j (!ej - j) in
      let strip s = let k = ref 0 in while !k < String.length s - 1 && s.[!k] = '0' do incr k done; drop !k s in
      let na' = strip na and nb' = strip nb in
      let c = if String.length na' <> String.length nb' then compare (String.length na') (String.length nb') else compare na' nb' in
      if c <> 0 then c else go !ei !ej
    end
    else if a.[i] <> b.[j] then compare a.[i] b.[j]
    else go (i + 1) (j + 1)
  in
  go 0 0

let compare_by opts a b =
  let a, b = if String.contains opts 'f' then (String.uppercase_ascii a, String.uppercase_ascii b) else (a, b) in
  let a, b = if String.contains opts 'd' then (let keep s = String.concat "" (List.map (String.make 1) (List.filter (fun c -> Glob.matches "[[:alnum:][:blank:]]" (String.make 1 c)) (List.of_seq (String.to_seq s)))) in (keep a, keep b)) else (a, b) in
  let c =
    if String.contains opts 'n' then compare (fst (leading_number a)) (fst (leading_number b))
    else if String.contains opts 'g' then compare (Option.value (float_of_string_opt (String.trim a)) ~default:neg_infinity) (Option.value (float_of_string_opt (String.trim b)) ~default:neg_infinity)
    else if String.contains opts 'h' then compare (human a) (human b)
    else if String.contains opts 'V' then version_compare a b
    else compare a b
  in
  if String.contains opts 'r' then -c else c

let sort ctx args =
  let spec =
    [ ([ "n"; "numeric-sort" ], No); ([ "r"; "reverse" ], No); ([ "u"; "unique" ], No); ([ "f"; "ignore-case" ], No); ([ "b"; "ignore-leading-blanks" ], No);
      ([ "d"; "dictionary-order" ], No); ([ "g"; "general-numeric-sort" ], No); ([ "h"; "human-numeric-sort" ], No); ([ "V"; "version-sort" ], No);
      ([ "M"; "month-sort" ], No); ([ "R"; "random-sort" ], No); ([ "k"; "key" ], Req); ([ "t"; "field-separator" ], Req); ([ "o"; "output" ], Req);
      ([ "s"; "stable" ], No); ([ "c"; "check" ], Opt); ([ "C" ], No); ([ "z"; "zero-terminated" ], No); ([ "S"; "buffer-size" ], Req);
      ([ "T"; "temporary-directory" ], Req); ([ "parallel" ], Req); ([ "i"; "ignore-nonprinting" ], No); ([ "m"; "merge" ], No); ([ "sort" ], Req) ]
  in
  match getopt spec args with
  | Error e -> usage ctx "sort" e 2
  | Ok (opts, files) -> (
      let global = String.concat "" (List.filter_map (fun (k, _) -> if String.length k = 1 && String.contains "nrfbdghVM" k.[0] then Some k else None) opts)
                   ^ (match value opts "sort" with Some "numeric" -> "n" | Some "version" -> "V" | Some "human-numeric" -> "h" | Some "general-numeric" -> "g" | _ -> "") in
      let tab = match value opts "t" with Some t -> Some (if t = "\\0" then '\000' else if t = "\\t" then '\t' else t.[0]) | None -> None in
      let keys = List.filter_map parse_key (values opts "k") in
      if List.length keys <> List.length (values opts "k") then usage ctx "sort" "invalid key specification" 2
      else
        let sep = if has opts "z" then '\000' else '\n' in
        let all = ref [] in
        read_inputs ctx "sort" files (fun _ s -> all := !all @ fst (split_keep_last sep s); Lwt.return 0) >>= fun rc ->
        let cmp a b =
          let c =
            if keys = [] then compare_by global a b
            else
              List.fold_left
                (fun c k ->
                  if c <> 0 then c
                  else
                    let o = if String.exists (fun ch -> String.contains "nrfbdghVM" ch) k.kopts then k.kopts else k.kopts ^ global in
                    let o = if String.contains global 'r' && not (String.contains k.kopts 'r') && String.exists (fun ch -> String.contains "nfdghVM" ch) k.kopts then o else o in
                    compare_by o (key_text ?tab k a) (key_text ?tab k b))
                0 keys
          in
          if c <> 0 || has opts "s" || has opts "u" then c
          else (* last resort: the whole lines *) let c = compare a b in if String.contains global 'r' then -c else c
        in
        let lines = !all in
        if has opts "c" || has opts "C" then
          let rec check i = function
            | a :: (b :: _ as r) -> if cmp a b > 0 || (has opts "u" && cmp a b = 0) then (if has opts "C" then Lwt.return 1 else ctx.err (Printf.sprintf "sort: %s:%d: disorder: %s\n" (match files with f :: _ -> f | [] -> "-") (i + 1) b) >|= fun () -> 1) else check (i + 1) r
            | _ -> Lwt.return 0
          in
          check 1 lines
        else
          let sorted = if has opts "R" then List.map snd (List.sort compare (List.map (fun l -> (Hashtbl.hash l, l)) lines)) else List.stable_sort cmp lines in
          let sorted = if has opts "u" then (let rec dedup = function a :: (b :: _ as r) when cmp a b = 0 -> dedup (a :: List.tl r) | a :: r -> a :: dedup r | [] -> [] in dedup sorted) else sorted in
          let text = join_lines ~sep ~final:true sorted in
          match value opts "o" with
          | Some f -> write_path ctx f text >>= (function Ok () -> Lwt.return rc | Error e -> usage ctx "sort" ("open failed: " ^ f ^ ": " ^ e) 2)
          | None -> ctx.out text >|= fun () -> if rc <> 0 then 2 else 0)

(* ---------- uniq ---------- *)

let uniq ctx args =
  match getopt ~numeric:"f" [ ([ "c"; "count" ], No); ([ "d"; "repeated" ], No); ([ "D"; "all-repeated" ], Opt); ([ "u"; "unique" ], No); ([ "i"; "ignore-case" ], No);
                              ([ "f"; "skip-fields" ], Req); ([ "s"; "skip-chars" ], Req); ([ "w"; "check-chars" ], Req); ([ "z"; "zero-terminated" ], No); ([ "group" ], Opt) ] args with
  | Error e -> usage ctx "uniq" e 1
  | Ok (opts, operands) -> (
      let input, output = match operands with [] -> ("-", None) | [ i ] -> (i, None) | i :: o :: _ -> (i, Some o) in
      read_path ctx input >>= function
      | Error e -> usage ctx "uniq" (input ^ ": " ^ e) 1
      | Ok s ->
          let sep = if has opts "z" then '\000' else '\n' in
          let ls = fst (split_keep_last sep s) in
          let skipf = int_value opts "f" ~default:0 and skipc = int_value opts "s" ~default:0 and w = Option.bind (value opts "w") int_of_string_opt in
          let key l =
            let rec skip_fields k s = if k = 0 then s else let i = ref 0 in while !i < String.length s && is_blank s.[!i] do incr i done; while !i < String.length s && not (is_blank s.[!i]) do incr i done; skip_fields (k - 1) (drop !i s) in
            let s = skip_fields skipf l in
            let s = if skipc < String.length s then drop skipc s else "" in
            let s = match w with Some w when w < String.length s -> String.sub s 0 w | _ -> s in
            if has opts "i" then String.lowercase_ascii s else s
          in
          let rec groups acc = function
            | [] -> List.rev acc
            | l :: r -> let k = key l in let rec take n = function x :: r when key x = k -> take (n + 1) r | r -> (n, r) in let n, rest = take 1 r in groups ((l, n, List.filteri (fun i _ -> i < n - 1) r) :: acc) rest
          in
          let b = Buffer.create (String.length s) in
          List.iter
            (fun (l, n, more) ->
              if has opts "D" then (if n > 1 then List.iter (fun x -> Buffer.add_string b x; Buffer.add_char b sep) (l :: more))
              else if (has opts "d" && n < 2) || (has opts "u" && n > 1) then ()
              else (if has opts "c" then Buffer.add_string b (Printf.sprintf "%7d " n); Buffer.add_string b l; Buffer.add_char b sep))
            (groups [] ls);
          match output with
          | Some f -> write_path ctx f (Buffer.contents b) >|= fun _ -> 0
          | None -> ctx.out (Buffer.contents b) >|= fun () -> 0)

(* ---------- cut ---------- *)

let parse_list spec =
  (* N, N-M, N-, -M -> predicate on 1-based positions *)
  let parts = String.split_on_char ',' spec in
  let ranges =
    List.map
      (fun p ->
        match String.index_opt p '-' with
        | None -> (match int_of_string_opt p with Some n when n > 0 -> Ok (n, n) | _ -> Error p)
        | Some i ->
            let a = String.sub p 0 i and b = drop (i + 1) p in
            match ((if a = "" then Some 1 else int_of_string_opt a), (if b = "" then Some max_int else int_of_string_opt b)) with
            | Some a, Some b when a >= 1 && b >= a -> Ok (a, b)
            | _ -> Error p)
      parts
  in
  match List.find_opt Result.is_error ranges with
  | Some (Error p) -> Error ("invalid field range: '" ^ p ^ "'")
  | _ -> let rs = List.filter_map Result.to_option ranges in Ok (fun k -> List.exists (fun (a, b) -> k >= a && k <= b) rs)

let cut ctx args =
  match getopt [ ([ "b"; "bytes" ], Req); ([ "c"; "characters" ], Req); ([ "f"; "fields" ], Req); ([ "d"; "delimiter" ], Req); ([ "s"; "only-delimited" ], No);
                 ([ "complement" ], No); ([ "output-delimiter" ], Req); ([ "n" ], No); ([ "z"; "zero-terminated" ], No) ] args with
  | Error e -> usage ctx "cut" e 1
  | Ok (opts, files) -> (
      let spec = match (value opts "f", value opts "c", value opts "b") with Some f, _, _ -> Some (`F, f) | None, Some c, _ -> Some (`C, c) | None, None, Some b -> Some (`C, b) | _ -> None in
      match spec with
      | None -> usage ctx "cut" "you must specify a list of bytes, characters, or fields" 1
      | Some (mode, list) -> (
          match parse_list list with
          | Error e -> usage ctx "cut" e 1
          | Ok pick ->
              let pick k = pick k <> has opts "complement" in
              let delim = match value opts "d" with Some d when d <> "" -> d.[0] | _ -> '\t' in
              let odelim = Option.value (value opts "output-delimiter") ~default:(String.make 1 delim) in
              let sep = if has opts "z" then '\000' else '\n' in
              read_inputs ctx "cut" files (fun _ s ->
                  let ls, _ = split_keep_last sep s in
                  let out =
                    List.filter_map
                      (fun l ->
                        match mode with
                        | `C -> Some (String.concat "" (List.filteri (fun i _ -> pick (i + 1)) (List.map (String.make 1) (List.of_seq (String.to_seq l)))))
                        | `F ->
                            if not (String.contains l delim) then (if has opts "s" then None else Some l)
                            else Some (String.concat odelim (List.filteri (fun i _ -> pick (i + 1)) (String.split_on_char delim l))))
                      ls
                  in
                  ctx.out (join_lines ~sep ~final:true out) >|= fun () -> 0)))

(* ---------- tr ---------- *)

let tr_set s =
  (* expand escapes, ranges and [:class:] into a char list *)
  let n = String.length s in
  let out = ref [] in
  let add c = out := c :: !out in
  let char_at i =
    if s.[i] = '\\' && i + 1 < n then
      match s.[i + 1] with
      | 'n' -> ('\n', i + 2) | 't' -> ('\t', i + 2) | 'r' -> ('\r', i + 2) | '\\' -> ('\\', i + 2) | 'a' -> ('\007', i + 2)
      | 'b' -> ('\b', i + 2) | 'f' -> ('\012', i + 2) | 'v' -> ('\011', i + 2)
      | '0' .. '7' -> let j = ref (i + 1) and v = ref 0 in while !j < n && !j < i + 4 && s.[!j] >= '0' && s.[!j] <= '7' do v := (!v * 8) + Char.code s.[!j] - 48; incr j done; (Char.chr (!v land 255), !j)
      | c -> (c, i + 2)
    else (s.[i], i + 1)
  in
  let rec go i =
    if i < n then
      if s.[i] = '[' && i + 1 < n && s.[i + 1] = ':' then
        match String.index_from_opt s (i + 2) ':' with
        | Some e when e + 1 < n && s.[e + 1] = ']' -> (
            match Glob.class_pred (String.sub s (i + 2) (e - i - 2)) with
            | Some f -> for k = 0 to 255 do if f (Char.chr k) then add (Char.chr k) done; go (e + 2)
            | None -> add '['; go (i + 1))
        | _ -> add '['; go (i + 1)
      else
        let c, j = char_at i in
        if j + 1 < n && s.[j] = '-' then (let d, k = char_at (j + 1) in for x = Char.code c to Char.code d do add (Char.chr x) done; go k)
        else (add c; go j)
  in
  go 0;
  List.rev !out

let tr ctx args =
  match getopt [ ([ "d"; "delete" ], No); ([ "s"; "squeeze-repeats" ], No); ([ "c"; "C"; "complement" ], No); ([ "t"; "truncate-set1" ], No) ] args with
  | Error e -> usage ctx "tr" e 1
  | Ok (opts, sets) -> (
      let s1, s2 = match sets with [ a ] -> (tr_set a, None) | [ a; b ] -> (tr_set a, Some (tr_set b)) | _ -> ([], None) in
      if sets = [] || List.length sets > 2 then usage ctx "tr" "missing operand" 1
      else
        let s1 = if has opts "c" then List.filter (fun c -> not (List.mem c s1)) (List.init 256 Char.chr) else s1 in
        let in1 = Array.make 256 false in
        List.iter (fun c -> in1.(Char.code c) <- true) s1;
        ctx.stdin () >>= fun input ->
        let delete = has opts "d" and squeeze = has opts "s" in
        match (delete, s2) with
        | false, None when not squeeze -> usage ctx "tr" ("missing operand after '" ^ List.hd sets ^ "'") 1
        | _ ->
            let map = Array.init 256 Char.chr in
            (match (delete, s2) with
            | false, Some t when t <> [] ->
                let t = Array.of_list t in
                let s1 = if has opts "t" then List.filteri (fun i _ -> i < Array.length t) s1 else s1 in
                List.iteri (fun i c -> map.(Char.code c) <- t.(min i (Array.length t - 1))) s1
            | _ -> ());
            let squeeze_set = Array.make 256 false in
            (match (delete, s2) with
            | true, Some t -> List.iter (fun c -> squeeze_set.(Char.code c) <- true) t
            | false, Some t -> List.iter (fun c -> squeeze_set.(Char.code c) <- true) t
            | _, None -> List.iter (fun c -> squeeze_set.(Char.code c) <- true) s1);
            let b = Buffer.create (String.length input) in
            let last = ref None in
            String.iter
              (fun c ->
                if delete && in1.(Char.code c) then ()
                else
                  let c = if delete then c else map.(Char.code c) in
                  if squeeze && squeeze_set.(Char.code c) && !last = Some c then ()
                  else (Buffer.add_char b c; last := Some c))
              input;
            ctx.out (Buffer.contents b) >|= fun () -> 0)

(* ---------- seq ---------- *)

let seq ctx args =
  let rec opts sep fmt w = function
    | "-s" :: s :: r -> opts (Stubs.unescape s) fmt w r
    | "-f" :: f :: r -> opts sep (Some f) w r
    | "-w" :: r -> opts sep fmt true r
    | a :: r when starts_with "--separator=" a -> opts (Stubs.unescape (drop 12 a)) fmt w r
    | a :: r when starts_with "-s" a && String.length a > 2 -> opts (Stubs.unescape (drop 2 a)) fmt w r
    | "--equal-width" :: r -> opts sep fmt true r
    | r -> (sep, fmt, w, r)
  in
  let sep, fmt, width, nums = opts "\n" None false args in
  let parse s = float_of_string_opt s in
  let first, inc, last =
    match List.map parse nums with
    | [ Some l ] -> (Some 1., Some 1., Some l)
    | [ Some f; Some l ] -> (Some f, Some 1., Some l)
    | [ Some f; Some i; Some l ] -> (Some f, Some i, Some l)
    | _ -> (None, None, None)
  in
  match (first, inc, last) with
  | Some f, Some i, Some l when i <> 0. ->
      let decimals = List.fold_left (fun a s -> match String.index_opt s '.' with Some k -> max a (String.length s - k - 1) | None -> a) 0 nums in
      let show v =
        match fmt with
        | Some f -> (try Printf.sprintf (Scanf.format_from_string f "%f") v with _ -> Printf.sprintf "%g" v)
        | None -> if decimals = 0 then Printf.sprintf "%.0f" v else Printf.sprintf "%.*f" decimals v
      in
      let vals = let rec go k acc = let v = f +. (float_of_int k *. i) in if (i > 0. && v > l +. 1e-9) || (i < 0. && v < l -. 1e-9) || k > 10_000_000 then List.rev acc else go (k + 1) (show v :: acc) in go 0 [] in
      let vals = if width then (let w = List.fold_left (fun a s -> max a (String.length s)) 0 vals in List.map (fun s -> if String.length s < w then (if s.[0] = '-' then "-" ^ String.make (w - String.length s) '0' ^ drop 1 s else String.make (w - String.length s) '0' ^ s) else s) vals) else vals in
      ctx.out (if vals = [] then "" else String.concat sep vals ^ "\n") >|= fun () -> 0
  | _ -> usage ctx "seq" ("invalid argument" ^ match nums with [] -> "s (usage: seq [OPTION]... [FIRST [INCREMENT]] LAST)" | _ -> ": " ^ String.concat " " nums) 1

(* ---------- tac / rev / paste / comm ---------- *)

let tac ctx files =
  read_inputs ctx "tac" files (fun _ s -> let ls, _ = split_keep_last '\n' s in ctx.out (unlines (List.rev ls)) >|= fun () -> 0)

let rev ctx files =
  read_inputs ctx "rev" files (fun _ s ->
      let ls, final = split_keep_last '\n' s in
      let r l = String.init (String.length l) (fun i -> l.[String.length l - 1 - i]) in
      ctx.out (join_lines ~sep:'\n' ~final (List.map r ls)) >|= fun () -> 0)

let paste ctx args =
  match getopt [ ([ "d"; "delimiters" ], Req); ([ "s"; "serial" ], No); ([ "z"; "zero-terminated" ], No) ] args with
  | Error e -> usage ctx "paste" e 1
  | Ok (opts, files) ->
      let delims = match value opts "d" with Some d -> (match Stubs.unescape (String.concat "\000" (String.split_on_char '\000' (if d = "\\0" then "" else d))) with "" -> [ "" ] | u -> List.map (String.make 1) (List.of_seq (String.to_seq u))) | None -> [ "\t" ] in
      let delim i = List.nth delims (i mod List.length delims) in
      let files = if files = [] then [ "-" ] else files in
      Lwt_list.map_s (fun f -> read_path ctx f >|= function Ok s -> fst (split_keep_last '\n' s) | Error _ -> []) files >>= fun cols ->
      let join l = String.concat "" (List.mapi (fun i x -> if i = 0 then x else delim (i - 1) ^ x) l) in
      let out =
        if has opts "s" then List.map join cols
        else
          let rows = List.fold_left (fun a c -> max a (List.length c)) 0 cols in
          List.init rows (fun r -> join (List.map (fun c -> Option.value (List.nth_opt c r) ~default:"") cols))
      in
      ctx.out (unlines out) >|= fun () -> 0

let comm ctx args =
  match getopt [ ([ "1" ], No); ([ "2" ], No); ([ "3" ], No); ([ "output-delimiter" ], Req); ([ "check-order" ], No); ([ "nocheck-order" ], No); ([ "total" ], No) ] args with
  | Error e -> usage ctx "comm" e 1
  | Ok (opts, [ a; b ]) -> (
      read_path ctx a >>= fun ra -> read_path ctx b >>= fun rb ->
      match (ra, rb) with
      | Ok sa, Ok sb ->
          let d = Option.value (value opts "output-delimiter") ~default:"\t" in
          let show col l =
            let skip = (col = 1 && has opts "1") || (col = 2 && has opts "2") || (col = 3 && has opts "3") in
            if skip then None
            else
              let indent = (if col >= 2 && not (has opts "1") then d else "") ^ (if col = 3 && not (has opts "2") then d else "") in
              Some (indent ^ l)
          in
          let rec go x y acc =
            match (x, y) with
            | [], [] -> List.rev acc
            | a :: r, [] -> go r [] (show 1 a :: acc)
            | [], b :: r -> go [] r (show 2 b :: acc)
            | a :: ra, b :: rb -> let c = compare a b in if c < 0 then go ra y (show 1 a :: acc) else if c > 0 then go x rb (show 2 b :: acc) else go ra rb (show 3 a :: acc)
          in
          ctx.out (unlines (List.filter_map Fun.id (go (fst (split_keep_last '\n' sa)) (fst (split_keep_last '\n' sb)) []))) >|= fun () -> 0
      | Error e, _ -> usage ctx "comm" (a ^ ": " ^ e) 1
      | _, Error e -> usage ctx "comm" (b ^ ": " ^ e) 1)
  | Ok _ -> usage ctx "comm" "missing operand" 1

(* ---------- diff ---------- *)

type edit = Keep of int * int | Del of int | Ins of int

(* Myers' O(ND) diff over arrays of comparable keys *)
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

(* change blocks: (old_start, old_len, new_start, new_len), 0-based, deletions before insertions *)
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

let iso_time t =
  let (y, mo, d), ((h, mi, s), _) = Findx.tm_of t in
  let frac = int_of_float ((t -. Float.of_int (int_of_float t)) *. 1e9) in
  Printf.sprintf "%04d-%02d-%02d %02d:%02d:%02d.%09d +0000" y mo d h mi s (max 0 frac)

type dfile = { label : string; lines : string array; missing_nl : bool; time : float }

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

let diff_spec =
  [ ([ "u" ], No); ([ "U"; "unified" ], Req); ([ "c" ], No); ([ "C"; "context" ], Req); ([ "q"; "brief" ], No); ([ "s"; "report-identical-files" ], No);
    ([ "r"; "recursive" ], No); ([ "N"; "new-file" ], No); ([ "i"; "ignore-case" ], No); ([ "w"; "ignore-all-space" ], No); ([ "b"; "ignore-space-change" ], No);
    ([ "B"; "ignore-blank-lines" ], No); ([ "E"; "ignore-tab-expansion" ], No); ([ "Z"; "ignore-trailing-space" ], No); ([ "strip-trailing-cr" ], No);
    ([ "a"; "text" ], No); ([ "label" ], Req); ([ "color" ], Opt); ([ "p"; "show-c-function" ], No); ([ "t"; "expand-tabs" ], No); ([ "T"; "initial-tab" ], No);
    ([ "y"; "side-by-side" ], No); ([ "e"; "ed" ], No); ([ "normal" ], No); ([ "no-dereference" ], No); ([ "x"; "exclude" ], Req); ([ "d"; "minimal" ], No);
    ([ "speed-large-files" ], No); ([ "unidirectional-new-file" ], No); ([ "version"; "v" ], No); ([ "help" ], No) ]

let diff ctx args =
  (* -u3 style: -U given as -u followed by digits is handled by getopt's -NUM? no: map -uN to -U N *)
  let args = List.concat_map (fun a -> if String.length a > 2 && a.[0] = '-' && a.[1] = 'u' && String.for_all (function '0' .. '9' -> true | _ -> false) (drop 2 a) then [ "-U"; drop 2 a ] else [ a ]) args in
  match getopt ~numeric:"U" diff_spec args with
  | Error e -> ctx.err ("diff: " ^ e ^ "\ndiff: Try 'diff --help' for more information.\n") >|= fun () -> 2
  | Ok (opts, _) when has opts "version" -> ctx.out "diff (GNU diffutils) 3.10 (kykeon dummy shell)\n" >|= fun () -> 0
  | Ok (opts, _) when has opts "y" || has opts "e" || has opts "c" || has opts "C" -> usage ctx "diff" "the context (-c), side-by-side (-y) and ed (-e) formats are not supported by kykeon's dummy shell; use -u" 2
  | Ok (opts, operands) -> (
      match operands with
      | [ f1; f2 ] ->
          let unified = has opts "u" || has opts "U" in
          let context = int_value opts "U" ~default:3 in
          let labels = values opts "label" in
          let key s =
            let s = if has opts "strip-trailing-cr" && ends_with "\r" s then String.sub s 0 (String.length s - 1) else s in
            let s = if has opts "i" then String.lowercase_ascii s else s in
            let s = if has opts "w" then String.concat "" (String.split_on_char ' ' (String.map (fun c -> if c = '\t' then ' ' else c) s)) else s in
            let s = if has opts "b" || has opts "Z" then (let words = List.filter (( <> ) "") (String.split_on_char ' ' (String.map (fun c -> if c = '\t' then ' ' else c) s)) in String.concat " " words ^ if has opts "b" && s <> "" && (s.[0] = ' ' || s.[0] = '\t') then "" else "") else s in
            s
          in
          let status = ref 0 in
          let load path label_idx =
            if path = "-" then ctx.stdin () >|= fun s -> Ok (s, !Vfs.now (), Option.value (List.nth_opt labels label_idx) ~default:"-")
            else
              match Vfs.resolve ~cwd:ctx.cwd path with
              | n, _ -> (
                  let label = Option.value (List.nth_opt labels label_idx) ~default:path in
                  match n.kind with
                  | Dir _ -> Lwt.return (Error `Dir)
                  | Chr _ -> Lwt.return (Ok ("", 0., label)) (* diff /dev/null NEW: a new file *)
                  | Builtin b -> Lwt.return (Ok (builtin_image b, n.mtime, label))
                  | _ -> Vfs.read_string n >|= fun s -> Ok (s, n.mtime, label))
              | exception Vfs.Err _ -> if has opts "N" then Lwt.return (Ok ("", 0., Option.value (List.nth_opt labels label_idx) ~default:path)) else Lwt.return (Error `Missing)
          in
          let mk (s, t, label) =
            let ls, final = split_keep_last '\n' s in
            { label; lines = Array.of_list ls; missing_nl = (not final) && ls <> []; time = t }
          in
          let compare_files ~header p1 p2 =
            load p1 0 >>= fun r1 ->
            load p2 1 >>= fun r2 ->
            match (r1, r2) with
            | Error `Missing, _ -> status := 2; ctx.err ("diff: " ^ p1 ^ ": No such file or directory\n")
            | _, Error `Missing -> status := 2; ctx.err ("diff: " ^ p2 ^ ": No such file or directory\n")
            | Error `Dir, _ | _, Error `Dir -> status := 2; ctx.err "diff: cannot compare a directory with a file\n"
            | Ok x, Ok y ->
                let a = mk x and b = mk y in
                let ka = Array.mapi (fun i l -> key l ^ if i = Array.length a.lines - 1 && a.missing_nl then "\000" else "") a.lines in
                let kb = Array.mapi (fun i l -> key l ^ if i = Array.length b.lines - 1 && b.missing_nl then "\000" else "") b.lines in
                let bl = blocks (myers ka kb) in
                let bl = if has opts "B" then List.filter (fun (os, ol, ns, nl) -> not (Array.for_all (fun l -> String.trim l = "") (Array.sub a.lines os ol) && Array.for_all (fun l -> String.trim l = "") (Array.sub b.lines ns nl))) bl else bl in
                if bl = [] then (if has opts "s" then ctx.out (Printf.sprintf "Files %s and %s are identical\n" p1 p2) else Lwt.return_unit)
                else begin
                  status := max !status 1;
                  if has opts "q" then ctx.out (Printf.sprintf "Files %s and %s differ\n" p1 p2)
                  else ctx.out (header ^ if unified then format_unified ~context a b bl else format_normal a b bl)
                end
          in
          let is_dir p = match Vfs.lookup ~cwd:ctx.cwd p with Some { kind = Dir _; _ } -> true | _ -> false in
          let rec compare_dirs d1 d2 =
            let names d = match Vfs.lookup ~cwd:ctx.cwd d with Some n -> List.map fst (sorted_entries n) | None -> [] in
            let all = List.sort_uniq compare (names d1 @ names d2) in
            Lwt_list.iter_s
              (fun nm ->
                let p1 = join d1 nm and p2 = join d2 nm in
                let e1 = Vfs.lookup ~cwd:ctx.cwd p1 <> None and e2 = Vfs.lookup ~cwd:ctx.cwd p2 <> None in
                if e1 && e2 then
                  if is_dir p1 && is_dir p2 then (if has opts "r" then compare_dirs p1 p2 else ctx.out (Printf.sprintf "Common subdirectories: %s and %s\n" p1 p2))
                  else
                    let flags = String.concat "" (List.filter_map (fun (k, _) -> if String.length k = 1 && k <> "U" then Some k else None) opts) in
                    compare_files ~header:(Printf.sprintf "diff -%s %s %s\n" (if flags = "" then "" else flags) p1 p2 |> fun s -> if flags = "" then Printf.sprintf "diff %s %s\n" p1 p2 else s) p1 p2
                else if has opts "N" then compare_files ~header:(Printf.sprintf "diff %s %s\n" p1 p2) p1 p2
                else (status := max !status 1; ctx.out (Printf.sprintf "Only in %s: %s\n" (if e1 then d1 else d2) nm)))
              all
          in
          (if is_dir f1 && is_dir f2 then compare_dirs f1 f2
           else if is_dir f1 then compare_files ~header:"" (join f1 (Filename.basename f2)) f2
           else if is_dir f2 then compare_files ~header:"" f1 (join f2 (Filename.basename f1))
           else compare_files ~header:"" f1 f2)
          >|= fun () -> !status
      | [] | [ _ ] -> ctx.err ("diff: missing operand after '" ^ String.concat " " operands ^ "'\ndiff: Try 'diff --help' for more information.\n") >|= fun () -> 2
      | _ -> ctx.err ("diff: extra operand '" ^ List.nth operands 2 ^ "'\n") >|= fun () -> 2)

let cmp ctx args =
  match getopt [ ([ "s"; "quiet"; "silent" ], No); ([ "l"; "verbose" ], No); ([ "b"; "print-bytes" ], No); ([ "n"; "bytes" ], Req); ([ "i"; "ignore-initial" ], Req) ] args with
  | Error e -> usage ctx "cmp" e 2
  | Ok (opts, [ a; b ]) -> (
      read_path ctx a >>= fun ra -> read_path ctx b >>= fun rb ->
      match (ra, rb) with
      | Ok x, Ok y ->
          let n = min (String.length x) (String.length y) in
          let rec first i line = if i >= n then None else if x.[i] <> y.[i] then Some (i, line) else first (i + 1) (if x.[i] = '\n' then line + 1 else line) in
          (match first 0 1 with
          | Some (i, line) -> if has opts "s" then Lwt.return 1 else ctx.out (Printf.sprintf "%s %s differ: byte %d, line %d\n" a b (i + 1) line) >|= fun () -> 1
          | None ->
              if String.length x = String.length y then Lwt.return 0
              else
                let short = if String.length x < String.length y then a else b in
                let lines = String.fold_left (fun acc c -> if c = '\n' then acc + 1 else acc) 0 (String.sub x 0 n) in
                if has opts "s" then Lwt.return 1 else ctx.err (Printf.sprintf "cmp: EOF on %s after byte %d, line %d\n" short n (lines + if n > 0 && x.[n - 1] <> '\n' then 1 else 0)) >|= fun () -> 1)
      | Error e, _ -> usage ctx "cmp" (a ^ ": " ^ e) 2
      | _, Error e -> usage ctx "cmp" (b ^ ": " ^ e) 2)
  | Ok (_, [ a ]) -> usage ctx "cmp" ("missing operand after '" ^ a ^ "'") 2
  | Ok _ -> usage ctx "cmp" "missing operand" 2

(* ---------- mktemp ---------- *)

let rng = ref None

let mktemp ctx args =
  match getopt [ ([ "d"; "directory" ], No); ([ "u"; "dry-run" ], No); ([ "q"; "quiet" ], No); ([ "p" ], Req); ([ "tmpdir" ], Opt); ([ "t" ], No); ([ "suffix" ], Req) ] args with
  | Error e -> usage ctx "mktemp" e 1
  | Ok (opts, operands) -> (
      let st = match !rng with Some s -> s | None -> let s = Random.State.make [| int_of_float (!Vfs.now () *. 1000.) land 0x3fffffff; 1729 |] in rng := Some s; s in
      let tmpdir = match (value opts "p", value opts "tmpdir") with Some d, _ | None, Some d when d <> "" -> d | _ -> Option.value (getenv ctx "TMPDIR") ~default:"/tmp" in
      let template, in_tmp =
        match operands with
        | [] -> ("tmp.XXXXXXXXXX", true)
        | [ t ] -> (t, has opts "p" || has opts "tmpdir" || has opts "t")
        | _ -> ("", false)
      in
      let suffix = Option.value (value opts "suffix") ~default:"" in
      let xs = let n = String.length template in let k = ref n in while !k > 0 && template.[!k - 1] = 'X' do decr k done; n - !k in
      if template = "" then usage ctx "mktemp" "too many templates" 1
      else if xs < 3 then usage ctx "mktemp" ("too few X's in template '" ^ template ^ "'") 1
      else
        let alphabet = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789" in
        let rec attempt k =
          let name = String.sub template 0 (String.length template - xs) ^ String.init xs (fun _ -> alphabet.[Random.State.int st (String.length alphabet)]) ^ suffix in
          let path = if in_tmp then join tmpdir name else name in
          if Vfs.lookup ~cwd:ctx.cwd path <> None && k < 100 then attempt (k + 1) else path
        in
        let path = attempt 0 in
        if has opts "u" then ctx.out (path ^ "\n") >|= fun () -> 0
        else
          match Vfs.parent ~cwd:ctx.cwd path with
          | exception Vfs.Err _ -> if has opts "q" then Lwt.return 1 else usage ctx "mktemp" ("failed to create " ^ (if has opts "d" then "directory" else "file") ^ " via template '" ^ path ^ "': No such file or directory") 1
          | dir, name ->
              let node = if has opts "d" then Vfs.mk (Dir (Hashtbl.create 8)) 0o700 else Vfs.new_file ~mode:0o600 "" in
              node.mtime <- !Vfs.now ();
              Vfs.add dir name node;
              ctx.out (path ^ "\n") >|= fun () -> 0)

(* ---------- checksums ---------- *)

let digest algo s =
  match algo with
  | "md5" -> Digestif.MD5.(to_hex (digest_string s))
  | "sha1" -> Digestif.SHA1.(to_hex (digest_string s))
  | "sha224" -> Digestif.SHA224.(to_hex (digest_string s))
  | "sha256" -> Digestif.SHA256.(to_hex (digest_string s))
  | "sha384" -> Digestif.SHA384.(to_hex (digest_string s))
  | "sha512" -> Digestif.SHA512.(to_hex (digest_string s))
  | _ -> Digestif.BLAKE2B.(to_hex (digest_string s))

let checksum algo ctx args =
  let name = algo ^ "sum" in
  match getopt [ ([ "c"; "check" ], No); ([ "b"; "binary" ], No); ([ "t"; "text" ], No); ([ "tag" ], No); ([ "quiet" ], No); ([ "status" ], No);
                 ([ "strict" ], No); ([ "w"; "warn" ], No); ([ "z"; "zero" ], No); ([ "ignore-missing" ], No); ([ "l"; "length" ], Req) ] args with
  | Error e -> usage ctx name e 1
  | Ok (opts, files) ->
      let tag = String.uppercase_ascii (if algo = "b2" then "BLAKE2b" else algo) in
      if has opts "c" then begin
        let bad = ref 0 and missing = ref 0 in
        read_inputs ctx name files (fun _ s ->
            Lwt_list.iter_s
              (fun l ->
                let l = String.trim l in
                if l = "" then Lwt.return_unit
                else
                  let parsed =
                    match String.index_opt l ' ' with
                    | Some i when i + 1 < String.length l -> Some (String.sub l 0 i, let rest = drop (i + 1) l in if rest <> "" && (rest.[0] = ' ' || rest.[0] = '*') then drop 1 rest else rest)
                    | _ -> None
                  in
                  match parsed with
                  | None -> Lwt.return_unit
                  | Some (hash, f) -> (
                      read_path ctx f >>= function
                      | Error _ -> incr missing; if has opts "ignore-missing" then Lwt.return_unit else ctx.out (f ^ ": FAILED open or read\n")
                      | Ok content ->
                          let ok = String.lowercase_ascii hash = digest algo content in
                          if not ok then incr bad;
                          if has opts "status" || (ok && has opts "quiet") then Lwt.return_unit else ctx.out (f ^ ": " ^ (if ok then "OK" else "FAILED") ^ "\n")))
              (lines s)
            >|= fun () -> 0)
        >>= fun rc ->
        (if !bad > 0 && not (has opts "status") then ctx.err (Printf.sprintf "%s: WARNING: %d computed checksum%s did NOT match\n" name !bad (if !bad = 1 then "" else "s")) else Lwt.return_unit) >>= fun () ->
        (if !missing > 0 && not (has opts "status" || has opts "ignore-missing") then ctx.err (Printf.sprintf "%s: WARNING: %d listed file%s could not be read\n" name !missing (if !missing = 1 then "" else "s")) else Lwt.return_unit) >|= fun () ->
        if rc <> 0 || !bad > 0 || !missing > 0 then 1 else 0
      end
      else
        read_inputs ctx name files (fun f s ->
            let h = digest algo s in
            ctx.out ((if has opts "tag" then Printf.sprintf "%s (%s) = %s" tag f h else Printf.sprintf "%s %s%s" h (if has opts "b" then "*" else " ") f) ^ "\n") >|= fun () -> 0)

(* ---------- date ---------- *)

let days = [| "Sunday"; "Monday"; "Tuesday"; "Wednesday"; "Thursday"; "Friday"; "Saturday" |]

let months_long = [| "January"; "February"; "March"; "April"; "May"; "June"; "July"; "August"; "September"; "October"; "November"; "December" |]

let strftime fmt t =
  let p = match Ptime.of_float_s t with Some p -> p | None -> Ptime.epoch in
  let (y, mo, d), ((h, mi, s), _) = Ptime.to_date_time p in
  let wd = match Ptime.weekday p with `Sun -> 0 | `Mon -> 1 | `Tue -> 2 | `Wed -> 3 | `Thu -> 4 | `Fri -> 5 | `Sat -> 6 in
  let yday = match Ptime.of_date (y, 1, 1) with Some jan1 -> int_of_float (Ptime.Span.to_float_s (Ptime.diff p jan1) /. 86400.) + 1 | None -> 1 in
  let b = Buffer.create 32 and n = String.length fmt in
  let rec go i =
    if i < n then
      if fmt.[i] = '%' && i + 1 < n then begin
        let pad, i = match fmt.[i + 1] with ('-' | '_' | '0') as c when i + 2 < n -> (Some c, i + 1) | _ -> (None, i) in
        let num w v = match pad with Some '-' -> string_of_int v | Some '_' -> Printf.sprintf "%*d" w v | _ -> Printf.sprintf "%0*d" w v in
        let h12 = if h mod 12 = 0 then 12 else h mod 12 in
        (match fmt.[i + 1] with
        | 'Y' -> Buffer.add_string b (string_of_int y) | 'C' -> Buffer.add_string b (num 2 (y / 100)) | 'y' -> Buffer.add_string b (num 2 (y mod 100))
        | 'm' -> Buffer.add_string b (num 2 mo) | 'd' -> Buffer.add_string b (num 2 d) | 'e' -> Buffer.add_string b (match pad with Some _ -> num 2 d | None -> Printf.sprintf "%2d" d)
        | 'H' -> Buffer.add_string b (num 2 h) | 'k' -> Buffer.add_string b (Printf.sprintf "%2d" h) | 'I' -> Buffer.add_string b (num 2 h12) | 'l' -> Buffer.add_string b (Printf.sprintf "%2d" h12)
        | 'M' -> Buffer.add_string b (num 2 mi) | 'S' -> Buffer.add_string b (num 2 s) | 'N' -> Buffer.add_string b (Printf.sprintf "%09d" (int_of_float ((t -. floor t) *. 1e9)))
        | 'p' -> Buffer.add_string b (if h < 12 then "AM" else "PM") | 'P' -> Buffer.add_string b (if h < 12 then "am" else "pm")
        | 's' -> Buffer.add_string b (Printf.sprintf "%.0f" (floor t)) | 'j' -> Buffer.add_string b (num 3 yday) | 'u' -> Buffer.add_string b (string_of_int (if wd = 0 then 7 else wd))
        | 'w' -> Buffer.add_string b (string_of_int wd) | 'a' -> Buffer.add_string b (String.sub days.(wd) 0 3) | 'A' -> Buffer.add_string b days.(wd)
        | 'b' | 'h' -> Buffer.add_string b (String.sub months_long.(mo - 1) 0 3) | 'B' -> Buffer.add_string b months_long.(mo - 1)
        | 'Z' -> Buffer.add_string b "UTC" | 'z' -> Buffer.add_string b "+0000" | 'F' -> Buffer.add_string b (Printf.sprintf "%04d-%02d-%02d" y mo d)
        | 'T' -> Buffer.add_string b (Printf.sprintf "%02d:%02d:%02d" h mi s) | 'R' -> Buffer.add_string b (Printf.sprintf "%02d:%02d" h mi)
        | 'D' -> Buffer.add_string b (Printf.sprintf "%02d/%02d/%02d" mo d (y mod 100)) | 'r' -> Buffer.add_string b (Printf.sprintf "%02d:%02d:%02d %s" h12 mi s (if h < 12 then "AM" else "PM"))
        | 'c' -> Buffer.add_string b (Printf.sprintf "%s %s %2d %02d:%02d:%02d %d" (String.sub days.(wd) 0 3) (String.sub months_long.(mo - 1) 0 3) d h mi s y)
        | 'x' -> Buffer.add_string b (Printf.sprintf "%02d/%02d/%02d" mo d (y mod 100)) | 'X' -> Buffer.add_string b (Printf.sprintf "%02d:%02d:%02d" h mi s)
        | 'n' -> Buffer.add_char b '\n' | 't' -> Buffer.add_char b '\t' | '%' -> Buffer.add_char b '%'
        | 'V' | 'U' | 'W' -> Buffer.add_string b (num 2 (((yday + 6) / 7)))
        | 'G' -> Buffer.add_string b (string_of_int y)
        | c -> Buffer.add_char b '%'; Buffer.add_char b c);
        go (i + 2)
      end
      else (Buffer.add_char b fmt.[i]; go (i + 1))
  in
  go 0;
  Buffer.contents b

(* date -d: @SECS, now/today/yesterday/tomorrow, YYYY-MM-DD[ T]HH:MM[:SS], "N unit(s) ago", "+N unit" *)
let parse_date now s =
  let s = String.trim (String.lowercase_ascii s) in
  let unit_secs u =
    let u = if ends_with "s" u then String.sub u 0 (String.length u - 1) else u in
    match u with "sec" | "second" -> Some 1. | "min" | "minute" -> Some 60. | "hour" -> Some 3600. | "day" -> Some 86400. | "week" -> Some 604800. | "month" -> Some 2592000. | "year" -> Some 31536000. | _ -> None
  in
  if starts_with "@" s then float_of_string_opt (drop 1 s)
  else
    match s with
    | "" | "now" | "today" -> Some now
    | "yesterday" -> Some (now -. 86400.)
    | "tomorrow" -> Some (now +. 86400.)
    | _ -> (
        match String.split_on_char ' ' s |> List.filter (( <> ) "") with
        | [ n; u; "ago" ] -> (match (float_of_string_opt n, unit_secs u) with Some n, Some k -> Some (now -. (n *. k)) | _ -> None)
        | [ n; u ] when (match unit_secs u with Some _ -> true | None -> false) -> (match (float_of_string_opt n, unit_secs u) with Some n, Some k -> Some (now +. (n *. k)) | _ -> None)
        | _ -> (
            let s = String.map (fun c -> if c = 't' then ' ' else c) s in
            let s = if ends_with "z" s then String.sub s 0 (String.length s - 1) else s in
            try
              Scanf.sscanf s "%d-%d-%d %d:%d:%d" (fun y mo d h mi sec -> Option.map Ptime.to_float_s (Ptime.of_date_time ((y, mo, d), ((h, mi, sec), 0))))
            with _ -> (
              try Scanf.sscanf s "%d-%d-%d %d:%d" (fun y mo d h mi -> Option.map Ptime.to_float_s (Ptime.of_date_time ((y, mo, d), ((h, mi, 0), 0))))
              with _ -> (try Scanf.sscanf s "%d-%d-%d%!" (fun y mo d -> Option.map Ptime.to_float_s (Ptime.of_date_time ((y, mo, d), ((0, 0, 0), 0)))) with _ -> None))))

let date ctx args =
  let rec go fmt t utc = function
    | [] -> Ok (fmt, t)
    | ("-u" | "--utc" | "--universal") :: r -> go fmt t true r
    | ("-d" | "--date") :: s :: r -> (match parse_date (!Vfs.now ()) s with Some v -> go fmt (Some v) utc r | None -> Error ("invalid date '" ^ s ^ "'"))
    | a :: r when starts_with "--date=" a -> (match parse_date (!Vfs.now ()) (drop 7 a) with Some v -> go fmt (Some v) utc r | None -> Error ("invalid date '" ^ drop 7 a ^ "'"))
    | ("-r" | "--reference") :: f :: r -> (match Vfs.lookup ~cwd:ctx.cwd f with Some n -> go fmt (Some n.mtime) utc r | None -> Error (f ^ ": No such file or directory"))
    | a :: r when starts_with "-I" a || starts_with "--iso-8601" a ->
        let spec = if starts_with "-I" a then drop 2 a else (match String.index_opt a '=' with Some i -> drop (i + 1) a | None -> "") in
        go (Some (match spec with "seconds" -> "%Y-%m-%dT%H:%M:%S+00:00" | "minutes" -> "%Y-%m-%dT%H:%M+00:00" | "hours" -> "%Y-%m-%dT%H+00:00" | "ns" -> "%Y-%m-%dT%H:%M:%S,%N+00:00" | _ -> "%Y-%m-%d")) t utc r
    | ("-R" | "--rfc-email") :: r -> go (Some "%a, %d %b %Y %H:%M:%S +0000") t utc r
    | a :: r when starts_with "--rfc-3339=" a -> go (Some (match drop 11 a with "date" -> "%Y-%m-%d" | "ns" -> "%Y-%m-%d %H:%M:%S.%N+00:00" | _ -> "%Y-%m-%d %H:%M:%S+00:00")) t utc r
    | a :: r when starts_with "+" a -> go (Some (drop 1 a)) t utc r
    | a :: _ -> Error ("invalid date '" ^ a ^ "'")
  in
  match go None None false args with
  | Error e -> usage ctx "date" e 1
  | Ok (fmt, t) ->
      let t = Option.value t ~default:(!Vfs.now ()) in
      ctx.out (strftime (Option.value fmt ~default:"%a %b %e %H:%M:%S %Z %Y") t ^ "\n") >|= fun () -> 0
