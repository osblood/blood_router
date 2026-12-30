/* The node of Mycelium, where Blood does not reach: AES-256-GCM of OpenSSL with keys that stay set up, and the sockets
 * of links and of the calls on the own network. See mesh_letters.blood and mesh_live.blood. */
#define _GNU_SOURCE
#include "apart.h"
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <openssl/evp.h>
#include <openssl/rand.h>
#include <stdlib.h>
#include <string.h>
#ifdef __linux__
#include <sys/eventfd.h>
#endif

#define TAG 16
#define NONCE 12
#define GROUP "ff02::cafe"

struct pair { EVP_CIPHER_CTX *out, *in; };

int32_t hero_keys_x_shared(const uint8_t *, size_t, const uint8_t *, size_t, uint8_t *, size_t);

void hero_mesh_close(int64_t h) {
    struct pair *p = (struct pair *)(intptr_t)h;
    if (!p) return;
    EVP_CIPHER_CTX_free(p->out);
    EVP_CIPHER_CTX_free(p->in);
    free(p);
}

/* What two nodes share, ready for use; 0 when it cannot be. Not for two threads at once. */
int64_t hero_mesh_open(const uint8_t *seed, size_t seed_len, const uint8_t *pub, size_t pub_len) {
    uint8_t key[32];
    if (hero_keys_x_shared(seed, seed_len, pub, pub_len, key, sizeof key) != 0) return 0;
    struct pair *p = calloc(1, sizeof *p);
    int ok = p && (p->out = EVP_CIPHER_CTX_new()) && (p->in = EVP_CIPHER_CTX_new())
        && EVP_EncryptInit_ex(p->out, EVP_aes_256_gcm(), NULL, key, NULL) == 1
        && EVP_DecryptInit_ex(p->in, EVP_aes_256_gcm(), NULL, key, NULL) == 1;
    OPENSSL_cleanse(key, sizeof key);
    if (!ok) { hero_mesh_close((int64_t)(intptr_t)p); return 0; }
    return (int64_t)(intptr_t)p;
}

/* `out` is the text, its tag, and a nonce that is drawn here. */
int32_t hero_mesh_seal(int64_t h, const uint8_t *head, size_t head_len, const uint8_t *body, size_t body_len, uint8_t *out, size_t out_len) {
    struct pair *p = (struct pair *)(intptr_t)h;
    size_t n = head_len + body_len;
    if (!p || n > 65535 || out_len != n + TAG + NONCE) return 1;
    int k = 0;
    uint8_t *nonce = out + n + TAG;
    return RAND_bytes(nonce, NONCE) == 1 && EVP_EncryptInit_ex(p->out, NULL, NULL, NULL, nonce) == 1
        && EVP_EncryptUpdate(p->out, out, &k, head, (int)head_len) == 1
        && (body_len == 0 || EVP_EncryptUpdate(p->out, out + head_len, &k, body, (int)body_len) == 1)
        && EVP_EncryptFinal_ex(p->out, out + n, &k) == 1
        && EVP_CIPHER_CTX_ctrl(p->out, EVP_CTRL_AEAD_GET_TAG, TAG, out + n) == 1 ? 0 : 1;
}

/* How long the text is, or -1. */
int32_t hero_mesh_unseal(int64_t h, const uint8_t *in, size_t in_len, uint8_t *out, size_t out_len) {
    struct pair *p = (struct pair *)(intptr_t)h;
    if (!p || in_len < TAG + NONCE || in_len > 65535 || out_len < in_len - TAG - NONCE) return -1;
    size_t n = in_len - TAG - NONCE;
    int k = 0;
    int ok = EVP_DecryptInit_ex(p->in, NULL, NULL, NULL, in + n + TAG) == 1
        && (n == 0 || EVP_DecryptUpdate(p->in, out, &k, in, (int)n) == 1)
        && EVP_CIPHER_CTX_ctrl(p->in, EVP_CTRL_AEAD_SET_TAG, TAG, (void *)(in + n)) == 1
        && EVP_DecryptFinal_ex(p->in, out + n, &k) == 1;
    if (!ok) { OPENSSL_cleanse(out, n); return -1; }
    return (int32_t)n;
}

