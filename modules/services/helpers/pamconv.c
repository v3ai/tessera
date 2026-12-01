/* SPDX-License-Identifier: GPL-3.0-or-later */
#include "pamconv.h"

#include <security/pam_appl.h>
#include <stdlib.h>
#include <string.h>

static void free_replies(struct pam_response *reply, int n)
{
    for (int k = 0; k < n; ++k) {
        if (reply[k].resp) {
            volatile char *p = reply[k].resp;
            while (*p)
                *p++ = 0;
            free(reply[k].resp);
        }
    }
    free(reply);
}

int tessera_pam_converse(int n, const struct pam_message **msg, struct pam_response **resp, void *data)
{
    struct tessera_pam_secrets *s = (struct tessera_pam_secrets *)data;
    if (n <= 0 || n > PAM_MAX_NUM_MSG || !msg || !resp || !s || !s->old)
        return PAM_CONV_ERR;
    struct pam_response *reply = (struct pam_response *)calloc((size_t)n, sizeof(struct pam_response));
    if (!reply)
        return PAM_BUF_ERR;
    for (int i = 0; i < n; ++i) {
        const char *answer = NULL;
        switch (msg[i]->msg_style) {
        case PAM_PROMPT_ECHO_OFF:
            if (s->chauthtok) {
                answer = s->echo_off_seen == 0 ? s->old : s->neu;
                s->echo_off_seen++;
            } else {
                answer = s->old;
            }
            break;
        case PAM_PROMPT_ECHO_ON:
            answer = s->old;
            break;
        case PAM_TEXT_INFO:
        case PAM_ERROR_MSG:
            if (s->messages && msg[i]->msg)
                fprintf(s->messages, "pam: %s\n", msg[i]->msg);
            continue;
        default:
            free_replies(reply, n);
            return PAM_CONV_ERR;
        }
        if (!answer) {
            free_replies(reply, n);
            return PAM_CONV_ERR;
        }
        reply[i].resp = strdup(answer);
        if (!reply[i].resp) {
            free_replies(reply, n);
            return PAM_BUF_ERR;
        }
    }
    *resp = reply;
    return PAM_SUCCESS;
}

void tessera_pam_no_delay(int retval, unsigned usec_delay, void *appdata)
{
    (void)retval;
    (void)usec_delay;
    (void)appdata;
}
