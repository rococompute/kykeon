#include "socket.h"
#include "lwip/tcp.h"
#include "lwip/udp.h"
#include "lwip/ip4.h"
#include "lwip/dns.h"
#include "string.h"

struct dns_reply { struct pbuf *p; ip_addr_t ip; uint16_t port; };
struct net_socket {
    struct udp_pcb *udp;
    struct dns_reply queue[8];
    unsigned head, count;
    struct net_socket *pending[8];
    unsigned pending_count;
    int listener;
    struct tcp_pcb *pcb;
    struct pbuf *received;
    int connecting, connected, eof, error, write_blocked;
};

struct address { uint16_t family, port; uint32_t ip; uint8_t padding[8]; };
static uint16_t cdp_port;
static ip_addr_t cdp_owner,relay_ip;
static uint16_t relay_port;
struct inet_endpoint { ip_addr_t ip; uint32_t mask; uint16_t port; };
static struct inet_endpoint services[16];
static unsigned service_count;
static int web_enabled=1;

static int read_endpoint(const char *value,struct inet_endpoint *endpoint)
{
    char host[16];
    unsigned n=0,port=0;
    while (*value && *value!=':' && *value!='/' && n<sizeof host-1) host[n++]=*value++;
    host[n]=0;
    unsigned bits=32;
    if (*value=='/') {
        ++value;
        if (*value<'0' || *value>'9') return 0;
        bits=0;
        while (*value>='0' && *value<='9') {
            bits=bits*10+(*value++-'0');
            if (bits>32) return 0;
        }
    }
    if (*value++!=':' || !ipaddr_aton(host,&endpoint->ip) || !bits || ip_addr_isany(&endpoint->ip)) return 0;
    endpoint->mask=lwip_htonl(0xffffffffu << (32-bits));
    while (*value) {
        if (*value<'0' || *value>'9' || (port=port*10+(*value++-'0'))>65535) return 0;
    }
    endpoint->port=port;
    return port!=0;
}

int configure_relay(const char *value)
{
    struct inet_endpoint endpoint;
    if (!read_endpoint(value,&endpoint) || endpoint.mask!=0xffffffffu) return 0;
    relay_ip=endpoint.ip;
    relay_port=endpoint.port;
    return 1;
}

// Model brokers and thread services use literal host:port pairs supplied by
// the launcher. The agent gets no general DNS or outbound web capability.
int configure_agent_network(const char *list)
{
    web_enabled=0;
    while (*list) {
        char field[28];
        size_t n=0;
        while (*list && *list!=',' && n<sizeof field-1) field[n++]=*list++;
        field[n]=0;
        if ((*list && *list!=',') || service_count==sizeof services/sizeof *services ||
            !read_endpoint(field,&services[service_count])) return 0;
        ++service_count;
        if (*list==',' && !*++list) return 0;
    }
    return service_count!=0;
}
static int agent_service(uint32_t ip,uint16_t port)
{
    for (unsigned i=0;i<service_count;++i)
        if (((services[i].ip.addr ^ ip) & services[i].mask)==0 && services[i].port==port) return 1;
    return 0;
}
int configure_cdp(const char *port,const char *owner,int public_web)
{
    uint32_t n=0;
    for (const char *p=port;*p;++p) {
        if (*p<'0' || *p>'9' || (n=n*10+(*p-'0'))>65535) return 0;
    }
    if (!n || (!string_equal(owner,"-") && (!ipaddr_aton(owner,&cdp_owner) || ip_addr_isany(&cdp_owner)))) return 0;
    cdp_port=n;
    web_enabled=public_web;
    return 1;
}
static int changed;
int inet_changes(void) { int v=changed; changed=0; return v; }

static err_t receive(void *arg,struct tcp_pcb *pcb,struct pbuf *buf,err_t err)
{
    (void)pcb;
    struct net_socket *s=arg;
    if (err!=ERR_OK) return err;
    if (!buf) s->eof=1;
    else if (s->received) pbuf_cat(s->received,buf);
    else s->received=buf;
    changed=1;
    return ERR_OK;
}
static void failed(void *arg,err_t err)
{
    struct net_socket *s=arg;
    s->pcb=0; s->connecting=0; s->eof=1;
    s->error=err==ERR_RST ? 104 : 103;
    changed=1;
}
static err_t connected(void *arg,struct tcp_pcb *pcb,err_t err)
{
    (void)pcb;
    struct net_socket *s=arg;
    s->connecting=0; s->connected=err==ERR_OK;
    changed=1;
    return ERR_OK;
}
static err_t sent(void *arg,struct tcp_pcb *pcb,uint16_t count)
{
    (void)pcb; (void)count;
    struct net_socket *s = arg;
    s->write_blocked = 0;
    changed=1;
    return ERR_OK;
}
/* lwIP can exhaust segment buffers before the byte window fills. Retry
 * after memory is reclaimed even when this connection has no pending ACK. */
