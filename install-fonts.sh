#!/bin/bash

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

require_not_root

FONT_URL="https://github.com/samuelngs/apple-emoji-ttf/releases/download/macos-26-20260722-484daf4e/AppleColorEmoji-Linux.ttf"
FONT_SHA256="e37c7af6265ac4a0af6d57bc65e86109a776d9966e8343334557f63da482516f"
FONT_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/fonts"
FONT_FILE="$FONT_DIR/apple-color-emoji.ttf"
RULE_SRC="$HOME_SRC/.config/fontconfig/conf.d/60-apple-emoji.conf"
RULE_DEST="${XDG_CONFIG_HOME:-$HOME/.config}/fontconfig/conf.d/60-apple-emoji.conf"

changed=0

have_font() {
    fc-list : family 2>/dev/null | grep -q 'Apple Color Emoji'
}

if [ -f "$RULE_SRC" ] && ! cmp -s "$RULE_SRC" "$RULE_DEST"; then
    mkdir -p "$(dirname "$RULE_DEST")"
    cp "$RULE_SRC" "$RULE_DEST"
    note "installed the emoji font rule"
    changed=1
fi

if ! have_font; then
    for cmd in curl sha256sum fc-cache; do
        command -v "$cmd" >/dev/null 2>&1 || die "$cmd is required (sudo pacman -S --needed curl coreutils fontconfig)"
    done
    info "Downloading Apple Color Emoji (about 110 MB)..."
    mkdir -p "$FONT_DIR"
    TMP="$FONT_FILE.part"
    curl -fsSL --retry 3 -C - -o "$TMP" "$FONT_URL" || die "download failed — rerun ./install-fonts.sh to resume"
    if ! printf '%s  %s\n' "$FONT_SHA256" "$TMP" | sha256sum -c --quiet - >/dev/null 2>&1; then
        rm -f "$TMP"
        die "checksum mismatch on the emoji font — rerun ./install-fonts.sh"
    fi
    mv "$TMP" "$FONT_FILE"
    note "installed $FONT_FILE"
    changed=1
fi

if [ "$changed" -eq 1 ]; then
    fc-cache -f >/dev/null 2>&1 || true
    mkdir -p "$STATE_DIR"
    touch "$STATE_DIR/restart-pending"
    note "emoji font is Apple Color Emoji — apps show it after a restart"
else
    note "emoji font already set up"
fi
