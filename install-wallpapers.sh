#!/bin/bash

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

require_not_root

RELEASE_URL="https://github.com/Graggorr/arch-hyprland/releases/download/wallpapers"
SUMS="$REPO_ROOT/wallpapers.sha256"
DEST="$HOME/Pictures/Wallpapers"
MARKER="$STATE_DIR/wallpapers.sha256"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/arch-hyprland-wallpapers"

[ -f "$SUMS" ] || die "missing $SUMS"

if [ -f "$MARKER" ] && cmp -s "$SUMS" "$MARKER"; then
    note "wallpapers already installed in $DEST"
    exit 0
fi

for cmd in curl zstd tar sha256sum; do
    command -v "$cmd" >/dev/null 2>&1 || die "$cmd is required (sudo pacman -S --needed curl zstd tar coreutils)"
done

info "Downloading the wallpaper archive (about 4.2 GB)..."
mkdir -p "$CACHE"
while read -r _ part; do
    if [ -f "$CACHE/$part" ] && (cd "$CACHE" && grep " $part\$" "$SUMS" | sha256sum -c --quiet - >/dev/null 2>&1); then
        note "$part already downloaded"
        continue
    fi
    curl -fL --retry 3 -C - -o "$CACHE/$part" "$RELEASE_URL/$part" || die "download of $part failed — rerun ./install-wallpapers.sh to resume"
done < "$SUMS"

info "Checking the archive..."
(cd "$CACHE" && sha256sum -c --quiet "$SUMS") || die "checksum mismatch — delete $CACHE and rerun ./install-wallpapers.sh"

info "Unpacking into $DEST..."
mkdir -p "$HOME/Pictures"
while read -r _ part; do cat "$CACHE/$part"; done < "$SUMS" \
    | zstd -dc -q | tar -C "$HOME/Pictures" --skip-old-files -xf -

mkdir -p "$STATE_DIR"
cp "$SUMS" "$MARKER"
rm -rf "$CACHE"
note "$(find "$DEST" -type f | wc -l) files in $DEST — pick one with Super+W"
