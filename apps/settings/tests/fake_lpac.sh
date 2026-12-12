#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# A stand-in for lpac 2.3.0: prints what it prints, keeps its profiles in files (tst_esimservice.cpp).
# $FAKE_LPAC_DIR: log (one line per call), slot (the slot the chip answers on),
# profiles/<iccid> = "state|provider|plan|class", and switches: noflag (refresh flag 1 fails),
# offline (notifications fail), silent (no output at all).
D="$FAKE_LPAC_DIR"
echo "$LPAC_APDU $LPAC_APDU_QMI_UIM_SLOT $*" >> "$D/log"
ok() { printf '{"type":"lpa","payload":{"code":0,"message":"success","data":%s}}\n' "${1:-null}"; exit 0; }
bad() { printf '{"type":"lpa","payload":{"code":-1,"message":"%s","data":"%s"}}\n' "$1" "$2"; exit 255; }
step() { printf '{"type":"progress","payload":{"code":0,"message":"%s","data":%s}}\n' "$1" "${2:-null}"; }
[ -e "$D/silent" ] && { echo "error: connect to QRTR bus failed" >&2; exit 255; }
[ "$LPAC_APDU_QMI_UIM_SLOT" = "$(cat "$D/slot")" ] || bad euicc_init ""
state() { IFS='|' read -r st prov plan class < "$D/profiles/$1"; }
put() { printf '%s|%s|%s|%s\n' "$2" "$prov" "$plan" "$class" > "$D/profiles/$1"; }
case "$1 $2" in
"chip info") ok '{"eidValue":"89049032000000000000000000012345","EUICCInfo2":null}' ;;
"profile list")
    out=""
    for f in "$D"/profiles/*; do
        [ -e "$f" ] || continue
        i="$(basename "$f")"; state "$i"
        out="$out${out:+,}{\"iccid\":\"$i\",\"isdpAid\":\"A0\",\"profileState\":\"$st\",\"profileNickname\":null,\"serviceProviderName\":\"$prov\",\"profileName\":\"$plan\",\"iconType\":\"none\",\"icon\":null,\"profileClass\":\"$class\"}"
    done
    ok "[$out]" ;;
"profile enable")
    [ -e "$D/profiles/$3" ] || bad es10c_enable_profile "iccid or aid not found"
    [ -e "$D/noflag" ] && [ "$4" = 1 ] && bad es10c_enable_profile unknown
    for f in "$D"/profiles/*; do i="$(basename "$f")"; state "$i"; put "$i" disabled; done
    state "$3"; put "$3" enabled; ok ;;
"profile disable") state "$3"; put "$3" disabled; ok ;;
"profile delete")
    state "$3"
    [ "$st" = enabled ] && bad es10c_delete_profile "profile not in disabled state"
    rm "$D/profiles/$3"; ok ;;
"notification process") [ -e "$D/offline" ] && bad es9p_handle_notification ""; ok ;;
"profile download")
    shift 2
    while getopts "s:m:i:c:a:p" o; do case "$o" in m) id="$OPTARG" ;; c) cc="$OPTARG" ;; esac; done
    step es10b_get_euicc_challenge_and_info '"smdp.example.com"'
    step es9p_initiate_authentication '"smdp.example.com"'
    step es10b_authenticate_server '"smdp.example.com"'
    step es9p_authenticate_client '"smdp.example.com"'
    [ "$id" = USED ] && bad es9p_authenticate_client "The Profile has already been downloaded"
    step es8p_meatadata_parse '{"iccid":"8931000000000000029","serviceProviderName":"Harbor Mobile","profileName":"Unlimited","iconType":"none","icon":null,"profileClass":"operational"}'
    step preview '"y/n"'
    read -r a
    [ "$a" = y ] || { step es10b_cancel_session; bad cancelled ""; }
    step es10b_prepare_download '"smdp.example.com"'
    [ "$id" = CONFIRM ] && [ -z "$cc" ] && bad es10b_prepare_download ""
    step es9p_get_bound_profile_package '"smdp.example.com"'
    step es10b_load_bound_profile_package '"smdp.example.com"'
    echo "disabled|Harbor Mobile|Unlimited|operational" > "$D/profiles/8931000000000000029"
    ok '{"seqNumber":4,"bppCommandId":"unknown","errorReason":"unknown"}' ;;
esac
bad usage ""
