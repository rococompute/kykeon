#ifndef KYKEON_LWIP_OPTIONS_H
#define KYKEON_LWIP_OPTIONS_H
#define NO_SYS 1
#define LWIP_SOCKET 0
#define LWIP_NETCONN 0
#define LWIP_IPV4 1
#define LWIP_IPV6 0
#define LWIP_DHCP 1
#define LWIP_DNS 1
#define LWIP_NETIF_LOOPBACK 1
#define LWIP_HAVE_LOOPIF 1
#define LWIP_TCP 1
#define LWIP_UDP 1
#define LWIP_STATS 0
#define MEM_ALIGNMENT 8
#define MEM_SIZE (2 * 1024 * 1024)
#define PBUF_POOL_SIZE 128
#define TCP_MSS 1460
/* Negotiate the peer's window scale. The guest keeps a 32 KiB receive
 * window, while host adapters commonly advertise a scaled send window. */
#define LWIP_WND_SCALE 1
#define TCP_RCV_SCALE 0
#define TCP_WND (32 * 1024)
#define TCP_SND_BUF (32 * 1024)
#define MEMP_NUM_UDP_PCB 64
#define LWIP_TCP_KEEPALIVE 1
#define MEMP_NUM_TCP_PCB 64
#define MEMP_NUM_TCP_SEG 256
#define LWIP_CHECKSUM_ON_COPY 1
#define LWIP_DHCP_MAX_DNS_SERVERS 2
#endif
