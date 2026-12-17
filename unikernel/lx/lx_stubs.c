/*
 * lx: run a Linux/aarch64 ELF inside a MirageOS (solo5 hvt) unikernel.
 *
 * The unikernel runs at EL1 with a flat identity map (solo5 hvt aarch64). The
 * guest program runs at EL0t, with SP_EL0 as its stack pointer.  Any
 * synchronous exception it takes (an `svc #0` system call, a data abort, an
 * undefined instruction) is therefore delivered to the "lower EL using
 * AArch64" vector, which only the guest can hit.  We install a vector table
 * whose lower-EL entry saves the guest context and *returns from lx_enter()*
 * to OCaml, like a coroutine switch.  OCaml then serves the system call (with
 * Lwt, so it may take as long as it likes) and calls lx_enter() again.
 *
 * The personality is mapped privileged-only: the guest's page tables grant EL0
 * access only to guest memory. All other vectors branch to solo5's own table
 * (whose address we read from VBAR_EL1 before replacing it), so the unikernel's
 * own faults are reported as before; x16 is clobbered on that path, which only
 * leads to solo5's panic.
 */
#include <stdint.h>
#include <string.h>
#include <stdlib.h>
#include <hvt_abi.h>
#include <solo5.h>

#include <caml/mlvalues.h>
#include <caml/memory.h>
#include <caml/alloc.h>
#include <caml/fail.h>

/* Must match the offsets used by the assembly below. */
struct lx_ctx {
    uint64_t x[31];   /*   0: x0..x30 */
    uint64_t sp;      /* 248: SP_EL0 */
    uint64_t pc;      /* 256: ELR_EL1 */
    uint64_t pstate;  /* 264: SPSR_EL1 */
    uint64_t tpidr;   /* 272: TPIDR_EL0 */
    uint64_t fpcr;    /* 280 */
    uint64_t fpsr;    /* 288 */
    uint64_t esr;     /* 296 */
    uint64_t far;     /* 304 */
    uint64_t pad;     /* 312 */
    __uint128_t q[32];/* 320: v0..v31 */
};                    /* 832 */

_Static_assert(__builtin_offsetof(struct lx_ctx, sp) == 248, "sp");
_Static_assert(__builtin_offsetof(struct lx_ctx, q) == 320, "q");
_Static_assert(sizeof(struct lx_ctx) == 832, "size");

/* Shared with the assembly. */
struct lx_ctx *lx_cur;
uint64_t lx_host_sp;
uint64_t lx_saved_vbar; /* solo5's table (its symbol is local) */
static int lx_installed;

extern char lx_vectors[];
extern uint64_t lx_enter_asm(struct lx_ctx *ctx);

/*
 * Vector table.  Each entry is 0x80 bytes; the table is 2 KiB aligned.
 * Only synchronous exceptions from AArch64 EL0 enter the guest dispatcher.
 * Forward all other vectors to Solo5, which owns exceptions taken at EL1.
 */
