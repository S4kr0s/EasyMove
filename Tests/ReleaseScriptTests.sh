#!/bin/zsh
# Tests scripts/release-check.sh, release-notes.sh and publish-release.sh --dry-run in a temp copy
# whose path has spaces.
#   Tests/ReleaseScriptTests.sh
set -uo pipefail
REPO=${0:A:h:h}
ROOT=$(mktemp -d "${TMPDIR:-/tmp}/easymove release tests.XXXXXX")
trap 'rm -rf "$ROOT"' EXIT
FAILED=0 PASSED=0

new_checkout() {
    CHECKOUT="$ROOT/checkout $1"
    mkdir -p "$CHECKOUT"
    cp -R "$REPO/scripts" "$CHECKOUT/"
    print 2.3.4 > "$CHECKOUT/VERSION"
    cat > "$CHECKOUT/CHANGELOG.md" <<'MD'
# Changelog

## [Unreleased]
- not yet

## [2.3.4] - 2026-12-01

### Fixed
- The thing.

## [2.3.3] - 2026-11-01
- Older.
MD
}
run() { OUTPUT=$(cd "$CHECKOUT" && "$@" 2>&1); STATUS=$? }
check() {
    local what=$1; shift
    if "$@"; then (( PASSED++ )); else (( FAILED++ )); print -u2 "FAIL: $what"; print -u2 -- "$OUTPUT" | sed 's/^/    /' >&2; fi
}
contains() { [[ $1 == *$2* ]] }
# Stand-ins for Gatekeeper: notarized unless a test says otherwise.
STUBS=$ROOT/stubs
mkdir -p "$STUBS"
print -r -- '#!/bin/zsh
exit ${STAPLE_RC:-0}' > "$STUBS/stapler"
print -r -- '#!/bin/zsh
print -u2 -r -- "$@: accepted"
print -u2 -r -- "source=${SPCTL_SOURCE:-Notarized Developer ID}"' > "$STUBS/spctl"
chmod +x "$STUBS"/*
export STAPLER=$STUBS/stapler SPCTL=$STUBS/spctl
# gh stand-in: logs its arguments (and the notes file) to $GH_LOG. `gh api …/releases` prints the
# published release tags listed in $GH_RELEASES (one per line) or fails with GH_API_RC; `gh api
# …/commits/refs/tags/<tag>` resolves the tag in $GITHUB_GIT, the bare repo standing in for github.com.
mkdir -p "$STUBS/ghpath"
print -r -- '#!/bin/zsh
print -r -- "gh $*" >> "$GH_LOG"
if [[ $1 == api ]]; then
    p=${${(M)@:#repos/*}[1]}
    case $p in
        */commits/refs/tags/*) git -C "$GITHUB_GIT" rev-parse -q --verify "refs/tags/${p##*/commits/refs/tags/}^{commit}" || exit 1 ;;
        */releases) [[ -n ${GH_API_RC:-} ]] && exit $GH_API_RC; cat "$GH_RELEASES" 2>/dev/null ;;
        *) exit 1 ;;
    esac
    exit 0