int32_t hero_mesh_random(uint8_t *out, size_t len) { return len <= 4096 && RAND_bytes(out, (int)len) == 1 ? 0 : 1; }

/* Sockets. An address is 16 bytes; one of IPv4 is written as ::ffff:a.b.c.d. */

static int is_v4(const uint8_t *a) { static const uint8_t p[12] = {0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xff}; return memcmp(a, p, 12) == 0; }

static int tune(int fd) {
    int one = 1;
    setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
#ifdef __APPLE__
    int gone = 15; /* seconds */
    setsockopt(fd, IPPROTO_TCP, TCP_RXT_CONNDROPTIME, &gone, sizeof gone);
#else
    unsigned gone = 15000;
    setsockopt(fd, IPPROTO_TCP, TCP_USER_TIMEOUT, &gone, sizeof gone);
    setsockopt(fd, IPPROTO_TCP, TCP_CONGESTION, "bbr", 3); /* where it is there */
#endif
    return fd;
}

/* Listens at a port of all addresses; -errno when it cannot. */
int32_t hero_mesh_listen(int32_t port) {
    int fd = new_socket(AF_INET6, SOCK_STREAM), one = 1, zero = 0;
    struct sockaddr_in6 at = {.sin6_family = AF_INET6, .sin6_port = htons((uint16_t)port)};
    if (fd < 0) return -told(errno);
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
    setsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, &zero, sizeof zero);
    if (bind(fd, (struct sockaddr *)&at, sizeof at) != 0 || listen(fd, 128) != 0) { int e = errno; close(fd); return -told(e); }
    return fd;
}

int32_t hero_mesh_port(int32_t fd) {
    struct sockaddr_in6 at;
    socklen_t n = sizeof at;
    return getsockname(fd, (struct sockaddr *)&at, &n) == 0 ? ntohs(at.sin6_port) : 0;
}

/* The next one that came, with where from; -errno when there is none. */
int32_t hero_mesh_accept(int32_t fd, uint8_t *from, size_t from_len, uint8_t *port, size_t port_len) {
    struct sockaddr_in6 at;
    socklen_t n = sizeof at;
    if (from_len != 16 || port_len != 2) return -EINVAL;
    int s = next_of(fd, (struct sockaddr *)&at, &n);
    if (s < 0) return -told(errno);
    memcpy(from, &at.sin6_addr, 16);
    memcpy(port, &at.sin6_port, 2);
    return tune(s);
}

/* Begins to connect. When the socket can be written to, hero_mesh_dialed says how it went. */
int32_t hero_mesh_dial(const uint8_t *to, size_t to_len, int32_t port, uint32_t scope) {
    if (to_len != 16) return -EINVAL;
    int v4 = is_v4(to), fd = new_socket(v4 ? AF_INET : AF_INET6, SOCK_STREAM), r;
    if (fd < 0) return -told(errno);
    tune(fd);
    if (v4) {
        struct sockaddr_in at = {.sin_family = AF_INET, .sin_port = htons((uint16_t)port)};
        memcpy(&at.sin_addr, to + 12, 4);
        r = connect(fd, (struct sockaddr *)&at, sizeof at);
    } else {
        struct sockaddr_in6 at = {.sin6_family = AF_INET6, .sin6_port = htons((uint16_t)port), .sin6_scope_id = scope};
        memcpy(&at.sin6_addr, to, 16);
        r = connect(fd, (struct sockaddr *)&at, sizeof at);
    }
    if (r != 0 && errno != EINPROGRESS) { int e = errno; close(fd); return -told(e); }
    return fd;
}

int32_t hero_mesh_dialed(int32_t fd) {
    int e = 0;
    socklen_t n = sizeof e;
    return getsockopt(fd, SOL_SOCKET, SO_ERROR, &e, &n) != 0 ? errno : e;
}

/* Neither waits: how many bytes, 0 when the other side ended, or -errno. */
int64_t hero_mesh_send(int32_t fd, const uint8_t *b, size_t len) {
    ssize_t n;
    do n = send(fd, b, len, MSG_DONTWAIT | MSG_NOSIGNAL); while (n < 0 && errno == EINTR);
    return n < 0 ? -told(errno) : n;
}
int64_t hero_mesh_recv(int32_t fd, uint8_t *b, size_t len) {
    ssize_t n;
    do n = recv(fd, b, len, MSG_DONTWAIT); while (n < 0 && errno == EINTR);
    return n < 0 ? -told(errno) : n;
}
void hero_mesh_shut(int32_t fd) { close(fd); }

