#!/bin/zsh
# Builds build/EasyMove.app (Apple Silicon).
#
#   ./build.sh                 development build, signed with your Apple Development identity if you have one
#   ./build.sh --install       the same, then installs and launches /Applications/EasyMove.app
#   ./build.sh --release       Developer ID build: hardened runtime, timestamp, notarization, zip
#       --require-notarization fail instead of skipping notarization when no credentials are set (CI)
#
# Release environment:
#   DEVELOPER_ID          exact "Developer ID Application: …" identity; needed when the keychain has several
#   SPARKLE_PUBLIC_KEY    EdDSA public key for SUPublicEDKey (or commit it to sparkle_public_key or sparkle_public_key.txt)
#   SPARKLE_PRIVATE_KEY   EdDSA private key (base64); signs the zip into build/release/appcast.xml.
#                         Without it the appcast is skipped with a warning (publish-release.sh then refuses).
#   SPARKLE_FEED_URL      https appcast URL (default: the GitHub latest-release appcast.xml)
#   NOTARY_PROFILE        a `notarytool store-credentials` keychain profile, or instead:
#   NOTARY_KEY, NOTARY_KEY_ID, NOTARY_ISSUER   App Store Connect API key (.p8 path, key ID, issuer ID)
#   BUILD_NUMBER          overrides CFBundleVersion (default: the commit count)
#
# Local update tests (development builds only): SPARKLE_FEED_URL and SPARKLE_PUBLIC_KEY turn updates on,
# ALLOW_LOCAL_FEED=1 allows an http feed on 127.0.0.1 or localhost, VERSION_OVERRIDE replaces VERSION.
# Test hooks: CODESIGN_IDENTITIES (replaces `security find-identity` output), SPARKLE_FRAMEWORK, SPARKLE_BIN (Sparkle's tools), EMBED_SPARKLE, CODESIGN,
# NOTARYTOOL, STAPLER, SPCTL (replace those tools).
set -euo pipefail
cd "${0:A:h}"

die() { print -u2 "build.sh: $*"; exit 1; }

MODE=dev INSTALL=0 REQUIRE_NOTARIZATION=0
for arg in "$@"; do
    case $arg in
        --install) INSTALL=1 ;;
        --release) MODE=release ;;
        --require-notarization) REQUIRE_NOTARIZATION=1 ;;
        *) die "unknown option $arg" ;;
    esac
done
[[ $MODE == release && $INSTALL == 1 ]] && die "--install is for development builds"
[[ $MODE == dev && $REQUIRE_NOTARIZATION == 1 ]] && die "--require-notarization needs --release"
# A release run removes the previous release output first, so a run that fails any later check never leaves an
# older zip and appcast behind for publish-release.sh.
[[ $MODE == release ]] && rm -rf build/release
# The tag workflow publishes appcast.xml, so it must not get past here without the key that signs it.
[[ $REQUIRE_NOTARIZATION == 1 && -z ${SPARKLE_PRIVATE_KEY:-} ]] \
    && die "--require-notarization (the release workflow) needs SPARKLE_PRIVATE_KEY for appcast.xml"

# --- Version -----------------------------------------------------------------
# Only the trailing newline is dropped; anything else must already be MAJOR.MINOR.PATCH.
VERSION=$(<VERSION)
[[ -n ${VERSION_OVERRIDE:-} ]] && VERSION=$VERSION_OVERRIDE
[[ $MODE == release && -n ${VERSION_OVERRIDE:-} ]] && die "VERSION_OVERRIDE is for local tests, not --release"
[[ $VERSION =~ '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$' ]] || die "VERSION must be MAJOR.MINOR.PATCH, got '$VERSION'"
if [[ -n ${BUILD_NUMBER:-} ]]; then
    BUILD=$BUILD_NUMBER
else
    BUILD=$(git rev-list --count HEAD 2>/dev/null) || die "no git history for the build number; set BUILD_NUMBER"