__asm__(
"   .text\n"
"   .balign 2048\n"
"   .globl lx_vectors\n"
"lx_vectors:\n"
"   .balign 0x80\n  stp x16, x17, [sp, #-16]!\n  adrp x16, lx_saved_vbar\n  ldr x16, [x16, :lo12:lx_saved_vbar]\n  add x16, x16, #0x0\n  ldr x17, [sp, #8]\n  add sp, sp, #16\n  br x16\n"
"   .balign 0x80\n  stp x16, x17, [sp, #-16]!\n  adrp x16, lx_saved_vbar\n  ldr x16, [x16, :lo12:lx_saved_vbar]\n  add x16, x16, #0x80\n  ldr x17, [sp, #8]\n  add sp, sp, #16\n  br x16\n"
"   .balign 0x80\n  stp x16, x17, [sp, #-16]!\n  adrp x16, lx_saved_vbar\n  ldr x16, [x16, :lo12:lx_saved_vbar]\n  add x16, x16, #0x100\n  ldr x17, [sp, #8]\n  add sp, sp, #16\n  br x16\n"
"   .balign 0x80\n  stp x16, x17, [sp, #-16]!\n  adrp x16, lx_saved_vbar\n  ldr x16, [x16, :lo12:lx_saved_vbar]\n  add x16, x16, #0x180\n  ldr x17, [sp, #8]\n  add sp, sp, #16\n  br x16\n"
"   .balign 0x80\n  stp x16, x17, [sp, #-16]!\n  adrp x16, lx_saved_vbar\n  ldr x16, [x16, :lo12:lx_saved_vbar]\n  add x16, x16, #0x200\n  ldr x17, [sp, #8]\n  add sp, sp, #16\n  br x16\n"
"   .balign 0x80\n  stp x16, x17, [sp, #-16]!\n  adrp x16, lx_saved_vbar\n  ldr x16, [x16, :lo12:lx_saved_vbar]\n  add x16, x16, #0x280\n  ldr x17, [sp, #8]\n  add sp, sp, #16\n  br x16\n"
"   .balign 0x80\n  stp x16, x17, [sp, #-16]!\n  adrp x16, lx_saved_vbar\n  ldr x16, [x16, :lo12:lx_saved_vbar]\n  add x16, x16, #0x300\n  ldr x17, [sp, #8]\n  add sp, sp, #16\n  br x16\n"
"   .balign 0x80\n  stp x16, x17, [sp, #-16]!\n  adrp x16, lx_saved_vbar\n  ldr x16, [x16, :lo12:lx_saved_vbar]\n  add x16, x16, #0x380\n  ldr x17, [sp, #8]\n  add sp, sp, #16\n  br x16\n"
"   .balign 0x80\n  b lx_guest_trap\n"
"   .balign 0x80\n  stp x16, x17, [sp, #-16]!\n  adrp x16, lx_saved_vbar\n  ldr x16, [x16, :lo12:lx_saved_vbar]\n  add x16, x16, #0x480\n  ldr x17, [sp, #8]\n  add sp, sp, #16\n  br x16\n"
"   .balign 0x80\n  stp x16, x17, [sp, #-16]!\n  adrp x16, lx_saved_vbar\n  ldr x16, [x16, :lo12:lx_saved_vbar]\n  add x16, x16, #0x500\n  ldr x17, [sp, #8]\n  add sp, sp, #16\n  br x16\n"
"   .balign 0x80\n  stp x16, x17, [sp, #-16]!\n  adrp x16, lx_saved_vbar\n  ldr x16, [x16, :lo12:lx_saved_vbar]\n  add x16, x16, #0x580\n  ldr x17, [sp, #8]\n  add sp, sp, #16\n  br x16\n"
"   .balign 0x80\n  stp x16, x17, [sp, #-16]!\n  adrp x16, lx_saved_vbar\n  ldr x16, [x16, :lo12:lx_saved_vbar]\n  add x16, x16, #0x600\n  ldr x17, [sp, #8]\n  add sp, sp, #16\n  br x16\n"
"   .balign 0x80\n  stp x16, x17, [sp, #-16]!\n  adrp x16, lx_saved_vbar\n  ldr x16, [x16, :lo12:lx_saved_vbar]\n  add x16, x16, #0x680\n  ldr x17, [sp, #8]\n  add sp, sp, #16\n  br x16\n"
"   .balign 0x80\n  stp x16, x17, [sp, #-16]!\n  adrp x16, lx_saved_vbar\n  ldr x16, [x16, :lo12:lx_saved_vbar]\n  add x16, x16, #0x700\n  ldr x17, [sp, #8]\n  add sp, sp, #16\n  br x16\n"
"   .balign 0x80\n  stp x16, x17, [sp, #-16]!\n  adrp x16, lx_saved_vbar\n  ldr x16, [x16, :lo12:lx_saved_vbar]\n  add x16, x16, #0x780\n  ldr x17, [sp, #8]\n  add sp, sp, #16\n  br x16\n"
"   .balign 0x80\n"

/*
 * lx_enter_asm(ctx): save the host's callee-saved state on its stack,
 * load the guest context and eret into it.
 * Host frame (208 bytes): x19..x30, d8..d15, tpidr_el0, fpcr, fpsr.
 */
"   .globl lx_enter_asm\n"
"   .type lx_enter_asm, %function\n"
"lx_enter_asm:\n"
"   sub sp, sp, #208\n"
"   stp x19, x20, [sp, #0]\n"
"   stp x21, x22, [sp, #16]\n"
"   stp x23, x24, [sp, #32]\n"
"   stp x25, x26, [sp, #48]\n"
"   stp x27, x28, [sp, #64]\n"
"   stp x29, x30, [sp, #80]\n"
"   stp d8, d9,   [sp, #96]\n"
"   stp d10, d11, [sp, #112]\n"
"   stp d12, d13, [sp, #128]\n"
"   stp d14, d15, [sp, #144]\n"
"   mrs x9, tpidr_el0\n"
"   str x9, [sp, #160]\n"
"   mrs x9, fpcr\n"
"   str x9, [sp, #168]\n"
"   mrs x9, fpsr\n"
"   str x9, [sp, #176]\n"
"   adrp x9, lx_host_sp\n"
"   mov x10, sp\n"
"   str x10, [x9, :lo12:lx_host_sp]\n"
"   adrp x9, lx_cur\n"
"   str x0, [x9, :lo12:lx_cur]\n"
"   ldr x9, [x0, #248]\n  msr sp_el0, x9\n"
"   ldr x9, [x0, #256]\n  msr elr_el1, x9\n"
"   ldr x9, [x0, #264]\n  msr spsr_el1, x9\n"
"   ldr x9, [x0, #272]\n  msr tpidr_el0, x9\n"
"   ldr x9, [x0, #280]\n  msr fpcr, x9\n"
"   ldr x9, [x0, #288]\n  msr fpsr, x9\n"
"   add x9, x0, #320\n"
"   ldp q0, q1,   [x9, #0]\n"
"   ldp q2, q3,   [x9, #32]\n"
"   ldp q4, q5,   [x9, #64]\n"
"   ldp q6, q7,   [x9, #96]\n"
"   ldp q8, q9,   [x9, #128]\n"
"   ldp q10, q11, [x9, #160]\n"
"   ldp q12, q13, [x9, #192]\n"
"   ldp q14, q15, [x9, #224]\n"
"   ldp q16, q17, [x9, #256]\n"
"   ldp q18, q19, [x9, #288]\n"
"   ldp q20, q21, [x9, #320]\n"
"   ldp q22, q23, [x9, #352]\n"
"   ldp q24, q25, [x9, #384]\n"
"   ldp q26, q27, [x9, #416]\n"
"   ldp q28, q29, [x9, #448]\n"
"   ldp q30, q31, [x9, #480]\n"
"   ldp x2, x3,   [x0, #16]\n"
"   ldp x4, x5,   [x0, #32]\n"
"   ldp x6, x7,   [x0, #48]\n"
"   ldp x8, x9,   [x0, #64]\n"
"   ldp x10, x11, [x0, #80]\n"
"   ldp x12, x13, [x0, #96]\n"
"   ldp x14, x15, [x0, #112]\n"
"   ldp x16, x17, [x0, #128]\n"
"   ldp x18, x19, [x0, #144]\n"
"   ldp x20, x21, [x0, #160]\n"
"   ldp x22, x23, [x0, #176]\n"
"   ldp x24, x25, [x0, #192]\n"
"   ldp x26, x27, [x0, #208]\n"
"   ldp x28, x29, [x0, #224]\n"
"   ldr x30,      [x0, #240]\n"
"   ldp x0, x1,   [x0, #0]\n"
"   eret\n"
"   .size lx_enter_asm, .-lx_enter_asm\n"

/*
 * A synchronous exception taken at EL0 while the guest runs.
 * We are on SP_EL1, which still holds the host's stack pointer from
 * lx_enter_asm (the guest only ever used SP_EL0).
 */
"lx_guest_trap:\n"
"   stp x0, x1, [sp, #-16]!\n"
"   adrp x0, lx_cur\n"
"   ldr x0, [x0, :lo12:lx_cur]\n"
"   stp x2, x3,   [x0, #16]\n"
"   stp x4, x5,   [x0, #32]\n"
"   stp x6, x7,   [x0, #48]\n"
"   stp x8, x9,   [x0, #64]\n"
"   stp x10, x11, [x0, #80]\n"
"   stp x12, x13, [x0, #96]\n"
"   stp x14, x15, [x0, #112]\n"
"   stp x16, x17, [x0, #128]\n"
"   stp x18, x19, [x0, #144]\n"
"   stp x20, x21, [x0, #160]\n"
"   stp x22, x23, [x0, #176]\n"
"   stp x24, x25, [x0, #192]\n"
"   stp x26, x27, [x0, #208]\n"
"   stp x28, x29, [x0, #224]\n"
"   str x30,      [x0, #240]\n"
"   ldp x2, x3, [sp], #16\n"
"   stp x2, x3,   [x0, #0]\n"
"   mrs x9, sp_el0\n     str x9, [x0, #248]\n"
"   mrs x9, elr_el1\n    str x9, [x0, #256]\n"
"   mrs x9, spsr_el1\n   str x9, [x0, #264]\n"
"   mrs x9, tpidr_el0\n  str x9, [x0, #272]\n"
"   mrs x9, fpcr\n       str x9, [x0, #280]\n"
"   mrs x9, fpsr\n       str x9, [x0, #288]\n"
"   mrs x9, esr_el1\n    str x9, [x0, #296]\n"
"   mrs x9, far_el1\n    str x9, [x0, #304]\n"
"   add x9, x0, #320\n"
"   stp q0, q1,   [x9, #0]\n"
"   stp q2, q3,   [x9, #32]\n"
"   stp q4, q5,   [x9, #64]\n"
"   stp q6, q7,   [x9, #96]\n"
"   stp q8, q9,   [x9, #128]\n"
"   stp q10, q11, [x9, #160]\n"
"   stp q12, q13, [x9, #192]\n"
"   stp q14, q15, [x9, #224]\n"
"   stp q16, q17, [x9, #256]\n"
"   stp q18, q19, [x9, #288]\n"
"   stp q20, q21, [x9, #320]\n"
"   stp q22, q23, [x9, #352]\n"
"   stp q24, q25, [x9, #384]\n"
"   stp q26, q27, [x9, #416]\n"
"   stp q28, q29, [x9, #448]\n"
"   stp q30, q31, [x9, #480]\n"
"   adrp x9, lx_host_sp\n"
"   ldr x9, [x9, :lo12:lx_host_sp]\n"
"   mov sp, x9\n"
"   ldr x9, [sp, #160]\n  msr tpidr_el0, x9\n"
"   ldr x9, [sp, #168]\n  msr fpcr, x9\n"
"   ldr x9, [sp, #176]\n  msr fpsr, x9\n"
"   ldp x19, x20, [sp, #0]\n"
"   ldp x21, x22, [sp, #16]\n"
"   ldp x23, x24, [sp, #32]\n"
"   ldp x25, x26, [sp, #48]\n"
"   ldp x27, x28, [sp, #64]\n"
"   ldp x29, x30, [sp, #80]\n"
"   ldp d8, d9,   [sp, #96]\n"
"   ldp d10, d11, [sp, #112]\n"
"   ldp d12, d13, [sp, #128]\n"
"   ldp d14, d15, [sp, #144]\n"
"   add sp, sp, #208\n"
"   mov x0, #1\n"
"   ret\n"
);

