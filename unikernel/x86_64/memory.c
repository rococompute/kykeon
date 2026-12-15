#include "process.h"
#include "task.h"
#include "memfile.h"
#define SHARED (1UL << 11)
#define READONLY_SHARED (1UL << 10)
/* Private JIT reservations are writable or executable one page at a time. */
#define JIT (1UL << 52)
#define DEMAND_ZERO (1UL << 53)
#define NX (UINT64_C(1) << 63)
#define ANONYMOUS (1UL << 9)
#define ADDRESS_MASK UINT64_C(0x000ffffffffff000)
struct region { uintptr_t begin, end; };
struct address_space {
    uint64_t *pml4;
    struct region areas[512];
    unsigned count;
    uint64_t data_bytes;
};
static uint64_t boot_root[512] __attribute__((aligned(PAGE)));
static struct address_space initial = {.pml4=boot_root};
static struct address_space *active = &initial;
#define root (active->pml4)
#define regions (active->areas)
#define region_count (active->count)
static uintptr_t next_frame, frame_limit, pool_start;
static size_t recycled_bytes;
void guest_memory(uint64_t *total, uint64_t *free)
{
    *total = frame_limit - pool_start;
    *free = frame_limit - next_frame + recycled_bytes;
}
static void *free_page;
static uint32_t *references;
static uintptr_t heap_base;

unsigned frame_references(void *page)
{
    return references[((uintptr_t)page - heap_base) / PAGE];
}

void retain_frame(void *page)
{
    ++references[((uintptr_t)page - heap_base) / PAGE];
}

void release_frame(void *page)
{
    if (--references[((uintptr_t)page - heap_base) / PAGE]) return;
    *(void **)page = free_page;
    free_page = page;
    recycled_bytes += PAGE;
}

static void *frames(size_t bytes)
{
    uint8_t *p;
    if (bytes == PAGE && free_page) {
        p = free_page;
        free_page = *(void **)p;
        recycled_bytes -= PAGE;
    } else {
        if (bytes > frame_limit - next_frame || bytes % PAGE) return 0;
        p = (void *)next_frame;
        next_frame += bytes;
    }
    for (size_t off = 0; off < bytes; off += PAGE) retain_frame(p + off);
    for (size_t i = 0; i < bytes; ++i) p[i] = 0;
    return p;
}

void *alloc_frame(void) { return frames(PAGE); }

// The low user window ends at the kernel link address.
#define FIXED_START (2UL << 20)
#ifndef FIXED_END
#define FIXED_END (1UL << 30)
#endif
#define LOW_USER_PDES (FIXED_END / (2UL << 20))
_Static_assert(FIXED_END % (2UL << 20) == 0 && LOW_USER_PDES <= 512 && LOW_USER_PDES > 1,
               "low ELF window must fit in the first page directory");
extern char _stext[];
int user_range(uintptr_t va,size_t size)
{
    if (va>=USER_TEXT && va<USER_LIMIT) return size<=USER_LIMIT-va;
    return (uintptr_t)_stext==FIXED_END && va>=FIXED_START && va<FIXED_END && size<=FIXED_END-va;
}

static int setup_low_window(struct address_space *space)
{
    uint64_t *pdpt=alloc_frame(), *pd=alloc_frame();
    if (!pdpt || !pd) {
        if (pdpt) release_frame(pdpt);
        if (pd) release_frame(pd);
        return 0;
    }
    // HVT bootstrap page tables from hvt_cpu_x86_64.h. Retain its first
    // supervisor-only 2 MiB and the supervisor identity mappings above the window.
    pd[0]=0x8000|3;
    // Bootstrap tables themselves are unmapped. Recreate the supervisor-only
    // 2 MiB identity entries for the kernel, heap and tender I/O above it.
    // Physical memory is bounded independently by the HVT host mappings.
    for (unsigned i=LOW_USER_PDES;i<512;++i)
        pd[i]=((uint64_t)i<<21)|0x83;
    pdpt[0]=(uintptr_t)pd|7;
    for (unsigned i=1;i<4;++i) pdpt[i]=(0x4000+i*PAGE)|3;
    space->pml4[0]=(uintptr_t)pdpt|7;
    return 1;
}

