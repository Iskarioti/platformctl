#Requires -Version 7.0
param([switch]$Quiet)

$ErrorActionPreference = "Stop"
$Root = Resolve-Path (Join-Path $PSScriptRoot "..\..")

function Copy-ManagedFile {
    param([string]$Source, [string]$Destination)

    $SourcePath = Join-Path $Root $Source
    $DestParent = Split-Path -Parent $Destination
    if ($DestParent) { New-Item -ItemType Directory -Path $DestParent -Force | Out-Null }

    if (Test-Path $Destination) {
        $SourceHash = (Get-FileHash $SourcePath -Algorithm SHA256).Hash
        $DestHash = (Get-FileHash $Destination -Algorithm SHA256).Hash
        if ($SourceHash -eq $DestHash) {
            if (-not $Quiet) { Write-Host "UNCHANGED $Destination" }
            return
        }
        Copy-Item $Destination "$Destination.backup.$(Get-Date -Format yyyyMMdd-HHmmss)" -Force
    }

    Copy-Item $SourcePath $Destination -Force
    if (-not $Quiet) { Write-Host "COPIED    $Destination" }
}

Copy-ManagedFile "shell\oh-my-posh\tokyonight-architect.omp.json" `
    (Join-Path $HOME ".config\oh-my-posh\tokyonight-architect.omp.json")

Copy-ManagedFile "shell\powershell\Microsoft.PowerShell_profile.ps1" $PROFILE

# Alacritty (installed on Windows via windows/10-install-tools.ps1 and pinned
# to Start - see docs/desktop-appearance.md) reads its config from Roaming
# AppData on Windows, unlike the POSIX side's ~/.config/alacritty/ - this was
# a real gap (confirmed live, 2026-09-14): the config was already deployed to
# WSL/macOS via scripts/posix/apply.sh but never to Windows's own Alacritty,
# which was silently running on defaults instead of the ported .dotfiles
# config (see shell/alacritty/architect.alacritty.toml's own header for the
# porting details and the two deliberate deviations from the source).
Copy-ManagedFile "shell\alacritty\architect.alacritty.toml" `
    (Join-Path $env:APPDATA "alacritty\alacritty.toml")

# VS Code
$VsCodeSettings = Join-Path $env:APPDATA "Code\User\settings.json"
Copy-ManagedFile "vscode\settings.json" $VsCodeSettings

# Windows Terminal: locate stable/preview/unpackaged settings folder.
$Candidates = @(
    (Join-Path $env:LOCALAPPDATA "Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json"),
    (Join-Path $env:LOCALAPPDATA "Packages\Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe\LocalState\settings.json"),
    (Join-Path $env:LOCALAPPDATA "Microsoft\Windows Terminal\settings.json")
)
$TerminalTarget = $Candidates | Where-Object { Test-Path (Split-Path -Parent $_) } | Select-Object -First 1
if ($TerminalTarget) {
    Copy-ManagedFile "windows-terminal\settings.json" $TerminalTarget
}

# Fleet-awareness groundwork: `rename-device` already enforces a LAP-/DSK-
# naming convention anticipating more than one machine, but nothing
# actually recorded which host last applied config, or when - no signal at
# all if a second machine ever joins. Stamped per-hostname so multiple
# machines never clobber each other's record - but real bug found live
# immediately: hostname ALONE collides on every machine this repo targets,
# since Windows and its own WSL distro report the identical hostname, and
# both apply.ps1 and apply.sh write here. Filename includes platform too.
$StateDir = Join-Path $Root ".state"
New-Item -ItemType Directory -Force -Path $StateDir | Out-Null
$LastApplyPath = Join-Path $StateDir ("last-apply-{0}-windows.json" -f $env:COMPUTERNAME)
@{
    hostname     = $env:COMPUTERNAME
    platform     = "Windows"
    version      = (Get-Content (Join-Path $Root "VERSION") -Raw).Trim()
    appliedAtUtc = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
} | ConvertTo-Json | Set-Content -LiteralPath $LastApplyPath -Encoding utf8

if (-not $Quiet) {
    Write-Host "Windows configuration applied using Copy-Item only." -ForegroundColor Green
}
