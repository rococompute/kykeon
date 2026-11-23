(* Frozen copy_node from 79182fd, with primitive effects hooked. *)
module P=Shell_transfer
module A=Shell_transfer_adapter
let rec copy effects source=
 let copied=match effects.A.view source with
 |P.Clone_directory table->
  let target=effects.A.create_table(effects.A.table_size table)in
  effects.A.iter(fun name node->effects.A.replace target name(copy effects node))table;
  effects.A.make_directory target(effects.A.mode source)
 |P.Clone_memory(data,size)->effects.A.make_memory(effects.A.subbytes data size)size(effects.A.mode source)
 |P.Clone_disk data->effects.A.make_disk data(effects.A.mode source)
 |P.Clone_other kind->effects.A.make_other kind(effects.A.mode source)in
 effects.A.put_mtime copied(effects.A.get_mtime source);copied

open Lwt.Infix
let run effects name args=
 let fail message=effects.A.report message>|=fun()->1 in
 let rec strip acc target=function
 |("-t"|"--target-directory")::d::r->strip acc(Some d)r
 |a::r when Cmd.starts_with"--target-directory="a->strip acc(Some(Cmd.drop 19 a))r
 |a::r when Cmd.starts_with"--"a->strip acc target r
 |a::r->strip(a::acc)target r|[]->List.rev acc,target in
 let args,target=strip[]None args in
 let fl,rest=Shell.opt_flags args in
 let has flags c=List.mem c flags in
 let recursive=has fl 'r'||has fl 'R'||has fl 'a'and no_clobber=has fl 'n'in
 let srcs,dst=match target,List.rev rest with Some t,_->rest,Some t|None,d::s when s<>[]->List.rev s,Some d|_->rest,None in
 match dst with
 |None->fail(name^": missing "^(if rest=[]then"file operand"else"destination file operand after '"^List.hd rest^"'")^"\n")
 |Some dst->
  let dst_is_dir=(match effects.A.lookup dst with Some{Vfs.kind=Vfs.Dir _;_}->true|_->false)&&not(has fl 'T')in
  if List.length srcs>1 &&not dst_is_dir then fail(name^": target '"^dst^"' is not a directory\n")else
  Lwt_list.fold_left_s(fun rc src->
   let target=if dst_is_dir then effects.A.join dst(effects.A.basename(if Cmd.ends_with"/"src&&String.length src>1 then String.sub src 0(String.length src-1)else src))else dst in
   match effects.A.resolve~follow:(name="cp")src with
   |exception error when effects.A.is_vfs_error error->effects.A.report(Printf.sprintf"%s: cannot stat '%s': No such file or directory\n"name src)>|=fun()->1
   |node,src_abs->
    if no_clobber &&effects.A.lookup target<>None then Lwt.return rc else
    match effects.A.parent target with
    |exception error when effects.A.is_vfs_error error->effects.A.report(Printf.sprintf"%s: cannot create '%s': No such file or directory\n"name target)>|=fun()->1
    |tdir,tname->
     let target_abs=effects.A.absolute target in
     match node.Vfs.kind with
     |Vfs.Dir _ when name="cp"&&not recursive->effects.A.report(Printf.sprintf"cp: -r not specified; omitting directory '%s'\n"src)>|=fun()->1
     |Vfs.Dir _ when Cmd.starts_with(src_abs^"/")(target_abs^"/")->effects.A.report(Printf.sprintf"%s: cannot %s a directory, '%s', into itself, '%s'\n"name(if name="cp"then"copy"else"move")src target)>|=fun()->1
     |_->
      (match effects.A.find(effects.A.entries tdir)tname,node.Vfs.kind with
      |Some{Vfs.kind=Vfs.Dir _;_},Vfs.File _->Error"cannot overwrite directory"|_->Ok())|>function
      |Error message->effects.A.report(Printf.sprintf"%s: %s '%s' with non-directory\n"name message target)>|=fun()->1
      |Ok()->
       if name="mv"then((match effects.A.parent src with directory,nm->effects.A.remove(effects.A.entries directory)nm|exception error when effects.A.is_vfs_error error->());effects.A.add tdir tname node)
       else(let copied=effects.A.copy node in if not(has fl 'p'||has fl 'a')then effects.A.mtime copied(effects.A.now());effects.A.add tdir tname copied);
       Lwt.return rc)0 srcs

let rec raw_copy(node:Vfs.node)=
 let copied=match node.kind with
 |Vfs.Dir table->let target=Hashtbl.create(Hashtbl.length table)in Hashtbl.iter(fun name child->Hashtbl.replace target name(raw_copy child))table;Vfs.mk(Vfs.Dir target)node.mode
 |Vfs.File{data=Vfs.Mem{b;size}}->Vfs.mk(Vfs.File{data=Vfs.Mem{b=Bytes.sub b 0 size;size}})node.mode
 |Vfs.File{data=Vfs.Disk data}->Vfs.mk(Vfs.File{data=Vfs.Disk data})node.mode
 |kind->Vfs.mk kind node.mode in
 copied.mtime<-node.mtime;copied