static uint64_t *pte(uintptr_t va, int create)
{
    if (!user_range(va,1)) return 0;
    if (va<USER_TEXT && !(root[0]&4)) {
        if (!create || !setup_low_window(active)) return 0;
    }
    uint64_t *table = root;
    for (unsigned shift = 39; shift > 12; shift -= 9) {
        uint64_t *slot = &table[(va >> shift) & 511];
        if (!*slot) {
            if (!create) return 0;
            void *page = frames(PAGE);
            if (!page) return 0;
            *slot = (uintptr_t)page | 7;
        }
        table = (void *)(*slot & ADDRESS_MASK);
    }
    return &table[(va >> 12) & 511];
}

static uint64_t data_charge(uintptr_t va,uint64_t entry)
{
    return va<STACK_TOP-STACK_SIZE && (entry&(2|JIT)) && !(entry&SHARED) ? PAGE : 0;
}

static int data_fits(uint64_t grow)
{
    uint64_t limit=guest_data_limit();
    return !grow || (active->data_bytes<=limit && grow<=limit-active->data_bytes);
}

/* Allocate non-overlapping user pages and return their supervisor alias. */
uint8_t *map_segment(uintptr_t va, size_t len, int writable, int executable)
{
    if (!user_range(va,len) || !len ||
        (writable && executable)) return 0;
    size_t skip = va % PAGE;
    size_t bytes = (skip + len + PAGE - 1) & ~(size_t)(PAGE - 1);
    if (data_charge(va,writable ? 2 : 0) && !data_fits(bytes)) return 0;
    uint8_t *backing = frames(bytes);
    if (!backing) return 0;
    for (size_t i = 0; i < bytes; i += PAGE) {
        uint64_t *slot = pte(va - skip + i, 1);
        if (!slot || *slot) return 0;
        *slot = (uintptr_t)(backing + i) | 5 | (writable ? 2 : 0) | (executable ? 0 : NX);
        active->data_bytes+=data_charge(va+i,*slot);
    }
    return backing + skip;
}

/* Executables come from the immutable USTAR disk. Cache large read-only
 * PT_LOAD segments so independently exec'd browser processes share frames.
 * The cache owns one reference per page. mprotect detaches private pages. */
struct elf_pages { struct elf_pages *next; void *page[511]; };
struct cached_segment {
    uint64_t offset, filesz, memsz, skip;
    struct elf_pages *pages;
};
static struct cached_segment segments[8];
static unsigned next_segment;

static void evict_segment(struct cached_segment *s)
{
    while (s->pages) {
        struct elf_pages *group=s->pages;
        s->pages=group->next;
        for (unsigned i=0; i<511 && group->page[i]; ++i) release_frame(group->page[i]);
        release_frame(group);
    }
}

int map_elf_segment(struct disk_file file, uint64_t offset, uint64_t filesz,
                    uintptr_t va, size_t len, int writable, int executable)
{
    if (!user_range(va,len) || !len ||
        filesz>len || (writable && executable)) return 0;
    size_t skip=va%PAGE;
    if (writable && !data_fits((len+skip+PAGE-1)&~(uint64_t)(PAGE-1))) return 0;
    struct cached_segment *cache=0;
    int hit=0;
    if (!writable && len>=1024*1024) {
        for (unsigned i=0; i<sizeof segments/sizeof *segments; ++i) {
            struct cached_segment *s=segments+i;
            if (s->pages && s->offset==file.offset+offset && s->filesz==filesz &&
                s->memsz==len && s->skip==skip) { cache=s; hit=1; break; }
        }
        if (!hit) {
            cache=segments+(next_segment++ % (sizeof segments/sizeof *segments));
            evict_segment(cache);
            *cache=(struct cached_segment){file.offset+offset,filesz,len,skip,0};
        }
    }
    struct elf_pages **link=cache ? &cache->pages : 0;
    for (size_t pos=0, index=0; pos<len+skip; pos+=PAGE, ++index) {
        uint64_t *slot=pte(va-skip+pos,1);
        if (!slot || *slot) goto failed;
        if (link && index && index%511==0) link=&(*link)->next;
        if (link && !*link) {
            *link=alloc_frame();
            if (!*link) goto failed;
        }
        uint8_t *frame;
        if (hit) {
            frame=(*link)->page[index%511];
            retain_frame(frame);
        } else {
            frame=alloc_frame();
            if (!frame) goto failed;
            size_t first=pos ? 0 : skip;
            size_t filepos=pos+first-skip;
            size_t n=filepos<filesz ? filesz-filepos : 0;
            if (n>PAGE-first) n=PAGE-first;
            if (n && !read_file(file,offset+filepos,frame+first,n)) {
                release_frame(frame);
                goto failed;
            }
            if (link) {
                (*link)->page[index%511]=frame;
                retain_frame(frame);
            }
        }
        *slot=(uintptr_t)frame | 5 | (writable ? 2 : 0) | (executable ? 0 : NX);
        active->data_bytes+=data_charge(va-skip+pos,*slot);
    }
    return 1;
failed:
    if (cache && !hit) evict_segment(cache);
    return 0;
}

