#!/usr/bin/env bash
# Link tmux + ghostty config into $HOME. Works on macOS, Linux and WSL.
# Usage: ./bootstrap.sh [--install]   (--install also installs packages)
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
INSTALL=0
[ "${1:-}" = "--install" ] && INSTALL=1

log() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }

detect_os() {
	case "$(uname -s)" in
	Darwin) echo mac ;;
	Linux) grep -qi microsoft /proc/version 2>/dev/null && echo wsl || echo linux ;;
	*) echo unknown ;;
	esac
}

sudo_() { if [ "$(id -u)" -eq 0 ]; then "$@"; else sudo "$@"; fi; }

install_packages() {
	case "$OS" in
	mac)
		command -v brew >/dev/null || { echo "install Homebrew first: https://brew.sh" >&2; exit 1; }
		brew install tmux
		brew list --cask ghostty >/dev/null 2>&1 || brew install --cask ghostty
		;;
	linux | wsl)
		if command -v apt-get >/dev/null; then
			sudo_ apt-get update -qq
			sudo_ env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq tmux ncurses-term >/dev/null
		elif command -v dnf >/dev/null; then
			sudo_ dnf install -y -q tmux ncurses
		elif command -v pacman >/dev/null; then
			sudo_ pacman -Sy --noconfirm --needed tmux ncurses
		else
			echo "no supported package manager, install tmux manually" >&2
		fi
		[ "$OS" = linux ] && ! command -v ghostty >/dev/null &&
			log "ghostty not found, install it from https://ghostty.org/download"
		;;
	esac
}

# Symlink $1 (repo-relative) to $2, backing up any real file already there.
link() {
	local src="$REPO/$1" dst="$2"
	mkdir -p "$(dirname "$dst")"
	if [ -L "$dst" ] && [ "$(readlink "$dst")" = "$src" ]; then
		return
	fi
	if [ -e "$dst" ] || [ -L "$dst" ]; then
		mv "$dst" "$dst.bak.$(date +%Y%m%d%H%M%S)"
		log "backed up existing $dst"
	fi
	ln -s "$src" "$dst"
	log "linked $dst -> $src"
}

OS="$(detect_os)"
log "os: $OS"
[ "$INSTALL" -eq 1 ] && install_packages

link tmux/.tmux.conf "$HOME/.tmux.conf"
link tmux/launch.sh "$HOME/.local/bin/tmux-launch"
link ghostty/config "$CONFIG_HOME/ghostty/config"

# Source shared aliases from each shell rc, once
for rc in "$HOME/.zshrc" "$HOME/.bashrc"; do
	line="[ -f \"$REPO/shell/aliases.sh\" ] && . \"$REPO/shell/aliases.sh\""
	[ -f "$rc" ] || [ "$rc" = "$HOME/.zshrc" ] || continue
	grep -qF "$REPO/shell/aliases.sh" "$rc" 2>/dev/null && continue
	printf '\n%s\n' "$line" >>"$rc"
	log "added aliases to $rc"
done

if command -v tmux >/dev/null && tmux info >/dev/null 2>&1; then
	tmux source-file "$HOME/.tmux.conf" && log "reloaded running tmux server"
fi

log "done, verify with: $REPO/test/run.sh"