static void lx_install(void)
{
    if (lx_installed)
        return;
    __asm__ __volatile__("mrs %0, vbar_el1" : "=r"(lx_saved_vbar));
    __asm__ __volatile__("msr vbar_el1, %0\n isb" ::"r"((uint64_t)lx_vectors)
                         : "memory");
    /* AArch64 userspace reads the cache line sizes and synchronizes its own
     * instructions by virtual address; EL0 translations still govern access. */
    uint64_t sctlr;
    __asm__ __volatile__("mrs %0, sctlr_el1" : "=r"(sctlr));
    sctlr |= (UINT64_C(1) << 15) | (UINT64_C(1) << 26); /* UCT, UCI */
    __asm__ __volatile__("msr sctlr_el1, %0\n isb" :: "r"(sctlr) : "memory");
    /* EL0 may read the virtual and physical counters and the counter
     * frequency without programming a timer. */
    uint64_t counters;
    __asm__ __volatile__("mrs %0, cntkctl_el1" : "=r"(counters));
    counters |= (UINT64_C(1) << 0) | (UINT64_C(1) << 1); /* EL0PCTEN, EL0VCTEN */
    __asm__ __volatile__("msr cntkctl_el1, %0\n isb" :: "r"(counters) : "memory");
    lx_installed = 1;
}

/* ---- OCaml interface ------------------------------------------------- */

static struct lx_ctx *ctx_alloc(void)
{
    void *p = NULL;
    if (posix_memalign(&p, 64, sizeof(struct lx_ctx)) != 0 || !p)
        caml_failwith("lx: out of memory for a thread context");
    return p;
}

#define CTX(v) ((struct lx_ctx *)(uintptr_t)Long_val(v))

value lx_ctx_new(value unit)
{
    (void)unit;
    struct lx_ctx *c = ctx_alloc();
    memset(c, 0, sizeof *c);
    /* EL0t (M=0b0000), DAIF masked, including on the first entry. */
    c->pstate = 0x3c0;
    return Val_long((uintptr_t)c);
}

