/* Freestanding x86_64 Linux regression program for the Solo5 process runtime. */
typedef unsigned long word;
static long call(long nr, word a, word b, word c, word d, word e)
{
    register word r10 __asm__("r10") = d;
    register word r8 __asm__("r8") = e;
    register word r9 __asm__("r9") = 0;
    long result;
    __asm__ volatile("syscall" : "=a"(result) : "a"(nr), "D"(a), "S"(b), "d"(c),
                     "r"(r10), "r"(r8), "r"(r9) : "rcx", "r11", "memory");
    return result;
}
#define SC(n,a,b,c,d,e) call(n,(word)(a),(word)(b),(word)(c),(word)(d),(word)(e))
static volatile word private_word = 23;
static const char pass[] = "x86_64 process, namespace, IPC and filesystem checks passed\n";
struct vector { void *base; word length; };
struct message { void *name; word namelen; struct vector *iov; word count; void *control; word length, flags; };
struct credentials { word length; int level, type, pid, uid, gid, pad; };

static char worker_stack[8192] __attribute__((aligned(16)));
static word tls_marker = 0x1234;
static int worker_fd, worker_result;
static volatile int worker_tid;
struct clone_args { word flags, pidfd, ctid, ptid, signal, stack, size, tls; };
extern long start_worker(struct clone_args *);
__attribute__((used, noinline)) static void worker(void)
{
    word tls;
    __asm__ volatile("mov %%fs:0,%0" : "=r"(tls));
    worker_result = tls == tls_marker && SC(39,0,0,0,0,0) == 1 &&
                    SC(186,0,0,0,0,0) == worker_tid && SC(3,worker_fd,0,0,0,0) == 0;
    SC(60,0,0,0,0,0);
    __builtin_trap();
}
__asm__(".text\nstart_worker: mov $435,%eax\n mov $64,%esi\n syscall\n"
        "test %rax,%rax\n jnz 1f\n call worker\n ud2\n1: ret\n");

static long set_control(const char *name, const char *value, word size)
{
    long fd = SC(2,name,1,0,0,0);
    if (fd < 0) return fd;
    long result = SC(1,fd,value,size,0,0);
    SC(3,fd,0,0,0,0);
    return result;
}

static int check_namespace(void)
{
    long pid = SC(56,0x10000011,0,0,0,0);
    if (pid < 0) return 32;
    if (pid) {
        int status;
        long pidfd = SC(434,pid,0,0,0,0);
    struct { int fd; short events, revents; } exited = {pidfd,1,0};
    if (pidfd<0 || SC(7,&exited,1,500,0,0)!=1 || !(exited.revents&1) ||
        SC(436,pidfd,pidfd,4,0,0) || SC(72,pidfd,1,0,0,0)!=1 ||
        SC(436,pidfd,pidfd,0,0,0)) return 82;
    if (SC(61,pid,&status,0,0,0)!=pid || status!=0 || SC(102,0,0,0,0,0)!=1000) return 33;
        return 0;
    }
    int failed = SC(102,0,0,0,0,0)!=65534 ||
        set_control("/proc/self/gid_map","0 1000 1",8)!=-1 ||
        set_control("/proc/self/setgroups","deny",4)!=4 ||
        set_control("/proc/self/gid_map","0 1000 1",8)!=8 ||
        set_control("/proc/self/uid_map","0 0 1",5)!=-1 ||
        set_control("/proc/self/uid_map","0 1000 1",8)!=8 ||
        set_control("/proc/self/uid_map","0 1000 1",8)!=-1 ||
        SC(102,0,0,0,0,0)!=0 || SC(104,0,0,0,0,0)!=0;
    unsigned header[2] = {0x20080522,0}, data[6] = {0};
    if (SC(126,header,data,0,0,0)) failed=1;
    data[0]=data[1]=128;
    if (SC(126,header,data,0,0,0)!=-1 || SC(272,0x10000000,0,0,0,0) ||
        SC(102,0,0,0,0,0)!=65534) failed=1;
    SC(60,failed,0,0,0,0);
    __builtin_trap();
}

