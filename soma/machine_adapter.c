/* Appended to the current lx_stubs.c by stage.sh. No OCaml guest policy is
 * linked: just its existing native context/vector/page-table primitives.
 * Native register bits are uint64_t throughout, never OCaml tagged ints.
 * Opaque handles use monotonic IDs so use-after-free is rejected. */
#include "machine.soma.h"

struct machine_ref { soma_handle id; void *ptr; int kind; struct machine_ref *next; };
static struct machine_ref *machine_refs;
static soma_handle machine_next;
static struct machine_ref *machine_find(soma_handle id, int kind) {
    for (struct machine_ref *r = machine_refs; r; r = r->next)
        if (r->id == id && r->kind == kind) return r;
    return NULL;
}
static soma_handle machine_keep(void *p, int kind) {
    struct machine_ref *r = malloc(sizeof *r);
    if (!r || machine_next == (soma_handle)Max_long) {
        if (kind == 1) free(p); else pgt_free_level(p, 0);
        free(r);
        caml_failwith("machine: handle allocation");
    }
    *r = (struct machine_ref){++machine_next, p, kind, machine_refs};
    machine_refs = r;
    return r->id;
}
static void machine_drop(struct machine_ref *r) {
    struct machine_ref **prev = &machine_refs;
    while (*prev != r) prev = &(*prev)->next;
    *prev = r->next;
    free(r);
}
static bool machine_region(uint64_t a, uint64_t n) {
    return lx_hi && a >= lx_lo && a <= lx_hi && n <= lx_hi - a;
}
static bool machine_buffer(soma_bytes b, int64_t o, int64_t n) {
    return o >= 0 && n >= 0 && (uint64_t)o <= b.len && (uint64_t)n <= b.len - o;
}
uint64_t machine_guest_start(void) {
#ifdef SOLO5_HAVE_USER_MEMORY
    struct solo5_user_memory_info info;
    if (solo5_user_memory_acquire("guest", &info) == SOLO5_R_OK) {
        lx_lo = info.address; lx_hi = info.address + info.size;
        return info.address;
    }
#endif
    return 0;
}
uint64_t machine_guest_size(void) { return machine_guest_start() ? lx_hi - lx_lo : 0; }
uint64_t machine_image_start(void) { return (uintptr_t)_stext; }
uint64_t machine_image_end(void) { return (uintptr_t)_end; }
soma_handle machine_context_new(void) {
    return machine_keep(CTX(lx_ctx_new(Val_unit)), 1);
}
bool machine_context_copy(soma_handle h, soma_handle *out) {
    struct machine_ref *r = machine_find(h, 1);
    if (!r) return false;
    *out = machine_keep(CTX(lx_ctx_copy(Val_long((uintptr_t)r->ptr))), 1);
    return true;
}
bool machine_context_free(soma_handle h) {
    struct machine_ref *r = machine_find(h, 1);
    if (!r) return false;
    free(r->ptr); machine_drop(r); return true;
}
bool machine_register_get(soma_handle h, int64_t reg, uint64_t *out) {
    struct machine_ref *r = machine_find(h, 1);
    if (!r || reg < 0 || reg > 38) return false;
    *out = ((uint64_t *)r->ptr)[reg]; return true;
}
bool machine_register_set(soma_handle h, int64_t reg, uint64_t bits) {
    struct machine_ref *r = machine_find(h, 1);
    if (!r || reg < 0 || reg > 38) return false;
    ((uint64_t *)r->ptr)[reg] = bits; return true;
}
bool machine_enter(soma_handle h) {
    struct machine_ref *r = machine_find(h, 1);
    if (!r) return false;
    lx_enter(Val_long((uintptr_t)r->ptr)); return true;
}
bool machine_enter_space(soma_handle h, soma_handle space) {
    struct machine_ref *r = machine_find(h, 1), *s = machine_find(space, 2);
    if (!r || !s) return false;
    lx_enter_space(Val_long((uintptr_t)r->ptr), Val_long((uintptr_t)s->ptr)); return true;
}
bool machine_space_new(uint64_t lo, uint64_t hi, uint64_t priv, uint64_t ro_lo,
                       uint64_t ro_hi, soma_handle *out) {
    bool identity = lo == 0 && hi == 0 && priv == 0;
    if (lo > hi || ((lo | hi | priv | ro_lo | ro_hi) & 4095) ||
        (!identity && (!machine_region(lo, hi - lo) || !machine_region(priv, hi - lo))) ||
        ro_lo > ro_hi || (ro_hi && !machine_region(ro_lo, ro_hi - ro_lo))) return false;
    value v = lx_space_new_native(Val_long(lo), Val_long(hi), Val_long(priv),
                                   Val_long(ro_lo), Val_long(ro_hi));
    if (!Long_val(v)) return false;
    *out = machine_keep((void *)(uintptr_t)Long_val(v), 2); return true;
}
bool machine_space_free(soma_handle h) {
    struct machine_ref *s = machine_find(h, 2);
    if (!s) return false;
    lx_space_free(Val_long((uintptr_t)s->ptr)); machine_drop(s); return true;
}
static bool machine_virtual_page(uint64_t va) {
    return !(va & 4095) && (machine_region(va, 4096) ||
           (va >= 0x200000000ULL && va < 0x10000000000ULL));
}
bool machine_space_map(soma_handle h, uint64_t va, uint64_t pa) {
    struct machine_ref *s = machine_find(h, 2);
    if (!s || !machine_virtual_page(va) || (pa & 4095) || !machine_region(pa, 4096)) return false;
    return Bool_val(lx_space_map(Val_long((uintptr_t)s->ptr), Val_long(va), Val_long(pa)));
}
bool machine_space_unmap(soma_handle h, uint64_t va) {
    struct machine_ref *s = machine_find(h, 2);
    if (!s || !machine_virtual_page(va)) return false;
    lx_space_unmap(Val_long((uintptr_t)s->ptr), Val_long(va)); return true;
}
bool machine_read(uint64_t a, soma_bytes b, int64_t o, int64_t n) {
    if (!machine_region(a, n) || !machine_buffer(b, o, n)) return false;
    memcpy(b.ptr + o, (void *)(uintptr_t)a, n); return true;
}
bool machine_write(uint64_t a, soma_bytes b, int64_t o, int64_t n) {
    if (!machine_region(a, n) || !machine_buffer(b, o, n)) return false;
    memcpy((void *)(uintptr_t)a, b.ptr + o, n); return true;
}
bool machine_fill(uint64_t a, int64_t n, int64_t byte) {
    if (n < 0 || !machine_region(a, n)) return false;
    memset((void *)(uintptr_t)a, byte, n); return true;
}
bool machine_move(uint64_t dst, uint64_t src, int64_t n) {
    if (n < 0 || !machine_region(dst, n) || !machine_region(src, n)) return false;
    memmove((void *)(uintptr_t)dst, (void *)(uintptr_t)src, n); return true;
}
bool machine_load_word(uint64_t a, uint64_t *out) {
    if (!machine_region(a, 8)) return false;
    memcpy(out, (void *)(uintptr_t)a, 8); return true;
}
bool machine_store_word(uint64_t a, uint64_t bits) {
    if (!machine_region(a, 8)) return false;
    memcpy((void *)(uintptr_t)a, &bits, 8); return true;
}
void machine_sync_icache(void) { lx_sync_icache(Val_unit); }
bool machine_context_save(soma_handle h, soma_bytes b, int64_t off) {
    struct machine_ref *r = machine_find(h, 1);
    if (!r || !machine_buffer(b, off, sizeof(struct lx_ctx))) return false;
    memcpy(b.ptr + off, r->ptr, sizeof(struct lx_ctx)); return true;
}
bool machine_context_restore(soma_handle h, soma_bytes b, int64_t off) {
    struct machine_ref *r = machine_find(h, 1);
    if (!r || !machine_buffer(b, off, sizeof(struct lx_ctx))) return false;
    memcpy(r->ptr, b.ptr + off, sizeof(struct lx_ctx)); return true;
}
bool machine_console_write(soma_bytes b, int64_t off, int64_t n) {
    if (!machine_buffer(b, off, n)) return false;
    solo5_console_write((const char *)b.ptr + off, n); return true;
}