value lx_ctx_copy(value src)
{
    struct lx_ctx *c = ctx_alloc();
    memcpy(c, CTX(src), sizeof *c);
    return Val_long((uintptr_t)c);
}

value lx_ctx_free(value c)
{
    free(CTX(c));
    return Val_unit;
}

/* Registers: 0..30 = x0..x30, 31 sp, 32 pc, 33 pstate, 34 tpidr,
 * 35 fpcr, 36 fpsr, 37 esr, 38 far. */
value lx_ctx_get(value c, value i)
{
    uint64_t *r = (uint64_t *)CTX(c);
    return Val_long((int64_t)r[Long_val(i)]);
}

value lx_ctx_set(value c, value i, value v)
{
    uint64_t *r = (uint64_t *)CTX(c);
    r[Long_val(i)] = (uint64_t)(int64_t)Long_val(v);
    return Val_unit;
}

value lx_enter_space(value c, value vttbr);

value lx_enter(value c)
{
    return lx_enter_space(c, Val_long(0));
}

/* ---- per-process address spaces ---------------------------------------
 *
 * Every process normally runs on solo5's identity map.  A second instance
 * of a fixed-address (ET_EXEC) program needs its own copy of the image's
 * writable segments at the same virtual addresses, so it gets a private
 * page table: identical to solo5's (4 KiB granule, 2 MiB blocks, MMIO at
 * 4 GiB) except that [lo, hi) maps to private frames at [priv, ...).  The
 * table is active only while that process's guest code runs; the
 * personality itself always runs on solo5's table and translates the
 * process's pointers explicitly (Guest.tr). */

#define PG_EL0 (1UL << 6)
#define PG_AF (1UL << 10)
#define PG_NG (1UL << 11)
#define PG_SH (3UL << 8)
#define PG_RO (1UL << 7)
#define PG_PXN (1UL << 53)
#define PG_UXN (1UL << 54)
#define PG_NORMAL (4UL << 2)
#define PG_DEVICE (1UL << 2)
#define PG_TABLE 3UL
#define PG_PAGE 3UL
#define PG_BLOCK 1UL
#define PG_ADDR_MASK 0x0000fffffffff000UL

static uintptr_t lx_lo = 0x200000, lx_hi = 0;

static uint64_t *pgt_page(void)
{
    void *p = NULL;
    if (posix_memalign(&p, 4096, 4096) != 0)
        return NULL;
    memset(p, 0, 4096);
    return p;
}

static uint64_t lx_default_ttbr;
/* Bit 48 names a nonzero ASID with both 8- and 16-bit ASID support.
 * Only a single guest uses it at a time. ASID zero stays with Solo5. */
#define GUEST_ASID (1ULL << 48)
static int use_guest_asid;
static uint64_t tagged_table;

static void forget_tagged_table(uint64_t table)
{
    if (table && table == tagged_table) {
        __asm__ __volatile__("dsb ishst\n tlbi aside1, %0\n dsb ish\n isb"
                             : : "r"(GUEST_ASID) : "memory");
        tagged_table = 0;
    }
}


static void ttbr0_switch(uint64_t t)
{
    if (use_guest_asid) {
        if (t != lx_default_ttbr) {
            if (t != tagged_table) {
                forget_tagged_table(tagged_table);
                tagged_table = t;
            }
            t |= GUEST_ASID;
        }
        __asm__ __volatile__("dsb ishst\n msr ttbr0_el1, %0\n isb" : : "r"(t) : "memory");
        return;
    }
    __asm__ __volatile__("dsb ishst\n msr ttbr0_el1, %0\n isb\n tlbi vmalle1\n dsb ish\n isb"
                         ::"r"(t) : "memory");
}

static void pgt_free_level(uint64_t *t, int level)
{
    if (level < 3)
        for (int i = 0; i < 512; i++)
            if ((t[i] & 3) == PG_TABLE)
                pgt_free_level((uint64_t *)(t[i] & PG_ADDR_MASK), level + 1);
    free(t);
}

/* lx_space_new lo hi priv rlo rhi: a page table remapping [lo, hi)
 * (page-aligned) onto [priv, priv + hi - lo), with the rest of [rlo, rhi)
 * mapped read-only (a fork child's copy-on-write view); 0 if out of
 * memory. */