fi
[[ $BUILD =~ '^[0-9]+$' ]] || die "build number must be a whole number, got '$BUILD'"
# A release ships what the stamped commit holds: no uncommitted or untracked files anywhere, and not
# even ignored ones in what goes into the app (SwiftPM compiles every file under Sources).
SHIPPED=(Package.swift Package.resolved Sources Resources Info.plist VERSION LICENSE THIRD_PARTY_NOTICES.md)
if [[ $MODE == release ]] && git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    # --untracked-files=all overrides a status.showUntrackedFiles=no setting.
    [[ -z $(git status --porcelain --untracked-files=all) \
       && -z $(git status --porcelain --untracked-files=all --ignored -- $SHIPPED) ]] \
        || die "release builds need a clean checkout; commit or remove what git status --ignored lists"
    # git status doesn't see edits to files marked assume-unchanged (lowercase tag) or skip-worktree (S).
    [[ -z $(git ls-files -v | grep '^[a-zS] ' || true) ]] \
        || die "release builds need a clean checkout; clear the assume-unchanged or skip-worktree flags git ls-files -v shows"
fi

# --- Tools (one path each when overridden, so paths with spaces work) -----------
tool() { if [[ -n ${(P)1:-} ]]; then reply=("${(P)1}"); else reply=("${@:2}"); fi }
tool CODESIGN codesign;            CODESIGN_CMD=("${reply[@]}")
tool NOTARYTOOL xcrun notarytool;  NOTARYTOOL_CMD=("${reply[@]}")
tool STAPLER xcrun stapler;        STAPLER_CMD=("${reply[@]}")
tool SPCTL spctl;                  SPCTL_CMD=("${reply[@]}")
tool EMBED_SPARKLE .build/checkouts/EasyKit/Scripts/embed-sparkle.sh; EMBED_SPARKLE_CMD=("${reply[@]}")
SPARKLE_BIN=${SPARKLE_BIN:-.build/artifacts/sparkle/Sparkle/bin}

# --- Signing identity ---------------------------------------------------------
identities() { print -r -- "${CODESIGN_IDENTITIES-$(security find-identity -v -p codesigning)}"; }