static int check_pid_rights(void)
{
    int pair[2], on=1, status;
    if (SC(53,1,5,0,pair,0) || SC(54,pair[0],1,16,&on,4)) return 40;
    long outer=SC(56,0x30000011,0,0,0,0);
    if (outer<0) return 41;
    struct vector v={(void *)&on,1};
    if (!outer) {
        struct { word len; int level,type,fd,pad; } rights={20,1,1,0,0};
        rights.fd=SC(290,17,0,0,0,0);
        struct message msg={0,0,&v,1,&rights,sizeof rights,0};
        int failed=SC(39,0,0,0,0,0)!=1 || SC(110,0,0,0,0,0)!=0 ||
                   SC(46,pair[1],&msg,0,0,0)!=1;
        SC(3,rights.fd,0,0,0,0);
        word limits[2]={0,~0ul};
        long ro=SC(9,0,4096,1,0x22,-1);
        if (ro<0 || SC(302,0,2,limits,0,0) || SC(9,0,4096,3,0x22,-1)!=-12 ||
            SC(10,ro,4096,3,0,0)!=-12) failed=1;
        limits[0]=~0ul;
        if (SC(302,0,2,limits,0,0) || SC(10,ro,4096,3,0,0)) failed=1;
        long proc=SC(2,"/proc",65536,0,0,0);
        long helper=SC(56,0x211,0,0,0,0);
        if (!helper) {
            int rc=SC(161,"/proc/self/fdinfo/",0,0,0,0) || SC(80,"/",0,0,0,0);
            SC(60,rc,0,0,0,0);
            __builtin_trap();
        }
        int helper_status;
        if (helper<0 || SC(61,helper,&helper_status,0,0,0)!=helper || helper_status ||
            SC(2,"/opt/chromium/chrome",0,0,0,0)!=-2 ||
            SC(2,"../proc",0,0,0,0)!=-2 || SC(257,proc,"../opt",65536,0,0)!=-13 ||
            SC(257,proc,"self/fd/",65536,0,0)<0) failed=1;
        SC(60,failed,0,0,0,0);
        __builtin_trap();
    }
    int child_info[32];
    if (SC(247,1,outer,child_info,0x1000004,0) || child_info[4]!=outer || child_info[6] ||
        SC(61,outer,&status,0,0,0)!=outer || status) return 42;
    struct { struct credentials creds; word len; int level,type,fd,pad; } control;
    struct message msg={0,0,&v,1,&control,sizeof control,0};
    word counter;
    if (SC(47,pair[0],&msg,0x40000000,0,0)!=1 || control.creds.pid!=outer ||
        control.type!=1 || SC(72,control.fd,1,0,0,0)!=1 ||
        SC(0,control.fd,&counter,8,0,0)!=8 || counter!=17) return 43;
    SC(3,control.fd,0,0,0,0);
    SC(3,pair[0],0,0,0,0);
    SC(3,pair[1],0,0,0,0);
    return 0;
}

static int check_stream(void)
{
    struct { unsigned short family; char path[24]; } addr = {1,"/tmp/profile/socket"};
    long listener = SC(41,1,1,0,0,0);
    if (listener < 0 || SC(49,listener,&addr,sizeof addr,0,0) ||
        SC(50,listener,2,0,0,0)) return 34;
    word st[18];
    int pipefd[2];
    if (SC(5,listener,st,0,0,0) || (st[3] & 0170000) != 0140000 ||
        SC(22,pipefd,0,0,0,0) || SC(5,pipefd[0],st,0,0,0) ||
        (st[3] & 0170000) != 0010000) return 34;
    SC(3,pipefd[0],0,0,0,0);
    SC(3,pipefd[1],0,0,0,0);
    long child = SC(57,0,0,0,0,0);
    if (child < 0) return 35;
    if (!child) {
        long client = SC(41,1,1,0,0,0);
        char byte;
        int failed = SC(42,client,&addr,sizeof addr,0,0) || SC(1,client,"p",1,0,0)!=1 ||
                     SC(0,client,&byte,1,0,0)!=1 || byte!='q';
        SC(60,failed,0,0,0,0);
        __builtin_trap();
    }
    long connected = SC(43,listener,0,0,0,0);
    char byte;
    int status;
    if (connected < 0 || SC(0,connected,&byte,1,0,0)!=1 || byte!='p' ||
        SC(1,connected,"q",1,0,0)!=1 || SC(61,child,&status,0,0,0)!=child || status ||
        SC(0,connected,&byte,1,0,0)!=0) return 36;
    SC(3,connected,0,0,0,0);
    SC(3,listener,0,0,0,0);
    return 0;
}

