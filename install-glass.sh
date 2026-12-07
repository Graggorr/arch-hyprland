#!/bin/bash

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

require_not_root

info "Installing liquid glass (the hyprglass Hyprland plugin)..."

command -v hyprpm >/dev/null 2>&1 || sudo pacman -S --needed hyprpm

if ! hyprland_running; then
    note "Hyprland is not running here, so the plugin cannot be built yet."
    note "Run $REPO_ROOT/install-glass.sh once from a terminal inside the new session."
    exit 0
fi

if ! hyprpm update; then
    warn "hyprpm update failed; run $REPO_ROOT/install-glass.sh again later"
    exit 0
fi

if ! glass_added; then
    hyprpm add "$GLASS_REPO" || { warn "could not add $GLASS_REPO"; exit 0; }
fi

glass_enabled || hyprpm enable hyprglass || { warn "could not enable hyprglass"; exit 0; }
hyprpm reload -n || true

mkdir -p "$STATE_DIR"
rm -f "$STATE_DIR/glass-notified"

if glass_loaded; then
    note "hyprglass is loaded; it reloads at every login (hyprpm reload -n in hyprland.lua)"
else
    warn "hyprglass is enabled but did not load; check: hyprctl plugin list"
fi

info "Glass done."
