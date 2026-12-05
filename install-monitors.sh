#!/bin/bash

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

require_not_root

DETECT="$HOME/.config/hypr/scripts/monitors.py"
[ -x "$DETECT" ] || die "missing $DETECT — run ./install.sh desktop first"

info "Recording this machine's monitors..."
"$DETECT" --detect | sed 's/^/    /'
note "saved to ~/.config/hypr/monitors.json; every login and hotplug keeps it current"

info "Monitors done."