static err_t poll_stream(void *arg, struct tcp_pcb *pcb)
{
    struct net_socket *s = arg;
    if (s->write_blocked && tcp_sndbuf(pcb)) {
        s->write_blocked = 0;
        changed = 1;
    }
    return ERR_OK;
}
static void dns_reply(void *arg,struct udp_pcb *pcb,struct pbuf *p,const ip_addr_t *ip,uint16_t port)
{
    (void)pcb;
    struct net_socket *s=arg;
    if (port!=53 || !ip_addr_cmp(ip,dns_getserver(0)) || s->count==8) {
        pbuf_free(p); return;
    }
    s->queue[(s->head+s->count++)%8]=(struct dns_reply){p,*ip,port};
    changed=1;
}
static void attach(struct net_socket *s,struct tcp_pcb *pcb)
{
    s->pcb=pcb;
    tcp_arg(pcb,s); tcp_recv(pcb,receive); tcp_err(pcb,failed); tcp_sent(pcb,sent); tcp_poll(pcb,poll_stream,2);
}
static err_t incoming(void *arg,struct tcp_pcb *pcb,err_t err)
{
    struct net_socket *s=arg;
    if (err || !pcb) return err;
    if (pcb->remote_ip.addr!=PP_HTONL(0x7f000001) &&
        (ip_addr_isany(&cdp_owner) || !ip_addr_cmp(&pcb->remote_ip,&cdp_owner))) {
        tcp_abort(pcb); return ERR_ABRT;
    }
    if (s->pending_count==8) return ERR_MEM;
    struct net_socket *peer=alloc_frame();
    if (!peer) return ERR_MEM;
    attach(peer,pcb);
    peer->connected=1;
    s->pending[s->pending_count++]=peer;
    changed=1;
    return ERR_OK;
}
struct net_socket *inet_new(int datagram)
{
    struct net_socket *s=alloc_frame();
    if (!s) return 0;
    if (datagram) {
        s->udp=udp_new();
        if (!s->udp) { release_frame(s); return 0; }
        udp_recv(s->udp,dns_reply,s);
        return s;
    }
    s->pcb=tcp_new();
    if (!s->pcb) { release_frame(s); return 0; }
    attach(s,s->pcb);
    return s;
}
void inet_close(struct net_socket *s)
{
    if (s->pcb) {
        tcp_arg(s->pcb,0);
        if (s->listener) tcp_accept(s->pcb,0);
        else { tcp_recv(s->pcb,0); tcp_err(s->pcb,0); tcp_sent(s->pcb,0); tcp_poll(s->pcb,0,0); }
        if (tcp_close(s->pcb)!=ERR_OK) tcp_abort(s->pcb);
    }
    for (unsigned i=0;i<s->pending_count;++i) inet_close(s->pending[i]);
    if (s->udp) udp_remove(s->udp);
    for (unsigned i=0;i<s->count;++i) pbuf_free(s->queue[(s->head+i)%8].p);
    if (s->received) pbuf_free(s->received);
    release_frame(s);
}
unsigned inet_poll(const struct net_socket *s)
{
    if (s->listener) return s->pending_count ? 1 : 0;
    if (s->udp) return 4 | (s->count ? 1 : 0);
    return (s->received || s->eof ? 1 : 0) |
        (s->pcb && s->connected && !s->write_blocked && tcp_sndbuf(s->pcb) ? 4 : 0) |
        (s->error ? 8 : 0) | (s->eof ? 0x2010 : 0);
}

