# shellcheck shell=bash
# The vuetorrent module: VueTorrent's download (GitHub's API and digest), qBittorrent's page
# switched to it once, left alone after that, switched back by ./kit disable, and
# update-vuetorrent. GitHub and qBittorrent are fakes (fake-curl).

secrets_src() {     # a filled-in secrets file
    S=$TEST_TMP/secrets-src.conf
    printf '%s\n' "WIREGUARD_PRIVATE_KEY=\"$FAKE_WG\"" "TS_AUTHKEY=\"$FAKE_TSKEY\"" >"$S"
}
install_with() {    # modules [-- env...]: a first install
    local mods=$1 envs=()
    shift
    [ "${1:-}" = -- ] && { shift; envs=("$@"); }
    secrets_src
    printf 'MODULES=%s\n' "$mods" >"$TEST_TMP/answers-src.conf"
    OUT=$(env ${envs[@]+"${envs[@]}"} "$TEST_ROOT/kit" install --secrets "$S" --answers "$TEST_TMP/answers-src.conf" 2>&1) \
        || fail "install failed: $OUT"
    QB=$KIT_SERVER_DIR/appdata/media-stack/qbittorrent
}
prefs() { cat "$FAKE_CURL_DIR/qb-prefs"; }
switches() { grep -c 'POST 127.0.0.1:8080/api/v2/app/setPreferences' "$FAKE_CURL_LOG"; }

test_vuetorrent_becomes_qbittorrents_page_once() {
    install_with vuetorrent
    assert_contains "$OUT" 'VueTorrent: downloading it from its GitHub release'
    assert_contains "$(cat "$FAKE_CURL_LOG")" 'GET api.github.com/repos/VueTorrent/VueTorrent/releases/latest'
    assert_contains "$OUT" "VueTorrent 2.37.0: "
    assert_eq 2.37.0 "$(cat "$QB/vuetorrent/version.txt")"
    [ -f "$QB/vuetorrent/public/index.html" ] || fail "no public/index.html"
    assert_contains "$OUT" 'qBittorrent: its page is now VueTorrent'
    assert_contains "$(prefs)" '"alternative_webui_enabled":true'
    assert_contains "$(prefs)" '"alternative_webui_path":"/config/vuetorrent"'
    # The other settings stay (qBittorrent changes only the keys sent)
    assert_contains "$(prefs)" '"save_path":"/data/Downloads/complete"'
    [ -f "$QB/kit-vuetorrent" ] || fail "no kit-vuetorrent mark"
    assert_contains "$OUT" "qBittorrent's page (media:8080 on the tailnet"
    [ -x "$KIT_SERVER_DIR/bin/update-vuetorrent" ] || fail "no update-vuetorrent"
    # The next install downloads nothing and changes nothing
    local out n
    n=$(switches)
    out=$(kit install 2>&1) || fail "second install failed: $out"
    assert_contains "$out" 'VueTorrent: 2.37.0 (already downloaded)'
    assert_contains "$out" 'qBittorrent: VueTorrent set up before (left as it is)'
    assert_eq 1 "$(grep -c 'api.github.com' "$FAKE_CURL_LOG")"
    assert_eq "$n" "$(switches)"
}

test_a_page_switched_back_by_hand_stays_that_way() {
    install_with vuetorrent
    sed -i '' 's/"alternative_webui_enabled":true/"alternative_webui_enabled":false/' "$FAKE_CURL_DIR/qb-prefs"
    local out
    out=$(kit install 2>&1) || fail "second install failed: $out"
    assert_contains "$(prefs)" '"alternative_webui_enabled":false'
}

test_a_bad_download_leaves_qbittorrents_own_page() {
    install_with vuetorrent -- FAKE_VUETORRENT_BAD_SUM=1
    assert_contains "$OUT" "VueTorrent wasn't downloaded: the download of https://github.com/VueTorrent/VueTorrent/releases/download/v2.37.0/vuetorrent.zip doesn't match its published checksum"
    [ ! -e "$QB/vuetorrent" ] || fail "a bad download was unpacked"
    assert_contains "$OUT" 'qBittorrent: keeps its own page'
    assert_not_contains "$(prefs)" 'alternative_webui'
    [ ! -f "$QB/kit-vuetorrent" ] || fail "marked without the files"
    # The next install tries again
    local out
    out=$(kit install 2>&1) || fail "second install failed: $out"
    assert_contains "$out" 'qBittorrent: its page is now VueTorrent'
}

