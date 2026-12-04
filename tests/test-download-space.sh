# shellcheck shell=bash
# The download guard (guard-download-space: which downloads fit on their disks, stopped and
# started again with the waiting-for-space tag) and DOWNLOAD_STAGING (STAGING_ROOT mounted at
# /incomplete, qBittorrent's incomplete folder switched once, switched back with it off). qBittorrent is fake-curl's; free space comes from a fake df.

GB=1000000000

# ---------------------------------------------------------------- the guard on its own

# The guard and kit-runtime.sh in a bin folder of their own, a runtime.conf with the media folder
# (and STAGING, when given), and a df that answers from files: df-media, df-staging ("total
# avail" in KB)
guard_setup() {     # [staging]
    B=$TEST_TMP/bin
    mkdir -p "$B" "$KIT_SERVER_DIR/kit" "$TEST_TMP/media" "$FAKE_CURL_DIR"
    cp "$TEST_ROOT/modules/media-stack/bin/guard-download-space" "$TEST_ROOT"/modules/core/bin/kit-*.sh "$B/"
    {
        printf "DOWNLOAD_MEDIA_DIR='%s'\nDOWNLOAD_MEDIA_KEEP='50G'\n" "$TEST_TMP/media"
        if [ -n "${1:-}" ]; then
            mkdir -p "$TEST_TMP/staging"
            printf "DOWNLOAD_STAGING_DIR='%s'\nDOWNLOAD_STAGING_KEEP='10%%'\n" "$TEST_TMP/staging"
        fi
    } >"$KIT_SERVER_DIR/kit/runtime.conf"
    cat >"$TEST_TMP/df" <<EOF
#!/bin/bash
case "\${*: -1}" in *staging*) f=$TEST_TMP/df-staging ;; *) f=$TEST_TMP/df-media ;; esac
echo 'Filesystem 1024-blocks Used Available Capacity Mounted on'
read -r t a <"\$f"; echo "/dev/disk9 \$t 0 \$a 0% /x"
EOF
    chmod +x "$TEST_TMP/df"
    export KIT_DF=$TEST_TMP/df
    free_gb media 1000 100
    free_gb staging 500 100
    echo '{"max_active_downloads":20,"queueing_enabled":true}' >"$FAKE_CURL_DIR/qb-prefs"
    echo '{}' >"$FAKE_CURL_DIR/qb-cats"
}
free_gb() {         # media|staging total avail (GB)
    echo "$(($2 * GB / 1024)) $(($3 * GB / 1024))" >"$TEST_TMP/df-$1"
}
# One torrent's JSON: hash state priority size-GB left-GB [download_path] [tags] [force]
tor() {
    printf '{"hash":"%s","name":"Torrent %s","state":"%s","priority":%s,"size":%s,"amount_left":%s,"progress":%s,"download_path":"%s","tags":"%s","force_start":%s,"added_on":1}' \
        "$1" "$1" "$2" "$3" $(($4 * GB)) $(($5 * GB)) "$( [ "$5" = 0 ] && echo 1 || echo 0.5)" "${6:-}" "${7:-}" "${8:-false}"
}
torrents() { local IFS=,; printf '[%s]' "$*" >"$FAKE_CURL_DIR/qb-torrents"; }
guard() { OUT=$("$B/guard-download-space" "$@" 2>&1) || fail "guard-download-space failed: $OUT"; }
calls() { cat "$FAKE_CURL_DIR/qb-calls" 2>/dev/null; }
status_line() { cut -f2- "$KIT_SERVER_DIR/logs/download-space.status"; }

test_a_download_that_wont_fit_waits_and_smaller_ones_go_ahead() {
    guard_setup
    # 100 GB free, 50 GB kept: room for 50. a (30) fits, b (30 more) doesn't, c (10) does
    torrents "$(tor a downloading 1 40 30)" "$(tor b queuedDL 2 30 30)" "$(tor c queuedDL 3 10 10)"
    guard
    assert_contains "$OUT" 'Stopped Torrent b: needs 30.0 GB on this Mac'"'"'s disk, which has 20.0 GB to spare beyond the 50 GB kept free'
    assert_eq "stop b
addTags b waiting-for-space" "$(calls)"
    assert_eq "1	1 waiting for space (the first needs 30.0 GB on this Mac's disk, which has 20.0 GB to spare beyond the 50 GB kept free)" "$(status_line)"
}

