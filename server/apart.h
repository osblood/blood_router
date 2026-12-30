/* What Linux has and macOS does not, for ports.c and mesh.c. Errors leave C with the numbers of Linux: Blood knows those. */
#pragma once
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <sys/socket.h>
#include <unistd.h>

#ifdef __APPLE__
#include <sys/event.h>
#include <time.h>

static inline int told(int e) {
    switch (e) {
    case EAGAIN: return 11;
    case EADDRINUSE: return 98;
    case EADDRNOTAVAIL: return 99;
    case ENETUNREACH: return 101;
    case ECONNABORTED: return 103;
    case ECONNRESET: return 104;
    case ENOTCONN: return 107;
    case ETIMEDOUT: return 110;
    case ECONNREFUSED: return 111;
    case EHOSTUNREACH: return 113;
    case EINPROGRESS: return 115;
    default: return e;
    }
}

/* The flags that Linux sets together with the call. A write to a socket that is gone must not end the program. */
static inline int set_up(int fd) {
    int one = 1;
    if (fd < 0) return fd;
    if (fcntl(fd, F_SETFD, FD_CLOEXEC) != 0 || fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK) != 0) {
        int e = errno;
        close(fd);
        errno = e;
        return -1;
    }
    (void)setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one);
    return fd;
}
static inline int new_socket(int family, int type) { return set_up(socket(family, type, 0)); }
static inline int next_of(int fd, struct sockaddr *from, socklen_t *n) { return set_up(accept(fd, from, n)); }

/* A kqueue is not taken along by fork, so it needs no flag for exec. */
static inline int new_poll(void) { return kqueue(); }
#else
#include <sys/epoll.h>
static inline int told(int e) { return e; }
static inline int new_socket(int family, int type) { return socket(family, type | SOCK_NONBLOCK | SOCK_CLOEXEC, 0); }
static inline int next_of(int fd, struct sockaddr *from, socklen_t *n) { return accept4(fd, from, n, SOCK_NONBLOCK | SOCK_CLOEXEC); }
static inline int new_poll(void) { return epoll_create1(EPOLL_CLOEXEC); }
#endif
