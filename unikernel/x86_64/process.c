#include "process.h"
#include "task.h"
#ifdef KYKEON_NETWORK
#include "net/socket.h"
#endif
#define LOADER "/lib64/ld-linux-x86-64.so.2"

struct elf_header {
    uint8_t ident[16];
    uint16_t type, machine;
    uint32_t version;
    uint64_t entry, phoff, shoff;
    uint32_t flags;
    uint16_t ehsize, phentsize, phnum, shentsize, shnum, shstrndx;
};
struct program_header {
    uint32_t type, flags;
    uint64_t offset, vaddr, paddr, filesz, memsz, align;
};
struct executable {
    uintptr_t entry, phdr;
    unsigned phnum;
    char interpreter[128];
};
_Static_assert(sizeof(struct elf_header) == 64 && sizeof(struct program_header) == 56, "ELF64");

int string_equal(const char *a, const char *b)
{
    while (*a && *a == *b) { ++a; ++b; }
    return *a == *b;
}

void guest_log(const char *s)
{
    size_t n = 0;
    while (s[n]) ++n;
    solo5_console_write(s, n);
}

void log_number(uint64_t value)
{
    char s[20];
    unsigned n = sizeof s;
    do { s[--n] = '0' + value % 10; } while ((value /= 10));
    solo5_console_write(s + n, sizeof s - n);
}

static int load(const char *path, uintptr_t base, struct executable *image)
{
    struct disk_file file;
    struct elf_header h;
    if (!find_file(path, &file) || !read_file(file, 0, &h, sizeof h) ||
        h.ident[0] != 127 || h.ident[1] != 'E' || h.ident[2] != 'L' || h.ident[3] != 'F' ||
        h.ident[4] != 2 || h.ident[5] != 1 || h.ident[6] != 1 || h.version != 1 ||
        h.machine != 62 || (h.type != 3 && h.type != 2) || h.phentsize != sizeof(struct program_header) ||
        h.phnum == 0 || h.phnum > 128 || h.phoff > file.size ||
        h.phnum * h.phentsize > file.size - h.phoff) return 0;
    if (h.type==2) base=0;
    image->phnum = h.phnum;
    for (unsigned i = 0; i < h.phnum; ++i) {
        struct program_header p;
        if (!read_file(file, h.phoff + i * sizeof p, &p, sizeof p)) return 0;
        if (p.type == 3) { /* PT_INTERP */
            if (p.filesz < 2 || p.filesz > sizeof image->interpreter ||
                !read_file(file, p.offset, image->interpreter, p.filesz) ||
                image->interpreter[p.filesz - 1] || image->interpreter[0] != '/') return 0;
        }
        if (p.type != 1 || !p.memsz) continue;
        if (p.vaddr >= USER_LIMIT - base || p.filesz > p.memsz ||
            p.offset > file.size || p.filesz > file.size - p.offset ||
            (p.vaddr % PAGE) != (p.offset % PAGE)) return 0;
        uintptr_t va = base + p.vaddr;
        if (!map_elf_segment(file,p.offset,p.filesz,va,p.memsz,p.flags & 2,p.flags & 1)) return 0;
        if ((p.flags & 1) && h.entry >= p.vaddr && h.entry - p.vaddr < p.filesz)
            image->entry = base + h.entry;
        if (h.phoff >= p.offset && h.phoff - p.offset < p.filesz &&
            h.phnum * h.phentsize <= p.filesz - (h.phoff - p.offset))
            image->phdr = va + (h.phoff - p.offset);
    }
    return image->phdr && image->entry;
}

int random_word_pair(uint8_t *p)
{
    if (solo5_random(p, 16) == SOLO5_R_OK) return 1;
    uint32_t a, b, c, d;
    __asm__ volatile("cpuid" : "=a"(a), "=b"(b), "=c"(c), "=d"(d) : "a"(1), "c"(0));
    if (!(c & (1u << 30))) return 0;
    for (int i = 0; i < 2; ++i) {
        uint64_t word;
        unsigned char ok = 0;
        for (int attempt = 0; attempt < 10 && !ok; ++attempt)
            __asm__ volatile("rdrand %0; setc %1" : "=r"(word), "=qm"(ok) :: "cc");
        if (!ok) return 0;
        ((uint64_t *)p)[i] = word;
    }
    return 1;
}

static uintptr_t stack_string(uint8_t *stack, size_t *offset, const char *s)
{
    size_t len = 1;
    while (s[len - 1]) ++len;
    if (len > *offset) return 0;
    *offset -= len;
    for (size_t i = 0; i < len; ++i) stack[*offset + i] = s[i];
    return STACK_TOP - STACK_SIZE + *offset;
}

