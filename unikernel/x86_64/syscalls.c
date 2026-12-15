#include "process.h"
#include "ipc.h"
#include "userns.h"
#include "task.h"
#ifdef KYKEON_NETWORK
#include "net/socket.h"
#endif

static int user_path(uintptr_t address, char *dest, size_t capacity)
{
    for (size_t i = 0; i < capacity; ++i) {
        if (!user_copy(address + i, dest + i, 1, 0)) return -14;
        if (!dest[i]) return 0;
    }
    return -36;
}

struct descriptor {
    struct disk_file file;
    struct fs_node *node;
    uint64_t pos, counter, timer_due, timer_interval;
    unsigned timer; /* clock id + 1 for a timerfd */
    unsigned epoll, eventfd, semaphore, cursor;
    int refs, lock, proc_fds, ns_file, ns_handle, random_device;
    unsigned pid_inode;
    int process_id;
    struct user_ns *ns;
    struct memory_file *ram;
    struct endpoint *socket;
    struct net_socket *inet;
    uint64_t socket_timeout[2];
    int read_only, write_only, pipe, console, null, nonblock, append;
};
#define FD_COUNT 1024
static struct descriptor descriptions[FD_COUNT] = {
    {.refs=1, .null=1, .read_only=1}, {.refs=1, .console=1}, {.refs=1, .console=1}
};
struct fd_entry { struct descriptor *object; int cloexec; };
struct signal_action { uint64_t handler, flags, restorer, mask; };
struct alternate_stack { uint64_t sp; int32_t flags; uint32_t padding; uint64_t size; };
#define TASK_COUNT 128
enum task_state { unused, runnable, waiting, io_wait, poll_wait, futex_wait, sleep_wait, vfork_wait, exited_leader, zombie };
struct fs_context { unsigned rooted, umask; char cwd[512]; };
struct task {
    enum task_state state;
    int pid, parent, status, sid, pgid, execed, borrowing, terminate_signal;
    int creator_tid, parent_death_signal;
    struct task *leader;
    struct pid_label identity;
    struct user_ns *ns;
    unsigned effective, permitted, no_new_privs;
    struct fs_context *filesystem;
    unsigned nofile_soft, nofile_hard;
    uint64_t data_limit[2], nproc_limit[2];
    uintptr_t fs, clear_tid, heap_end;
    uintptr_t futex_key;
    struct address_space *futex_space;
    uint64_t deadline, thread_cpu, process_cpu, children_cpu;
    unsigned futex_mask;
    int timed_out, polling, masked_poll;
    uint64_t io_deadline;
    uint64_t saved_mask;
    struct fd_entry fds[FD_COUNT];
    struct signal_action signals[65];
    uint64_t sigmask;
    struct alternate_stack alt;
    char executable[512];
    struct address_space *space;
    struct user_frame frame;
};
static struct task tasks[TASK_COUNT] = {{
    .state=runnable, .leader=tasks, .identity={.global=1}, .data_limit={UINT64_MAX,UINT64_MAX}, .nproc_limit={TASK_COUNT,TASK_COUNT}, .nofile_soft=FD_COUNT, .nofile_hard=FD_COUNT, .executable=CHROME, .pid=1, .sid=1, .pgid=1, .heap_end=USER_TEXT + (1UL << 31),
    .fds={{&descriptions[0],0},{&descriptions[1],0},{&descriptions[2],0}}, .alt={0,2,0,0}
}};
static struct task *current = tasks;
static uint64_t running_since;
/* One controlling console per interactive guest. The authenticated keyboard
 * poller owns the other end of this stream for the lifetime of PID 1. */
static struct endpoint *terminal_input;
static struct fs_node tty_node = {.path="/dev/tty", .mode=0020666, .ino=0x400001};
static uint16_t terminal_size[4] = {24, 80, 0, 0};
static struct {
    uint32_t input, output, control, local;
    unsigned char line, cc[19];
} terminal_mode = {0x500, 5, 0xbf, 0x8a3b, 0, {3,28,127,21,4,0,1,0,17,19,26}};


static void account_cpu(void)
{
    uint64_t now=solo5_clock_monotonic();
    if (running_since) {
        uint64_t elapsed=now-running_since;
        current->thread_cpu+=elapsed;
        current->leader->process_cpu+=elapsed;
    }
    running_since=now;
}

static int next_pid = 2;
#define files (current->leader->fds)
#define brk_end (current->leader->heap_end)
#define brk_base (USER_TEXT + (1UL << 31))
#define actions (current->leader->signals)
#define blocked_signals (current->sigmask)
#define alt_stack (current->alt)

int set_initial_executable(const char *path)
{
    size_t i=0;
    do {
        if (i==sizeof tasks[0].executable) return 0;
        tasks[0].executable[i]=path[i];
    } while (path[i++]);
    return 1;
}

static struct descriptor *descriptor(unsigned fd)
{
    return fd < FD_COUNT ? files[fd].object : 0;
}

struct pid_label guest_sender(void) { return current->leader->identity; }

uint64_t guest_data_limit(void) { return current->leader->data_limit[0]; }

static int scope_id(const struct pid_label *id)
{
    return id->depth ? id->scopes[id->depth-1] : 0;
}

int visible_pid(const struct pid_label *sender)
{
    int scope=scope_id(&current->identity);
    if (!scope) return sender->global;
    for (unsigned i=0; i<sender->depth; ++i)
        if (sender->scopes[i]==scope) return sender->global==scope ? 1 : sender->global;
    return 0;
}

int guest_pid(void) { return visible_pid(&current->leader->identity); }

static int translate_pid(int global)
{
    if (!global) return 0;
    for (unsigned i=0; i<sizeof tasks/sizeof *tasks; ++i)
        if (tasks[i].state!=unused && tasks[i].pid==global) return visible_pid(&tasks[i].identity);
    return 0;
}

unsigned guest_id(unsigned underlying, unsigned gid)
{
    if (!current->leader->ns) return underlying;
    return underlying == 1000 ? ns_id(current->leader->ns,gid) : 65534;
}

struct ep_event { uint32_t mask; uint64_t data; } __attribute__((packed));
struct watch {
    struct descriptor *ep, *target;
    int number;
    struct ep_event event;
    unsigned previous, pending, disabled;
};
static struct watch watches[512];
static unsigned watch_count, timer_count;

static long set_process_group(int pid, int pgid)
{
    if (pgid<0) return -22;
    struct task *caller=current->leader, *target=caller;
    if (pid && pid!=guest_pid()) {
        target=0;
        for (unsigned i=0;i<TASK_COUNT;++i) {
            struct task *t=tasks+i;
            if (t->state!=unused && t->leader==t && t->parent==caller->pid &&
                visible_pid(&t->identity)==pid) { target=t; break; }
        }
        if (!target) return -3;
        if (target->execed) return -13;
    }
    if (target->sid!=caller->sid || target->sid==target->pid) return -1;
    if (!pgid || pgid==visible_pid(&target->identity)) {
        target->pgid=target->pid;
        return 0;
    }
    for (unsigned i=0;i<TASK_COUNT;++i) {
        struct task *t=tasks+i;
        if (t->state!=unused && t->leader==t && t->sid==target->sid && translate_pid(t->pgid)==pgid) {
            target->pgid=t->pgid;
            return 0;
        }
    }
    return -1;
}

static unsigned readiness(const struct descriptor *fd)
{
#ifdef KYKEON_NETWORK
    if (fd->inet) return inet_poll(fd->inet);
#endif
    if (terminal_input && fd->console)
        return (fd->write_only ? 0 : ipc_poll(terminal_input) & 1) | (fd->read_only ? 0 : 4);
    if (fd->timer) return fd->counter ? 1 : 0;
    if (fd->process_id) {
        for (unsigned i = 0; i < TASK_COUNT; ++i)
            if (tasks[i].pid == fd->process_id && tasks[i].state != unused)
                return tasks[i].state == zombie ? 1 : 0;
        return 1|16;
    }
    if (fd->eventfd) return (fd->counter ? 1 : 0) | (fd->counter<UINT64_MAX-1 ? 4 : 0);
    unsigned events=fd->socket ? ipc_poll(fd->socket) : 5;
    if (fd->pipe && fd->read_only) events &= ~4u;
    if (fd->pipe && fd->write_only) {
        if (events&16) events |= 8;
        events &= ~(1u|16u|0x2000u);
    }
    return events;
}

static unsigned watch_ready(struct watch *w)
{
    if (w->disabled) return 0;
    unsigned ready=readiness(w->target) & (w->event.mask|8|16);
    if (!(w->event.mask & (1u<<31))) return ready;
    w->pending |= ready & ~w->previous;
    w->previous = ready;
    w->pending &= ready;
    return w->pending;
}

static void forget_watches(struct descriptor *fd)
{
    for (unsigned i=0; i<watch_count;) {
        if (watches[i].ep==fd || watches[i].target==fd) watches[i]=watches[--watch_count];
        else ++i;
    }
}

static void wake_io(void)
{
    for (unsigned i=0; i<watch_count; ++i) watch_ready(watches+i);
    for (unsigned i = 0; i < sizeof tasks / sizeof *tasks; ++i)
        if (tasks[i].state == io_wait || tasks[i].state == poll_wait) tasks[i].state = runnable;
}

static long futex(uintptr_t address, unsigned op, int value, uintptr_t timeout, unsigned mask)
{
    unsigned cmd = op & 127;
    if (address % sizeof(int)) return -22;
    if ((op & ~511u) || (cmd != 0 && cmd != 1 && cmd != 9 && cmd != 10)) return -38;
    if ((op & 256) && cmd != 9) return -38;
    if (cmd == 0 || cmd == 1) mask = ~0u;
    if (!mask) return -22;
    int observed;
    if (!user_copy(address, &observed, sizeof observed, 0)) return -14;
    uintptr_t key = op & 128 ? 0 : shared_futex_key(address);
    struct address_space *space = key ? 0 : current->space;
    if (!key) key = address;
    if (cmd == 1 || cmd == 10) {
        int count = 0;
        for (unsigned i = 0; i < sizeof tasks / sizeof *tasks && count < value; ++i) {
            struct task *t = tasks+i;
            if (t->state == futex_wait && t->futex_key == key &&
                t->futex_space == space && (t->futex_mask & mask)) {
                t->state = runnable;
                ++count;
            }
        }
        return count;
    }
    if (observed != value) return -11;
    uint64_t deadline = UINT64_MAX;
    if (timeout) {
        int64_t ts[2];
        if (!user_copy(timeout, ts, sizeof ts, 0)) return -14;
        if (ts[0] < 0 || ts[1] < 0 || ts[1] >= 1000000000) return -22;
        uint64_t duration = (uint64_t)ts[0] > (UINT64_MAX - ts[1]) / 1000000000 ?
                            UINT64_MAX : (uint64_t)ts[0] * 1000000000 + ts[1];
        uint64_t now = solo5_clock_monotonic();
        if (cmd == 9) {
            uint64_t clock = (op & 256) ? solo5_clock_wall() : now;
            duration = duration > clock ? duration - clock : 0;
        }
        if (!duration) return -110;
        if (duration < UINT64_MAX - now) deadline = now + duration;
    }
    current->state = futex_wait;
    current->deadline = deadline;
    current->futex_key = key;
    current->futex_space = space;
    current->futex_mask = mask;
    return 0;
}

static long poll_files(uintptr_t addr, size_t count, int64_t timeout_ns)
{
    struct poll_entry { int fd; short events, revents; };
    if (count > current->leader->nofile_soft) return -22;
    int ready = 0;
    for (size_t i = 0; i < count; ++i) {
        struct poll_entry e;
        uintptr_t item = addr + i * sizeof e;
        if (!user_copy(item, &e, sizeof e, 0)) return -14;
        struct descriptor *fd = descriptor(e.fd);
        unsigned events=fd ? readiness(fd) : 0;
        if (fd && fd->epoll) {
            events=0;
            for (unsigned j=0; j<watch_count; ++j)
                if (watches[j].ep==fd && watch_ready(watches+j)) events=1;
        }
        e.revents = e.fd < 0 ? 0 : !fd ? 32 : events & (e.events | 8 | 16);
        if (!user_copy(item + 6, &e.revents, sizeof e.revents, 1)) return -14;
        if (e.revents) ++ready;
    }
    uint64_t now = solo5_clock_monotonic();
    if (!current->polling)
        current->deadline = timeout_ns < 0 ? UINT64_MAX : now + (uint64_t)timeout_ns;
    current->polling = !ready && now < current->deadline;
    if (current->polling) current->state = poll_wait;
    return ready;
}

static int install_fd(struct descriptor *obj, unsigned minimum, int cloexec)
{
    for (unsigned fd = minimum; fd < current->leader->nofile_soft; ++fd) {
        if (files[fd].object) continue;
        files[fd] = (struct fd_entry){obj, cloexec};
        ++obj->refs;
        return fd;
    }
    return -24;
}

