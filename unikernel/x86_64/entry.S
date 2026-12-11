#include "layout.h"

/* Solo5 supplies one vCPU. Save its supervisor stack before entering user mode.
 * SYSCALL does not change RSP, so switch stacks before the first push. */
.bss
.balign 8
kernel_sp: .quad 0
user_sp:   .quad 0

.text
.globl enter_user
enter_user:
    push %rbp
    push %rbx
    push %r12
    push %r13
    push %r14
    push %r15
    mov %rsp, kernel_sp(%rip)
    pushq $USER_DS
    push %rsi
    pushq $2
    pushq $USER_CS
    push %rdi
    xor %eax, %eax
    xor %ebx, %ebx
    xor %ecx, %ecx
    xor %edx, %edx
    xor %esi, %esi
    xor %edi, %edi
    xor %ebp, %ebp
    xor %r8d, %r8d
    xor %r9d, %r9d
    xor %r10d, %r10d
    xor %r11d, %r11d
    xor %r12d, %r12d
    xor %r13d, %r13d
    xor %r14d, %r14d
    xor %r15d, %r15d
    iretq

.globl linux_syscall_entry
linux_syscall_entry:
    mov %rsp, user_sp(%rip)
    mov kernel_sp(%rip), %rsp
#ifdef KYKEON_TASKS
    pushq $USER_DS
    pushq user_sp(%rip)
    push %r11
    pushq $USER_CS
    push %rcx
    pushq $0
    push %r15
    push %r14
    push %r13
    push %r12
    push %r8
    push %r9
    push %r10
    push %rdx
    push %rsi
    push %rdi
    push %rbp
    push %rbx
    push %rax
    sub $512, %rsp
    fxsave64 (%rsp)
    mov %rsp, %rdi
    call task_syscall
    /* -1 resumes user mode; another return value exits the boot process. */
    cmp $-1, %eax
    jne .Lstop
    fxrstor64 (%rsp)
    add $512, %rsp
    pop %rax
    pop %rbx
    pop %rbp
    pop %rdi
    pop %rsi
    pop %rdx
    pop %r10
    pop %r9
    pop %r8
    pop %r12
    pop %r13
    pop %r14
    pop %r15
    add $8, %rsp
    mov (%rsp), %rcx
    mov 16(%rsp), %r11
    iretq
.Lstop:
    mov kernel_sp(%rip), %rsp
#else
    cmp $60, %rax
    je .Lexit
    cmp $231, %rax
    je .Lexit
    /* Build an IRET frame with the Linux return RIP and saved user flags. */
    pushq $USER_DS
    pushq user_sp(%rip)
    push %r11
    pushq $USER_CS
    push %rcx
    push %rdi
    push %rsi
    push %rdx
    push %r8
    push %r9
    push %r10
    /* SysV C args: syscall number, first three Linux arguments and tail. */
    mov %rdx, %rcx
    mov %rsi, %rdx
    mov %rdi, %rsi
    mov %rax, %rdi
    mov %rsp, %r8 /* saved r10, r9, r8: Linux arguments four, six, five */
    sub $512, %rsp
    fxsave64 (%rsp)
    call linux_dispatch
    fxrstor64 (%rsp)
    add $512, %rsp
    pop %r10
    pop %r9
    pop %r8
    pop %rdx
    pop %rsi
    pop %rdi
    iretq
.Lexit:
    mov %edi, %eax
#endif
    pop %r15
    pop %r14
    pop %r13
    pop %r12
    pop %rbx
    pop %rbp
    ret
.section .note.GNU-stack,"",@progbits

#ifdef KYKEON_TASKS
/* The CPU has already switched to Solo5's interrupt stack. Keep all user
 * registers intact when retrying the interrupted load, store or instruction. */
.text
.globl guest_page_fault
guest_page_fault:
    push %rax
    push %rcx
    push %rdx
    push %rsi
    push %rdi
    push %r8
    push %r9
    push %r10
    push %r11
    push %rbp
    mov %rsp,%rbp
    and $-16,%rsp
    sub $512,%rsp
    fxsave64 (%rsp)
    cld
    mov %cr2,%rdi
    mov 80(%rbp),%rsi
    call handle_user_fault
    test %eax,%eax
    fxrstor64 (%rsp)
    mov %rbp,%rsp
    pop %rbp
    pop %r11
    pop %r10
    pop %r9
    pop %r8
    pop %rdi
    pop %rsi
    pop %rdx
    pop %rcx
    pop %rax
    jz 1f
    add $8,%rsp
    iretq
1:  jmp *original_page_fault(%rip)
#endif
