/* A port of this machine for each other Hero, all at the one door that is there: see ports.blood. The server of that door
 * waits for a listener, and an epoll handle (macOS: a kqueue) that holds many listeners can be waited for in the same way. */
#define _GNU_SOURCE
#include "../lib/mycelium_node/apart.h"
#include <arpa/inet.h>
#include <netinet/in.h>
#include <pthread.h>
#include <errno.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#define FROM 19000
#define COUNT 900

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static int all = -1;
static int first = -1;
static int fds[COUNT]; /* 0: closed */
static int given = -1; /* what the server waits for */

#ifdef __APPLE__
static int watch(int fd) {
    struct kevent e;
    EV_SET(&e, fd, EVFILT_READ, EV_ADD, 0, 0, NULL);
    return kevent(all, &e, 1, NULL, 0, NULL);
}
/* A listener at which somebody waits. 0: none, -1: an error. */
static int ready(int *fd) {
    struct kevent e;
    struct timespec now = {0};
    int n = kevent(all, NULL, 0, &e, 1, &now);
    if (n > 0) *fd = (int)e.ident;
    return n;
}
#else
static int watch(int fd) {
    struct epoll_event e = {.events = EPOLLIN, .data.fd = fd};
    return epoll_ctl(all, EPOLL_CTL_ADD, fd, &e);
}
/* A listener at which somebody waits. 0: none, -1: an error. */
static int ready(int *fd) {
    struct epoll_event e;
    int n = epoll_wait(all, &e, 1, 0);
    if (n > 0) *fd = e.data.fd;
    return n;
}
#endif

/* Takes the listener of the door, and gives what its server is to wait for in its place. -1: it stays as it is. */
int32_t hero_ports_begin(int32_t listener) {
    pthread_mutex_lock(&lock);
    int out = -1;
    if (all < 0 && (all = new_poll()) >= 0) {
        if (watch(listener) == 0 && (out = fcntl(all, F_DUPFD_CLOEXEC, 3)) >= 0) { first = listener; given = out; }
        else { close(all); all = -1; out = -1; }
    }
    pthread_mutex_unlock(&lock);
    return out;
}

/* Whether this is a handle that cannot be told not to wait: a kqueue. hero_ports_accept never waits. */
int32_t hero_ports_never_waits(int32_t fd) {
#ifdef __APPLE__
    pthread_mutex_lock(&lock);
    int yes = fd >= 0 && fd == given;
    pthread_mutex_unlock(&lock);
    return yes;
#else
    (void)fd;
    return 0;
#endif
}

/* The next connection at any of them, or -errno. */
int32_t hero_ports_accept(void) {
    pthread_mutex_lock(&lock);
    int out = -told(EAGAIN), from;
    for (int i = 0; i <= COUNT && out == -told(EAGAIN); i++) {
        int n = ready(&from);
        if (n == 0) break;
        if (n < 0) { out = -told(errno); break; }
        int fd = next_of(from, NULL, NULL);
        out = fd >= 0 ? fd : errno == ECONNABORTED || errno == EINTR ? -told(EAGAIN) : -told(errno);
    }
    pthread_mutex_unlock(&lock);
    return out;
}

/* 0, or why not. One that is open already is good. */
int32_t hero_ports_open(int32_t port) {
    if (port < FROM || port >= FROM + COUNT) return EINVAL;
    pthread_mutex_lock(&lock);
    int bad = 0;
    if (all < 0) bad = ENOTCONN;
    else if (fds[port - FROM] == 0) {
        int fd = new_socket(AF_INET, SOCK_STREAM), one = 1;
        struct sockaddr_in at = {.sin_family = AF_INET, .sin_port = htons((uint16_t)port), .sin_addr.s_addr = htonl(INADDR_LOOPBACK)};
        if (fd < 0) bad = errno;
        else if (setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one) != 0 || bind(fd, (struct sockaddr *)&at, sizeof at) != 0 || listen(fd, 128) != 0 || watch(fd) != 0) {
            bad = errno;
            close(fd);
        } else fds[port - FROM] = fd;
    }
    pthread_mutex_unlock(&lock);
    return told(bad);
}

void hero_ports_close(int32_t port) {
    if (port < FROM || port >= FROM + COUNT) return;
    pthread_mutex_lock(&lock);
    if (fds[port - FROM] > 0) { close(fds[port - FROM]); fds[port - FROM] = 0; }
    pthread_mutex_unlock(&lock);
}

/* The door is shut: every port with it. */
void hero_ports_end(void) {
    pthread_mutex_lock(&lock);
    for (int i = 0; i < COUNT; i++) if (fds[i] > 0) { close(fds[i]); fds[i] = 0; }
    if (first >= 0) close(first);
    if (all >= 0) close(all);
    all = first = given = -1;
    pthread_mutex_unlock(&lock);
}

/* The second name of a socket file, see guard_sockets. Both texts end with a 0. 0: gives the socket the second name. 1: gives it
 * its first name again when that is gone (1: done). 2: takes both names away, the first only when it is still ours. */
int32_t hero_ports_socket_file(const uint8_t *path, size_t path_len, const uint8_t *kept, size_t kept_len, int32_t what) {
    if (path_len < 2 || kept_len < 2 || path[path_len - 1] || kept[kept_len - 1]) return -EINVAL;
    const char *p = (const char *)path, *k = (const char *)kept;
    struct stat a, b;
    int here = lstat(p, &a) == 0, gone = !here && errno == ENOENT;
    if (what == 0) {
        if (!here || !S_ISSOCK(a.st_mode)) return -ENOENT;
        if (lstat(k, &b) == 0 && !S_ISSOCK(b.st_mode)) return -EEXIST;
        unlink(k);
        return link(p, k) ? -errno : 0;
    }
    if (lstat(k, &b) || !S_ISSOCK(b.st_mode)) return -ENOENT;
    if (what == 1) {
        if (!gone) return 0;
        char folder[1024];
        const char *end = strrchr(p, '/');
        if (end && (size_t)(end - p) < sizeof folder) {
            memcpy(folder, p, (size_t)(end - p));
            folder[end - p] = 0;
            mkdir(folder, 0755);
        }
        return link(k, p) ? -errno : 1;
    }
    if (here && a.st_ino == b.st_ino && a.st_dev == b.st_dev) unlink(p);
    return unlink(k) ? -errno : 0;
}