/* Waits for all sockets at once. Each has a number, and a socket that is closed is not waited for any more. With `edge`
 * it is told once that there is something, and not again until there is more. */
#ifdef __APPLE__
int32_t hero_mesh_poll_new(void) { int fd = new_poll(); return fd < 0 ? -told(errno) : fd; }
int32_t hero_mesh_watch(int32_t poll, int32_t fd, uint64_t token, int32_t edge) {
    struct kevent e[2];
    EV_SET(&e[0], fd, EVFILT_READ, EV_ADD | (edge ? EV_CLEAR : 0), 0, 0, (void *)(uintptr_t)token);
    EV_SET(&e[1], fd, EVFILT_WRITE, EV_ADD | EV_CLEAR, 0, 0, (void *)(uintptr_t)token);
    return kevent(poll, e, edge ? 2 : 1, NULL, 0, NULL) == 0 ? 0 : -told(errno);
}
/* The numbers of those with something new, eight bytes each. To read and to write are two events here; each number is told once. */
int32_t hero_mesh_wait(int32_t poll, uint8_t *out, size_t len, int32_t ms) {
    struct kevent e[64];
    struct timespec t = {.tv_sec = ms / 1000, .tv_nsec = (long)(ms % 1000) * 1000000};
    int n = kevent(poll, NULL, 0, e, len / 8 < 64 ? (int)(len / 8) : 64, ms < 0 ? NULL : &t), k = 0;
    if (n < 0) return errno == EINTR ? 0 : -told(errno);
    for (int i = 0; i < n; i++) {
        uint64_t token = (uint64_t)(uintptr_t)e[i].udata;
        int j = 0;
        while (j < k && memcmp(out + 8 * j, &token, 8) != 0) j++;
        if (j == k) memcpy(out + 8 * k++, &token, 8);
    }
    return k;
}

/* Wakes the thread that waits for all of them: a kqueue with one event that we raise ourselves. */
int32_t hero_mesh_bell(void) {
    int fd = kqueue();
    struct kevent e;
    EV_SET(&e, 1, EVFILT_USER, EV_ADD | EV_CLEAR, 0, 0, NULL);
    if (fd >= 0 && kevent(fd, &e, 1, NULL, 0, NULL) != 0) { int bad = errno; close(fd); return -told(bad); }
    return fd < 0 ? -told(errno) : fd;
}
void hero_mesh_ring(int32_t fd) {
    struct kevent e;
    EV_SET(&e, 1, EVFILT_USER, 0, NOTE_TRIGGER, 0, NULL);
    (void)kevent(fd, &e, 1, NULL, 0, NULL);
}
void hero_mesh_quiet(int32_t fd) {
    struct kevent e;
    struct timespec now = {0};
    (void)kevent(fd, NULL, 0, &e, 1, &now);
}
#else
int32_t hero_mesh_poll_new(void) { int fd = new_poll(); return fd < 0 ? -told(errno) : fd; }
int32_t hero_mesh_watch(int32_t poll, int32_t fd, uint64_t token, int32_t edge) {
    struct epoll_event e = {.events = EPOLLIN | (edge ? EPOLLOUT | EPOLLRDHUP | EPOLLET : 0), .data.u64 = token};
    return epoll_ctl(poll, EPOLL_CTL_ADD, fd, &e) == 0 ? 0 : -errno;
}
/* The numbers of those with something new, eight bytes each. */
int32_t hero_mesh_wait(int32_t poll, uint8_t *out, size_t len, int32_t ms) {
    struct epoll_event e[64];
    int n = epoll_wait(poll, e, len / 8 < 64 ? (int)(len / 8) : 64, ms);
    if (n < 0) return errno == EINTR ? 0 : -errno;
    for (int i = 0; i < n; i++) memcpy(out + 8 * i, &e[i].data.u64, 8);
    return n;
}