static int jit_access(uintptr_t va,uint64_t *slot,int write,int execute)
{
    uint8_t *page=(void *)(*slot&ADDRESS_MASK);
    if (!page) {
        page=alloc_frame();
        if (!page) return 0;
    } else if (write && frame_references(page)>1) {
        uint8_t *copy=alloc_frame();
        if (!copy) return 0;
        for (size_t i=0; i<PAGE; ++i) copy[i]=page[i];
        release_frame(page);
        page=copy;
    }
    *slot=(uintptr_t)page | JIT | ANONYMOUS | 5 | (execute ? 0 : NX) | (write ? 2 : 0);
    __asm__ volatile("invlpg (%0)" :: "r"(va) : "memory");
    return 1;
}

static int demand_page(uintptr_t va,uint64_t *slot,int write,int execute)
{
    if (!(*slot & 4) || (write && !(*slot&2)) || (execute && (*slot&NX))) return 0;
    void *page=alloc_frame();
    if (!page) return 0;
    *slot=(*slot & ~DEMAND_ZERO) | (uintptr_t)page | 1;
    __asm__ volatile("invlpg (%0)" :: "r"(va) : "memory");
    return 1;
}

int handle_user_fault(uintptr_t va,uint64_t error)
{
    if (!(error&4) || (error&~23ul)) return 0;
    uint64_t *slot=pte(va,0);
    if (slot && (*slot&DEMAND_ZERO)) return demand_page(va,slot,error&2,error&16);
    if (!slot || !(*slot&JIT)) return 0;
    return jit_access(va,slot,error&2,error&16);
}

long console_write(uintptr_t va, size_t count)
{
    size_t total = count;
    while (count) {
        uint64_t *slot = pte(va, 0);
        if (slot && (*slot&DEMAND_ZERO) && !demand_page(va,slot,0,0)) return -14;
        if (!slot || !(*slot & 1)) return -14;
        size_t skip = va % PAGE, n = PAGE - skip;
        if (n > count) n = count;
        solo5_console_write((const char *)(*slot & ADDRESS_MASK) + skip, n);
        va += n;
        count -= n;
    }
    return total;
}

int user_copy(uintptr_t address, void *bytes, size_t len, int to_user)
{
    uint8_t *buffer = bytes;
    while (len) {
        uint64_t *page = pte(address, 0);
        if (page && (*page&DEMAND_ZERO) && !demand_page(address,page,to_user,0)) return 0;
        if (page && (*page&JIT) && (!(*page&1) || (to_user && !(*page&2))) &&
            !jit_access(address,page,to_user,0)) return 0;
        if (!page || !(*page & 1) || (to_user && !(*page & 2))) return 0;
        size_t skip = address % PAGE, n = PAGE - skip;
        if (n > len) n = len;
        uint8_t *alias = (uint8_t *)(*page & ADDRESS_MASK) + skip;
        if (to_user) for (size_t i = 0; i < n; ++i) alias[i] = buffer[i];
        else for (size_t i = 0; i < n; ++i) buffer[i] = alias[i];
        address += n;
        buffer += n;
        len -= n;
    }
    return 1;
}

#define MMAP_BASE (INTERP_BASE + (1UL << 32))
/* Page-less PROT_NONE reservations are common during Chromium startup.
 * Keep allocation bounds separately so guard ranges consume no frames. */


