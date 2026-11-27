module A(X:module type of Before)=struct end
module B(X:module type of After)=struct end
module AB=A(After)
module BA=B(Before)
let require label ok=if not ok then failwith label
let[@inline never] allocated f=Gc.full_major();let start=Gc.allocated_bytes()in
 for _=1 to 1000 do ignore(Sys.opaque_identity(f()))done;Gc.allocated_bytes()-.start
let allocation label old fresh=
 let a=allocated old and b=allocated fresh in Printf.printf "%s allocation %.0f/%.0f B\n%!"label a b;require label(a=b)
let file ()=After.new_file "publication"
let old_file=file()and new_file=file()
let ()=
 require "borrowed original live state"(Before.next_ino==After.next_ino&&Before.creation_native==After.creation_native&&
 Before.mk==After.mk&&Before.root==After.root&&Before.disk==After.disk&&Before.now==After.now&&After.root==Vfs_root_runtime.live.root);
 require "entries is original projected function"(Before.entries==Before.list_entries&&After.entries==After.list_entries);
 require "same type constructors and exception slot"(Printexc.exn_slot_name(After.Err 17)=Printexc.exn_slot_name(Before.Err 17));
 require "labelled and optional public API"(Before.normalize~cwd:"/a""../b"=After.normalize~cwd:"/a""../b"&&
 Before.lookup~follow:false~cwd:"/""missing"=After.lookup~follow:false~cwd:"/""missing");
 allocation "full facade initialization"(fun()->let module M=Before_build.Make()in M.resolve)(fun()->let module M=After_build.Make()in M.resolve);
 allocation "content provider" Before.content_operations After.content_operations;
 allocation "path provider" Before.path_operations After.path_operations;
 allocation "split"(fun()->Before.split"a/b")(fun()->After.split"a/b");
 allocation "size"(fun()->Before.size old_file)(fun()->After.size new_file);
 allocation "mode"(fun()->Before.s_ifmt old_file)(fun()->After.s_ifmt new_file);
 allocation "dtype"(fun()->Before.dtype old_file)(fun()->After.dtype new_file);
 allocation "normalize"(fun()->Before.normalize~cwd:"/a""../b")(fun()->After.normalize~cwd:"/a""../b");
 allocation "resolve partial"(fun()->Before.resolve~follow:false~depth:7)(fun()->After.resolve~follow:false~depth:7);
 allocation "lookup partial"(fun()->Before.lookup~follow:false)(fun()->After.lookup~follow:false);
 allocation "new file partial"(fun()->Before.new_file~mode:0o600)(fun()->After.new_file~mode:0o600);
 allocation "new file"(fun()->Before.new_file~mode:0o600"payload")(fun()->After.new_file~mode:0o600"payload");
 allocation "to memory"(fun()->Before.to_mem old_file)(fun()->After.to_mem new_file);
 allocation "read string"(fun()->Before.read_string old_file)(fun()->After.read_string new_file);
 allocation "truncate"(fun()->Before.truncate old_file 0)(fun()->After.truncate new_file 0);
 print_endline "PASS: complete VFS API/labels/types/slots, original live owners and exact initialization/call allocations."