test_another_alternative_page_is_left_alone() {
    mkdir -p "$FAKE_CURL_DIR"
    echo '{"save_path":"/data/Downloads/complete","alternative_webui_enabled":true,"alternative_webui_path":"/config/mine"}' >"$FAKE_CURL_DIR/qb-prefs"
    echo '{}' >"$FAKE_CURL_DIR/qb-cats"; echo '[]' >"$FAKE_CURL_DIR/qb-torrents"
    install_with vuetorrent
    assert_contains "$OUT" 'qBittorrent: already uses another page (/config/mine), left as it is'
    assert_contains "$(prefs)" '"alternative_webui_path":"/config/mine"'
    [ ! -f "$QB/kit-vuetorrent" ] || fail "marked though another page is in use"
}

test_disable_brings_back_qbittorrents_page_and_add_switches_again() {
    install_with vuetorrent
    local out
    out=$(kit disable vuetorrent 2>&1) || fail "disable failed: $out"
    assert_contains "$out" "qBittorrent: its own page again (VueTorrent is off; its files stay in"
    assert_contains "$(prefs)" '"alternative_webui_enabled":false'
    [ ! -f "$QB/kit-vuetorrent" ] || fail "the mark stayed"
    [ -f "$QB/vuetorrent/public/index.html" ] || fail "disable removed the files"
    out=$(kit install 2>&1) || fail "install failed: $out"
    assert_not_contains "$out" 'VueTorrent'
    out=$(kit add vuetorrent 2>&1) || fail "add failed: $out"
    assert_contains "$out" 'VueTorrent: 2.37.0 (already downloaded)'
    assert_contains "$out" 'qBittorrent: its page is now VueTorrent'
    assert_contains "$(prefs)" '"alternative_webui_enabled":true'
}

test_without_the_module_qbittorrents_page_is_untouched() {
    install_with ''
    assert_not_contains "$OUT" 'VueTorrent'
    assert_not_contains "$(prefs)" 'alternative_webui'
    assert_not_contains "$(cat "$FAKE_CURL_LOG")" 'api.github.com'
}

test_update_vuetorrent() {
    install_with vuetorrent
    local B=$KIT_SERVER_DIR/bin out
    out=$("$B/update-vuetorrent" 2>&1) || fail "update-vuetorrent failed: $out"
    assert_contains "$out" 'VueTorrent is up to date (2.37.0)'
    out=$(FAKE_VUETORRENT_RELEASE=2.38.0 "$B/update-vuetorrent" 2>&1) || fail "update-vuetorrent failed: $out"
    assert_contains "$out" 'VueTorrent: 2.37.0 → 2.38.0'
    assert_eq 2.38.0 "$(cat "$QB/vuetorrent/version.txt")"
    [ ! -e "$QB/vuetorrent.old" ] && [ ! -e "$QB/vuetorrent.new" ] || fail "a temporary folder stayed"
    # A bad download keeps the files that are there
    out=$(FAKE_VUETORRENT_RELEASE=2.39.0 FAKE_VUETORRENT_BAD_SUM=1 "$B/update-vuetorrent" 2>&1) && fail "a bad download passed"
    assert_contains "$out" 'VueTorrent 2.38.0 is still there'
    assert_eq 2.38.0 "$(cat "$QB/vuetorrent/version.txt")"
    # update-all runs it
    grep "^NATIVE_MODULES=" "$KIT_SERVER_DIR/kit/runtime.conf" | grep -qw vuetorrent || fail "update-all won't run update-vuetorrent"
}

test_github_asset_needs_the_file_and_its_digest() {
    # shellcheck source=../modules/core/bin/kit-dmg.sh
    . "$TEST_ROOT/modules/core/bin/kit-dmg.sh"
    github_asset VueTorrent/VueTorrent vuetorrent.zip || fail "github_asset failed: $DMG_ERR"
    assert_eq 2.37.0 "$REL_VERSION"
    assert_eq https://github.com/VueTorrent/VueTorrent/releases/download/v2.37.0/vuetorrent.zip "$REL_URL"
    printf '%s' "$REL_SUM" | grep -qE '^[0-9a-f]{64}$' || fail "no checksum: $REL_SUM"
    github_asset VueTorrent/VueTorrent nosuch.zip && fail "a missing file was found"
    assert_eq "VueTorrent/VueTorrent's latest release has no nosuch.zip" "$DMG_ERR"
    KIT_CURL=/usr/bin/false github_asset VueTorrent/VueTorrent vuetorrent.zip && fail "no answer passed"
    assert_contains "$DMG_ERR" "couldn't read VueTorrent/VueTorrent's latest release"
}