static int insert_region(uintptr_t begin, uintptr_t end)
{
    unsigned i = 0;
    while (i < region_count && regions[i].end < begin) ++i;
    unsigned j = i;
    while (j < region_count && regions[j].begin <= end) {
        if (regions[j].begin < begin) begin = regions[j].begin;
        if (regions[j].end > end) end = regions[j].end;
        ++j;
    }
    if (j == i) {
        if (region_count == sizeof regions / sizeof regions[0]) return 0;
        for (unsigned k = region_count++; k > i; --k) regions[k] = regions[k-1];
    } else {
        for (unsigned k = j; k < region_count; ++k) regions[i+1+k-j] = regions[k];
        region_count -= j-i-1;
    }
    regions[i] = (struct region){begin, end};
    return 1;
}

static uintptr_t gap(uintptr_t start, size_t len)
{
    for (unsigned i = 0; i < region_count; ++i) {
        if (start >= regions[i].end) continue;
        if (start <= regions[i].begin && len <= regions[i].begin - start) break;
        start = regions[i].end;
    }
    return start < STACK_TOP - STACK_SIZE && len <= STACK_TOP - STACK_SIZE - start ? start : 0;
}

static int covers(uintptr_t start, size_t len)
{
    for (unsigned i = 0; i < region_count; ++i)
        if (start >= regions[i].begin && start < regions[i].end && len <= regions[i].end - start) return 1;
    return 0;
}

/* Visit only populated page tables, including pages hidden by mprotect. */
static void discard_pages(uintptr_t start, uintptr_t end)
{
    uintptr_t va = start;
    while (va < end) {
        uint64_t *table = root;
        unsigned shift;
        for (shift = 39; shift > 12; shift -= 9) {
            uint64_t slot = table[(va >> shift) & 511];
            if (!slot) break;
            table = (void *)(slot & ADDRESS_MASK);
        }
        if (shift == 12) {
            uint64_t *slot = &table[(va >> 12) & 511];
            void **page = (void **)(*slot & ADDRESS_MASK);
            if (page) release_frame(page);
            active->data_bytes-=data_charge(va,*slot);
            *slot = 0;
            __asm__ volatile("invlpg (%0)" :: "r"(va) : "memory");
        }
        va = ((va >> shift) + 1) << shift;
    }
}

