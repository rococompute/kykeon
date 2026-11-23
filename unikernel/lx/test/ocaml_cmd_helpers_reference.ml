(* Frozen helpers from 6d66ddd. Bodies are unmodified; observable standard
   library/VFS wrappers expose primitive order without widening catches. *)
open Lwt.Infix
open Cmd
let events=ref []and after=ref None and count=ref 0 and failure=ref 0
let emit event=events:=event::!events;let n= !count in incr count;if Some n= !after then
 match !failure with 0->failwith"helper injected"|1->invalid_arg"helper injected"|_->raise(Vfs.Err 22)
module Raw_string=String
module String=struct
 include String
 let length value=emit("length:"^string_of_int(Raw_string.length value));Raw_string.length value
 let sub value offset length=emit(Printf.sprintf"sub:%d:%d"offset length);Raw_string.sub value offset length
 let split_on_char byte text=emit("split:"^string_of_int(Char.code byte));Raw_string.split_on_char byte text
 let concat separator values=emit"concat";Raw_string.concat separator values
 let trim text=emit("trim:"^text);Raw_string.trim text
end
module Raw_list=List
module List=struct
 include List
 let map fn values=emit"map";Raw_list.map fn values
 let sort fn values=emit"sort";Raw_list.sort fn values
end
let compare a b=emit(Printf.sprintf"compare:%S:%S"a b);Stdlib.compare a b
let int_of_string_opt text=emit("integer:"^text);int_of_string_opt text
module Vfs=struct
 include Vfs
 let normalize ~cwd path=emit("normalize:"^cwd^":"^path);Vfs.normalize ~cwd path
end
module Raw_hashtbl=Hashtbl
let mutation=ref(fun()->())
let observed_pairs:(string*Vfs.node)list ref=ref[]
module Hashtbl=struct
 include Hashtbl
 let fold fn table initial=emit"snapshot";(!mutation)();let result=Raw_hashtbl.fold fn table initial in observed_pairs:=result;result
end
let no_input () = Lwt.return ""

let getenv ctx k = List.assoc_opt k ctx.env

let lines s =
  let l = String.split_on_char '\n' s in
  match List.rev l with "" :: r -> List.rev r | _ -> l

let unlines l = String.concat "" (List.map (fun x -> x ^ "\n") l)

let starts_with p s = String.length s >= String.length p && String.sub s 0 (String.length p) = p

let ends_with p s = let n = String.length s and k = String.length p in n >= k && String.sub s (n - k) k = p

let drop k s = String.sub s k (String.length s - k)

let abs ctx p = Vfs.normalize ~cwd:ctx.cwd p

(* path for display: a directory operand joined with a name below it *)
let join dir name =
  if dir = "" then name else if dir = "/" then "/" ^ name else if ends_with "/" dir then dir ^ name else dir ^ "/" ^ name

let sorted_entries (n : Vfs.node) =
  match n.kind with Dir h -> List.sort (fun (a, _) (b, _) -> compare a b) (Hashtbl.fold (fun k v a -> (k, v) :: a) h []) | _ -> []

let is_binary s =
  let n = min (String.length s) 65536 in
  let rec go i = i < n && (s.[i] = '\000' || go (i + 1)) in
  go 0

let has opts k = List.mem_assoc k opts

let value opts k = List.fold_left (fun acc (k', v) -> if k' = k then v else acc) None opts

let values opts k = List.filter_map (fun (k', v) -> if k' = k then v else None) opts

let int_value opts k ~default = match value opts k with Some v -> Option.value (int_of_string_opt (String.trim v)) ~default | None -> default

(* fail with the usual "NAME: message" and status *)
let usage ctx name msg rc = ctx.err (name ^ ": " ^ msg ^ "\n") >|= fun () -> rc