static int new_fd(struct descriptor value, int cloexec)
{
    for (unsigned i = 0; i < FD_COUNT; ++i) {
        if (descriptions[i].refs) continue;
        descriptions[i] = value;
        descriptions[i].refs = 0;
        int fd = install_fd(&descriptions[i], 0, cloexec);
        if (fd >= 0 && value.timer) ++timer_count;
        if (fd >= 0) fs_hold(value.node);
        if (fd >= 0 && value.ns) retain_frame(value.ns);
        if (fd >= 0 && value.ram) memfile_get(value.ram);
        return fd;
    }
    return -24;
}

struct descriptor *fd_hold(unsigned fd)
{
    struct descriptor *obj=descriptor(fd);
    if (obj) ++obj->refs;
    return obj;
}

struct endpoint *fd_socket(struct descriptor *obj) { return obj->socket; }
int fd_receive(struct descriptor *obj, int cloexec) { return install_fd(obj,0,cloexec); }

void fd_drop(struct descriptor *obj)
{
    if (--obj->refs == 0) {
        if (obj->timer) --timer_count;
        forget_watches(obj);
        if (obj->lock) wake_io();
        fs_drop(obj->node);
        if (obj->ns) release_frame(obj->ns);
        if (obj->ram) memfile_put(obj->ram);
#ifdef KYKEON_NETWORK
        if (obj->inet) inet_close(obj->inet);
#endif
        if (obj->socket) { ipc_close(obj->socket); wake_io(); }
    }
}

struct range_lock {
    const void *file;
    uint64_t start,end;
    int owner,type;
};
static struct range_lock locks[256], updated_locks[256];
static unsigned lock_count;

static const void *lock_file(const struct descriptor *fd)
{
    return fd->node ? (const void *)fd->node : (const void *)fd->ram;
}

static void unlock_file(const void *file, int owner)
{
    for (unsigned i=0; i<lock_count;) {
        if (locks[i].file==file && locks[i].owner==owner) {
            locks[i]=locks[--lock_count];
            wake_io();
        } else ++i;
    }
}

long close_fd(unsigned fd)
{
    struct descriptor *obj=descriptor(fd);
    if (!obj) return -9;
    unlock_file(lock_file(obj),current->leader->pid);
    files[fd]=(struct fd_entry){0};
    fd_drop(obj);
    return 0;
}

static long socket_pair(unsigned domain, unsigned type, unsigned proto, uintptr_t address, int pipe)
{
    if (domain != 1) return -97;
    if (proto) return -93;
    if (type & ~(0x80000u | 0x800u | 15u)) return -22;
    struct endpoint *ends[2];
    int err = ipc_pair(type & 15, &ends[0], &ends[1]);
    if (err) return err;
    int pair[2];
    for (unsigned i = 0; i < 2; ++i) {
        pair[i] = new_fd((struct descriptor){.socket=ends[i], .nonblock=!!(type & 0x800),
                        .pipe=pipe, .read_only=pipe && i == 0, .write_only=pipe && i == 1}, !!(type & 0x80000));
        if (pair[i] < 0) {
            if (i) close_fd(pair[0]); else ipc_close(ends[1]);
            ipc_close(ends[i]);
            return pair[i];
        }
    }
    if (user_copy(address, pair, sizeof pair, 1)) return 0;
    close_fd(pair[0]);
    close_fd(pair[1]);
    return -14;
}

static int proc_fd(const char *path)
{
    const char *prefix = "/proc/self/fd/";
    while (*prefix) if (*prefix++ != *path++) return -1;
    if (!*path) return -1;
    unsigned n = 0;
    while (*path) {
        if (*path < '0' || *path > '9' || n >= sizeof files / sizeof files[0]) return -1;
        n = n * 10 + (*path++ - '0');
    }
    return n;
}

static struct fs_node proc_fd_dir = {.path="/proc/self/fd", .ino=0x100000, .mode=0040500, .uid=1000, .gid=1000};

static struct fs_node proc_dirs[] = {
    {.path="/proc", .ino=0x100010, .mode=0040555},
    {.path="/proc/self", .ino=0x100011, .mode=0040555},
    {.path="/proc/self/task", .ino=0x100012, .mode=0040555},
    {.path="/proc/self/ns", .ino=0x100013, .mode=0040555},
    {.path="/proc/self/fdinfo", .ino=0x100014, .mode=0040555}
};

static struct fs_node *lookup_path(const char *path)
{
    if (string_equal(path,proc_fd_dir.path)) return &proc_fd_dir;
    for (unsigned i=0; i<sizeof proc_dirs/sizeof *proc_dirs; ++i)
        if (string_equal(path,proc_dirs[i].path)) return proc_dirs+i;
    return fs_lookup(path);
}

static int resolve_path(int dirfd, const char *input, char path[512], int follow)
{
    if (!input[0]) return -2;
    if (current->leader->filesystem->rooted) {
        if (input[0]=='/' || dirfd==-100) {
            const char *p=input;
            while (*p) {
                if (*p=='/') { ++p; continue; }
                if (*p!='.') return -2;
                ++p;
                if (*p=='.') ++p;
                if (*p && *p!='/') return -2;
            }
            const char *root="/proc/self/fdinfo";
            size_t i=0;
            do { path[i]=root[i]; } while (root[i++]);
            return 0;
        }
        struct descriptor *d=descriptor(dirfd);
        if (!d) return -9;
        if (d->node==proc_dirs) {
            if (!string_equal(input,".") && !string_equal(input,"self/fd/") && !string_equal(input,"self/fd") &&
                !string_equal(input,"self/task/") && !string_equal(input,"self/task")) return -13;
        } else if (d->node==&proc_fd_dir) {
            for (const char *p=input; *p; ++p) if (*p<'0' || *p>'9') return -13;
        } else return -13;
    }
    size_t n = 1;
    path[0] = '/';
    if (input[0] != '/' && dirfd == -100) {
        const char *cwd = current->leader->filesystem->cwd;
        while (cwd[n]) { path[n] = cwd[n]; ++n; }
    } else if (input[0] != '/') {
        struct descriptor *dir = descriptor(dirfd);
        if (!dir) return -9;
        if (!dir->node || (dir->node->mode & 0170000) != 0040000) return -20;
        while (dir->node->path[n]) { path[n] = dir->node->path[n]; ++n; }
    }
    char buffers[2][512];
    unsigned links = 0;
    for (size_t i = 0; input[i];) {
        while (input[i] == '/') ++i;
        size_t first = i;
        while (input[i] && input[i] != '/') ++i;
        size_t len = i-first;
        if (!len) break;
        if (len == 1 && input[first] == '.') continue;
        if (len == 2 && input[first] == '.' && input[first+1] == '.') {
            while (n > 1 && path[n-1] != '/') --n;
            if (n > 1) --n;
            continue;
        }
        if (n + (n > 1) + len >= 512) return -36;
        if (n > 1) path[n++] = '/';
        for (size_t j = first; j < i; ++j) path[n++] = input[j];
        path[n] = 0;
        struct fs_node *dir = lookup_path(path);
        /* A directory descriptor pins the parent for operations such as
         * open("/proc/self/fd/N/file", O_CREAT). Resolve the descriptor
         * before walking the remaining components. */
        if (input[i] && !dir) {
            struct descriptor *held = descriptor(proc_fd(path));
            if (held && held->node) {
                dir = held->node;
                if (lookup_path(dir->path) != dir) return -2;
                n = 0;
                while (dir->path[n]) { path[n] = dir->path[n]; ++n; }
                path[n] = 0;
            }
        }
        if ((input[i] || follow) && dir && (dir->mode & 0170000)==0120000) {
            if (links==40) return -40;
            char *buf=buffers[links++%2];
            size_t size=0;
            while (dir->target[size]) { buf[size]=dir->target[size]; ++size; }
            for (; input[i]; ++i) {
                if (size>=511) return -36;
                buf[size++]=input[i];
            }
            buf[size]=0;
            if (buf[0]=='/') n=1;
            else {
                while (n>1 && path[n-1]!='/') --n;
                if (n>1) --n;
            }
            input=buf;
            i=0;
            continue;
        }
        if (input[i]) {
            if (!dir) return -2;
            if ((dir->mode & 0170000) != 0040000) return -20;
            if (!(fs_permissions(dir) & 1)) return -13;
        }
    }
    path[n] = 0;
    return 0;
}

static int resolve_at(int dirfd, uintptr_t address, char path[512], int follow)
{
    char input[512];
    int err = user_path(address,input,sizeof input);
    return err ? err : resolve_path(dirfd,input,path,follow);
}

static int socket_address(uintptr_t addr, size_t size, char path[512], int follow)
{
    struct { uint16_t family; char name[109]; } un;
    if (size <= 2 || size > 110) return -22;
    if (!user_copy(addr,&un,size,0)) return -14;
    if (un.family != 1) return -97;
    if (!un.name[0]) return -95;
    un.name[size-2] = 0;
    return resolve_path(-100,un.name,path,follow);
}

/* The boot disk is immutable. Promote a writable regular file on its first
 * writable open so existing descriptors and subsequent opens see one copy. */
static int writable_file(struct fs_node *node, int truncate)
{
    struct memory_file *ram = memfile_new(0);
    if (!ram) return -12;
    if (!truncate) {
        for (uint64_t pos = 0; pos < node->disk.size;) {
            size_t n = node->disk.size-pos < PAGE ? node->disk.size-pos : PAGE;
            uint8_t *page;
            int err = memfile_write_page(ram, pos+n, &page);
            if (err || !read_file(node->disk,pos,page,n)) {
                memfile_put(ram);
                return err ? err : -5;
            }
            pos += n;
        }
    }
    node->ram = ram;
    for (unsigned i = 0; i < FD_COUNT; ++i) {
        struct descriptor *fd = descriptions+i;
        if (fd->refs && fd->node == node && !fd->ram) {
            memfile_get(ram);
            fd->ram = ram;
        }
    }
    return 0;
}

static long open_file(int dirfd, uintptr_t address, unsigned flags, unsigned mode)
{
    char path[512];
    int error = resolve_at(dirfd, address, path, !(flags & 0x20000) && (flags & 192)!=192);
    if (error) return error;
    if (trace_syscalls) { guest_log("open "); guest_log(path); guest_log("\n"); }
    if (string_equal(path,"/proc/self/maps")) {
        if (flags&3) return -13;
        struct memory_file *maps=process_maps();
        if (!maps) return -12;
        int fd=new_fd((struct descriptor){.ram=maps,.read_only=1},flags&0x80000);
        memfile_put(maps);
        return fd;
    }
    if (string_equal(path,"/proc/self/ns/user") || string_equal(path,"/proc/self/ns/pid")) {
        if (flags & 65536) return -20;
        if (flags & 3) return -13;
        return new_fd((struct descriptor){.ns_handle=1,.pid_inode=string_equal(path,"/proc/self/ns/pid") ? 0x300000u+scope_id(&current->identity) : 0,.ns=current->leader->ns,.read_only=1},!!(flags & 0x80000));
    }
    enum ns_control control = ns_path(path);
    if (control != NS_NONE) {
        if (flags & 65536) return -20;
        if ((flags & 3) && !current->leader->ns) return -13;
        return new_fd((struct descriptor){.ns_file=1+control, .ns=current->leader->ns,
                      .read_only=!(flags & 3), .write_only=(flags & 3)==1}, !!(flags & 0x80000));
    }
    if (string_equal(path,"/proc/self/fd")) {
        if ((flags & 3) || (flags & 64)) return -21;
        return new_fd((struct descriptor){.proc_fds=1, .node=&proc_fd_dir, .read_only=1}, !!(flags & 0x80000));
    }
    struct descriptor *opened = descriptor(proc_fd(path));
    if (opened && opened->ram) {
        struct descriptor copy = *opened;
        copy.pos = 0;
        copy.read_only = !(flags & 3);
        if (!copy.read_only && opened->read_only) return -13;
        return new_fd(copy, !!(flags & 0x80000));
    }
    if (string_equal(path,"/dev/urandom") || string_equal(path,"/dev/random")) {
        if ((flags & 3) || (flags & 65536)) return -13;
        return new_fd((struct descriptor){.random_device=1,.read_only=1},!!(flags & 0x80000));
    }
    if (string_equal(path, "/dev/kykeon-keyboard") && current->pid==1 && !terminal_input &&
        string_equal(current->executable,"/usr/bin/kykeon-terminal")) {
        struct endpoint *writer;
        int error = ipc_pair(1, &terminal_input, &writer);
        if (error) return error;
        int fd = new_fd((struct descriptor){.socket=writer, .write_only=1}, 1);
        if (fd < 0) {
            ipc_close(writer);
            ipc_close(terminal_input);
            terminal_input = 0;
        } else {
            for (unsigned i=0; i<3; ++i) descriptions[i].node=&tty_node;
            descriptions[0].null=0;
            descriptions[0].console=1;
            descriptions[1].write_only=descriptions[2].write_only=1;
        }
        return fd;
    }
    if (terminal_input && string_equal(path, "/dev/tty"))
        return new_fd((struct descriptor){.node=&tty_node, .console=1, .read_only=(flags&3)==0,
                      .write_only=(flags&3)==1, .nonblock=!!(flags&0x800)}, !!(flags&0x80000));
    if (string_equal(path, "/dev/null"))
        return new_fd((struct descriptor){.null=1, .read_only=!(flags & 3)}, !!(flags & 0x80000));
    struct fs_node *node = lookup_path(path);
    int created = 0;
    if (!node) {
        if (!(flags & 64) || (flags & 65536)) return -2;
        error = fs_create(path, 0100000 | (mode & 0777 & ~current->leader->filesystem->umask), &node);
        if (error) return error;
        created = 1;
    } else if ((flags & 192) == 192) return -17;
    if ((node->mode & 0170000)==0120000) return -40;
    int dir = (node->mode & 0170000) == 0040000;
    unsigned access = flags & 3;
    if ((flags & 65536) && !dir) return -20;
    if (dir && access) return -21;
    unsigned need = access == 0 ? 4 : access == 1 ? 2 : 6;
    if (!created && (fs_permissions(node) & need) != need) return -13;
    if (access && !node->ram) {
        if (!node->managed || (node->mode & 0170000) != 0100000) return -30;
        error = writable_file(node, flags & 512);
        if (error) return error;
    }
    if ((flags & 512) && node->ram && access) {
        error = memfile_resize(node->ram, 0);
        if (error) return error;
    }
    return new_fd((struct descriptor){.file=node->disk, .node=node, .ram=node->ram,
                  .read_only=!access, .write_only=access==1, .append=!!(flags & 1024)},
                  !!(flags & 0x80000));
}

