#!/bin/zsh
# Tests build.sh without Apple's services: every run uses a copy of the repo in a temp folder whose
# path has spaces, a prebuilt stand-in binary and stubbed codesign/notarytool/stapler/spctl,
# embed-sparkle.sh and generate_appcast.
#   Tests/BuildScriptTests.sh
set -uo pipefail
REPO=${0:A:h:h}
ROOT=$(mktemp -d "${TMPDIR:-/tmp}/easymove build tests.XXXXXX")
trap 'rm -rf "$ROOT"' EXIT
STUBS=$ROOT/stubs
mkdir -p "$STUBS"
FAILED=0 PASSED=0

# Stubs log their arguments to $CALLS; their behaviour comes from STUB_* variables.
cat > "$STUBS/codesign" <<'EOF'
#!/bin/zsh
print -r -- "codesign $*" >> "$CALLS"
EOF
cat > "$STUBS/notarytool" <<'EOF'
#!/bin/zsh
print -r -- "notarytool $*" >> "$CALLS"
[[ $1 == log ]] && { echo "stub notary log"; exit 0; }
[[ ${STUB_SUBMIT_FAIL:-0} == 1 ]] && exit 1
print -r -- "{\"id\":\"abc-123\",\"status\":\"${STUB_STATUS:-Accepted}\"}"
EOF
cat > "$STUBS/stapler" <<'EOF'
#!/bin/zsh
print -r -- "stapler $*" >> "$CALLS"
[[ $1 == staple && ${STUB_STAPLE_FAIL:-0} == 1 ]] && exit 1
exit 0
EOF
cat > "$STUBS/spctl" <<'EOF'
#!/bin/zsh
print -r -- "spctl $*" >> "$CALLS"
exit ${STUB_SPCTL_EXIT:-0}
EOF
cat > "$STUBS/embed-sparkle" <<'EOF'
#!/bin/zsh
print -r -- "embed $*" >> "$CALLS"
EOF
mkdir -p "$STUBS/sparkle-bin"
# Signs a file with an Ed25519 private key, as Sparkle's tools do: a 32-byte seed (generate_keys -x), or a
# 96-byte legacy key, modelled as signing material first and a public-key suffix last (only the first 32
# bytes sign, so a legacy key whose suffix matches but whose material doesn't still signs wrongly).
# Ed25519 through CryptoKit, compiled once (CI's OpenSSL 1.1.1 can't sign Ed25519).
export ED25519=$ROOT/ed25519
swiftc -O "$REPO/Tests/Support/ed25519.swift" -o "$ED25519" || { print -u2 "cannot build the Ed25519 helper"; exit 1; }
cat > "$STUBS/ed-sign" <<'EOF'
#!/bin/zsh
seed=$1 file=$2 dir=$(mktemp -d)
print -rn -- "$seed" | base64 -D > "$dir/raw" 2>/dev/null || { rm -rf "$dir"; exit 1; }
case $(wc -c < "$dir/raw" | tr -d ' ') in
    32|96) head -c 32 "$dir/raw" > "$dir/seed" ;;
    *) rm -rf "$dir"; exit 1 ;;
