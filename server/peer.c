/* Which account opened a TCP connection on this machine: see guard.blood. */
#include <arpa/inet.h>
#ifdef __APPLE__
#include <libproc.h>
#include <netinet/tcp_fsm.h>
#include <pthread.h>
#include <stdlib.h>
#include <sys/proc_info.h>
#include <sys/un.h>
#else
#include <dirent.h>
#include <stdlib.h>
#include <linux/inet_diag.h>
#include <linux/netlink.h>
#include <linux/sock_diag.h>
#endif
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <stdint.h>
#include <string.h>
#include <stdio.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>

#define ELSEWHERE (-2)
#define UNKNOWN (-1)

/* 4 or 16 bytes of address and the port, both as they are on the wire. An IPv4 address in an IPv6 one is taken out. */
static int plain(const struct sockaddr_storage *s, uint32_t at[4], uint16_t *port) {
    memset(at, 0, 16);
    if (s->ss_family == AF_INET) {
        const struct sockaddr_in *v4 = (const struct sockaddr_in *)s;
        at[0] = v4->sin_addr.s_addr;
        *port = v4->sin_port;
        return AF_INET;
    }
    if (s->ss_family != AF_INET6) return 0;
    const struct sockaddr_in6 *v6 = (const struct sockaddr_in6 *)s;
    *port = v6->sin6_port;
    if (IN6_IS_ADDR_V4MAPPED(&v6->sin6_addr)) {
        memcpy(at, v6->sin6_addr.s6_addr + 12, 4);
        return AF_INET;
    }
    memcpy(at, v6->sin6_addr.s6_addr, 16);
    return AF_INET6;
}

static int is_loopback(int family, const uint32_t at[4]) {
    if (family == AF_INET) return (ntohl(at[0]) >> 24) == 127;
    return at[0] == 0 && at[1] == 0 && at[2] == 0 && at[3] == htonl(1);
}

#ifdef __APPLE__
/* macOS keeps the list of all connections for programs of Apple, and tells a program that is not root only what the
 * processes of its own account have open. So the other end is looked for there: found is our own account, and all else is
 * UNKNOWN. That also holds for root, whose processes cannot be seen: on macOS root does not come in at this door. */
#define MOST_PROCESSES 16384
#define MOST_FILES 65536

struct ends { int family; uint32_t them[4], us[4]; uint16_t their_port, our_port; };

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pid_t last; /* had the connection before this one: most often it has this one too */

static int same_address(int family, const uint32_t want[4], const struct in4in6_addr *v4, const struct in6_addr *v6) {
    return family == AF_INET ? v4->i46a_addr4.s_addr == want[0] : memcmp(v6->s6_addr, want, 16) == 0;
}

/* Whether this process has the other end open. The account that is told with a socket is always 0, so it is not used. */
static int has(pid_t pid, const struct ends *w, struct proc_fdinfo **files, int *room) {
    int n;
    for (;;) {
        n = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, *files, *room);
        if (n <= 0) return 0;
        if (n < *room) break;
        if (*room >= MOST_FILES * (int)sizeof **files) break;
        struct proc_fdinfo *more = realloc(*files, (size_t)*room * 2);
        if (!more) return 0;
        *files = more;
        *room *= 2;
    }
    for (int i = 0; i < n / (int)sizeof **files; i++) {
        struct socket_fdinfo f;
        if ((*files)[i].proc_fdtype != PROX_FDTYPE_SOCKET) continue;
        if (proc_pidfdinfo(pid, (*files)[i].proc_fd, PROC_PIDFDSOCKETINFO, &f, sizeof f) != (int)sizeof f || f.psi.soi_kind != SOCKINFO_TCP) continue;
        const struct tcp_sockinfo *t = &f.psi.soi_proto.pri_tcp;
        const struct in_sockinfo *s = &t->tcpsi_ini;
        if ((uint16_t)s->insi_lport != w->their_port || (uint16_t)s->insi_fport != w->our_port) continue;
        if (s->insi_vflag != (w->family == AF_INET ? INI_IPV4 : INI_IPV6)) continue;
        int open = t->tcpsi_state == TCPS_ESTABLISHED || t->tcpsi_state == TCPS_CLOSE_WAIT || t->tcpsi_state == TCPS_FIN_WAIT_1 || t->tcpsi_state == TCPS_FIN_WAIT_2;
        if (open && same_address(w->family, w->them, &s->insi_laddr.ina_46, &s->insi_laddr.ina_6)
            && same_address(w->family, w->us, &s->insi_faddr.ina_46, &s->insi_faddr.ina_6)) return 1;
    }
    return 0;
}

