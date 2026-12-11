#include "process.h"
#include "ipc.h"

#define QUEUE_BYTES 65536
#define QUEUE_FRAMES 64
#define MAX_IOV 1024
#define MSG_PEEK 2
#define MSG_CTRUNC 8
#define MSG_TRUNC 32
#define MSG_DONTWAIT 64
#define MSG_EOR 128
#define MSG_CMSG_CLOEXEC 0x40000000u
#define MAX_RIGHTS 253
struct rights { unsigned count; struct descriptor *objects[MAX_RIGHTS]; };
struct cmsg_header { uint64_t len; int level, type; };
#define MSG_NOSIGNAL 16384

struct chunk {
    struct chunk *next;
    struct rights *rights;
    unsigned offset, size;
    int last, credentials;
    struct pid_label sender;
    uint8_t data[PAGE - 32 - sizeof(struct pid_label)];
};
_Static_assert(sizeof(struct chunk) == PAGE, "IPC frame size");
struct endpoint {
    struct endpoint *peer;
    struct fs_node *bound, *local_name, *remote_name;
    struct endpoint *pending, *last, *next;
    int listening, backlog, pending_count, connected;
    struct pid_label listen_pid, peer_pid;
    struct chunk *head, *tail;
    size_t queued;
    unsigned frames;
    int type, passcred, shut_read, shut_write;
};

struct vector { uintptr_t base; size_t length; };
struct message {
    uintptr_t name;
    uint32_t namelen, pad;
    uintptr_t iov;
    size_t count;
    uintptr_t control;
    size_t controllen;
    unsigned flags, pad2;
};
_Static_assert(sizeof(struct message) == 56, "x86_64 msghdr");
struct cursor {
    struct vector v;
    uintptr_t next;
    size_t remaining;
};

static int transfer(struct cursor *c, uint8_t *buffer, size_t len, int to_user)
{
    while (len) {
        while (!c->v.length) {
            if (!c->remaining || !user_copy(c->next, &c->v, sizeof c->v, 0)) return 0;
            c->next += sizeof c->v;
            --c->remaining;
        }
        size_t n = len < c->v.length ? len : c->v.length;
        if (!user_copy(c->v.base, buffer, n, to_user)) return 0;
        c->v.base += n;
        c->v.length -= n;
        len -= n;
        buffer += n;
    }
    return 1;
}

struct endpoint *ipc_stream(void)
{
    struct endpoint *e = alloc_frame();
    if (e) e->type = 1;
    return e;
}

int ipc_bind(struct endpoint *e, const char *path, unsigned mode)
{
    if (e->bound || e->connected || e->type != 1) return -22;
    struct fs_node *node;
    int err = fs_create(path,0140000 | mode,&node);
    if (err) return err == -17 ? -98 : err;
    fs_hold(node);
    e->bound = e->local_name = node;
    node->socket = e;
    return 0;
}

int ipc_listen(struct endpoint *e, int backlog)
{
    if (!e->bound || e->connected) return -22;
    e->listening = 1;
    e->listen_pid = guest_sender();
    e->backlog = backlog < 1 ? 1 : backlog > 64 ? 64 : backlog;
    return 0;
}

int ipc_connect(struct endpoint *e, struct fs_node *node)
{
    if (e->connected) return -106;
    if (!node) return -2;
    if (!(fs_permissions(node) & 2)) return -13;
    struct endpoint *listener = node->socket;
    if (!listener || !listener->listening) return -111;
    if (e->listening || e->type != 1) return -22;
    if (listener->pending_count >= listener->backlog) return -11;
    struct endpoint *server = ipc_stream();
    if (!server) return -12;
    server->peer = e;
    e->peer = server;
    fs_hold(node);
    fs_hold(node);
    fs_hold(e->local_name);
    server->local_name = e->remote_name = node;
    server->remote_name = e->local_name;
    server->connected = e->connected = 1;
    server->peer_pid = guest_sender();
    e->peer_pid = listener->listen_pid;
    if (listener->last) listener->last->next = server;
    else listener->pending = server;
    listener->last = server;
    ++listener->pending_count;
    return 0;
}

