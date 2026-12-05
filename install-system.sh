#!/bin/bash

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

require_not_root

WANT_GAMING=${WANT_GAMING:-1}

info "Setting the locale..."
if [ -f "$SYSTEM_SRC/locale.gen" ]; then
    while IFS= read -r loc; do
        if grep -qxF "#$loc" /etc/locale.gen; then
            sudo sed -i "s/^#$(printf '%s' "$loc" | sed 's/[.[\*^$/]/\\&/g')\$/$loc/" /etc/locale.gen
        elif ! grep -qxF "$loc" /etc/locale.gen; then
            printf '%s\n' "$loc" | sudo tee -a /etc/locale.gen >/dev/null
        fi
    done < <(grep -v '^#' "$SYSTEM_SRC/locale.gen" | grep .)
    sudo locale-gen
    note "enabled $(grep -v '^#' "$SYSTEM_SRC/locale.gen" | grep . | cut -d' ' -f1 | paste -sd' ') alongside the locales already in /etc/locale.gen"
    if [ ! -s /etc/locale.conf ]; then
        printf 'LANG=en_US.UTF-8\n' | sudo tee /etc/locale.conf >/dev/null
        note "locale set to en_US.UTF-8"
    else
        note "kept /etc/locale.conf ($(head -1 /etc/locale.conf))"
    fi
fi

info "Restoring udev rules..."
if [ -d "$SYSTEM_SRC/udev/rules.d" ]; then
    sudo cp "$SYSTEM_SRC/udev/rules.d/"*.rules /etc/udev/rules.d/
    sudo udevadm control --reload 2>/dev/null || true
    sudo udevadm trigger --action=add --subsystem-match=powercap 2>/dev/null || true
    note "restored /etc/udev/rules.d/ (CPU power readings for the monitoring tool)"
fi

info "Wiring systemd-oomd to the desktop session..."
OOMD="$SYSTEM_SRC/systemd/user-.slice.d/oomd.conf"
if [ -f "$OOMD" ]; then
    sudo mkdir -p /etc/systemd/system/user-.slice.d
    sudo cp "$OOMD" /etc/systemd/system/user-.slice.d/oomd.conf
    sudo systemctl daemon-reload
    sudo systemctl enable --now systemd-oomd.service 2>/dev/null && note "enabled systemd-oomd.service"
fi

if [ "$WANT_GAMING" -eq 1 ]; then
    NICE="$SYSTEM_SRC/systemd/user@.service.d/10-nice-limit.conf"
    if [ -f "$NICE" ]; then
        sudo mkdir -p /etc/systemd/system/user@.service.d
        sudo cp "$NICE" /etc/systemd/system/user@.service.d/10-nice-limit.conf
        sudo systemctl daemon-reload
        note "granted the user manager LimitNICE=-10 (gamemode renice; needs a re-login)"
    fi
    if command -v gamemoded >/dev/null 2>&1; then
        id -nG | tr ' ' '\n' | grep -qx gamemode || sudo usermod -aG gamemode "$USER"
        systemctl --user enable --now gamemoded.service 2>/dev/null && note "enabled gamemoded.service"
    fi
fi

info "Installing the SDDM login screen..."
THEME_DIR=/usr/local/share/sddm/island
if [ -d "$SYSTEM_SRC/sddm-themes/island" ]; then
    sudo mkdir -p "$THEME_DIR"
    sudo cp -a "$SYSTEM_SRC/sddm-themes/island/." "$THEME_DIR/"
    sudo chown -R "$USER:$USER" "$THEME_DIR"
    sudo mkdir -p /usr/share/sddm/themes /etc/sddm.conf.d
    sudo ln -sfn "$THEME_DIR" /usr/share/sddm/themes/island
    sudo cp "$SYSTEM_SRC/sddm.conf.d/theme.conf" /etc/sddm.conf.d/theme.conf
    note "installed the island theme in $THEME_DIR"
    if "$HOME/.local/bin/sddm-theme-sync"; then
        note "synced its wallpapers and colours for the monitors in ~/.config/hypr/monitors.json"
    else
        warn "sddm-theme-sync failed; it runs again on the next wallpaper or monitor change"
    fi
    if ! systemctl --user enable --now sddm-theme-sync.path 2>/dev/null; then
        mkdir -p "$HOME/.config/systemd/user/default.target.wants"
        ln -sfn "$HOME/.config/systemd/user/sddm-theme-sync.path" \
            "$HOME/.config/systemd/user/default.target.wants/sddm-theme-sync.path"
    fi
    note "enabled sddm-theme-sync.path (follows wallpaper, palette and monitor changes)"
fi

info "Enabling system services..."
for unit in NetworkManager bluetooth sddm; do
    sudo systemctl enable "$unit" 2>/dev/null && note "enabled $unit" || warn "could not enable $unit"
done
sudo systemctl enable --now power-profiles-daemon.service 2>/dev/null || true
if command -v cupsd >/dev/null 2>&1; then
    sudo systemctl enable --now cups.socket 2>/dev/null && note "enabled cups.socket (printing)"
fi

if systemctl --user is-enabled swaync.service >/dev/null 2>&1; then
    systemctl --user disable --now swaync.service 2>/dev/null \
        && note "disabled swaync.service (quickshell owns notifications)"
fi

info "System done."