long unmap(uintptr_t start, size_t len)
{
    if (start % PAGE || !len || start < MMAP_BASE || start >= STACK_TOP - STACK_SIZE ||
        len > STACK_TOP - STACK_SIZE - start) return -22;
    uintptr_t end = start + ((len + PAGE - 1) & ~(size_t)(PAGE-1));
    for (unsigned i = 0; i < region_count;) {
        struct region r = regions[i];
        if (end <= r.begin) break;
        if (start >= r.end) { ++i; continue; }
        if (start > r.begin && end < r.end) {
            if (region_count == sizeof regions / sizeof regions[0]) return -12;
            regions[i].end = start;
            insert_region(end, r.end);
            break;
        }
        if (start > r.begin) { regions[i++].end = start; continue; }
        if (end < r.end) { regions[i].begin = end; break; }
        for (unsigned j = i+1; j < region_count; ++j) regions[j-1] = regions[j];
        --region_count;
    }
    discard_pages(start, end);
    return 0;
}
long mmap_user(uintptr_t hint, size_t len, unsigned prot, unsigned flags, const struct disk_file *file, struct memory_file *ram, int read_only, uint64_t offset)
{
    int fixed = flags & 16, anon = flags & 32;
    unsigned sharing = flags & 3;
    if (anon) { ram = 0; file = 0; read_only = 0; }
    if (ram && (memfile_seals(ram) & 24)) read_only = 1;
    if (sharing == 1 && (prot & 2) && read_only) return -13;
    if (ram && (offset >= memfile_size(ram) || len > memfile_size(ram) - offset)) return -22;
    if ((sharing != 1 && sharing != 2) || !len || len > STACK_TOP - STACK_SIZE - MMAP_BASE ||
        offset % PAGE || (prot & ~7u) || ((prot & 6)==6 && (!anon || sharing!=2))) return -22;
    size_t bytes = (len + PAGE - 1) & ~(size_t)(PAGE - 1);
    uintptr_t va = hint;
    if (!fixed) {
        va = (hint >= MMAP_BASE && hint < STACK_TOP - STACK_SIZE && !(hint % PAGE)) ? gap(hint, bytes) : 0;
        if (!va) va = gap(MMAP_BASE, bytes);
    }
    if (va < MMAP_BASE || va % PAGE || va >= STACK_TOP - STACK_SIZE ||
        bytes > STACK_TOP - STACK_SIZE - va) return -12;
    if (sharing==2 && (prot&2) && !data_fits(bytes)) {
        uint64_t growth=bytes;
        if (fixed) for (size_t i=0; i<bytes; i+=PAGE) {
            uint64_t *slot=pte(va+i,0);
            if (slot) growth-=data_charge(va+i,*slot);
        }
        if (!data_fits(growth)) return -12;
    }
    if (!anon && !file && !ram) return -9;
    if (anon && !prot && sharing == 2) {
        if (!insert_region(va, va + bytes)) return -12;
        if (fixed) discard_pages(va, va + bytes);
        return va;
    }
    /* Stage replacements before changing any live PTE. A failed MAP_FIXED
     * must leave the existing mapping and its frame references intact. */
    struct pending { struct pending *next; size_t count; uint64_t entries[510]; };
    struct pending *head = 0, *tail = 0;
    long error = -12;
    for (size_t i = 0; i < bytes; i += PAGE) {
        uint64_t *slot = pte(va + i, 1);
        if (!slot || (!fixed && *slot)) goto finish;
        if (!tail || tail->count == 510) {
            struct pending *chunk = alloc_frame();
            if (!chunk) goto finish;
            if (tail) tail->next = chunk;
            else head = chunk;
            tail = chunk;
        }
        if ((prot&6)==6) {
            tail->entries[tail->count++]=JIT|ANONYMOUS;
            continue;
        }
        if (anon && sharing==2 && (flags&0x4000)) { // MAP_NORESERVE
            tail->entries[tail->count++]=DEMAND_ZERO|ANONYMOUS|4|(prot&2)|((prot&4) ? 0 : NX);
            continue;
        }
        uint8_t *shared = 0;
        if (ram) {
            shared = memfile_page(ram, (offset+i) / PAGE);
            if (!shared) goto finish;
        }
        uint8_t *page;
        if (shared && sharing == 1) {
            page = shared;
            retain_frame(page);
        } else {
            page = alloc_frame();
            if (!page) goto finish;
            if (shared) for (size_t j = 0; j < PAGE; ++j) page[j] = shared[j];
        }
        uint64_t flags = 4 | (prot ? 1 : 0) | (prot & 2) | ((prot & 4) ? 0 : NX);
        if (sharing == 1) flags |= SHARED;
        if (sharing == 1 && read_only) flags |= READONLY_SHARED;
        if (anon) flags |= ANONYMOUS;
        tail->entries[tail->count++] = (uintptr_t)page | flags;
        if (!anon && file && offset < file->size && i < file->size - offset) {
            size_t n = file->size - offset - i;
            if (n > PAGE) n = PAGE;
            if (!read_file(*file, offset + i, page, n)) { error = -5; goto finish; }
        }
    }
    if (insert_region(va, va + bytes)) error = 0;
finish:
    for (uintptr_t addr = va; head;) {
        for (size_t i = 0; i < head->count; ++i, addr += PAGE) {
            uint64_t entry = head->entries[i];
            if (error) {
                if (entry&ADDRESS_MASK) release_frame((void *)(entry&ADDRESS_MASK));
            } else {
                uint64_t *slot = pte(addr, 0);
                if (*slot & ADDRESS_MASK) release_frame((void *)(*slot & ADDRESS_MASK));
                active->data_bytes-=data_charge(addr,*slot);
                active->data_bytes+=data_charge(addr,entry);
                *slot = entry;
                __asm__ volatile("invlpg (%0)" :: "r"(addr) : "memory");
            }
        }
        struct pending *next = head->next;
        release_frame(head);
        head = next;
    }
    return error ? error : (long)va;
}

