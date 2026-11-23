(* Frozen canonical/relative_to/Builtin_realpath from47376bf. VFS/output and
   exact split/drop primitives are hooked; concatenation remains native. *)
open Lwt.Infix
module A=Shell_paths_adapter
module P=Shell_paths
let canonical effects~missing path=
 let absolute=effects.A.normalize path in
 let parts=List.filter((<>)"")(effects.A.strings.P.split absolute)in
 let rec go resolved=function
 |[]->Some resolved
 |name::remaining->let candidate=if resolved="/"then"/"^name else resolved^"/"^name in
  match effects.A.resolve_root candidate with
  |real->go real remaining
  |exception error when effects.A.is_vfs_error error->if List.length remaining<missing then Some(List.fold_left(fun acc item->if acc="/"then"/"^item else acc^"/"^item)candidate remaining)else None in
 go"/"parts
let relative native~base path=
 let split text=List.filter((<>)"")(native.P.split text)in
 let rec common left right=match left,right with first::a,second::b when first=second->common a b|_->left,right in
 let a,b=common(split base)(split path)in
 match List.map(fun _->"..")a@b with []->"."|values->String.concat"/"values
let run effects name args=
 let flags,files=Shell.opt_flags(List.filter(fun a->not(Cmd.starts_with"--relative-to="a||Cmd.starts_with"--relative-base="a))args)in
 let relative_base=List.find_map(fun a->if Cmd.starts_with"--relative-to="a then Some(effects.A.core.A.strings.P.drop 14 a)else None)args in
 let has c=List.mem c flags in
 let mode=if has 'm'then`Missing_any else if has 'e'then`Exist else if has 'f'||name="realpath"then`Last else`Link in
 let quiet=has 'q'in
 Lwt_list.fold_left_s(fun rc file->
  let resolved=match mode with
  |`Link->(match effects.A.lookup file with Some{Vfs.kind=Vfs.Symlink target;_}->Some target|_->None)
  |`Exist->canonical effects.A.core~missing:0 file
  |`Last->if has 's'then Some(effects.A.core.A.normalize file)else canonical effects.A.core~missing:1 file
  |`Missing_any->canonical effects.A.core~missing:effects.A.maximum file in
  match resolved with
  |Some path->let path=match relative_base with Some base->relative effects.A.core.A.strings~base:(Option.value(canonical effects.A.core~missing:effects.A.maximum base)~default:base)path|None->path in effects.A.stdout(path^"\n")>|=fun()->rc
  |None->(if mode=`Link||quiet then Lwt.return_unit else effects.A.stderr(name^": "^file^": No such file or directory\n"))>|=fun()->1)0 files

(* Unwrapped helper with only the original normalize/resolve aliases, so a
   facade record cannot keep the normalization context alive during walking. *)
let raw_canonical~normalize~resolve_root~missing path=
 let absolute=normalize path in let parts=List.filter((<>)"")(String.split_on_char '/'absolute)in
 let rec go resolved=function
 |[]->Some resolved
 |name::remaining->let candidate=if resolved="/"then"/"^name else resolved^"/"^name in
  match resolve_root candidate with
  |real->go real remaining
  |exception Vfs.Err _->if List.length remaining<missing then Some(List.fold_left(fun acc item->if acc="/"then"/"^item else acc^"/"^item)candidate remaining)else None in
 go"/"parts