static int public_address(uint32_t raw)
{
    uint32_t a=lwip_ntohl(raw);
    static const struct { uint32_t network; unsigned prefix; } reserved[]={
        {0,8},{0x0a000000,8},{0x64400000,10},{0x7f000000,8},{0xa9fe0000,16},
        {0xac100000,12},{0xc0000000,24},{0xc0000200,24},{0xc0586300,24},
        {0xc0a80000,16},{0xc6120000,15},{0xc6336400,24},{0xcb007100,24},{0xe0000000,3}
    };
    for (unsigned i=0;i<sizeof reserved/sizeof *reserved;++i) {
        unsigned shift=32-reserved[i].prefix;
        if ((a>>shift)==(reserved[i].network>>shift)) return 0;
    }
    return 1;
}
static long connect_stream(struct net_socket *s,uintptr_t ptr,size_t len)
{
    struct address a;
    if (len<sizeof a) return -22;
    if (!user_copy(ptr,&a,sizeof a,0)) return -14;
    if (a.family!=2) return -97;
    unsigned port=lwip_ntohs(a.port);
    if (!agent_service(a.ip,port) && !(relay_port && port==relay_port && a.ip==relay_ip.addr) &&
        !(a.ip==PP_HTONL(0x7f000001) && cdp_port && port==cdp_port) &&
        (!web_enabled || (port!=443 && port!=80) || !public_address(a.ip))) return -13;
    if (s->connected) return -106;
    if (s->connecting) return -114;
    if (!s->pcb) return -103;
    ip_addr_t ip; ip.addr=a.ip;
    err_t rc=tcp_connect(s->pcb,&ip,port,connected);
    if (rc!=ERR_OK) return rc==ERR_MEM ? -12 : -101;
    s->connecting=1;
    return -115;
}
static long io(struct net_socket *s,uintptr_t ptr,size_t len,int write,int peek)
{
    if (!len) return 0;
    if (!write) {
        if (!s->received) return s->error ? -s->error : s->eof ? 0 : -11;
        /* A short stream read signals a drained socket to edge-triggered
         * clients. Copy across the queued pbufs, up to the caller's limit. */
        size_t done=0;
        for (struct pbuf *p=s->received; p && done<len; p=p->next) {
            size_t n=p->len;
            if (n>len-done) n=len-done;
            if (!user_copy(ptr+done,p->payload,n,1)) {
                if (!done) return -14;
                break;
            }
            done+=n;
        }
        if (!peek) {
            s->received=pbuf_free_header(s->received,done);
            if (s->pcb) tcp_recved(s->pcb,done);
        }
        return done;
    }
    if (!s->connected || !s->pcb) return -107;
    if (len>tcp_sndbuf(s->pcb)) len=tcp_sndbuf(s->pcb);
    if (!len) return -11;
    uint8_t bytes[4096];
    size_t done=0;
    long error=0;
    while (done<len) {
        size_t n=len-done < sizeof bytes ? len-done : sizeof bytes;
        if (!user_copy(ptr+done,bytes,n,0)) { error=-14; break; }
        err_t err=tcp_write(s->pcb,bytes,n,TCP_WRITE_FLAG_COPY);
        if (err!=ERR_OK) {
            if (err==ERR_MEM) { s->write_blocked=1; changed=1; }
            error=err==ERR_MEM ? -11 : -5;
            break;
        }
        done+=n;
    }
    if (done) tcp_output(s->pcb);
    return done ? (long)done : error;
}
static long result_value(uintptr_t ptr,uintptr_t lenptr,void *value,unsigned size)
{
    unsigned len;
    if (!user_copy(lenptr,&len,4,0) || !user_copy(ptr,value,len<size ? len : size,1) ||
        !user_copy(lenptr,&size,4,1)) return -14;
    return 0;
}
int inet_accept(struct net_socket *s,struct net_socket **peer,uintptr_t addr,uintptr_t len)
{
    if (!s->listener) return -22;
    if (!s->pending_count) return -11;
    *peer=s->pending[0];
    if (addr) {
        long rc=inet_call(*peer,52,addr,len,0,0,0);
        if (rc<0) return rc;
    }
    --s->pending_count;
    memmove(s->pending,s->pending+1,s->pending_count*sizeof *peer);
    return 0;
}
static int dns_address(uintptr_t ptr,size_t len,ip_addr_t *ip)
{
    struct address a;
    if (len<sizeof a) return -22;
    if (!user_copy(ptr,&a,sizeof a,0)) return -14;
    if (a.family!=2) return -97;
    ip->addr=a.ip;
    return lwip_ntohs(a.port)==53 && ip_addr_cmp(ip,dns_getserver(0)) ? 0 : -13;
}
static long datagram_io(struct net_socket *s,unsigned nr,uintptr_t b,size_t c,uintptr_t d,uintptr_t e,uintptr_t f)
{
    ip_addr_t ip=s->udp->remote_ip;
    uint8_t data[4096];
    if (nr==49) {
        struct address a;
        if (c<sizeof a) return -22;
        if (!user_copy(b,&a,sizeof a,0)) return -14;
        if (a.family!=2 || a.ip || (a.port && lwip_ntohs(a.port)<1024)) return -13;
        return udp_bind(s->udp,IP_ADDR_ANY,lwip_ntohs(a.port))==ERR_OK ? 0 : -98;
    }
    if (nr==51 || nr==52) {
        struct address a={.family=2,.port=lwip_htons(nr==51 ? s->udp->local_port : s->udp->remote_port),
            .ip=nr==51 ? s->udp->local_ip.addr : s->udp->remote_ip.addr};
        if (nr==51 && !a.ip && !ip_addr_isany(&s->udp->remote_ip)) {
            struct netif *iface=ip4_route(&s->udp->remote_ip);
            if (iface) a.ip=netif_ip4_addr(iface)->addr;
        }
        return result_value(b,c,&a,sizeof a);
    }
    if (nr==42) {
        // Chromium asks which source address would reach each DNS answer.
        // UDP connect determines the route without transmitting a datagram.
        struct address a;
        if (c<sizeof a) return -22;
        if (!user_copy(b,&a,sizeof a,0)) return -14;
        if (a.family!=2) return -97;
        ip.addr=a.ip;
        uint16_t port=lwip_ntohs(a.port);
        if (!(port==53 && ip_addr_cmp(&ip,dns_getserver(0))) && !public_address(a.ip)) return -13;
        return udp_connect(s->udp,&ip,port)==ERR_OK ? 0 : -101;
    }
    if (nr==44 && e) {
        int error=dns_address(e,f,&ip);
        if (error) return error;
    }
    if (nr==44 || nr==1) {
        if (c>sizeof data) return -90;
        if (!ip_addr_cmp(&ip,dns_getserver(0))) return -89;
        if (!user_copy(b,data,c,0)) return -14;
        struct pbuf *p=pbuf_alloc(PBUF_TRANSPORT,c,PBUF_RAM);
        if (!p) return -105;
        err_t rc=pbuf_take(p,data,c);
        if (rc==ERR_OK) rc=udp_sendto(s->udp,p,&ip,53);
        pbuf_free(p);
        return rc==ERR_OK ? (long)c : -101;
    }
    if (nr==45 || nr==0) {
        if (!s->count) return -11;
        struct dns_reply *r=&s->queue[s->head];
        if (c>sizeof data) c=sizeof data;
        size_t len=pbuf_copy_partial(r->p,data,c,0);
        if (!user_copy(b,data,len,1)) return -14;
        if (nr==45 && e) {
            struct address a={.family=2,.port=lwip_htons(r->port),.ip=r->ip.addr};
            if (result_value(e,f,&a,sizeof a)) return -14;
        }
        if (d&32) len=r->p->tot_len;
        if (!(d&2)) {
            pbuf_free(r->p); s->head=(s->head+1)%8; --s->count;
        }
        return len;
    }
    return -95;
}
struct net_message {
    uintptr_t name;
    uint32_t namelen, pad;
    uintptr_t iov;
    size_t count;
    uintptr_t control;
    size_t controllen;
    unsigned flags, pad2;
};
struct net_vector { uintptr_t base; size_t length; };