extern const char increment_code[], increment_end[];
__asm__(".text\nincrement_code: lea 1(%rdi),%rax\n ret\nincrement_end:");

static int check_code_range(void)
{
    word size=512ul<<20;
    long mapping=SC(9,0,size,0,0x22,-1);
    if (mapping<0 || SC(10,mapping,size,7,0,0)) return 45;
    volatile char *page=(void *)(mapping+size-4096);
    word length=(word)increment_end-(word)increment_code;
    for (word i=0; i<length; ++i) page[i]=increment_code[i];
    long (*increment)(long)=(void *)page;
    if (increment(41)!=42) return 46;
    page[0]=increment_code[0];
    if (increment(9)!=10 || SC(10,mapping,size,0,0,0) || SC(11,mapping,size,0,0,0)) return 47;
    return 0;
}

/* A shell helper asks to be terminated if its spawning parent exits. */
static int check_parent_exit(void)
{
    volatile int *ready=(void *)SC(9,0,4096,3,0x21,-1);
    if ((long)ready<0) return 84;
    long parent=SC(57,0,0,0,0,0);
    if (parent<0) return 84;
    if (!parent) {
        long child=SC(57,0,0,0,0,0);
        if (!child) {
            if (SC(157,1,15,0,0,0)) SC(60,1,0,0,0,0);
            *ready=(int)SC(39,0,0,0,0,0);
            SC(202,ready,1,1,0,0);
            for (;;) SC(202,ready,0,*ready,0,0);
        }
        if (child<0) SC(60,1,0,0,0,0);
        while (!*ready) SC(202,ready,0,0,0,0);
        SC(60,0,0,0,0,0);
    }
    int status;
    if (SC(61,parent,&status,0,0,0)!=parent || status || !*ready ||
        SC(61,*ready,&status,0,0,0)!=*ready || status!=15) return 84;
    return SC(11,ready,4096,0,0,0) ? 84 : 0;
}

static int check_terminal(void)
{
    long keys = SC(2,"/dev/kykeon-keyboard",1,0,0,0);
    long tty = SC(2,"/dev/tty",0x802,0,0,0);
    long ep = SC(291,0,0,0,0,0);
    struct { unsigned mask; word data; } __attribute__((packed)) event = {1,77};
    unsigned short size[4] = {31,109,0,0}, observed[4] = {0};
    unsigned char mode[36], key;
    word metadata[18];
    char path[16] = {0};
    if (SC(5,1,metadata,0,0,0) || (metadata[3]&0170000)!=0020000 ||
        SC(4,"/dev/tty",metadata,0,0,0) || (metadata[3]&0170000)!=0020000 ||
        SC(89,"/proc/self/fd/0",path,sizeof path,0,0)!=8 ||
        __builtin_memcmp(path,"/dev/tty",8)) return 80;
    if (keys<0 || tty<0 || ep<0 || SC(16,1,0x5401,mode,0,0) ||
        SC(16,tty,0x5414,size,0,0) || SC(16,0,0x5413,observed,0,0) ||
        observed[0]!=31 || observed[1]!=109) return 81;
    if (SC(233,ep,1,tty,&event,0) || SC(0,tty,&key,1,0,0)!=-11 ||
        SC(232,ep,&event,1,0,0) || SC(1,keys,"x",1,0,0)!=1 ||
        SC(232,ep,&event,1,0,0)!=1 || !(event.mask&1) || event.data!=77 ||
        SC(0,0,&key,1,0,0)!=1 || key!='x' || SC(232,ep,&event,1,0,0)) return 82;
    return 0;
}

