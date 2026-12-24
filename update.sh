#!/bin/bash

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

require_not_root

FORCE=0
case "${1:-}" in
    "")      ;;
    --force) FORCE=1 ;;
    --off)
        systemctl --user disable --now desktop-sync.timer 2>/dev/null || true
        note "automatic desktop updates are off — your config stays exactly as it is"
        note "update by hand any time with ./update.sh, or turn them back on with ./update.sh --on"
        exit 0 ;;
    --on)
        [ -f "$HOME/.config/systemd/user/desktop-sync.timer" ] || "$REPO_ROOT/install-sync.sh"
        systemctl --user enable --now desktop-sync.timer
        note "automatic desktop updates are on (3 min after login, then hourly) from $(git -C "$REPO_ROOT" remote get-url origin)"
        exit 0 ;;
    --status)
        state="$(systemctl --user is-enabled desktop-sync.timer 2>/dev/null || echo off)"
        note "automatic updates: $state · source: $(git -C "$REPO_ROOT" remote get-url origin)"
        exit 0 ;;
    *) die "usage: update.sh [--force | --off | --on | --status]" ;;
esac

fail() {
    notify "Desktop update failed" "$1"
    die "$1"
}

mkdir -p "$STATE_DIR"
exec 9>"$STATE_DIR/lock"
flock -n 9 || { note "another update is running"; exit 0; }

check_glass() {
    hyprland_running || return 0
    command -v jq >/dev/null 2>&1 || return 0
    if glass_loaded; then
        rm -f "$STATE_DIR/glass-notified"
        return 0
    fi
    local key reason
    if glass_enabled; then
        if sudo -n true 2>/dev/null && hyprpm update </dev/null >/dev/null 2>&1; then
            hyprpm reload -n >/dev/null 2>&1 || true
            if glass_loaded; then
                note "rebuilt the hyprglass plugin for the new Hyprland"
                return 0
            fi
        fi
        key="$(hyprctl version -j 2>/dev/null | jq -r '.commit // empty')"
        reason="Hyprland was updated and the glass plugin needs a rebuild."
    elif glass_added; then
        return 0
    else
        key=missing
        reason="The glass plugin is not installed yet."
    fi
    [ "$(cat "$STATE_DIR/glass-notified" 2>/dev/null || true)" = "$key" ] && return 0
    notify "Liquid glass is off" "$reason Run $REPO_ROOT/install-glass.sh in a terminal."
    printf '%s\n' "$key" > "$STATE_DIR/glass-notified"
}

check_glass || true

if ! git -C "$REPO_ROOT" fetch --quiet origin; then
    warn "could not reach the repo — trying again on the next run"
    exit 0
fi
git -C "$REPO_ROOT" merge --quiet --ff-only '@{u}' \
    || fail "the repo clone in $REPO_ROOT has local changes and cannot fast-forward"

"$REPO_ROOT/install-fonts.sh" || warn "emoji font not set up — trying again on the next run"

HEAD_NOW="$(git -C "$REPO_ROOT" rev-parse HEAD)"
APPLIED="$(cat "$STATE_DIR/applied" 2>/dev/null || true)"

if [ "$FORCE" -eq 0 ] && [ -n "$APPLIED" ] && [ -d "$STATE_DIR/base" ] \
    && git -C "$REPO_ROOT" diff --quiet "$APPLIED" "$HEAD_NOW" -- desktop install-desktop.sh lib.sh sync-desktop.py 2>/dev/null; then
    printf '%s\n' "$HEAD_NOW" > "$STATE_DIR/applied"
    [ -e "$STATE_DIR/restart-pending" ] && restart_shell_if_safe
    note "desktop config is up to date"
    exit 0
fi

exec "$REPO_ROOT/install-desktop.sh" --update
