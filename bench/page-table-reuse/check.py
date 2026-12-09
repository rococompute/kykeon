"""Exercise the actual page allocator and recursive teardown from lx_stubs.c."""
from pathlib import Path
import subprocess
import tempfile

here = Path(__file__).resolve().parent
source = here.parents[1] / "unikernel/lx/lx_stubs.c"
test = r"""
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <assert.h>

static size_t allocations, frees;
static int fail_next;
static int allocate(void **p, size_t alignment, size_t size) {
    if (fail_next) { fail_next = 0; return 12; }
    int err = posix_memalign(p, alignment, size);
    if (!err) ++allocations;
    return err;
}
static void release(void *p) { ++frees; free(p); }
#define posix_memalign allocate
#define free release
#define PG_TABLE 3UL
#define PG_ADDR_MASK 0x0000fffffffff000UL
ALLOCATOR
TEARDOWN
int main(void) {
    fail_next = 1;
    assert(!pgt_page());
    uint64_t *root = pgt_page();
    assert(root && !((uintptr_t)root % 4096));
    for (int iteration = 0; iteration < 100; ++iteration) {
        for (int i = 0; i < 64; ++i) {
            uint64_t *leaf = pgt_page();
            assert(leaf && !((uintptr_t)leaf % 4096));
            for (int j = 0; j < 512; ++j) assert(!leaf[j]);
            memset(leaf, 0xff, 4096);
            root[i] = (uintptr_t)leaf | PG_TABLE;
        }
        for (int i = 0; i < 64; ++i) {
            pgt_free_level((uint64_t *)(root[i] & PG_ADDR_MASK), 3);
            root[i] = 0;
        }
    }
    for (int i = 0; i < 40; ++i) {
        uint64_t *table = pgt_page();
        assert(table);
        root[i] = (uintptr_t)table | PG_TABLE;
    }
    pgt_free_level(root, 0);
    assert(allocations == frees);
    printf("%zu,%zu\n", allocations, frees);
}
"""
with tempfile.TemporaryDirectory() as tmp:
    dst = Path(tmp)
    staged = dst / "unikernel/lx/lx_stubs.c"
    staged.parent.mkdir(parents=True)
    print("variant,backend_allocations,backend_frees", flush=True)
    boundaries = {
        "control": ("static uint64_t *pgt_page(void)", "static uint64_t *pgt_page(void)"),
        "reuse": ("static uint64_t *spare_table_pages", "static uint64_t *pgt_page(void)"),
        "slab": ("#define PGT_SLAB_BYTES", "static void pgt_release_page("),
    }
    for case, (first, last) in boundaries.items():
        staged.write_bytes(source.read_bytes())
        if case != "control":
            subprocess.run(["patch", "-s", "-F0", "-p1", "-i", here / f"{case}.patch"],
                           cwd=dst, check=True)
        text = staged.read_text()
        start = text.index(first)
        alloc = text[start:text.index("\n}", text.index(last, start)) + 2]
        start = text.index("static void pgt_free_level(")
        teardown = text[start:text.index("\n}", start)+2]
        (dst / "test.c").write_text(test.replace("ALLOCATOR", alloc).replace("TEARDOWN", teardown))
        subprocess.run(["cc", "-Wall", "-Wextra", "-Werror", "-O2", "test.c", "-o", "check"], cwd=dst, check=True)
        counts = subprocess.check_output([dst / "check"], text=True).strip()
        print(f"{case},{counts}", flush=True)

    # The arena owns every table until root teardown. Interleave distinct roots
    # and inject allocation failures at group boundaries.
    staged.write_bytes(source.read_bytes())
    subprocess.run(["patch", "-s", "-F0", "-p1", "-i", here / "arena.patch"],
                   cwd=dst, check=True)
    text = staged.read_text()
    start = text.index("struct pgt_group {")
    end = text.index("\n}", text.index("static void pgt_free_root(")) + 2
    prefix = test[:test.index("ALLOCATOR")]
    main = r"""
int main(void) {
    fail_next = 1;
    assert(!pgt_page(NULL));
    for (int count = 1; count <= 70; ++count) {
        uint64_t *tables[3][70];
        for (int n = 0; n < count; ++n) {
            for (int r = 0; r < 3; ++r) {
                uint64_t *root = n ? tables[r][0] : NULL;
                if (n && n % 16 == 0) {
                    fail_next = 1;
                    assert(!pgt_page(root));
                }
                uint64_t *page = pgt_page(root);
                assert(page && (uintptr_t)page % 4096 == 0);
                for (int i = 0; i < 512; ++i) {
                    assert(page[i] == 0);
                    page[i] = 1 + 70*r + n;
                }
                tables[r][n] = page;
            }
        }
        for (int turn = 0; turn < 3; ++turn) {
            int r = (count + turn) % 3;
            for (int n = 0; n < count; ++n)
                for (int i = 0; i < 512; ++i)
                    assert(tables[r][n][i] == (uint64_t)(1 + 70*r + n));
            pgt_free_root(tables[r][0]);
        }
        assert(allocations == frees);
    }
    printf("arena,%zu,%zu\n", allocations, frees);
}
"""
    (dst / "arena.c").write_text(prefix + text[start:end] + main)
    subprocess.run(["cc", "-Wall", "-Wextra", "-Werror", "-O2", "arena.c", "-o", "check"],
                   cwd=dst, check=True)
    subprocess.run([dst / "check"], check=True)
