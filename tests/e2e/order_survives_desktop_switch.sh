#!/usr/bin/env bash
# E2E reproducer: the sidebar's ungrouped row order must survive (a) a
# desktop round trip and (b) a window-manager restart.
#
# Bug: refresh_items treated "window not on the current desktop" and
# "window briefly missing from _NET_CLIENT_LIST" (WM restart) the same as
# "window closed" — it evicted the row's display_order slot, then on return
# re-appended every evicted row in HashSet iteration order, scrambling the
# user's arrangement.
#
# Sidebar order is read from the SIGUSR1 recipe dump, which lists windows
# in display-row order.
#
# Pass: order after each round trip equals order before it.
# Tools required: Xvfb, xdotool, xterm, openbox, wmctrl, xdpyinfo.

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

e2e_mktemp_dir HOME_DIR ptm-e2e-home.XXXXXX
e2e_require xdotool xterm openbox wmctrl
unset XDG_CACHE_HOME   # dump lands in $HOME_DIR/.cache/ptm
DUMP="$HOME_DIR/.cache/ptm/recipes-snapshot.md"
LOG=/tmp/ptm-e2e-order.log
TAG="ord$$"

e2e_start_xvfb
e2e_start_wm

e2e_extra_cleanup() { pkill -f "xterm -T $TAG" 2>/dev/null || true; }

for n in 1 2 3 4 5 6; do xterm -T "$TAG-W$n" -e sleep 600 & done
for i in {1..40}; do
    [[ $(xdotool search --name "^$TAG-W" 2>/dev/null | wc -l) -ge 6 ]] && break
    sleep 0.1
done
e2e_launch_ptm "$HOME_DIR" "$LOG"
sleep 1

# order — print the sidebar's window titles, in row order.
order() {
    rm -f "$DUMP"
    kill -USR1 "$PTM_PID"
    local i
    for i in {1..30}; do [[ -s "$DUMP" ]] && break; sleep 0.1; done
    grep -oP "(?<=\*\*Live title:\*\* \`)$TAG-W[0-9]" "$DUMP" | sed "s/^$TAG-//" | tr '\n' ' '
}

check() {  # check <label> <before> <after>
    echo "[diag] $1 before: $2"
    echo "[diag] $1 after:  $3"
    if [[ "$3" != "$2" ]]; then
        echo "FAIL: sidebar order changed across $1"
        tail -20 "$LOG" | sed 's/^/    /'
        exit 1
    fi
    if [[ $(wc -w <<<"$3") -ne 6 ]]; then
        echo "FAIL: expected 6 rows after $1, got: $3"
        exit 1
    fi
}

# ── (a) desktop round trip ──
BEFORE=$(order)
wmctrl -s 1; sleep 0.3
# Opening a window here changes _NET_CLIENT_LIST, forcing a refresh while
# the six windows are off-desktop (no need to wait for the 5 s poll).
xterm -T "$TAG-away" -e sleep 600 &
AWAY_PID=$!
sleep 1
wmctrl -s 0; sleep 0.3
kill "$AWAY_PID" 2>/dev/null   # closing it forces a refresh back on desktop 0
sleep 1
check "desktop round trip" "$BEFORE" "$(order)"

# ── (b) window-manager restart ──
BEFORE=$(order)
kill "$WM_PID"; wait "$WM_PID" 2>/dev/null
sleep 5.5   # let PTM's 5 s poll refresh while no WM is running
openbox --sm-disable >/dev/null 2>&1 &
WM_PID=$!
sleep 5.5   # and again once the new WM has re-managed the windows
check "WM restart" "$BEFORE" "$(order)"

echo "PASS: sidebar order survived a desktop round trip and a WM restart"
exit 0
