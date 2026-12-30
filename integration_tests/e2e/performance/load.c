/* Load on an HTTP door over its Unix socket: CONNS connections, each sends the next request when it has its answer.
 * The same program for every router, so what differs is the router. Every answer is looked at: one that is not HTTP 200
 * with a "result" (or, with `error` as last word, an "error") is counted as wrong. Prints one line of JSON.
 * cc -O2 -pthread load.c -o load;  load SOCKET PATH BODY CONNS SECONDS [error] */
#define _GNU_SOURCE
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>

static const char *sock, *want = "\"result\":"; static char *msg; static size_t msg_len; static uint64_t from, until;
#define SLOTS 200000 /* of 10 us, so up to 2 s; the last one is all above */
typedef struct { uint64_t good, wrong, broken, bytes, worst; uint32_t *us; char sample[300]; } Out;

static uint64_t now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1000000000ull + t.tv_nsec; }
static int dial(void) {
  struct sockaddr_un a = {.sun_family = AF_UNIX}; strncpy(a.sun_path, sock, sizeof a.sun_path - 1);
  struct timeval tv = {20, 0};
  int fd = socket(AF_UNIX, SOCK_STREAM, 0);
  setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
  if (connect(fd, (struct sockaddr *)&a, sizeof a)) { close(fd); return -1; }
  return fd;
}
/* Reads one answer with Content-Length. 1 good, 0 wrong, -1 the connection is over. */
static int answer(int fd, char **buf, size_t *cap, uint64_t *bytes, char *sample) {
  size_t have = 0, need = 0, body = 0;
  for (;;) {
    if (have + 1 >= *cap) *buf = realloc(*buf, *cap *= 2);
    ssize_t n = recv(fd, *buf + have, *cap - have - 1, 0);
    if (n <= 0) return -1;
    have += n; (*buf)[have] = 0;
    if (!need) {
      char *end = strstr(*buf, "\r\n\r\n"); if (!end) continue;
      char *cl = strcasestr(*buf, "content-length:"); if (!cl || cl > end) return -1;
      body = end + 4 - *buf; need = body + strtoul(cl + 15, 0, 10);
    }
    if (have >= need) break;
  }
  *bytes += need;
  int ok = !strncmp(*buf + 9, "200", 3) && memmem(*buf + body, need - body, want, strlen(want));
  if (!ok && !*sample) snprintf(sample, 300, "%.*s", (int)(need - body > 290 ? 290 : need - body), *buf + body);
  return ok;
}
static void *run(void *p) {
  Out *o = p; size_t cap = 65536; char *buf = malloc(cap); int fd = -1;
  while (now() < until) {
    if (fd < 0 && (fd = dial()) < 0) { o->broken++; usleep(1000); continue; }
    uint64_t t = now(); size_t sent = 0; int ok = -1;
    while (sent < msg_len) { ssize_t n = send(fd, msg + sent, msg_len - sent, MSG_NOSIGNAL); if (n <= 0) break; sent += n; }
    if (sent == msg_len) ok = answer(fd, &buf, &cap, &o->bytes, o->sample);
    uint64_t d = now() - t;
    if (ok < 0) { o->broken++; close(fd); fd = -1; continue; }
    if (t < from) continue; /* warming up */
    if (ok) o->good++; else o->wrong++;
    if (d > o->worst) o->worst = d;
    uint64_t us = d / 10000; o->us[us < SLOTS ? us : SLOTS - 1]++;
  }
  if (fd >= 0) close(fd);
  return 0;
}
int main(int c, char **v) {
  if (c == 7) want = "\"error\":"; else if (c != 6) return fprintf(stderr, "load SOCKET PATH BODY CONNS SECONDS\n"), 2;
  sock = v[1]; int conns = atoi(v[4]); double secs = atof(v[5]);
  msg_len = asprintf(&msg, "POST %s HTTP/1.1\r\nHost: x\r\nContent-Type: application/json\r\nContent-Length: %zu\r\n\r\n%s", v[2], strlen(v[3]), v[3]);
  from = now() + 500000000ull; until = from + (uint64_t)(secs * 1e9);
  pthread_t *t = calloc(conns, sizeof *t); Out *o = calloc(conns, sizeof *o), all = {0}; all.us = calloc(SLOTS, 4);
  pthread_attr_t at; pthread_attr_init(&at); pthread_attr_setstacksize(&at, 262144);
  for (int i = 0; i < conns; i++) { o[i].us = calloc(SLOTS, 4); pthread_create(&t[i], &at, run, &o[i]); }
  const char *sample = "";
  for (int i = 0; i < conns; i++) {
    pthread_join(t[i], 0); all.good += o[i].good; all.wrong += o[i].wrong; all.broken += o[i].broken; all.bytes += o[i].bytes;
    if (o[i].worst > all.worst) all.worst = o[i].worst;
    if (*o[i].sample) sample = o[i].sample;
    for (int k = 0; k < SLOTS; k++) all.us[k] += o[i].us[k];
  }
  uint64_t n = all.good + all.wrong, seen = 0; double q[3] = {.5, .95, .99}; int at_us[3] = {0};
  for (int j = 0, k = 0; j < 3; j++) { while (k < SLOTS - 1 && seen + all.us[k] < q[j] * n) seen += all.us[k++]; at_us[j] = k * 10; }
  printf("{\"conns\":%d,\"per_second\":%.0f,\"p50_us\":%d,\"p95_us\":%d,\"p99_us\":%d,\"worst_us\":%lu,\"good\":%lu,\"wrong\":%lu,\"broken\":%lu}\n",
         conns, all.good / secs, at_us[0], at_us[1], at_us[2], all.worst / 1000, all.good, all.wrong, all.broken);
  if (*sample) fprintf(stderr, "wrong answer: %s\n", sample);
  return all.wrong || all.broken;
}
