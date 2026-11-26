(* Test-only ABI double: verifies the facade and policy composition without
   running the VM's C memory implementation. The real ABI is checked separately. *)
let memory=Bytes.make 65536 '\000'
let console=Buffer.create 32
module Guest_abi_native=struct
 let set_bounds _ _=()
 let ctx_new()=1
 let ctx_copy ctx=ctx
 let ctx_free _=()
 let get _ register=register
 let set _ _ _=()
 let enter _=()
 let enter_space _ _=()
 let space_new_ro _ _ _ _ _=1
 let space_free _=()
 let space_map _ _ _=true
 let space_unmap _ _=()
 let raw_peek address size=Bytes.sub_string memory address size
 let raw_poke_sub address bytes off count=Bytes.blit bytes off memory address count
 let raw_memset address value size=Bytes.fill memory address size(Char.chr(value land 255))
 let raw_memmove destination source size=Bytes.blit memory source memory destination size
 let raw_strlen address max=let rec loop n=if n=max||Bytes.get memory(address+n)='\000'then n else loop(n+1)in loop 0
 let raw_get_u64 address=Int64.to_int(Bytes.get_int64_le memory address)
 let raw_set_u64 address value=Bytes.set_int64_le memory address(Int64.of_int value)
 let raw_get_u32 address=Int32.to_int(Bytes.get_int32_le memory address)
 let raw_set_u32 address value=Bytes.set_int32_le memory address(Int32.of_int value)
 let raw_poke_ba address array off count=for i=0 to count-1 do Bytes.set memory(address+i)(Bigarray.Array1.get array(off+i))done
 let raw_peek_ba address array off count=for i=0 to count-1 do Bigarray.Array1.set array(off+i)(Bytes.get memory(address+i))done
 let sync_icache()=()
 let image_bounds()=0,65536
 let user_memory()=Some(0,65536)
 let console_write_sub bytes off count=Buffer.add_subbytes console bytes off count
end