int load_program(const char *path, const char *const *argv, unsigned argc,
                 const char *const *envp, unsigned envc, uintptr_t *ip, uintptr_t *sp)
{
    struct executable main = {0}, interp = {0};
    if (!load(path, USER_TEXT, &main)) { guest_log("Cannot map executable\n"); return -8; }
    if (main.interpreter[0] && (!load(main.interpreter, INTERP_BASE, &interp) || interp.interpreter[0])) {
        guest_log("Cannot map ELF interpreter\n"); return -8;
    }
    uint8_t *stack = map_segment(STACK_TOP - STACK_SIZE, STACK_SIZE, 1, 0);
    if (!stack) return -12;
    size_t off = STACK_SIZE - 16;
    if (!random_word_pair(stack + off)) return -8;
    uintptr_t arg0 = stack_string(stack, &off, path);
    uintptr_t args[515];
    if (argc > 255 || envc > 255) return -7;
    size_t nargs = 0;
    args[nargs++] = argc;
    for (unsigned i = 0; i < argc; ++i) {
        uintptr_t word = stack_string(stack, &off, argv[i]);
        if (!word) return -7;
        args[nargs++] = word;
    }
    args[nargs++] = 0;
    for (unsigned i = 0; i < envc; ++i) {
        uintptr_t word = stack_string(stack, &off, envp[i]);
        if (!word) return -7;
        args[nargs++] = word;
    }
    args[nargs++] = 0;
    uint64_t aux[] = {
        3, main.phdr, 4, sizeof(struct program_header), 5, main.phnum,
        6, PAGE, 7, interp.entry ? INTERP_BASE : 0, 9, main.entry,
        11, 1000, 12, 1000, 13, 1000, 14, 1000,
        17, 100, 23, 0, 25, STACK_TOP - 16, 31, arg0, 0, 0};
    if (off < nargs * 8 + sizeof aux + 15) return -7;
    off = (off - nargs * 8 - sizeof aux) & ~(size_t)15;
    uint64_t *words = (uint64_t *)(stack + off);
    for (size_t i = 0; i < nargs; ++i) words[i] = args[i];
    for (size_t i = 0; i < sizeof aux / 8; ++i) words[nargs + i] = aux[i];
    *ip = interp.entry ? interp.entry : main.entry;
    *sp = STACK_TOP - STACK_SIZE + off;
    return 0;
}

// The root disk carries argv and envp as NUL-delimited strings so quoting and
// capability values never have to round-trip through the tender command line.
static int read_vector(const char *path,char *buffer,size_t capacity,const char **values,unsigned *count)
{
    struct disk_file file;
    if (!find_file(path,&file) || file.size>capacity || !read_file(file,0,buffer,file.size)) return 0;
    if (file.size && buffer[file.size-1]) return 0;
    *count=0;
    for (size_t i=0;i<file.size;) {
        if (*count==255) return 0;
        values[(*count)++]=buffer+i;
        while (buffer[i++]) {}
    }
    return 1;
}

static int start_agent(void)
{
    static char arguments[32768],environment[32768];
    static const char *argv[255],*envp[255];
    unsigned argc,envc;
    if (!read_vector("/etc/kykeon/argv",arguments,sizeof arguments,argv,&argc) ||
        !read_vector("/etc/kykeon/env",environment,sizeof environment,envp,&envc) ||
        !argc || argv[0][0]!='/' || !set_initial_executable(argv[0])) {
        guest_log("Invalid agent launch configuration\n"); return 1;
    }
    uintptr_t ip,sp;
    if (load_program(argv[0],argv,argc,envp,envc,&ip,&sp) || activate_process()) return 1;
    install_guest_fault_handler();
    int status=enter_user(ip,sp);
    /* Agora checks the agent status as well as the tender exit code. */
    guest_log("[application] agent exited with status ");
    log_number(status);
    guest_log("\n");
    return status;
}

int trace_syscalls;

