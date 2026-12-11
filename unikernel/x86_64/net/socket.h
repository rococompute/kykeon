#ifndef KYKEON_NET_STREAM_H
#define KYKEON_NET_STREAM_H
#include "../process.h"
struct net_socket;
struct net_socket *inet_new(int datagram);
int inet_accept(struct net_socket *,struct net_socket **,uintptr_t,uintptr_t);
void inet_close(struct net_socket *);
unsigned inet_poll(const struct net_socket *);
long inet_call(struct net_socket *, unsigned nr, uintptr_t b, size_t c, uintptr_t d, uintptr_t e, uintptr_t f);
int network_pump(void);
void network_wait(uint64_t deadline);
int configure_agent_network(const char *list);
int configure_relay(const char *endpoint);
int configure_cdp(const char *port,const char *owner,int public_web);
void network_endpoint(const char *port);
extern int network_online;
#endif
