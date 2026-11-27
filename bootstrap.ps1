# Windows: tmux runs inside WSL, so forward to bootstrap.sh there.
# Usage: .\bootstrap.ps1 [--install]
$ErrorActionPreference = 'Stop'

if (-not (Get-Command wsl -ErrorAction SilentlyContinue)) {
	Write-Error 'WSL not found. Run "wsl --install" as admin, reboot, then rerun.'
}

$repo = (wsl wslpath -a ($PSScriptRoot -replace '\\', '/')).Trim()
wsl bash -lc "'$repo/bootstrap.sh' $args && '$repo/test/run.sh'"
exit $LASTEXITCODE
