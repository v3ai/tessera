/* SPDX-License-Identifier: GPL-3.0-or-later */
/* pam_tessera_test: a stand-in for pam_unix in the tests (never installed).
 *
 * The tests cannot use pam_unix itself: changing a password needs root and /etc/shadow. This
 * module keeps "user:password" lines in a plain file (module argument db=<path>) and otherwise
 * behaves like pam_unix 1.7 where Tessera depends on it:
 *  - auth: reads the password with pam_get_authtok(PAM_AUTHTOK);
 *  - account: success for a known user;
 *  - password, PAM_PRELIM_CHECK: "Changing password for <user>." (info), then the current password
 *    (pam_get_authtok(PAM_OLDAUTHTOK), verified);
 *  - password, PAM_UPDATE_AUTHTOK: up to 3 tries of pam_get_authtok(PAM_AUTHTOK) (new + retype). A
 *    new password equal to the old one ("The password has not been changed.") or shorter than
 *    minlen= ("You must choose a longer password.") is refused and PAM_AUTHTOK cleared before the
 *    next try, exactly like pam_unix's _pam_unix_approve_pass loop. Without minlen= the minimum is 0,
 *    pam_unix 1.7's default.
 * Other arguments (nodelay, sha512, shadow, ...) are accepted and ignored. */
#define PAM_SM_AUTH
#define PAM_SM_ACCOUNT
#define PAM_SM_PASSWORD
#include <security/pam_ext.h>
#include <security/pam_modules.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define LINE_MAX_LEN 256
#define TRIES 3

struct options {
    const char *db;
    int minlen;
};

static void parse(int argc, const char **argv, struct options *o)
{
    o->db = NULL;
    o->minlen = 0;
    for (int i = 0; i < argc; ++i) {
        if (strncmp(argv[i], "db=", 3) == 0)
            o->db = argv[i] + 3;
        else if (strncmp(argv[i], "minlen=", 7) == 0)
            o->minlen = atoi(argv[i] + 7);
    }
}

/* The stored password of `user` into out (size LINE_MAX_LEN); 0 when found. */
static int lookup(const char *db, const char *user, char *out)
{
    FILE *f = db ? fopen(db, "r") : NULL;
    if (!f)
        return -1;
    char line[LINE_MAX_LEN];
    const size_t ulen = strlen(user);
    int rc = -1;
    while (fgets(line, sizeof line, f)) {
        line[strcspn(line, "\n")] = '\0';
        if (strncmp(line, user, ulen) == 0 && line[ulen] == ':') {
            snprintf(out, LINE_MAX_LEN, "%s", line + ulen + 1);
            rc = 0;
            break;
        }
    }
    fclose(f);
    return rc;
}

/* Rewrites the db with `user`'s password set to `password` (other users kept). */
static int store(const char *db, const char *user, const char *password)
{
    char tmp[1024];
    snprintf(tmp, sizeof tmp, "%s.new", db);
    FILE *in = fopen(db, "r");
    FILE *out = fopen(tmp, "w");
    if (!out) {
        if (in)
            fclose(in);
        return -1;
    }
    char line[LINE_MAX_LEN];
    const size_t ulen = strlen(user);
    while (in && fgets(line, sizeof line, in)) {
        if (strncmp(line, user, ulen) == 0 && line[ulen] == ':')
            continue;
        fputs(line, out);
    }
    fprintf(out, "%s:%s\n", user, password);
    if (in)
        fclose(in);
    if (fclose(out) != 0)
        return -1;
    return rename(tmp, db);
}

static int check(pam_handle_t *pamh, const struct options *o, const char *password)
{
    const char *user = NULL;
    if (pam_get_user(pamh, &user, NULL) != PAM_SUCCESS || !user)
        return PAM_USER_UNKNOWN;
    char stored[LINE_MAX_LEN];
    if (lookup(o->db, user, stored) != 0)
        return PAM_USER_UNKNOWN;
    return password && strcmp(stored, password) == 0 ? PAM_SUCCESS : PAM_AUTH_ERR;
}

PAM_EXTERN int pam_sm_authenticate(pam_handle_t *pamh, int flags, int argc, const char **argv)
{
    (void)flags;
    struct options o;
    parse(argc, argv, &o);
    const char *password = NULL;
    const int rc = pam_get_authtok(pamh, PAM_AUTHTOK, &password, NULL);
    if (rc != PAM_SUCCESS)
        return rc;
    return check(pamh, &o, password);
}

PAM_EXTERN int pam_sm_setcred(pam_handle_t *pamh, int flags, int argc, const char **argv)
{
    (void)pamh;
    (void)flags;
    (void)argc;
    (void)argv;
    return PAM_SUCCESS;
}

PAM_EXTERN int pam_sm_acct_mgmt(pam_handle_t *pamh, int flags, int argc, const char **argv)
{
    (void)flags;
    struct options o;
    parse(argc, argv, &o);
    const char *user = NULL;
    char stored[LINE_MAX_LEN];
    if (pam_get_user(pamh, &user, NULL) != PAM_SUCCESS || !user || lookup(o.db, user, stored) != 0)
        return PAM_USER_UNKNOWN;
    return PAM_SUCCESS;
}

PAM_EXTERN int pam_sm_chauthtok(pam_handle_t *pamh, int flags, int argc, const char **argv)
{
    struct options o;
    parse(argc, argv, &o);
    const char *user = NULL;
    if (pam_get_user(pamh, &user, NULL) != PAM_SUCCESS || !user)
        return PAM_USER_UNKNOWN;

    if (flags & PAM_PRELIM_CHECK) {
        pam_info(pamh, "Changing password for %s.", user);
        const char *old = NULL;
        int rc = pam_get_authtok(pamh, PAM_OLDAUTHTOK, &old, NULL);
        if (rc != PAM_SUCCESS)
            return rc;
        return check(pamh, &o, old);
    }
    if (!(flags & PAM_UPDATE_AUTHTOK))
        return PAM_SERVICE_ERR;

    const void *item = NULL;
    if (pam_get_item(pamh, PAM_OLDAUTHTOK, &item) != PAM_SUCCESS || !item)
        return PAM_AUTH_ERR;
    const char *old = item;
    const char *neu = NULL;
    int rc = PAM_AUTHTOK_ERR;
    for (int attempt = 0; attempt < TRIES && rc != PAM_SUCCESS; ++attempt) {
        rc = pam_get_authtok(pamh, PAM_AUTHTOK, &neu, NULL);
        if (rc != PAM_SUCCESS)
            return rc;
        const char *remark = NULL;
        if (!neu || !*neu)
            remark = "No password has been supplied.";
        else if (strcmp(neu, old) == 0)
            remark = "The password has not been changed.";
        else if ((int)strlen(neu) < o.minlen)
            remark = "You must choose a longer password.";
        if (remark) {
            pam_error(pamh, "%s", remark);
            pam_set_item(pamh, PAM_AUTHTOK, NULL);
            rc = PAM_AUTHTOK_ERR;
        }
    }
    if (rc != PAM_SUCCESS)
        return rc;
    return store(o.db, user, neu) == 0 ? PAM_SUCCESS : PAM_AUTHTOK_ERR;
}
