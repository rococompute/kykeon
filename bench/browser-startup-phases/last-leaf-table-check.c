#include <assert.h>
#include <stdio.h>
/* Included after the baseline and candidate table walkers. */
static uint32_t sequence = 1729;
static uint32_t next(void) {
    sequence = sequence * 1664525u + 1013904223u;
    return sequence;
}

int main(void) {
    uint64_t *roots[4];
    for (int i = 0; i < 4; i++) roots[i] = pgt_page();
    for (unsigned i = 0; i < 200000; i++) {
        unsigned owner = (next() >> 12) & 3;
        uint64_t *root = roots[owner];
        uint64_t va = (UINT64_C(1) << 38) | ((next() >> 16) % 7) * UINT64_C(0x200000) |
                      (((next() >> 8) & 511) * UINT64_C(4096));
        int allocate = (next() >> 9) & 1;
        uint64_t *before = reference_walk(root, va, 0);
        uint64_t *slot = pgt_walk(root, va, allocate);
        assert(slot == reference_walk(root, va, 0));
        if (before || !allocate) assert(before == slot);
        if (slot) {
            uint64_t payload = (uint64_t)next() << 12;
            *slot = payload;
            assert(*pgt_walk(root, va, 0) == payload);
            assert(pgt_walk(root, va ^ 4096, 0) == reference_walk(root, va ^ 4096, 0));
        }
        if (!(i % 223)) {
            pgt_free_level(root, 0);
            assert(last_walk_root != root);
            roots[owner] = pgt_page();
            assert(!pgt_walk(roots[owner], va, 0));
        }
    }
    for (int i = 0; i < 4; i++) pgt_free_level(roots[i], 0);
    uint64_t *root = pgt_page();
    root[0] = PG_BLOCK;
    assert(!pgt_walk(root, 0x1234000, 0));
    uint64_t *split = pgt_walk(root, 0x1234000, 1);
    assert(split && (*split & PG_ADDR_MASK) == 0x1234000);
    assert(reference_walk(root, 0x1234000, 0) == split);
    pgt_free_level(root, 0);
    puts("200000 mixed operations, root recycling and block splitting passed");
}