static long read_fd(struct descriptor *fd, uintptr_t address, size_t count, uint64_t offset)
{
    if (!fd) return -9;
    uint64_t size = fd->ram ? memfile_size(fd->ram) : fd->file.size;
    if (offset >= size) return 0;
    if (count > size - offset) count = size - offset;
    uint8_t buffer[PAGE];
    for (size_t i = 0; i < count;) {
        size_t n = count - i;
        if (n > sizeof buffer) n = sizeof buffer;
        if (fd->ram) {
            size_t skip = (offset + i) % PAGE;
            uint8_t *page = memfile_page(fd->ram, (offset + i) / PAGE);
            if (!page) return -12;
            if (n > PAGE-skip) n = PAGE-skip;
            for (size_t j = 0; j < n; ++j) buffer[j] = page[skip+j];
        } else if (!read_file(fd->file, offset + i, buffer, n)) return -5;
        if (!user_copy(address + i, buffer, n, 1)) return i ? (long)i : -14;
        i += n;
    }
    return count;
}

static struct disk_file fd_stat(const struct descriptor *fd)
{
    if (fd->proc_fds) return (struct disk_file){0};
    if (fd->ram) return (struct disk_file){.offset=(uintptr_t)fd->ram, .size=memfile_size(fd->ram)};
    return fd->file;
}

static long file_stat(struct disk_file f, struct fs_node *node, uintptr_t address)
{
    /* struct stat in the x86_64 Linux syscall ABI. */
    uint64_t st[18] = {1, f.offset / 512, 1, 0100555, 0, 0, f.size, PAGE, (f.size + 511) / 512};
    if (node) {
        if (node == proc_dirs+2) {
            st[2] = 2;
            for (unsigned i=0; i<sizeof tasks/sizeof *tasks; ++i)
                if (tasks[i].leader == current->leader && tasks[i].state != unused &&
                    tasks[i].state != exited_leader && tasks[i].state != zombie) ++st[2];
        }
        for (unsigned i = 0; i < 6; ++i) st[9+i] = node->times[i];
        st[1] = node->ino;
        st[3] = ((uint64_t)guest_id(node->uid,0) << 32) | node->mode;
        st[4] = guest_id(node->gid,1);
        st[6] = node->ram ? memfile_size(node->ram) : node->disk.size;
        st[8] = (st[6]+511)/512;
    }
    return user_copy(address, st, sizeof st, 1) ? 0 : -14;
}

static long descriptor_stat(struct descriptor *fd, uintptr_t dest)
{
    if (fd->socket || fd->inet) {
        struct fs_node stream = {0};
        stream.mode = (fd->pipe ? 0010000 : 0140000) | 0600;
        return file_stat((struct disk_file){0}, &stream, dest);
    }
    return file_stat(fd_stat(fd), fd->node, dest);
}

static long ns_stat(struct user_ns *ns, unsigned pid_inode, uintptr_t dest)
{
    struct fs_node n = {0};
    n.mode=0100444;
    n.ino=pid_inode ? pid_inode : ns ? ns->ino : 0x200000;
    n.uid=n.gid=1000;
    n.ram=0;
    n.disk=(struct disk_file){0};
    return file_stat(n.disk,&n,dest);
}

static int append_lock(unsigned *count, struct range_lock entry)
{
    if (*count==sizeof locks/sizeof *locks) return 0;
    updated_locks[(*count)++]=entry;
    return 1;
}

static long fcntl_lock(struct descriptor *fd, unsigned cmd, uintptr_t address)
{
    struct { int16_t type,whence; uint32_t pad; int64_t start,len; int32_t pid,reserved; } l;
    if (!user_copy(address,&l,sizeof l,0)) return -14;
    const void *file=lock_file(fd);
    if (!file || l.type<0 || l.type>2 || (cmd==5 && l.type==2)) return -22;
    if (cmd!=5 && ((l.type==0 && fd->write_only) || (l.type==1 && fd->read_only))) return -9;
    int64_t base=l.whence==0 ? 0 : l.whence==1 ? (int64_t)fd->pos : (int64_t)fd_stat(fd).size;
    int64_t start, stop;
    if (l.whence<0 || l.whence>2 || __builtin_add_overflow(base,l.start,&start) ||
        __builtin_add_overflow(start,l.len,&stop)) return -22;
    if (l.len<0) { int64_t swap=start; start=stop; stop=swap; }
    if (start<0 || stop<0) return -22;
    uint64_t lo=start, hi=l.len ? (uint64_t)stop : UINT64_MAX;
    int owner=current->leader->pid;
    for (unsigned i=0; l.type!=2 && i<lock_count; ++i) {
        struct range_lock *held=locks+i;
        if (held->file!=file || held->owner==owner || held->end<=lo || held->start>=hi ||
            (held->type==0 && l.type==0)) continue;
        if (cmd==5) {
            l.type=held->type; l.whence=0; l.start=held->start;
            l.len=held->end==UINT64_MAX ? 0 : held->end-held->start;
            l.pid=translate_pid(held->owner);
            return user_copy(address,&l,sizeof l,1) ? 0 : -14;
        }
        if (cmd==7) current->state=io_wait;
        return -11;
    }
    if (cmd==5) { l.type=2; return user_copy(address,&l,sizeof l,1) ? 0 : -14; }
    unsigned n=0;
    for (unsigned i=0; i<lock_count; ++i) {
        struct range_lock h=locks[i];
        if (h.file!=file || h.owner!=owner || h.end<lo || h.start>hi) {
            if (!append_lock(&n,h)) return -37;
        } else if (h.type==l.type) {
            if (h.start<lo) lo=h.start;
            if (h.end>hi) hi=h.end;
        } else {
            if (h.start<lo && !append_lock(&n,(struct range_lock){file,h.start,lo,owner,h.type})) return -37;
            if (h.end>hi && !append_lock(&n,(struct range_lock){file,hi,h.end,owner,h.type})) return -37;
        }
    }
    if (l.type!=2 && !append_lock(&n,(struct range_lock){file,lo,hi,owner,l.type})) return -37;
    for (unsigned i=0; i<n; ++i) locks[i]=updated_locks[i];
    lock_count=n;
    wake_io();
    return 0;
}

static long flock_file(unsigned number, unsigned flags)
{
    struct descriptor *fd = descriptor(number);
    if (!fd) return -9;
    if (!fd->node && !fd->ram) return -95;
    unsigned op = flags & ~4u;
    if (op != 1 && op != 2 && op != 8) return -22;
    if (op == (unsigned)fd->lock) return 0;
    if (fd->lock) {
        fd->lock = 0;
        wake_io();
    }
    if (op == 8) return 0;
    for (unsigned i = 0; i < FD_COUNT; ++i) {
        struct descriptor *other = descriptions+i;
        if (!other->refs || !other->lock || other->node != fd->node ||
            other->ram != fd->ram || (other->lock == 1 && op == 1)) continue;
        if (!(flags & 4)) current->state = io_wait;
        return -11;
    }
    fd->lock = op;
    return 0;
}

static long list_proc_fds(struct descriptor *dir, uintptr_t dest, size_t size)
{
    if (!dir) return -9;
    if (!dir->proc_fds) {
        if (!dir->node || (dir->node->mode & 0170000)!=0040000) return -20;
        if (!dir->node->managed) return -95;
        size_t used=0;
        while (1) {
            struct {
                uint64_t ino, next;
                uint16_t len;
                uint8_t type;
                char name[512];
            } ent;
            const char *name;
            ent.ino=dir->node->ino;
            ent.type=4;
            if (dir->pos<2) {
                name=dir->pos ? ".." : ".";
                ent.next=dir->pos+1;
            } else {
                struct fs_node *node=fs_next_child(dir->node,dir->pos-2,&name);
                if (!node) break;
                ent.ino=node->ino;
                ent.type=node->mode>>12;
                ent.next=node->ino+2;
            }
            size_t len=0;
            do { ent.name[len]=name[len]; } while (name[len++]);
            ent.len=(19+len+7)&~7u;
            for (size_t i=19+len; i<ent.len; ++i) ((uint8_t *)&ent)[i]=0;
            if (ent.len>size-used) return used ? (long)used : -22;
            if (!user_copy(dest+used,&ent,ent.len,1)) return used ? (long)used : -14;
            used+=ent.len;
            dir->pos=ent.next;
        }
        return used;
    }
    size_t used = 0;
    while (dir->pos < FD_COUNT + 2) {
        unsigned i = dir->pos;
        if (i >= 2 && !descriptor(i-2)) { ++dir->pos; continue; }
        struct { uint64_t ino, next; uint16_t len; uint8_t type; char name[5]; } ent = {
            .ino = i+1, .next = i+1, .len = 24, .type = i < 2 ? 4 : 10
        };
        _Static_assert(sizeof ent == 24, "linux_dirent64");
        if (i < 2) {
            ent.name[0] = '.';
            if (i) ent.name[1] = '.';
        } else {
            unsigned number=i-2, digits=1;
            for (unsigned n=number; n>=10; n/=10) ++digits;
            while (digits) {
                ent.name[--digits]='0'+number%10;
                number/=10;
            }
        }
        if (size-used < sizeof ent) return used ? (long)used : -22;
        if (!user_copy(dest+used, &ent, sizeof ent, 1)) return used ? (long)used : -14;
        ++dir->pos;
        used += sizeof ent;
    }
    return used;
}

static long epoll_ctl(struct descriptor *ep, unsigned op, int number, uintptr_t event)
{
    struct descriptor *target=descriptor(number);
    if (!ep || !target) return -9;
    if (!ep->epoll || ep==target) return -22;
    if (!target->socket && !target->inet && !target->timer && !target->eventfd && !target->process_id
        && !(terminal_input && target->console)) return -1;
    unsigned i=0;
    while (i<watch_count && !(watches[i].ep==ep && watches[i].target==target &&
           watches[i].number==number)) ++i;
    if (op==1 && i<watch_count) return -17;
    if (op!=1 && i==watch_count) return -2;
    if (op==2) watches[i]=watches[--watch_count];
    else {
        if (op!=1 && op!=3) return -22;
        struct ep_event requested;
        if (!user_copy(event,&requested,sizeof requested,0)) return -14;
        if (i==sizeof watches/sizeof *watches) return -28;
        watches[i]=(struct watch){.ep=ep,.target=target,.number=number,.event=requested};
        if (i==watch_count) ++watch_count;
    }
    wake_io();
    return 0;
}

static int begin_poll_mask(uintptr_t ptr, size_t size)
{
    if (!ptr || current->masked_poll) return 0;
    uint64_t mask;
    if (size != sizeof mask) return -22;
    if (!user_copy(ptr, &mask, sizeof mask, 0)) return -14;
    current->saved_mask = blocked_signals;
    current->masked_poll = 1;
    blocked_signals = mask & ~((1ul<<8)|(1ul<<18));
    return 0;
}