int ipc_name(struct endpoint *e, uintptr_t addr, uintptr_t len_ptr, int peer)
{
    struct { uint16_t family; char path[108]; } name = {.family=1};
    if (peer && !e->connected) return -107;
    struct fs_node *node = peer ? e->remote_name : e->local_name;
    unsigned len=2, cap;
    if (node) {
        while (len-2 < sizeof name.path && node->path[len-2]) {
            name.path[len-2]=node->path[len-2];
            ++len;
        }
        if (len<sizeof name) ++len;
    }
    if (!user_copy(len_ptr,&cap,sizeof cap,0) ||
        !user_copy(addr,&name,cap<len ? cap : len,1) ||
        !user_copy(len_ptr,&len,sizeof len,1)) return -14;
    return 0;
}

int ipc_accept(struct endpoint *e, struct endpoint **result, uintptr_t addr, uintptr_t len)
{
    if (!e->listening) return -22;
    struct endpoint *server = e->pending;
    if (!server) return -11;
    if (addr) {
        int err = ipc_name(server,addr,len,1);
        if (err) return err;
    }
    e->pending = server->next;
    if (!e->pending) e->last = 0;
    --e->pending_count;
    server->next = 0;
    *result = server;
    return 0;
}

int ipc_pair(int type, struct endpoint **first, struct endpoint **second)
{
    if (type != 1 && type != 2 && type != 5) return -94;
    struct endpoint *a = alloc_frame(), *b = alloc_frame();
    if (!a || !b) {
        if (a) release_frame(a);
        if (b) release_frame(b);
        return -12;
    }
    a->type = b->type = type;
    a->connected = b->connected = 1;
    a->peer_pid = b->peer_pid = guest_sender();
    a->peer = b;
    b->peer = a;
    *first = a;
    *second = b;
    return 0;
}

static void drop_rights(struct rights *r)
{
    if (!r) return;
    for (unsigned i=0; i<r->count; ++i) fd_drop(r->objects[i]);
    release_frame(r);
}

/* Don't create ownership cycles through queued socket descriptors. */
static int reaches(struct endpoint *from, struct endpoint *target, unsigned depth)
{
    if (!from) return 0;
    if (from==target || depth==16) return 1;
    for (struct endpoint *p=from->pending; p; p=p->next)
        if (reaches(p,target,depth+1)) return 1;
    for (struct chunk *c=from->head; c; c=c->next)
        if (c->rights) for (unsigned i=0; i<c->rights->count; ++i)
            if (reaches(fd_socket(c->rights->objects[i]),target,depth+1)) return 1;
    return 0;
}

static int collect_rights(struct endpoint *e, const struct message *m, struct rights *r)
{
    for (size_t off=0; off+sizeof(struct cmsg_header)<=m->controllen;) {
        struct cmsg_header h;
        if (!user_copy(m->control+off,&h,sizeof h,0)) return -14;
        if (h.len<sizeof h || h.len>m->controllen-off) return -22;
        if (h.level!=1 || h.type!=1) return -95;
        size_t count=(h.len-sizeof h)/sizeof(int);
        if (count>MAX_RIGHTS-r->count) return -22;
        for (unsigned i=0; i<count; ++i) {
            int fd;
            if (!user_copy(m->control+off+sizeof h+i*sizeof fd,&fd,sizeof fd,0)) return -14;
            struct descriptor *obj=fd_hold(fd);
            if (!obj) return -9;
            r->objects[r->count++]=obj;
            if (reaches(fd_socket(obj),e->peer,0)) return -40;
        }
        off+=(h.len+7)&~7ul;
    }
    return 0;
}

static void drop_head(struct endpoint *e)
{
    struct chunk *c = e->head;
    e->head = c->next;
    if (!e->head) e->tail = 0;
    e->queued -= c->size - c->offset;
    --e->frames;
    drop_rights(c->rights);
    release_frame(c);
}

void ipc_close(struct endpoint *e)
{
    if (e->bound) e->bound->socket = 0;
    fs_drop(e->local_name);
    fs_drop(e->remote_name);
    while (e->pending) {
        struct endpoint *pending = e->pending;
        e->pending = pending->next;
        ipc_close(pending);
    }
    if (e->peer) e->peer->peer = 0;
    while (e->head) drop_head(e);
    release_frame(e);
}

unsigned ipc_poll(struct endpoint *e)
{
    if (e->listening) return e->pending ? 1 : 0;
    unsigned events = 0;
    if (e->head || e->shut_read || !e->peer || e->peer->shut_write) events |= 1;
    if (!e->peer || e->peer->shut_write) events |= 0x2000;
    if (!e->peer || (e->shut_read && e->shut_write)) events |= 16;
    if (e->peer && !e->shut_write && !e->peer->shut_read &&
        e->peer->frames < QUEUE_FRAMES && e->peer->queued < QUEUE_BYTES) events |= 4;
    return events;
}

