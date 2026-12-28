// Temporary macOS network session for one foreground user. No service is installed.
// Root owns the executable. It accepts only a PID of this installed companion.
// There is no password, networking code, user-controlled path or user script here.
#include <CoreFoundation/CoreFoundation.h>
#include <SystemConfiguration/SystemConfiguration.h>
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <grp.h>
#include <libproc.h>
#include <limits.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/proc_info.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>
#include "Policy.h"
#define BIN "/Applications/Claude C++.app/Contents/MacOS/Claude C++"
#define SELF "/Applications/Claude C++.app/Contents/Helpers/NetworkGuard"
#define STATE "/private/var/run/local.minicage.guard"
#define LOCK "/private/var/run/local.minicage.lock"
#define TICKET "/private/var/run/local.minicage.token"
#define ANCHOR "com.apple/local.MiniCage.Desktop"
#define DNSKEY "State:/Network/Service/1094E408-869C-4981-A9BF-5318DF8542A2/DNS"
#define PF "/sbin/pfctl"
static uid_t owner;
static pid_t client;
static char token[64],rules[1024],answer[65536],savedRules[4096];
static SCDynamicStoreRef netStore;
static CFStringRef serviceKey;
static int reference=0,applied=0,ownsDNS=0;
static volatile sig_atomic_t finish=0;
static void signalEnd(int sig){(void)sig;finish=1;}
static void closeStore(void){
    if(netStore){CFRelease(netStore);netStore=NULL;}
    if(serviceKey){CFRelease(serviceKey);serviceKey=NULL;}
    ownsDNS=0;
}
static int safeFile(const char *name){
    struct stat st;
    return lstat(name,&st)==0 && st.st_uid==0 && S_ISREG(st.st_mode) && !(st.st_mode&0022);
}
static int validOwner(pid_t pid,uid_t uid){
    struct proc_bsdinfo info={0};char path[PROC_PIDPATHINFO_MAXSIZE]={0};
    if(proc_pidinfo(pid,PROC_PIDTBSDINFO,0,&info,sizeof(info))!=sizeof(info))return 0;
    return uid>=501 && info.pbi_uid==uid && info.pbi_ruid==uid && proc_pidpath(pid,path,sizeof(path))>0 && !strcmp(path,BIN);
}

// Reject other programs binding the PAC port. The executable and its two
// parents must be the already running processes in this installation.
#define ENGINE "/Applications/Claude C++.app/Contents/Helpers/MiniLink.app/Contents/MacOS/MiniTransport"
#define LINKER "/Applications/Claude C++.app/Contents/Helpers/MiniLink.app/Contents/MacOS/MiniLink"
static pid_t cachedEngine=0;
static int pidMatches(pid_t p,const char *expected,pid_t *parent){
    struct proc_bsdinfo b={0};char path[PROC_PIDPATHINFO_MAXSIZE]={0};
    if(p<2||proc_pidinfo(p,PROC_PIDTBSDINFO,0,&b,sizeof(b))!=sizeof(b)||b.pbi_uid!=owner||b.pbi_ruid!=owner)return 0;
    if(proc_pidpath(p,path,sizeof(path))<=0||strcmp(expected,path))return 0;
    if(parent)*parent=b.pbi_ppid;
    return 1;
}
static int boundTCP(pid_t p){
    struct proc_fdinfo fds[1024];
    int bytes=proc_pidinfo(p,PROC_PIDLISTFDS,0,fds,sizeof(fds));
    if(bytes<=0)return 0;
    int proxy=0,dns=0;
    for(size_t i=0;i<(size_t)bytes/sizeof(*fds);i++){
        if(fds[i].proc_fdtype!=PROX_FDTYPE_SOCKET)continue;
        struct socket_fdinfo fd={0};
        if(proc_pidfdinfo(p,fds[i].proc_fd,PROC_PIDFDSOCKETINFO,&fd,sizeof(fd))!=sizeof(fd))continue;
        if(fd.psi.soi_kind!=SOCKINFO_TCP||fd.psi.soi_family!=AF_INET)continue;
        struct tcp_sockinfo *s=&fd.psi.soi_proto.pri_tcp;
        if(s->tcpsi_state!=TSI_S_LISTEN||s->tcpsi_ini.insi_laddr.ina_46.i46a_addr4.s_addr!=htonl(INADDR_LOOPBACK))continue;
        unsigned port=ntohs((uint16_t)s->tcpsi_ini.insi_lport);
        if(port==38483)proxy=1;
        if(port==38484)dns=1;
        if(proxy&&dns)return 1;
    }
    return 0;
}
static int isRelay(pid_t candidate){
    pid_t helper=0,pid=0;
    return pidMatches(candidate,ENGINE,&helper)&&pidMatches(helper,LINKER,&pid)&&pid==client&&boundTCP(candidate);
}
static int relayReady(void){
    if(isRelay(cachedEngine))return 1;
    cachedEngine=0;
    int n=proc_listallpids(NULL,0)+256;
    if(n<=256||n>500000)return 0;
    pid_t *items=calloc(n,sizeof(*items));if(!items)return 0;
    int count=proc_listallpids(items,(int)(n*sizeof(*items)));
    for(int i=0;i<count;i++){
        char name[128]={0};
        if(proc_name(items[i],name,sizeof(name))>0&&!strcmp(name,"MiniTransport")&&isRelay(items[i])){cachedEngine=items[i];break;}
    }
    free(items);return cachedEngine!=0;
}