static void end_poll_mask(void)
{
    if (current->masked_poll && current->state != poll_wait) {
        blocked_signals = current->saved_mask;
        current->masked_poll = 0;
    }
}

static long epoll_wait(struct descriptor *ep, uintptr_t addr, int max, int64_t timeout_ns)
{
    if (!ep) return -9;
    if (!ep->epoll || max<1) return -22;
    unsigned count=0, start=ep->cursor;
    for (unsigned j=0; j<watch_count && count<(unsigned)max; ++j) {
        unsigned i=(start+j)%watch_count;
        struct watch *w=watches+i;
        if (w->ep!=ep) continue;
        struct ep_event result={watch_ready(w),w->event.data};
        if (!result.mask) continue;
        if (!user_copy(addr+count*sizeof result,&result,sizeof result,1)) return count ? (long)count : -14;
        ++count;
        w->pending=0;
        w->disabled=!!(w->event.mask & (1u<<30));
        ep->cursor=i+1;
    }
    if (count) { current->polling=0; return count; }
    return poll_files(0,0,timeout_ns);
}

static long event_io(struct descriptor *fd, uintptr_t addr, size_t size, int write)
{
    if (size<8) return -22;
    uint64_t value=fd->semaphore ? 1 : fd->counter;
    if (write) {
        if (!user_copy(addr,&value,8,0)) return -14;
        if (value==UINT64_MAX) return -22;
        if (value < UINT64_MAX-fd->counter) {
            fd->counter += value;
            /* Linux eventfd signals pollers on each write, including when
             * an edge-triggered waker leaves the previous count unread. */
            for (unsigned i=0; i<watch_count; ++i) {
                struct watch *w=watches+i;
                if (w->target==fd && !w->disabled && (w->event.mask & (1u<<31)))
                    w->pending |= w->event.mask & 1;
            }
            wake_io();
            return 8;
        }
    } else if (fd->counter) {
        if (!user_copy(addr,&value,8,1)) return -14;
        fd->counter-=value;
        wake_io();
        return 8;
    }
    if (!fd->nonblock) current->state=io_wait;
    return -11;
}

static int timespec_ns(const int64_t ts[2], uint64_t *out)
{
    if (ts[0] < 0 || ts[1] < 0 || ts[1] >= 1000000000) return -22;
    if ((uint64_t)ts[0] > (INT64_MAX-(uint64_t)ts[1])/1000000000) return -22;
    *out = ts[0]*UINT64_C(1000000000) + ts[1];
    return 0;
}

static long timer_config(struct descriptor *fd, int set, unsigned flags, uintptr_t input, uintptr_t old)
{
    if (!fd) return -9;
    if (!fd->timer || (flags & ~1u)) return -22;
    uint64_t now = solo5_clock_monotonic(), due = 0, interval = 0;
    if (set) {
        int64_t ts[4];
        if (!user_copy(input, ts, sizeof ts, 0)) return -14;
        if (timespec_ns(ts,&interval) || timespec_ns(ts+2,&due)) return -22;
        if (due) {
            uint64_t clock = fd->timer == 1 ? solo5_clock_wall() : now;
            if (flags & 1) due = due > clock ? due - clock : 0;
            due += now;
        }
    }
    if (old) {
        uint64_t remaining = fd->timer_due > now ? fd->timer_due-now : 0;
        uint64_t ts[4] = {fd->timer_interval/1000000000, fd->timer_interval%1000000000,
                          remaining/1000000000, remaining%1000000000};
        if (!user_copy(old,ts,sizeof ts,1)) return -14;
    }
    if (set) {
        fd->timer_due = due;
        fd->timer_interval = interval;
        fd->counter = 0;
        wake_io();
    }
    return 0;
}

static uint64_t expire_timers(uint64_t now)
{
    uint64_t earliest = UINT64_MAX;
    int notify = 0;
    for (unsigned i=0; i<FD_COUNT; ++i) {
        struct descriptor *fd = descriptions+i;
        if (!fd->refs || !fd->timer_due) continue;
        if (fd->timer_due <= now) {
            uint64_t n = 1;
            if (fd->timer_interval) {
                n += (now-fd->timer_due)/fd->timer_interval;
                fd->timer_due += n*fd->timer_interval;
            } else fd->timer_due = 0;
            if (!fd->counter) notify = 1;
            fd->counter += n;
        }
        if (fd->timer_due && fd->timer_due < earliest) earliest = fd->timer_due;
    }
    if (notify) wake_io();
    return earliest;
}

static long random_bytes(uintptr_t dest, size_t size)
{
    for (size_t done=0; done<size;) {
        uint64_t random[2];
        if (!random_word_pair((uint8_t *)random)) return done ? (long)done : -5;
        size_t n=size-done < sizeof random ? size-done : sizeof random;
        if (!user_copy(dest+done,random,n,1)) return done ? (long)done : -14;
        done+=n;
    }
    return size;
}

struct extra_args { uintptr_t fourth, sixth, fifth; };