/* Wakes the thread that waits for all of them. */
int32_t hero_mesh_bell(void) { int fd = eventfd(0, EFD_NONBLOCK | EFD_CLOEXEC); return fd < 0 ? -errno : fd; }
void hero_mesh_ring(int32_t fd) { uint64_t one = 1; ssize_t n = write(fd, &one, 8); (void)n; }
void hero_mesh_quiet(int32_t fd) { uint64_t x; ssize_t n = read(fd, &x, 8); (void)n; }
#endif

/* The calls on the own network. The port is shared with other nodes on this machine, and each of them hears all calls. */
int32_t hero_mesh_ear(int32_t port) {
    int fd = new_socket(AF_INET6, SOCK_DGRAM), one = 1;
    struct sockaddr_in6 at = {.sin6_family = AF_INET6, .sin6_port = htons((uint16_t)port)};
    if (fd < 0) return -told(errno);
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
#ifdef __APPLE__
    setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, &one, sizeof one); /* here this is what lets more than one hear them */
#endif
    setsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, &one, sizeof one);
    /* Another Hero on this machine is a neighbour too. */
    setsockopt(fd, IPPROTO_IPV6, IPV6_MULTICAST_LOOP, &one, sizeof one);
    if (bind(fd, (struct sockaddr *)&at, sizeof at) != 0) { int e = errno; close(fd); return -told(e); }
    return fd;
}

/* Joins on each network there is by now, and calls on each. Gives how many heard it leave. */
int32_t hero_mesh_call(int32_t fd, int32_t port, const uint8_t *b, size_t len) {
    struct ifaddrs *all = NULL;
    int n = 0;
    struct ipv6_mreq m = {0};
    if (getifaddrs(&all) != 0) return -told(errno);
    inet_pton(AF_INET6, GROUP, &m.ipv6mr_multiaddr);
    for (struct ifaddrs *i = all; i; i = i->ifa_next) {
        if (!i->ifa_addr || i->ifa_addr->sa_family != AF_INET6 || !(i->ifa_flags & IFF_UP) || !(i->ifa_flags & IFF_MULTICAST) || (i->ifa_flags & (IFF_LOOPBACK | IFF_POINTOPOINT))) continue;
#ifdef __APPLE__
        /* The radio for AirDrop is no network of ours. */
        if (strncmp(i->ifa_name, "awdl", 4) == 0 || strncmp(i->ifa_name, "llw", 3) == 0) continue;
#endif
        struct sockaddr_in6 *own = (struct sockaddr_in6 *)i->ifa_addr;
        if (!IN6_IS_ADDR_LINKLOCAL(&own->sin6_addr)) continue;
        m.ipv6mr_interface = if_nametoindex(i->ifa_name);
        if (m.ipv6mr_interface == 0) continue;
        setsockopt(fd, IPPROTO_IPV6, IPV6_JOIN_GROUP, &m, sizeof m); /* a second time does nothing */
        struct sockaddr_in6 to = {.sin6_family = AF_INET6, .sin6_port = htons((uint16_t)port), .sin6_addr = m.ipv6mr_multiaddr, .sin6_scope_id = m.ipv6mr_interface};
        if (sendto(fd, b, len, MSG_DONTWAIT, (struct sockaddr *)&to, sizeof to) == (ssize_t)len) n++;
    }
    freeifaddrs(all);
    return n;
}

/* One call that came: its length, who called and on which network; -errno when there is none. Only a neighbour is heard. */
int32_t hero_mesh_hear(int32_t fd, uint8_t *b, size_t len, uint8_t *from, size_t from_len, uint8_t *scope, size_t scope_len) {
    struct sockaddr_in6 at;
    socklen_t n = sizeof at;
    if (from_len != 16 || scope_len != 4) return -EINVAL;
    ssize_t got = recvfrom(fd, b, len, MSG_DONTWAIT, (struct sockaddr *)&at, &n);
    if (got < 0) return -told(errno);
    if (!IN6_IS_ADDR_LINKLOCAL(&at.sin6_addr)) return 0;
    uint32_t s = htonl(at.sin6_scope_id);
    memcpy(from, &at.sin6_addr, 16);
    memcpy(scope, &s, 4);
    return (int32_t)got;
}