long protect(uintptr_t address, size_t len, unsigned prot)
{
    if (address % PAGE || !user_range(address,len) ||
        len > USER_LIMIT - address || prot > 7) return -22;
    if ((prot&2) && !data_fits((len+PAGE-1)&~(uint64_t)(PAGE-1))) {
        uint64_t growth=0;
        for (size_t i=0; i<len; i+=PAGE) {
            uint64_t *slot=pte(address+i,0), entry=slot ? *slot : 0;
            growth+=data_charge(address+i,entry|2)-data_charge(address+i,entry);
        }
        if (!data_fits(growth)) return -12;
    }
    for (size_t i = 0; i < len; i += PAGE) {
        uint64_t *slot = pte(address + i, 0);
        if ((prot&6)==6) {
            if ((!slot || !*slot) && !covers(address+i,PAGE)) return -12;
            if (!slot) slot=pte(address+i,1);
            if (!slot) return -12;
            if (*slot && (!(*slot&ANONYMOUS) || (*slot&SHARED))) return -13;
            active->data_bytes+=PAGE-data_charge(address+i,*slot);
            *slot=(*slot&(ADDRESS_MASK|1|4)) | JIT | ANONYMOUS | NX;
            __asm__ volatile("invlpg (%0)" :: "r"(address+i) : "memory");
            continue;
        }
        if (slot && (*slot&DEMAND_ZERO)) {
            uint64_t previous=*slot;
            *slot=DEMAND_ZERO|ANONYMOUS|(prot ? 4 : 0)|(prot&2)|((prot&4) ? 0 : NX);
            active->data_bytes+=data_charge(address+i,*slot)-data_charge(address+i,previous);
            continue;
        }
        if (slot && (*slot&JIT) && !(*slot&ADDRESS_MASK)) {
            active->data_bytes-=PAGE;
            *slot=0;
        }
        if (!slot || !*slot) {
            if (!covers(address + i, PAGE)) return -12;
            if (!prot) continue;
            slot = pte(address + i, 1);
            void *page = frames(PAGE);
            if (!slot || !page) return -12;
            *slot = (uintptr_t)page | ANONYMOUS;
        }
        if ((*slot & READONLY_SHARED) && (prot & 2)) return -13;
        if ((prot & 2) && !(*slot & SHARED) &&
            frame_references((void *)(*slot & ADDRESS_MASK)) > 1) {
            uint8_t *old = (void *)(*slot & ADDRESS_MASK), *copy = alloc_frame();
            if (!copy) return -12;
            for (size_t j = 0; j < PAGE; ++j) copy[j] = old[j];
            release_frame(old);
            *slot = (*slot & ~ADDRESS_MASK) | (uintptr_t)copy;
        }
        active->data_bytes-=data_charge(address+i,*slot);
        active->data_bytes+=data_charge(address+i,(*slot & ~(2ul|JIT)) | (prot & 2));
        *slot = (*slot & (ADDRESS_MASK | ANONYMOUS | READONLY_SHARED | SHARED)) | 4 | (prot ? 1 : 0) | (prot & 2) | ((prot & 4) ? 0 : NX);
        __asm__ volatile("invlpg (%0)" :: "r"(address + i) : "memory");
    }
    return 0;
}


/* Shared futexes can be mapped at different virtual addresses in each process. */
uintptr_t shared_futex_key(uintptr_t address)
{
    uint64_t *slot = pte(address, 0);
    if (!slot || !(*slot & SHARED)) return 0;
    return (*slot & ADDRESS_MASK) + (address % PAGE);
}

long advise(uintptr_t address, size_t len, unsigned advice)
{
    if (address % PAGE || address < MMAP_BASE || address >= STACK_TOP - STACK_SIZE ||
        len > STACK_TOP - STACK_SIZE - address) return -22;
    if (!len) return 0;
    if (!covers(address, len)) return -12;
    if (advice <= 3 || advice == 8 || advice == 14 || advice == 15) return 0;
    if (advice != 4) return -22;
    for (size_t i = 0; i < len; i += PAGE) {
        uint64_t *slot = pte(address + i, 0);
        if (!slot || !*slot) continue;
        if (!(*slot & ANONYMOUS)) return -22;
        uint8_t *page = (void *)(*slot & ADDRESS_MASK);
        if (!page) continue;
        if (!(*slot & SHARED) && frame_references(page) > 1) {
            void *zero = alloc_frame();
            if (!zero) return -12;
            *slot = (*slot & ~ADDRESS_MASK) | (uintptr_t)zero;
            __asm__ volatile("invlpg (%0)" :: "r"(address + i) : "memory");
            release_frame(page);
        } else {
            for (size_t n = 0; n < PAGE; ++n) page[n] = 0;
        }
    }
    return 0;
}

struct maps_snapshot {
    struct memory_file *file;
    uintptr_t begin,end;
    unsigned prot;
};

static char *hex_address(char *text,uintptr_t value)
{
    char digits[16];
    unsigned count=0;
    do { digits[count++]="0123456789abcdef"[value&15]; value>>=4; } while (value);
    while (count) *text++=digits[--count];
    return text;
}

static int emit_map(struct maps_snapshot *m)
{
    if (m->begin==m->end) return 1;
    char line[100],*p=hex_address(line,m->begin);
    *p++='-'; p=hex_address(p,m->end); *p++=' ';
    *p++=(m->prot&1) ? 'r' : '-'; *p++=(m->prot&2) ? 'w' : '-';
    *p++=(m->prot&4) ? 'x' : '-'; *p++=(m->prot&8) ? 's' : 'p';
    const char *suffix=m->end==STACK_TOP ? " 00000000 00:00 0 [stack]\n" : " 00000000 00:00 0\n";
    while (*suffix) *p++=*suffix++;
    for (size_t i=0;i<(size_t)(p-line);) {
        size_t pos=memfile_size(m->file), n=PAGE-pos%PAGE;
        if (n>(size_t)(p-line)-i) n=p-line-i;
        uint8_t *page;
        if (memfile_write_page(m->file,pos+n,&page)) return 0;
        for (size_t j=0;j<n;++j) page[pos%PAGE+j]=line[i+j];
        i+=n;
    }
    return 1;
}

// Walk only user page tables. Coalesce adjacent pages with matching access.
static int list_maps(struct maps_snapshot *m,const uint64_t *table,unsigned shift,uintptr_t base)
{
    for (unsigned i=0;i<(shift==39 ? 256u : 512u);++i) {
        uint64_t entry=table[i];
        if (!entry) continue;
        uintptr_t va=base+((uintptr_t)i<<shift);
        if (shift>12) {
            if ((entry&4) && !list_maps(m,(void *)(entry&ADDRESS_MASK),shift-9,va)) return 0;
        } else {
            unsigned prot=0;
            if ((entry&1) || ((entry&DEMAND_ZERO) && (entry&4)))
                prot=1|(entry&2)|(entry&NX ? 0 : 4);
            if (entry&SHARED) prot|=8;
            if (m->end!=va || m->prot!=prot) {
                if (!emit_map(m)) return 0;
                m->begin=va; m->prot=prot;
            }
            m->end=va+PAGE;
        }
    }
    return 1;
}

struct memory_file *process_maps(void)
{
    struct maps_snapshot snapshot={.file=memfile_new(0)};
    if (snapshot.file && (!list_maps(&snapshot,root,39,0) || !emit_map(&snapshot))) {
        memfile_put(snapshot.file);
        return 0;
    }
    return snapshot.file;
}

void init_memory(const struct solo5_start_info *si)
{
    heap_base = (si->heap_start + PAGE - 1) & ~(uintptr_t)(PAGE - 1);
    references = (void *)heap_base;
    size_t entries = si->heap_size / PAGE;
    for (size_t i = 0; i < entries; ++i) references[i] = 0;
    next_frame = (heap_base + entries * sizeof(*references) + PAGE - 1) & ~(uintptr_t)(PAGE - 1);
    pool_start = next_frame;
    frame_limit = si->heap_start + si->heap_size - 2 * STACK_SIZE;
}

int activate_process(void)
{
    if ((uintptr_t)_stext==FIXED_END && !(root[0]&4) && !setup_low_window(active)) return 1;
    return activate_user_root(root);
}

struct address_space *initial_address_space(void) { return &initial; }

static void release_branch(uint64_t *table, unsigned levels)
{
    for (unsigned i = 0; i < 512; ++i) {
        void *page = (void *)(table[i] & ADDRESS_MASK);
        if (!page) continue;
        if (levels > 1) release_branch(page, levels - 1);
        release_frame(page);
    }
}