/* Whether a process is of our account now: `last` may be the number of another one by this time. */
static int is_ours(pid_t pid) {
    struct proc_bsdshortinfo b;
    return pid > 0 && proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &b, sizeof b) == (int)sizeof b && b.pbsi_uid == geteuid();
}

static int64_t ask(const struct ends *w) {
    int room = 1024 * (int)sizeof(struct proc_fdinfo);
    struct proc_fdinfo *files = malloc((size_t)room);
    pid_t *all = malloc(MOST_PROCESSES * sizeof *all);
    int64_t who = UNKNOWN;
    pthread_mutex_lock(&lock);
    pid_t first = last;
    pthread_mutex_unlock(&lock);
    if (files && all) {
        if (is_ours(first) && has(first, w, &files, &room)) who = geteuid();
        else {
            int n = proc_listpids(PROC_UID_ONLY, geteuid(), all, MOST_PROCESSES * (int)sizeof *all) / (int)sizeof *all;
            for (int i = 0; i < n && who == UNKNOWN; i++) if (all[i] > 0 && has(all[i], w, &files, &room)) {
                who = geteuid();
                pthread_mutex_lock(&lock);
                last = all[i];
                pthread_mutex_unlock(&lock);
            }
        }
    }
    free(files);
    free(all);
    return who;
}

/* The account of the other end of `fd`, or ELSEWHERE for another machine, or UNKNOWN. */
int64_t hero_peer_account(int32_t fd) {
    struct sockaddr_storage us, them;
    socklen_t n = sizeof us, m = sizeof them;
    struct ends w;
    if (getsockname(fd, (struct sockaddr *)&us, &n) != 0 || getpeername(fd, (struct sockaddr *)&them, &m) != 0) return UNKNOWN;
    w.family = plain(&them, w.them, &w.their_port);
    if (w.family == 0 || plain(&us, w.us, &w.our_port) != w.family) return UNKNOWN;
    if (!is_loopback(w.family, w.them)) return ELSEWHERE;
    int one = 1;
    (void)setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
    return ask(&w);
}
#else
/* The account of the other end of `fd`, or ELSEWHERE for another machine, or UNKNOWN. The kernel is asked for the one
 * socket that has our two ends the other way round. */
static int64_t look(int32_t fd, uint32_t *inode) {
    struct sockaddr_storage us, them;
    socklen_t n = sizeof us, m = sizeof them;
    if (getsockname(fd, (struct sockaddr *)&us, &n) != 0 || getpeername(fd, (struct sockaddr *)&them, &m) != 0) return UNKNOWN;
    struct { struct nlmsghdr h; struct inet_diag_req_v2 r; } ask;
    memset(&ask, 0, sizeof ask);
    int family = plain(&them, ask.r.id.idiag_src, &ask.r.id.idiag_sport);
    if (family == 0 || plain(&us, ask.r.id.idiag_dst, &ask.r.id.idiag_dport) != family) return UNKNOWN;
    if (!is_loopback(family, ask.r.id.idiag_src)) return ELSEWHERE;
    int one = 1;
    (void)setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
    ask.h.nlmsg_len = sizeof ask;
    ask.h.nlmsg_type = SOCK_DIAG_BY_FAMILY;
    ask.h.nlmsg_flags = NLM_F_REQUEST;
    ask.r.sdiag_family = (uint8_t)family;
    ask.r.sdiag_protocol = IPPROTO_TCP;
    ask.r.idiag_states = ~0U;
    ask.r.id.idiag_cookie[0] = ask.r.id.idiag_cookie[1] = INET_DIAG_NOCOOKIE;

    int nl = socket(AF_NETLINK, SOCK_DGRAM | SOCK_CLOEXEC, NETLINK_SOCK_DIAG);
    if (nl < 0) return UNKNOWN;
    struct timeval wait = { .tv_sec = 1 };
    struct sockaddr_nl kernel = { .nl_family = AF_NETLINK }, from;
    int64_t who = UNKNOWN;
    union { struct nlmsghdr h; char all[4096]; } got;
    socklen_t f = sizeof from;
    (void)setsockopt(nl, SOL_SOCKET, SO_RCVTIMEO, &wait, sizeof wait);
    if (sendto(nl, &ask, sizeof ask, 0, (struct sockaddr *)&kernel, sizeof kernel) == (ssize_t)sizeof ask) {
        ssize_t len = recvfrom(nl, &got, sizeof got, 0, (struct sockaddr *)&from, &f);
        if (len > 0 && from.nl_pid == 0 && NLMSG_OK(&got.h, (size_t)len) && got.h.nlmsg_type == SOCK_DIAG_BY_FAMILY
            && got.h.nlmsg_len >= NLMSG_LENGTH(sizeof(struct inet_diag_msg))) {
            const struct inet_diag_msg *d = NLMSG_DATA(&got.h);
            /* A connection that is closing has no account any more, and the kernel then says 0, which is root. */
            int open = d->idiag_state == TCP_ESTABLISHED || d->idiag_state == TCP_CLOSE_WAIT || d->idiag_state == TCP_FIN_WAIT1 || d->idiag_state == TCP_FIN_WAIT2;
            if (open && d->idiag_inode != 0 && d->id.idiag_sport == ask.r.id.idiag_sport && d->id.idiag_dport == ask.r.id.idiag_dport) {
                who = d->idiag_uid;
                *inode = d->idiag_inode;
            }
        }
    }
    close(nl);
    return who;
}