long ipc_shutdown(struct endpoint *e, unsigned how)
{
    if (how > 2) return -22;
    if (how != 1) e->shut_read = 1;
    if (how != 0) e->shut_write = 1;
    return 0;
}

long ipc_get_option(struct endpoint *e, unsigned level, unsigned name, uintptr_t addr, uintptr_t lenptr)
{
    if (level!=1) return -92;
    int value[3];
    unsigned size=sizeof(int), cap;
    switch (name) {
    case 3: value[0]=e->type; break;
    case 4: value[0]=0; break;
    case 16: value[0]=e->passcred; break;
    case 17:
        value[0]=visible_pid(&e->peer_pid);
        value[1]=e->connected ? (int)guest_id(1000,0) : -1;
        value[2]=e->connected ? (int)guest_id(1000,1) : -1;
        size=sizeof value;
        break;
    case 30: value[0]=e->listening; break;
    default: return -92;
    }
    if (!user_copy(lenptr,&cap,sizeof cap,0)) return -14;
    if (size>cap) size=cap;
    if (!user_copy(addr,value,size,1) || !user_copy(lenptr,&size,sizeof size,1)) return -14;
    return 0;
}

long ipc_option(struct endpoint *e, unsigned level, unsigned name, uintptr_t value, size_t len)
{
    if (level != 1 || name != 16) return -92;
    int on;
    if (len < sizeof on) return -22;
    if (!user_copy(value, &on, sizeof on, 0)) return -14;
    e->passcred = !!on;
    return 0;
}

static long enqueue(struct endpoint *e, struct cursor cursor, size_t size, struct rights **rights)
{
    struct endpoint *dest = e->peer;
    if (!dest || e->shut_write || dest->shut_read) return -32;
    if (!size && e->type == 1) return 0;
    if (e->type != 1 && size > QUEUE_BYTES) return -90;
    const size_t capacity = sizeof(((struct chunk *)0)->data);
    size_t available = (QUEUE_FRAMES - dest->frames) * capacity;
    if (available > QUEUE_BYTES - dest->queued) available = QUEUE_BYTES - dest->queued;
    if (!available || (e->type != 1 && size > available)) return -11;
    if (size > available) size = available;

    struct endpoint pending = {0};
    long error;
    do {
        struct chunk *chunk = alloc_frame();
        if (!chunk) { error = -12; goto fail; }
        if (pending.tail) pending.tail->next = chunk;
        else pending.head = chunk;
        pending.tail = chunk;
        ++pending.frames;
        size_t n = size - pending.queued;
        if (n > capacity) n = capacity;
        if (!transfer(&cursor, chunk->data, n, 0)) { error = -14; goto fail; }
        chunk->size = n;
        if (dest->passcred) { chunk->sender=guest_sender(); chunk->credentials=chunk->sender.global; }
        pending.queued += n;
    } while (pending.queued != size);
    pending.tail->last = 1;
    if (rights) { pending.head->rights=*rights; *rights=0; }
    if (dest->tail) dest->tail->next = pending.head;
    else dest->head = pending.head;
    dest->tail = pending.tail;
    dest->queued += size;
    dest->frames += pending.frames;
    if (trace_syscalls && dest->passcred && e->type==5) {
        guest_log("seqpacket sender "); log_number(guest_sender().global);
        guest_log(" bytes "); log_number(size); guest_log("\n");
    }
    return size;
fail:
    while (pending.head) drop_head(&pending);
    return error;
}