static int clientsRemain(void){
    int size=proc_listallpids(NULL,0)+256;
    if(size<=256||size>500000)return 1;
    pid_t *p=calloc(size,sizeof(pid_t));if(!p)return 1;
    int n=proc_listallpids(p,(int)(size*sizeof(pid_t)));
    int found=n<1;
    for(int i=0;i<n&&!found;i++){
        struct proc_bsdinfo b={0};
        if(p[i]>0&&proc_pidinfo(p[i],PROC_PIDTBSDINFO,0,&b,sizeof(b))==sizeof(b)&&b.pbi_uid==owner&&b.pbi_gid==61)found=1;
    }
    free(p);return found;
}
static int put(const char *path,const char *text,mode_t mode){
    char tmp[PATH_MAX];snprintf(tmp,sizeof(tmp),"%s.XXXXXX",path);
    int f=mkstemp(tmp);if(f<0)return 0;
    size_t size=strlen(text);
    int ok=fchmod(f,mode)==0 && write(f,text,size)==(ssize_t)size && close(f)==0;
    if(!ok||rename(tmp,path)){if(!ok)close(f);unlink(tmp);return 0;}
    return 1;
}
static void state(const char *s){
    char line[160];snprintf(line,sizeof(line),"%d %d %d %s %lld\n",(int)client,(int)getpid(),(int)owner,s,(long long)time(NULL));
    put(STATE,line,0644);
}
// Execute exactly /sbin/pfctl with static arguments. Nothing is passed to a shell.
static int pf(const char* input,char *const args[]){
    int in[2],out[2];if(pipe(in)||pipe(out))return 0;
    pid_t pid=fork();
    if(pid==0){
        dup2(in[0],0);dup2(out[1],1);dup2(out[1],2);
        close(in[0]);close(in[1]);close(out[0]);close(out[1]);
        char *const envp[]={"PATH=/usr/bin:/bin:/usr/sbin:/sbin","LC_ALL=C",NULL};
        execve(PF,args,envp);_exit(127);
    }
    close(in[0]);close(out[1]);
    if(pid<0){close(in[1]);close(out[0]);return 0;}
    int ok=1;
    if(input){size_t n=strlen(input);ok=write(in[1],input,n)==(ssize_t)n;}
    close(in[1]);
    size_t total=0;char discard[512];
    for(;;){
        size_t room=sizeof(answer)-1-total;
        ssize_t n=read(out[0],room?answer+total:discard,room?room:sizeof(discard));
        if(n<0&&errno==EINTR)continue;
        if(n<=0)break;
        if(room)total+=n;else ok=0;
    }
    close(out[0]);answer[total]=0;
    int stat=0;pid_t w;do{w=waitpid(pid,&stat,0);}while(w<0&&errno==EINTR);
    return ok&&w==pid&&WIFEXITED(stat)&&!WEXITSTATUS(stat);
}
#define CALL(input,...) pf(input,(char*[]){PF,__VA_ARGS__,NULL})
static void releasePF(void){
    if(applied&&CALL(NULL,"-a",ANCHOR,"-sr")&&(!*savedRules||!strcmp(savedRules,answer))){
        CALL(NULL,"-a",ANCHOR,"-F","rules");
    }
    if(reference&&*token&&CALL(NULL,"-X",token))unlink(TICKET);
    reference=applied=0;
}
static int verifyPF(void){
    if(!CALL(NULL,"-si")||!strstr(answer,"Status: Enabled"))return 0;
    if(!CALL(NULL,"-a",ANCHOR,"-sr")||strcmp(savedRules,answer))return 0;
    return CALL(NULL,"-sr")&&strstr(answer,"anchor \"com.apple/*\"");
}
static int activatePF(void){
    if(!CALL(NULL,"-sr")||!strstr(answer,"anchor \"com.apple/*\""))return 0;
    if(!CALL(NULL,"-a",ANCHOR,"-sr")||strstr(answer,"block ")||strstr(answer,"pass "))return 0;
    snprintf(rules,sizeof(rules),
     "block drop out quick inet proto tcp from any to ! 127.0.0.1 user %u group 61\n"
     "block drop out quick inet proto tcp from any to 127.0.0.1 port != 38483 user %u group 61\n"
     "block drop out quick inet6 proto tcp all user %u group 61\n"
     "block drop out quick proto udp all user %u group 61\n"
     // CFNetwork's system PAC resolver is UID 0; it reads the public PAC on loopback.
     "block drop out quick inet proto tcp from any to 127.0.0.1 port 38483 user 0 >< %u\n"
     "block drop out quick inet proto tcp from any to 127.0.0.1 port 38483 user > %u\n",
     owner,owner,owner,owner,owner,owner);
    if(!CALL(rules,"-n","-a",ANCHOR,"-f","-")||!CALL(rules,"-a",ANCHOR,"-f","-"))return 0;
    applied=1;
    if(!CALL(NULL,"-a",ANCHOR,"-sr")||strlen(answer)>=sizeof(savedRules)||!strstr(answer,"38483")||!strstr(answer,"group = 61"))return 0;
    strlcpy(savedRules,answer,sizeof(savedRules));
    if(!CALL(NULL,"-E"))return 0;
    char *at=strstr(answer,"Token");
    if(!at)return 0;
    at+=strcspn(at,"0123456789");size_t n=strspn(at,"0123456789");
    if(!n||n>=sizeof(token))return 0;
    memcpy(token,at,n);token[n]=0;reference=1;
    if(!put(TICKET,token,0600))return 0;
    return verifyPF();
}
static int enabled(CFDictionaryRef d,CFStringRef key){
    CFTypeRef x=CFDictionaryGetValue(d,key);int v=0;if(!x)return 0;
    if(CFGetTypeID(x)==CFBooleanGetTypeID())return CFBooleanGetValue(x);
    if(CFGetTypeID(x)==CFNumberGetTypeID())CFNumberGetValue(x,kCFNumberIntType,&v);
    return v!=0;
}
static int pacState(void){
    CFDictionaryRef d=SCDynamicStoreCopyProxies(netStore);if(!d)return -1;
    int other=enabled(d,CFSTR("HTTPEnable"))||enabled(d,CFSTR("HTTPSEnable"))||enabled(d,CFSTR("SOCKSEnable"))||enabled(d,CFSTR("ProxyAutoDiscoveryEnable"))||enabled(d,CFSTR("FTPEnable"));
    int used=enabled(d,CFSTR("ProxyAutoConfigEnable"));
    CFTypeRef val=CFDictionaryGetValue(d,CFSTR("ProxyAutoConfigURLString"));
    int ours=val&&CFEqual(val,CFSTR(PACURL));CFRelease(d);
    if(other || (used&&!ours))return -1;
    return used&&ours;
}
static CFStringRef primaryKey(void){
    CFDictionaryRef d=SCDynamicStoreCopyValue(netStore,CFSTR("State:/Network/Global/IPv4"));
    if(!d)return NULL;
    CFStringRef a=CFGetTypeID(d)==CFDictionaryGetTypeID()?CFDictionaryGetValue(d,CFSTR("PrimaryService")):NULL;
    CFStringRef k=NULL;
    if(a&&CFGetTypeID(a)==CFStringGetTypeID()&&CFStringGetLength(a)==36)
        k=CFStringCreateWithFormat(NULL,NULL,CFSTR("State:/Network/Service/%@/Proxies"),a);
    CFRelease(d);return k;
}
static int setScopedDNS(void){
    int portN=38484,yesN=1;
    CFNumberRef port=CFNumberCreate(NULL,kCFNumberIntType,&portN),yes=CFNumberCreate(NULL,kCFNumberIntType,&yesN);
    const void *domains[]={DOMAINS};
    const void *ip[]={CFSTR("127.0.0.1")};
    CFArrayRef hosts=CFArrayCreate(NULL,domains,sizeof(domains)/sizeof(void *),&kCFTypeArrayCallBacks);
    CFArrayRef address=CFArrayCreate(NULL,ip,1,&kCFTypeArrayCallBacks);
    const void *keys[]={CFSTR("ServerAddresses"),CFSTR("ServerPort"),CFSTR("SupplementalMatchDomains"),CFSTR("SupplementalMatchDomainsNoSearch")};
    const void *values[]={address,port,hosts,yes};
    CFDictionaryRef v=CFDictionaryCreate(NULL,keys,values,4,&kCFTypeDictionaryKeyCallBacks,&kCFTypeDictionaryValueCallBacks);
    int ok=SCDynamicStoreAddTemporaryValue(netStore,CFSTR(DNSKEY),v);
    CFRelease(hosts);CFRelease(address);CFRelease(port);CFRelease(yes);CFRelease(v);return ok;
}
static int setProxy(CFStringRef key){
    int n=1;CFNumberRef yes=CFNumberCreate(NULL,kCFNumberIntType,&n);
    const void *keys[]={CFSTR("ProxyAutoConfigEnable"),CFSTR("ProxyAutoConfigURLString")};
    const void *values[]={yes,CFSTR(PACURL)};
    CFDictionaryRef v=CFDictionaryCreate(NULL,keys,values,2,&kCFTypeDictionaryKeyCallBacks,&kCFTypeDictionaryValueCallBacks);
    int ok=SCDynamicStoreAddTemporaryValue(netStore,key,v);
    CFRelease(yes);CFRelease(v);return ok;
}
static int networkReady(void){
    if(!relayReady()){closeStore();return 0;}
    if(!netStore)netStore=SCDynamicStoreCreate(NULL,CFSTR("Claude C++ local session"),NULL,NULL);
    if(!netStore)return 0;
    CFStringRef now=primaryKey();
    if(!now||pacState()<0){if(now)CFRelease(now);closeStore();return 0;}
    if(serviceKey&&!CFEqual(now,serviceKey)){CFRelease(now);closeStore();return 0;}
    if(!serviceKey){
        if(!setProxy(now)){CFRelease(now);return 0;}
        serviceKey=now;
    }else CFRelease(now);
    if(!ownsDNS)ownsDNS=setScopedDNS();
    if(!ownsDNS){closeStore();return 0;}
    CFTypeRef dns=SCDynamicStoreCopyValue(netStore,CFSTR(DNSKEY));
    CFTypeRef pac=SCDynamicStoreCopyValue(netStore,serviceKey);
    int live=dns&&pac;
    if(dns)CFRelease(dns);if(pac)CFRelease(pac);
    if(!live){closeStore();return 0;}
    return pacState()==1;
}
int main(int argc,char **argv){
    umask(077);
    if(geteuid()!=0||(argc!=2&&argc!=3)||!safeFile(SELF)||!safeFile(BIN))return 11;
    char *suffix=NULL;long requested=strtol(argv[1],&suffix,10);
    if(!suffix||*suffix||requested<2||requested>INT_MAX)return 12;
    client=(pid_t)requested;
    struct stat cons={0};if(stat("/dev/console",&cons))return 13;
    owner=cons.st_uid;
    struct group *g=getgrnam("localaccounts");
    if(!g||g->gr_gid!=61||!validOwner(client,owner))return 14;
    if(argc==2){
        pid_t child=fork();if(child<0)return 17;if(child>0)return 0;
        if(setsid()<0)_exit(18);
        int null=open("/dev/null",O_RDWR);
        if(null<0)_exit(18);
        for(int i=0;i<3;i++)dup2(null,i);
        if(null>2)close(null);
        chdir("/");
        char *const clean[]={"PATH=/usr/bin:/bin:/usr/sbin:/sbin","HOME=/var/root","LC_ALL=C",NULL};
        char *const worker[]={SELF,argv[1],"session",NULL};
        execve(SELF,worker,clean);
        _exit(18);
    }
    if(strcmp(argv[2],"session"))return 12;
    int fd=open(LOCK,O_RDWR|O_CREAT|O_NOFOLLOW|O_CLOEXEC,0600);
    if(fd<0||flock(fd,LOCK_EX|LOCK_NB)||clientsRemain())return 15;
    if(access(TICKET,F_OK)==0)return 16;
    signal(SIGPIPE,SIG_IGN);signal(SIGHUP,SIG_IGN);signal(SIGTERM,signalEnd);signal(SIGINT,signalEnd);
    state("starting");
    if(!activatePF()){state("filter_failed");releasePF();sleep(3);unlink(STATE);unlink(LOCK);close(fd);return 19;}
    int ready=0,tick=0,missing=0;
    while(!finish&&validOwner(client,owner)){
        if(tick%8==0&&!verifyPF()){state("filter_failed");finish=1;break;}
        if(networkReady()){
            ready++;missing=0;state(ready>=2?"ready":"checking");
        }else{
            ready=0;state("network_wait");missing++;
            if(missing>16&&!clientsRemain())break;
        }
        tick++;sleep(1);
    }
    state("closing");
    // An unexpected GUI exit must not remove the filter from live clients.
    while(clientsRemain()){if(!relayReady())closeStore();state("closing");sleep(1);}
    closeStore();releasePF();unlink(STATE);unlink(LOCK);close(fd);return 0;
}
