/* A port of this machine for each other Hero, all at the one door that is there: see ports.blood. The server of that door
 * waits for a listener, and an epoll handle that holds many listeners can be waited for in the same way. */
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <pthread.h>
#include <stdint.h>
#include <sys/epoll.h>
#include <sys/socket.h>
#include <unistd.h>

#define FROM 19000
#define COUNT 900

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static int all = -1;
static int first = -1;
static int fds[COUNT]; /* 0: closed */

static int watch(int fd) {
    struct epoll_event e = {.events = EPOLLIN, .data.fd = fd};
    return epoll_ctl(all, EPOLL_CTL_ADD, fd, &e);
}

/* Takes the listener of the door, and gives what its server is to wait for in its place. -1: it stays as it is. */
int32_t hero_ports_begin(int32_t listener) {
    pthread_mutex_lock(&lock);
    int out = -1;
    if (all < 0 && (all = epoll_create1(EPOLL_CLOEXEC)) >= 0) {
        if (watch(listener) == 0 && (out = fcntl(all, F_DUPFD_CLOEXEC, 3)) >= 0) first = listener;
        else { close(all); all = -1; out = -1; }
    }
    pthread_mutex_unlock(&lock);
    return out;
}

/* The next connection at any of them, or -errno. */
int32_t hero_ports_accept(void) {
    pthread_mutex_lock(&lock);
    int out = -EAGAIN;
    struct epoll_event e;
    for (int i = 0; i <= COUNT && out == -EAGAIN; i++) {
        int n = epoll_wait(all, &e, 1, 0);
        if (n == 0) break;
        if (n < 0) { out = -errno; break; }
        int fd = accept4(e.data.fd, NULL, NULL, SOCK_NONBLOCK | SOCK_CLOEXEC);
        out = fd >= 0 ? fd : errno == ECONNABORTED || errno == EINTR ? -EAGAIN : -errno;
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
        int fd = socket(AF_INET, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0), one = 1;
        struct sockaddr_in at = {.sin_family = AF_INET, .sin_port = htons((uint16_t)port), .sin_addr.s_addr = htonl(INADDR_LOOPBACK)};
        if (fd < 0) bad = errno;
        else if (setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one) != 0 || bind(fd, (struct sockaddr *)&at, sizeof at) != 0 || listen(fd, 128) != 0 || watch(fd) != 0) {
            bad = errno;
            close(fd);
        } else fds[port - FROM] = fd;
    }
    pthread_mutex_unlock(&lock);
    return bad;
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
    all = first = -1;
    pthread_mutex_unlock(&lock);
}
