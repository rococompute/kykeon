module O=Ocaml_boot_screen_reference
let checked=ref 0
let observe f=try Ok(f())with e->Error(Printexc.to_string e)
let run fault label text original=
 O.current:=text;O.events:=[];O.calls:=0;O.fault:=fault;
 let result=observe(fun()->if original then O.show_screen 17 label else Boot_screen_adapter.show {
  screen=(fun()->O.Lx.Tty.screen_text 17);write=O.Lx.Guest.console_write}label)in
 result,List.rev !(O.events)
let check ?fault label text=
 let old=run fault label text true and fresh=run fault label text false in
 incr checked;if old<>fresh then failwith(Printf.sprintf"screen mismatch #%d label=%S text=%S" !checked label text)
let ()=
 List.iter(fun label->List.iter(fun text->check label text;check ~fault:0 label text;check ~fault:1 label text)
 ["";"a";"\n";"\r";"\r\n";"a\nb\n";"\000\255\n";"\n\n\n"])["";"driver";"final";"a\r\nb\000%"];
 for a=0 to 255 do for b=0 to 255 do check "byte"(String.init 2(function 0->Char.chr a|_->Char.chr b))done done;
 let random=Random.State.make[|0x534352;1729|]in
 for _=1 to 5000 do
  let text=String.init(Random.State.int random 500)(fun _->Char.chr(Random.State.int random 256))in
  let label=String.init(Random.State.int random 20)(fun _->Char.chr(Random.State.int random 256))in check label text
 done;
 List.iter(fun c->check "large"(String.make(1024*1024)c))['x';'\n';'\000'];
 Printf.printf"PASS: %d boot screen byte/label/output-order/fault cases matched\n" !checked
