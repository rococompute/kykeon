(* Frozen original date implementation with observation-only native wrappers. *)
open Lwt.Infix
open Cmd
exception Fault
let events = ref []
let failure = ref None
let calls = ref 0
let emit name args =
  events := (name,args)::!events;
  let i= !calls in incr calls;if Some i= !failure then raise Fault
let reset ?fault () = events:=[];failure:=fault;calls:=0
let float_of_string_opt text = emit "float" [text];Stdlib.float_of_string_opt text
module Scanf = struct
  include Stdlib.Scanf
  let sscanf text format callback = emit "scan" [text;string_of_format format];Stdlib.Scanf.sscanf text format callback
end
module Array = struct
  include Stdlib.Array
  let get values pos = emit "name" [string_of_int(Stdlib.Array.length values);string_of_int pos];Stdlib.Array.get values pos
end
module Vfs = struct
  include Vfs
  let lookup ~cwd path = emit "reference" [path];Vfs.lookup ~cwd path
end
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