fi
for (( i = 1; i <= $#; i++ )); do [[ ${@[i]} == --notes-file ]] && cat "${@[i+1]}" >> "$GH_LOG"; done
exit ${GH_RC:-0}' > "$STUBS/ghpath/gh"
chmod +x "$STUBS/ghpath/gh"
export PATH="$STUBS/ghpath:$PATH" GH_LOG=$ROOT/gh.log GH_RELEASES=$ROOT/releases.txt GITHUB_GIT=$ROOT/github.git

new_checkout a
run scripts/release-notes.sh 2.3.4
check "notes: only that section" test "$OUTPUT" = $'### Fixed\n- The thing.'
run scripts/release-notes.sh 2.3.3
check "notes: last section" test "$OUTPUT" = "- Older."
cp "$CHECKOUT/CHANGELOG.md" "$ROOT/changelog.bak"
print -r -- $'# Changelog\n\n## [2.3.4]draft\n- Not yet.' > "$CHECKOUT/CHANGELOG.md"
run scripts/release-notes.sh 2.3.4
check "notes: '## [2.3.4]draft' is not 2.3.4's heading" test -z "$OUTPUT"
run scripts/release-check.sh v2.3.4
check "check: refuses a draft heading as the notes" contains "$OUTPUT" "no notes for 2.3.4"
print -r -- $'# Changelog\n\n## [Unreleased]\nUse this form:\n```markdown\n## [2.3.4]\n- Example.\n```\n\n## [2.3.3]\n- Old.' > "$CHECKOUT/CHANGELOG.md"
run scripts/release-notes.sh 2.3.4
check "notes: a heading in a fenced example is not 2.3.4's section" test -z "$OUTPUT"
run scripts/release-check.sh v2.3.4
check "check: refuses notes that are only a fenced example" contains "$OUTPUT" "no notes for 2.3.4"
print -r -- $'# Changelog\n\n## [Unreleased]\n````markdown\n```\n## [2.3.4]\n- Example.\n```\n````\n\n## [2.3.3]\n- Old.' > "$CHECKOUT/CHANGELOG.md"
run scripts/release-notes.sh 2.3.4
check "notes: a heading inside a nested fence is not 2.3.4's section" test -z "$OUTPUT"
print -r -- $'# Changelog\n\n## [Unreleased]\n````markdown\n````~~~\n## [2.3.4]\n- Example.\n````\n\n## [2.3.3]\n- Old.' > "$CHECKOUT/CHANGELOG.md"
run scripts/release-notes.sh 2.3.4
check "notes: backticks followed by tildes don't close a fence" test -z "$OUTPUT"
print -r -- $'# Changelog\n\n## [2.3.4]\n- Run:\n```\nmake\n```\n\n## [2.3.3]\n- Old.' > "$CHECKOUT/CHANGELOG.md"
run scripts/release-notes.sh 2.3.4
check "notes: a closing fence example is kept" test "$OUTPUT" = $'- Run:\n```\nmake\n```'
print -r -- $'# Changelog\n\n## [2.3.4]\n```\nmake\n```\n\n## [2.3.3]\n- Old.' > "$CHECKOUT/CHANGELOG.md"
run scripts/release-notes.sh 2.3.4
check "notes: a section that is only a fence counts" test "$OUTPUT" = $'```\nmake\n```'
print -r -- $'# Changelog\n\n## [2.3.4]\n- Real.\n```\n## [9.9.9]\n```\n- After.\n\n## [2.3.3]\n- Old.' > "$CHECKOUT/CHANGELOG.md"
run scripts/release-notes.sh 2.3.4
check "notes: a fenced heading inside the section stays in it" test "$OUTPUT" = $'- Real.\n```\n## [9.9.9]\n```\n- After.'
print -r -- $'# Changelog\n\n## [Unreleased]\n```\n    ```\n## [2.3.4]\n- Example.\n```\n\n## [2.3.3]\n- Old.' > "$CHECKOUT/CHANGELOG.md"
run scripts/release-notes.sh 2.3.4
check "notes: a fence indented 4 spaces doesn't close a fence" test -z "$OUTPUT"
print -r -- $'# Changelog\n\n<!--\n## [2.3.4]\n- Draft.\n-->\n\n## [2.3.3]\n- Old.' > "$CHECKOUT/CHANGELOG.md"
run scripts/release-notes.sh 2.3.4
check "notes: a heading in an HTML comment is not 2.3.4's section" test -z "$OUTPUT"
print -r -- $'# Changelog\n\n## [2.3.4]\n- Real. <!-- note -->\n<!-- hidden\n```\n-->\n- After.\n\n## [2.3.3]\n- Old.' > "$CHECKOUT/CHANGELOG.md"
run scripts/release-notes.sh 2.3.4
check "notes: a closed comment and a fence inside a comment end nothing" test "$OUTPUT" = $'- Real. <!-- note -->\n<!-- hidden\n```\n-->\n- After.'
print -r -- $'# Changelog\n\n## [2.3.5]\n- Type `<!--` to start a comment.\n\n## [2.3.4]\n- Real.\n\n## [2.3.3]\n- Old.' > "$CHECKOUT/CHANGELOG.md"
run scripts/release-notes.sh 2.3.4
check "notes: an inline <!-- hides no later section" test "$OUTPUT" = "- Real."
print -r -- $'# Changelog\n\n## [2.3.4]\n<!-- TODO: fill in notes later -->\n\n## [2.3.3]\n- Old.' > "$CHECKOUT/CHANGELOG.md"
run scripts/release-notes.sh 2.3.4
check "notes: a section that is only a comment has no notes" test -z "$OUTPUT"
print -r -- $'# Changelog\n\n## [Unreleased]\n~~~markdown\n~~~ ~~~\n## [2.3.4]\n- Example.\n~~~\n\n## [2.3.3]\n- Old.' > "$CHECKOUT/CHANGELOG.md"
run scripts/release-notes.sh 2.3.4
check "notes: '~~~ ~~~' doesn't close a fence" test -z "$OUTPUT"
print -r -- $'# Changelog\n\n## [2.3.4]\n- Real.\n\n ## [2.3.3]\n- Old.' > "$CHECKOUT/CHANGELOG.md"
run scripts/release-notes.sh 2.3.4
check "notes: an indented heading ends the section" test "$OUTPUT" = "- Real."
print -r -- $'# Changelog\n\n  ## [2.3.4] - 2026-01-01\n- Indented.' > "$CHECKOUT/CHANGELOG.md"
run scripts/release-notes.sh 2.3.4
check "notes: an indented version heading counts" test "$OUTPUT" = "- Indented."
print -r -- $'# Changelog\n\n## [2.3.4]\n- Plain.' > "$CHECKOUT/CHANGELOG.md"
run scripts/release-notes.sh 2.3.4
check "notes: a heading without a date counts" test "$OUTPUT" = "- Plain."
cp "$ROOT/changelog.bak" "$CHECKOUT/CHANGELOG.md"
run scripts/release-notes.sh 9.9.9
check "notes: unknown version is empty" test -z "$OUTPUT"

run scripts/release-check.sh v2.3.4
check "check: matching tag passes" test $STATUS -eq 0
run scripts/release-check.sh v2.3.5
check "check: other tag fails" test $STATUS -ne 0
check "check: says what it expected" contains "$OUTPUT" "expected v2.3.4"
run scripts/release-check.sh 2.3.4
check "check: tag without v fails" test $STATUS -ne 0
for bad in "2. 3.4" $'2.3.\n4' "2.3.4 " "02.3.4"; do
    print -rn -- "$bad" > "$CHECKOUT/VERSION"
    run scripts/release-check.sh v2.3.4
    check "check: refuses VERSION '${bad//$'\n'/\\n}' as build.sh does" contains "$OUTPUT" "VERSION must be MAJOR.MINOR.PATCH"
    run scripts/publish-release.sh --dry-run
    check "publish: refuses VERSION '${bad//$'\n'/\\n}'" contains "$OUTPUT" "VERSION must be MAJOR.MINOR.PATCH"
done
print 2.3.5 > "$CHECKOUT/VERSION"
run scripts/release-check.sh v2.3.5
check "check: missing notes fail" test $STATUS -ne 0
check "check: names the problem" contains "$OUTPUT" "no notes for 2.3.5"

new_checkout b
# The tag the release is published for: three commits, so the build number is 3.
G=(git -C "$CHECKOUT" -c user.name=t -c user.email=t@t)
$G init -q && $G add -A && $G commit -qm 1 && $G commit -q --allow-empty -m 2 && $G commit -q --allow-empty -m 3 && $G tag v2.3.4
# GitHub's S4kr0s/EasyMove (a local bare repo standing in for it) holds the same tag, as after the tag push.
# origin is a fork that always holds a matching tag: publish-release must look at GitHub's, not origin's.
git init -q --bare "$ROOT/github.git" && $G push -q "$ROOT/github.git" v2.3.4
git init -q --bare "$ROOT/fork.git" && $G remote add origin "$ROOT/fork.git" && $G push -q origin v2.3.4
# A mirror git rewrites github.com's URL to, with a matching tag: only GitHub's API may count.
$G config url."$ROOT/fork.git".insteadOf https://github.com/S4kr0s/EasyMove.git
run scripts/publish-release.sh --dryrun
check "publish: an unknown option is refused, not a live publish" test $STATUS -eq 2
check "publish: names the option" contains "$OUTPUT" "unknown option '--dryrun'"
run env -u GITHUB_ACTIONS -u GITHUB_WORKFLOW_REF scripts/publish-release.sh
check "publish: a live publish outside Actions is refused" test $STATUS -eq 1
check "publish: says to publish through the workflow" contains "$OUTPUT" "only from the release workflow"
run env GITHUB_ACTIONS=true GITHUB_WORKFLOW_REF=S4kr0s/EasyMove/.github/workflows/ci.yml@refs/heads/main scripts/publish-release.sh
check "publish: a live publish from another workflow is refused" contains "$OUTPUT" "only from the release workflow"
run env GITHUB_ACTIONS=true GITHUB_WORKFLOW_REF=S4kr0s/EasyMove/.github/workflows/release.yml@refs/tags/v2.3.4 scripts/publish-release.sh
check "publish: release.yml gets past the workflow check" contains "$OUTPUT" "EasyMove-2.3.4.zip is missing"
run scripts/publish-release.sh --dry-run
check "publish: refuses without build output" test $STATUS -ne 0
check "publish: names the missing file" contains "$OUTPUT" "EasyMove-2.3.4.zip is missing"
mkdir -p "$CHECKOUT/build/release"
REL=$CHECKOUT/build/release
: > "$REL/EasyMove-2.3.4.zip"
run scripts/publish-release.sh --dry-run
check "publish: refuses without appcast" contains "$OUTPUT" "appcast.xml is missing"
: > "$REL/appcast.xml"
run scripts/publish-release.sh --dry-run
check "publish: refuses an empty appcast" test $STATUS -ne 0

# A real zip of an app carrying a throwaway SUPublicEDKey, and real Ed25519 signatures over it.
# Ed25519 through CryptoKit, compiled once (CI's OpenSSL 1.1.1 can't sign Ed25519).
ED25519=$ROOT/ed25519
swiftc -O "$REPO/Tests/Support/ed25519.swift" -o "$ED25519" || { print -u2 "cannot build the Ed25519 helper"; exit 1; }
KEY_PRIV=$("$ED25519" new) OTHER_PRIV=$("$ED25519" new)
KEY=$("$ED25519" public "$KEY_PRIV")
mkdir -p "$ROOT/app/EasyMove.app/Contents"
plutil -create xml1 "$ROOT/app/EasyMove.app/Contents/Info.plist"
plutil -insert SUPublicEDKey -string "$KEY" "$ROOT/app/EasyMove.app/Contents/Info.plist"
plutil -insert CFBundleVersion -string 3 "$ROOT/app/EasyMove.app/Contents/Info.plist"
plutil -insert EasyMoveSourceCommit -string "$($G rev-parse HEAD)" "$ROOT/app/EasyMove.app/Contents/Info.plist"
plutil -insert SUFeedURL -string https://github.com/S4kr0s/EasyMove/releases/latest/download/appcast.xml "$ROOT/app/EasyMove.app/Contents/Info.plist"
plutil -insert CFBundleShortVersionString -string 2.3.4 "$ROOT/app/EasyMove.app/Contents/Info.plist"
plutil -insert LSMinimumSystemVersion -string 15.0 "$ROOT/app/EasyMove.app/Contents/Info.plist"
rm "$REL/EasyMove-2.3.4.zip"
ditto -c -k --keepParent "$ROOT/app/EasyMove.app" "$REL/EasyMove-2.3.4.zip"
SIZE=$(stat -f %z "$REL/EasyMove-2.3.4.zip")
SIG=$("$ED25519" sign "$KEY_PRIV" "$REL/EasyMove-2.3.4.zip")
OTHER_SIG=$("$ED25519" sign "$OTHER_PRIV" "$REL/EasyMove-2.3.4.zip")
NS=http://www.andymatuschak.org/xml-namespaces/sparkle
URL=https://github.com/S4kr0s/EasyMove/releases/download/v2.3.4/EasyMove-2.3.4.zip
feed() { print -r -- "<rss xmlns:sparkle=\"${NSX:-$NS}\"><channel>$1</channel></rss>" > "$REL/appcast.xml" }
item() { print -r -- "<item><sparkle:version>${BUILDNO:-3}</sparkle:version><sparkle:shortVersionString>2.3.4</sparkle:shortVersionString>${EXTRA-<sparkle:minimumSystemVersion>15.0</sparkle:minimumSystemVersion><sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>}<enclosure url=\"${2:-$URL}\" length=\"${3:-$SIZE}\" $1/></item>" }

: > "$REL/EasyMove-2.3.4.zip.empty"
mv "$REL/EasyMove-2.3.4.zip" "$REL/real.zip"; mv "$REL/EasyMove-2.3.4.zip.empty" "$REL/EasyMove-2.3.4.zip"
feed "$(item "sparkle:edSignature=\"$SIG\"")"
run scripts/publish-release.sh --dry-run
check "publish: refuses a zip without the app's public key" contains "$OUTPUT" "no EasyMove.app with SUPublicEDKey"
mv "$REL/real.zip" "$REL/EasyMove-2.3.4.zip"
print -r -- "<rss><channel><item><enclosure url=\"$URL\"" > "$REL/appcast.xml"
run scripts/publish-release.sh --dry-run
check "publish: refuses a partial appcast" contains "$OUTPUT" "not well-formed"
feed "$(item '')"
run scripts/publish-release.sh --dry-run
check "publish: refuses an unsigned appcast" contains "$OUTPUT" "no EdDSA signature"
feed "<!-- sparkle:edSignature=\"$SIG\" -->$(item '')"
run scripts/publish-release.sh --dry-run
check "publish: a signature in a comment doesn't count" contains "$OUTPUT" "no EdDSA signature"
feed "$(item 'sparkle:edSignature=" "')"
run scripts/publish-release.sh --dry-run
check "publish: refuses an empty signature" contains "$OUTPUT" "no EdDSA signature"
NSX=s feed "$(item "sparkle:edSignature=\"$SIG\"")"
run scripts/publish-release.sh --dry-run
check "publish: a signature outside Sparkle's namespace doesn't count" contains "$OUTPUT" "sparkle:edSignature on the enclosure"
feed "$(item "sparkle:edSignature=\"$SIG\"" https://github.com/S4kr0s/EasyMove/releases/download/v2.3.3/EasyMove-2.3.3.zip)"
run scripts/publish-release.sh --dry-run
check "publish: refuses an appcast for another version" contains "$OUTPUT" "exactly one enclosure for EasyMove-2.3.4.zip"
feed "$(item "sparkle:edSignature=\"$SIG\"" "$URL" 12)"
run scripts/publish-release.sh --dry-run
check "publish: refuses a wrong length" contains "$OUTPUT" "not the zip's size"
feed "$(item "sparkle:edSignature=\"$OTHER_SIG\"")"
run scripts/publish-release.sh --dry-run
check "publish: refuses a signature from another key" contains "$OUTPUT" "does not verify against SUPublicEDKey"
print -r -- "<rss xmlns:sparkle=\"$NS\"><ignored>$(item "sparkle:edSignature=\"$SIG\"")</ignored></rss>" > "$REL/appcast.xml"
run scripts/publish-release.sh --dry-run
check "publish: an item outside rss/channel doesn't count" contains "$OUTPUT" "exactly one enclosure"
BUILDNO=1; feed "$(item "sparkle:edSignature=\"$SIG\"")"; unset BUILDNO
run scripts/publish-release.sh --dry-run
check "publish: refuses a build number other than the app's" contains "$OUTPUT" "build 3 as sparkle:version"
EXTRA="<sparkle:minimumSystemVersion>999.0</sparkle:minimumSystemVersion>"; feed "$(item "sparkle:edSignature=\"$SIG\"")"; unset EXTRA
run scripts/publish-release.sh --dry-run
check "publish: refuses an appcast that hides the update from every supported Mac" contains "$OUTPUT" "requires macOS 999.0"
EXTRA="<sparkle:minimumSystemVersion>15.0</sparkle:minimumSystemVersion><sparkle:minimumSystemVersion>999.0</sparkle:minimumSystemVersion>"; feed "$(item "sparkle:edSignature=\"$SIG\"")"; unset EXTRA
run scripts/publish-release.sh --dry-run
check "publish: refuses a second minimumSystemVersion" contains "$OUTPUT" "gives sparkle:minimumSystemVersion more than once"
feed "$(item "sparkle:edSignature=\"$SIG\" sparkle:version=\"1\"")"
run scripts/publish-release.sh --dry-run
check "publish: refuses a version on the enclosure" contains "$OUTPUT" "other than url, length, type and sparkle:edSignature on the enclosure"
feed "$(item "sparkle:edSignature=\"$SIG\"" | sed 's|</item>|<enclosure xmlns="urn:other" xml:lang="de" url="https://example.com/x.zip" length="1"/></item>|')"
run scripts/publish-release.sh --dry-run
check "publish: refuses a second enclosure in another default namespace" contains "$OUTPUT" "exactly one item with one enclosure"
# Sparkle reads "sparkle:version" literally, even with the prefix bound elsewhere and the signature under another prefix.
feed "$(item "xmlns:sparkle=\"urn:other\" xmlns:sp=\"$NS\" sp:edSignature=\"$SIG\" sparkle:version=\"1\"")"
run scripts/publish-release.sh --dry-run
check "publish: refuses a rebound sparkle:version on the enclosure" contains "$OUTPUT" "on the enclosure"
feed "$(print -r -- "$(item "sparkle:edSignature=\"$SIG\"")" | sed "s|<sparkle:version>3</sparkle:version>|<sp:version xmlns:sp=\"$NS\">3</sp:version><sparkle:version xmlns:sparkle=\"urn:other\">1</sparkle:version>|")"
run scripts/publish-release.sh --dry-run
check "publish: refuses a rebound sparkle:version element" test $STATUS -ne 0
EXTRA="<sparkle:maximumSystemVersion>15.0</sparkle:maximumSystemVersion>"; feed "$(item "sparkle:edSignature=\"$SIG\"")"; unset EXTRA
run scripts/publish-release.sh --dry-run
check "publish: refuses another Sparkle condition" contains "$OUTPUT" "a Sparkle condition other than"
feed "$(item "sparkle:edSignature=\"$SIG\"" | sed 's|</item>|<x:extra/></item>|')"
run scripts/publish-release.sh --dry-run
check "publish: refuses an undeclared prefix" contains "$OUTPUT" "namespace errors"
feed "$(item "sparkle:edSignature=\"$SIG\"" | sed 's|</item>|\&m;</item>|')"
sed -i '' "1s|^|<!DOCTYPE rss [<!ENTITY m \"<sparkle:maximumSystemVersion xmlns:sparkle='$NS'>14.0</sparkle:maximumSystemVersion>\">]>|" "$REL/appcast.xml"
run scripts/publish-release.sh --dry-run
check "publish: refuses an entity that adds elements" contains "$OUTPUT" "DOCTYPE or entity"
iconv -f UTF-8 -t UTF-16 "$REL/appcast.xml" > "$ROOT/utf16.xml" && mv "$ROOT/utf16.xml" "$REL/appcast.xml"
run scripts/publish-release.sh --dry-run
check "publish: refuses a UTF-16 appcast" contains "$OUTPUT" "must be UTF-8"
feed "$(item "sparkle:edSignature=\"$SIG\"" | sed 's|</item>|<?description x?></item>|')"
run scripts/publish-release.sh --dry-run
check "publish: refuses a processing instruction" contains "$OUTPUT" "processing instructions"
for notes in '<description><![CDATA[<img src="https://example.com/p.png">]]></description>' '<sparkle:releaseNotesLink>https://example.com/n.html</sparkle:releaseNotesLink>' '<sparkle:fullReleaseNotesLink xmlns:sparkle="urn:other">https://example.com/n.html</sparkle:fullReleaseNotesLink>'; do
    EXTRA="<sparkle:minimumSystemVersion>15.0</sparkle:minimumSystemVersion><sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>$notes"; feed "$(item "sparkle:edSignature=\"$SIG\"")"; unset EXTRA
    run scripts/publish-release.sh --dry-run
    check "publish: refuses release notes ${notes[2,30]}" contains "$OUTPUT" "has release notes"