value lx_space_new_native(value vlo, value vhi, value vpriv, value vrlo, value vrhi)
{
    uint64_t lo = Long_val(vlo), hi = Long_val(vhi), priv = Long_val(vpriv);
    uint64_t rlo = Long_val(vrlo), rhi = Long_val(vrhi);
    const uint64_t page_exec = PG_PAGE | PG_AF | PG_NG | PG_SH | PG_NORMAL | PG_UXN;
    const uint64_t page_ro = PG_PAGE | PG_AF | PG_NG | PG_SH | PG_NORMAL | PG_UXN | PG_PXN | PG_RO;
    const uint64_t user = PG_AF | PG_NG | PG_SH | PG_NORMAL | PG_EL0 | PG_PXN;
    const uint64_t block_exec = PG_BLOCK | PG_AF | PG_NG | PG_SH | PG_NORMAL | PG_UXN;
    uint64_t *pgd = pgt_page();
    if (!pgd)
        return Val_long(0);
    uint64_t *pud = pgt_page();
    if (!pud)
        goto allocation_failed;
    pgd[0] = (uint64_t)pud | PG_TABLE;
    for (uint64_t gb = 0; gb < 4; gb++) {
        uint64_t *pmd = pgt_page();
        if (!pmd)
            goto allocation_failed;
        pud[gb] = (uint64_t)pmd | PG_TABLE;
        for (uint64_t i = 0; i < 512; i++) {
            uint64_t base = (gb << 30) | (i << 21), bend = base + (1UL << 21);
            int first = base == 0, remap = base < hi && bend > lo;
            int ro_all = base >= rlo && bend <= rhi, ro_some = base < rhi && bend > rlo;
            int user_all = base >= lx_lo && bend <= lx_hi;
            int user_some = base < lx_hi && bend > lx_lo;
            if (!first && !remap && (ro_all || !ro_some) && (user_all || !user_some)) {
                pmd[i] = base | (user_all ? PG_BLOCK | user : block_exec) | (ro_all ? PG_RO : 0);
                continue;
            }
            uint64_t *pte = pgt_page();
            if (!pte)
                goto allocation_failed;
            pmd[i] = (uint64_t)pte | PG_TABLE;
            for (uint64_t j = 0; j < 512; j++) {
                uint64_t va = base | (j << 12);
                if (first && va < 0x10000)
                    pte[j] = 0; /* zero page and solo5's page tables */
                else if (first && va < 0x100000)
                    pte[j] = va | page_ro; /* hvt boot info / cmdline */
                else {
                    /* the remapped window stays writable inside a
                     * read-only range: a fork child of a remapped parent
                     * gets its own copy of the window there */
                    int private = va >= lo && va < hi;
                    uint64_t pa = private ? va - lo + priv : va;
                    uint64_t attrs = va >= lx_lo && va < lx_hi && pa >= lx_lo && pa < lx_hi
                        ? PG_PAGE | user : page_exec;
                    pte[j] = pa | attrs | (!private && va >= rlo && va < rhi ? PG_RO : 0);
                }
            }
        }
    }
    pud[4] = 0x100000000UL | PG_BLOCK | PG_AF | PG_NG | PG_SH | PG_DEVICE | PG_PXN | PG_UXN;
    __asm__ __volatile__("dsb ishst" ::: "memory");
    return Val_long((uint64_t)pgd);

allocation_failed:
    pgt_free_level(pgd, 0);
    return Val_long(0);
}

value lx_space_new(value *argv, int argn)
{
    (void)argn;
    return lx_space_new_native(argv[0], argv[1], argv[2], argv[3], argv[4]);
}

value lx_space_free(value vpgd)
{
    uint64_t *pgd = (uint64_t *)(uintptr_t)Long_val(vpgd);
    forget_tagged_table((uint64_t)pgd);
    if (pgd)
        pgt_free_level(pgd, 0);
    return Val_unit;
}

/* The PTE slot for [va] (VA_BITS = 40: levels 0-3), allocating tables. */
static uint64_t *pgt_slot(uint64_t *pgd, uint64_t va, int alloc)
{
    uint64_t *t = pgd;
    for (int level = 0; level < 3; level++) {
        int idx = (va >> (39 - 9 * level)) & 511;
        if ((t[idx] & 3) != PG_TABLE) {
            if (!alloc)
                return NULL;
            uint64_t *n = pgt_page();
            if (!n)
                return NULL;
            if ((t[idx] & 3) == PG_BLOCK) {
                /* split a block into the next level's entries, same attributes */
                uint64_t blk = t[idx], size = 1UL << (39 - 9 * (level + 1));
                uint64_t attrs = blk & ~PG_ADDR_MASK & ~3UL, base = blk & PG_ADDR_MASK;
                uint64_t type = level + 1 == 3 ? PG_PAGE : PG_BLOCK;
                for (int k = 0; k < 512; k++)
                    n[k] = (base + k * size) | attrs | type;
            }
            t[idx] = (uint64_t)n | PG_TABLE;
        }
        t = (uint64_t *)(t[idx] & PG_ADDR_MASK);
    }
    return &t[(va >> 12) & 511];
}

/* Demand-paged high memory: map the page at [va] to frame [pa]. */
value lx_space_map(value vpgd, value va, value pa)
{
    uint64_t address = Long_val(va), frame = Long_val(pa);
    if ((address & 4095) || (frame & 4095) ||
        !((address >= lx_lo && address < lx_hi) ||
          (address >= (1ULL << 33) && address < (1ULL << 40))))
        return Val_false;
    uint64_t *pgd = (uint64_t *)(uintptr_t)Long_val(vpgd);
    uint64_t *slot = pgt_slot(pgd, address, 0);
    uint64_t entry = (frame & PG_ADDR_MASK) |
                     PG_PAGE | PG_AF | PG_NG | PG_SH | PG_NORMAL | PG_EL0 | PG_PXN;
    if (slot && *slot == entry)
        return Val_true;
    /* An invalid leaf has no cached translation. Replacing a valid page
     * or splitting a block still invalidates the inactive guest table. */
    if (!slot || (*slot & 1))
        forget_tagged_table((uint64_t)pgd);
    if (!slot) {
        slot = pgt_slot(pgd, address, 1);
        if (!slot)
            return Val_false;
    }
    *slot = entry;
    __asm__ __volatile__("dsb ishst" ::: "memory");
    return Val_true;
}

value lx_space_unmap(value vpgd, value va)
{
    forget_tagged_table(Long_val(vpgd));
    uint64_t *slot = pgt_slot((uint64_t *)(uintptr_t)Long_val(vpgd), Long_val(va), 0);
    if (slot)
        *slot = 0;
    return Val_unit;
}

/* The guest runs at EL0, where reading EL1-only identification registers
 * traps. glibc's ifunc resolvers read MIDR_EL1 and the ID_AA64* registers to
 * pick CPU-specific routines, so answer those with the host's values and
 * advance past the MRS.  Other trapped system instructions, such as the
 * GCS/POR/RNG feature probes, stay faulted so the guest's own SIGILL handling
 * observes the absence of those features. */