static long message_io(struct net_socket *s,uintptr_t ptr,unsigned flags,int write)
{
    struct net_message m;
    if (!user_copy(ptr,&m,sizeof m,0)) return -14;
    if (m.count>1024) return -90;
    if (write && m.controllen) return -95;
    unsigned offset=0;
    struct dns_reply *reply=s->udp && s->count ? &s->queue[s->head] : 0;
    if (s->udp && !write && !reply) return -11;
    uint8_t buf[4096];
    for (size_t i=0;i<m.count;++i) {
        struct net_vector v;
        if (!user_copy(m.iov+i*sizeof v,&v,sizeof v,0)) return -14;
        if (!v.length) continue;
        if (!s->udp) {
            long n=io(s,v.base,v.length,write,flags&2);
            if (n<0) return offset ? (long)offset : n;
            offset+=n;
            if ((size_t)n<v.length || (flags&2) || offset>INT32_MAX) break;
        } else if (write) {
            if (v.length>sizeof buf-offset) return -90;
            if (!user_copy(v.base,buf+offset,v.length,0)) return -14;
            offset+=v.length;
        } else {
            unsigned count=reply->p->tot_len-offset;
            if (count>sizeof buf) count=sizeof buf;
            if (count>v.length) count=v.length;
            pbuf_copy_partial(reply->p,buf,count,offset);
            if (!user_copy(v.base,buf,count,1)) return -14;
            offset+=count;
            if (offset==reply->p->tot_len) break;
        }
    }
    if (s->udp && write) {
        ip_addr_t ip=s->udp->remote_ip;
        if (m.name) {
            int rc=dns_address(m.name,m.namelen,&ip);
            if (rc) return rc;
        }
        if (!ip_addr_cmp(&ip,dns_getserver(0))) return -89;
        struct pbuf *p=pbuf_alloc(PBUF_TRANSPORT,offset,PBUF_RAM);
        if (!p) return -105;
        err_t rc=pbuf_take(p,buf,offset);
        if (rc==ERR_OK) rc=udp_sendto(s->udp,p,&ip,53);
        pbuf_free(p);
        return rc==ERR_OK ? (long)offset : -101;
    }
    if (!write) {
        m.flags=0; m.controllen=0;
        if (reply) {
            if (m.name) {
                struct address a={.family=2,.port=lwip_htons(reply->port),.ip=reply->ip.addr};
                if (!user_copy(m.name,&a,m.namelen<sizeof a ? m.namelen : sizeof a,1)) return -14;
                m.namelen=sizeof a;
            } else m.namelen=0;
            if (offset<reply->p->tot_len) m.flags=32;
            if (flags&32) offset=reply->p->tot_len;
            if (!(flags&2)) {
                pbuf_free(reply->p); s->head=(s->head+1)%8; --s->count;
            }
        }
        if (!user_copy(ptr,&m,sizeof m,1)) return -14;
    }
    return offset;
}