static long dispatch(uint64_t nr, uintptr_t a, uintptr_t b, size_t c, const struct extra_args *more)
{
#ifdef KYKEON_NETWORK
    if (nr==0 || nr==1 || (nr>=42 && nr<=55 && nr!=53)) {
        struct descriptor *fd=descriptor(a);
        if (fd && fd->inet) {
            if (nr==54 && b==1 && (c==20 || c==21)) {
                int64_t tv[2];
                if (more->fifth<sizeof tv) return -22;
                if (!user_copy(more->fourth,tv,sizeof tv,0)) return -14;
                if (tv[0]<0 || tv[1]<0 || tv[1]>=1000000 || tv[0]>INT64_MAX/1000000000-1) return -22;
                fd->socket_timeout[c==21]=tv[0]*1000000000+tv[1]*1000;
                return 0;
            }
            if (nr==43 || nr==288) {
                unsigned flags=nr==288 ? more->fourth : 0;
                if (flags & ~(0x800u|0x80000u)) return -22;
                struct net_socket *peer=0;
                int err=inet_accept(fd->inet,&peer,b,c);
                if (err==-11 && !fd->nonblock) current->state=io_wait;
                if (err) return err;
                int n=new_fd((struct descriptor){.inet=peer,.nonblock=!!(flags&0x800)},!!(flags&0x80000));
                if (n<0) inet_close(peer);
                return n;
            }
            long rc=inet_call(fd->inet,nr,b,c,more->fourth,more->fifth,more->sixth);
            if (nr==42 && !fd->nonblock) {
                if (rc==-114 || rc==-115) current->state=io_wait;
                if (rc==-106) return 0;
            }
            return rc;
        }
    }
#endif
    switch (nr) {
    case 0: case 17: {
        struct descriptor *fd = descriptor(a);
        if (!fd) return -9;
        if (fd->write_only) return -9;
        if (fd->ns_handle) return -22;
        if (fd->random_device) return random_bytes(b,c);
        if (fd->eventfd || fd->timer) return nr==17 ? -29 : event_io(fd,b,c,0);
        if (fd->ns_file) {
            long n = ns_read(fd->ns,fd->ns_file-1,b,c,nr==0 ? fd->pos : more->fourth);
            if (nr==0 && n>0) fd->pos += n;
            return n;
        }
        if (fd->proc_fds || (fd->node && ((fd->node->mode & 0170000) == 0040000))) return -21;
        if (fd->socket) return nr == 0 ? ipc_read(fd->socket, b, c) : -29;
        if (fd->null) return 0;
        if (terminal_input && fd->console) {
            if (nr==17) return -29;
            long n=ipc_read(terminal_input,b,c);
            if (n==-11 && !fd->nonblock) current->state=io_wait;
            if (n>0) wake_io();
            return n;
        }
        if (fd->console) return -9;
        long n = read_fd(fd, b, c, nr == 0 ? fd->pos : more->fourth);
        if (nr == 0 && n > 0) fd->pos += n;
        return n;
    }
    case 16: {
        struct descriptor *fd=descriptor(a);
        if (!fd) return -9;
        if (terminal_input && fd->console) {
            switch (b) {
            case 0x5401: return user_copy(c,&terminal_mode,sizeof terminal_mode,1) ? 0 : -14;
            case 0x5402: case 0x5403: case 0x5404:
                return user_copy(c,&terminal_mode,sizeof terminal_mode,0) ? 0 : -14;
            case 0x5413: return user_copy(c,terminal_size,sizeof terminal_size,1) ? 0 : -14;
            case 0x5414: return user_copy(c,terminal_size,sizeof terminal_size,0) ? 0 : -14;
            case 0x540f: return user_copy(c,&tasks[0].pgid,sizeof(int),1) ? 0 : -14;
            }
        }
        if ((fd->inet || fd->socket || (terminal_input && fd->console)) && b==0x5421) {
            int nonblock;
            if (!user_copy(c,&nonblock,sizeof nonblock,0)) return -14;
            fd->nonblock=!!nonblock;
            return 0;
        }
        return -25;
    }
    case 95: {
        unsigned old = current->leader->filesystem->umask;
        current->leader->filesystem->umask = a & 0777;
        return old;
    }
    case 8: {
        struct descriptor *fd = descriptor(a);
        if (!fd) return -9;
        if (fd->socket || fd->console) return -29;
        uint64_t start = c == 0 ? 0 : c == 1 ? fd->pos : fd_stat(fd).size;
        int64_t result;
        if (c > 2 || __builtin_add_overflow((int64_t)start, (int64_t)b, &result) || result < 0) return -22;
        return fd->pos = result;
    }
    case 1: case 18: {
        struct descriptor *fd = descriptor(a);
        if (!fd || fd->read_only) return -9;
        if (fd->eventfd) return nr==18 ? -29 : event_io(fd,b,c,1);
        if (fd->ns_file) {
            if (fd->ns != current->leader->ns || (nr==1 ? fd->pos : more->fourth)) return -1;
            long n = ns_write(fd->ns,fd->ns_file-1,current->effective,b,c);
            if (nr==1 && n>0) fd->pos += n;
            return n;
        }
        if (nr == 18 && (fd->console || fd->socket)) return -29;
        if (fd->ram) {
            if (memfile_seals(fd->ram) & 24) return -1;
            uint64_t pos = fd->append ? memfile_size(fd->ram) : nr == 18 ? more->fourth : fd->pos;
            if (pos > INT64_MAX || c > INT64_MAX-pos) return -22;
            uint8_t buffer[PAGE];
            size_t done = 0;
            int error = 0;
            while (done < c) {
                size_t skip = pos % PAGE, n = PAGE-skip;
                if (n > c-done) n = c-done;
                if (!user_copy(b+done, buffer, n, 0)) { error = -14; break; }
                uint8_t *page;
                error = memfile_write_page(fd->ram, pos+n, &page);
                if (error) break;
                for (size_t i = 0; i < n; ++i) page[skip+i] = buffer[i];
                done += n;
                pos += n;
            }
            if (done && nr == 1) fd->pos = pos;
            return done ? (long)done : error;
        }
        if (fd->console) return console_write(b, c);
        if (fd->socket) return ipc_write(fd->socket, b, c);
        return fd->null ? (long)c : -95;
    }
    case 3: return close_fd(a);
    case 217: return list_proc_fds(descriptor(a), b, c);
    case 73: return flock_file(a, b);
    case 283: {
        if ((a!=0 && a!=1 && a!=7) || (b & ~(0x80000u|0x800u))) return -22;
        return new_fd((struct descriptor){.timer=a+1,.read_only=1,.nonblock=!!(b&0x800)},b&0x80000);
    }
    case 287:
        if (!b) return -14;
        return timer_config(descriptor(a),0,0,0,b);
    case 286 /* timerfd_settime */: return timer_config(descriptor(a),1,b,c,more->fourth);
    case 284: case 290: {
        unsigned flags=nr==290 ? b : 0;
        if (flags & ~(0x80000u|0x800u|1u)) return -22;
        return new_fd((struct descriptor){.eventfd=1,.counter=(uint32_t)a,.semaphore=flags&1,
                      .nonblock=!!(flags&0x800)},!!(flags&0x80000));
    }
    case 213: case 291:
        if (nr==291 ? (a&~0x80000u)!=0 : (int)a<=0) return -22;
        return new_fd((struct descriptor){.epoll=1},nr==291 && a);
    case 233: return epoll_ctl(descriptor(a),b,c,more->fourth);
    case 232: case 281: case 441: {
        int64_t timeout = (int64_t)(int)more->fourth * 1000000;
        if (nr==441) {
            timeout = -1;
            if (more->fourth) {
                int64_t ts[2];
                uint64_t duration;
                if (!user_copy(more->fourth,ts,sizeof ts,0)) return -14;
                if (timespec_ns(ts,&duration)) return -22;
                timeout = duration;
            }
        }
        int err = begin_poll_mask(nr==232 ? 0 : more->fifth, more->sixth);
        if (err) return err;
        long rc = epoll_wait(descriptor(a),b,c,timeout);
        end_poll_mask();
        return rc;
    }
    case 271: {
        int64_t timeout=-1;
        if (c) {
            int64_t ts[2];
            if (!user_copy(c,ts,sizeof ts,0)) return -14;
            if (ts[0]<0 || ts[1]<0 || ts[1]>=1000000000) return -22;
            timeout=ts[0]>(INT64_MAX-ts[1])/1000000000 ? INT64_MAX : ts[0]*1000000000+ts[1];
        }
        int error = begin_poll_mask(more->fourth, more->fifth);
        if (error) return error;
        long rc=poll_files(a,b,timeout);
        end_poll_mask();
        if (current->state!=poll_wait) {
            if (rc>=0 && c) {
                uint64_t now=solo5_clock_monotonic();
                uint64_t remaining=current->deadline>now ? current->deadline-now : 0;
                int64_t ts[2]={remaining/1000000000,remaining%1000000000};
                if (!user_copy(c,ts,sizeof ts,1)) return -14;
            }
        }
        return rc;
    }
    case 7: return poll_files(a, b, (int64_t)(int)c*1000000);
    case 32: return descriptor(a) ? install_fd(descriptor(a), 0, 0) : -9;
    case 33: case 292: {
        struct descriptor *fd = descriptor(a);
        if (!fd || b >= current->leader->nofile_soft) return -9;
        if (nr == 292 && ((c & ~0x80000u) || a == b)) return -22;
        if (a == b) return a;
        if (descriptor(b)) close_fd(b);
        return install_fd(fd, b, nr == 292 && c);
    }
    case 22: case 293: {
        unsigned flags = nr == 293 ? b : 0;
        if (flags & ~(0x800u|0x80000u)) return -22;
        return socket_pair(1, 1|flags, 0, a, 1);
    }
    case 41: {
#ifdef KYKEON_NETWORK
        unsigned type=b & ~(0x80000u|0x800u);
        if (a==2 && network_online && ((type==1 && (!c || c==6)) || (type==2 && (!c || c==17)))) {
            struct net_socket *s=inet_new(type==2);
            if (!s) return -105;
            int fd=new_fd((struct descriptor){.inet=s,.nonblock=!!(b&0x800)},!!(b&0x80000));
            if (fd<0) inet_close(s);
            return fd;
        }
#endif
        if (a != 1) return -97;
        if (c || (b & ~(0x80000u | 0x800u)) != 1) return -93;
        struct endpoint *e = ipc_stream();
        if (!e) return -12;
        int fd = new_fd((struct descriptor){.socket=e,.nonblock=!!(b&0x800)},!!(b&0x80000));
        if (fd<0) ipc_close(e);
        return fd;
    }
    case 42: case 43: case 49: case 50: case 51: case 52: case 288: {
        struct descriptor *fd = descriptor(a);
        if (!fd) return -9;
        if (!fd->socket || fd->pipe) return -88;
        if (nr==51 || nr==52) return ipc_name(fd->socket,b,c,nr==52);
        if (nr==50) return ipc_listen(fd->socket,b);
        if (nr==42 || nr==49) {
            char path[512];
            int err = socket_address(b,c,path,nr==42);
            if (err) return err;
            if (nr==49) return ipc_bind(fd->socket,path,0777 & ~current->leader->filesystem->umask);
            err = ipc_connect(fd->socket,fs_lookup(path));
            if (!err) wake_io();
            if (err==-11 && !fd->nonblock) current->state=io_wait;
            return err;
        }
        unsigned flags = nr==43 ? 0 : more->fourth;
        if (flags & ~(0x80000u | 0x800u)) return -22;
        struct endpoint *peer;
        int err = ipc_accept(fd->socket,&peer,b,c);
        if (err) {
            if (err==-11 && !fd->nonblock) current->state=io_wait;
            return err;
        }
        int accepted = new_fd((struct descriptor){.socket=peer,.nonblock=!!(flags&0x800)},!!(flags&0x80000));
        if (accepted<0) ipc_close(peer);
        wake_io();
        return accepted;
    }
    case 44: case 45: case 46: case 47: case 48: case 54: case 55: {
        struct descriptor *fd = descriptor(a);
        if (!fd) return -9;
        if (!fd->socket || fd->pipe) return -88;
        if (nr == 48) {
            long n = ipc_shutdown(fd->socket, b);
            if (!n) wake_io();
            return n;
        }
        if (nr == 44 || nr == 45) {
            if (more->fourth & ~(64u|16384u)) return -95;
            if (more->fifth) return nr == 44 ? -106 : -95;
            return nr == 44 ? ipc_write(fd->socket, b, c) : ipc_read(fd->socket, b, c);
        }
        if (nr == 55) return ipc_get_option(fd->socket,b,c,more->fourth,more->fifth);
        if (nr == 54) return ipc_option(fd->socket, b, c, more->fourth, more->fifth);
        return ipc_message(fd->socket, b, c, nr == 46);
    }
    case 53: return socket_pair(a, b, c, more->fourth, 0);
    case 5:
        if (descriptor(a) && descriptor(a)->ns_handle) return ns_stat(descriptor(a)->ns,descriptor(a)->pid_inode,b);
        return descriptor(a) ? descriptor_stat(descriptor(a), b) : -9;
    case 9: {
        struct descriptor *fd = descriptor(more->fifth);
        return mmap_user(a, b, c, more->fourth, fd && !fd->ram ? &fd->file : 0,
                         fd ? fd->ram : 0, fd && fd->read_only, more->sixth);
    }
    case 10: return protect(a, b, c);
    case 11: return unmap(a, b);
    case 12: {
        if (a >= brk_base && a <= brk_base + 64 * 1024 * 1024) {
            uintptr_t low = (brk_end + PAGE - 1) & ~(uintptr_t)(PAGE - 1);
            uintptr_t high = (a + PAGE - 1) & ~(uintptr_t)(PAGE - 1);
            if (a >= brk_end && (high == low || map_segment(low, high-low, 1, 0))) brk_end = a;
        }
        return brk_end;
    }
    case 13: { /* rt_sigaction */
        if (!a || a > 64 || more->fourth != 8 || (b && (a == 9 || a == 19))) return -22;
        struct signal_action next;
        if (b && !user_copy(b, &next, sizeof next, 0)) return -14;
        if (c && !user_copy(c, &actions[a], sizeof next, 1)) return -14;
        if (b) actions[a] = next;
        return 0;
    }
    case 14: { /* rt_sigprocmask */
        if (more->fourth != 8 || (b && a > 2)) return -22;
        uint64_t mask;
        if (b && !user_copy(b, &mask, sizeof mask, 0)) return -14;
        if (c && !user_copy(c, &blocked_signals, sizeof mask, 1)) return -14;
        if (b) {
            mask &= ~((1ul << 8) | (1ul << 18));
            if (a == 0) blocked_signals |= mask;
            if (a == 1) blocked_signals &= ~mask;
            if (a == 2) blocked_signals = mask;
        }
        return 0;
    }
    case 131: {
        struct alternate_stack next;
        if (a) {
            if (!user_copy(a, &next, sizeof next, 0)) return -14;
            if (next.flags != 0 && next.flags != 2) return -22;
            if (!next.flags && next.size < 2048) return -12;
        }
        if (b && !user_copy(b, &alt_stack, sizeof next, 1)) return -14;
        if (a) alt_stack = next;
        return 0;
    }
    case 19: case 20: {
        struct descriptor *fd=descriptor(a);
        int write=nr==20;
        if (!fd || (write ? fd->read_only : fd->write_only)) return -9;
        if (c>1024) return -22;
        size_t total=0;
        for (size_t i=0; i<c; ++i) {
            uint64_t v[2];
            if (!user_copy(b+i*sizeof v,v,sizeof v,0)) return -14;
            if (v[1]>INT64_MAX-total) return -22;
            total+=v[1];
        }
        if (!total) return 0;
        if (fd->socket) return ipc_iov(fd->socket,b,c,total,write);
        size_t done=0;
        for (size_t i=0; i<c; ++i) {
            uint64_t v[2];
            if (!user_copy(b+i*sizeof v,v,sizeof v,0)) return done ? (long)done : -14;
            if (!v[1]) continue;
            long n=dispatch(write ? 1 : 0,a,v[0],v[1],more);
            if (n<0) {
                if (done && current->state==io_wait) current->state=runnable;
                return done ? (long)done : n;
            }
            done+=n;
            if ((uint64_t)n<v[1]) break;
        }
        return done;
    }
    case 24: return 0; /* next_task schedules another runnable task after the syscall. */
    case 137: case 138: { /* statfs, fstatfs */
        if (nr==137) {
            char path[512];
            int error = resolve_at(-100,a,path,1);
            if (error) return error;
            if (!lookup_path(path)) return -2;
        } else if (!descriptor(a)) return -9;
        /* Root disk writes use the same page pool as tmpfs nodes. */
        uint64_t total, free_bytes;
        guest_memory(&total,&free_bytes);
        uint64_t st[15] = {0x01021994, PAGE, total/PAGE, free_bytes/PAGE,
                           free_bytes/PAGE, total/PAGE, free_bytes/PAGE, 1,
                           255, PAGE, 0x20};
        return user_copy(b,st,sizeof st,1) ? 0 : -14;
    }
    case 221: {
        struct descriptor *fd = descriptor(a);
        if (!fd) return -9;
        if (fd->pipe || fd->socket || fd->inet) return -29;
        return more->fourth <= 5 && (int64_t)c >= 0 ? 0 : -22;
    }
    case 62: { /* kill: probe a process or terminate a guest helper. */
        if (b > 64) return -22;
        if ((int)a <= 0) return -95;
        for (unsigned i = 0; i < TASK_COUNT; ++i) {
            struct task *t = tasks+i;
            if (t->state==unused || t!=t->leader || visible_pid(&t->identity)!=(int)a) continue;
            if (!b || t->state==zombie) return 0;
            if (b!=9 && t->signals[b].handler==1) return 0;
            if (b!=9 && (b!=15 || t->signals[b].handler || (t->sigmask & (1ul<<(b-1))))) return -95;
            if (t->identity.depth && scope_id(&t->identity)==t->pid &&
                scope_id(&current->identity)==t->pid) return -1;
            t->terminate_signal = b;
            t->state = runnable;
            return 0;
        }
        return -3;
    }
    case 434: {
        if ((int)a <= 0 || b) return -22;
        for (unsigned i = 0; i < TASK_COUNT; ++i) {
            struct task *t = tasks+i;
            if (t->state != unused && t->leader == t && visible_pid(&t->identity) == (int)a)
                return new_fd((struct descriptor){.process_id=t->pid, .read_only=1}, 1);
        }
        return -3;
    }
    case 436: {
        unsigned first = a, last = b;
        if (first > last || (c & ~4u)) return -22;
        for (unsigned i = first; i < FD_COUNT && i <= last; ++i) {
            if (!descriptor(i)) continue;
            if (c & 4) files[i].cloexec = 1;
            else close_fd(i);
        }
        return 0;
    }
    case 90: case 91: case 268: {
        struct fs_node *node;
        if (nr == 91) {
            struct descriptor *fd = descriptor(a);
            if (!fd) return -9;
            node = fd->node;
        } else {
            char path[512];
            int err = resolve_at(nr==90 ? -100 : (int)a, nr==90 ? a : b, path, 1);
            if (err) return err;
            node = lookup_path(path);
            if (!node) return -2;
        }
        if (!node || node->uid != 1000) return -1;
        node->mode = (node->mode & 0170000) | ((nr==268 ? c : b) & 07777);
        return 0;
    }
    case 280: { /* utimensat */
        if (more->fourth & ~256u) return -22;
        struct fs_node *node;
        if (b) {
            char path[512];
            int err = resolve_at((int)a, b, path, !(more->fourth & 256));
            if (err) return err;
            node = lookup_path(path);
            if (!node) return -2;
        } else {
            struct descriptor *fd = descriptor(a);
            if (!fd) return -9;
            node = fd->node;
            if (!node) return -22;
        }
        const int64_t now_flag = (1L<<30)-1, omit = now_flag-1;
        int64_t times[4] = {0, now_flag, 0, now_flag};
        if (c && !user_copy(c, times, sizeof times, 0)) return -14;
        if (times[1] == omit && times[3] == omit) return 0;
        if (node->uid != 1000) {
            if (times[1] != now_flag || times[3] != now_flag) return -1;
            if (!(fs_permissions(node) & 2)) return -13;
        }
        uint64_t now = solo5_clock_wall();
        for (unsigned i = 0; i < 4; i += 2) {
            if (times[i+1] == omit) continue;
            if (times[i+1] == now_flag) {
                times[i] = now / 1000000000;
                times[i+1] = now % 1000000000;
            } else if (times[i+1] < 0 || times[i+1] >= 1000000000) return -22;
        }
        for (unsigned i = 0; i < 4; i += 2) {
            if (times[i+1] == omit) continue;
            node->times[i] = times[i];
            node->times[i+1] = times[i+1];
        }
        node->times[4] = now / 1000000000;
        node->times[5] = now % 1000000000;
        return 0;
    }
    case 4: case 6: case 21: case 262: case 83: case 258: {
        char path[512];
        int at = nr == 262 || nr == 258;
        if (nr == 262 && (more->fourth & 0x1000)) {
            char first;
            if (!user_copy(b, &first, 1, 0)) return -14;
            if (!first) {
                struct descriptor *fd = descriptor(a);
                return fd ? descriptor_stat(fd, c) : -9;
            }
        }
        int error = resolve_at(at ? (int)a : -100, at ? b : a, path, nr==4 || nr==21 || (nr==262 && !(more->fourth & 256)));
        if (error) return error;
        struct fs_node *node;
        if (nr == 83 || nr == 258) return fs_create(path, 0040000 | ((at ? c : b) & 01777 & ~current->leader->filesystem->umask), &node);
        if (string_equal(path,"/proc/self/ns/user") || string_equal(path,"/proc/self/ns/pid")) {
            if (nr==21) return (b & 3) ? -13 : 0;
            return ns_stat(current->leader->ns,string_equal(path,"/proc/self/ns/pid") ? 0x300000u+scope_id(&current->identity) : 0,at ? c : b);
        }
        if (ns_path(path) != NS_NONE) {
            if (nr==21) return (b & 1) || ((b & 2) && !current->leader->ns) ? -13 : 0;
            static struct fs_node proc_control = {.ino=0x100001,.mode=0100644,.uid=1000,.gid=1000};
            return file_stat(proc_control.disk,&proc_control,at ? c : b);
        }
        struct descriptor *held=descriptor(proc_fd(path));
        if (held && (nr==4 || (nr==262 && !(more->fourth & 256))))
            return descriptor_stat(held, at ? c : b);
        node = terminal_input && string_equal(path,"/dev/tty") ? &tty_node : lookup_path(path);
        if (!node) return -2;
        if (nr == 21) return b & ~7u ? -22 : (b & ~fs_permissions(node)) ? -13 : 0;
        return file_stat(node->disk, node, at ? c : b);
    }
    case 28: return advise(a, b, c);
    case 39: return guest_pid();
    case 186: return visible_pid(&current->identity);
    case 109: return set_process_group(a,b);
    case 111: return translate_pid(current->leader->pgid);
    case 112:
        if (current->leader->pid == current->leader->pgid) return -1;
        current->leader->pgid = current->leader->sid = current->leader->pid;
        return guest_pid();
    case 121: case 124: {
        for (unsigned i = 0; i < sizeof tasks / sizeof *tasks; ++i) {
            if (!tasks[i].state || (a ? visible_pid(&tasks[i].identity)!=(int)a : tasks+i!=current)) continue;
            return translate_pid(nr==121 ? tasks[i].leader->pgid : tasks[i].leader->sid);
        }
        return -3;
    }
    case 110: return translate_pid(current->leader->parent);
    case 218: current->clear_tid = a; return visible_pid(&current->identity);
    case 118: case 120: {
        int id = ns_id(current->leader->ns,nr==120);
        return user_copy(a, &id, sizeof id, 1) && user_copy(b, &id, sizeof id, 1) &&
               user_copy(c, &id, sizeof id, 1) ? 0 : -14;
    }
    case 102: case 104: case 107: case 108:
        return ns_id(current->leader->ns,nr==104 || nr==108);
    case 97: case 160: case 302: {
        if (nr==302 && a && a!=(unsigned)guest_pid()) return -3;
        unsigned resource=nr==302 ? b : a;
        uintptr_t new=nr==160 ? b : nr==302 ? c : 0;
        uintptr_t old=nr==97 ? b : nr==302 ? more->fourth : 0;
        uint64_t limit[2], requested[2];
        if (resource==2) {
            limit[0]=current->leader->data_limit[0];
            limit[1]=current->leader->data_limit[1];
        } else if (resource==6) {
            limit[0]=current->leader->nproc_limit[0];
            limit[1]=current->leader->nproc_limit[1];
        } else if (resource==9) limit[0]=limit[1]=UINT64_MAX;
        else if (resource==3) limit[0]=limit[1]=STACK_SIZE;
        else if (resource==7) {
            limit[0]=current->leader->nofile_soft;
            limit[1]=current->leader->nofile_hard;
        } else return -22;
        if (new) {
            if (!user_copy(new,requested,sizeof requested,0)) return -14;
            if (requested[0]>requested[1]) return -22;
            if (requested[1]>limit[1]) return -1;
            if (resource!=7 && resource!=2 && resource!=6 && (requested[0]!=limit[0] || requested[1]!=limit[1])) return -95;
        }
        if (old && !user_copy(old,limit,sizeof limit,1)) return -14;
        if (new && resource==2) {
            current->leader->data_limit[0]=requested[0];
            current->leader->data_limit[1]=requested[1];
        }
        if (new && resource==6) {
            current->leader->nproc_limit[0]=requested[0];
            current->leader->nproc_limit[1]=requested[1];
        }
        if (new && resource==7) {
            current->leader->nofile_soft=requested[0];
            current->leader->nofile_hard=requested[1];
        }
        return 0;
    }
    case 201: {
        int64_t seconds=solo5_clock_wall()/1000000000;
        if (a && !user_copy(a,&seconds,sizeof seconds,1)) return -14;
        return seconds;
    }
    case 35: case 230: {
        if (nr==230 && ((a!=0 && a!=1 && a!=7) || b>1)) return -22;
        int64_t ts[2];
        if (!user_copy(nr==35 ? a : c,ts,sizeof ts,0)) return -14;
        if (ts[0]<0 || ts[1]<0 || ts[1]>=1000000000) return -22;
        uint64_t ns=ts[0]>(INT64_MAX-ts[1])/1000000000 ?
                    INT64_MAX : (uint64_t)ts[0]*1000000000u+ts[1];
        uint64_t now=solo5_clock_monotonic();
        if (nr==230 && b) {
            uint64_t clock=a==0 ? solo5_clock_wall() : now;
            ns=ns>clock ? ns-clock : 0;
        }
        if (ns) {
            current->state=sleep_wait;
            current->deadline=now+ns;
        }
        return 0;
    }
    case 74: case 75: {
        struct descriptor *fd=descriptor(a);
        if (!fd) return -9;
        return fd->ram || fd->node ? 0 : -22;
    }
    case 204: {
        if (a && a!=(unsigned)visible_pid(&current->identity)) return -3;
        if (b<8 || b%8) return -22;
        uint64_t mask=1;
        return user_copy(c,&mask,sizeof mask,1) ? 8 : -14;
    }
    case 98: { /* getrusage: the guest accounts CPU time on its single vCPU. */
        uint64_t ns, usage[18] = {0};
        account_cpu();
        if ((int)a == 0) ns = current->leader->process_cpu;
        else if ((int)a == 1) ns = current->thread_cpu;
        else if ((int)a == -1) ns = current->leader->children_cpu;
        else return -22;
        usage[0] = ns/1000000000;
        usage[1] = (ns%1000000000)/1000;
        return user_copy(b,usage,sizeof usage,1) ? 0 : -14;
    }
    case 99: {
        struct {
            int64_t uptime;
            uint64_t loads[3], total, free, shared, buffers, swap, free_swap;
            uint16_t procs, padding[3];
            uint64_t high, free_high;
            uint32_t unit, reserved;
        } info = {.uptime=solo5_clock_monotonic()/1000000000,.unit=1};
        _Static_assert(sizeof info==112,"x86_64 sysinfo size");
        guest_memory(&info.total,&info.free);
        for (unsigned i=0; i<sizeof tasks/sizeof *tasks; ++i)
            if (tasks[i].state!=unused && tasks[i].state!=zombie && tasks[i].state!=exited_leader) ++info.procs;
        return user_copy(a,&info,sizeof info,1) ? 0 : -14;
    }
    case 318: return c & ~3u ? -22 : random_bytes(a,b);
    case 63: {
        static const char uts[6][65] = {"Linux", "mirage", "6.8.0-mirage", "#1 kykeon", "x86_64", "(none)"};
        return user_copy(a, (void *)uts, sizeof uts, 1) ? 0 : -14;
    }
    case 72: {
        struct descriptor *fd = descriptor(a);
        if (!fd) return -9;
        if (trace_syscalls) { guest_log("fcntl "); log_number(b); guest_log(" arg "); log_number(c); guest_log("\n"); }
        switch (b) {
        case 5: case 6: case 7: return fcntl_lock(fd,b,c);
        case 0: case 1030: return c >= current->leader->nofile_soft ? -22 : install_fd(fd, c, b == 1030);
        case 1: return files[(unsigned)a].cloexec;
        case 2: files[(unsigned)a].cloexec = c & 1; return 0;
        case 4: fd->nonblock = !!(c & 0x800); return 0;
        case 3: return (fd->read_only ? 0 : fd->write_only ? 1 : 2) | (fd->nonblock ? 0x800 : 0);
        case 1033:
            if (!fd->ram) return -22;
            if (fd->read_only) return -1;
            return memfile_add_seals(fd->ram, c);
        case 1034: return fd->ram ? (long)memfile_seals(fd->ram) : -22;
        default: return -22;
        }
    }
    case 77: {
        struct descriptor *fd = descriptor(a);
        if (!fd) return -9;
        if (fd->read_only || !fd->ram) return -22;
        return memfile_resize(fd->ram, b);
    }
    case 319: {
        char name[250];
        int err = user_path(a, name, sizeof name);
        if (err) return err;
        if (b & ~3u) return -22;
        struct memory_file *ram = memfile_new(b & 2);
        if (!ram) return -12;
        int fd = new_fd((struct descriptor){.ram=ram}, b & 1);
        memfile_put(ram);
        return fd;
    }
    case 161: {
        if (!(current->effective & (1u<<18))) return -1;
        char path[512];
        int err=resolve_at(-100,a,path,1);
        if (err) return err;
        if (!string_equal(path,"/proc/self/fdinfo")) return -95;
        current->leader->filesystem->rooted=1;
        return 0;
    }
    case 80: {
        char path[512];
        int err=resolve_at(-100,a,path,1);
        if (err) return err;
        struct fs_context *fs = current->leader->filesystem;
        if (fs->rooted) return string_equal(path,"/proc/self/fdinfo") ? 0 : -13;
        if (!string_equal(path,"/")) {
            struct fs_node *node = lookup_path(path);
            if (!node) return -2;
            if ((node->mode & 0170000) != 0040000) return -20;
            if (!(fs_permissions(node) & 1)) return -13;
        }
        size_t i = 0;
        do { fs->cwd[i] = path[i]; } while (path[i++]);
        return 0;
    }
    case 79: { /* getcwd */
        struct fs_context *fs = current->leader->filesystem;
        char *cwd = fs->rooted ? "/" : fs->cwd;
        size_t len = 1;
        while (cwd[len-1]) ++len;
        if (b < len) return -34;
        return user_copy(a, cwd, len, 1) ? (long)len : -14;
    }
    case 82: case 264: case 316: {
        char oldpath[512], newpath[512];
        int err=resolve_at(nr==82 ? -100 : (int)a,nr==82 ? a : b,oldpath,0);
        if (err) return err;
        err=resolve_at(nr==82 ? -100 : (int)c,nr==82 ? b : more->fourth,newpath,0);
        return err ? err : fs_rename(oldpath,newpath,nr==316 ? more->fifth : 0);
    }
    case 84: case 87: case 263: {
        if (nr==263 && (c & ~512u)) return -22;
        char path[512];
        int err=resolve_at(nr==263 ? (int)a : -100,nr==263 ? b : a,path,0);
        return err ? err : fs_unlink(fs_lookup(path),nr==84 || (nr==263 && c==512));
    }
    case 88: case 266: {
        char path[512], target[512];
        int err=user_path(a,target,sizeof target);
        if (err || !target[0]) return err ? err : -2;
        err=resolve_at(nr==88 ? -100 : (int)b,nr==88 ? b : c,path,0);
        if (err) return err;
        struct fs_node *link;
        err=fs_create(path,0120777,&link);
        if (err) return err;
        size_t n=0;
        do { link->target[n]=target[n]; } while (target[n++]);
        link->disk.size=n-1;
        return 0;
    }
    case 89: case 267: {
        char path[512];
        int err=resolve_at(nr==89 ? -100 : (int)a,nr==89 ? a : b,path,0);
        if (err) return err;
        const char *target;
        struct descriptor *held = descriptor(proc_fd(path));
        if (held && held->node) target = held->node->path;
        else if (string_equal(path,"/proc/self/exe")) target=current->leader->executable;
        else {
            struct fs_node *node=fs_lookup(path);
            if (!node) return -2;
            if ((node->mode & 0170000)!=0120000) return -22;
            target=node->target;
        }
        size_t cap=nr==89 ? c : more->fourth, n=0;
        if (!cap) return -22;
        while (n<cap && target[n]) ++n;
        return user_copy(nr==89 ? b : c,(void *)target,n,1) ? (long)n : -14;
    }
    case 125: case 126: {
        struct { unsigned version; int pid; } h;
        if (!user_copy(a,&h,sizeof h,0)) return -14;
        unsigned words = h.version==0x19980330 ? 1 : 2;
        if (words==2 && h.version!=0x20071026 && h.version!=0x20080522) {
            h.version=0x20080522;
            return user_copy(a,&h.version,4,1) ? -22 : -14;
        }
        if (h.pid && h.pid!=visible_pid(&current->identity)) return -1;
        uint32_t data[6] = {current->effective,current->permitted,0,0,0,0};
        if (nr==125) return !b || user_copy(b,data,12*words,1) ? 0 : -14;
        if (!user_copy(b,data,12*words,0)) return -14;
        if (data[1] & ~current->permitted || data[0] & ~data[1] ||
            data[2] || data[3] || data[4] || data[5]) return -1;
        current->effective=data[0];
        current->permitted=data[1];
        return 0;
    }
    case 157:
        if (a==1) { /* PR_SET_PDEATHSIG, for guest helper process cleanup */
            if (b>64) return -22;
            if (b && b!=9 && b!=15) return -95;
            current->parent_death_signal=b;
            return 0;
        }
        if (a==2) return user_copy(b,&current->parent_death_signal,sizeof(int),1) ? 0 : -14;
        if (a==38 && b==1 && !c && !more->fourth && !more->fifth) {
            current->no_new_privs=1;
            return 0;
        }
        if (a==39 && !b && !c && !more->fourth && !more->fifth) return current->no_new_privs;
        return -22;
    case 202: return futex(a, b, c, more->fourth, more->sixth);
    case 96: { /* gettimeofday */
        uint64_t ns = solo5_clock_wall();
        uint64_t tv[2] = {ns / 1000000000, ns % 1000000000 / 1000};
        uint64_t zone = 0;
        if (a && !user_copy(a, tv, sizeof tv, 1)) return -14;
        if (b && !user_copy(b, &zone, sizeof zone, 1)) return -14;
        return 0;
    }
    case 228: case 229: {
        uint64_t ns;
        if (nr==229) {
            if (a>7) return -22;
            if (!b) return 0;
            ns=1;
        } else if (a==2 || a==3) {
            account_cpu();
            ns=a==3 ? current->thread_cpu : current->leader->process_cpu;
        } else if (a == 0 || a == 5) ns = solo5_clock_wall();
        else if (a == 1 || a == 4 || a == 6 || a == 7) ns = solo5_clock_monotonic();
        else return -22;
        uint64_t ts[2] = {ns / 1000000000, ns % 1000000000};
        return user_copy(b, ts, sizeof ts, 1) ? 0 : -14;
    }
    case 158: /* ARCH_SET_FS, process-local TLS on the single-vCPU backend */
        if (a != 0x1002 || (b && !user_range(b, 1))) return -22;
        current->fs = b;
        __asm__ volatile("wrmsr" :: "c"(0xc0000100u), "a"((uint32_t)b), "d"((uint32_t)(b >> 32)));
        return 0;
    case 85: return open_file(-100,a,1|64|512,b);
    case 2: return open_file(-100, a, b, c);
    case 257: return open_file(a, b, c, more->fourth);
    default:
        if (terminal_input && !trace_syscalls) return -38;
        guest_log("Kykeon x86_64: unimplemented syscall ");
        log_number(nr);
        guest_log("\n");
        return -38;
    }
}