static int lx_emulate_system(struct lx_ctx *ctx)
{
    if (((ctx->esr >> 26) & 0x3f) != 0x18) /* trapped MSR/MRS/system */
        return 0;
    /* The syndrome carries the operands of the trapped instruction.  The
     * guest PC may be a private ELF mapping unavailable on the kernel TTBR. */
    uint32_t iss = (uint32_t)ctx->esr;
    if (!(iss & 1)) /* system register write */
        return 0;
    unsigned op0 = (iss >> 20) & 3, op1 = (iss >> 14) & 7;
    unsigned crn = (iss >> 10) & 15, crm = (iss >> 1) & 15;
    unsigned op2 = (iss >> 17) & 7, rt = (iss >> 5) & 31;
    uint64_t value;
    /* Read-only identification registers are safe to answer at EL0. */
    if (op0 == 3 && op1 == 0 && crn == 0) {
        switch ((crm << 3) | op2) {
        case (0 << 3) | 0: __asm__ __volatile__("mrs %0, midr_el1" : "=r"(value)); break;
        case (0 << 3) | 5: __asm__ __volatile__("mrs %0, mpidr_el1" : "=r"(value)); break;
        case (0 << 3) | 6: __asm__ __volatile__("mrs %0, revidr_el1" : "=r"(value)); break;
        case (4 << 3) | 4: __asm__ __volatile__("mrs %0, id_aa64pfr0_el1" : "=r"(value)); break;
        case (4 << 3) | 5: __asm__ __volatile__("mrs %0, id_aa64pfr1_el1" : "=r"(value)); break;
        case (5 << 3) | 0: __asm__ __volatile__("mrs %0, id_aa64dfr0_el1" : "=r"(value)); break;
        case (5 << 3) | 1: __asm__ __volatile__("mrs %0, id_aa64dfr1_el1" : "=r"(value)); break;
        case (6 << 3) | 0: __asm__ __volatile__("mrs %0, id_aa64isar0_el1" : "=r"(value)); break;
        case (6 << 3) | 1: __asm__ __volatile__("mrs %0, id_aa64isar1_el1" : "=r"(value)); break;
        case (6 << 3) | 2: __asm__ __volatile__("mrs %0, id_aa64isar2_el1" : "=r"(value)); break;
        case (7 << 3) | 0: __asm__ __volatile__("mrs %0, id_aa64mmfr0_el1" : "=r"(value)); break;
        case (7 << 3) | 1: __asm__ __volatile__("mrs %0, id_aa64mmfr1_el1" : "=r"(value)); break;
        case (7 << 3) | 2: __asm__ __volatile__("mrs %0, id_aa64mmfr2_el1" : "=r"(value)); break;
        default: return 0;
        }
        if (rt != 31) /* XZR discards the result. */
            ctx->x[rt] = value;
        ctx->pc += 4;
        return 1;
    }
    return 0;
}

/* Run the guest on page table [ttbr] (0: the shared EL0 guest view). */
value lx_enter_space(value c, value vttbr)
{
    uint64_t t = Long_val(vttbr);
    lx_install();
    if (!lx_default_ttbr) {
        __asm__ __volatile__("mrs %0, ttbr0_el1" : "=r"(lx_default_ttbr));
#ifdef HVT_FEATURE_AARCH64_NG_BOOT_MAP
        const struct hvt_boot_info *bi = (const void *)HVT_AARCH64_BOOT_INFO;
        uint64_t tcr;
        __asm__ __volatile__("mrs %0, tcr_el1" : "=r"(tcr));
        use_guest_asid = (bi->host_features & HVT_FEATURE_AARCH64_NG_BOOT_MAP) &&
                         !(tcr & (1ULL << 22)) && !(lx_default_ttbr >> 48);
#endif
    }
    /* Programs without a private CoW/high mapping also need an EL0 view.
     * The tender's identity map is exclusively for kernel execution. */
    static uint64_t guest_identity;
    if (!t) {
        if (!guest_identity) {
            if (!lx_hi)
                caml_failwith("lx: guest region is uninitialized");
            guest_identity = Long_val(lx_space_new_native(Val_long(0), Val_long(0),
                Val_long(0), Val_long(0), Val_long(0)));
            if (!guest_identity)
                caml_failwith("lx: guest page table allocation failed");
        }
        t = guest_identity;
    }
    struct lx_ctx *context = CTX(c);
    /* Exec and signal restore both supply saved state. Only condition
     * flags come from that state; select the exception level here. */
    context->pstate = (context->pstate & 0xf0000000UL) | 0x3c0;
    ttbr0_switch(t);
    for (;;) {
        lx_enter_asm(context);
        if ((context->pstate & 0x1f) != 0)
            break;
        if (((context->esr >> 26) & 0x3f) != 0x18)
            break; /* only trapped system accesses are emulated */
        /* lx_emulate_system decodes the syndrome and never reads guest
         * memory, so it stays on the guest's own page table. */
        if (!lx_emulate_system(context))
            break;
    }
    ttbr0_switch(lx_default_ttbr);
    if ((context->pstate & 0x1f) != 0)
        caml_failwith("lx: unexpected guest exception level");
    return Val_unit;
}

/* ---- guest memory ----------------------------------------------------- */

#define ADDR(v) ((uint8_t *)(uintptr_t)Long_val(v))

/* Guest pointers handed to system calls must lie in guest memory: a bad
 * pointer is EFAULT for the guest, never a fault in the unikernel. */
#include <caml/callback.h>

value lx_set_bounds(value lo, value hi)
{
    lx_lo = Long_val(lo);
    lx_hi = Long_val(hi);
    return Val_unit;
}

static void check(value addr, long len)
{
    uintptr_t a = (uintptr_t)Long_val(addr);
    if (len < 0 || a < lx_lo || (lx_hi && (a > lx_hi || (uintptr_t)len > lx_hi - a)))
        caml_raise_constant(*caml_named_value("lx_fault"));
}
#define CHECK(a, n) check((a), (n))

value lx_peek(value addr, value len)
{
    CAMLparam2(addr, len);
    CAMLlocal1(s);
    CHECK(addr, Long_val(len));
    s = caml_alloc_string(Long_val(len));
    memcpy(Bytes_val(s), ADDR(addr), Long_val(len));
    CAMLreturn(s);
}

