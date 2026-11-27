#!/usr/bin/env bash
# Verify the bootstrapped tmux + ghostty setup. Runs against isolated tmux
# servers, so it never touches a live session.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
export TMUX_TMPDIR="$(mktemp -d)"
unset TMUX
trap 'tmux -L outer kill-server 2>/dev/null; tmux -L inner kill-server 2>/dev/null; tmux -L launch kill-server 2>/dev/null; rm -rf "$TMUX_TMPDIR"' EXIT

pass=0 fail=0 skip=0
ok() { printf '  \033[32m✓\033[0m %s\n' "$1"; pass=$((pass + 1)); }
no() { printf '  \033[31m✗\033[0m %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; fail=$((fail + 1)); }
na() { printf '  \033[33m-\033[0m %s (skipped: %s)\n' "$1" "$2"; skip=$((skip + 1)); }
eq() { [ "$2" = "$3" ] && ok "$1" || no "$1" "expected '$3', got '$2'"; }
section() { printf '\n%s\n' "$1"; }

# Poll until "$@" succeeds (~3s).
wait_for() { for _ in $(seq 30); do "$@" && return 0; sleep 0.1; done; return 1; }

section "links"
for pair in "tmux/.tmux.conf:$HOME/.tmux.conf" "tmux/launch.sh:$HOME/.local/bin/tmux-launch" "ghostty/config:$CONFIG_HOME/ghostty/config"; do
	src="$REPO/${pair%%:*}" dst="${pair#*:}"
	eq "$dst" "$(readlink "$dst" 2>/dev/null)" "$src"
done

section "tmux"
command -v tmux >/dev/null || { no "tmux installed"; exit 1; }
ok "tmux installed ($(tmux -V))"

err=$(tmux -L inner -f /dev/null new -d -s probe \; source-file "$HOME/.tmux.conf" 2>&1) &&
	ok "config loads without errors" || no "config loads without errors" "$err"
tmux -L inner kill-server 2>/dev/null

infocmp tmux-256color >/dev/null 2>&1 && ok "tmux-256color terminfo present" ||
	no "tmux-256color terminfo present" "install ncurses-term (apt) / ncurses (brew)"

# Outer server plays the terminal; inner server runs the real config attached
# inside it, so keystrokes and mouse bytes go through a real tmux client.
tmux -L outer -f /dev/null new -d -s term -x 120 -y 40 \
	"TERM=xterm-256color tmux -L inner -f '$HOME/.tmux.conf' new -s main 'seq 1 500; exec sh'"
inner() { tmux -L inner "$@"; }
wait_for inner has-session -t main 2>/dev/null || { no "inner tmux started"; exit 1; }
wait_for [ "$(inner list-clients 2>/dev/null | wc -l)" -ge 1 ]

eq "prefix is C-a" "$(inner show -gv prefix)" "C-a"
eq "C-b unbound" "$(inner list-keys -T prefix 2>/dev/null | grep -c 'C-b send-prefix')" "0"
eq "mouse on" "$(inner show -gv mouse)" "on"
eq "vi copy mode" "$(inner show -gwv mode-keys)" "vi"
eq "windows start at 1" "$(inner show -gv base-index)" "1"
eq "escape-time 0" "$(inner show -sv escape-time)" "0"

before=$(inner list-windows -t main | wc -l)
tmux -L outer send-keys -t term C-a c
wait_for [ "$(inner list-windows -t main | wc -l)" -gt "$before" ] &&
	ok "C-a c opens a window" || no "C-a c opens a window"

inner select-window -t main:1
wait_for [ "$(inner display -p -t main '#{history_size}')" -gt 0 ]
# SGR mouse wheel-up at column 10, row 10
tmux -L outer send-keys -t term -l $'\e[<64;10;10M'
wait_for [ "$(inner display -p -t main '#{pane_in_mode}')" = 1 ] &&
	ok "mouse wheel scrolls into copy mode" || no "mouse wheel scrolls into copy mode"
tmux -L outer send-keys -t term -l $'\e[<64;10;10M'
wait_for [ "$(inner display -p -t main '#{scroll_position}')" -gt 0 ] 2>/dev/null &&
	ok "wheel moved scrollback" || no "wheel moved scrollback"
tmux -L outer send-keys -t term C-a v
wait_for [ "$(inner list-panes -t main | wc -l)" -eq 2 ] &&
	ok "C-a v splits pane" || no "C-a v splits pane"

tmux -L outer kill-server 2>/dev/null
inner kill-server 2>/dev/null

section "launcher"
fixture="$TMUX_TMPDIR/sessions.conf"
printf 'session: t1\nwindow: a\nwindow: b | dir=/tmp\nsession: t2\nwindow: c\n' >"$fixture"
# Point the launcher at an isolated server via $TMUX
tmux -L launch -f "$HOME/.tmux.conf" new -d -s seed
sock=$(tmux -L launch display -p '#{socket_path}')
TMUX="$sock,0,0" "$HOME/.local/bin/tmux-launch" "$fixture" </dev/null >/dev/null 2>&1
tmux -L launch kill-session -t seed
eq "creates sessions from config" "$(tmux -L launch ls -F '#S' 2>/dev/null | sort | tr '\n' ' ')" "t1 t2 "
eq "creates windows from config" "$(tmux -L launch list-windows -t t1 -F '#W' 2>/dev/null | tr '\n' ' ')" "a b "

section "shell"
for rc in "$HOME/.zshrc" "$HOME/.bashrc"; do
	[ -f "$rc" ] || continue
	grep -qF "$REPO/shell/aliases.sh" "$rc" && ok "$rc sources aliases" || no "$rc sources aliases"
done
for sh in bash zsh; do
	command -v "$sh" >/dev/null || { na "c2c in $sh" "$sh not installed"; continue; }
	# shellcheck disable=SC2016
	(cd /tmp && "$sh" -c '. "$1"; out=$2; clip() { cat >"$out"; }; c2c >/dev/null' _ "$REPO/shell/aliases.sh" "$TMUX_TMPDIR/clip")
	eq "c2c copies \$PWD in $sh" "$(cat "$TMUX_TMPDIR/clip")" "$(cd /tmp && pwd)"
done

section "ghostty"
cfg="$CONFIG_HOME/ghostty/config"
grep -q '^command = ~/.local/bin/tmux-launch' "$cfg" && ok "launches tmux via tmux-launch" || no "launches tmux via tmux-launch"
grep -Eq '^mouse-scroll-multiplier *= *0' "$cfg" && no "scroll not disabled" || ok "scroll not disabled"
ghostty_bin=$(command -v ghostty || ls /Applications/Ghostty.app/Contents/MacOS/ghostty 2>/dev/null)
if [ -n "$ghostty_bin" ]; then
	err=$("$ghostty_bin" +validate-config --config-file="$cfg" 2>&1) &&
		ok "ghostty validates config" || no "ghostty validates config" "$err"
else
	na "ghostty validates config" "ghostty not installed"
fi

if command -v shellcheck >/dev/null; then
	section "lint"
	for f in bootstrap.sh tmux/launch.sh test/run.sh test/containers.sh; do
		out=$(shellcheck -S warning "$REPO/$f" 2>&1) && ok "shellcheck $f" || no "shellcheck $f" "$out"
	done
fi

printf '\n%d passed, %d failed, %d skipped\n' "$pass" "$fail" "$skip"
[ "$fail" -eq 0 ]