# Release builds never take "the first match": the identity is named, or it is the only Developer ID one.
release_identity() {
    local -a ids
    ids=("${(@f)$(identities | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p')}")
    ids=(${ids:#})
    if [[ -n ${DEVELOPER_ID:-} ]]; then
        (( ${ids[(Ie)$DEVELOPER_ID]} )) || die "DEVELOPER_ID '$DEVELOPER_ID' is not a valid signing identity here"
        print -r -- "$DEVELOPER_ID"
    elif (( ${#ids} == 1 )); then
        print -r -- "${ids[1]}"
    elif (( ${#ids} == 0 )); then
        die "no Developer ID Application identity found"
    else
        die "several Developer ID Application identities; set DEVELOPER_ID to one of: ${(j:, :)ids}"
    fi
}

# Development builds: a real identity keeps the Accessibility grant across rebuilds; ad-hoc loses it every time.
dev_identity() {
    # Apple Development first; a Mac with only a Developer ID signs with that rather than ad hoc.
    local all=$(identities)
    local id=$(print -r -- "$all" | sed -n 's/.*"\(Apple Development: [^"]*\)".*/\1/p' | head -1)
    [[ -n $id ]] || id=$(print -r -- "$all" | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -1)
    print -r -- "$id"
}

# --- Updates (Sparkle) -----------------------------------------------------------
# EasyUpdater starts Sparkle only with both SUFeedURL and SUPublicEDKey, and only for an https feed
# (or http on loopback). Development builds have neither unless a local update test sets them.
DEFAULT_FEED=https://github.com/S4kr0s/EasyMove/releases/latest/download/appcast.xml
PUBLIC_KEY=${SPARKLE_PUBLIC_KEY:-}
FEED=${SPARKLE_FEED_URL:-}
if [[ $MODE == release ]]; then
    IDENTITY=$(release_identity)
    # EasyKit's name for the committed key is sparkle_public_key; the release plan calls it sparkle_public_key.txt.
    for keyfile in sparkle_public_key sparkle_public_key.txt; do
        [[ -z $PUBLIC_KEY && -f $keyfile ]] && PUBLIC_KEY=$(tr -d ' \n' < $keyfile)
    done
    [[ -n $PUBLIC_KEY ]] || die "release builds need the Sparkle public key: set SPARKLE_PUBLIC_KEY or commit sparkle_public_key (or sparkle_public_key.txt)"
    FEED=${FEED:-$DEFAULT_FEED}
    [[ $FEED =~ '^https://[A-Za-z0-9][A-Za-z0-9.-]*(:[0-9]+)?(/|$)' ]] || die "release builds need an https feed, got '$FEED'"
    [[ ${ALLOW_LOCAL_FEED:-0} == 0 ]] || die "ALLOW_LOCAL_FEED is for local tests, not --release"
else
    IDENTITY=$(dev_identity)
    if [[ -n $FEED || -n $PUBLIC_KEY ]]; then
        [[ -n $FEED && -n $PUBLIC_KEY ]] || die "a local update test needs both SPARKLE_FEED_URL and SPARKLE_PUBLIC_KEY"
        [[ $FEED == https://* || ( ${ALLOW_LOCAL_FEED:-0} == 1 && $FEED =~ '^http://(127\.0\.0\.1|localhost)(:[0-9]+)?/' ) ]] \
            || die "the feed must be https, or http on 127.0.0.1/localhost with ALLOW_LOCAL_FEED=1, got '$FEED'"
    fi
fi
if [[ -n $PUBLIC_KEY ]]; then
    [[ $PUBLIC_KEY =~ '^[A-Za-z0-9+/]{43}=$' ]] || die "the Sparkle public key must be 44 characters of base64 (32 bytes), got '$PUBLIC_KEY'"
fi

# --- Compile and assemble ------------------------------------------------------
APP=build/EasyMove.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# Always compiled here, from this checkout, so the stamped commit is the code that ships.
# A release uses exactly the committed Package.resolved; SwiftPM fails instead of resolving anew.
SWIFT_FLAGS=(-c release --arch arm64)
# The dependency check below reads .build/checkouts, so SwiftPM must build there.
[[ $MODE == release && -n ${SWIFTPM_BUILD_DIR:-} ]] && die "unset SWIFTPM_BUILD_DIR: a release builds in .build"
[[ $MODE == release ]] && SWIFT_FLAGS+=(--force-resolved-versions)
swift build $SWIFT_FLAGS --product EasyMove
BIN_DIR=$(swift build $SWIFT_FLAGS --show-bin-path)
if [[ $MODE == release ]] && git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    git diff --quiet -- Package.resolved || die "swift build changed Package.resolved; a release must use the committed one"
    # SwiftPM reuses .build/checkouts when the revision matches, so a local edit there would ship unnoticed.
    PINNED=$(sed -n 's/.*"revision"[[:space:]]*:[[:space:]]*"\([0-9a-f]*\)".*/\1/p' Package.resolved 2>/dev/null || true)
    for dep in .build/checkouts/*(N); do
        # A symlink could point at an edited copy elsewhere; SwiftPM never creates one here.
        [[ -d $dep && ! -L $dep ]] || die "$dep is not a plain folder; remove .build and build again"
        rev=$(git -C "$dep" rev-parse HEAD 2>/dev/null) || die "$dep is not a git checkout; remove .build and build again"
        print -r -- "$PINNED" | grep -qx "$rev" || die "$dep is at $rev, not a revision Package.resolved pins"
        [[ -z $(git -C "$dep" status --porcelain --untracked-files=all --ignored) ]] \
            || die "$dep has local changes; a release must build the pinned dependencies as they are"
        [[ -z $(git -C "$dep" ls-files -v | grep '^[a-zS] ' || true) ]] \
            || die "$dep has local changes hidden by assume-unchanged or skip-worktree; remove .build and build again"
    done
fi
cp "$BIN_DIR/EasyMove" "$APP/Contents/MacOS/EasyMove"
SPARKLE_FRAMEWORK=${SPARKLE_FRAMEWORK:-${BIN_DIR:-}/Sparkle.framework}
# Fail before signing when the private key would sign an appcast the app's SUPublicEDKey rejects. It runs
# right after `swift build`, which fetches Sparkle's tools on a clean checkout:
# Sparkle's sign_update signs a probe (it reads every Sparkle key format) and the signature must verify
# against the public key. The key goes on stdin and the probe lives in a private temp folder.
if [[ $MODE == release && -n ${SPARKLE_PRIVATE_KEY:-} ]]; then
    PROBE_DIR=$(mktemp -d)
    print -r -- "EasyMove signing key check" > "$PROBE_DIR/probe"
    PROBE_SIG=$(print -r -- "$SPARKLE_PRIVATE_KEY" | "$SPARKLE_BIN/sign_update" --ed-key-file - -p "$PROBE_DIR/probe" 2>/dev/null) \
        || { rm -rf "$PROBE_DIR" "$APP"; die "SPARKLE_PRIVATE_KEY is not a Sparkle EdDSA private key"; }
    swift scripts/verify-ed25519.swift "$PUBLIC_KEY" "$PROBE_DIR/probe" "$PROBE_SIG" 2>/dev/null \
        || { rm -rf "$PROBE_DIR" "$APP"; die "SPARKLE_PRIVATE_KEY does not belong to the public key '$PUBLIC_KEY'; installed copies would reject the update"; }
    rm -rf "$PROBE_DIR"
fi

cp -R Resources/*.lproj Resources/AppIcon.icns LICENSE "$APP/Contents/Resources/"
# Per language, so About → Acknowledgements follows the UI language (Bundle looks in the top level first).
cp THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/en.lproj/"

PLIST=$APP/Contents/Info.plist
cp Info.plist "$PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" -c "Set :CFBundleVersion $BUILD" "$PLIST"
# The source commit, so publish-release.sh can prove the zip was built from the tag it publishes.
COMMIT=$(git rev-parse HEAD 2>/dev/null || true)
[[ -n $COMMIT ]] && /usr/libexec/PlistBuddy -c "Add :EasyMoveSourceCommit string $COMMIT" "$PLIST"
if [[ -n $FEED ]]; then
    /usr/libexec/PlistBuddy -c "Add :SUFeedURL string $FEED" -c "Add :SUPublicEDKey string $PUBLIC_KEY" "$PLIST"
fi
if [[ ${ALLOW_LOCAL_FEED:-0} == 1 ]]; then
    /usr/libexec/PlistBuddy -c "Add :NSAppTransportSecurity dict" \
        -c "Add :NSAppTransportSecurity:NSAllowsLocalNetworking bool true" "$PLIST"
fi

# --- Sign: Sparkle inside out (XPC services, Autoupdate, Updater.app, framework), then the app ---
# embed-sparkle.sh copies Sparkle.framework into Contents/Frameworks and adds the rpath once.
if [[ $MODE == release ]]; then
    "${EMBED_SPARKLE_CMD[@]}" "$APP" --sign "$IDENTITY" --timestamp --framework "$SPARKLE_FRAMEWORK"
    "${CODESIGN_CMD[@]}" --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
    "${CODESIGN_CMD[@]}" --verify --deep --strict --verbose=2 "$APP"
else
    "${EMBED_SPARKLE_CMD[@]}" "$APP" --sign "${IDENTITY:--}" --framework "$SPARKLE_FRAMEWORK"
    "${CODESIGN_CMD[@]}" --force --options runtime --sign "${IDENTITY:--}" "$APP"
fi
echo "Built $APP $VERSION ($BUILD), signed with: ${IDENTITY:-ad-hoc}"

if [[ $MODE == dev ]]; then
    if (( INSTALL )); then
        pkill -x EasyMove || true
        rm -rf /Applications/EasyMove.app
        cp -R "$APP" /Applications/
        open /Applications/EasyMove.app
        echo "Installed and launched /Applications/EasyMove.app"
    fi
    exit 0
fi

# --- Notarize, staple, package ---------------------------------------------------
OUT=build/release
mkdir -p "$OUT"
ZIP=$OUT/EasyMove-$VERSION.zip

notary_auth=()
if [[ -n ${NOTARY_PROFILE:-} ]]; then
    notary_auth=(--keychain-profile "$NOTARY_PROFILE")
elif [[ -n ${NOTARY_KEY:-} && -n ${NOTARY_KEY_ID:-} && -n ${NOTARY_ISSUER:-} ]]; then
    notary_auth=(--key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER")
fi

if (( ${#notary_auth} )); then
    SUBMISSION=$OUT/notary-submission.zip
    ditto -c -k --sequesterRsrc --keepParent "$APP" "$SUBMISSION"
    RESULT=$OUT/notary-result.json
    "${NOTARYTOOL_CMD[@]}" submit "$SUBMISSION" "${notary_auth[@]}" --wait --timeout 30m --output-format json > "$RESULT" \
        || die "notarytool submit failed: $(cat "$RESULT" 2>/dev/null)"
    STATUS=$(plutil -extract status raw -o - "$RESULT" 2>/dev/null || true)
    if [[ $STATUS != Accepted ]]; then
        ID=$(plutil -extract id raw -o - "$RESULT" 2>/dev/null || true)
        [[ -n $ID ]] && "${NOTARYTOOL_CMD[@]}" log "$ID" "${notary_auth[@]}" >&2 || true
        die "notarization status '${STATUS:-unknown}', expected Accepted"
    fi
    rm -f "$SUBMISSION"
    "${STAPLER_CMD[@]}" staple "$APP" || die "stapling failed"
    "${STAPLER_CMD[@]}" validate "$APP" || die "stapled ticket does not validate"
    "${SPCTL_CMD[@]}" --assess --type execute --verbose=2 "$APP" || die "Gatekeeper rejects the notarized app"
    NOTARIZED=yes
else
    (( REQUIRE_NOTARIZATION )) && die "notarization required, but neither NOTARY_PROFILE nor NOTARY_KEY/NOTARY_KEY_ID/NOTARY_ISSUER is set"
    print -u2 "build.sh: WARNING: not notarized (no notary credentials). Gatekeeper will reject this build:"
    "${SPCTL_CMD[@]}" --assess --type execute --verbose=2 "$APP" || true
    NOTARIZED=no
fi

ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"

# --- Appcast: one item for this release, signed with the EdDSA key on stdin (never on disk) ---
APPCAST=$OUT/appcast.xml
if [[ -n ${SPARKLE_PRIVATE_KEY:-} ]]; then
    # generate_appcast reads every archive in the folder, so it gets one that holds only this zip.
    FEED_DIR=$(mktemp -d)
    trap 'rm -rf "$FEED_DIR"' EXIT
    cp "$ZIP" "$FEED_DIR/"
    # Written next to the zip copy and moved into build/release only once it checks out, so a failed or
    # partial run leaves no appcast for publish-release.sh.
    print -r -- "$SPARKLE_PRIVATE_KEY" | "$SPARKLE_BIN/generate_appcast" --ed-key-file - \
        --download-url-prefix "https://github.com/S4kr0s/EasyMove/releases/download/v$VERSION/" \
        --maximum-deltas 0 -o "$FEED_DIR/appcast.xml" "$FEED_DIR" || die "generate_appcast failed"
    scripts/check-appcast.sh "$FEED_DIR/appcast.xml" "$VERSION" "$FEED_DIR/${ZIP:t}" "$PUBLIC_KEY" || die "generate_appcast wrote an unusable appcast"
    mv "$FEED_DIR/appcast.xml" "$APPCAST"
else
    print -u2 "build.sh: WARNING: SPARKLE_PRIVATE_KEY is not set, so there is no appcast.xml"
fi

echo "Release $VERSION ($BUILD): $ZIP (notarized: $NOTARIZED, appcast: $([[ -f $APPCAST ]] && echo yes || echo no))"
