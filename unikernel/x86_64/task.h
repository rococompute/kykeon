#ifndef KYKEON_X86_TASK_H
#define KYKEON_X86_TASK_H
#include <stdint.h>

/* The syscall entry assembles this frame on the supervisor stack. RCX and
 * R11 are clobbered by SYSCALL and carry IP and flags in the IRET frame. */
struct user_frame {
    uint8_t fx[512];
    uint64_t ax, bx, bp, di, si, dx, r10, r9, r8, r12, r13, r14, r15, pad;
    uint64_t ip, cs, flags, sp, ss;
};
struct address_space;
struct address_space *initial_address_space(void);
int set_initial_executable(const char *path);
int load_program(const char *path, const char *const *argv, unsigned argc,
                 const char *const *envp, unsigned envc, uintptr_t *ip, uintptr_t *sp);
struct address_space *new_address_space(void);
struct address_space *fork_address_space(void);
void switch_address_space(struct address_space *);
void release_address_space(struct address_space *);
#endif