long linux_dispatch(uint64_t nr, uintptr_t a, uintptr_t b, size_t c, const struct extra_args *more)
{
    long result = dispatch(nr, a, b, c, more);
    if (trace_syscalls && result < 0) {
        guest_log("syscall "); log_number(nr); guest_log(" errno "); log_number(-result);
        if (nr==9 || nr==10) {
            guest_log(" addr "); log_number(a); guest_log(" size "); log_number(b);
            guest_log(" prot "); log_number(c);
        }
        if (nr == 9) {
            guest_log(" fd "); log_number(more->fifth); guest_log(" flags "); log_number(more->fourth);
        }
        guest_log("\n");
    }
    return result;
}

_Static_assert(__builtin_offsetof(struct user_frame, ip) == 624, "syscall frame layout");

static void copy_bytes(void *dest, const void *src, size_t n)
{
    volatile uint8_t *d = dest;
    const uint8_t *s = src;
    for (size_t i = 0; i < n; ++i) d[i] = s[i];
}

static long fork_process(struct user_frame *f, uint64_t flags, uintptr_t stack, uintptr_t ctid, uintptr_t ptid, uintptr_t tls)
{
    int new_user = !!(flags & 0x10000000ul);
    int new_pid=!!(flags & 0x20000000ul);
    if (new_pid && !new_user && !(current->effective & (1u<<21))) return -1;
    if (new_pid && current->identity.depth>=32) return -28;
    flags &= ~0x30000000ul;
    if ((new_user || new_pid) && flags!=17) return -22;
    /* fork(2) and glibc's SIGCHLD clone with optional child TID stores. */
    int vfork = (flags & 0x4100) == 0x4100; /* CLONE_VM | CLONE_VFORK */
    uint64_t supported = 0x1000000ul | 0x200000ul | 255ul | (vfork ? 0x4100ul : 0) | (1ul << 32);
    if (vfork) supported |= 0x80000;
    supported |= 0x200; /* CLONE_FS */
    const unsigned thread_flags = 0x10000 | 0x100 | 0x200 | 0x400 | 0x800;
    int thread = (flags & thread_flags) == thread_flags;
    if (thread) {
        if (flags & ~(thread_flags | 0x400000ul /* obsolete CLONE_DETACHED */ | 0x40000ul | 0x80000ul | 0x100000ul | 0x200000ul | 0x1000000ul)) return -38;
        if (!stack || stack > USER_LIMIT || stack <= USER_TEXT ||
            ((flags & 0x80000) && tls >= USER_LIMIT)) return -22;
    } else if ((flags & 255) != 17 || (flags & ~supported)) return -38;
    struct task *child = 0;
    unsigned count=1;
    for (unsigned i=1; i<TASK_COUNT; ++i) {
        if (tasks[i].state!=unused) ++count;
        else if (!child) child=tasks+i;
    }
    if (!child || count>=current->leader->nproc_limit[0]) return -11;
    struct address_space *space = (vfork || thread) ? current->space : fork_address_space();
    if (!space) return -12;
    int pid = next_pid;
    if (flags & 0x1000000u) {
        switch_address_space(space);
        int ok = user_copy(ctid, &pid, sizeof pid, 1);
        switch_address_space(current->space);
        if (!ok) { if (!vfork && !thread) release_address_space(space); return -14; }
    }
    if ((flags & 0x100000) && !user_copy(ptid, &pid, sizeof pid, 1)) return -14;
    struct user_ns *ns = current->leader->ns;
    if (new_user) {
        int err = ns_enter(ns,&ns);
        if (err) { release_address_space(space); return err; }
    } else if (!thread && ns) retain_frame(ns);
    struct fs_context *fs=current->leader->filesystem;
    if (!thread) {
        if (flags & 0x200) retain_frame(fs);
        else {
            fs=alloc_frame();
            if (!fs) {
                if (ns) release_frame(ns);
                if (!vfork) release_address_space(space);
                return -12;
            }
            *fs=*current->leader->filesystem;
        }
    }
    copy_bytes(child, current->leader, sizeof *child);
    child->filesystem=fs;
    child->ns = ns;
    child->effective = new_user ? NS_CAPS : current->effective;
    child->permitted = new_user ? NS_CAPS : current->permitted;
    child->no_new_privs = current->no_new_privs;
    child->creator_tid=thread ? current->creator_tid : current->pid;
    child->parent_death_signal=0;
    child->execed = 0;
    child->state = runnable;
    child->io_deadline=0;
    child->polling = child->timed_out = child->masked_poll = 0;
    child->fs = (flags & 0x80000) ? tls : current->fs;
    child->sigmask = current->sigmask;
    child->alt = thread ? (struct alternate_stack){0,2,0,0} : current->alt;
    child->leader = thread ? current->leader : child;
    child->pid = next_pid++;
    child->thread_cpu=child->process_cpu=child->children_cpu=0;
    child->identity.global=child->pid;
    if (new_pid) child->identity.scopes[child->identity.depth++]=child->pid;
    child->parent = current->leader->pid;
    child->space = space;
    child->clear_tid = flags & 0x200000u ? ctid : 0;
    child->borrowing = vfork ? current->pid : 0;
    if (flags & (1ul << 32))
        for (unsigned i = 0; i < 65; ++i)
            if (child->signals[i].handler != 1) child->signals[i] = (struct signal_action){0};
    for (unsigned i = 0; i < FD_COUNT; ++i)
        if (!thread && child->fds[i].object) ++child->fds[i].object->refs;
    copy_bytes(&child->frame, f, sizeof *f);
    child->frame.ax = 0;
    if (stack) child->frame.sp = stack;
    if (vfork) current->state = vfork_wait;
    return pid;
}

