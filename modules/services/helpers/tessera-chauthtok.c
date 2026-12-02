/* SPDX-License-Identifier: GPL-3.0-or-later */
/* tessera-chauthtok: change the calling user's account password (the Tessera passcode).
 *
 * Installed setuid root as <libexecdir>/tessera/tessera-chauthtok (packaging sets the mode; see
 * modules/services/README.md and docs/specs/biometrics.md 4.5). Only the shell runs it, from
 * Settings' "Change Passcode" through org.tessera.Auth1.
 *
 *   stdin : "<old>\0<new>\0"   (each at most 64 bytes, nothing else)
 *   argv  : nothing beyond argv[0]
 *   exit  : 0 changed, 2 old password wrong, 3 new password refused (format or PAM policy),
 *           4 other PAM / system failure, 5 refused to run (argv, tty stdin, root caller, bad input)
 *
 * Security notes:
 *  - the user is always getpwuid(getuid()): a caller can only change its own password, and must
 *    prove it with the old one through PAM service "tessera-passwd" (pam_unix);
 *  - the new code must be 4..32 ASCII digits;
 *  - environment cleared, umask 077, fds above 2 closed, secrets mlock()ed and wiped;
 *  - a failed authentication sleeps 2 s, so this is no better an oracle than unix_chkpwd or su.
 *
 * Test builds (never installed) define TESSERA_CHAUTHTOK_TEST_CONFDIR: the PAM services are read
 * from that directory (pam_start_confdir) instead of /etc/pam.d. */
#define _GNU_SOURCE
#include <errno.h>
#include <pwd.h>
#include <security/pam_appl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <unistd.h>

#include "pamconv.h"

enum {
    EXIT_CHANGED = 0,
    EXIT_WRONG_OLD = 2,
    EXIT_REJECTED = 3,
    EXIT_SYSTEM = 4,
    EXIT_REFUSED = 5,
};

#define FIELD_MAX 64
#define INPUT_MAX (2 * (FIELD_MAX + 1))

static const char kService[] = "tessera-passwd";

/* One extra byte so oversize input is detected. */
static char g_buf[INPUT_MAX + 1];

static void wipe(void *p, size_t n)
{
#if defined(__GLIBC__) || defined(__linux__)
    explicit_bzero(p, n);
#else
    volatile unsigned char *v = p;
    while (n--)
        *v++ = 0;
#endif
}

static void close_fds(void)
{
    struct rlimit rl;
    long max = 1024;
    if (getrlimit(RLIMIT_NOFILE, &rl) == 0 && rl.rlim_cur != RLIM_INFINITY)
        max = (long)rl.rlim_cur;
    if (max > 65536)
        max = 65536;
    for (long fd = 3; fd < max; ++fd)
        close((int)fd);
}

static int valid_new(const char *s, size_t len)
{
    if (len < 4 || len > 32)
        return 0;
    for (size_t i = 0; i < len; ++i)
        if (s[i] < '0' || s[i] > '9')
            return 0;
    return 1;
}

static int finish(int code)
{
    wipe(g_buf, sizeof g_buf);
    return code;
}

static int start(const char *user, const struct pam_conv *conv, pam_handle_t **h)
{
#ifdef TESSERA_CHAUTHTOK_TEST_CONFDIR
    return pam_start_confdir(kService, user, conv, TESSERA_CHAUTHTOK_TEST_CONFDIR, h);
#else
    return pam_start(kService, user, conv, h);
#endif
}

int main(int argc, char **argv)
{
    (void)argv;
    if (argc != 1)
        return EXIT_REFUSED;
    if (getuid() == 0)
        return EXIT_REFUSED;
    if (isatty(STDIN_FILENO))
        return EXIT_REFUSED;

    if (clearenv() != 0)
        return EXIT_REFUSED;
    signal(SIGINT, SIG_IGN);
    signal(SIGQUIT, SIG_IGN);
    signal(SIGTSTP, SIG_IGN);
    umask(077);
    close_fds();
    (void)mlock(g_buf, sizeof g_buf);

    size_t got = 0;
    for (;;) {
        ssize_t n = read(STDIN_FILENO, g_buf + got, sizeof g_buf - got);
        if (n < 0 && errno == EINTR)
            continue;
        if (n < 0)
            return finish(EXIT_REFUSED);
        if (n == 0)
            break;
        got += (size_t)n;
        if (got >= sizeof g_buf) /* more than INPUT_MAX bytes */
            return finish(EXIT_REFUSED);
    }

    /* Exactly two NUL-terminated fields, nothing after them. */
    const char *old = g_buf;
    const char *end1 = memchr(g_buf, '\0', got);
    if (!end1)
        return finish(EXIT_REFUSED);
    const size_t oldLen = (size_t)(end1 - g_buf);
    const char *neu = end1 + 1;
    const size_t rest = got - oldLen - 1;
    const char *end2 = rest ? memchr(neu, '\0', rest) : NULL;
    if (!end2 || (size_t)(end2 - g_buf) + 1 != got)
        return finish(EXIT_REFUSED);
    const size_t newLen = (size_t)(end2 - neu);
    if (oldLen == 0 || oldLen > FIELD_MAX || newLen > FIELD_MAX)
        return finish(EXIT_REFUSED);
    if (!valid_new(neu, newLen))
        return finish(EXIT_REJECTED);

    const struct passwd *pw = getpwuid(getuid());
    if (!pw || !pw->pw_name || !pw->pw_name[0])
        return finish(EXIT_SYSTEM);
    char user[256];
    if (strlen(pw->pw_name) >= sizeof user)
        return finish(EXIT_SYSTEM);
    strcpy(user, pw->pw_name);

    struct tessera_pam_secrets secrets = { old, neu, 0, 0, stderr };
    struct pam_conv conv = { tessera_pam_converse, &secrets };
    pam_handle_t *h = NULL;
    int rc = start(user, &conv, &h);
    if (rc != PAM_SUCCESS)
        return finish(EXIT_SYSTEM);

    rc = pam_authenticate(h, PAM_DISALLOW_NULL_AUTHTOK);
    if (rc == PAM_SUCCESS) {
        rc = pam_acct_mgmt(h, 0);
        if (rc == PAM_NEW_AUTHTOK_REQD) /* an expired password may still be changed */
            rc = PAM_SUCCESS;
    }
    if (rc != PAM_SUCCESS) {
        fprintf(stderr, "tessera-chauthtok: authentication failed: %s\n", pam_strerror(h, rc));
        pam_end(h, rc);
        sleep(2);
        return finish(EXIT_WRONG_OLD);
    }

    secrets.chauthtok = 1;
    secrets.echo_off_seen = 0;
    rc = pam_chauthtok(h, 0);
    int code = EXIT_CHANGED;
    if (rc != PAM_SUCCESS) {
        fprintf(stderr, "tessera-chauthtok: password not changed: %s\n", pam_strerror(h, rc));
        code = (rc == PAM_AUTHTOK_ERR || rc == PAM_AUTHTOK_RECOVERY_ERR) ? EXIT_REJECTED : EXIT_SYSTEM;
    }
    pam_end(h, rc);
    return finish(code);
}
