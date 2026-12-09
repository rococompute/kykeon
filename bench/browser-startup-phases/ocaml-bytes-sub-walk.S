adrp x9,bridge_enabled
ldr w10,[x9,:lo12:bridge_enabled]
cbz w10,9f
adrp x9,bridge_remaining
ldr w10,[x9,:lo12:bridge_remaining]
subs w10,w10,#1
str w10,[x9,:lo12:bridge_remaining]
b.ne 9f
adrp x11,bridge_seed
ldr w10,[x11,:lo12:bridge_seed]
eor w10,w10,w10,lsl #13
eor w10,w10,w10,lsr #17
eor w10,w10,w10,lsl #5
str w10,[x11,:lo12:bridge_seed]
and w10,w10,#2047
add w10,w10,#1
str w10,[x9,:lo12:bridge_remaining]
adrp x9,bridge_count
ldr w10,[x9,:lo12:bridge_count]
add w11,w10,#1
str w11,[x9,:lo12:bridge_count]
cmp w10,#32768
b.hs 9f
adrp x11,bridge_samples
add x11,x11,:lo12:bridge_samples
add x11,x11,x10,lsl #5
mrs x10,cntvct_el0
stp x10,x8,[x11]
adrp x9,caml_create_bytes
add x9,x9,:lo12:caml_create_bytes
cmp x8,x9
csel x10,x0,xzr,eq
lsr x10,x10,#1
mov x12,x30
adrp x9,camlStdlib__Bytes.sub_309+0x64
add x9,x9,:lo12:camlStdlib__Bytes.sub_309+0x64
cmp x12,x9
b.ne 8f
ldr x12,[sp,#24]
adrp x9,camlStdlib__String.sub_392+0x60
add x9,x9,:lo12:camlStdlib__String.sub_392+0x60
cmp x12,x9
b.ne 8f
ldr x12,[sp,#40]
adrp x9,camlStdlib__String.split_on_char_1030+0x94
add x9,x9,:lo12:camlStdlib__String.split_on_char_1030+0x94
cmp x12,x9
b.eq 7f
add x9,x9,#100
cmp x12,x9
b.ne 8f
7: ldr x12,[sp,#88]
8: stp x12,x10,[x11,#16]
9:
