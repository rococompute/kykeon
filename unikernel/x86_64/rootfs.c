#include "process.h"

/* Read the immutable USTAR disk used by unikernel-browser. */
static solo5_handle_t disk;
static struct solo5_block_info info;
static uint8_t sector[4096];

static struct fs_node *nodes;
static int index_archive(void);
static int mount_cpu_files(void);

int mount_rootfs(void)
{
    return solo5_block_acquire("rootfs", &disk, &info) == SOLO5_R_OK &&
           info.block_size >= 512 && info.block_size <= sizeof sector &&
           (info.block_size & (info.block_size - 1)) == 0 && index_archive() && mount_cpu_files();
}

int read_file(struct disk_file file, uint64_t offset, void *out, size_t size)
{
    if (file.offset > info.capacity || file.size > info.capacity - file.offset ||
        offset > file.size || size > file.size - offset) return 0;
    uint8_t *p = out;
    offset += file.offset;
    while (size) {
        size_t skip = offset % info.block_size;
        size_t n = info.block_size - skip;
        if (n > size) n = size;
        uint8_t *buf = n == info.block_size ? p : sector;
        if (solo5_block_read(disk, offset - skip, buf, info.block_size) != SOLO5_R_OK) return 0;
        if (buf == sector)
            for (size_t i = 0; i < n; ++i) p[i] = sector[skip + i];
        p += n;
        offset += n;
        size -= n;
    }
    return 1;
}

/* Prime's Python distribution contains thousands of modules. Keep directory
 * iteration order independent from the index used for absolute lookups. */
static struct fs_node *by_path[4096];

static unsigned path_bucket(const char *path)
{
    uint32_t hash = 2166136261u;
    while (*path) hash = (hash ^ (unsigned char)*path++) * 16777619u;
    return hash % (sizeof by_path / sizeof *by_path);
}

static void index_path(struct fs_node *node)
{
    struct fs_node **bucket = &by_path[path_bucket(node->path)];
    node->next_in_bucket = *bucket;
    *bucket = node;
}

static void unindex_path(struct fs_node *node)
{
    struct fs_node **link = &by_path[path_bucket(node->path)];
    while (*link && *link != node) link = &(*link)->next_in_bucket;
    if (*link) *link = node->next_in_bucket;
}

struct fs_node *fs_lookup(const char *path)
{
    for (struct fs_node *n = by_path[path_bucket(path)]; n; n = n->next_in_bucket)
        if (string_equal(n->path, path)) return n;
    return 0;
}

static void insert(struct fs_node *node)
{
    static unsigned next_inode = 1;
    node->ino = next_inode++;
    node->managed = 1;
    index_path(node);
    node->next = nodes;
    nodes = node;
}

static int octal(const char *s, size_t len, uint64_t *out)
{
    *out = 0;
    size_t i = 0;
    while (i < len && s[i] == ' ') ++i;
    for (; i < len && s[i] && s[i] != ' '; ++i) {
        if (s[i] < '0' || s[i] > '7') return 0;
        *out = *out * 8 + (s[i] - '0');
    }
    return 1;
}

static int index_archive(void)
{
    struct disk_file archive = {0, info.capacity};
    char h[512];
    for (uint64_t off = 0; read_file(archive, off, h, sizeof h);) {
        if (!h[0]) return 1;
        uint64_t size, mode, uid, gid;
        if (!octal(h+124,12,&size) || !octal(h+100,8,&mode) ||
            !octal(h+108,8,&uid) || !octal(h+116,8,&gid)) return 0;
        off += sizeof h;
        if (size > info.capacity - off) return 0;
        if (h[156] == '5' || h[156] == '2' || h[156] == '0' || !h[156]) {
            struct fs_node *node = alloc_frame();
            if (!node) return 0;
            size_t n = 0;
            node->path[n++] = '/';
            for (size_t i = 0; i < 155 && h[345+i]; ++i) node->path[n++] = h[345+i];
            if (n > 1) node->path[n++] = '/';
            size_t start = h[0] == '.' && h[1] == '/' ? 2 : 0;
            for (size_t i = start; i < 100 && h[i]; ++i) node->path[n++] = h[i];
            while (n > 1 && node->path[n-1] == '/') --n;
            node->path[n] = 0;
            if (h[156]=='2') {
                size_t i=0;
                for (; i<100 && h[157+i]; ++i) node->target[i]=h[157+i];
                node->target[i]=0;
            }
            node->mode = (h[156] == '5' ? 0040000 : h[156]=='2' ? 0120000 : 0100000) | (mode & 07777);
            node->uid = uid;
            node->gid = gid;
            node->disk = (struct disk_file){off,size};
            insert(node);
        }
        off += (size + 511) & ~(uint64_t)511;
    }
    return 0;
}

int find_file(const char *path, struct disk_file *file)
{
    struct fs_node *n = fs_lookup(path);
    if (!n || n->ram || (n->mode & 0170000) != 0100000) return 0;
    *file = n->disk;
    return 1;
}

unsigned fs_permissions(const struct fs_node *n)
{
    return (n->mode >> (n->uid == 1000 ? 6 : n->gid == 1000 ? 3 : 0)) & 7;
}

int fs_create(const char *path, unsigned mode, struct fs_node **out)
{
    if (fs_lookup(path)) return -17;
    char parent[512];
    size_t end = 0, split = 0;
    for (; path[end]; ++end) {
        if (end >= sizeof parent-1) return -36;
        parent[end] = path[end];
        if (path[end] == '/') split = end;
    }
    parent[split ? split : 1] = 0;
    struct fs_node *dir = fs_lookup(parent);
    if (!dir) return -2;
    if ((dir->mode & 0170000) != 0040000) return -20;
    if ((fs_permissions(dir) & 3) != 3) return -13;
    struct fs_node *node = alloc_frame();
    if (!node) return -12;
    if ((mode & 0170000) == 0100000) {
        node->ram = memfile_new(0);
        if (!node->ram) { release_frame(node); return -12; }
    }
    for (size_t i = 0; i <= end; ++i) node->path[i] = path[i];
    node->mode = mode;
    uint64_t now = solo5_clock_wall();
    for (unsigned i=0; i<6; i+=2) {
        node->times[i] = now / 1000000000;
        node->times[i+1] = now % 1000000000;
    }
    node->uid = node->gid = 1000;
    insert(node);
    *out = node;
    return 0;
}

void fs_hold(struct fs_node *node)
{
    if (node && node->managed) retain_frame(node);
}

void fs_drop(struct fs_node *node)
{
    if (!node || !node->managed) return;
    if (frame_references(node)==1 && node->ram) memfile_put(node->ram);
    release_frame(node);
}

struct fs_node *fs_next_child(const struct fs_node *dir, unsigned after, const char **name)
{
    struct fs_node *found=0;
    for (struct fs_node *n=nodes; n; n=n->next) {
        if (n->ino<=after || (found && found->ino<=n->ino)) continue;
        size_t i=0;
        while (dir->path[i] && n->path[i]==dir->path[i]) ++i;
        if (dir->path[i]) continue;
        if (i!=1 && n->path[i++]!='/') continue;
        const char *child=n->path+i;
        if (!*child) continue;
        while (n->path[i] && n->path[i]!='/') ++i;
        if (!n->path[i]) { found=n; *name=child; }
    }
    return found;
}

static struct fs_node *parent_node(const char *path)
{
    char parent[512];
    size_t split=0;
    for (size_t i=0; path[i]; ++i) {
        parent[i]=path[i];
        if (path[i]=='/') split=i;
    }
    parent[split ? split : 1]=0;
    return fs_lookup(parent);
}

static int may_remove(struct fs_node *dir, struct fs_node *node)
{
    if (!dir || (fs_permissions(dir)&3)!=3) return -13;
    if ((dir->mode&01000) && dir->uid!=1000 && node->uid!=1000) return -1;
    return 0;
}

int fs_unlink(struct fs_node *node, int remove_dir)
{
    if (!node) return -2;
    int is_dir=(node->mode & 0170000)==0040000;
    if (is_dir!=remove_dir) return is_dir ? -21 : -20;
    if (is_dir) {
        if (node->path[1]==0) return -16;
        const char *name;
        if (fs_next_child(node,0,&name)) return -39;
    }
    int perm=may_remove(parent_node(node->path),node);
    if (perm) return perm;
    for (struct fs_node **link=&nodes; *link; link=&(*link)->next) {
        if (*link!=node) continue;
        unindex_path(node);
        *link=node->next;
        fs_drop(node);
        return 0;
    }
    return -2;
}

/* The browser topology probe sees the same single CPU as the Solo5 guest. */
int system_node(const char *path, const char *contents)
{
    if (fs_lookup(path)) return 1;
    struct fs_node *node=alloc_frame();
    if (!node) return 0;
    size_t n=0;
    do { node->path[n]=path[n]; } while (path[n++]);
    node->mode=contents ? 0100444 : 0040555;
    if (contents) {
        size_t len=0;
        while (contents[len]) ++len;
        node->ram=memfile_new(0);
        uint8_t *page;
        if (!node->ram || memfile_write_page(node->ram,len,&page)) {
            if (node->ram) memfile_put(node->ram);
            release_frame(node);
            return 0;
        }
        for (size_t i=0; i<len; ++i) page[i]=contents[i];
    }
    insert(node);
    return 1;
}

static void cpu_words(unsigned leaf, unsigned out[4])
{
    __asm__ volatile("cpuid" : "=a"(out[0]), "=b"(out[1]), "=c"(out[2]), "=d"(out[3])
                     : "a"(leaf), "c"(0));
}

static char *append_string(char *dest,const char *s)
{
    while (*s) *dest++=*s++;
    return dest;
}

static char *append_unsigned(char *dest,unsigned n)
{
    char buf[10];
    unsigned used=0;
    do { buf[used++]='0'+n%10; n/=10; } while(n);
    while (used) *dest++=buf[--used];
    return dest;
}

static int mount_cpu_files(void)
{
    const char *dirs[]={"/sys","/sys/devices","/sys/devices/system","/sys/devices/system/cpu",
        "/sys/devices/system/cpu/cpu0","/sys/devices/system/cpu/cpu0/topology"};
    for (unsigned i=0; i<sizeof dirs/sizeof *dirs; ++i)
        if (!system_node(dirs[i],0)) return 0;
    const char *zero[]={"/sys/devices/system/cpu/present","/sys/devices/system/cpu/possible",
        "/sys/devices/system/cpu/online","/sys/devices/system/cpu/cpu0/topology/core_id",
        "/sys/devices/system/cpu/cpu0/topology/physical_package_id",
        "/sys/devices/system/cpu/cpu0/topology/thread_siblings_list",
        "/sys/devices/system/cpu/cpu0/topology/core_siblings_list"};
    for (unsigned i=0; i<sizeof zero/sizeof *zero; ++i)
        if (!system_node(zero[i],"0\n")) return 0;
    unsigned cpu[4];
    cpu_words(0,cpu);
    union { unsigned words[4]; char text[16]; } vendor={{cpu[1],cpu[3],cpu[2],0}};
    cpu_words(1,cpu);
    unsigned sig=cpu[0], family=(sig>>8)&15, model=(sig>>4)&15;
    if (family==6 || family==15) model|=(sig>>12)&0xf0;
    if (family==15) family+=(sig>>20)&255;
    char info[512], *dst=append_string(info,"processor\t: 0\nvendor_id\t: ");
    dst=append_string(dst,vendor.text);
    dst=append_unsigned(append_string(dst,"\ncpu family\t: "),family);
    dst=append_unsigned(append_string(dst,"\nmodel\t\t: "),model);
    dst=append_unsigned(append_string(dst,"\nstepping\t: "),sig&15);
    dst=append_string(dst,"\nphysical id\t: 0\ncore id\t\t: 0\ncpu cores\t: 1\nsiblings\t: 1\nflags\t\t:");
    static const struct { unsigned reg, bit; const char *name; } features[]={
        {3,0," fpu"},{3,23," mmx"},{3,25," sse"},{3,26," sse2"},{2,0," pni"},
        {2,9," ssse3"},{2,19," sse4_1"},{2,20," sse4_2"},{2,23," popcnt"},{2,25," aes"}
    };
    for (unsigned i=0; i<sizeof features/sizeof *features; ++i)
        if (cpu[features[i].reg]&(1u<<features[i].bit)) dst=append_string(dst,features[i].name);
    *dst++='\n'; *dst=0;
    return system_node("/proc/cpuinfo",info);
}

static int is_descendant(const char *path,const char *dir,size_t len)
{
    for (size_t i=0; i<len; ++i) if (path[i]!=dir[i]) return 0;
    return path[len]=='/';
}

int fs_rename(const char *from, const char *to, unsigned flags)
{
    if (flags & ~1u) return -95;
    struct fs_node *src=fs_lookup(from), *dst=fs_lookup(to);
    if (!src) return -2;
    if (from[1]==0 || to[1]==0) return -16;
    if (dst && flags) return -17;
    if (dst==src) return 0;
    struct fs_node *parent=parent_node(to);
    if (!parent) return -2;
    if ((parent->mode&0170000)!=0040000) return -20;
    if ((fs_permissions(parent)&3)!=3) return -13;
    int err=may_remove(parent_node(from),src);
    if (err) return err;
    size_t oldlen=0, newlen=0;
    while (from[oldlen]) ++oldlen;
    while (to[newlen]) ++newlen;
    int dir=(src->mode&0170000)==0040000;
    if (dir && is_descendant(to,from,oldlen)) return -22;
    if (dir)
        for (struct fs_node *n=nodes; n; n=n->next) {
            if (!is_descendant(n->path,from,oldlen)) continue;
            size_t len=oldlen;
            while (n->path[len]) ++len;
            if (newlen+len-oldlen>=sizeof n->path) return -36;
        }
    if (dst) {
        err=fs_unlink(dst,dir);
        if (err) return err;
    }
    for (struct fs_node *n=nodes; n; n=n->next) {
        if (n!=src && (!dir || !is_descendant(n->path,from,oldlen))) continue;
        char name[512];
        size_t i=0;
        while (i<newlen) { name[i]=to[i]; ++i; }
        size_t j=oldlen;
        do { name[i++]=n->path[j]; } while (n->path[j++]);
        unindex_path(n);
        for (j=0; j<i; ++j) n->path[j]=name[j];
        index_path(n);
    }
    return 0;
}
