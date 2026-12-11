#ifndef KYKEON_X86_USERNS_H
#define KYKEON_X86_USERNS_H
#include <stdint.h>
struct user_ns {
    uint32_t parent_id[2], inside[2];
    unsigned mapped, depth, deny_groups, ino;
};
enum ns_control { NS_UID, NS_GID, NS_GROUPS, NS_NONE };
#define NS_CAPS ((1u << 6) | (1u << 7) | (1u << 18) | (1u << 21))
unsigned ns_id(struct user_ns *ns, unsigned gid);
int ns_enter(struct user_ns *parent, struct user_ns **result);
enum ns_control ns_path(const char *path);
long ns_write(struct user_ns *ns, enum ns_control key, unsigned caps, uintptr_t address, size_t size);
long ns_read(struct user_ns *ns, enum ns_control key, uintptr_t address, size_t size, uint64_t offset);
#endif
