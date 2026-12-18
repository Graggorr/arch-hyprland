#!/usr/bin/env bash
set -u

id="${1:-alarm-clock-elapsed}"
mode="${2:-once}"
limit="${3:-900}"
file="/usr/share/sounds/freedesktop/stereo/${id}.oga"

child=0
trap 'kill -TERM "$child" 2>/dev/null; exit 0' TERM INT

play() {
    "$@" >/dev/null 2>&1 &
    child=$!
    wait "$child"
}

ring() {
    if command -v canberra-gtk-play >/dev/null 2>&1; then
        play canberra-gtk-play -i "$id" && return 0
    fi
    [ -r "$file" ] || return 1
    for player in paplay pw-play; do
        command -v "$player" >/dev/null 2>&1 || continue
        play "$player" "$file" && return 0
    done
    return 1
}

if [ "$mode" != loop ]; then
    ring
    exit 0
fi

end=$((SECONDS + limit))
while [ "$SECONDS" -lt "$end" ]; do
    ring || sleep 2
done
exit 0
