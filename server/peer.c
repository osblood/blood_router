/* Which account opened a TCP connection on this machine: see guard.blood. */
#include <arpa/inet.h>
#include <linux/inet_diag.h>
#include <linux/netlink.h>
#include <linux/sock_diag.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <stdint.h>
#include <string.h>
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

/* The account of the other end of `fd`, or ELSEWHERE for another machine, or UNKNOWN. The kernel is asked for the one
 * socket that has our two ends the other way round. */
int64_t hero_peer_account(int32_t fd) {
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
            if (open && d->idiag_inode != 0 && d->id.idiag_sport == ask.r.id.idiag_sport && d->id.idiag_dport == ask.r.id.idiag_dport) who = d->idiag_uid;
        }
    }
    close(nl);
    return who;
}

int64_t hero_peer_self(void) { return geteuid(); }
