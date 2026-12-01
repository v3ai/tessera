/* SPDX-License-Identifier: GPL-3.0-or-later */
/* PAM conversation shared by the shell (PasscodeAuth) and tessera-chauthtok.
 *
 * Prompts are answered by order and style, never by prompt text, so it works in any locale:
 *  - authentication (chauthtok == 0): every echo-off / echo-on prompt gets `old`;
 *  - password change (chauthtok != 0): the first echo-off prompt gets `old` (pam_unix asks for the
 *    current password again), every later echo-off prompt gets `neu` (new + retype); an echo-on
 *    prompt gets `old`.
 * PAM_TEXT_INFO / PAM_ERROR_MSG are written to `messages` (when set, e.g. stderr) and not answered.
 * Any other style fails the conversation. */
#ifndef TESSERA_PAMCONV_H
#define TESSERA_PAMCONV_H

#include <stdio.h>

#ifdef __cplusplus
extern "C" {
#endif

struct pam_message;
struct pam_response;

struct tessera_pam_secrets {
    const char *old;
    const char *neu;
    int chauthtok;
    int echo_off_seen; /* echo-off prompts answered in chauthtok mode */
    FILE *messages;
};

int tessera_pam_converse(int n, const struct pam_message **msg, struct pam_response **resp, void *data);

/* No-op PAM_FAIL_DELAY callback: Tessera applies its own escalating delays. */
void tessera_pam_no_delay(int retval, unsigned usec_delay, void *appdata);

#ifdef __cplusplus
}
#endif

#endif