static int run(word *stack)
{
    char **argv = (char **)(stack + 1);
    if (stack[0]==2 && argv[1][0]=='T') return check_terminal();
    if (argv[0][0] == '-') return SC(39,0,0,0,0,0) > 1 && private_word == 23 ? 41 : 2;
    long event = SC(290,0,0x800,0,0,0), ep = SC(291,0,0,0,0,0);
    struct { unsigned mask; word data; } __attribute__((packed)) interest = {0x80000001,77}, ready;
    word one=1, counter;
    if (ep<0 || event<0 || SC(233,ep,1,event,&interest,0) ||
        SC(232,ep,&ready,1,1,0) || SC(1,event,&one,8,0,0)!=8 ||
        SC(232,ep,&ready,1,0,0)!=1 || ready.mask!=1 || ready.data!=77 ||
        SC(232,ep,&ready,1,0,0) || SC(1,event,&one,8,0,0)!=8 ||
        SC(232,ep,&ready,1,0,0)!=1 || ready.mask!=1 || ready.data!=77 ||
        SC(232,ep,&ready,1,0,0) || SC(0,event,&counter,8,0,0)!=8 || counter!=2 ||
        SC(1,event,&one,8,0,0)!=8 || SC(232,ep,&ready,1,0,0)!=1) return 38;
    struct { int fd; short events, revents; } poll_event={(int)event,1,0};
    word sigmask=0, ts[2]={0,1000000};
    if (SC(271,&poll_event,1,ts,&sigmask,sizeof sigmask)!=1 || poll_event.revents!=1) return 39;
    SC(3,event,0,0,0,0);
    SC(3,ep,0,0,0,0);
    long reserve=SC(9,1ul<<43,1ul<<40,0,0x22,-1);
    if (reserve!=(1ul<<43) || SC(10,reserve+(1ul<<39),4096,3,0,0) ||
        SC(11,reserve,1ul<<40,0,0,0)) return 44;
    int jit_error=check_code_range();
    if (jit_error) return jit_error;
    if (check_namespace()) return 33;
    if (check_parent_exit()) return 84;
    int pid_error=check_pid_rights();
    if (pid_error) return pid_error;
    if (SC(83,"/tmp/profile",0700,0,0,0) ||
        SC(83,"/tmp/profile",0700,0,0,0) != -17 ||
        SC(83,"/opt/profile",0700,0,0,0) != -13) return 24;
    if (check_stream()) return 36;
    long dir = SC(2,"/tmp/profile",65536,0,0,0);
    long file = SC(257,dir,"prefs",66,0600,0);
    if (dir < 0 || file < 0 || SC(18,file,"ok",2,4095,0) != 2) return 25;
    char content[3];
    if (SC(17,file,content,3,4094,0) != 3 || content[0] || content[1]!='o' || content[2]!='k') return 26;
    word stat[18];
    if (SC(4,"/tmp/profile/prefs",stat,0,0,0) || stat[6]!=4097 ||
        (unsigned)stat[3]!=0100600 || (stat[3]>>32)!=1000) return 27;
    if (SC(77,file,1,0,0,0) || SC(1,file,"a",1,0,0)!=1 ||
        SC(8,file,0,0,0,0) || SC(0,file,content,3,0,0)!=1 || content[0]!='a') return 28;
    long timer = SC(283,1,0x800,0,0,0);
    long when[4] = {0,0,0,1000000}, previous[4];
    unsigned long expirations;
    struct { int fd; short events, revents; } tick = {timer,1,0};
    if (timer < 0 || SC(0,timer,&expirations,8,0,0)!=-11 ||
        SC(286,timer,0,when,previous,0) || previous[2] || previous[3] ||
        SC(7,&tick,1,100,0,0)!=1 || !(tick.revents&1) ||
        SC(0,timer,&expirations,8,0,0)!=8 || expirations!=1 ||
        SC(287,timer,previous,0,0,0) || previous[2] || previous[3] ||
        SC(3,timer,0,0,0,0)) return 85;
    long helper = SC(57,0,0,0,0,0);
    if (!helper) {
        long delay[2] = {60,0};
        SC(35,delay,0,0,0,0);
        SC(60,99,0,0,0,0);
    }
    int helper_status;
    if (helper < 0 || SC(62,helper,0,0,0,0) || SC(62,helper,9,0,0,0) ||
        SC(61,helper,&helper_status,0,0,0)!=helper || helper_status!=9 ||
        SC(62,helper,0,0,0,0)!=-3) return 84;
    long staged_reader = SC(2,"/tmp/staged.txt",0,0,0,0);
    long staged_writer = SC(2,"/tmp/staged.txt",2,0,0,0);
    char staged[3];
    if (staged_reader < 0 || staged_writer < 0 || SC(18,staged_writer,"X",1,1,0)!=1 ||
        SC(0,staged_reader,staged,3,0,0)!=3 || staged[0]!='a' || staged[1]!='X' ||
        staged[2]!='c' || SC(3,staged_reader,0,0,0,0) || SC(3,staged_writer,0,0,0,0)) return 83;
    char cwd[16];
    long timestamps[4] = {123, 456, 789, 1234};
    if (SC(80,"/tmp",0,0,0,0) || SC(79,cwd,sizeof cwd,0,0,0)!=5 ||
        cwd[0]!='/' || cwd[1]!='t' || cwd[2]!='m' || cwd[3]!='p' || cwd[4] ||
        SC(280,dir,"prefs",timestamps,0,0) || SC(262,dir,"prefs",stat,0,0) ||
        stat[9]!=123 || stat[10]!=456 || stat[11]!=789 || stat[12]!=1234 ||
        SC(80,"/",0,0,0,0)) return 81;
    long second = SC(257,dir,"prefs",2,0,0);
    if (SC(264,dir,"prefs",dir,"prefs.new",0) || SC(262,dir,"prefs",stat,0,0)!=-2 ||
        SC(264,dir,"prefs.new",dir,"prefs",0)) return 48;
    struct {short type,whence; int pad; long start,len; int pid,reserved;} lock={1,0,0,1,8,0,0};
    if (SC(72,file,6,&lock,0,0)) return 49;
    long checker=SC(57,0,0,0,0,0);
    if (!checker) {
        int bad=SC(72,second,6,&lock,0,0)!=-11 || SC(72,second,5,&lock,0,0) ||
                lock.pid!=SC(110,0,0,0,0,0);
        SC(60,bad,0,0,0,0);
        __builtin_trap();
    }
    int lock_status;
    if (checker<0 || SC(61,checker,&lock_status,0,0,0)!=checker || lock_status) return 50;
    char target[8];
    if (SC(266,"prefs",dir,"alias",0,0) || SC(267,dir,"alias",target,5,0)!=5 ||
        target[0]!='p' || SC(262,dir,"alias",stat,256,0) || ((unsigned)stat[3]>>12)!=10 ||
        SC(262,dir,"alias",stat,0,0) || ((unsigned)stat[3]>>12)!=8 ||
        SC(263,dir,"alias",0,0,0) || SC(263,dir,"prefs",0,0,0) ||
        SC(17,second,content,1,0,0)!=1 || content[0]!='a') return 37;
    if (SC(73,file,2,0,0,0) || SC(73,second,6,0,0,0)!=-11) return 29;
    SC(3,file,0,0,0,0);
    if (SC(73,second,6,0,0,0)) return 30;
    SC(3,second,0,0,0,0);
    long proc = SC(2,"/proc/self/fd",65536,0,0,0);
    char entries[256];
    if (proc < 0 || SC(217,proc,entries,sizeof entries,0,0) < 120 ||
        entries[19] != '.' || entries[67] != '0') return 31;
    SC(3,proc,0,0,0,0);
    /* Claude opens temporary outputs through a pinned parent descriptor. */
    if (SC(33,dir,60,0,0,0)!=60) return 84;
    long temporary=SC(2,"/proc/self/fd/60/proof.tmp",0301,0600,0,0);
    if (temporary<0 || SC(3,temporary,0,0,0,0) ||
        SC(82,"/proc/self/fd/60/proof.tmp","/proc/self/fd/60/proof",0,0,0) ||
        SC(263,dir,"proof",0,0,0) || SC(3,60,0,0,0,0)) return 85;
    SC(3,dir,0,0,0,0);
    int fds[2], on = 1;
    if (SC(53,1,5,0,fds,0) || SC(54,fds[0],1,16,&on,sizeof on)) return 3;
    volatile int *shared = (void *)SC(9,0,4096,3,0x21,-1);
    volatile int *private = (void *)SC(9,0,4096,3,0x22,-1);
    if ((long)shared < 0 || (long)private < 0) return 13;
    *private = 42;
    if (SC(10,private,4096,1,0,0)) return 14;
    long timeout[2] = {0,1000000};
    if (SC(202,shared,0,0,timeout,0) != -110) return 15;
    if (SC(7,0,0,1,0,0)) return 23;
    long pid = SC(57,0,0,0,0,0);
    if (pid < 0) return 4;
    if (!pid) {
        private_word = 99;
        if (SC(202,shared,0,0,0,0)) return 16;
        int sig=0;
        if (SC(109,0,0,0,0,0) || SC(111,0,0,0,0,0)!=SC(39,0,0,0,0,0) ||
            SC(157,1,15,0,0,0) || SC(157,2,&sig,0,0,0) || sig!=15) return 83;
        if (SC(28,private,4096,4,0,0) || *private) return 17;
        if (SC(3,fds[0],0,0,0,0)) return 5;
        if (SC(1,fds[1],"hello",5,0,0) != 5) return 6;
        if (SC(59,"/missing",argv,0,0,0) != -2) return 7;
        SC(59,"/child",argv+1,0,0,0);
        return 8;
    }
    if (SC(202,shared,1,1,0,0) != 1) return 18;
    SC(3,fds[1],0,0,0,0);
    struct { int fd; short events, revents; } pollfd = {fds[0],1,0};
    if (SC(7,&pollfd,1,500,0,0) != 1 || !(pollfd.revents & 1)) return 22;
    char buf[6] = {0};
    struct credentials creds = {0};
    struct vector v = {buf, sizeof buf};
    struct message m = {0,0,&v,1,&creds,sizeof creds,0};
    if (SC(47,fds[0],&m,0,0,0) != 5 || buf[0] != 'h' || buf[4] != 'o') return 9;
    if (creds.pid != pid || creds.type != 2 || creds.level != 1 || creds.uid != 1000) return 10;
    int status;
    if (SC(61,pid,&status,0,0,0) != pid || status != (41 << 8)) return 11;
    if (*private != 42 || private_word != 23 || SC(0,fds[0],buf,1,0,0) != 0) return 12;
    worker_fd = fds[0];
    struct clone_args args = {0x3d0f00, 0, (word)&worker_tid, (word)&worker_tid, 0,
                              (word)worker_stack, sizeof worker_stack, (word)&tls_marker};
    long tid = start_worker(&args);
    if (tid <= 1) return 19;
    for (;;) {
        int expected = worker_tid;
        if (!expected) break;
        long rc = SC(202,&worker_tid,0,expected,0,0);
        if (rc && rc != -11) return 20;
    }
    if (!worker_result || SC(3,worker_fd,0,0,0,0) != -9) return 21;
    SC(1,1,pass,sizeof(pass)-1,0,0);
    return 0;
}

__attribute__((used,noinline)) void start(word *stack)
{
    SC(60,run(stack),0,0,0,0);
    __builtin_trap();
}
__asm__(".globl _start\n_start: mov %rsp,%rdi\n and $-16,%rsp\n call start\n ud2");
