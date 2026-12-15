#ifndef KYKEON_LWIP_CC_H
#define KYKEON_LWIP_CC_H
#include <stdint.h>
void net_assert(const char *message);
uint32_t net_random(void);
#define LWIP_RAND() net_random()
#define LWIP_PLATFORM_DIAG(x) ((void)0)
#define LWIP_PLATFORM_ASSERT(x) net_assert(x)
#define LWIP_NO_INTTYPES_H 1
#define LWIP_NO_CTYPE_H 1
#define LWIP_NO_LIMITS_H 1
#ifndef INT_MAX
#define INT_MAX __INT_MAX__
#endif
#define SYS_LIGHTWEIGHT_PROT 0
#endif