void release_address_space(struct address_space *s)
{
    if (s == active) solo5_abort();
    if (s->pml4[0]&4) {
        uint64_t *pdpt=(void *)(s->pml4[0]&ADDRESS_MASK);
        uint64_t *pd=(void *)(pdpt[0]&ADDRESS_MASK);
        pd[0]=0; // exclude the borrowed supervisor mappings
        for (unsigned i=LOW_USER_PDES;i<512;++i) pd[i]=0;
        release_branch(pd,2);
        release_frame(pd);
        release_frame(pdpt);
        s->pml4[0]=0;
    }
    for (unsigned i=USER_TEXT>>39; i<USER_LIMIT>>39; ++i) {
        uint64_t *branch=(void *)(s->pml4[i]&ADDRESS_MASK);
        if (!branch) continue;
        release_branch(branch,3);
        release_frame(branch);
        s->pml4[i]=0;
    }
    if (s==&initial) { s->count=0; s->data_bytes=0; return; }
    release_frame(s->pml4);
    for (size_t off = 0; off < sizeof(*s); off += PAGE) release_frame((uint8_t *)s + off);
}

static int clone_branch(uint64_t *dest, const uint64_t *src, unsigned levels)
{
    for (unsigned i = 0; i < 512; ++i) {
        uint64_t v = src[i];
        uint8_t *page = (void *)(v & ADDRESS_MASK);
        if (!page) { if (levels==1) dest[i]=v; continue; }
        if (levels == 1 && (!(v & 2) || (v & SHARED))) {
            retain_frame(page);
            dest[i] = v;
            continue;
        }
        uint8_t *copy = alloc_frame();
        if (!copy) return 0;
        dest[i] = (v & ~ADDRESS_MASK) | (uintptr_t)copy;
        if (levels == 1) {
            for (size_t j = 0; j < PAGE; ++j) copy[j] = page[j];
        } else if (!clone_branch((void *)copy, (void *)page, levels - 1)) return 0;
    }
    return 1;
}

struct address_space *new_address_space(void)
{
    size_t bytes = (sizeof(*active) + PAGE - 1) & ~(size_t)(PAGE - 1);
    struct address_space *child = frames(bytes);
    if (!child) return 0;
    child->pml4 = alloc_frame();
    if (!child->pml4) {
        for (size_t i = 0; i < bytes; i += PAGE) release_frame((uint8_t *)child+i);
        return 0;
    }
    if (root[0]&4) {
        if (!setup_low_window(child)) { release_address_space(child); return 0; }
    } else child->pml4[0] = root[0];
    return child;
}

struct address_space *fork_address_space(void)
{
    struct address_space *child = new_address_space();
    if (!child) return 0;
    if (root[0]&4) {
        uint64_t *from=(void *)(root[0]&ADDRESS_MASK), *to=(void *)(child->pml4[0]&ADDRESS_MASK);
        uint64_t *src=(void *)(from[0]&ADDRESS_MASK), *dest=(void *)(to[0]&ADDRESS_MASK);
        for (unsigned i=1;i<LOW_USER_PDES;++i) if (src[i]) {
            uint64_t *pt=alloc_frame();
            if (!pt) { release_address_space(child); return 0; }
            dest[i]=(uintptr_t)pt|7;
            if (!clone_branch(pt,(void *)(src[i]&ADDRESS_MASK),1)) { release_address_space(child); return 0; }
        }
    }
    for (unsigned i=USER_TEXT>>39; i<USER_LIMIT>>39; ++i) {
        if (!root[i]) continue;
        uint64_t *branch=alloc_frame();
        if (!branch) { release_address_space(child); return 0; }
        child->pml4[i]=(uintptr_t)branch|7;
        if (!clone_branch(branch,(void *)(root[i]&ADDRESS_MASK),3)) {
            release_address_space(child);
            return 0;
        }
    }
    child->data_bytes=active->data_bytes;
    child->count = active->count;
    for (unsigned i = 0; i < child->count; ++i) child->areas[i] = active->areas[i];
    return child;
}

void switch_address_space(struct address_space *s)
{
    active = s;
    __asm__ volatile("mov %0,%%cr3" :: "r"(s->pml4) : "memory");
}