esac
"$ED25519" sign "$(base64 < "$dir/seed")" "$file"
rm -rf "$dir"
EOF
cat > "$STUBS/sparkle-bin/sign_update" <<'EOF'
#!/bin/zsh
print -r -- "sign_update $*" >> "$CALLS"
# The real tool only exists once `swift build` has fetched Sparkle, so build.sh must not need it earlier.
[[ -e build/EasyMove.app/Contents/MacOS/EasyMove ]] || { print -r -- "sign_update before the build" >> "$CALLS"; exit 1; }
"${0:A:h:h}/ed-sign" "$(cat)" "${@[-1]}"
EOF
cat > "$STUBS/sparkle-bin/generate_appcast" <<'EOF'
#!/bin/zsh
key=$(cat)
print -r -- "generate_appcast $*" >> "$CALLS"
print -r -- "stdin $key" >> "$CALLS"
print -r -- "archives $(ls "${@[-1]}")" >> "$CALLS"
out=${@[(i)-o]}; out=${@[out+1]}
pre=${@[${@[(i)--download-url-prefix]}+1]}
zip=$(ls "${@[-1]}" | grep '\.zip$' | head -1)
unzip -p "${@[-1]}/$zip" EasyMove.app/Contents/Info.plist > "$CALLS.plist"
plist() { plutil -extract "$1" raw -o - "$CALLS.plist" }
ver="<sparkle:version>${APPCAST_BUILD-$(plist CFBundleVersion)}</sparkle:version><sparkle:shortVersionString>$(plist CFBundleShortVersionString)</sparkle:shortVersionString><sparkle:minimumSystemVersion>${APPCAST_MINOS-$(plist LSMinimumSystemVersion)}</sparkle:minimumSystemVersion><sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>"
sig=${APPCAST_SIG-$("${0:A:h:h}/ed-sign" "$key" "${@[-1]}/$zip")}
print -r -- "<rss xmlns:sparkle=\"http://www.andymatuschak.org/xml-namespaces/sparkle\"><channel><item>$ver<enclosure url=\"$pre$zip\" length=\"$(stat -f %z "${@[-1]}/$zip")\" sparkle:edSignature=\"$sig\"/></item></channel></rss>" > "$out"
EOF
chmod +x "$STUBS"/* "$STUBS"/sparkle-bin/*
mkdir -p "$STUBS/path" "$STUBS/bin dir"
print '#!/bin/sh\necho stand-in' > "$STUBS/bin dir/EasyMove"
chmod +x "$STUBS/bin dir/EasyMove"
# `swift build` is stubbed on PATH (build.sh always compiles); `swift <script>` stays the real swift.
REAL_SWIFT=$(command -v swift)
print -r -- "#!/bin/zsh
if [[ \$1 == build ]]; then
    print -r -- \"swift \$*\" >> \"\$CALLS\"
    [[ -n \${SWIFT_STUB_RESOLVE:-} && -f Package.resolved ]] && print rewritten >> Package.resolved
    [[ \${@[-1]} == --show-bin-path ]] && print -r -- \"$STUBS/bin dir\"
    exit 0
fi
exec \"$REAL_SWIFT\" \"\$@\"" > "$STUBS/path/swift"
chmod +x "$STUBS/path/swift"

DEV='  1) 1111 "Apple Development: Test Person (AAAAAAAAAA)"'
ONE_ID="$DEV
  2) 2222 \"Developer ID Application: Test Person (BBBBBBBBBB)\""
TWO_IDS="$ONE_ID
  3) 3333 \"Developer ID Application: Other Team (CCCCCCCCCC)\""

# Fresh copy per test, so no state leaks between cases.
new_checkout() {
    CHECKOUT="$ROOT/checkout $1"
    rm -rf "$CHECKOUT"
    mkdir -p "$CHECKOUT"
    cp -R "$REPO/build.sh" "$REPO/VERSION" "$REPO/Info.plist" "$REPO/Resources" "$REPO/THIRD_PARTY_NOTICES.md" "$REPO/LICENSE" "$REPO/scripts" "$CHECKOUT/"
    CALLS=$CHECKOUT/calls.log
    : > "$CALLS"
}

# run <args…>: runs build.sh in $CHECKOUT with the stubs; output in $OUTPUT, status in $STATUS.
run() {
    OUTPUT=$(cd "$CHECKOUT" && env CALLS="$CALLS" PATH="$STUBS/path:$PATH" \
        EMBED_SPARKLE="$STUBS/embed-sparkle" SPARKLE_FRAMEWORK="/fw dir/Sparkle.framework" SPARKLE_BIN="$STUBS/sparkle-bin" \
        CODESIGN="$STUBS/codesign" NOTARYTOOL="$STUBS/notarytool" STAPLER="$STUBS/stapler" SPCTL="$STUBS/spctl" \
        "$@" ./build.sh ${=ARGS} 2>&1)
    STATUS=$?
}

check() { # check <description> <condition…>
    local what=$1; shift
    if "$@"; then
        (( PASSED++ ))
    else
        (( FAILED++ ))
        print -u2 "FAIL: $TEST: $what"
        print -u2 -- "$OUTPUT" | sed 's/^/    /' >&2
    fi
}
contains() { [[ $1 == *$2* ]] }
plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$CHECKOUT/build/EasyMove.app/Contents/Info.plist" 2>/dev/null }

PUB=ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopq=
# A real throwaway pair for the appcast tests: build.sh checks that the private key matches SUPublicEDKey.
PAIR_PRIV=$("$ED25519" new)
PAIR_PUB=$("$ED25519" public "$PAIR_PRIV")
RELEASE_ENV=(SPARKLE_PUBLIC_KEY=$PUB CODESIGN_IDENTITIES="$ONE_ID" BUILD_NUMBER=7)

TEST="dev build stamps VERSION and the commit count"
new_checkout dev
(cd "$CHECKOUT" && git init -q && git add -A && git -c user.name=t -c user.email=t@t commit -qm 1 \
    && git -c user.name=t -c user.email=t@t commit -q --allow-empty -m 2)
ARGS="" run CODESIGN_IDENTITIES="$DEV"
check "exit 0" test $STATUS -eq 0
check "short version" test "$(plist CFBundleShortVersionString)" = 1.0.0
check "build number = 2 commits" test "$(plist CFBundleVersion)" = 2
check "minimum macOS 15.0" test "$(plist LSMinimumSystemVersion)" = 15.0
check "source commit stamped" test "$(plist EasyMoveSourceCommit)" = "$(git -C "$CHECKOUT" rev-parse HEAD)"
check "signed with Apple Development" contains "$(<$CALLS)" "--sign Apple Development: Test Person (AAAAAAAAAA)"
check "no Sparkle key in dev builds" test -z "$(plist SUPublicEDKey)"
check "German strings copied" test -f "$CHECKOUT/build/EasyMove.app/Contents/Resources/de.lproj/Localizable.strings"
check "icon copied" test -f "$CHECKOUT/build/EasyMove.app/Contents/Resources/AppIcon.icns"

TEST="dev build without identities signs ad hoc"
new_checkout adhoc
ARGS="" run CODESIGN_IDENTITIES="" BUILD_NUMBER=3
check "exit 0" test $STATUS -eq 0
check "ad-hoc signature" contains "$(<$CALLS)" "--sign - "

TEST="missing git history fails clearly"
new_checkout nogit
ARGS="" run CODESIGN_IDENTITIES="" GIT_CEILING_DIRECTORIES="$ROOT"
check "exit 1" test $STATUS -ne 0
check "message" contains "$OUTPUT" "set BUILD_NUMBER"

TEST="--require-notarization needs --release"
new_checkout notaryalone
ARGS="--require-notarization" run CODESIGN_IDENTITIES="" BUILD_NUMBER=1
check "exit 1" test $STATUS -ne 0
check "message" contains "$OUTPUT" "needs --release"
check "nothing built" test ! -e "$CHECKOUT/build/EasyMove.app"

TEST="bad VERSION fails"
new_checkout badversion
echo 1.0 > "$CHECKOUT/VERSION"
ARGS="" run CODESIGN_IDENTITIES="" BUILD_NUMBER=1
check "exit 1" test $STATUS -ne 0
check "message" contains "$OUTPUT" "MAJOR.MINOR.PATCH"
printf '1.0.\n0\n' > "$CHECKOUT/VERSION"
ARGS="" run CODESIGN_IDENTITIES="" BUILD_NUMBER=1
check "a VERSION split over lines refused" test $STATUS -ne 0
for bad in 01.0.0 1.01.0 1.0.0-beta v1.0.0 "1.0.0 "; do
    print -r -- "$bad" > "$CHECKOUT/VERSION"
    ARGS="" run CODESIGN_IDENTITIES="" BUILD_NUMBER=1
    check "$bad refused" test $STATUS -ne 0
done

TEST="the bundle follows VERSION"
new_checkout otherversion
echo 2.4.10 > "$CHECKOUT/VERSION"
ARGS="" run CODESIGN_IDENTITIES="" BUILD_NUMBER=5
check "exit 0" test $STATUS -eq 0
check "short version from the file" test "$(plist CFBundleShortVersionString)" = 2.4.10
check "build number" test "$(plist CFBundleVersion)" = 5

TEST="release picks the only Developer ID identity"
new_checkout one-id
ARGS="--release" run $RELEASE_ENV
check "exit 0" test $STATUS -eq 0
check "hardened runtime and timestamp" contains "$(<$CALLS)" "--options runtime --timestamp --sign Developer ID Application: Test Person (BBBBBBBBBB)"
check "strict verify" contains "$(<$CALLS)" "--verify --deep --strict"
check "Sparkle key stamped" test "$(plist SUPublicEDKey)" = $PUB
check "build number override" test "$(plist CFBundleVersion)" = 7
check "zip written" test -f "$CHECKOUT/build/release/EasyMove-1.0.0.zip"
check "warns about notarization" contains "$OUTPUT" "not notarized"
check "no notarytool call without credentials" test -z "$(grep notarytool "$CALLS")"

TEST="release refuses to guess between several identities"
new_checkout two-ids
ARGS="--release" run SPARKLE_PUBLIC_KEY=$PUB CODESIGN_IDENTITIES="$TWO_IDS" BUILD_NUMBER=1
check "exit 1" test $STATUS -ne 0
check "lists them" contains "$OUTPUT" "set DEVELOPER_ID to one of"
check "nothing signed" test ! -s "$CALLS"

TEST="DEVELOPER_ID selects one of several"
new_checkout named
ARGS="--release" run SPARKLE_PUBLIC_KEY=$PUB CODESIGN_IDENTITIES="$TWO_IDS" BUILD_NUMBER=1 \
    DEVELOPER_ID="Developer ID Application: Other Team (CCCCCCCCCC)"
check "exit 0" test $STATUS -eq 0
check "named identity used" contains "$(<$CALLS)" "--sign Developer ID Application: Other Team (CCCCCCCCCC)"

TEST="unknown DEVELOPER_ID fails"
new_checkout unknown
ARGS="--release" run SPARKLE_PUBLIC_KEY=$PUB CODESIGN_IDENTITIES="$ONE_ID" BUILD_NUMBER=1 DEVELOPER_ID="Developer ID Application: Nobody"
check "exit 1" test $STATUS -ne 0
check "message" contains "$OUTPUT" "is not a valid signing identity"

TEST="no Developer ID identity fails"
new_checkout none
ARGS="--release" run SPARKLE_PUBLIC_KEY=$PUB CODESIGN_IDENTITIES="$DEV" BUILD_NUMBER=1
check "exit 1" test $STATUS -ne 0
check "message" contains "$OUTPUT" "no Developer ID Application identity"

TEST="missing Sparkle public key fails"
new_checkout nokey
ARGS="--release" run CODESIGN_IDENTITIES="$ONE_ID" BUILD_NUMBER=1
check "exit 1" test $STATUS -ne 0
check "message" contains "$OUTPUT" "Sparkle public key"

TEST="public key from sparkle_public_key"
new_checkout keyfile
FILEKEY=zyxwvutsrqponmlkjihgfedcbaZYXWVUTSRQPONML+/= # gitleaks:allow (fake fixture: a reversed alphabet)
echo "$FILEKEY" > "$CHECKOUT/sparkle_public_key"
ARGS="--release" run CODESIGN_IDENTITIES="$ONE_ID" BUILD_NUMBER=1
check "exit 0" test $STATUS -eq 0
check "key from file" test "$(plist SUPublicEDKey)" = $FILEKEY

TEST="public key from sparkle_public_key.txt"
new_checkout keyfiletxt
echo "$FILEKEY" > "$CHECKOUT/sparkle_public_key.txt"
ARGS="--release" run CODESIGN_IDENTITIES="$ONE_ID" BUILD_NUMBER=1
check "exit 0" test $STATUS -eq 0
check "key from file" test "$(plist SUPublicEDKey)" = $FILEKEY

TEST="--require-notarization without SPARKLE_PRIVATE_KEY fails before building"
new_checkout requirekey
mkdir -p "$CHECKOUT/build/release"; print old > "$CHECKOUT/build/release/EasyMove-old.zip"
ARGS="--release --require-notarization" run $RELEASE_ENV NOTARY_PROFILE=prof
check "previous release output removed" test ! -e "$CHECKOUT/build/release"
check "exit 1" test $STATUS -ne 0
check "message" contains "$OUTPUT" "needs SPARKLE_PRIVATE_KEY"
check "nothing built" test ! -e "$CHECKOUT/build/EasyMove.app"

TEST="--require-notarization without credentials fails before packaging"
new_checkout require
ARGS="--release --require-notarization" run $RELEASE_ENV SPARKLE_PUBLIC_KEY=$PAIR_PUB SPARKLE_PRIVATE_KEY=$PAIR_PRIV
check "exit 1" test $STATUS -ne 0
check "message" contains "$OUTPUT" "notarization required"
check "no zip" test ! -e "$CHECKOUT/build/release/EasyMove-1.0.0.zip"

TEST="notarization accepted: staple, validate, assess, zip"
new_checkout accepted
ARGS="--release --require-notarization" run $RELEASE_ENV NOTARY_PROFILE=prof SPARKLE_PUBLIC_KEY=$PAIR_PUB SPARKLE_PRIVATE_KEY=$PAIR_PRIV
check "exit 0" test $STATUS -eq 0
check "submits with the profile and waits" contains "$(<$CALLS)" "--keychain-profile prof --wait"
check "staples" contains "$(<$CALLS)" "stapler staple"
check "validates" contains "$(<$CALLS)" "stapler validate"
check "Gatekeeper assessment" contains "$(<$CALLS)" "spctl --assess --type execute"
check "zip written" test -f "$CHECKOUT/build/release/EasyMove-1.0.0.zip"
check "submission zip removed" test ! -e "$CHECKOUT/build/release/notary-submission.zip"
check "reports notarized" contains "$OUTPUT" "notarized: yes"

TEST="API key credentials are passed to notarytool"
new_checkout apikey
ARGS="--release" run $RELEASE_ENV NOTARY_KEY=/k.p8 NOTARY_KEY_ID=KID NOTARY_ISSUER=ISS
check "exit 0" test $STATUS -eq 0
check "key arguments" contains "$(<$CALLS)" "--key /k.p8 --key-id KID --issuer ISS"

TEST="notarization rejected fails, prints the log, leaves no zip"
new_checkout invalid
ARGS="--release" run $RELEASE_ENV NOTARY_PROFILE=prof STUB_STATUS=Invalid
check "exit 1" test $STATUS -ne 0
check "message" contains "$OUTPUT" "status 'Invalid'"
check "fetches the log" contains "$OUTPUT" "stub notary log"
check "no zip" test ! -e "$CHECKOUT/build/release/EasyMove-1.0.0.zip"
check "not stapled" test -z "$(grep stapler "$CALLS")"

TEST="notarytool failure fails"
new_checkout submitfail
ARGS="--release" run $RELEASE_ENV NOTARY_PROFILE=prof STUB_SUBMIT_FAIL=1
check "exit 1" test $STATUS -ne 0
check "message" contains "$OUTPUT" "notarytool submit failed"
check "no zip" test ! -e "$CHECKOUT/build/release/EasyMove-1.0.0.zip"

TEST="stapling failure fails"
new_checkout staplefail
ARGS="--release" run $RELEASE_ENV NOTARY_PROFILE=prof STUB_STAPLE_FAIL=1
check "exit 1" test $STATUS -ne 0
check "message" contains "$OUTPUT" "stapling failed"
check "no zip" test ! -e "$CHECKOUT/build/release/EasyMove-1.0.0.zip"

TEST="Gatekeeper rejection after notarization fails"
new_checkout spctlfail
ARGS="--release" run $RELEASE_ENV NOTARY_PROFILE=prof STUB_SPCTL_EXIT=3
check "exit 1" test $STATUS -ne 0
check "message" contains "$OUTPUT" "Gatekeeper rejects"
check "no zip" test ! -e "$CHECKOUT/build/release/EasyMove-1.0.0.zip"

TEST="a malformed public key is refused"
new_checkout badkey
ARGS="--release" run CODESIGN_IDENTITIES="$ONE_ID" BUILD_NUMBER=1 SPARKLE_PUBLIC_KEY=testpublickey
check "exit 1" test $STATUS -ne 0
check "message" contains "$OUTPUT" "44 characters of base64"
check "nothing built" test ! -e "$CHECKOUT/build"

TEST="release build: feed, notices, Sparkle signed before the app"
new_checkout sparkle
ARGS="--release" run $RELEASE_ENV
check "exit 0" test $STATUS -eq 0
check "default feed" test "$(plist SUFeedURL)" = https://github.com/S4kr0s/EasyMove/releases/latest/download/appcast.xml
check "no local networking" test -z "$(plist NSAppTransportSecurity)"
check "notices bundled in English" cmp -s "$REPO/THIRD_PARTY_NOTICES.md" "$CHECKOUT/build/EasyMove.app/Contents/Resources/en.lproj/THIRD_PARTY_NOTICES.md"
check "notices bundled in German" grep -q '^# Hinweise zu Drittanbietern' "$CHECKOUT/build/EasyMove.app/Contents/Resources/de.lproj/THIRD_PARTY_NOTICES.md"
check "no top-level notices, which would win over the localized ones" test ! -e "$CHECKOUT/build/EasyMove.app/Contents/Resources/THIRD_PARTY_NOTICES.md"
check "German notices carry the same license texts" test "$(sed -n '/^```text/,$p' "$REPO/Resources/de.lproj/THIRD_PARTY_NOTICES.md")" = "$(sed -n '/^```text/,$p' "$REPO/THIRD_PARTY_NOTICES.md")"
check "license bundled" cmp -s "$REPO/LICENSE" "$CHECKOUT/build/EasyMove.app/Contents/Resources/LICENSE"
check "embeds with the Developer ID and a timestamp" contains "$(<$CALLS)" "embed build/EasyMove.app --sign Developer ID Application: Test Person (BBBBBBBBBB) --timestamp --framework /fw dir/Sparkle.framework"
check "embed before the app signature" test "$(grep -n -m1 '^embed' "$CALLS" | cut -d: -f1)" -lt "$(grep -n -m1 '^codesign' "$CALLS" | cut -d: -f1)"

TEST="release feed override must be https"
new_checkout feedhttp
ARGS="--release" run $RELEASE_ENV SPARKLE_FEED_URL=http://example.com/appcast.xml
check "exit 1" test $STATUS -ne 0
check "message" contains "$OUTPUT" "https feed"
new_checkout feedhttps
ARGS="--release" run $RELEASE_ENV SPARKLE_FEED_URL=https://updates.example.com/appcast.xml
check "https override used" test "$(plist SUFeedURL)" = https://updates.example.com/appcast.xml

TEST="ALLOW_LOCAL_FEED and VERSION_OVERRIDE are refused for release builds"
new_checkout localrelease
ARGS="--release" run $RELEASE_ENV ALLOW_LOCAL_FEED=1
check "ALLOW_LOCAL_FEED exit 1" test $STATUS -ne 0
ARGS="--release" run $RELEASE_ENV VERSION_OVERRIDE=1.0.1
check "VERSION_OVERRIDE exit 1" test $STATUS -ne 0
check "nothing built" test ! -e "$CHECKOUT/build"

TEST="dev build: no feed, Sparkle embedded ad hoc"
new_checkout devsparkle
ARGS="" run CODESIGN_IDENTITIES="" BUILD_NUMBER=3
check "exit 0" test $STATUS -eq 0
check "no feed" test -z "$(plist SUFeedURL)"
check "no key" test -z "$(plist SUPublicEDKey)"
check "embeds ad hoc without timestamp" contains "$(<$CALLS)" "embed build/EasyMove.app --sign - --framework /fw dir/Sparkle.framework"

TEST="dev build: local update test feed"
new_checkout devfeed
ARGS="" run CODESIGN_IDENTITIES="$DEV" BUILD_NUMBER=3 SPARKLE_PUBLIC_KEY=$PUB SPARKLE_FEED_URL=http://127.0.0.1:8123/appcast.xml ALLOW_LOCAL_FEED=1 VERSION_OVERRIDE=1.0.1
check "exit 0" test $STATUS -eq 0
check "local feed" test "$(plist SUFeedURL)" = http://127.0.0.1:8123/appcast.xml
check "local networking allowed" test "$(plist NSAppTransportSecurity:NSAllowsLocalNetworking)" = true
check "version override" test "$(plist CFBundleShortVersionString)" = 1.0.1
new_checkout devfeednoallow
ARGS="" run CODESIGN_IDENTITIES="$DEV" BUILD_NUMBER=3 SPARKLE_PUBLIC_KEY=$PUB SPARKLE_FEED_URL=http://127.0.0.1:8123/appcast.xml
check "http without ALLOW_LOCAL_FEED exit 1" test $STATUS -ne 0
ARGS="" run CODESIGN_IDENTITIES="$DEV" BUILD_NUMBER=3 SPARKLE_PUBLIC_KEY=$PUB SPARKLE_FEED_URL=http://example.com/a.xml ALLOW_LOCAL_FEED=1
check "non-loopback http exit 1" test $STATUS -ne 0
ARGS="" run CODESIGN_IDENTITIES="$DEV" BUILD_NUMBER=3 SPARKLE_FEED_URL=https://example.com/a.xml
check "feed without key exit 1" test $STATUS -ne 0

TEST="appcast from the private key on stdin"
new_checkout appcast
ARGS="--release" run CODESIGN_IDENTITIES="$ONE_ID" BUILD_NUMBER=7 SPARKLE_PUBLIC_KEY=$PAIR_PUB SPARKLE_PRIVATE_KEY=$PAIR_PRIV
check "exit 0" test $STATUS -eq 0
check "appcast written" test -s "$CHECKOUT/build/release/appcast.xml"
check "key on stdin" contains "$(<$CALLS)" "stdin $PAIR_PRIV"
check "key not in arguments" test -z "$(grep "^generate_appcast.*$PAIR_PRIV" "$CALLS")"
check "download prefix" contains "$(<$CALLS)" "--download-url-prefix https://github.com/S4kr0s/EasyMove/releases/download/v1.0.0/"
check "only the zip" contains "$(<$CALLS)" "archives EasyMove-1.0.0.zip"
check "summary" contains "$OUTPUT" "appcast: yes"

TEST="a private key from another pair is refused before building"
new_checkout keymismatch
ARGS="--release" run $RELEASE_ENV SPARKLE_PRIVATE_KEY=$PAIR_PRIV
check "exit 1" test $STATUS -ne 0
check "message" contains "$OUTPUT" "does not belong to the public key"
check "nothing built" test ! -e "$CHECKOUT/build/EasyMove.app"
ARGS="--release" run $RELEASE_ENV SPARKLE_PRIVATE_KEY=notakey
check "garbage key exit 1" test $STATUS -ne 0
# Legacy 96-byte keys: the public-key suffix alone proves nothing; the signing material must match too.
STRANGER_PRIV=$("$ED25519" new)
legacy() { { print -rn -- "$1" | base64 -D; head -c 32 /dev/zero; print -rn -- "$PAIR_PUB" | base64 -D; } | base64 }
new_checkout legacykey
ARGS="--release" run CODESIGN_IDENTITIES="$ONE_ID" BUILD_NUMBER=7 SPARKLE_PUBLIC_KEY=$PAIR_PUB SPARKLE_PRIVATE_KEY=$(legacy "$PAIR_PRIV")
check "matching legacy key accepted" test $STATUS -eq 0
ARGS="--release" run CODESIGN_IDENTITIES="$ONE_ID" BUILD_NUMBER=7 SPARKLE_PUBLIC_KEY=$PAIR_PUB SPARKLE_PRIVATE_KEY=$(legacy "$STRANGER_PRIV")
check "legacy key with the right suffix but other signing material refused" contains "$OUTPUT" "does not belong to the public key"

TEST="a failed release rebuild leaves nothing publishable"
new_checkout rebuild
ARGS="--release" run CODESIGN_IDENTITIES="$ONE_ID" BUILD_NUMBER=7 SPARKLE_PUBLIC_KEY=$PAIR_PUB SPARKLE_PRIVATE_KEY=$PAIR_PRIV
check "first build has an appcast" test -s "$CHECKOUT/build/release/appcast.xml"
ARGS="--release" run CODESIGN_IDENTITIES="$ONE_ID" BUILD_NUMBER=8 SPARKLE_PUBLIC_KEY=bad
check "rebuild exit 1" test $STATUS -ne 0
check "no old zip" test ! -e "$CHECKOUT/build/release/EasyMove-1.0.0.zip"
check "no old appcast" test ! -e "$CHECKOUT/build/release/appcast.xml"

TEST="an appcast without a signature on the enclosure is not kept"
new_checkout appcastnosig
ARGS="--release" run CODESIGN_IDENTITIES="$ONE_ID" BUILD_NUMBER=7 SPARKLE_PUBLIC_KEY=$PAIR_PUB SPARKLE_PRIVATE_KEY=$PAIR_PRIV APPCAST_SIG=""
check "exit 1" test $STATUS -ne 0
check "message" contains "$OUTPUT" "no EdDSA signature"
check "no appcast" test ! -e "$CHECKOUT/build/release/appcast.xml"

TEST="an appcast signed by another key is not kept"
new_checkout appcastotherkey
ARGS="--release" run CODESIGN_IDENTITIES="$ONE_ID" BUILD_NUMBER=7 SPARKLE_PUBLIC_KEY=$PAIR_PUB SPARKLE_PRIVATE_KEY=$PAIR_PRIV APPCAST_SIG=2ZBAMa2r/GW+3CWDsRYufPkSLBU7GjBautGMmpxr6qNBlp7jdFGfwXuAmVKgnX8vpL5ro1yKGUeSorHqsIiXBQ==
check "exit 1" test $STATUS -ne 0
check "message" contains "$OUTPUT" "does not verify against SUPublicEDKey"
check "no appcast" test ! -e "$CHECKOUT/build/release/appcast.xml"

TEST="an appcast with another build number is not kept"
new_checkout appcastbuild
ARGS="--release" run CODESIGN_IDENTITIES="$ONE_ID" BUILD_NUMBER=7 SPARKLE_PUBLIC_KEY=$PAIR_PUB SPARKLE_PRIVATE_KEY=$PAIR_PRIV APPCAST_BUILD=1
check "exit 1" test $STATUS -ne 0
check "message" contains "$OUTPUT" "build 7 as sparkle:version"
check "no appcast" test ! -e "$CHECKOUT/build/release/appcast.xml"

TEST="an appcast that asks for a newer macOS than the app's is not kept"
new_checkout appcastminos
ARGS="--release" run CODESIGN_IDENTITIES="$ONE_ID" BUILD_NUMBER=7 SPARKLE_PUBLIC_KEY=$PAIR_PUB SPARKLE_PRIVATE_KEY=$PAIR_PRIV APPCAST_MINOS=999.0
check "exit 1" test $STATUS -ne 0
check "message" contains "$OUTPUT" "requires macOS 999.0, not the app's minimum 15.0"
check "no appcast" test ! -e "$CHECKOUT/build/release/appcast.xml"

TEST="a release build always compiles; no prebuilt binary is packaged"
new_checkout compiles
print '#!/bin/sh\necho stale' > "$ROOT/stale-binary"
ARGS="--release" run $RELEASE_ENV EASYMOVE_PREBUILT_BINARY="$ROOT/stale-binary"
check "exit 0" test $STATUS -eq 0
check "swift build ran with the committed lockfile" contains "$(<$CALLS)" "swift build -c release --arch arm64 --force-resolved-versions --product EasyMove"
check "packaged the compiled binary" cmp -s "$STUBS/bin dir/EasyMove" "$CHECKOUT/build/EasyMove.app/Contents/MacOS/EasyMove"

TEST="a release build refuses a checkout with uncommitted changes"
new_checkout dirty
print -l calls.log build/ > "$CHECKOUT/.gitignore"
(cd "$CHECKOUT" && git init -q && git add -A && git -c user.name=t -c user.email=t@t commit -qm 1)
ARGS="--release" run $RELEASE_ENV
check "clean checkout builds" test $STATUS -eq 0
print "// edit" >> "$CHECKOUT/Info.plist"
ARGS="--release" run $RELEASE_ENV
check "modified file: exit 1" test $STATUS -ne 0
check "modified file: message" contains "$OUTPUT" "need a clean checkout"
git -C "$CHECKOUT" checkout -q Info.plist
print "let x = 1" > "$CHECKOUT/Extra.swift"
ARGS="--release" run $RELEASE_ENV
check "untracked file: exit 1" test $STATUS -ne 0
check "untracked file: message" contains "$OUTPUT" "need a clean checkout"
rm "$CHECKOUT/Extra.swift"
print "Extra.swift" >> "$CHECKOUT/.git/info/exclude"
print '"x" = "y";' > "$CHECKOUT/Resources/de.lproj/Extra.strings"
print "Extra.strings" >> "$CHECKOUT/.git/info/exclude"
ARGS="--release" run $RELEASE_ENV
check "ignored file in Resources: exit 1" test $STATUS -ne 0
check "ignored file in Resources: message" contains "$OUTPUT" "need a clean checkout"
rm "$CHECKOUT/Resources/de.lproj/Extra.strings"
mkdir -p "$CHECKOUT/Sources/EasyMove"; print "let x = 1" > "$CHECKOUT/Sources/EasyMove/Extra.swift"
ARGS="--release" run $RELEASE_ENV
check "ignored file in Sources: exit 1" test $STATUS -ne 0
rm -r "$CHECKOUT/Sources"
ARGS="--release" run $RELEASE_ENV
check "clean again builds" test $STATUS -eq 0
print '{ "pins" : [ ], "version" : 3 }' > "$CHECKOUT/Package.resolved"
git -C "$CHECKOUT" add Package.resolved; git -C "$CHECKOUT" -c user.name=t -c user.email=t@t commit -qm lockfile
ARGS="--release" run $RELEASE_ENV SWIFT_STUB_RESOLVE=1
check "rewritten lockfile: exit 1" test $STATUS -ne 0
check "rewritten lockfile: message" contains "$OUTPUT" "changed Package.resolved"
git -C "$CHECKOUT" checkout -q Package.resolved
git -C "$CHECKOUT" config status.showUntrackedFiles no
mkdir -p "$CHECKOUT/Sources/EasyMove"; print "let x = 1" > "$CHECKOUT/Sources/EasyMove/Extra.swift"
ARGS="--release" run $RELEASE_ENV
check "untracked file hidden by status.showUntrackedFiles=no: exit 1" test $STATUS -ne 0
rm -r "$CHECKOUT/Sources"; git -C "$CHECKOUT" config --unset status.showUntrackedFiles
DEP=$CHECKOUT/.build/checkouts/EasyKit
print .build/ >> "$CHECKOUT/.gitignore"; git -C "$CHECKOUT" add .gitignore
mkdir -p "$DEP"; git -C "$DEP" init -q; print "let k = 1" > "$DEP/Kit.swift"
git -C "$DEP" add -A; git -C "$DEP" -c user.name=t -c user.email=t@t commit -qm kit
print -r -- "{ \"pins\" : [ { \"identity\" : \"easykit\", \"state\" : { \"revision\" : \"$(git -C "$DEP" rev-parse HEAD)\", \"version\" : \"1.0.0\" } } ], \"version\" : 3 }" > "$CHECKOUT/Package.resolved"
git -C "$CHECKOUT" add Package.resolved; git -C "$CHECKOUT" -c user.name=t -c user.email=t@t commit -qm pins
ARGS="--release" run $RELEASE_ENV
check "pinned, clean dependency checkout: exit 0" test $STATUS -eq 0
print "let k = 2" > "$DEP/Kit.swift"
ARGS="--release" run $RELEASE_ENV
check "edited dependency checkout: exit 1" test $STATUS -ne 0
check "edited dependency checkout: message" contains "$OUTPUT" "EasyKit has local changes"
git -C "$DEP" checkout -q Kit.swift; print "let x = 1" > "$DEP/New.swift"
ARGS="--release" run $RELEASE_ENV
check "untracked file in a dependency checkout: exit 1" test $STATUS -ne 0
rm "$DEP/New.swift"
print "Local.swift" >> "$DEP/.git/info/exclude"; print "let y = 1" > "$DEP/Local.swift"
ARGS="--release" run $RELEASE_ENV
check "ignored file in a dependency checkout: exit 1" test $STATUS -ne 0
rm "$DEP/Local.swift"
mv "$DEP" "$ROOT/elsewhere-kit"; ln -s "$ROOT/elsewhere-kit" "$DEP"
ARGS="--release" run $RELEASE_ENV
check "symlinked dependency checkout: exit 1" test $STATUS -ne 0
check "symlinked dependency checkout: message" contains "$OUTPUT" "is not a plain folder"
ARGS="--release" run $RELEASE_ENV SWIFTPM_BUILD_DIR="$ROOT/elsewhere-build"
check "release with another SwiftPM build folder: exit 1" test $STATUS -ne 0
check "release with another SwiftPM build folder: message" contains "$OUTPUT" "unset SWIFTPM_BUILD_DIR"
rm "$DEP"; mv "$ROOT/elsewhere-kit" "$DEP"
for flag in --assume-unchanged --skip-worktree; do
    git -C "$DEP" update-index $flag Kit.swift; print "let k = 3" > "$DEP/Kit.swift"
    ARGS="--release" run $RELEASE_ENV
    check "dependency edit hidden by $flag: exit 1" test $STATUS -ne 0
    check "dependency edit hidden by $flag: message" contains "$OUTPUT" "hidden by assume-unchanged or skip-worktree"
    git -C "$DEP" update-index ${flag/--/--no-} Kit.swift; git -C "$DEP" checkout -q Kit.swift
done
git -C "$DEP" -c user.name=t -c user.email=t@t commit -q --allow-empty -m moved
ARGS="--release" run $RELEASE_ENV
check "dependency checkout at another revision: exit 1" test $STATUS -ne 0
check "dependency checkout at another revision: message" contains "$OUTPUT" "not a revision Package.resolved pins"
rm -rf "$CHECKOUT/.build/checkouts"
for flag in --assume-unchanged --skip-worktree; do
    git -C "$CHECKOUT" update-index $flag Info.plist
    ARGS="--release" run $RELEASE_ENV
    check "$flag file: exit 1" test $STATUS -ne 0
    check "$flag file: message" contains "$OUTPUT" "assume-unchanged or skip-worktree"
    git -C "$CHECKOUT" update-index ${flag/--/--no-} Info.plist
done
ARGS="" run CODESIGN_IDENTITIES="$DEV"
check "dev builds don't care" test $STATUS -eq 0

TEST="the key check runs after the build, when Sparkle's tools exist"
new_checkout keyorder
ARGS="--release" run CODESIGN_IDENTITIES="$ONE_ID" BUILD_NUMBER=7 SPARKLE_PUBLIC_KEY=$PAIR_PUB SPARKLE_PRIVATE_KEY=$PAIR_PRIV
check "exit 0" test $STATUS -eq 0
check "sign_update ran" contains "$(<$CALLS)" "sign_update --ed-key-file - -p"
check "not before the build" test -z "$(grep 'sign_update before the build' "$CALLS")"

TEST="dev build on a Mac with only a Developer ID signs with it"
new_checkout devonlyid
ARGS="" run CODESIGN_IDENTITIES='  1) 2222 "Developer ID Application: Test Person (BBBBBBBBBB)"' BUILD_NUMBER=3
check "exit 0" test $STATUS -eq 0
check "Developer ID used" contains "$(<$CALLS)" "--sign Developer ID Application: Test Person (BBBBBBBBBB)"
check "not ad hoc" test -z "$(grep -- '--sign - ' "$CALLS")"
new_checkout devboth
ARGS="" run CODESIGN_IDENTITIES="$ONE_ID" BUILD_NUMBER=3
check "Apple Development preferred" contains "$(<$CALLS)" "--sign Apple Development: Test Person (AAAAAAAAAA)"

TEST="no private key: no appcast, warning"
new_checkout noappcast
ARGS="--release" run $RELEASE_ENV
check "exit 0" test $STATUS -eq 0
check "no appcast" test ! -e "$CHECKOUT/build/release/appcast.xml"
check "warning" contains "$OUTPUT" "SPARKLE_PRIVATE_KEY is not set"

TEST="--install is refused for release builds"
new_checkout install
ARGS="--release --install" run $RELEASE_ENV
check "exit 1" test $STATUS -ne 0
check "nothing built" test ! -e "$CHECKOUT/build"

TEST="EasyKit's real embed-sparkle.sh at build.sh's default path, real Sparkle, real codesign (ad hoc)"
# Needs `swift build` first (CI order), which fetches EasyKit and Sparkle into .build.
EMBED=$REPO/.build/checkouts/EasyKit/Scripts/embed-sparkle.sh
FW=$REPO/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework
check "EasyKit's embed-sparkle.sh is where build.sh looks" test -x "$EMBED"
check "Sparkle's framework artifact exists" test -d "$FW"
new_checkout realembed
mkdir -p "$CHECKOUT/.build/checkouts/EasyKit/Scripts"; cp "$EMBED" "$CHECKOUT/.build/checkouts/EasyKit/Scripts/"
# embed-sparkle.sh adds an rpath with install_name_tool, so the stand-in binary must be a real Mach-O here.
cp "$STUBS/bin dir/EasyMove" "$STUBS/stand-in"
print 'int main(void) { return 0; }' | clang -x c -arch arm64 -Wl,-headerpad_max_install_names -o "$STUBS/bin dir/EasyMove" -
# SwiftPM puts Sparkle.framework next to the binary; build.sh's default must find it there.
ditto "$FW" "$STUBS/bin dir/Sparkle.framework"
ARGS="" run CODESIGN_IDENTITIES="" BUILD_NUMBER=1 EMBED_SPARKLE="" CODESIGN="" SPARKLE_FRAMEWORK=""
APPDIR=$CHECKOUT/build/EasyMove.app
check "exit 0" test $STATUS -eq 0
check "Sparkle.framework embedded" test -d "$APPDIR/Contents/Frameworks/Sparkle.framework"
check "bundle verifies deep and strict" codesign --verify --deep --strict "$APPDIR"
for nested in Versions/B/XPCServices/Installer.xpc Versions/B/XPCServices/Downloader.xpc Versions/B/Autoupdate Versions/B/Updater.app; do
    check "signed: $nested" codesign --verify --strict "$APPDIR/Contents/Frameworks/Sparkle.framework/$nested"
done
cp "$STUBS/stand-in" "$STUBS/bin dir/EasyMove"
rm -rf "$STUBS/bin dir/Sparkle.framework"

TEST="Sparkle's real generate_appcast writes an appcast check-appcast.sh accepts"
SPARKLE_TOOLS=$REPO/.build/artifacts/sparkle/Sparkle/bin
check "Sparkle's tools exist" test -x "$SPARKLE_TOOLS/generate_appcast"
new_checkout realappcast
ARGS="--release" run CODESIGN_IDENTITIES="$ONE_ID" BUILD_NUMBER=7 SPARKLE_PUBLIC_KEY=$PAIR_PUB SPARKLE_PRIVATE_KEY=$PAIR_PRIV SPARKLE_BIN="$SPARKLE_TOOLS"
check "exit 0" test $STATUS -eq 0
check "appcast written" test -s "$CHECKOUT/build/release/appcast.xml"
check "appcast names build 7" grep -q '<sparkle:version>7</sparkle:version>' "$CHECKOUT/build/release/appcast.xml"

print "build.sh tests: $PASSED passed, $FAILED failed"
(( FAILED == 0 ))
