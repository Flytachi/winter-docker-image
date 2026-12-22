# Reads versions.json — sourced by build.sh, test.sh and status.sh, and run by the publish
# workflow, so all of them read the file the same way. Needs jq.
#
# versions.json:
#   {
#     "latest": "8.5",                 the PHP whose main build is also `latest`
#     "keep": 8,                       dated tags kept per line (8.5-swoole6.3-<date>)
#     "php": {
#       "8.5": {
#         "main": "6.3.2",             the main build: 8.5, 8.5-swoole6.3, its dated copy
#         "also": ["6.3.1", "6.2.6"],  more builds, each under its exact tag
#         "rc": "6.4.0-rc1"            optional: a build being tried — only -rc tags
#       }
#     }
#   }

IMAGE=flytachi/winter
VERSIONS_FILE="${VERSIONS_FILE:-versions.json}"

# A Swoole release: 6.2.3. Anything else (6.3.0-rc2) may only be an rc.
is_release() { echo "$1" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$'; }

# One build per line: "php swoole main latest rc newest", each flag yes|no. newest: the
# newest stable Swoole of its line (8.5 + 6.2.x) — the one that gets 8.5-swoole6.2.
versions() {
    jq -r '
        .latest as $latest
        | .php | to_entries[] | .key as $php | .value as $g
        | ([$g.main] + ($g.also // []))[] as $sw
          | [$php, $sw,
             (if $sw == $g.main then "yes" else "no" end),
             (if $sw == $g.main and $php == $latest then "yes" else "no" end),
             "no"] | join(" "),
          (if $g.rc then [$php, $g.rc, "no", "no", "yes"] | join(" ") else empty end)
    ' "$VERSIONS_FILE" | awk '
        { line[NR] = $0; split($2, v, "."); key[NR] = $1 " " v[1] "." v[2]; patch[NR] = v[3] + 0
          if ($5 == "no" && (!(key[NR] in best) || patch[NR] > best[key[NR]])) best[key[NR]] = patch[NR] }
        END { for (i = 1; i <= NR; i++) {
            split(line[i], f, " ")
            print line[i], (f[5] == "no" && patch[i] == best[key[i]] ? "yes" : "no")
        } }'
}

# How many dated tags to keep per line.
keep_dated() { jq -r '.keep // 8' "$VERSIONS_FILE"; }

# The flags of one build as versions() prints them. Not listed (trying a version): no tag
# but its own — a Swoole pre-release only as an rc.
flags_of() {
    f="$(versions | awk -v p="$1" -v s="$2" '$1 == p && $2 == s { print $3, $4, $5, $6 }')"
    if [ -n "$f" ]; then echo "$f"; elif is_release "$2"; then echo "no no no no"; else echo "no no yes no"; fi
}

# The tags of one build, one per line; the first is the one ./test.sh looks for.
#   tags <php> <swoole> <main> <latest> <rc> <newest> [<date>]
# With a date: the publish workflow's list, the dated tag included.
#
#   8.5-swoole6.2.6          every stable build: its exact versions
#   8.5-swoole6.2            the newest stable 6.2.x of PHP 8.5 — moves to 6.2.7 when listed
#   8.5-swoole6.2-<date>     ...and its dated copy: never moves
#   8.5 / latest             the main build / the main build of "latest"
#   8.5-swoole6.2.6-rc, 8.5-rc   an rc: nothing else (8.5-swoole6.3.0-rc2 for a Swoole RC)
tags() {
    php="$1"; swoole="$2"; minor="$(echo "$2" | cut -d. -f1,2)"
    if [ "$5" = yes ]; then
        # 6.2.6 → 8.5-swoole6.2.6-rc; 6.3.0-rc2 already says so → 8.5-swoole6.3.0-rc2
        if is_release "$swoole"; then echo "$IMAGE:$php-swoole$swoole-rc"; else echo "$IMAGE:$php-swoole$swoole"; fi
        echo "$IMAGE:$php-rc"
        return
    fi
    echo "$IMAGE:$php-swoole$swoole"
    if [ "$6" = yes ]; then
        echo "$IMAGE:$php-swoole$minor"
        [ -n "${7:-}" ] && echo "$IMAGE:$php-swoole$minor-$7"
    fi
    [ "$3" = yes ] && echo "$IMAGE:$php"
    [ "$4" = yes ] && echo "$IMAGE:latest"
    return 0
}

# What the shape of the file cannot rule out by itself. Prints every problem, then exits 1.
check_versions() {
    problems="$(jq -r '
        def release: test("^[0-9]+\\.[0-9]+\\.[0-9]+$");
        def version: type == "string" and test("^[0-9]+\\.[0-9]+\\.[0-9]+(-[A-Za-z0-9]+)?$");
        if type != "object" then "the file is not an object: { \"latest\": …, \"php\": { … } }" else
        ((keys - ["latest", "keep", "php"])[] | "unknown field \"\(.)\" — the fields are latest, keep, php"),
        (if (.php | type) != "object" or (.php | length) == 0 then "\"php\" lists no PHP version" else empty end),
        (if .latest == null then "\"latest\" is missing — the PHP whose main build is latest"
         elif (.php | type) == "object" and (.latest as $l | .php | has($l | tostring) | not) then "\"latest\": \"\(.latest)\" — there is no PHP \(.latest) in \"php\""
         else empty end),
        (if .keep != null and ((.keep | type) != "number" or .keep < 1 or .keep != (.keep | floor)) then "\"keep\" must be a whole number from 1" else empty end),
        (if (.php | type) == "object" then .php | to_entries[] | .key as $php | .value as $g |
            if ($g | type) != "object" then "PHP \($php): expected { \"main\": …, \"also\": […], \"rc\": … }" else
            (($g | keys) - ["main", "also", "rc"])[] | "PHP \($php): unknown field \"\(.)\" — the fields are main, also, rc"
            end,
            (if ($g | type) == "object" then
                (if ($g.main | version | not) then "PHP \($php): \"main\" must be a Swoole version, e.g. \"6.3.2\""
                 elif ($g.main | release | not) then "PHP \($php): main \($g.main) is not a release — a pre-release goes to \"rc\""
                 else empty end),
                (if $g.also != null and ($g.also | type) != "array" then "PHP \($php): \"also\" must be a list: [\"6.3.1\"]" else empty end),
                (($g.also // []) | if type == "array" then .[] else empty end
                    | if (version | not) then "PHP \($php): \"\(.)\" in also is not a Swoole version"
                      elif (release | not) then "PHP \($php): \(.) in also is not a release — a pre-release goes to \"rc\""
                      elif . == $g.main then "PHP \($php): \(.) is main and also in also — list it once"
                      else empty end),
                (($g.also // []) | if type == "array" then group_by(.)[] | select(length > 1) | "PHP \($php): \(.[0]) is in also twice" else empty end),
                (if $g.rc != null and ($g.rc | version | not) then "PHP \($php): \"rc\" must be a Swoole version, e.g. \"6.4.0-rc1\"" else empty end)
             else empty end)
         else empty end)
        end
    ' "$VERSIONS_FILE" 2>&1)" || problems="not valid JSON — $problems"
    if [ -n "$problems" ]; then
        echo "$problems" | sed 's/^/versions.json: /' >&2
        exit 1
    fi
}
