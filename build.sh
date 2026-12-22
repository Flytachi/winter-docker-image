#!/bin/sh
# Builds the image here, on this machine, and says what is in it. Pushes nothing.
#
#   ./build.sh               every build listed in versions.json
#   ./build.sh 8.5 6.4.0     one build — listed or not, to try a version before adding it
#   ./build.sh --check       only check versions.json (the publish workflow runs this)
#   ./build.sh --tags 8.5 6.2.6   the tags the publish workflow pushes for that build
#   ./build.sh --matrix      every build as JSON — the publish workflow's list of jobs
#
# Each image gets the tags the publish workflow would give it (all but the dated one), so
# ./test.sh finds it.

set -eu
cd "$(dirname "$0")"

. ./versions.sh

# Sizes in MB as `docker image ls` prints them (10^6 bytes), so the numbers agree.
mb() { awk -v b="$1" 'BEGIN { printf (b < 10000000 ? "%.1f MB" : "%.0f MB"), b / 1000000 }'; }

build() {
    php="$1"; swoole="$2"; rc="$5"; newest="$6"
    base="phpswoole/swoole:$swoole-php$php-alpine"
    all="$(tags "$@")"
    tag="$(echo "$all" | head -1)"

    set --
    for t in $all; do set -- "$@" -t "$t"; done

    echo "== building $tag  (from $base)"
    start=$(date +%s)
    docker build --build-arg PHP_VERSION="$php" --build-arg SWOOLE_VERSION="$swoole" "$@" .
    took=$(( $(date +%s) - start ))

    real_php="$(docker run --rm "$tag" php -r 'echo PHP_VERSION;')"
    real_swoole="$(docker run --rm "$tag" php -r 'echo SWOOLE_VERSION;')"
    disk="$(docker image inspect "$tag" --format '{{.Size}}')"
    base_disk="$(docker image inspect "$base" --format '{{.Size}}' 2>/dev/null || echo 0)"
    # What `docker pull` downloads: `docker image ls` shows it as CONTENT SIZE with the
    # containerd image store; otherwise it is measured by compressing the image.
    pull="$(docker image ls "$tag" | awk 'NR == 1 { c = index($0, "CONTENT SIZE") } NR == 2 && c { print substr($0, c); exit }' | awk '{ print $1 }' | sed 's/\([0-9]\)\([kMG]B\)$/\1 \2/')"
    # The classic storage driver (overlay2) has no content store: it prints 0B there.
    case "$pull" in ''|0B|"0 B") pull="" ;; esac
    [ -n "$pull" ] || pull="$(mb "$(docker save "$tag" | gzip -c | wc -c | tr -d ' ')") (estimated)"

    echo
    echo "  PHP     $real_php"
    echo "  Swoole  $real_swoole"
    case "$real_swoole" in
        *[a-zA-Z]*) [ "$rc" = yes ] || echo "  !       Swoole $real_swoole is not a release — do not publish it" ;;
    esac
    echo "  disk    $(mb "$disk")    once pulled or built"
    echo "  pull    $pull    downloaded by docker pull (compressed)"
    [ "$base_disk" -gt 0 ] && echo "  ours    $(mb $((disk - base_disk)))    on top of $base ($(mb "$base_disk"))"
    echo "  built   ${took}s"
    echo "$all" | awk '{ printf (NR == 1 ? "  tags    %s\n" : "          %s\n"), $0 }'
    [ "$newest" = yes ] && echo "          + $IMAGE:$php-swoole$(echo "$swoole" | cut -d. -f1,2)-$(date -u +%Y%m%d) when published"
    echo
}

check_versions

if [ "$#" -eq 1 ] && [ "$1" = --check ]; then
    echo "versions.json: OK"
    exit 0
elif [ "$#" -eq 1 ] && [ "$1" = --matrix ]; then
    versions | jq -Rnc '[inputs | split(" ") | {php: .[0], swoole: .[1], main: (.[2] == "yes"), latest: (.[3] == "yes"), rc: (.[4] == "yes")}]'
    exit 0
elif [ "$#" -eq 3 ] && [ "$1" = --tags ]; then
    # shellcheck disable=SC2046
    tags "$2" "$3" $(flags_of "$2" "$3") "$(date -u +%Y%m%d)"
    exit 0
elif [ "$#" -eq 2 ]; then
    # shellcheck disable=SC2046
    build "$1" "$2" $(flags_of "$1" "$2")
elif [ "$#" -eq 0 ]; then
    versions | while read -r php swoole main latest rc newest; do
        build "$php" "$swoole" "$main" "$latest" "$rc" "$newest"
    done
else
    echo "usage: ./build.sh              every build in versions.json" >&2
    echo "       ./build.sh <php> <swoole>  one build, e.g. ./build.sh 8.5 6.4.0" >&2
    echo "       ./build.sh --check         only check versions.json" >&2
    echo "       ./build.sh --tags <php> <swoole>  the tags CI publishes for it" >&2
    echo "       ./build.sh --matrix        every build as JSON" >&2
    exit 2
fi

echo "next: ./test.sh${*:+ $*} --app ../winter-demo"