int solo5_app_main(const struct solo5_start_info *si)
{
    if (si->heap_size < 4 * STACK_SIZE) return 1;
    init_memory(si);
    if (!mount_rootfs()) return 1;
    const char *cmd = si->cmdline;
    if (cmd[0] == 't' && cmd[1] == 'r' && cmd[2] == 'a' && cmd[3] == 'c' && cmd[4] == 'e' && cmd[5] == ' ') {
        trace_syscalls = 1;
        cmd += 6;
    }
    if (string_equal(cmd,"agent")) return start_agent();
#ifdef KYKEON_NETWORK
    extern int network_start(void);
    extern int network_probe(const char *);
    if (!__builtin_strncmp(cmd,"agent-net ",10)) {
        if (!configure_agent_network(cmd+10) || network_start()) return 1;
        return start_agent();
    }
    const char *prefix="net-probe ";
    size_t prefix_len=0;
    while (prefix[prefix_len] && prefix[prefix_len]==cmd[prefix_len]) ++prefix_len;
    if (!prefix[prefix_len] && cmd[prefix_len]) return network_probe(cmd+prefix_len);
#endif
    const char *web_url=0;
    const char *envp[4]={"HOME=/home/browser","LANG=C"};
    unsigned envc=2;
    int watch=0, cdp=0;
    char port[6]="9222";
    char debugging[40]="--remote-debugging-port=";
#ifdef KYKEON_NETWORK
    extern int network_start(void);
    char relay[40]="CDP_RELAY=", token[76]="CDP_TOKEN=";
    if (!__builtin_strncmp(cmd,"web-dom https://",16)) web_url=cmd+8;
    if (!__builtin_strncmp(cmd,"web-watch https://",18)) { web_url=cmd+10; watch=1; }
    if (watch && !configure_cdp(port,"-",1)) return 1;
    if (!__builtin_strncmp(cmd,"web-cdp ",8) || !__builtin_strncmp(cmd,"lan-cdp ",8)) {
        const char *p=cmd+8;
        unsigned i=0;
        while (*p && *p!=' ' && i<5) port[i++]=*p++;
        port[i]=0;
        if (*p++!=' ') return 1;
        char owner[16];
        i=0;
        while (*p && *p!=' ' && i<sizeof owner-1) owner[i++]=*p++;
        owner[i]=0;
        if (*p++!=' ' || !configure_cdp(port,owner,*cmd=='w')) return 1;
        if (!__builtin_strncmp(p,"watch ",6)) { p+=6; watch=1; }
        if (watch && !__builtin_strncmp(p,"relay ",6)) {
            p+=6;
            unsigned off=sizeof("CDP_RELAY=")-1, j=0;
            while (*p && *p!=' ' && off+j<sizeof relay-1) relay[off+j++]=*p++;
            if (*p++!=' ' || !configure_relay(relay+off)) return 1;
            for (j=0;j<64;++j) {
                if (!((*p>='0' && *p<='9') || (*p>='a' && *p<='f'))) return 1;
                token[off+j]=*p++;
            }
            if (*p++!=' ') return 1;
            envp[envc++]=relay; envp[envc++]=token;
        }
        if (__builtin_strncmp(p,"https://",8) && !string_equal(p,"about:blank")) return 1;
        web_url=p; cdp=1;
    }
    cdp |= watch;
    if (web_url && network_start()) return 1;
    if (cdp) network_endpoint(port);
#endif
    int loader_only = string_equal(cmd, "loader-version");
    int render = web_url || string_equal(cmd, "fixture-dom");
    if (*cmd && !loader_only && !render && !string_equal(cmd, "chrome-version")) {
        guest_log("Expected loader-version, chrome-version, or fixture-dom\n");
        return 1;
    }
    const char *path = watch ? "/browser-watch" : loader_only ? LOADER : CHROME;
    const char *argv[16] = {path};
    unsigned n=1;
    if (watch) { argv[n++]=port; argv[n++]=CHROME; }
    if (render) {
        argv[n++]="--headless";
        argv[n++]="--disable-features=WebUIOmniboxPopup,WebUIOmniboxAimPopup";
        argv[n++]="--disable-gpu-shader-disk-cache";
        argv[n++]="--user-data-dir=/tmp/browser-profile";
        if (watch) {
            argv[n++]="--disable-gpu";
            argv[n++]="--in-process-gpu";
            argv[n++]="--window-size=1280,800";
        }
        if (cdp) {
            unsigned off=sizeof("--remote-debugging-port=")-1;
            for (unsigned i=0;port[i];++i) debugging[off+i]=port[i];
            argv[n++]=debugging;
        } else argv[n++]="--dump-dom";
        argv[n++]=web_url ? web_url : "file:///fixtures/calc.html";
    } else argv[n++]="--version";
    uintptr_t ip, sp;
    if (!set_initial_executable(path)) return 1;
    if (load_program(path, argv, n, envp, envc, &ip, &sp) || activate_process()) return 1;
    install_guest_fault_handler();
    return enter_user(ip, sp);
}
