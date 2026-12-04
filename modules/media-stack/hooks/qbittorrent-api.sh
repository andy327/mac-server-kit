# shellcheck shell=bash
# qBittorrent's API on this Mac, for the wire hooks (media-stack's, vuetorrent's). Sourced. This
# Mac needs no sign-in (the seeded AuthSubnetWhitelist); if that doesn't hold (a qBittorrent.conf
# from before), qb_open signs in as admin.

QBURL=http://127.0.0.1:8080
QBJAR=''

qb_call() {         # path [curl data args...] -> 0 on a 2xx answer; API_BODY
    local out
    # A plan reads only: a sign-in isn't tried, and a change answers as if it worked
    if in_plan && [ $# -gt 1 ]; then
        case "$1" in auth/login) API_STATUS='not tried in a plan'; return 1 ;; esac
        API_STATUS=200 API_BODY=''
        return 0
    fi
    local rc=0
    out=$(kcurl -sS --max-time 30 -b "$QBJAR" -c "$QBJAR" -w '\n%{http_code}' "${@:2}" "$QBURL/api/v2/$1" 2>/dev/null) || rc=$?
    # A failed connection says so (curl's exit code), not the status an earlier call left
    if [ "$rc" -ne 0 ]; then API_STATUS="no answer, curl $rc" API_BODY=''; return 1; fi
    API_STATUS=${out##*$'\n'}
    API_BODY=${out%$'\n'*}
    case "$API_STATUS" in 2??) return 0 ;; esac
    return 1
}

# Reach qBittorrent's settings: 0 with its preferences in API_BODY, else 1 with why in QB_WHY.
# qb_close afterwards.
qb_open() {
    QB_WHY=''
    QBJAR=$(mktemp "${TMPDIR:-/tmp}/kit-qb.XXXXXX")
    qb_call app/preferences && return 0
    QB_WHY="settings: ${API_STATUS:-no answer}"
    if ! qb_call auth/login --data-urlencode username=admin --data-urlencode "password=$(secret QBITTORRENT_PASSWORD)"; then
        QB_WHY="$QB_WHY; sign-in: ${API_STATUS:-no answer}"
    elif [ "$API_BODY" != Ok. ]; then
        QB_WHY="$QB_WHY; sign-in refused, so QBITTORRENT_PASSWORD isn't its password"
    elif qb_call app/preferences; then
        return 0
    else
        QB_WHY="settings after signing in: ${API_STATUS:-no answer}"
    fi
    return 1
}

qb_close() { [ -z "$QBJAR" ] || rm -f "$QBJAR"; QBJAR=''; }

# Start or stop torrents (hashes separated by |): qBittorrent 5's start/stop, else 4's resume/pause
qb_start() {        # hashes
    qb_call torrents/start --data-urlencode "hashes=$1" || { [ "$API_STATUS" = 404 ] && qb_call torrents/resume --data-urlencode "hashes=$1"; }
}

# The download guard's tag (guard-download-space): torrents it stopped for want of space
# shellcheck disable=SC2034  # for the hooks that source this file
QB_SPACE_TAG=waiting-for-space