struct exec_args {
    char *argv[255], *envp[255];
    unsigned argc, envc;
};
_Static_assert(sizeof(struct exec_args) <= PAGE, "exec vectors fit in a frame");

static int copy_vector(uintptr_t address, char **out, unsigned *count)
{
    if (!address) return 0;
    for (;;) {
        uintptr_t ptr;
        if (!user_copy(address, &ptr, sizeof ptr, 0)) return -14;
        if (!ptr) return 0;
        if (*count == 255) return -7;
        char *str = alloc_frame();
        if (!str) return -12;
        out[(*count)++] = str;
        int err = user_path(ptr, str, PAGE);
        if (err) return err == -36 ? -7 : err;
        address += sizeof ptr;
    }
}

static void detach_space(struct task *t)
{
    if (t->borrowing) {
        for (unsigned i = 0; i < sizeof tasks / sizeof *tasks; ++i)
            if (tasks[i].pid == t->borrowing && tasks[i].state == vfork_wait) tasks[i].state = runnable;
        t->borrowing = 0;
    } else release_address_space(t->space);
}

static int other_threads(struct task *t)
{
    for (unsigned i = 0; i < sizeof tasks / sizeof *tasks; ++i)
        if (tasks+i != t && tasks[i].state != unused && tasks[i].state != exited_leader &&
            tasks[i].leader == t->leader) return 1;
    return 0;
}

static void retire_pid_namespace(struct task *init)
{
    unsigned depth=init->identity.depth;
    if (!depth || scope_id(&init->identity)!=init->pid) return;
    for (unsigned i=1; i<sizeof tasks/sizeof *tasks; ++i) {
        struct task *t=tasks+i;
        if (t->state==unused || t->leader==init || t->identity.depth<depth ||
            t->identity.scopes[depth-1]!=init->pid) continue;
        if (t==t->leader && t->state!=zombie) {
            for (unsigned j=0; j<FD_COUNT; ++j)
                if (t->fds[j].object) {
                    unlock_file(lock_file(t->fds[j].object),t->pid);
                    fd_drop(t->fds[j].object);
                }
            release_frame(t->filesystem);
            if (t->ns) release_frame(t->ns);
            if (t->space && !t->borrowing) release_address_space(t->space);
        }
        t->space=0;
        t->state=unused;
    }
}

