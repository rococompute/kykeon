(* Original primary predicates frozen from bf6f6aa; effects supplied by tests. *)
include Ocaml_find_format_reference
open Cmd
exception Unhandled
let int_of_float value=call "int-of-float" (Int64.to_string(Int64.bits_of_float value));Stdlib.int_of_float value
module Glob=struct
 include Glob
 let matches ~icase pattern text=call "glob" ((if icase then "i:"else"s:")^pattern^":"^text);Glob.matches ~icase pattern text
end
module Regex=struct
 include Regex
 let to_re ~icase syntax pattern=call "regex-parse" ((if icase then "i:"else"s:")^(match syntax with Regex.Bre->"bre:"|Regex.Ere->"ere:"|Regex.Rust->"rust:")^pattern);Regex.to_re ~icase syntax pattern
end
module Re=struct
 include Re
 let compile raw=call "regex-compile" "";Re.compile raw
 let execp compiled text=call "regex-exec" text;Re.execp compiled text
end
type controls={follow:bool ref;maxdepth:int option ref;mindepth:int ref;depth_first:bool ref;regex_bre:bool ref}
let compile ~now ~arg ~(lookup_node:string->Vfs.node option) controls t=
 let follow=controls.follow and maxdepth=controls.maxdepth and mindepth=controls.mindepth and depth_first=controls.depth_first and regex_bre=controls.regex_bre in
 let pure f=f in
 let name_test ~icase ~whole pat=pure(fun e->if whole then Glob.matches ~icase pat e.display else Glob.matches ~icase pat(Filename.basename e.display))in
 let time_test name spec ~scale=let cmp,n=num_cmp spec in pure(fun e->let age=int_of_float(floor((now-.e.node.mtime)/.scale))in cmp_ok cmp age n)in
 try Some(match t with
        | "-name" -> name_test ~icase:false ~whole:false (arg t)
        | "-iname" -> name_test ~icase:true ~whole:false (arg t)
        | "-path" | "-wholename" -> name_test ~icase:false ~whole:true (arg t)
        | "-ipath" | "-iwholename" -> name_test ~icase:true ~whole:true (arg t)
        | "-lname" | "-ilname" -> let pat = arg t in pure (fun e -> match e.lnode.kind with Symlink target -> Glob.matches ~icase:(t = "-ilname") pat target | _ -> false)
        | "-regex" | "-iregex" -> (
            let src = arg t in
            match Regex.to_re ~icase:(t = "-iregex") (if !regex_bre then Regex.Bre else Regex.Ere) src with
            | Ok (r, _) -> let re = Re.compile (Re.longest (Re.seq [ Re.bos; r; Re.eos ])) in pure (fun e -> Re.execp re e.display)
            | Error m -> raise (Bad ("invalid regular expression `" ^ src ^ "': " ^ m)))
        | "-regextype" -> (match arg t with "posix-extended" | "egrep" | "posix-egrep" | "awk" | "posix-awk" -> regex_bre := false | _ -> regex_bre := true); pure (fun _ -> true)
        | "-type" | "-xtype" ->
            let spec = arg t in
            let kinds = List.map (fun s -> if s = "" then ' ' else s.[0]) (String.split_on_char ',' spec) in
            pure (fun e -> let n = if t = "-xtype" || !follow then e.node else e.lnode in List.mem (kind_char n) kinds)
        | "-size" -> let cmp, n, unit = size_units (arg t) in pure (fun e -> let sz = Vfs.size e.node in let units = (sz + unit - 1) / unit in cmp_ok cmp units n)
        | "-empty" -> pure (fun e -> match e.node.kind with Dir h -> Hashtbl.length h = 0 | File _ -> Vfs.size e.node = 0 | _ -> false)
        | "-newer" | "-anewer" | "-cnewer" -> (
            let f = arg t in
            match lookup_node f with Some r -> let mt = r.mtime in pure (fun e -> e.node.mtime > mt) | None -> raise (Bad ("`" ^ f ^ "': No such file or directory")))
        | "-mtime" | "-atime" | "-ctime" -> time_test t (arg t) ~scale:86400.
        | "-mmin" | "-amin" | "-cmin" -> time_test t (arg t) ~scale:60.
        | "-perm" ->
            let mode, bits = parse_perm (arg t) in
            pure (fun e -> let m = e.node.mode land 0o7777 in match mode with `Exact -> m = bits | `All -> m land bits = bits | `Any -> bits = 0 || m land bits <> 0)
        | "-executable" -> pure (fun e -> match e.node.kind with Builtin _ -> true | Dir _ -> true | _ -> e.node.mode land 0o111 <> 0)
        | "-readable" | "-writable" -> pure (fun _ -> true)
        | "-user" | "-group" -> ignore (arg t); pure (fun _ -> true)
        | "-uid" | "-gid" -> let v = arg t in pure (fun _ -> v = "1000" || v = "+0" || v = "-1001")
        | "-nouser" | "-nogroup" -> pure (fun _ -> false)
        | "-links" -> let cmp, n = num_cmp (arg t) in pure (fun e -> cmp_ok cmp e.node.nlink n)
        | "-inum" -> let cmp, n = num_cmp (arg t) in pure (fun e -> cmp_ok cmp e.node.ino n)
        | "-samefile" -> (let f = arg t in match lookup_node f with Some r -> pure (fun e -> e.node == r) | None -> raise (Bad ("`" ^ f ^ "': No such file or directory")))
        | "-true" -> pure (fun _ -> true)
        | "-false" -> pure (fun _ -> false)
        | "-maxdepth" -> (match int_of_string_opt (arg t) with Some n -> maxdepth := Some n; pure (fun _ -> true) | None -> raise (Bad "invalid argument to -maxdepth"))
        | "-mindepth" -> (match int_of_string_opt (arg t) with Some n -> mindepth := n; pure (fun _ -> true) | None -> raise (Bad "invalid argument to -mindepth"))
        | "-depth" | "-d" -> depth_first := true; pure (fun _ -> true)
        | "-follow" -> follow := true; pure (fun _ -> true)
        | "-xdev" | "-mount" | "-noleaf" | "-ignore_readdir_race" | "-noignore_readdir_race" | "-nowarn" | "-warn" | "-daystart" -> pure (fun _ -> true)
 |_->raise Unhandled)with Unhandled->None