value lx_poke(value addr, value buf, value off, value len)
{
    CHECK(addr, Long_val(len));
    memcpy(ADDR(addr), Bytes_val(buf) + Long_val(off), Long_val(len));
    return Val_unit;
}

value lx_memset(value addr, value c, value len)
{
    CHECK(addr, Long_val(len));
#ifdef HVT_FEATURE_USER_MEMORY_ZERO
    /* The kernel handles guest calls on Solo5's identity map. The tender
     * validates the physical range against its user-memory grant. */
    const struct hvt_boot_info *boot = (const void *)HVT_AARCH64_BOOT_INFO;
    if (Int_val(c) == 0 && Long_val(len) >= 65536 &&
        (boot->host_features & HVT_FEATURE_USER_MEMORY_ZERO)) {
        volatile struct hvt_hc_user_memory_zero req = {
            .data = ADDR(addr), .len = Long_val(len), .ret = -1
        };
        hvt_do_hypercall(HVT_HYPERCALL_USER_MEMORY_ZERO, &req);
        if (req.ret == SOLO5_R_OK)
            return Val_unit;
    }
#endif
    memset(ADDR(addr), Int_val(c), Long_val(len));
    return Val_unit;
}

/* Offer freed guest memory back to the host. Purely an optimisation: the
 * allocator zeroes the range again before reuse, so this never writes it
 * itself. A plain memset here would make never-touched pages resident.
 * Tenders return whole ranges of 1 MiB or more; smaller ones gain nothing. */
#define RELEASE_PAGES_MIN (1L << 20)
value lx_release_pages(value addr, value len)
{
#ifdef HVT_FEATURE_USER_MEMORY_ZERO
    const struct hvt_boot_info *boot = (const void *)HVT_AARCH64_BOOT_INFO;
    uintptr_t a = (uintptr_t)Long_val(addr);
    long n = Long_val(len);
    if (n >= RELEASE_PAGES_MIN && a >= lx_lo && lx_hi && a <= lx_hi &&
        (uintptr_t)n <= lx_hi - a &&
        (boot->host_features & HVT_FEATURE_USER_MEMORY_ZERO)) {
        volatile struct hvt_hc_user_memory_zero req = {
            .data = (void *)a, .len = (size_t)n, .ret = -1
        };
        hvt_do_hypercall(HVT_HYPERCALL_USER_MEMORY_ZERO, &req);
    }
#else
    (void)addr;
    (void)len;
#endif
    return Val_unit;
}

value lx_memmove(value dst, value src, value len)
{
    /* the context save area (OCaml-side signal frames) lives in the heap */
    memmove(ADDR(dst), ADDR(src), Long_val(len));
    return Val_unit;
}

value lx_strlen(value addr, value max)
{
    CHECK(addr, 1);
    const uint8_t *p = ADDR(addr);
    long m = Long_val(max), i = 0;
    if (lx_hi && (uintptr_t)p + m > lx_hi)
        m = lx_hi - (uintptr_t)p;
    while (i < m && p[i])
        i++;
    return Val_long(i);
}

value lx_get_u64(value addr)
{
    CHECK(addr, 8);
    uint64_t v;
    memcpy(&v, ADDR(addr), 8);
    return Val_long((int64_t)v);
}

value lx_set_u64(value addr, value v)
{
    CHECK(addr, 8);
    uint64_t x = (uint64_t)(int64_t)Long_val(v);
    memcpy(ADDR(addr), &x, 8);
    return Val_unit;
}

value lx_get_u32(value addr)
{
    CHECK(addr, 4);
    uint32_t v;
    memcpy(&v, ADDR(addr), 4);
    return Val_long(v);
}

value lx_set_u32(value addr, value v)
{
    CHECK(addr, 4);
    uint32_t x = (uint32_t)Long_val(v);
    memcpy(ADDR(addr), &x, 4);
    return Val_unit;
}

#include <caml/bigarray.h>

value lx_root_view(value length, value sector)
{
    CAMLparam2(length, sector);
    CAMLlocal1(view);
#ifdef HVT_FEATURE_BLOCK_VIEW
    /* This Bigarray borrows an immutable mapping until VM exit. */
    const struct hvt_boot_info *bi = (const void *)HVT_AARCH64_BOOT_INFO;
    solo5_handle_t h;
    struct solo5_block_info info;
    if ((bi->host_features & HVT_FEATURE_BLOCK_VIEW) &&
        solo5_block_acquire("rootfs", &h, &info) == SOLO5_R_OK &&
        bi->block_view_handle == h && info.capacity == bi->block_view_size &&
        info.capacity == (uint64_t)Long_val(length) &&
        info.block_size == (uint64_t)Long_val(sector)) {
        view = caml_ba_alloc_dims(CAML_BA_UINT8 | CAML_BA_C_LAYOUT | CAML_BA_EXTERNAL, 1,
              (void *)(uintptr_t)bi->block_view_gpa, (intnat)info.capacity);
        CAMLreturn(caml_alloc_some(view));
    }
#endif
    CAMLreturn(Val_none);
}

#ifdef HVT_FEATURE_BLOCK_STREAM
static size_t stream_root_pages(uint8_t *dest, const uint8_t *source, size_t count)
{
    const struct hvt_boot_info *bi = (const void *)HVT_AARCH64_BOOT_INFO;
    uintptr_t start = (uintptr_t)source;
    if (count < HVT_BLOCK_STREAM_MIN || !(bi->host_features & HVT_FEATURE_BLOCK_STREAM) ||
        start < bi->block_view_gpa || count > bi->block_view_size)
        return 0;
    uint64_t offset = start - bi->block_view_gpa;
    if (offset > bi->block_view_size - count)
        return 0;

    /* The single-vCPU guest cannot yield during this synchronous copy.
     * Touch user pages from the guest and keep host writes in this buffer. */
    static _Alignas(16384) uint8_t scratch[256 * 1024];
    size_t done = 0;
    while (count - done >= HVT_BLOCK_STREAM_MIN) {
        size_t n = count - done;
        if (n > sizeof(scratch))
            n = sizeof(scratch);
        volatile struct hvt_hc_block_read rd = {
            .handle = bi->block_view_handle, .offset = offset + done,
            .data = scratch, .len = n, .ret = -1
        };
        hvt_do_hypercall(HVT_HYPERCALL_BLOCK_READ, &rd);
        if (rd.ret != SOLO5_R_OK || rd.len != n)
            break;
        memcpy(dest + done, scratch, n);
        done += n;
    }
    return done;
}
#endif