static int exec_process(struct user_frame *f)
{
    if (current->leader->filesystem->rooted) return -13;
    if (current != current->leader || other_threads(current)) return -95;
    char requested[512];
    int err = resolve_at(-100, f->di, requested, 1);
    if (err) return err;
    const char *path = string_equal(requested, "/proc/self/exe") ? current->leader->executable : requested;
    struct disk_file file;
    if (!find_file(path, &file)) return -2;
    struct exec_args *args = alloc_frame();
    if (!args) return -12;
    err = copy_vector(f->si, args->argv, &args->argc);
    if (!err) err = copy_vector(f->dx, args->envp, &args->envc);
    struct address_space *space = 0;
    uintptr_t ip, sp;
    if (!err) {
        space = new_address_space();
        if (!space) err = -12;
    }
    if (!err) {
        switch_address_space(space);
        err = load_program(path, (const char *const *)args->argv, args->argc,
                           (const char *const *)args->envp, args->envc, &ip, &sp);
        if (err) { switch_address_space(current->space); release_address_space(space); }
    }
    for (unsigned i = 0; i < args->argc; ++i) release_frame(args->argv[i]);
    for (unsigned i = 0; i < args->envc; ++i) release_frame(args->envp[i]);
    release_frame(args);
    if (err) return err;
    detach_space(current);
    current->execed=1;
    current->space = space;
    if (path == requested) {
        unsigned i = 0;
        do { current->leader->executable[i] = requested[i]; } while (requested[i++]);
    }
    if (!current->leader->ns || current->no_new_privs || ns_id(current->leader->ns,0)!=0)
        current->effective = current->permitted = 0;
    current->fs = current->clear_tid = 0;
    __asm__ volatile("wrmsr" :: "c"(0xc0000100u), "a"(0), "d"(0));
    brk_end = brk_base;
    for (unsigned i = 0; i < FD_COUNT; ++i) if (files[i].cloexec) close_fd(i);
    for (unsigned i = 0; i < 65; ++i)
        if (actions[i].handler != 1) actions[i] = (struct signal_action){0};
    alt_stack = (struct alternate_stack){0,2,0,0};
    volatile uint8_t *bytes = (void *)f;
    for (size_t i = 0; i < sizeof *f; ++i) bytes[i] = 0;
    f->fx[0] = 0x7f; f->fx[1] = 3;
    f->fx[24] = 0x80; f->fx[25] = 0x1f;
    f->flags = 2; f->sp = sp; f->ip = ip; f->cs = USER_CS; f->ss = USER_DS;
    if (trace_syscalls) { guest_log("exec "); guest_log(current->leader->executable); guest_log("\n"); }
    return 0;
}

static long wait_child(int pid, uintptr_t status, unsigned options, uintptr_t usage, int siginfo)
{
    if (pid != -1 && pid <= 0) return -22;
    if (siginfo) {
        if (!(options&4) || options & ~(1u|4u|0x1000000u)) return -22;
    } else if (options & ~1u) return -22;
    struct {
        int signal, error, code, pad, pid, uid, status, align;
        uint64_t utime, stime;
        char padding[80];
    } info={0};
    _Static_assert(sizeof info==128,"x86_64 child siginfo size");
    int found = 0;
    for (unsigned i = 1; i < sizeof tasks / sizeof *tasks; ++i) {
        struct task *child = tasks+i;
        if (child->state == unused || child != child->leader || child->parent != current->leader->pid ||
            (pid != -1 && visible_pid(&child->identity) != pid)) continue;
        found = 1;
        if (child->state != zombie) continue;
        uint64_t cpu = child->process_cpu + child->children_cpu;
        uint64_t times[18] = {cpu/1000000000, (cpu%1000000000)/1000};
        int visible=visible_pid(&child->identity);
        if (usage && !user_copy(usage,times,sizeof times,1)) return -14;
        if (siginfo) {
            info.signal=17;
            info.code=(child->status & 127) ? 2 : 1;
            info.pid=visible;
            info.uid=guest_id(1000,0);
            info.status=(child->status & 127) ? child->status & 127 : child->status >> 8;
            if (status && !user_copy(status,&info,sizeof info,1)) return -14;
        } else if (status && !user_copy(status,&child->status,sizeof child->status,1)) return -14;
        if (!(options&0x1000000u)) {
            current->leader->children_cpu += cpu;
            child->state=unused;
        }
        return siginfo ? 0 : visible;
    }
    if (!found) return -10;
    if ((options&1) && siginfo && status && !user_copy(status,&info,sizeof info,1)) return -14;
    if (!(options & 1)) current->state = waiting;
    return 0;
}

static struct task *next_task(void)
{
    const unsigned count = sizeof tasks / sizeof *tasks;
    for (;;) {
        uint64_t now = solo5_clock_monotonic();
        uint64_t earliest = timer_count ? expire_timers(now) : UINT64_MAX;
#ifdef KYKEON_NETWORK
        static uint64_t next_poll;
        if (network_online && now>=next_poll) {
            if (network_pump()) wake_io();
            next_poll=now+1000000;
        }
#endif
        struct task *next = 0;
        unsigned i = current - tasks;
        for (unsigned j = 0; j < count; ++j) {
            i = (i+1) % count;
            struct task *t = tasks+i;
            if (t->state==io_wait && t->io_deadline) {
                if (now>=t->io_deadline) t->state=runnable;
                else if (earliest>t->io_deadline) earliest=t->io_deadline;
            }
            if (t->state == futex_wait || t->state == poll_wait || t->state == sleep_wait) {
                if (t->deadline <= now) {
                    t->timed_out = t->state == futex_wait;
                    t->state = runnable;
                } else if (t->deadline < earliest) earliest = t->deadline;
            }
            if (!next && t->state == runnable) next = t;
        }
        if (next) return next;
#ifdef KYKEON_NETWORK
        if (network_online) {
            account_cpu();
            network_wait(earliest);
            next_poll=0;
            running_since=solo5_clock_monotonic();
            continue;
        }
#endif
        if (earliest==UINT64_MAX) return 0;
        account_cpu();
        solo5_yield(earliest, 0);
        running_since=solo5_clock_monotonic();
    }
}

int task_syscall(struct user_frame *f)
{
    if (!current->space) {
        current->space = initial_address_space();
        current->filesystem=alloc_frame();
        if (!current->filesystem) return 1;
        current->filesystem->umask=022;
        const char *cwd = fs_lookup("/home/agent/work") ? "/home/agent/work" : "/";
        size_t i = 0;
        do { current->filesystem->cwd[i] = cwd[i]; } while (cwd[i++]);
    }
    account_cpu();
    unsigned nr = f->ax;

    int exit_signal = 0;
    long result = 0;
    if (nr == 56 || nr == 57 || nr == 58) {
        result = fork_process(f, nr == 56 ? f->di : nr == 57 ? 17 : 0x4111,
                              nr == 56 ? f->si : 0, f->r10, f->dx, f->r8);
    } else if (nr == 435) {
        struct { uint64_t flags, pidfd, ctid, ptid, sig, stack, size, tls, tids, ntids, cgroup; } args = {0};
        if (f->si < 64 || f->si > sizeof args) result = -22;
        else if (!user_copy(f->di, &args, f->si, 0)) result = -14;
        else if (args.sig > 255 || args.ntids || args.size > UINT64_MAX - args.stack) result = -22;
        else result = fork_process(f, args.flags | args.sig, args.stack + args.size, args.ctid, args.ptid, args.tls);
    }
    else if (nr == 272) {
        if (f->di != 0x10000000u) result = -22;
        else if (other_threads(current)) result = -1;
        else {
            struct user_ns *ns;
            result = ns_enter(current->leader->ns,&ns);
            if (!result) {
                if (current->leader->ns) release_frame(current->leader->ns);
                current->leader->ns = ns;
                current->effective = current->permitted = NS_CAPS;
            }
        }
    }
    else if (nr == 59) result = exec_process(f);
    else if (nr == 61) result = wait_child(f->di, f->si, f->dx, f->r10,0);
    else if (nr==247) {
        if (f->di==3) {
            struct descriptor *fd = descriptor(f->si);
            int pid = fd ? translate_pid(fd->process_id) : 0;
            result = !fd || !fd->process_id ? -9 : !pid ? -10 :
                wait_child(pid, f->dx, f->r10, f->r8, 1);
        } else if (f->di!=0 && f->di!=1) result=-22;
        else result=wait_child(f->di==0 ? -1 : (int)f->si,f->dx,f->r10,f->r8,1);
    }
    else if (nr == 60 || nr == 231) {
exit_task:;
        struct task *leader = current->leader;
        if (trace_syscalls) {
            guest_log("exit tid "); log_number(current->pid); guest_log(" status "); log_number(f->di & 255); guest_log("\n");
        }
        if (current->clear_tid) {
            int zero = 0;
            if (user_copy(current->clear_tid, &zero, sizeof zero, 1))
                futex(current->clear_tid, 1, 1, 0, 0);
        }
        int group_exit=nr==231 || !other_threads(current);
        for (unsigned i=0;i<TASK_COUNT;++i) {
            struct task *child=tasks+i;
            if (child->state==unused || child->state==zombie || !child->creator_tid) continue;
            int orphaned=child->creator_tid==current->pid;
            if (!orphaned && group_exit)
                for (unsigned j=0;j<TASK_COUNT;++j)
                    if (tasks[j].state!=unused && tasks[j].leader==leader && tasks[j].pid==child->creator_tid)
                        orphaned=1;
            if (!orphaned) continue;
            child->creator_tid=0;
            int sig=child->parent_death_signal;
            if (sig==9 || (sig==15 && !child->leader->signals[sig].handler &&
                           !(child->sigmask & (1ul<<(sig-1))))) {
                child->leader->terminate_signal=sig;
                child->state=runnable;
            }
        }
        if (!group_exit) {
            current->state = current == leader ? exited_leader : unused;
            current->status = (f->di & 255) << 8;
        } else {
            if (leader == tasks) return exit_signal ? 128+exit_signal : (int)(f->di & 255);
            retire_pid_namespace(leader);
            for (unsigned i = 0; i < sizeof tasks / sizeof *tasks; ++i)
                if (tasks+i != leader && tasks[i].leader == leader) tasks[i].state = unused;
            for (unsigned i = 0; i < FD_COUNT; ++i) if (descriptor(i)) close_fd(i);
            release_frame(leader->filesystem);
            if (leader->ns) { release_frame(leader->ns); leader->ns=0; }
            if (leader->borrowing) {
                detach_space(leader);
                leader->space = 0;
            }
            if (leader->state != exited_leader || nr == 231)
                leader->status = exit_signal ? exit_signal : (int)(f->di & 255) << 8;
            leader->state = zombie;
            wake_io();
            for (unsigned i = 0; i < sizeof tasks / sizeof *tasks; ++i) {
                if (tasks[i].state!=unused && tasks[i].parent==leader->pid) {
                    int reaper=scope_id(&leader->identity);
                    tasks[i].parent=reaper && reaper!=leader->pid ? reaper : 1;
                }
                if (tasks[i].state == waiting && tasks[i].leader->pid == leader->parent)
                    tasks[i].state = runnable;
            }
        }
    } else {
        struct extra_args args = {f->r10,f->r9,f->r8};
        result = linux_dispatch(nr, f->di, f->si, f->dx, &args);
    }
    if (trace_syscalls && (nr==56 || nr==435) && result<0) {
        guest_log("clone errno "); log_number(-result); guest_log(" arg "); log_number(f->di); guest_log("\n");
    }
    if (nr == 0 || nr == 1 || nr == 19 || nr == 20 || (nr >= 44 && nr <= 47)) {
        struct descriptor *fd = descriptor(f->di);
        if (fd && (fd->socket || fd->inet)) {
            /* An unsuccessful write can be the transition to a full TCP
             * queue. Sample that edge before the scheduler processes ACKs. */
            if (result == -11 && fd->inet) {
                for (unsigned i=0; i<watch_count; ++i)
                    if (watches[i].target==fd) watch_ready(watches+i);
            }
            if (result == -11 && !fd->nonblock && (!(nr >= 44 && nr <= 47) || !((nr <= 45 ? f->r10 : f->dx) & 64)))
            {
                int write=nr==1 || nr==20 || nr==44 || nr==46;
                uint64_t duration=fd->socket_timeout[write];
                uint64_t now=solo5_clock_monotonic();
                if (duration && !current->io_deadline) current->io_deadline=now+duration;
                if (!current->io_deadline || now<current->io_deadline) current->state=io_wait;
                else current->io_deadline=0;
            } else {
                current->io_deadline=0;
                if (result>=0) wake_io();
            }
        }
    }
    if (current->state == waiting || current->state == io_wait || current->state == poll_wait) f->ip -= 2; /* retry SYSCALL after child exit */
    else f->ax = result;
    struct task *next = next_task();
    if (!next) { guest_log("Kykeon: no runnable guest task\n"); return 1; }
    if (next != current) {
        struct task *prev = current;
        copy_bytes(&prev->frame, f, sizeof *f);
        account_cpu();
        current = next;
        switch_address_space(current->space);
        struct task *owner = prev->leader;
        if (owner->state == zombie && owner->space) {
            release_address_space(owner->space);
            owner->space = 0;
        }
        __asm__ volatile("wrmsr" :: "c"(0xc0000100u), "a"((uint32_t)current->fs),
                         "d"((uint32_t)(current->fs >> 32)));
        copy_bytes(f, &current->frame, sizeof *f);
    }
    if (current->leader->terminate_signal) {
        exit_signal = current->leader->terminate_signal;
        current->leader->terminate_signal = 0;
        nr = 231;
        goto exit_task;
    }
    if (current->timed_out) {
        f->ax = -110;
        current->timed_out = 0;
    }
    return -1;
}
