(* Shell patterns (fnmatch): * ? [abc] [a-z] [!x] [^x] [[:alpha:]] and \
   escapes.  Used by the dummy shell (case, [[ == ]], ${v%pat}, pathname
   expansion), find -name/-path, grep --include and rg -g / .gitignore.

   [~slash:true] is pathname mode: * ? and brackets never match '/', and a
   ** component matches any number of directories (gitignore style).
   [~icase] folds ASCII case. *)

let class_pred = function
  | "alpha" -> Some (function 'a' .. 'z' | 'A' .. 'Z' -> true | _ -> false)
  | "digit" -> Some (function '0' .. '9' -> true | _ -> false)
  | "alnum" -> Some (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' -> true | _ -> false)
  | "upper" -> Some (function 'A' .. 'Z' -> true | _ -> false)
  | "lower" -> Some (function 'a' .. 'z' -> true | _ -> false)
  | "space" -> Some (function ' ' | '\t' | '\n' | '\r' | '\011' | '\012' -> true | _ -> false)
  | "blank" -> Some (function ' ' | '\t' -> true | _ -> false)
  | "punct" -> Some (fun c -> let k = Char.code c in k > 32 && k < 127 && not (match c with 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' -> true | _ -> false))
  | "print" -> Some (fun c -> let k = Char.code c in k >= 32 && k < 127)
  | "graph" -> Some (fun c -> let k = Char.code c in k > 32 && k < 127)
  | "cntrl" -> Some (fun c -> let k = Char.code c in k < 32 || k = 127)
  | "xdigit" -> Some (function '0' .. '9' | 'a' .. 'f' | 'A' .. 'F' -> true | _ -> false)
  | "word" -> Some (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' -> true | _ -> false)
  | _ -> None

(* The bracket expression starting at pat.[i] = '['.  Returns the predicate
   and the index after the closing ']', or None if it does not close (the
   '[' is then an ordinary character). *)
let bracket pat i =
  let n = String.length pat in
  let j = i + 1 in
  let neg, j = if j < n && (pat.[j] = '!' || pat.[j] = '^') then (true, j + 1) else (false, j) in
  let items = ref [] in
  let add f = items := f :: !items in
  let rec go k first =
    if k >= n then None
    else if pat.[k] = ']' && not first then Some (k + 1)
    else if pat.[k] = '[' && k + 1 < n && pat.[k + 1] = ':' then
      match String.index_from_opt pat (k + 2) ':' with
      | Some e when e + 1 < n && pat.[e + 1] = ']' -> (
          match class_pred (String.sub pat (k + 2) (e - k - 2)) with
          | Some f -> add f; go (e + 2) false
          | None -> add (fun c -> c = '['); go (k + 1) false)
      | _ -> add (fun c -> c = '['); go (k + 1) false
    else
      let c, k = if pat.[k] = '\\' && k + 1 < n then (pat.[k + 1], k + 2) else (pat.[k], k + 1) in
      if k + 1 < n && pat.[k] = '-' && pat.[k + 1] <> ']' then
        let d, k' = if pat.[k + 1] = '\\' && k + 2 < n then (pat.[k + 2], k + 3) else (pat.[k + 1], k + 2) in
        add (fun x -> x >= c && x <= d);
        go k' false
      else (add (fun x -> x = c); go k false)
  in
  match go j true with
  | None -> None
  | Some e ->
      let items = !items in
      Some ((fun c -> List.exists (fun f -> f c) items <> neg), e)

let lower = Char.lowercase_ascii

let matches ?(slash = false) ?(icase = false) pat s =
  let pn = String.length pat and sn = String.length s in
  let eq a b = if icase then lower a = lower b else a = b in
  let pred_ok f c = if icase then f (lower c) || f (Char.uppercase_ascii c) else f c in
  let rec go i j =
    if i = pn then j = sn
    else
      match pat.[i] with
      | '*' when slash && i + 1 < pn && pat.[i + 1] = '*' && (i = 0 || pat.[i - 1] = '/') && (i + 2 = pn || pat.[i + 2] = '/') ->
          (* ** : any number of whole components *)
          if i + 2 = pn then true
          else
            (* "**/" matches zero or more leading directories *)
            let rec try_at k = go (i + 3) k || (match String.index_from_opt s k '/' with Some e -> try_at (e + 1) | None -> false) in
            try_at j
      | '*' ->
          let rec star k = go (i + 1) k || (k < sn && (not (slash && s.[k] = '/')) && star (k + 1)) in
          star j
      | '?' -> j < sn && (not (slash && s.[j] = '/')) && go (i + 1) (j + 1)
      | '[' -> (
          match bracket pat i with
          | Some (f, e) -> j < sn && (not (slash && s.[j] = '/')) && pred_ok f s.[j] && go e (j + 1)
          | None -> j < sn && s.[j] = '[' && go (i + 1) (j + 1))
      | '\\' when i + 1 < pn -> j < sn && eq s.[j] pat.[i + 1] && go (i + 2) (j + 1)
      | c -> j < sn && eq s.[j] c && go (i + 1) (j + 1)
  in
  go 0 0

(* does the pattern use any wildcard? *)
let is_pattern pat =
  let n = String.length pat in
  let rec go i = i < n && (match pat.[i] with '*' | '?' -> true | '[' -> bracket pat i <> None | '\\' -> go (i + 2) | _ -> go (i + 1)) in
  go 0

(* the longest/shortest prefix or suffix of s matching pat, for ${v#p} ${v##p} ${v%p} ${v%%p} *)
let strip_prefix ~longest pat s =
  let n = String.length s in
  let rec find k step stop = if k = stop + step then s else if matches pat (String.sub s 0 k) then String.sub s k (n - k) else find (k + step) step stop in
  if longest then find n (-1) 0 else find 0 1 n

let strip_suffix ~longest pat s =
  let n = String.length s in
  let rec find k step stop = if k = stop + step then s else if matches pat (String.sub s k (n - k)) then String.sub s 0 k else find (k + step) step stop in
  if longest then find 0 1 n else find n (-1) 0
