#!/bin/sh
# What versions.json asks for, next to what is on Docker Hub now. Changes nothing.
#
#   ./status.sh            the table: every tag the file gives, what it points to on Docker
#                          Hub, and what the next publish does with it
#   ./status.sh --prune    removes the dated tags beyond "keep" — the publish workflow runs
#                          it after publishing; needs DOCKERHUB_USERNAME and DOCKERHUB_TOKEN
#                          (a token allowed to delete)
#
# Needs jq and curl. Reads the public Docker Hub API: no login for the table.

set -eu
cd "$(dirname "$0")"

. ./versions.sh
check_versions

HUB=https://hub.docker.com/v2

# Every tag on Docker Hub: [{name, digest, date}], all pages.
hub_tags() {
    url="$HUB/repositories/$IMAGE/tags?page_size=100"
    all='[]'
    while [ -n "$url" ] && [ "$url" != null ]; do
        page="$(curl -fsS "$url")" || { echo "status.sh: Docker Hub did not answer ($url)" >&2; exit 1; }
        all="$(printf '%s' "$page" | jq -c --argjson all "$all" \
            '$all + [.results[] | {name, digest: (.digest // ""), date: (.last_updated // "" | .[:10])}]')"
        url="$(printf '%s' "$page" | jq -r '.next // ""')"
    done
    printf '%s' "$all"
}

# The tags versions.json gives, without the dated one: [{tag, version, order}].
file_tags() {
    versions | while read -r php swoole main latest rc newest; do
        tags "$php" "$swoole" "$main" "$latest" "$rc" "$newest" | sed "s#^$IMAGE:##" \
            | while read -r t; do echo "$t $php/$swoole$([ "$rc" = yes ] && is_release "$swoole" && echo ' (rc)')"; done
    done | jq -Rnc '[inputs | capture("^(?<tag>\\S+) (?<version>.+)$")]'
}

# The dated tags of each line, newest first: [{line, tags: [{name, date}], remove: [names]}].
dated() {
    printf '%s' "$1" | jq -c --argjson keep "$(keep_dated)" '
        [.[] | select(.name | test("^.+-swoole[0-9]+\\.[0-9]+-[0-9]{8}$"))
             | . + {line: (.name | sub("-[0-9]{8}$"; "")), stamp: (.name | .[-8:])}]
        | group_by(.line)
        | map({line: .[0].line, tags: (sort_by(.stamp) | reverse)}
              | . + {remove: [.tags[$keep:][] | .name]})'
}

if [ "$#" -eq 1 ] && [ "$1" = --prune ]; then
    : "${DOCKERHUB_USERNAME:?status.sh --prune needs DOCKERHUB_USERNAME}"
    : "${DOCKERHUB_TOKEN:?status.sh --prune needs DOCKERHUB_TOKEN}"
    remove="$(dated "$(hub_tags)" | jq -r '.[].remove[]')"
    if [ -z "$remove" ]; then
        echo "dated tags: nothing beyond keep = $(keep_dated)"
        exit 0
    fi
    jwt="$(jq -nc --arg u "$DOCKERHUB_USERNAME" --arg p "$DOCKERHUB_TOKEN" '{username: $u, password: $p}' \
        | curl -fsS -H 'Content-Type: application/json' -d @- "$HUB/users/login" | jq -r '.token // empty')" || true
    [ -n "$jwt" ] || { echo "status.sh: Docker Hub refused the login" >&2; exit 1; }
    failed=0
    for t in $remove; do
        code="$(curl -sS -o /dev/null -w '%{http_code}' -X DELETE -H "Authorization: Bearer $jwt" \
            "$HUB/repositories/$IMAGE/tags/$t/")"
        case "$code" in
            2*) echo "removed $IMAGE:$t" ;;
            *) echo "status.sh: $IMAGE:$t not removed — Docker Hub answered $code (does the token allow deleting?)" >&2; failed=1 ;;
        esac
    done
    exit "$failed"
elif [ "$#" -ne 0 ]; then
    echo "usage: ./status.sh           what versions.json gives, next to Docker Hub" >&2
    echo "       ./status.sh --prune   remove the dated tags beyond \"keep\"" >&2
    exit 2
fi

hub="$(hub_tags)"
want="$(file_tags)"

echo "versions.json"
jq -r '
    .latest as $latest
    | (.php | to_entries[]
       | "  PHP \(.key)   main \(.value.main)"
         + (if (.value.also // []) | length > 0 then "   also \(.value.also | join(" "))" else "" end)
         + (if .value.rc then "   rc \(.value.rc)" else "" end)
         + (if .key == $latest then "   ← latest" else "" end)),
      "  keep the \(.keep // 8) newest dated tags of each line"
' "$VERSIONS_FILE"
echo

# What a digest on Docker Hub is: the exact tag that has it (8.5-swoole6.3.1 → 8.5/6.3.1).
jq -rn --argjson hub "$hub" --argjson want "$want" '
    ($hub | map(select(.name | test("^[0-9]+\\.[0-9]+-swoole[0-9]+\\.[0-9]+\\.[0-9]+(-[A-Za-z0-9]+)?$"))
               | {key: .digest, value: (.name | sub("-swoole"; "/") | sub("-rc$"; " (rc)"))})
           | from_entries) as $version
    | ($hub | map({key: .name, value: .}) | from_entries) as $on
    | def pad($n): tostring | . + (" " * ([$n - length, 0] | max));
      "\("tag" | pad(26))\("versions.json" | pad(16))\("Docker Hub" | pad(20))next publish",
      ($want[] | . as $w | $on[$w.tag] as $h
        | ($h | if . == null then "—" else ($version[.digest] // "?") + "  " + (.date | .[8:10] + "." + .[5:7]) end) as $now
        | "\($w.tag | pad(26))\($w.version | pad(16))\($now | pad(20))"
          + (if $h == null then "new"
             elif ($version[$h.digest] // "?") == $w.version then "rebuilt, same version"
             else "moves to \($w.version)" end)),
      "",
      ([$hub[] | select(.name as $n | ($want | map(.tag) | index($n)) == null)
               | select(.name | test("-[0-9]{8}$") | not)] as $stray
       | if ($stray | length) > 0 then
           "Not in versions.json — stay on Docker Hub until removed there by hand:",
           ($stray[] | "  \(.name | pad(24))\((($version[.digest] // "?") + "  " + (.date | .[8:10] + "." + .[5:7])))"),
           ""
         else empty end)
'

echo "Dated tags — never move; the newest build of each line gets a new one at every publish:"
# The lines that get a dated tag at the next publish: one more to keep, one older removed.
grow="$(versions | awk '$5 == "no" && $6 == "yes" { split($2, v, "."); print $1 "-swoole" v[1] "." v[2] }' | jq -Rnc '[inputs]')"
dated "$hub" | jq -r --argjson grow "$grow" --argjson keep "$(keep_dated)" '
    def pad($n): tostring | . + (" " * ([$n - length, 0] | max));
    .[] | (.line as $l | $grow | any(.[]; . == $l)) as $grows
        | (if $grows then [.tags[($keep - 1):][] | .name] else .remove end) as $remove
        | "  \(.line | pad(24))\(.tags | length) — \(.tags[0].stamp) … \(.tags[-1].stamp)"
          + (if $grows then ", +1 at the next publish" else "" end)
          + (if ($remove | length) > 0 then ";  the next publish removes \($remove | length): \($remove | map(.[-8:]) | join(" "))" else "" end)
'