static long dequeue(struct endpoint *e, struct cursor cursor, size_t size, unsigned flags,
                    struct message *msg)
{
    if (e->type == 1 && !size) return 0;
    if (!e->connected) return -107;
    if (!e->head) return e->shut_read || !e->peer || e->peer->shut_write ? 0 : -11;
    size_t copied = 0, consumed = 0;
    unsigned out_flags = 0;
    int creds = e->head->credentials;
    for (struct chunk *c = e->head; c; c = c->next) {
        if (e->type == 1 && (creds != c->credentials || (c!=e->head && c->rights))) break;
        size_t bytes = c->size - c->offset;
        size_t n = bytes < size - copied ? bytes : size - copied;
        if (!transfer(&cursor, c->data + c->offset, n, 1)) return -14;
        copied += n;
        if (e->type == 1) {
            consumed += n;
            if (copied == size) break;
        } else {
            consumed += bytes;
            if (n < bytes) out_flags |= MSG_TRUNC;
            if (c->last) { if (e->type == 5) out_flags |= MSG_EOR; break; }
        }
    }
    if (msg) {
        size_t cap = msg->controllen;
        msg->controllen = 0;
        msg->namelen = 0;
        if (creds && e->passcred) {
            /* SCM_CREDENTIALS records the sending guest PID at enqueue time. */
            struct { uint64_t len; int level, type, pid, uid, gid, pad; } cm = {28,1,2,visible_pid(&e->head->sender),guest_id(1000,0),guest_id(1000,1),0};
            size_t n = cap < sizeof cm ? cap : sizeof cm;
            if (n < cm.len) out_flags |= MSG_CTRUNC;
            if (n >= 16) {
                if (cm.len > n) cm.len = n;
                if (!user_copy(msg->control, &cm, n, 1)) return -14;
                msg->controllen = n;
            }
        }
        struct rights *r=e->head->rights;
        if (r) {
            int fds[MAX_RIGHTS];
            size_t room=cap-msg->controllen;
            unsigned n=0;
            while (n<r->count && room>=16+(n+1)*4) {
                int fd=fd_receive(r->objects[n],!!(flags&MSG_CMSG_CLOEXEC));
                if (fd<0) break;
                fds[n++]=fd;
            }
            if (n<r->count) out_flags |= MSG_CTRUNC;
            if (n) {
                uintptr_t dest=msg->control+msg->controllen;
                struct cmsg_header h={16+n*4,1,1};
                if (!user_copy(dest,&h,sizeof h,1) || !user_copy(dest+16,fds,n*4,1)) {
                    while (n) close_fd(fds[--n]);
                    return -14;
                }
                size_t padded=(h.len+7)&~7ul;
                msg->controllen+=padded<room ? padded : room;
            }
        }
        msg->flags = out_flags;
    }
    if (!(flags & MSG_PEEK)) {
        drop_rights(e->head->rights);
        e->head->rights=0;
        size_t left = consumed;
        do {
            struct chunk *c = e->head;
            size_t n = c->size - c->offset;
            if (left < n) { c->offset += left; e->queued -= left; break; }
            left -= n;
            drop_head(e);
        } while (left);
    }
    return (flags & MSG_TRUNC) ? (long)consumed : (long)copied;
}

long ipc_write(struct endpoint *e, uintptr_t buf, size_t size)
{
    return enqueue(e, (struct cursor){.v={buf,size}}, size,0);
}
long ipc_iov(struct endpoint *e,uintptr_t vectors,size_t count,size_t size,int writing)
{
    struct cursor cursor={.next=vectors,.remaining=count};
    return writing ? enqueue(e,cursor,size,0) : dequeue(e,cursor,size,0,0);
}

long ipc_read(struct endpoint *e, uintptr_t buf, size_t size)
{
    return dequeue(e, (struct cursor){.v={buf,size}}, size, 0, 0);
}

long ipc_message(struct endpoint *e, uintptr_t addr, unsigned flags, int sending)
{
    if (flags & ~(MSG_DONTWAIT | (sending ? MSG_NOSIGNAL : (MSG_TRUNC | MSG_PEEK | MSG_CMSG_CLOEXEC)))) return -95;
    struct message msg;
    if (!user_copy(addr, &msg, sizeof msg, 0)) return -14;
    if (msg.count > MAX_IOV) return -90;
    if (sending && msg.controllen > 65536) return -22;
    if (!sending && !user_copy(addr,&msg,sizeof msg,1)) return -14;
    size_t size = 0;
    for (size_t i = 0; i < msg.count; ++i) {
        struct vector v;
        if (!user_copy(msg.iov + i * sizeof v, &v, sizeof v, 0)) return -14;
        if (v.length > INT64_MAX - size) return -22;
        size += v.length;
    }
    struct cursor cursor = {.next=msg.iov, .remaining=msg.count};
    if (sending) {
        struct rights *rights=0;
        if (msg.controllen) {
            rights=alloc_frame();
            if (!rights) return -12;
            int err=collect_rights(e,&msg,rights);
            if (err) { drop_rights(rights); return err; }
        }
        long n=enqueue(e,cursor,size,&rights);
        drop_rights(rights);
        return n;
    }
    long result = dequeue(e, cursor, size, flags, &msg);
    if (result >= 0 && !user_copy(addr, &msg, sizeof msg, 1)) return -14;
    return result;
}
