#!/bin/zsh
# Publishes build/release as the GitHub Release for VERSION (zip, appcast.xml, CHANGELOG notes).
set -euo pipefail; cd "${0:A:h:h}"
die() { print -u2 "publish-release: $*"; exit 1; }
DRY_RUN=0
case $# in 0) ;; 1) [[ $1 == --dry-run ]] || { print -u2 "publish-release: unknown option '$1' (only --dry-run)"; exit 2; }; DRY_RUN=1 ;; *) print -u2 "publish-release: too many arguments (only --dry-run)"; exit 2 ;; esac
(( DRY_RUN )) || [[ ${GITHUB_ACTIONS:-} == true && ${GITHUB_WORKFLOW_REF:-} == S4kr0s/EasyMove/.github/workflows/release.yml@* ]] || die "publishes only from the release workflow (push the tag); use --dry-run to check locally"
VERSION=$(<VERSION); [[ $VERSION =~ '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$' ]] || die "VERSION must be MAJOR.MINOR.PATCH, got '$VERSION'"
ZIP=build/release/EasyMove-$VERSION.zip APPCAST=build/release/appcast.xml
for f in $ZIP $APPCAST; do [[ -f $f ]] || die "$f is missing; run ./build.sh --release first"; done
scripts/check-appcast.sh "$APPCAST" "$VERSION" "$ZIP"
SPCTL=(${SPCTL:-spctl}); if [[ -n ${STAPLER:-} ]]; then STAPLER=("$STAPLER"); else STAPLER=(xcrun stapler); fi
UNZIPPED=$(mktemp -d); trap 'rm -rf "$UNZIPPED" "${NOTES:-}"' EXIT; ditto -x -k "$ZIP" "$UNZIPPED"
"${STAPLER[@]}" validate "$UNZIPPED/EasyMove.app" >/dev/null 2>&1 || die "$ZIP holds no stapled notarization ticket; build with notarization"
ASSESS=$("${SPCTL[@]}" --assess --type execute -vv "$UNZIPPED/EasyMove.app" 2>&1) && [[ $ASSESS == *"source=Notarized Developer ID"* ]] || die "Gatekeeper does not accept $ZIP as notarized Developer ID: $ASSESS"
RELEASE_REPO=S4kr0s/EasyMove; unset GH_REPO GH_HOST
FEED=https://github.com/$RELEASE_REPO/releases/latest/download/appcast.xml APP_PLIST=$UNZIPPED/EasyMove.app/Contents/Info.plist
[[ $(plutil -extract SUFeedURL raw -o - "$APP_PLIST" 2>/dev/null) == "$FEED" ]] || die "$ZIP checks another feed than $FEED"
TAG_COMMIT=$(git rev-parse -q --verify "refs/tags/v$VERSION^{commit}" 2>/dev/null) || die "there is no tag v$VERSION"
[[ $(git rev-parse --is-shallow-repository) == false ]] || die "this is a shallow clone; build numbers need the full history (git fetch --unshallow)"
github_commit() { local s=$(gh api --hostname github.com "repos/$RELEASE_REPO/commits/refs/tags/$1" --jq .sha 2>/dev/null || true); [[ $s =~ '^[0-9a-f]{40}$' ]] && print -r -- $s; return 0; }
REMOTE_TAG=$(github_commit "v$VERSION")
[[ $REMOTE_TAG == "$TAG_COMMIT" ]] || die "$RELEASE_REPO's v$VERSION is '${REMOTE_TAG:-missing}', not the local tag's commit $TAG_COMMIT"
[[ $(git rev-parse HEAD) == "$TAG_COMMIT" ]] || die "HEAD is not v$VERSION; check out the tag and build from it"
BUILD=$(git rev-list --count "$TAG_COMMIT")
[[ $(plutil -extract CFBundleVersion raw -o - "$APP_PLIST" 2>/dev/null) == "$BUILD" ]] || die "$ZIP's build number is not v$VERSION's commit count; it was built from another commit"
PUBLISHED=$(gh api --hostname github.com --paginate "repos/$RELEASE_REPO/releases" --jq '.[] | select(.draft | not) | .tag_name') || die "cannot list $RELEASE_REPO's releases"
for other in ${(f)PUBLISHED}; do
    [[ $other == "v$VERSION" ]] && continue
    other_commit=$(github_commit "$other"); [[ -n $other_commit ]] || die "cannot resolve $RELEASE_REPO's release tag $other"
    OTHER_BUILD=$(git rev-list --count "$other_commit" 2>/dev/null) || die "$RELEASE_REPO's $other ($other_commit) is not in this clone; git fetch --tags first"
    (( OTHER_BUILD < BUILD )) || die "v$VERSION's build $BUILD is not above $other's build $OTHER_BUILD; Sparkle would not offer it"
done
[[ $(plutil -extract EasyMoveSourceCommit raw -o - "$APP_PLIST" 2>/dev/null) == "$TAG_COMMIT" ]] || die "$ZIP was not built from v$VERSION's commit $TAG_COMMIT"
git diff --quiet "$TAG_COMMIT" -- CHANGELOG.md || die "CHANGELOG.md differs from v$VERSION's; publish the notes as tagged"
NOTES=$(mktemp); scripts/release-notes.sh "$VERSION" > "$NOTES"; [[ -s $NOTES ]] || die "CHANGELOG.md has no notes for $VERSION"
cmd=(gh release create "v$VERSION" "$ZIP" "$APPCAST" --title "EasyMove $VERSION" --notes-file "$NOTES" --verify-tag --repo "github.com/$RELEASE_REPO" --latest)
if (( DRY_RUN )); then print -r -- "${(q-)cmd[@]}"; cat "$NOTES"; else "${cmd[@]}"; fi