long inet_call(struct net_socket *s,unsigned nr,uintptr_t b,size_t c,uintptr_t d,uintptr_t e,uintptr_t f)
{
    if (s->udp && !web_enabled) return -13;
    if (nr==46 || nr==47) return message_io(s,b,c,nr==46);
    if (s->udp) return datagram_io(s,nr,b,c,d,e,f);
    switch (nr) {
    case 0: case 1: case 44: case 45: return io(s,b,c,nr==1 || nr==44,nr==45 && (d&2));
    case 49: {
        struct address a;
        if (c<sizeof a) return -22;
        if (!user_copy(b,&a,sizeof a,0)) return -14;
        if (!cdp_port || a.family!=2 || a.ip!=PP_HTONL(0x7f000001) || lwip_ntohs(a.port)!=cdp_port) return -13;
        ip_addr_t ip; ip.addr=a.ip;
        return s->pcb && tcp_bind(s->pcb,ip_addr_isany(&cdp_owner) ? &ip : IP_ADDR_ANY,cdp_port)==ERR_OK ? 0 : -98;
    }
    case 50: {
        if (!s->pcb || !cdp_port || s->pcb->local_port!=cdp_port) return -13;
        if (s->listener) return 0;
        struct tcp_pcb *listener=tcp_listen_with_backlog(s->pcb,8);
        if (!listener) return -12;
        s->pcb=listener; s->listener=1;
        tcp_arg(listener,s); tcp_accept(listener,incoming);
        return 0;
    }
    case 42: return connect_stream(s,b,c);
    case 48: return s->pcb && tcp_shutdown(s->pcb,b!=1,b!=0)==ERR_OK ? 0 : -107;
    case 51: case 52: {
        if (!s->pcb || (nr==52 && !s->connected)) return -107;
        struct address a={.family=2,.port=lwip_htons(nr==51 ? s->pcb->local_port : s->pcb->remote_port),
            .ip=nr==51 ? s->pcb->local_ip.addr : s->pcb->remote_ip.addr};
        if (nr==51 && s->listener) a.ip=PP_HTONL(0x7f000001);
        return result_value(b,c,&a,sizeof a);
    }
    case 54: {
        int v;
        if (e<sizeof v || !user_copy(d,&v,sizeof v,0)) return -14;
        if (!s->pcb) return -107;
        if (b==6 && (c==4 || c==5 || c==6)) {
            if (v<1 || v>(c==6 ? 127 : 32767)) return -22;
            if (c==4) s->pcb->keep_idle=v*1000;
            if (c==5) s->pcb->keep_intvl=v*1000;
            if (c==6) s->pcb->keep_cnt=v;
            return 0;
        }
        if (b==6 && c==1) {
            if (v) tcp_nagle_disable(s->pcb); else tcp_nagle_enable(s->pcb);
            return 0;
        }
        if (b==1 && c==2) {
            if (v) ip_set_option(s->pcb,SOF_REUSEADDR); else ip_reset_option(s->pcb,SOF_REUSEADDR);
            return 0;
        }
        if (b==1 && c==9) {
            if (v) ip_set_option(s->pcb,SOF_KEEPALIVE); else ip_reset_option(s->pcb,SOF_KEEPALIVE);
            return 0;
        }
        return -92;
    }
    case 55: {
        if (b!=1 || (c!=4 && c!=3)) return -92;
        int value=c==4 ? s->error : 1;
        long rc=result_value(d,e,&value,sizeof value);
        if (!rc && c==4) s->error=0;
        return rc;
    }
    default: return -95;
    }
}
