module P=Tar_load
module A=Tar_load_adapter
module O=Ocaml_tar_load_reference
module F=Ocaml_tar_fields_reference
let checked=ref 0
let show=function F.Fault message->"fault:"^message|O.Vfs.Err n->"vfs:"^string_of_int n|exn->Printexc.to_string exn
let fields={P.native_length=O.String.length;native_sub=O.String.sub;native_index=O.String.index_opt;
 native_index_from=O.String.index_from_opt;native_map=O.String.map;native_trim=O.String.trim;native_int=O.int_of_string}
let ops={A.native={P.native_fields=fields;native_byte=O.String.get;native_make=O.String.make;native_float=O.float_of_int};
 size=O.device_size;read=O.Blk.read_string;normalize=(fun path->O.Vfs.normalize ~cwd:"/"path);
 protect=(fun body->try body()with O.Vfs.Err _->());mkdir=O.Vfs.mkdir_p;mode=O.Vfs.set_mode;
 make=(fun kind mode->O.Vfs.mk(match kind with P.Kind_symlink path->O.Vfs.Symlink path|Kind_file(off,size)->O.Vfs.File{data=Disk{off;size}})mode);
 mtime=O.Vfs.set_time;lookup=(fun path->O.Vfs.lookup ~cwd:"/"path);install=O.Vfs.install}
let state promise=match Lwt.state promise with Lwt.Return value->`Value value|Lwt.Fail exn->`Fail(show exn)|Lwt.Sleep->`Sleep
let run ?fault ?(vfs_fault=false) ?(modes=[]) ?resize ?limit original bytes=
 let old_hook= !Lwt.async_exception_hook in let async_errors=ref []in Lwt.async_exception_hook:=(fun exn->async_errors:=show exn::!async_errors);
 F.events:=[];F.serial:=0;F.fault:=fault;O.fault_is_vfs:=vfs_fault;O.Blk.modes:=modes;O.Blk.calls:=0;O.Blk.wakes:=[];O.Blk.resize:=resize;
 Hashtbl.reset O.Vfs.tree;Hashtbl.reset O.Vfs.nodes;O.Vfs.next:=1;
 let device:O.Blk.t={size=Option.value ~default:(String.length bytes)limit;bytes}in
 let invoked=try `Promise(if original then O.load device else A.load_with ops device)with exn->`Throw(show exn)in
 let snap()=let node n=let tag,text,args=O.Vfs.describe n.O.Vfs.kind in n.id,tag,text,args,n.mode,Int64.bits_of_float n.mtime in
 let nodes=List.sort compare(Hashtbl.fold(fun _ n acc->node n::acc)O.Vfs.nodes[])in
 let tree=List.sort compare(Hashtbl.fold(fun path n acc->(path,n.O.Vfs.id)::acc)O.Vfs.tree[])in
 (match invoked with `Throw error->`Throw error|`Promise promise->`Promise(state promise)),List.rev !(F.events),nodes,tree,device.size in
 let before=snap()in let rec wake()=match !(O.Blk.wakes)with []->()|next::rest->O.Blk.wakes:=rest;next();wake()in wake();let after=snap()in
 (match invoked with `Promise promise when Lwt.is_sleeping promise->Lwt.cancel promise|_->());
 let cancelled=snap()in Lwt.async_exception_hook:=old_hook;before,after,cancelled,List.rev !async_errors
