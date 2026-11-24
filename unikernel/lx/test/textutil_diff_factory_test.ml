module P=Textutil_diff_command
module N=Textutil_diff_command_adapter
module O=Ocaml_textutil_diff_command_adapter_reference
module D=Textutil_diff_adapter
let checks=ref 0
let ensure label value=incr checks;if not value then failwith label
let reset()=Vfs.now:=(fun()->17.);Hashtbl.reset(Vfs.entries Vfs.root);Vfs.next_ino:=1000;
 ignore(Vfs.mkdir_p"/a");ignore(Vfs.mkdir_p"/b");
 Vfs.install"/a/file"(Vfs.new_file"a");Vfs.install"/b/file"(Vfs.new_file"b");
 Vfs.install"/a/dir"(Vfs.mk(Vfs.Dir(Hashtbl.create 4))0o755);
 Vfs.install"/a/null"(Vfs.mk(Vfs.Chr"null")0o755);
 Vfs.install"/a/echo"(Vfs.mk(Vfs.Builtin"echo")0o755)
let view (v:Vfs.node P.node_view)=v.node_handle.Vfs.ino,(match v.kind with P.Node_directory->`Dir|P.Node_character->`Chr|P.Node_regular->`File|P.Node_builtin name->`Builtin name)
let ()=
 reset();let trace=ref[]and pending,_=Lwt.task()in
 let ctx:Cmd.ctx={cwd="/a";env=[];piped=false;stdin=(fun()->pending);
 out=(fun text->trace:=("out",text)::!trace;Lwt.return_unit);
 err=(fun text->trace:=("err",text)::!trace;Lwt.return_unit);
 run=(fun _ ~stdin:_ ~out:_->assert false)}in
 let old=O.operations ctx string_of_float in
 let current:(float,Vfs.node,D.dfile)N.operations=N.operations ctx string_of_float in
 ensure"stdin exact borrowed callback"(current.stdin==ctx.stdin&&old.stdin==ctx.stdin);
 ensure"out exact borrowed callback"(current.out==ctx.out&&old.out==ctx.out);
 ensure"error exact borrowed callback"(current.error==ctx.err&&old.error==ctx.err);
 ensure"read exact native function"(current.read==Vfs.read_string&&old.read==Vfs.read_string);
 ensure"basename exact native function"(current.basename==Filename.basename&&old.basename==Filename.basename);
 ensure"builtin exact native function"(current.builtin==Cmd.builtin_image&&old.builtin==Cmd.builtin_image);
 ensure"stdin exact returned promise"(current.stdin()==pending&&old.stdin()==pending);
 List.iter(fun path->
  ensure"lookup/view parity"(Option.map view(old.lookup path)=Option.map view(current.lookup path));
  ensure"resolve/view parity"(Option.map view(old.resolve path)=Option.map view(current.resolve path))
 )["file";"dir";"null";"echo";"missing"];
 Obj.set_field(Obj.repr ctx)0(Obj.repr"/b");
 ensure"lookup reads changed cwd"(Option.map view(old.lookup"file")=Option.map view(current.lookup"file"));
 ensure"resolve reads changed cwd"(Option.map view(old.resolve"file")=Option.map view(current.resolve"file"));
 let first=Vfs.resolve ~cwd:"/a""file"|>fst in
 let time=Sys.opaque_identity 71.25 in first.Vfs.mtime<-time;
 ensure"mtime borrowed float alias"((old.mtime first==time)=(current.mtime first==time));
 Vfs.now:=(fun()->time);ensure"late clock reads and float alias"(old.clock()==time&&current.clock()==time);
 let replacement=Sys.opaque_identity(-19.5)in Vfs.now:=(fun()->replacement);
 ensure"clock follows replaced function"(old.clock()==replacement&&current.clock()==replacement);
 let label=Bytes.to_string(Bytes.make 1009 'l')and line=Bytes.to_string(Bytes.make 1013 't')in
 let a=old.make_file label[line]true time and b=current.make_file label[line]true time in
 ensure"file borrowed label/line/time"(a.label==label&&b.label==label&&a.lines.(0)==line&&b.lines.(0)==line&&a.missing_nl&&b.missing_nl&&(a.time==time)=(b.time==time));
 let key=Bytes.to_string(Bytes.make 1019 'k')in let dir=Vfs.resolve ~cwd:"/a""dir"|>fst in
 Hashtbl.add(Vfs.entries dir)key first;
 let a=old.entries dir and b=current.entries dir in
 ensure"entry string alias"(List.hd a==key&&List.hd b==key);
 let names=[key;label;key;line]in
 let a=old.sort_unique names and b=current.sort_unique names in
 ensure"sort order and borrowed names"(a=b&&List.for_all(fun text->List.exists((==)text)names)b);
 ensure"existing primitives emit no extra output"(!trace=[]);
 Printf.printf"PASS: %d frozen diff factory checks: exact callback/function/promise identities, live cwd/clock, native views, borrowed file fields and sorted names.\n%!" !checks
