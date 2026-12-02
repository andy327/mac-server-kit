# shellcheck shell=bash
# Bazarr's English subtitles for anime (the media stack's wire hook): Sonarr's anime tag and auto
# tagging, and Bazarr's English profile with that tag, ASS ignored and Embedded Subtitles on, put
# into a Bazarr with no language profiles, once. Against tests/fake-curl.

secrets_src() {     # a filled-in secrets file
    S=$TEST_TMP/secrets-src.conf
    printf '%s\n' "WIREGUARD_PRIVATE_KEY=\"$FAKE_WG\"" "TS_AUTHKEY=\"$FAKE_TSKEY\"" >"$S"
}
stored() { cat "$FAKE_CURL_DIR/127.0.0.1_8989_api_v3_$1" 2>/dev/null; }
settings() { cat "$FAKE_CURL_DIR/bazarr-settings" 2>/dev/null; }
mark() { cat "$KIT_SERVER_DIR/appdata/media-stack/bazarr/kit-subtitles" 2>/dev/null; }

test_first_install_sets_up_english_for_anime() {
    secrets_src
    local out
    out=$(kit install --secrets "$S" 2>&1) || fail "install failed: $out"
    assert_contains "$out" 'Sonarr: tag anime'
    assert_contains "$out" 'Sonarr: auto tagging puts the anime tag on anime series'
    assert_contains "$out" 'Bazarr: English profile for anime series'
    local tag
    tag=$(stored tag | sed -n 's/.*"id":\([0-9]*\).*/\1/p')
    assert_contains "$(stored tag)" '"label":"anime"'
    assert_contains "$(stored autotagging)" "\"tags\":[$tag],"
    assert_contains "$(stored autotagging)" '"implementation":"SeriesTypeSpecification"'
    assert_contains "$(stored autotagging)" '"fields":[{"name":"value","value":2}]'
    assert_contains "$(settings)" 'languages-enabled=en'
    assert_contains "$(settings)" '"name":"English"'
    assert_contains "$(settings)" '"language":"en"'
    assert_contains "$(settings)" '"originalFormat":false,"tag":"anime"'
    assert_contains "$(settings)" 'settings-general-serie_tag_enabled=true'
    assert_contains "$(settings)" 'settings-general-ignore_ass_subs=true'
    assert_contains "$(settings)" 'settings-general-enabled_providers=embeddedsubtitles'
    assert_not_contains "$(settings)" 'serie_default'      # other series get no profile
    assert_contains "$(grep 'POST .*6767' "$FAKE_CURL_LOG")" '/api/system/settings'
    assert_contains "$(mark)" 'seeded '
    # Later runs leave it alone, even with the profile gone
    rm -f "$FAKE_CURL_DIR/bazarr-profiles"
    : >"$FAKE_CURL_LOG"
    out=$(kit install 2>&1) || fail "second install failed: $out"
    assert_contains "$out" 'Bazarr: languages (seeded '
    assert_eq '' "$(grep '6767\|api/v3/autotagging' "$FAKE_CURL_LOG")"
}

test_a_bazarr_with_its_own_profiles_keeps_them() {
    secrets_src
    local out
    out=$(FAKE_BAZARR_PROFILES=1 kit install --secrets "$S" 2>&1) || fail "install failed: $out"
    assert_contains "$out" 'Bazarr: keeping its own language profiles'
    assert_eq '' "$(settings)"
    assert_eq '' "$(stored autotagging)"
    assert_contains "$(mark)" 'kept (it had its own language profiles)'
}

test_an_existing_anime_tag_is_used() {
    secrets_src
    mkdir -p "$FAKE_CURL_DIR"
    printf '%s\n' '{"id":1,"label":"other"}' '{"id":4,"label":"anime"}' >"$FAKE_CURL_DIR/127.0.0.1_8989_api_v3_tag"
    local out
    out=$(kit install --secrets "$S" 2>&1) || fail "install failed: $out"
    assert_contains "$out" 'Sonarr: tag anime (already set)'
    assert_eq 2 "$(stored tag | grep -c .)"
    assert_contains "$(stored autotagging)" '"tags":[4],'
}

test_a_failure_warns_and_tries_again() {
    secrets_src
    local out
    out=$(FAKE_CURL_FAIL=6767/api/system/settings kit install --secrets "$S" 2>&1) || fail "install should still succeed: $out"
    assert_contains "$out" "Bazarr: couldn't set up English subtitles for anime (HTTP 500"
    assert_eq '' "$(mark)"
    out=$(FAKE_CURL_DOWN=:6767/ kit install 2>&1) || fail "second install should still succeed: $out"
    assert_contains "$out" "Bazarr: couldn't read its language profiles (no answer); the next ./kit install tries again"
    out=$(kit install 2>&1) || fail "third install failed: $out"
    assert_contains "$out" 'Sonarr: auto tagging puts the anime tag on anime series (already set)'
    assert_contains "$out" 'Bazarr: English profile for anime series'
    assert_eq 1 "$(stored autotagging | grep -c .)"
    assert_contains "$(mark)" 'seeded '
}

test_plan_sets_up_nothing() {
    secrets_src
    kit install --secrets "$S" >/dev/null 2>&1 || fail "install failed"
    rm -f "$KIT_SERVER_DIR/appdata/media-stack/bazarr/kit-subtitles" "$FAKE_CURL_DIR/bazarr-profiles" \
        "$FAKE_CURL_DIR/bazarr-settings" "$FAKE_CURL_DIR"/127.0.0.1_8989_api_v3_tag "$FAKE_CURL_DIR"/127.0.0.1_8989_api_v3_autotagging
    : >"$FAKE_CURL_LOG"
    local out
    out=$(kit install --plan 2>&1) || fail "plan failed: $out"
    assert_contains "$out" 'Bazarr: English profile for anime series'
    assert_eq '' "$(grep -v '^GET ' "$FAKE_CURL_LOG" | grep '6767\|api/v3/tag\|api/v3/autotagging')"
    assert_eq '' "$(settings)"
    assert_eq '' "$(mark)"
}
