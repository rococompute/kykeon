#ifndef KYKEON_X86_IPC_H
#define KYKEON_X86_IPC_H
#include <stdint.h>
#include <stddef.h>

struct endpoint;
struct descriptor;
struct descriptor *fd_hold(unsigned fd);
void fd_drop(struct descriptor *obj);
struct endpoint *fd_socket(struct descriptor *obj);
int fd_receive(struct descriptor *obj, int cloexec);
long close_fd(unsigned fd);
struct pid_label { int global; unsigned depth; int scopes[32]; };
struct pid_label guest_sender(void);
int visible_pid(const struct pid_label *sender);
int guest_pid(void);
unsigned guest_id(unsigned underlying, unsigned gid);
struct fs_node;
struct endpoint *ipc_stream(void);
int ipc_bind(struct endpoint *e, const char *path, unsigned mode);
int ipc_listen(struct endpoint *e, int backlog);
int ipc_connect(struct endpoint *e, struct fs_node *node);
int ipc_accept(struct endpoint *e, struct endpoint **result, uintptr_t addr, uintptr_t len);
int ipc_name(struct endpoint *e, uintptr_t addr, uintptr_t len, int peer);
int ipc_pair(int type, struct endpoint **first, struct endpoint **second);
void ipc_close(struct endpoint *end);
long ipc_iov(struct endpoint *e,uintptr_t vectors,size_t count,size_t size,int writing);
long ipc_read(struct endpoint *end, uintptr_t buf, size_t size);
long ipc_write(struct endpoint *end, uintptr_t buf, size_t size);
unsigned ipc_poll(struct endpoint *end);
long ipc_shutdown(struct endpoint *end, unsigned how);
long ipc_get_option(struct endpoint *e, unsigned level, unsigned name, uintptr_t addr, uintptr_t lenptr);
long ipc_option(struct endpoint *end, unsigned level, unsigned name, uintptr_t value, size_t len);
long ipc_message(struct endpoint *end, uintptr_t msg, unsigned flags, int sending);
#endif