static void copy_root_pages(uint8_t *dest, const uint8_t *src, size_t count)
{
    size_t done = 0;
#ifdef HVT_FEATURE_BLOCK_STREAM
    done = stream_root_pages(dest, src, count);
#endif
    if (done < count)
        memcpy(dest + done, src + done, count - done);
}

#if defined(HVT_FEATURE_BLOCK_VIEW) && defined(HVT_FEATURE_USER_MEMORY_MAP)
/* Smaller reads are cheaper to copy than to remap. */
#define MAP_ROOT_MIN (256u * 1024)

/* Let the tender back the aligned middle of a large root view read with
 * copy-on-write pages of the rootfs file. Guests running the same program
 * then share its unmodified pages through the host file cache, and its
 * resident footprint counts only the pages it writes. Returns the mapped
 * length and sets (*head) to the offset of the mapped range in dest. */
static size_t map_root_pages(uint8_t *dest, const uint8_t *source, size_t count,
                             size_t *head)
{
    const struct hvt_boot_info *bi = (const void *)HVT_AARCH64_BOOT_INFO;
    const uintptr_t align = HVT_USER_MEMORY_MAP_ALIGN;
    uintptr_t start = (uintptr_t)source;
    if (count < MAP_ROOT_MIN ||
        !(bi->host_features & HVT_FEATURE_USER_MEMORY_MAP) ||
        !(bi->host_features & HVT_FEATURE_BLOCK_VIEW) ||
        start < bi->block_view_gpa || count > bi->block_view_size)
        return 0;
    uint64_t offset = start - bi->block_view_gpa;
    if (offset > bi->block_view_size - count)
        return 0;
    /* The file and the destination must agree modulo the host page. */
    size_t skip = -(uintptr_t)dest & (align - 1);
    if (((offset + skip) & (align - 1)) || skip > count)
        return 0;
    size_t bulk = (count - skip) & ~(size_t)(align - 1);
    if (bulk < MAP_ROOT_MIN)
        return 0;
    volatile struct hvt_hc_user_memory_map req = {
        .handle = bi->block_view_handle, .offset = offset + skip,
        .data = dest + skip, .len = bulk, .mapped = 0, .ret = -1
    };
    hvt_do_hypercall(HVT_HYPERCALL_USER_MEMORY_MAP, &req);
    if (req.ret != SOLO5_R_OK || req.mapped != bulk)
        return 0;
    *head = skip;
    return bulk;
}
#endif

/* Copy from a Cstruct/Bigarray (block device reads) into guest memory. */
value lx_poke_ba(value addr, value ba, value off, value len)
{
    CHECK(addr, Long_val(len));
    uint8_t *dest = ADDR(addr);
    const uint8_t *src = (const uint8_t *)Caml_ba_data_val(ba) + Long_val(off);
    size_t count = Long_val(len);
#if defined(HVT_FEATURE_BLOCK_VIEW) && defined(HVT_FEATURE_USER_MEMORY_MAP)
    size_t head = 0, mapped = map_root_pages(dest, src, count, &head);
    if (mapped) {
        copy_root_pages(dest, src, head);
        copy_root_pages(dest + head + mapped, src + head + mapped,
                        count - head - mapped);
        return Val_unit;
    }
#endif
    copy_root_pages(dest, src, count);
    return Val_unit;
}

value lx_peek_ba(value addr, value ba, value off, value len)
{
    CHECK(addr, Long_val(len));
    memcpy((uint8_t *)Caml_ba_data_val(ba) + Long_val(off), ADDR(addr),
           Long_val(len));
    return Val_unit;
}

/* After writing code into memory. */
value lx_sync_icache(value unit)
{
    (void)unit;
    __asm__ __volatile__("dsb ish\n ic iallu\n dsb ish\n isb" ::: "memory");
    return Val_unit;
}

/* End of the unikernel image (solo5 heap starts after it). */
extern char _end[];
extern char _stext[];
value lx_image_bounds(value unit)
{
    CAMLparam1(unit);
    CAMLlocal1(r);
    r = caml_alloc_tuple(2);
    Store_field(r, 0, Val_long((uintptr_t)_stext));
    Store_field(r, 1, Val_long((uintptr_t)_end));
    CAMLreturn(r);
}

/* The solo5 user memory "guest" (config.ml): Some (start, end), or None
   with a solo5 that has none. Guest code can run only there. */
value lx_user_memory(value unit)
{
    CAMLparam1(unit);
    CAMLlocal1(r);
#ifdef SOLO5_HAVE_USER_MEMORY
    struct solo5_user_memory_info info;
    if (solo5_user_memory_acquire("guest", &info) == SOLO5_R_OK) {
        r = caml_alloc_tuple(2);
        Store_field(r, 0, Val_long(info.address));
        Store_field(r, 1, Val_long(info.address + info.size));
        CAMLreturn(caml_alloc_some(r));
    }
#endif
    CAMLreturn(Val_none);
}

/* Raw console output, bypassing OCaml channels. */
extern void solo5_console_write(const char *buf, size_t size);
value lx_console_write(value buf, value off, value len)
{
    solo5_console_write((const char *)Bytes_val(buf) + Long_val(off),
                        Long_val(len));
    return Val_unit;
}
