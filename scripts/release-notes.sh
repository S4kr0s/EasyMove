#!/bin/zsh
# Prints the CHANGELOG.md section for one version ("## [1.0.0] - …"), without heading or outer blanks.
set -euo pipefail
cd "${0:A:h:h}"
VERSION=${1:?usage: release-notes.sh <version>}
awk -v head="## [$VERSION]" '
    function keep(hidden) { if (found) { line[++n] = $0; if ($0 ~ /[^[:space:]]/) { if (!first) first = n; last = n; if (!hidden) shown = 1 } } }
    comment { if (index($0, "-->")) comment = 0; keep(1); next }
    fence == "" && /^ ? ? ?<!--/ { if (!index(substr($0, index($0, "<!--") + 4), "-->")) comment = 1; keep(1); next }
    match($0, /^ ? ? ?(```+|~~~+)/) {
        mark = substr($0, RSTART, RLENGTH); sub(/^ */, "", mark)
        if (fence == "") { fence = mark; keep(); next }
        c = substr(fence, 1, 1); rest = substr($0, RSTART + RLENGTH)
        if (substr(mark, 1, 1) == c && length(mark) >= length(fence) && rest ~ /^[ \t]*$/) { fence = ""; keep(); next }
    }
    fence != "" { keep(); next }
    /^ ? ? ?##? / { if (found) exit; h = $0; sub(/^ */, "", h); if (h == head || index(h, head " - ") == 1) found = 1; next }
    found { keep() }
    END { for (i = first; shown && i <= last; i++) print line[i] }
' CHANGELOG.md