done
EXTRA="<sparkle:hardwareRequirements>x86_64</sparkle:hardwareRequirements>"; feed "$(item "sparkle:edSignature=\"$SIG\"")"; unset EXTRA
run scripts/publish-release.sh --dry-run
check "publish: refuses hardware requirements other than arm64" contains "$OUTPUT" "a Sparkle condition other than"
EXTRA=""; feed "$(item "sparkle:edSignature=\"$SIG\"")"; unset EXTRA
run scripts/publish-release.sh --dry-run
check "publish: an item without minimumSystemVersion is fine" test $STATUS -eq 0
feed "$(item "sparkle:edSignature=\"$SIG\"")"
STAPLE_RC=65 run scripts/publish-release.sh --dry-run
check "publish: refuses a zip without a stapled ticket" contains "$OUTPUT" "no stapled notarization ticket"
SPCTL_SOURCE="Unnotarized Developer ID" run scripts/publish-release.sh --dry-run
check "publish: refuses an unnotarized build" contains "$OUTPUT" "not accept"
check "publish: nothing published when unnotarized" test -z "${(M)OUTPUT:#*gh release create*}"
# Another feed, another commit: rebuild the zip with a changed Info.plist and sign it again.
rezip() {
    rm "$REL/EasyMove-2.3.4.zip"
    ditto -c -k --keepParent "$ROOT/app/EasyMove.app" "$REL/EasyMove-2.3.4.zip"
    SIZE=$(stat -f %z "$REL/EasyMove-2.3.4.zip")
    SIG=$("$ED25519" sign "$KEY_PRIV" "$REL/EasyMove-2.3.4.zip")
    feed "$(item "sparkle:edSignature=\"$SIG\"")"
}
plutil -replace SUFeedURL -string https://updates.example.com/appcast.xml "$ROOT/app/EasyMove.app/Contents/Info.plist"; rezip
run scripts/publish-release.sh --dry-run
check "publish: refuses a build that checks another feed" contains "$OUTPUT" "checks another feed"
plutil -replace SUFeedURL -string https://github.com/S4kr0s/EasyMove/releases/latest/download/appcast.xml "$ROOT/app/EasyMove.app/Contents/Info.plist"
plutil -replace CFBundleVersion -string 4 "$ROOT/app/EasyMove.app/Contents/Info.plist"; BUILDNO=4; rezip; unset BUILDNO
run scripts/publish-release.sh --dry-run
check "publish: refuses a build from another commit" contains "$OUTPUT" "built from another commit"
plutil -replace CFBundleVersion -string 3 "$ROOT/app/EasyMove.app/Contents/Info.plist"
# A sibling commit with the same count and VERSION: only the stamped commit tells them apart.
plutil -replace EasyMoveSourceCommit -string 0123456789abcdef0123456789abcdef01234567 "$ROOT/app/EasyMove.app/Contents/Info.plist"; rezip
run scripts/publish-release.sh --dry-run
check "publish: refuses a build from a sibling commit with the same count" contains "$OUTPUT" "was not built from v2.3.4's commit"
plutil -replace EasyMoveSourceCommit -string "$($G rev-parse HEAD)" "$ROOT/app/EasyMove.app/Contents/Info.plist"; rezip
feed "$(item "sparkle:edSignature=\"$SIG\"")<item><sparkle:version>9</sparkle:version><enclosure url=\"https://example.com/EasyMove-9.zip\" length=\"1\"/></item>"
run scripts/publish-release.sh --dry-run
check "publish: refuses a second, unverified item" contains "$OUTPUT" "exactly one item"
feed "$(item "sparkle:edSignature=\"$SIG\"")"
git -C "$ROOT/github.git" update-ref refs/tags/v2.3.4 "$($G rev-parse HEAD~1)"
run scripts/publish-release.sh --dry-run
check "publish: refuses when GitHub's tag is another commit, even if origin's and a URL-rewrite mirror's match" contains "$OUTPUT" "S4kr0s/EasyMove's v2.3.4 is"
git -C "$ROOT/github.git" update-ref -d refs/tags/v2.3.4
run scripts/publish-release.sh --dry-run
check "publish: refuses when GitHub has no such tag" contains "$OUTPUT" "is 'missing'"
$G tag -f -a -m annotated v2.3.4 >/dev/null; $G push -q -f "$ROOT/github.git" v2.3.4
run scripts/publish-release.sh --dry-run
check "publish: an annotated tag on GitHub matches" test $STATUS -eq 0
$G commit -q --allow-empty -m after-tag
run scripts/publish-release.sh --dry-run
check "publish: refuses when HEAD is not the tag" contains "$OUTPUT" "HEAD is not v2.3.4"
$G reset -q --hard v2.3.4
print -- "- Uncommitted draft." >> "$CHECKOUT/CHANGELOG.md"
run scripts/publish-release.sh --dry-run
check "publish: refuses notes that differ from the tag's" contains "$OUTPUT" "CHANGELOG.md differs from v2.3.4's"
$G checkout -q CHANGELOG.md
# An older release on a branch with more commits: build 3 would go backward from its build 5.
# Only GitHub's tags count, so the older release is pushed there and not tagged here.
SIDE=$($G commit-tree -p HEAD -m side1 'HEAD^{tree}'); SIDE=$($G commit-tree -p $SIDE -m side2 'HEAD^{tree}')
git -C "$ROOT/github.git" fetch -q "$CHECKOUT" "$SIDE" && git -C "$ROOT/github.git" update-ref refs/tags/v2.3.3 $SIDE
run scripts/publish-release.sh --dry-run
check "publish: a tag that was never released doesn't count" test -z "${(M)OUTPUT:#*is not above*}"
print v2.3.3 > "$GH_RELEASES"
run scripts/publish-release.sh --dry-run
check "publish: refuses a build number below an earlier release's on GitHub" contains "$OUTPUT" "build 3 is not above v2.3.3's build 5"
GH_API_RC=1 run scripts/publish-release.sh --dry-run
check "publish: refuses when GitHub's releases can't be listed" contains "$OUTPUT" "cannot list S4kr0s/EasyMove's releases"
: > "$GH_RELEASES"
git -C "$ROOT/github.git" update-ref -d refs/tags/v2.3.3
# A release on GitHub whose commit this clone doesn't have (tags not fetched) can't be compared.
ELSEWHERE=$(git -C "$ROOT/github.git" commit-tree 4b825dc642cb6eb9a060e54bf8d69288fbee4904 -m elsewhere)
git -C "$ROOT/github.git" update-ref refs/tags/v2.3.1 $ELSEWHERE
print v2.3.1 > "$GH_RELEASES"
run scripts/publish-release.sh --dry-run
check "publish: refuses when an earlier release's commit is not here" contains "$OUTPUT" "is not in this clone"
git -C "$ROOT/github.git" update-ref -d refs/tags/v2.3.1
: > "$GH_RELEASES"
$G rev-parse HEAD > "$CHECKOUT/.git/shallow"
run scripts/publish-release.sh --dry-run
check "publish: refuses a shallow clone" contains "$OUTPUT" "shallow clone"
rm "$CHECKOUT/.git/shallow"
$G tag v2.3.2 HEAD~1; $G push -q "$ROOT/github.git" v2.3.2
print v2.3.2 > "$GH_RELEASES"
# A v* tag that is no release, on the same commit or a later one, doesn't count.
git -C "$ROOT/github.git" fetch -q "$CHECKOUT" "$SIDE"
git -C "$ROOT/github.git" update-ref refs/tags/vendor-snapshot "$($G rev-parse HEAD)"
git -C "$ROOT/github.git" update-ref refs/tags/v2.4.0-beta $SIDE
run scripts/publish-release.sh --dry-run
check "publish: dry run succeeds" test $STATUS -eq 0
check "publish: v* tags that are no release don't block it" test -z "${(M)OUTPUT:#*is not above*}"
check "publish: goes to github.com/S4kr0s/EasyMove whatever GH_REPO says" contains "$OUTPUT" "--repo github.com/S4kr0s/EasyMove"
check "publish: tag, both assets, verified tag" contains "$OUTPUT" "gh release create v2.3.4 build/release/EasyMove-2.3.4.zip build/release/appcast.xml"
check "publish: --verify-tag" contains "$OUTPUT" "--verify-tag"
check "publish: notes from CHANGELOG" contains "$OUTPUT" "- The thing."
# A live publish from release.yml runs gh (the stand-in), even with GH_HOST and GH_REPO pointing elsewhere.
rm -f "$GH_LOG"
run env GITHUB_ACTIONS=true GITHUB_WORKFLOW_REF=S4kr0s/EasyMove/.github/workflows/release.yml@refs/tags/v2.3.4 GH_HOST=ghe.example.com GH_REPO=someone/fork scripts/publish-release.sh
check "publish (live): exit 0" test $STATUS -eq 0
check "publish (live): gh got the tag, both assets, --verify-tag and the repo" contains "$(<$GH_LOG)" "gh release create v2.3.4 build/release/EasyMove-2.3.4.zip build/release/appcast.xml --title EasyMove 2.3.4 --notes-file"
check "publish (live): --verify-tag --repo github.com/S4kr0s/EasyMove" contains "$(<$GH_LOG)" "--verify-tag --repo github.com/S4kr0s/EasyMove"
# The feed is releases/latest: this release has the highest build, so it must be latest whatever its
# version or date (GitHub would otherwise keep a higher version such as v2.0.0 as latest).
check "publish (live): marks the release latest" contains "$(<$GH_LOG)" "--repo github.com/S4kr0s/EasyMove --latest"
check "publish (live): releases listed from github.com's S4kr0s/EasyMove" contains "$(<$GH_LOG)" "gh api --hostname github.com --paginate repos/S4kr0s/EasyMove/releases"
check "publish (live): GH_HOST doesn't reach gh" test -z "$(grep -l ghe.example.com "$GH_LOG")"
check "publish (live): notes passed" contains "$(<$GH_LOG)" "- The thing."
rm -f "$GH_LOG"
run env GITHUB_ACTIONS=true GITHUB_WORKFLOW_REF=S4kr0s/EasyMove/.github/workflows/release.yml@refs/tags/v2.3.4 GH_RC=1 scripts/publish-release.sh
check "publish (live): a failed gh fails the publish" test $STATUS -ne 0
check "publish (live): that failure came from gh release create" contains "$(<$GH_LOG)" "gh release create v2.3.4"

