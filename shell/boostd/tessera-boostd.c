/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * tessera-boostd: the interaction and launch boost helper (docs/PERF-ROADMAP.md, P1).
 *
 * Runs as root (systemd: tessera-boost.socket + tessera-boost.service). The shell, running as
 * the session user, sends one-line verbs on a Unix socket only that user can open:
 *
 *   launch          an app launch started          -> CPU floor CPU_LAUNCH_PCT for LAUNCH_MS
 *   idle            the launch is over (1st frame) -> the launch boost ends
 *   touch           a finger is down (renewal)     -> CPU floor CPU_TOUCH_PCT for TOUCH_MAX_MS
 *   release         all fingers are up             -> the touch boost ends after RELEASE_TAIL_MS
 *   animating <ms>  something moves for <ms>       -> touch level for min(ms, TOUCH_MAX_MS)
 *
 * While any boost is active it raises cpu.uclamp.min of the session's cgroup and its ancestors
 * (a child's floor is capped by its parent's; see tessera-session-boost) and the GPU's devfreq
 * min_freq. The session's cgroup is the one the connected shell runs in, read from
 * /proc/<pid>/cgroup on accept: its name carries the login session's number and changes with
 * every start of the session, so it cannot be configured (CGROUP= still overrides it).
 * Nothing a client sends is ever used as a path or a value: the verbs only select between
 * levels and files fixed by the config and the kernel. Safety:
 *   - every boost has a deadline (at most HARD_MAX_MS = 2 s) and lapses without renewal;
 *   - the original values are restored when the last boost lapses, when its client
 *     disconnects, on SIGTERM/SIGINT/exit, and on the next start or `--restore` after a crash
 *     (they are kept in STATE_FILE while a boost is applied);
 *   - a boost never lowers a value (it writes only what is above the original);
 *   - only the shell may connect: on accept the peer's uid must be UID and its /proc/<pid>/exe
 *     SHELL_EXE (any other program of the session user is closed at once), and at most
 *     MAX_CLIENTS connections are open, so nothing else can hold a boost or fill the slots.
 *
 * Config: /etc/tessera/boost.conf (KEY=VALUE lines, # comments; TESSERA_BOOST_CONF names
 * another file); each key can also be set as environment TESSERA_BOOST_<KEY> (units, tests).
 * Keys and defaults are in `defaults` below, documented in docs/DEVICE-TUNING.md.
 *
 * Usage: tessera-boostd [--restore]   (socket: systemd's LISTEN_FDS, else binds SOCKET)
 */
#define _GNU_SOURCE
#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>

#define HARD_MAX_MS 2000 /* no boost outlives its last renewal by more than this */
#define MAX_CLIENTS 2 /* the shell needs one; a second covers its reconnect */
#define MAX_BAD_LINES 8
#define MAX_PATHS 16
#define LINE_MAX_LEN 64

static struct {
    long cpu_launch_pct, cpu_touch_pct, launch_ms, touch_max_ms, release_tail_ms;
    char gpu_boost[32]; /* mid | max | off | <Hz> */
    char cgroup[256];   /* the session's cgroup, below cgroup_fs; "" = the connected shell's own */
    char cgroup_fs[256];
    char devfreq_dir[256];
    char socket[256];
    char state_file[256];
    char shell_exe[256]; /* the only program allowed to connect */
    char proc[256];      /* /proc (tests: a fake one, for the cgroup only) */
    long uid;            /* ... and the only user */
} cfg;

static const struct { const char *key, *def; } defaults[] = {
    {"CPU_LAUNCH_PCT", "60"},
    {"CPU_TOUCH_PCT", "40"},
    {"LAUNCH_MS", "1500"},
    {"TOUCH_MAX_MS", "2000"},
    {"RELEASE_TAIL_MS", "300"},
    {"GPU_BOOST", "off"},
    {"CGROUP", ""},
    {"CGROUP_FS", "/sys/fs/cgroup"},
    {"DEVFREQ_DIR", "/sys/class/devfreq"},
    {"SOCKET", "/run/tessera-boost.sock"},
    {"STATE_FILE", "/run/tessera-boost/state"},
    {"SHELL_EXE", "/usr/bin/tessera"},
    {"PROC", "/proc"},
    {"UID", "1000"},
};

/* A file we change: its value before the first boost, and what we wrote ("" = untouched). */
struct target {
    char path[640];
    char orig[64];
    char cur[64];
};
static struct target cpu_t[MAX_PATHS];
static int ncpu;
static struct target gpu_t;
static int have_gpu;
static long gpu_boost_hz;
static int applied; /* originals are saved in the state file */

struct client {
    int fd;
    int bad, len;
    int discard; /* inside an overlong line: ignore everything up to its newline */
    char buf[LINE_MAX_LEN];
    char cgroup[256]; /* where this shell runs; "" = unknown: no CPU boost for it */
    long long launch_until, touch_until; /* CLOCK_MONOTONIC ms, 0 = none */
};
static struct client clients[MAX_CLIENTS];
static volatile sig_atomic_t quit;

static void say(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
static void say(const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    fputs("tessera-boostd: ", stderr);
    vfprintf(stderr, fmt, ap);
    fputc('\n', stderr);
    va_end(ap);
}

static long long now_ms(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (long long)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

static long clampl(long v, long lo, long hi) { return v < lo ? lo : v > hi ? hi : v; }

/* Digits only, at most 9 of them, <= max. */
static int parse_long(const char *s, long max, long *out)
{
    if (!*s || strlen(s) > 9)
        return 0;
    for (const char *p = s; *p; ++p)
        if (!isdigit((unsigned char)*p))
            return 0;
    *out = atol(s);
    return *out <= max;
}

/* A uclamp value as the kernel prints it: "20.00", or "max" (= 100 %). */
static double uclamp_value(const char *s)
{
    return strcmp(s, "max") == 0 ? 100.0 : atof(s);
}

static int read_file(const char *path, char *buf, size_t n)
{
    FILE *f = fopen(path, "r");
    if (!f)
        return 0;
    size_t r = fread(buf, 1, n - 1, f);
    fclose(f);
    buf[r] = 0;
    while (r && isspace((unsigned char)buf[r - 1]))
        buf[--r] = 0;
    return 1;
}

static int write_file(const char *path, const char *val)
{
    int fd = open(path, O_WRONLY | O_TRUNC | O_CLOEXEC);
    if (fd < 0)
        return 0;
    ssize_t r = write(fd, val, strlen(val));
    close(fd);
    return r == (ssize_t)strlen(val);
}

/* ---- config ---- */

static void set_key(const char *key, const char *val)
{
    long *num = NULL;
    char *dst = NULL;
    size_t cap = 0;
#define STR(k, f) else if (!strcmp(key, k)) { dst = cfg.f; cap = sizeof cfg.f; }
    if (!strcmp(key, "CPU_LAUNCH_PCT")) num = &cfg.cpu_launch_pct;
    else if (!strcmp(key, "CPU_TOUCH_PCT")) num = &cfg.cpu_touch_pct;
    else if (!strcmp(key, "LAUNCH_MS")) num = &cfg.launch_ms;
    else if (!strcmp(key, "TOUCH_MAX_MS")) num = &cfg.touch_max_ms;
    else if (!strcmp(key, "RELEASE_TAIL_MS")) num = &cfg.release_tail_ms;
    else if (!strcmp(key, "UID")) num = &cfg.uid;
    STR("GPU_BOOST", gpu_boost)
    STR("CGROUP", cgroup)
    STR("CGROUP_FS", cgroup_fs)
    STR("DEVFREQ_DIR", devfreq_dir)
    STR("SOCKET", socket)
    STR("STATE_FILE", state_file)
    STR("SHELL_EXE", shell_exe)
    STR("PROC", proc)
    else { say("unknown config key %s", key); return; }
#undef STR
    if (num) {
        long v;
        if (parse_long(val, 100000, &v)) *num = v;
        else say("bad number for %s: %s", key, val);
    } else if (strlen(val) < cap) {
        strcpy(dst, val);
    } else {
        say("value too long for %s", key);
    }
}

static void load_config(void)
{
    char line[512];
    for (size_t i = 0; i < sizeof defaults / sizeof *defaults; ++i)
        set_key(defaults[i].key, defaults[i].def);
    const char *conf = getenv("TESSERA_BOOST_CONF");
    FILE *f = fopen(conf ? conf : "/etc/tessera/boost.conf", "r");
    while (f && fgets(line, sizeof line, f)) {
        char *s = line + strspn(line, " \t");
        char *eq = strchr(s, '=');
        if (*s == '#' || !eq)
            continue;
        *eq = 0;
        char *val = eq + 1 + strspn(eq + 1, " \t");
        val[strcspn(val, "\r\n")] = 0;
        for (char *e = s + strlen(s); e > s && isspace((unsigned char)e[-1]);)
            *--e = 0;
        set_key(s, val);
    }
    if (f)
        fclose(f);
    for (size_t i = 0; i < sizeof defaults / sizeof *defaults; ++i) {
        char name[64];
        snprintf(name, sizeof name, "TESSERA_BOOST_%s", defaults[i].key);
        if (getenv(name))
            set_key(defaults[i].key, getenv(name));
    }
    cfg.cpu_launch_pct = clampl(cfg.cpu_launch_pct, 0, 100);
    cfg.cpu_touch_pct = clampl(cfg.cpu_touch_pct, 0, 100);
    cfg.launch_ms = clampl(cfg.launch_ms, 0, HARD_MAX_MS);
    cfg.touch_max_ms = clampl(cfg.touch_max_ms, 0, HARD_MAX_MS);
    cfg.release_tail_ms = clampl(cfg.release_tail_ms, 0, HARD_MAX_MS);
}

/* ---- targets ---- */

static char cpu_cgroup[256]; /* what cpu_t is for */

/* An absolute cgroup path below the root, of the characters systemd uses in unit names. Anything
 * else ("..", spaces: " (deleted)") is refused. */
static int cgroup_ok(const char *cg)
{
    return cg[0] == '/' && cg[1] && !strstr(cg, "..")
           && cg[strspn(cg, "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789/_.:@\\-")] == 0;
}

/* The session cgroup and each ancestor below the root: <fs>/user.slice/cpu.uclamp.min, ... */
static void find_cpu_targets(const char *cgroup)
{
    ncpu = 0;
    snprintf(cpu_cgroup, sizeof cpu_cgroup, "%s", cgroup);
    if (!cgroup_ok(cgroup))
        return;
    char path[512];
    size_t used = (size_t)snprintf(path, sizeof path, "%s", cfg.cgroup_fs);
    const char *p = cgroup;
    while (*p && ncpu < MAX_PATHS) {
        const char *slash = strchr(p + 1, '/');
        size_t len = slash ? (size_t)(slash - p) : strlen(p);
        if (len < 2) { /* "//" */
            p += len;
            continue;
        }
        if (used + len + 20 >= sizeof path)
            break;
        memcpy(path + used, p, len);
        used += len;
        path[used] = 0;
        struct target *t = &cpu_t[ncpu];
        snprintf(t->path, sizeof t->path, "%s/cpu.uclamp.min", path);
        if (!read_file(t->path, t->orig, sizeof t->orig)) {
            say("no %s (uclamp or the cpu controller missing): no CPU boost", t->path);
            ncpu = 0;
            return;
        }
        ++ncpu;
        p += len;
    }
}

/* The GPU: the devfreq node named *.gpu; its boost clock is one of its own frequencies. */
static void find_gpu_target(void)
{
    have_gpu = 0;
    if (!strcmp(cfg.gpu_boost, "off"))
        return;
    DIR *d = opendir(cfg.devfreq_dir);
    struct dirent *e;
    while (d && (e = readdir(d))) {
        size_t n = strlen(e->d_name);
        if (n < 5 || strcmp(e->d_name + n - 4, ".gpu"))
            continue;
        char file[640], freqs[512], maxs[64];
        snprintf(gpu_t.path, sizeof gpu_t.path, "%s/%s/min_freq", cfg.devfreq_dir, e->d_name);
        snprintf(file, sizeof file, "%s/%s/available_frequencies", cfg.devfreq_dir, e->d_name);
        if (!read_file(gpu_t.path, gpu_t.orig, sizeof gpu_t.orig) || !read_file(file, freqs, sizeof freqs))
            continue;
        snprintf(file, sizeof file, "%s/%s/max_freq", cfg.devfreq_dir, e->d_name);
        long long maxf = read_file(file, maxs, sizeof maxs) ? atoll(maxs) : 0;
        long long list[32];
        int cnt = 0;
        for (char *tok = strtok(freqs, " \t\n"); tok && cnt < 32; tok = strtok(NULL, " \t\n"))
            if (atoll(tok) > 0 && (!maxf || atoll(tok) <= maxf))
                list[cnt++] = atoll(tok);
        for (int i = 1; i < cnt; ++i) /* ascending */
            for (int j = i; j > 0 && list[j - 1] > list[j]; --j) {
                long long t = list[j];
                list[j] = list[j - 1];
                list[j - 1] = t;
            }
        if (!cnt)
            continue;
        long long pick = list[cnt / 2];
        if (!strcmp(cfg.gpu_boost, "max")) {
            pick = list[cnt - 1];
        } else if (strcmp(cfg.gpu_boost, "mid")) { /* a number: the lowest frequency >= it */
            long v;
            if (!parse_long(cfg.gpu_boost, 999999999L, &v)) {
                say("bad GPU_BOOST %s: no GPU boost", cfg.gpu_boost);
                break;
            }
            pick = list[cnt - 1];
            for (int i = cnt - 1; i >= 0; --i)
                if (list[i] >= v)
                    pick = list[i];
        }
        gpu_boost_hz = (long)pick;
        have_gpu = 1;
        break;
    }
    if (d)
        closedir(d);
}

/* ---- applying and restoring ---- */

static void save_state(void)
{
    FILE *f = fopen(cfg.state_file, "w");
    if (!f)
        return;
    for (int i = 0; i < ncpu; ++i)
        fprintf(f, "%s\t%s\n", cpu_t[i].path, cpu_t[i].orig);
    if (have_gpu)
        fprintf(f, "%s\t%s\n", gpu_t.path, gpu_t.orig);
    fclose(f);
    chmod(cfg.state_file, 0600);
}

static int has_prefix(const char *s, const char *prefix) { return strncmp(s, prefix, strlen(prefix)) == 0; }
static int has_suffix(const char *s, const char *suffix)
{
    size_t a = strlen(s), b = strlen(suffix);
    return a >= b && !strcmp(s + a - b, suffix);
}

/* After a crash the state file still lists what to put back. Only the two kinds of file this
 * program writes, below the configured directories, are accepted from it. */
static void recover_state(void)
{
    char line[1024];
    FILE *f = fopen(cfg.state_file, "r");
    while (f && fgets(line, sizeof line, f)) {
        char *tab = strchr(line, '\t');
        if (!tab)
            continue;
        *tab = 0;
        char *val = tab + 1;
        val[strcspn(val, "\r\n")] = 0;
        int ok = !strstr(line, "..")
                 && ((has_prefix(line, cfg.cgroup_fs) && has_suffix(line, "/cpu.uclamp.min"))
                     || (has_prefix(line, cfg.devfreq_dir) && has_suffix(line, "/min_freq")));
        if (ok)
            write_file(line, val);
    }
    if (f) {
        fclose(f);
        unlink(cfg.state_file);
    }
}

static void put(struct target *t, const char *want)
{
    if (!strcmp(t->cur, want))
        return;
    if (write_file(t->path, want))
        snprintf(t->cur, sizeof t->cur, "%s", want);
    else
        say("could not write %s", t->path);
}

static void put_back(struct target *t)
{
    if (!t->cur[0])
        return;
    /* a session that ended took its cgroup with it: nothing to restore */
    if (!write_file(t->path, t->orig) && errno != ENOENT && errno != ENODEV)
        say("could not restore %s", t->path);
    t->cur[0] = 0;
}

static void restore_all(void)
{
    for (int i = 0; i < ncpu; ++i)
        put_back(&cpu_t[i]);
    if (have_gpu)
        put_back(&gpu_t);
    if (applied)
        unlink(cfg.state_file);
    applied = 0;
}

/* What the files hold now, while nothing of ours is applied: they may have changed since the
 * start (another tool, a reconfigured session). */
static void refresh_originals(void)
{
    char v[64];
    for (int i = 0; i < ncpu; ++i)
        if (!cpu_t[i].cur[0] && read_file(cpu_t[i].path, v, sizeof v))
            memcpy(cpu_t[i].orig, v, sizeof v);
    if (have_gpu && !gpu_t.cur[0] && read_file(gpu_t.path, v, sizeof v))
        memcpy(gpu_t.orig, v, sizeof v);
}

/* cpu_pct < 0: no CPU boost wanted. */
static void apply(int cpu_pct, int gpu_on)
{
    if (cpu_pct < 0 && !gpu_on) {
        restore_all();
        return;
    }
    if (!applied && (ncpu || have_gpu)) {
        refresh_originals();
        save_state();
        applied = 1;
    }
    for (int i = 0; i < ncpu; ++i) {
        if (cpu_pct >= 0 && cpu_pct > uclamp_value(cpu_t[i].orig)) {
            char v[16];
            snprintf(v, sizeof v, "%d", cpu_pct);
            put(&cpu_t[i], v);
        } else {
            put_back(&cpu_t[i]);
        }
    }
    if (have_gpu) {
        if (gpu_on && atoll(gpu_t.orig) < gpu_boost_hz) {
            char v[24];
            snprintf(v, sizeof v, "%ld", gpu_boost_hz);
            put(&gpu_t, v);
        } else {
            put_back(&gpu_t);
        }
    }
}

/* The session that speaks is the one to boost: raise its cgroup, and put back the one before. */
static void use_cgroup(const char *cgroup)
{
    if (!strcmp(cgroup, cpu_cgroup))
        return;
    restore_all();
    find_cpu_targets(cgroup);
}

/* What all clients' deadlines want right now; returns ms until the next one lapses, or -1. */
static int evaluate(void)
{
    long long now = now_ms(), next = 0;
    int pct = -1, gpu = 0;
    for (int i = 0; i < MAX_CLIENTS; ++i) {
        struct client *c = &clients[i];
        if (c->fd < 0)
            continue;
        long long *deadline[2] = {&c->launch_until, &c->touch_until};
        long level[2] = {cfg.cpu_launch_pct, cfg.cpu_touch_pct};
        for (int k = 0; k < 2; ++k) {
            if (*deadline[k] > now) {
                if (level[k] > pct)
                    pct = (int)level[k];
                gpu = 1;
                if (!next || *deadline[k] < next)
                    next = *deadline[k];
            } else {
                *deadline[k] = 0;
            }
        }
    }
    apply(pct, gpu);
    return next ? (int)(next - now) + 1 : -1;
}

/* ---- protocol ---- */

static int handle_line(struct client *c, const char *line)
{
    long long now = now_ms();
    long ms;
    if (!strcmp(line, "launch")) {
        c->launch_until = now + cfg.launch_ms;
    } else if (!strcmp(line, "idle")) {
        c->launch_until = 0;
    } else if (!strcmp(line, "touch")) {
        c->touch_until = now + cfg.touch_max_ms;
    } else if (!strcmp(line, "release")) {
        if (c->touch_until > now + cfg.release_tail_ms)
            c->touch_until = now + cfg.release_tail_ms;
    } else if (!strncmp(line, "animating ", 10) && parse_long(line + 10, 100000, &ms)) {
        ms = clampl(ms, 0, cfg.touch_max_ms);
        if (now + ms > c->touch_until)
            c->touch_until = now + ms;
    } else {
        return 0;
    }
    use_cgroup(c->cgroup);
    return 1;
}

static void drop_client(struct client *c)
{
    if (c->fd >= 0)
        close(c->fd);
    memset(c, 0, sizeof *c);
    c->fd = -1;
}

static void read_client(struct client *c)
{
    char tmp[128];
    ssize_t r = read(c->fd, tmp, sizeof tmp);
    if (r == 0 || (r < 0 && errno != EAGAIN && errno != EINTR)) {
        drop_client(c); /* its boosts end with it */
        return;
    }
    for (ssize_t i = 0; i < r; ++i) {
        if (tmp[i] == '\n') {
            c->buf[c->len] = 0;
            int skip = c->discard;
            c->len = c->discard = 0;
            if (skip)
                continue; /* the tail of an overlong line, already counted */
            if (handle_line(c, c->buf)) {
                c->bad = 0; /* a good line forgives earlier slips */
            } else if (++c->bad > MAX_BAD_LINES) {
                drop_client(c);
                return;
            }
        } else if (c->discard) {
            continue;
        } else if (c->len < LINE_MAX_LEN - 1) {
            c->buf[c->len++] = tmp[i];
        } else { /* too long to be a verb: discard it all, up to the newline */
            c->discard = 1;
            c->len = 0;
            if (++c->bad > MAX_BAD_LINES) {
                drop_client(c);
                return;
            }
        }
    }
}

/* May this connection talk to us? The session user's shell, nothing else. */
static int peer_allowed(int fd)
{
    struct ucred cred;
    socklen_t len = sizeof cred;
    if (getsockopt(fd, SOL_SOCKET, SO_PEERCRED, &cred, &len) != 0 || (long)cred.uid != cfg.uid)
        return 0;
    char link[64], exe[512];
    snprintf(link, sizeof link, "/proc/%ld/exe", (long)cred.pid);
    ssize_t n = readlink(link, exe, sizeof exe - 1);
    if (n <= 0)
        return 0;
    exe[n] = 0;
    /* an upgraded package replaces the running binary: the kernel appends " (deleted)" */
    if (has_suffix(exe, " (deleted)"))
        exe[n - 10] = 0;
    return strcmp(exe, cfg.shell_exe) == 0;
}

/* The cgroup a process runs in: the "0::<path>" line of /proc/<pid>/cgroup; "" when unknown. */
static void peer_cgroup(int fd, char *out, size_t n)
{
    out[0] = 0;
    if (cfg.cgroup[0]) {
        snprintf(out, n, "%s", cfg.cgroup);
        return;
    }
    struct ucred cred;
    socklen_t len = sizeof cred;
    if (getsockopt(fd, SOL_SOCKET, SO_PEERCRED, &cred, &len) != 0)
        return;
    char path[300], line[512];
    snprintf(path, sizeof path, "%s/%ld/cgroup", cfg.proc, (long)cred.pid);
    FILE *f = fopen(path, "r");
    while (f && fgets(line, sizeof line, f)) {
        line[strcspn(line, "\n")] = 0;
        if (!strncmp(line, "0::", 3) && strlen(line + 3) < n && cgroup_ok(line + 3))
            strcpy(out, line + 3);
    }
    if (f)
        fclose(f);
    if (!out[0])
        say("no usable cgroup in %s: no CPU boost", path);
}

static int open_socket(void)
{
    const char *fds = getenv("LISTEN_FDS"), *pid = getenv("LISTEN_PID");
    if (fds && pid && atoi(pid) == getpid() && atoi(fds) >= 1)
        return 3; /* SD_LISTEN_FDS_START */
    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    struct sockaddr_un a = {.sun_family = AF_UNIX};
    if (fd < 0 || strlen(cfg.socket) >= sizeof a.sun_path)
        return -1;
    strcpy(a.sun_path, cfg.socket);
    unlink(cfg.socket);
    mode_t old = umask(0177);
    int ok = bind(fd, (struct sockaddr *)&a, sizeof a) == 0 && listen(fd, 4) == 0;
    umask(old);
    return ok ? fd : -1;
}

static void on_signal(int sig) { (void)sig; quit = 1; }

int main(int argc, char **argv)
{
    load_config();
    recover_state(); /* before reading the "original" values: a crash left boosted ones */
    find_cpu_targets(cfg.cgroup);
    find_gpu_target();
    if (argc > 1 && !strcmp(argv[1], "--restore"))
        return 0;
    if (argc > 1) {
        fprintf(stderr, "usage: tessera-boostd [--restore]\n");
        return 2;
    }
    /* SIGTERM/SIGINT stay blocked except inside ppoll, so one that arrives between the `quit`
     * check and the wait is not lost and the daemon never sleeps through a stop. */
    struct sigaction sa = {.sa_handler = on_signal};
    sigaction(SIGTERM, &sa, NULL);
    sigaction(SIGINT, &sa, NULL);
    sigset_t blocked, waitmask;
    sigemptyset(&blocked);
    sigaddset(&blocked, SIGTERM);
    sigaddset(&blocked, SIGINT);
    sigprocmask(SIG_BLOCK, &blocked, &waitmask);
    signal(SIGPIPE, SIG_IGN);
    for (int i = 0; i < MAX_CLIENTS; ++i)
        clients[i].fd = -1;
    int lfd = open_socket();
    if (lfd < 0) {
        say("cannot listen on %s: %s", cfg.socket, strerror(errno));
        return 1;
    }
    fcntl(lfd, F_SETFL, fcntl(lfd, F_GETFL) | O_NONBLOCK);
    say("ready: cpu %ld/%ld %%, launch %ld ms, touch <= %ld ms, cgroup %s, gpu %s",
        cfg.cpu_launch_pct, cfg.cpu_touch_pct, cfg.launch_ms, cfg.touch_max_ms,
        cfg.cgroup[0] ? cfg.cgroup : "of the shell", have_gpu ? "yes" : "no");

    int timeout = -1;
    while (!quit) {
        struct pollfd p[MAX_CLIENTS + 1];
        int idx[MAX_CLIENTS + 1], n = 0;
        p[n] = (struct pollfd){.fd = lfd, .events = POLLIN};
        idx[n++] = -1;
        for (int i = 0; i < MAX_CLIENTS; ++i)
            if (clients[i].fd >= 0) {
                p[n] = (struct pollfd){.fd = clients[i].fd, .events = POLLIN};
                idx[n++] = i;
            }
        struct timespec ts = {.tv_sec = timeout / 1000, .tv_nsec = (long)(timeout % 1000) * 1000000L};
        int r = ppoll(p, (nfds_t)n, timeout < 0 ? NULL : &ts, &waitmask);
        if (r < 0 && errno != EINTR)
            break;
        for (int k = 0; r > 0 && k < n; ++k) {
            if (!(p[k].revents & (POLLIN | POLLHUP | POLLERR)))
                continue;
            if (idx[k] < 0) {
                int cfd = accept4(lfd, NULL, NULL, SOCK_NONBLOCK | SOCK_CLOEXEC);
                if (cfd < 0)
                    continue;
                int slot = -1;
                for (int i = 0; i < MAX_CLIENTS && slot < 0; ++i)
                    if (clients[i].fd < 0)
                        slot = i;
                if (slot >= 0 && peer_allowed(cfd)) {
                    clients[slot].fd = cfd;
                    peer_cgroup(cfd, clients[slot].cgroup, sizeof clients[slot].cgroup);
                } else {
                    close(cfd);
                }
            } else {
                read_client(&clients[idx[k]]);
            }
        }
        timeout = evaluate(); /* a disconnect or an expiry restores here */
    }
    restore_all();
    return 0;
}