test_a_waiting_download_starts_once_it_fits() {
    guard_setup
    torrents "$(tor a downloading 1 40 30)" "$(tor b stoppedDL 2 30 30 '' waiting-for-space)"
    guard
    assert_eq '' "$(calls)"
    free_gb media 1000 200
    guard
    assert_contains "$OUT" 'Started Torrent b again: it fits now'
    assert_eq "removeTags b waiting-for-space
start b" "$(calls)"
    assert_eq "0	ok" "$(status_line)"
}

test_a_tagged_download_qbittorrent_still_shows_as_queued_is_untagged_once_it_fits() {
    guard_setup
    # qBittorrent shows a stop a moment late; a download started by hand keeps the tag too
    torrents "$(tor a queuedDL 1 10 10 '' waiting-for-space)"
    guard
    assert_eq "removeTags a waiting-for-space
start a" "$(calls)"
}

test_downloads_in_progress_on_this_mac_need_their_whole_size_on_the_drive() {
    guard_setup staging
    # 100 GB free on each; the Mac keeps 10% of 500 (50), the drive 50: room for 50 on each.
    # a has 20 left on the Mac, but all 40 go to the drive; b (20 left of 20) then needs 20 more
    # on the drive, which has 10: stopped
    torrents "$(tor a downloading 1 40 20 /incomplete)" "$(tor b queuedDL 2 20 20 /incomplete)"
    guard
    assert_contains "$OUT" 'Stopped Torrent b: needs 20.0 GB on this Mac'"'"'s disk, which has 10.0 GB to spare beyond the 50 GB kept free'
    # The Mac's disk running short says so too
    free_gb staging 500 75
    torrents "$(tor a downloading 1 40 20 /incomplete)" "$(tor b queuedDL 2 6 6 /incomplete)"
    rm -f "$FAKE_CURL_DIR/qb-calls"
    guard
    assert_contains "$OUT" "needs 6.0 GB on this Mac's disk, which has 5.0 GB to spare beyond the 10% kept free"
    assert_eq "stop b
addTags b waiting-for-space" "$(calls)"
}

test_forced_checking_moving_and_stopped_by_hand_are_left_alone_but_count() {
    guard_setup staging
    # Forced (45 left on the drive's own incomplete folder) and moving (a finished 4 GB on its way
    # to the drive): 49 of the 50, so the queued one waits; the one stopped by hand isn't touched
    torrents "$(tor f downloading 1 50 45 /data/Downloads/incomplete '' true)" "$(tor m moving 0 4 0 /incomplete)" \
        "$(tor q queuedDL 2 5 5 /incomplete)" "$(tor h stoppedDL 3 1 1 /incomplete)" "$(tor k checkingDL 4 1 1)"
    guard
    assert_eq "stop q
addTags q waiting-for-space" "$(calls)"
}

test_only_as_many_as_qbittorrent_runs_are_counted() {
    guard_setup
    echo '{"max_active_downloads":1,"queueing_enabled":true}' >"$FAKE_CURL_DIR/qb-prefs"
    # b would fit, but qBittorrent runs only one: it stays as it is
    torrents "$(tor a downloading 1 10 10)" "$(tor b stoppedDL 2 10 10 '' 'other, waiting-for-space')"
    guard
    assert_eq '' "$(calls)"
    assert_contains "$(status_line)" '1	1 waiting'
}

test_qbittorrent_4_is_paused_and_resumed() {
    guard_setup
    torrents "$(tor a downloading 1 60 60)"
    FAKE_QB_V4=1 guard
    assert_eq "pause a
addTags a waiting-for-space" "$(calls)"
}

test_a_dry_run_changes_nothing_and_a_stopped_qbittorrent_is_no_error() {
    guard_setup
    torrents "$(tor a downloading 1 60 60)"
    guard -n
    assert_contains "$OUT" 'Stopped Torrent a'
    assert_eq '' "$(calls)"
    KIT_CURL=/usr/bin/false guard
    assert_eq '' "$OUT"
    assert_eq "-	qBittorrent didn't answer" "$(status_line)"
}

