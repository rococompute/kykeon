#include "../process.h"
#include "string.h"
#include "lwip/init.h"
#include "lwip/dhcp.h"
#include "lwip/dns.h"
#include "lwip/etharp.h"
#include "lwip/timeouts.h"
#include "netif/ethernet.h"

int network_online;
extern int inet_changes(void);
static struct netif nic;
static struct solo5_net_info props;
static solo5_handle_t handle;
static uint8_t packet[2048];

uint32_t sys_now(void) { return solo5_clock_monotonic()/1000000; }

uint32_t net_random(void)
{
    uint64_t words[2];
    if (!random_word_pair((uint8_t *)words)) solo5_abort();
    return (uint32_t)words[0];
}

void net_assert(const char *message)
{
    guest_log("lwIP assertion: "); guest_log(message); guest_log("\n");
    solo5_abort();
}

static err_t transmit(struct netif *iface,struct pbuf *p)
{
    (void)iface;
    if (p->tot_len>sizeof packet || pbuf_copy_partial(p,packet,p->tot_len,0)!=p->tot_len)
        return ERR_BUF;
    return solo5_net_write(handle,packet,p->tot_len)==SOLO5_R_OK ? ERR_OK : ERR_IF;
}

static err_t start_nic(struct netif *iface)
{
    iface->name[0]='e'; iface->name[1]='n';
    iface->hwaddr_len=6;
    memcpy(iface->hwaddr,props.mac_address,6);
    iface->mtu=props.mtu;
    iface->flags=NETIF_FLAG_BROADCAST|NETIF_FLAG_ETHARP|NETIF_FLAG_ETHERNET|NETIF_FLAG_LINK_UP;
    iface->linkoutput=transmit;
    iface->output=etharp_output;
    return ERR_OK;
}

int network_pump(void)
{
    size_t size;
    for (unsigned i=0;i<64 && solo5_net_read(handle,packet,sizeof packet,&size)==SOLO5_R_OK;++i) {
        struct pbuf *p=pbuf_alloc(PBUF_RAW,size,PBUF_POOL);
        if (!p) break;
        if (pbuf_take(p,packet,size)!=ERR_OK || nic.input(p,&nic)!=ERR_OK) pbuf_free(p);
    }
    netif_poll_all();
    sys_check_timeouts();
    return inet_changes();
}

void network_wait(uint64_t deadline)
{
    uint64_t next=solo5_clock_monotonic()+(uint64_t)sys_timeouts_sleeptime()*1000000;
    solo5_handle_set_t ready;
    solo5_yield(next<deadline ? next : deadline,&ready);
}

static int resolved;
static void lookup_done(const char *name,const ip_addr_t *addr,void *unused)
{
    (void)unused;
    resolved=addr ? 1 : -1;
    if (addr) {
        guest_log("DNS "); guest_log(name); guest_log(" "); guest_log(ipaddr_ntoa(addr)); guest_log("\n");
    }
}

int network_start(void)
{
    if (solo5_net_acquire("service",&handle,&props)!=SOLO5_R_OK ||
        props.mtu+SOLO5_NET_HLEN>sizeof packet) return 1;
    lwip_init();
    if (!netif_add(&nic,0,0,0,0,start_nic,ethernet_input)) return 1;
    netif_set_default(&nic);
    netif_set_up(&nic);
    if (dhcp_start(&nic)!=ERR_OK) return 1;
    uint64_t deadline=solo5_clock_monotonic()+30000000000ull;
    while (!dhcp_supplied_address(&nic)) {
        network_pump();
        if (solo5_clock_monotonic()>=deadline) { guest_log("DHCP timed out\n"); return 1; }
        if (!dhcp_supplied_address(&nic)) network_wait(deadline);
    }
    guest_log("DHCP "); guest_log(ip4addr_ntoa(netif_ip4_addr(&nic))); guest_log("\n");
    char config[40]="nameserver ";
    unsigned end=sizeof("nameserver ")-1;
    if (!ipaddr_ntoa_r(dns_getserver(0),config+end,16)) return 1;
    end=strlen(config);
    config[end]='\n'; config[end+1]=0;
    if (!system_node("/etc/resolv.conf",config) || !system_node("/etc/nsswitch.conf","hosts: files dns\n") ||
        !system_node("/etc/hosts","127.0.0.1 localhost\n")) return 1;
    network_online=1;
    return 0;
}
void network_endpoint(const char *port)
{
    guest_log("CDP endpoint: http://"); guest_log(ip4addr_ntoa(netif_ip4_addr(&nic)));
    guest_log(":"); guest_log(port); guest_log("\n");
}

int network_probe(const char *name)
{
    if (network_start()) return 1;
    ip_addr_t addr;
    err_t rc=dns_gethostbyname(name,&addr,lookup_done,0);
    if (rc==ERR_OK) lookup_done(name,&addr,0);
    else if (rc!=ERR_INPROGRESS) return 1;
    uint64_t deadline=solo5_clock_monotonic()+15000000000ull;
    while (!resolved && solo5_clock_monotonic()<deadline) {
        network_pump();
        if (!resolved) network_wait(deadline);
    }
    return resolved==1 ? 0 : 1;
}