let compare ?fault ?vfs_fault ?modes ?resize ?limit bytes=
 let expected=run ?fault ?vfs_fault ?modes ?resize ?limit true bytes in
 let actual=run ?fault ?vfs_fault ?modes ?resize ?limit false bytes in incr checked;
 if expected<>actual then begin Printf.eprintf"TAR load mismatch #%d fault=%s\n" !checked(match fault with None->"none"|Some n->string_of_int n);
 let dump(a,b,c,errors)=let one(status,events,_,_,_)=Printf.eprintf"status %s\n"(match status with `Throw e->"throw:"^e|`Promise(`Fail e)->"fail:"^e|`Promise `Sleep->"sleep"|`Promise(`Value n)->"value:"^string_of_int n);
 List.iter(fun(name,args,text)->Printf.eprintf"%s %s %S\n"name(String.concat","(List.map string_of_int args))text)events in one a;one b;one c;List.iter(Printf.eprintf"async %s\n")errors in dump expected;dump actual;failwith"TAR load differs"end
let inspect ?modes ?resize ?limit bytes=
 compare ?modes ?resize ?limit bytes;let _,_,(_,events,_,_,_),_=run ?modes ?resize ?limit true bytes in
 for fault=0 to List.length events do compare ~fault ?modes ?resize ?limit bytes;compare ~fault ~vfs_fault:true ?modes ?resize ?limit bytes done
let header ?(name="file") ?(mode="0006755") ?(size="00000000000") ?(mtime="00000012345") ?(typ='0') ?(link="") ?(prefix="") ?(ustar=true) ()=
 let b=Bytes.make 512 '\000'in let field off len text=Bytes.blit_string text 0 b off(min len(String.length text))in
 field 0 100 name;field 100 8 mode;field 124 12 size;field 136 12 mtime;Bytes.set b 156 typ;field 157 100 link;
 if ustar then field 257 5 "ustar";field 345 155 prefix;Bytes.to_string b
let entry ?name ?mode ?mtime ?typ ?link ?prefix ?ustar data=
 header ?name ?mode ?mtime ?typ ?link ?prefix ?ustar ~size:(Printf.sprintf"%011o"(String.length data))()^data^String.make((512-String.length data mod 512)mod 512)'\000'
let record key value=let body=key^"="^value^"\n"in let rec length n=let next=String.length(string_of_int n)+1+String.length body in if n=next then string_of_int n^" "^body else length next in length 0
let zero=String.make 512 '\000'
let[@inline never] lifetime_prepare original bytes=
 F.events:=[];F.serial:=0;F.fault:=None;O.fault_is_vfs:=false;
 O.Blk.modes:=[O.Blk.Value;O.Blk.Pending];O.Blk.calls:=0;O.Blk.wakes:=[];O.Blk.resize:=None;
 let header=Weak.create 1 and device_handle=Weak.create 1 in
 O.Blk.on_value:=(fun off text->if off=0 then Weak.set header 0(Some text));
 let device:O.Blk.t={size=String.length bytes;bytes}in Weak.set device_handle 0(Some device);
 let promise=if original then O.load device else A.load_with ops device in
 O.Blk.on_value:=(fun _ _->());header,device_handle,promise
let lifetime_check()=
 List.iter(fun typ->
 let bytes=entry ~typ "payload"^zero in
 let old_h,old_d,old_p=lifetime_prepare true bytes in
 let new_h,new_d,new_p=lifetime_prepare false bytes in
 Gc.full_major();Gc.full_major();
 if Weak.check old_h 0||Weak.check new_h 0 then failwith "TAR retains consumed header across a read";
 if not(Weak.check old_d 0&&Weak.check new_d 0)then failwith "TAR drops live device before read completes";
 Lwt.cancel old_p;Lwt.cancel new_p;Gc.full_major();Gc.full_major();
 if Weak.check old_d 0||Weak.check new_d 0 then failwith "TAR retains device after cancellation";
 ignore(Sys.opaque_identity old_p);ignore(Sys.opaque_identity new_p)
 )['x';'L';'K';'g';'0'];
 Printf.printf "PASS: 5 TAR pending/cancelled header/device Weak lifetime comparisons match original OCaml.\n"
let ()=
 lifetime_check();
 List.iter inspect ["";"short";zero;zero^zero;header()^zero;entry"content"^zero;
 entry ~typ:'5' ~name:"dir"""^entry ~typ:'2' ~link:"dir/file" ~name:"sym"""^entry ~typ:'1' ~link:"sym" ~name:"hard"""^zero;
 entry ~typ:'1' ~link:"missing"""^entry ~typ:'7' ~prefix:"root""data"^entry ~typ:'?'"x"^zero;
 entry ~typ:'x'(record"path""../foo"^record"linkpath""target"^record"size""0")^entry ~typ:'g'"ignored"^entry ~name:"old"""^zero;
 entry ~typ:'x'(record"path""old"^record"size""0")^entry ~typ:'L'"new\000garbage"^entry""^zero;
 entry ~typ:'x'(record"linkpath""first")^entry ~typ:'K'"second\000"^entry ~typ:'2'""^zero;
 entry ~typ:'x'(record"path""first"^record"path""second")^entry""^entry""^zero;
 entry ~typ:'x'"-1 x=y\n"^zero;header ~mode:"bad"()^zero;header ~size:"bad"()^zero;
 header ~mtime:"bad"()^zero;header ~size:"-0000001024"()^zero];
 let basic=entry ~typ:'x'(record"path""new")^entry"payload"^zero in
 let modes=[O.Blk.Value;O.Blk.Throw;O.Blk.Reject;O.Blk.Later;O.Blk.Later_reject;O.Blk.Pending]in
 List.iter(fun mode->for index=0 to 4 do inspect ~modes:(List.init 5(fun i->if i=index then mode else O.Blk.Value))basic done)modes;
 List.iter(fun mode->inspect ~modes:[O.Blk.Later;mode]basic)modes;
 List.iter(fun limit->inspect ~limit basic)[min_int;-1;0;511;512;513;1024;max_int];
 List.iter(fun size->inspect ~resize:(0,size)basic)[0;512;1024;max_int];
 List.iter(fun value->inspect(entry ~typ:'x'(record"size"value)^entry""^zero))["-1024";"-512";"-1";"0";"512";string_of_int max_int;string_of_int min_int;"bad"];
 let rng=Random.State.make[|0x544152;0x4c4f4144|]in
 for _=1 to 1000 do let records=List.init(Random.State.int rng 8)(fun i->
 let typ=List.nth['0';'5';'2';'1';'7';'?';'g';'L';'K';'x'](Random.State.int rng 10)in
 let data=if typ='x'then record"path"("pax"^string_of_int i)else String.make(Random.State.int rng 20)'a'in
 entry ~typ ~name:("n"^string_of_int i)~link:"n0"~prefix:(if Random.State.bool rng then"root"else"")~ustar:(Random.State.bool rng)data)in
 compare ~modes:(List.init 4(fun _->List.nth modes(Random.State.int rng 6)))(String.concat""records^zero)
 done;
 compare(String.concat""(List.init 2000(fun i->entry ~name:(string_of_int i)""))^zero);
 Printf.printf"PASS: %d TAR load result/state/effect/order/sync-bind-map/cancellation/Vfs.Err-only fault comparisons match original OCaml.\n" !checked
