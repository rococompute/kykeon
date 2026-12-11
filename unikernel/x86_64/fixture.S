/* Standalone Linux ELF. Check privilege, stack access, errno and write/exit. */
.section .text
.globl _start
_start:
    mov %cs, %ax
    and $3, %eax
    cmp $3, %eax
    jne failed
    pushq $17
    popq %r10
    cmp $17, %r10
    jne failed
    mov $1, %eax
    mov $1, %edi
    xor %esi, %esi
    mov $8, %edx
    syscall
    cmp $-14, %rax
    jne failed
    mov $1, %eax
    lea message(%rip), %rsi
    mov $length, %edx
    syscall
    cmp $length, %rax
    jne failed
    xor %edi, %edi
    jmp finish
failed:
    mov $1, %edi
finish:
    mov $60, %eax
    syscall
    ud2
message:
    .ascii "Kykeon x86_64: Linux write from user mode\n"
.set length, .-message
.section .note.GNU-stack,"",@progbits
