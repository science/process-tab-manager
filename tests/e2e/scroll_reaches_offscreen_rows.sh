#!/usr/bin/env bash
# E2E: with more windows than fit in the sidebar, the mouse wheel scrolls
# the row list, and clicks land on the row drawn under the pointer — up
# to and including rows that start off-screen.
#
# 30 windows -> 30 rows + the (empty) "Tmux Sessions" header, which
# ensure_tmux_system_group appends last on a fresh profile. Rows are
# ITEM_H + ITEM_SPACING = 30 px apart starting at list_top = 38, so at the
# default 600 px height only ~18 fit.
#
# A click on a window row activates that window (_NET_ACTIVE_WINDOW), which
# is how the script tells which row was hit. Row order comes from the
# SIGUSR1 recipe dump.
#
# Tools required: Xvfb, xdotool, xterm, openbox, tmux, scrot, xprop, xdpyinfo.

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

e2e_mktemp_dir HOME_DIR ptm-e2e-home.XXXXXX
SHOTS=$(mktemp -d -t ptm-e2e-shots.XXXXXX)   # kept for debugging
e2e_require xdotool xterm openbox tmux scrot xprop
unset XDG_CACHE_HOME
DUMP="$HOME_DIR/.cache/ptm/recipes-snapshot.md"
LOG=/tmp/ptm-e2e-scroll.log
TAG="scr$$"
N=30
LIST_TOP=38
PITCH=30

e2e_start_xvfb
e2e_start_wm
e2e_extra_cleanup() { pkill -f "xterm -T $TAG" 2>/dev/null || true; }

for n in $(seq -w 1 $N); do xterm -T "$TAG-$n" -geometry 20x2 -e sleep 600 & done
# Wait until openbox has MANAGED all of them (they're in _NET_CLIENT_LIST),
# not merely created: PTM's first refresh must see every window, or the
# late ones land after the Tmux Sessions header and shift the row indexes.
for i in {1..100}; do
    [[ $(xprop -root _NET_CLIENT_LIST | grep -o '0x' | wc -l) -ge $N ]] && break
    sleep 0.1
done
e2e_launch_ptm "$HOME_DIR" "$LOG"
sleep 1
eval "$(xdotool getwindowgeometry --shell "$WID")"
PTM_H=$HEIGHT
echo "[setup] ptm height=$PTM_H"

kill -USR1 "$PTM_PID"
for i in {1..30}; do [[ -s "$DUMP" ]] && break; sleep 0.1; done
mapfile -t ORDER < <(grep -oP "(?<=\*\*Live title:\*\* \`)$TAG-[0-9]+" "$DUMP")
if [[ ${#ORDER[@]} -ne $N ]]; then
    echo "FAIL: expected $N window rows in dump, got ${#ORDER[@]}"
    exit 1
fi

active_title() {
    local w
    w=$(xprop -root _NET_ACTIVE_WINDOW | grep -o '0x[0-9a-f]*')
    xdotool getwindowname "$((w))" 2>/dev/null
}

# click_row_at <y> <expected-row-index> <label>
click_row_at() {
    xdotool mousemove --window "$WID" --sync 100 "$1"; sleep 0.1
    xdotool click 1; sleep 0.4
    local got want=${ORDER[$2]}
    got=$(active_title)
    echo "[diag] $3: clicked y=$1, active='$got', want='$want'"
    if [[ "$got" != "$want" ]]; then
        scrot "$SHOTS/fail-$3.png"
        echo "FAIL: $3 — click activated '$got', expected row $2 ('$want'); screenshots: $SHOTS"
        exit 1
    fi
}

# Baseline (unscrolled): row 5.
click_row_at $((LIST_TOP + 5 * PITCH + 14)) 5 "unscrolled"

# Two wheel notches down = 2 x 2 rows = 120 px: the same spot is now row 9.
xdotool mousemove --window "$WID" --sync 100 300
xdotool click 5 click 5; sleep 0.3
click_row_at $((LIST_TOP + 5 * PITCH + 14)) 9 "two-notches"

# Wheel far past the end: clamps at the bottom. The last row is the Tmux
# Sessions header; its bottom sits SCROLL_BOTTOM_PAD + ITEM_SPACING (8 px)
# above the window bottom, so the last WINDOW row is the one above it.
xdotool mousemove --window "$WID" --sync 100 300
for i in {1..15}; do xdotool click 5; done; sleep 0.3
scrot "$SHOTS/scrolled-bottom.png"
LAST_TOP=$((PTM_H - 8 - 28))
click_row_at $((LAST_TOP - PITCH + 14)) $((N - 1)) "bottom"

# Wheel back to the top: row 0 is under the same spot it started at.
xdotool mousemove --window "$WID" --sync 100 300
for i in {1..15}; do xdotool click 4; done; sleep 0.3
click_row_at $((LIST_TOP + 14)) 0 "back-to-top"

echo "PASS: wheel scrolls the list and clicks hit the row under the pointer"
echo "      screenshots: $SHOTS"
exit 0