# The workflows: release.yml runs only for v* tags, in the release environment, with the full history.
WF=$REPO/.github/workflows/release.yml
ON=$(awk '/^on:/{f=1;next} f&&/^[^ ]/{f=0} f' "$WF")
OUTPUT=$ON
check "release.yml: push trigger only" test "$(print -r -- "$ON" | sed 's/[[:space:]]*#.*//' | grep -v '^[[:space:]]*$' | tr -d ' ')" = $'push:\ntags:["v*"]'
check "release.yml: environment release" grep -q '^    environment: release$' "$WF"
check "release.yml: full history" grep -q 'fetch-depth: 0' "$WF"
check "release.yml: builds with required notarization" grep -q 'build.sh --release --require-notarization' "$WF"
check "release.yml: publishes" grep -q 'scripts/publish-release.sh' "$WF"
# No condition may skip a step or job; only the cleanup step runs always.
check "release.yml: the only condition is the cleanup's always()" test "$(grep -E '^[[:space:]]*(- )?if:' "$WF" | tr -d ' ')" = "if:always()"
job() { awk -v j="  $1:" '$0 == j {f=1; next} f && /^  [a-z_-]*:$/ {f=0} f' "$WF" }
check "release.yml: preflight checks the tag" contains "$(job preflight)" 'scripts/release-check.sh "$GITHUB_REF_NAME"'
check "release.yml: preflight refuses an already released tag" contains "$(job preflight)" 'if gh api "repos/$GITHUB_REPOSITORY/releases/tags/$GITHUB_REF_NAME" --silent'
check "release.yml: preflight has no secrets and no environment" test -z "$(job preflight | grep -e 'secrets\.' -e 'environment:')"
step() { job release | awk -v s="      - name: $1" '$0 == s {f=1; next} f && /^      - / {f=0} f' }
check "release.yml: the publish step has the token" contains "$(step 'Publish the GitHub Release')" 'GH_TOKEN: ${{ github.token }}'
check "release.yml: the build step has the signing keys" contains "$(step 'Build, sign, notarize')" 'SPARKLE_PRIVATE_KEY: ${{ secrets.SPARKLE_PRIVATE_KEY }}'
check "release.yml: release waits for preflight" test -n "$(job release | grep -x '    needs: preflight')"
check "release.yml: one release run at a time" test "$(job release | awk '/^    concurrency:/{f=1;next} f&&/^    [^ ]/{f=0} f' | sed 's/[[:space:]]*#.*//' | tr -d ' ')" = $'group:release\ncancel-in-progress:false'
for binding in 'DEVELOPER_ID: ${{ secrets.APPLE_SIGNING_IDENTITY }}' 'NOTARY_KEY: ${{ runner.temp }}/AuthKey.p8' \
    'NOTARY_KEY_ID: ${{ secrets.APPLE_API_KEY }}' 'NOTARY_ISSUER: ${{ secrets.APPLE_API_ISSUER }}' \
    'SPARKLE_PUBLIC_KEY: ${{ vars.SPARKLE_PUBLIC_KEY }}' 'SPARKLE_PRIVATE_KEY: ${{ secrets.SPARKLE_PRIVATE_KEY }}' \
    'GH_TOKEN: ${{ github.token }}' 'APPLE_API_KEY_P8: ${{ secrets.APPLE_API_KEY_P8 }}'; do
    check "release.yml: passes ${binding%%:*}" grep -qF -- "$binding" "$WF"
done
check "release.yml: two jobs, preflight and release (secrets only in the release environment)" test "$(awk '/^jobs:/{f=1;next} f&&/^[^ ]/{f=0} f&&/^  [a-z_-]*:$/' "$WF" | tr -d ' :' | tr '\n' ' ')" = "preflight release "
check "ci.yml: no secrets" test -z "$(grep 'secrets\.' "$REPO/.github/workflows/ci.yml")"
if command -v actionlint >/dev/null; then
    check "actionlint" actionlint "$REPO/.github/workflows/release.yml" "$REPO/.github/workflows/ci.yml"
fi

print "release script tests: $PASSED passed, $FAILED failed"
(( FAILED == 0 ))