int64_t hero_peer_account(int32_t fd) {
    uint32_t inode;
    return look(fd, &inode);
}
#endif

/* Who is at the other end: out[0] is the process, of a socket of this machine; out[1] the number of its connection and out[2]
 * its account. What is not known stays as it was. */
void hero_peer_caller(int32_t fd, int64_t *out, size_t len) {
    struct sockaddr_storage us;
    socklen_t n = sizeof us;
    if (len < 3 || getsockname(fd, (struct sockaddr *)&us, &n) != 0) return;
    if (us.ss_family == AF_UNIX) {
#ifdef __APPLE__
        pid_t pid = 0;
        socklen_t size = sizeof pid;
        if (getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &size) == 0 && pid > 0) { out[0] = pid; out[2] = geteuid(); }
#else
        struct { int32_t pid; uint32_t uid, gid; } who = {0};
        socklen_t size = sizeof who;
        if (getsockopt(fd, SOL_SOCKET, SO_PEERCRED, &who, &size) == 0 && size == sizeof who) { out[0] = who.pid; out[2] = who.uid; }
#endif
        return;
    }
#ifndef __APPLE__
    uint32_t inode = 0;
    int64_t account = look(fd, &inode);
    if (account >= 0) { out[1] = inode; out[2] = account; }
#endif
}

/* The process that has the connection with this number open. Of another account nothing can be seen, unless we are root. */
int32_t hero_peer_holder(uint64_t inode) {
#ifdef __APPLE__
    (void)inode;
    return 0;
#else
    char want[64], path[300], there[64];
    snprintf(want, sizeof want, "socket:[%llu]", (unsigned long long)inode);
    DIR *all = opendir("/proc");
    if (!all) return 0;
    int32_t found = 0;
    for (struct dirent *p; !found && (p = readdir(all));) {
        int pid = atoi(p->d_name);
        if (pid <= 0) continue;
        snprintf(path, sizeof path, "/proc/%d/fd", pid);
        DIR *open = opendir(path);
        if (!open) continue;
        for (struct dirent *f; !found && (f = readdir(open));) {
            ssize_t n = readlinkat(dirfd(open), f->d_name, there, sizeof there - 1);
            if (n <= 0) continue;
            there[n] = 0;
            if (strcmp(there, want) == 0) found = pid;
        }
        closedir(open);
    }
    closedir(all);
    return found;
#endif
}

int64_t hero_peer_self(void) { return geteuid(); }

/* Where this program stands, and how long that is. 0 on Linux, where /proc says it. */
int32_t hero_peer_program(uint8_t *out, size_t len) {
#ifdef __APPLE__
    char path[PROC_PIDPATHINFO_MAXSIZE];
    int n = proc_pidpath(getpid(), path, sizeof path);
    if (n <= 0 || (size_t)n > len) return 0;
    memcpy(out, path, (size_t)n);
    return n;
#else
    (void)out;
    (void)len;
    return 0;
#endif
}
