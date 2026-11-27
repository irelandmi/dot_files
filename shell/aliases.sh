# Shared shell aliases/functions, sourced from ~/.zshrc and ~/.bashrc by bootstrap.sh

# Copy stdin to the system clipboard, falling back to OSC 52 (works in ghostty, tmux and over ssh)
clip() {
	if command -v pbcopy >/dev/null 2>&1; then pbcopy
	elif command -v clip.exe >/dev/null 2>&1; then clip.exe
	elif [ -n "${WAYLAND_DISPLAY:-}" ] && command -v wl-copy >/dev/null 2>&1; then wl-copy
	elif [ -n "${DISPLAY:-}" ] && command -v xclip >/dev/null 2>&1; then xclip -selection clipboard
	else
		local seq
		seq="\033]52;c;$(base64 | tr -d '\n')\a"
		[ -n "${TMUX:-}" ] && seq="\033Ptmux;\033${seq}\033\\"
		printf '%b' "$seq" >/dev/tty
	fi
}

c2c() { printf '%s' "$PWD" | clip && echo "copied $PWD"; }