test_a_qbittorrent_that_wants_a_sign_in_gets_one() {
    guard_setup
    printf 'QBITTORRENT_PASSWORD="pw123"\n' >"$KIT_SERVER_DIR/kit/generated-secrets.conf"
    torrents "$(tor a downloading 1 60 60)"
    FAKE_QB_NO_BYPASS=1 FAKE_QB_PASSWORD=pw123 guard
    assert_contains "$(calls)" 'stop a'
}

test_check_health_says_how_many_wait() {
    guard_setup
    torrents "$(tor a downloading 1 60 60)"
    guard
    assert_contains "$(grep -A8 '^check_download_space()' "$TEST_ROOT/modules/health/bin/check-health")" 'download-space.status'
}

test_keep_free_values() {
    load_libs
    validate space 50G || fail "50G refused"
    validate space 15% || fail "15% refused"
    validate space 95% && fail "95% passed"
    validate space 50 && fail "50 with no unit passed"
    validate space 0G && fail "0G passed"
    assert_eq 50G "$(normalize_value space '50 g')"
}

# ---------------------------------------------------------------- DOWNLOAD_STAGING

secrets_src() {
    S=$TEST_TMP/secrets-src.conf
    printf '%s\n' "WIREGUARD_PRIVATE_KEY=\"$FAKE_WG\"" "TS_AUTHKEY=\"$FAKE_TSKEY\"" >"$S"
}
install_with() {    # modules [answer lines...]: a first install
    secrets_src
    printf 'MODULES=%s\n' "$1" >"$TEST_TMP/answers-src.conf"
    shift
    [ $# -eq 0 ] || printf '%s\n' "$@" >>"$TEST_TMP/answers-src.conf"
    OUT=$("$TEST_ROOT/kit" install --secrets "$S" --answers "$TEST_TMP/answers-src.conf" 2>&1) || fail "install failed: $OUT"
    QB=$KIT_SERVER_DIR/appdata/media-stack/qbittorrent
}
prefs() { cat "$FAKE_CURL_DIR/qb-prefs"; }
plist() { printf '%s/Library/LaunchAgents/io.github.andy327.mac-server-kit.%s.plist' "$HOME" "$1"; }

test_download_staging_mounts_the_folder_and_switches_qbittorrent_once() {
    install_with '' DOWNLOAD_STAGING=on
    local rt=$KIT_SERVER_DIR/kit/runtime.conf real
    real=$(cd "$HOME" && pwd -P)/server/incomplete
    [ -d "$real" ] || fail "no staging folder"
    # A test's folders are all on one disk, which the seed hook points out
    assert_contains "$OUT" 'is on the same disk as MEDIA_ROOT'
    grep -qxF "STAGING_REAL='$real'" "$KIT_SERVER_DIR/media-stack/.env" || fail "no STAGING_REAL in .env"
    grep -q 'target: /incomplete' "$KIT_SERVER_DIR"/media-stack/compose.d/*-media-stack.yml || fail "no mount in compose.d"
    assert_contains "$(cat "$rt")" "DOWNLOAD_STAGING_DIR='$real'"
    assert_contains "$(cat "$rt")" "DOWNLOAD_STAGING_KEEP='15%'"
    assert_contains "$(cat "$rt")" "DOWNLOAD_MEDIA_KEEP='50G'"
    assert_contains "$OUT" 'qBittorrent: downloads in progress now in ~/server/incomplete'
    assert_contains "$(prefs)" '"temp_path":"/incomplete"'
    [ -f "$QB/kit-staging" ] || fail "no kit-staging mark"
    [ -f "$(plist download-space)" ] || fail "no download-space job"
    [ -x "$KIT_SERVER_DIR/bin/guard-download-space" ] || fail "no guard-download-space"
    # Changed by hand afterwards: left alone
    sed -i '' 's|"temp_path":"/incomplete"|"temp_path":"/mine"|' "$FAKE_CURL_DIR/qb-prefs"
    local out
    out=$(kit install 2>&1) || fail "second install failed: $out"
    assert_contains "$out" 'qBittorrent: downloads in progress in ~/server/incomplete (set up before, left as it is)'
    assert_contains "$(prefs)" '"temp_path":"/mine"'
}

test_an_incomplete_folder_of_ones_own_is_left_alone() {
    mkdir -p "$FAKE_CURL_DIR"
    echo '{"save_path":"/data/Downloads/complete","temp_path":"/data/elsewhere","temp_path_enabled":true}' >"$FAKE_CURL_DIR/qb-prefs"
    echo '{}' >"$FAKE_CURL_DIR/qb-cats"; echo '[]' >"$FAKE_CURL_DIR/qb-torrents"
    install_with '' DOWNLOAD_STAGING=on
    assert_contains "$OUT" 'qBittorrent: keeps downloads in progress in /data/elsewhere (its own setting), left as it is'
    [ ! -f "$QB/kit-staging" ] || fail "marked though the folder is someone's own"
}

test_turned_off_it_points_downloads_left_at_the_media_folder() {
    install_with '' DOWNLOAD_STAGING=on
    echo '[{"hash":"aa","name":"Half","state":"downloading","progress":0.5,"amount_left":5,"size":10,"download_path":"/incomplete","tags":""},{"hash":"bb","name":"Done","state":"stoppedUP","progress":1,"amount_left":0,"size":10,"download_path":"/incomplete","tags":""}]' >"$FAKE_CURL_DIR/qb-torrents"
    local out
    sed -i '' 's/^DOWNLOAD_STAGING=on$/DOWNLOAD_STAGING=off/' "$KIT_SERVER_DIR/answers.conf"
    out=$(kit install 2>&1) || fail "install failed: $out"
    assert_contains "$out" 'qBittorrent: downloads in progress in the media folder again (DOWNLOAD_STAGING is off)'
    assert_contains "$(prefs)" '"temp_path":"/data/Downloads/incomplete"'
    assert_contains "$out" 'qBittorrent: 1 downloads were in progress in ~/server/incomplete; they start over in the media folder'
    assert_eq 'setDownloadPath aa /data/Downloads/incomplete' "$(cat "$FAKE_CURL_DIR/qb-calls")"
    assert_contains "$(cat "$FAKE_CURL_DIR/qb-rechecks")" aa
    [ ! -f "$QB/kit-staging" ] || fail "the mark stayed"
    # /incomplete is the media folder's own again
    grep -qxF "STAGING_REAL='$(cd "$HOME" && pwd -P)/Media/Downloads/incomplete'" "$KIT_SERVER_DIR/media-stack/.env" || fail "STAGING_REAL isn't the media folder's"
    # Nothing to say on the next run
    out=$(kit install 2>&1) || fail "install failed: $out"
    assert_not_contains "$out" 'downloads in progress'
    assert_not_contains "$(cat "$KIT_SERVER_DIR/kit/runtime.conf")" DOWNLOAD_STAGING_DIR
    # The guard stays, for the media folder alone
    [ -f "$(plist download-space)" ] || fail "the guard's job went"
}

test_the_guard_off_starts_what_it_held_back() {
    install_with ''
    [ -f "$(plist download-space)" ] || fail "no download-space job by default"
    # Downloads in progress stay in the media folder by default, and nothing is said about it
    assert_contains "$(prefs)" '"temp_path":"/data/Downloads/incomplete"'
    assert_not_contains "$OUT" 'downloads in progress'
    assert_not_contains "$(cat "$KIT_SERVER_DIR/kit/runtime.conf")" DOWNLOAD_STAGING_DIR
    echo '[{"hash":"aa","name":"Held","state":"stoppedDL","progress":0,"amount_left":5,"size":5,"tags":"waiting-for-space"},{"hash":"bb","name":"Mine","state":"stoppedDL","progress":0,"amount_left":5,"size":5,"tags":""}]' >"$FAKE_CURL_DIR/qb-torrents"
    printf 'DOWNLOAD_GUARD=off\n' >>"$KIT_SERVER_DIR/answers.conf"
    local out
    out=$(kit install 2>&1) || fail "install failed: $out"
    [ ! -f "$(plist download-space)" ] || fail "the job stayed with the guard off"
    assert_contains "$out" 'qBittorrent: started the 1 downloads waiting for space (the download guard is off)'
    assert_eq "removeTags aa waiting-for-space
start aa" "$(cat "$FAKE_CURL_DIR/qb-calls")"
}
