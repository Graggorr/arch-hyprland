#!/usr/bin/env bash
set -euo pipefail

env_only=0
if [[ "${1:-}" == "--env" ]]; then
    env_only=1
    shift
fi
lang="${1:-}"

if [[ "$lang" == "toggle" || "$lang" == "get" || ( -z "$lang" && $env_only -eq 0 ) ]]; then
    cur="$(qs ipc call i18n get 2>/dev/null || true)"
    if [[ "$lang" == "get" || -z "$lang" ]]; then
        echo "${cur:-unknown}"
        exit 0
    fi
    [[ "$cur" == "uk" ]] && lang=en || lang=uk
fi

case "$lang" in
    uk) loc=uk_UA.UTF-8; language=uk:en_US:en ;;
    en) loc=en_US.UTF-8; language=en_US:en ;;
    *) echo "usage: lang-switch [--env] en|uk|toggle|get" >&2; exit 2 ;;
esac

if [[ $env_only -eq 0 ]] && qs ipc call i18n set "$lang" >/dev/null 2>&1; then
    exit 0
fi

assign=("LANGUAGE=$language" "LC_NUMERIC=en_US.UTF-8")
for v in LANG LC_ADDRESS LC_IDENTIFICATION LC_MEASUREMENT LC_MONETARY LC_NAME LC_PAPER LC_TELEPHONE LC_TIME LC_MESSAGES; do
    assign+=("$v=$loc")
done

systemctl --user set-environment "${assign[@]}" 2>/dev/null || true
dbus-update-activation-environment "${assign[@]}" 2>/dev/null || true

if [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] || command -v hyprctl >/dev/null; then
    lua=""
    for a in "${assign[@]}"; do
        lua+="hl.env(\"${a%%=*}\", \"${a#*=}\") "
    done
    hyprctl eval "$lua" >/dev/null 2>&1 || true
fi

if [[ "$lang" == uk ]]; then
    apps="Застосунки" run="Запуск" windows="Вікна" search="Пошук…" pw="Пароль…"
    wl='s/"Lock"/"Заблокувати"/; s/"Logout"/"Вийти"/; s/"Suspend"/"Сон"/; s/"Reboot"/"Перезавантажити"/; s/"Shutdown"/"Вимкнути"/'
else
    apps="Apps" run="Run" windows="Windows" search="Search…" pw="Password…"
    wl=''
fi
cfg="$HOME/.config"
if [[ -d "$cfg/rofi" ]]; then
    printf 'configuration {\n    display-drun: "%s";\n    display-run: "%s";\n    display-window: "%s";\n}\nentry {\n    placeholder: "%s";\n}\n' "$apps" "$run" "$windows" "$search" > "$cfg/rofi/lang.rasi"
fi
if [[ -d "$cfg/hypr" ]]; then
    printf '$PW_HINT = %s\n' "$pw" > "$cfg/hypr/hyprlock-lang.conf"
fi
if [[ -f "$cfg/wlogout/layout.en" ]]; then
    sed "$wl" "$cfg/wlogout/layout.en" > "$cfg/wlogout/layout"
fi

mkdir -p "$HOME/.config/uwsm"
envfile="$HOME/.config/uwsm/env"
tmp="$(mktemp "$envfile.XXXXXX")"
if [[ -f "$envfile" ]]; then
    sed '/^# lang-switch begin$/,/^# lang-switch end$/d' "$envfile" > "$tmp"
fi
{
    echo "# lang-switch begin"
    for a in "${assign[@]}"; do echo "export $a"; done
    echo "# lang-switch end"
} >> "$tmp"
mv "$tmp" "$envfile"
