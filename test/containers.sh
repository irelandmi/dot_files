#!/usr/bin/env bash
# Bootstrap from scratch in fresh Linux containers and run the harness.
# ubuntu doubles as the Windows/WSL target.
# Usage: test/containers.sh [image ...]
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUNTIME="${CONTAINER_RUNTIME:-$(command -v docker || command -v podman)}"
[ -n "$RUNTIME" ] || { echo "docker or podman required" >&2; exit 1; }

images=("$@")
[ ${#images[@]} -eq 0 ] && images=(ubuntu:24.04 debian:12 fedora:41)

failed=()
for image in "${images[@]}"; do
	printf '\n\033[1m━━ %s ━━\033[0m\n' "$image"
	# Repo is mounted read-only to prove bootstrap never writes into it
	"$RUNTIME" run --rm -v "$REPO:/dot_files:ro" -e TERM=xterm-256color "$image" \
		bash -c '/dot_files/bootstrap.sh --install && /dot_files/test/run.sh' ||
		failed+=("$image")
done

printf '\n'
[ ${#failed[@]} -eq 0 ] && echo "all containers passed" || { echo "failed: ${failed[*]}"; exit 1; }
