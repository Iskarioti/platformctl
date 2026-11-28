$ErrorActionPreference = "Stop"
$Root = Resolve-Path (Join-Path $PSScriptRoot "..\..")

# Real bug found 2026-10-20, confirmed in actual GitHub Actions run history:
# the bare call-operator form `& (Join-Path ...)` used here previously does
# NOT reliably invoke a .ps1 file by path string in this environment -
# reproduces identically on ubuntu-latest, macos-latest AND a real Windows
# machine (ruling out any single-OS or single-machine cause - e.g. not a
# Windows-only AppLocker/WDAC artifact, which was this repo's first, WRONG
# guess last session). `Get-Command <path>.ps1` fails to resolve the exact
# same path the same way, while `pwsh -File <path>` (the subprocess
# pattern used EVERYWHERE ELSE in this repo - setup.ps1's Invoke-RepoScript,
# platform/windows/bootstrap.ps1's Run function, etc.) succeeds every time
# this was tested.
#
# SECOND real bug found 2026-11-11, same symptom, different cause: the fix
# above was first written as `pwsh.exe -File`, which still only resolves on
# Windows - ubuntu-latest/macos-latest have no file literally named
# "pwsh.exe", only "pwsh". That silently kept "Dry-run setup engine" failing
# on macOS/Linux CI for 3 more weeks after the first fix, actually because
# setup.ps1's own Invoke-RepoScript (which launches THIS file) had the exact
# same `pwsh.exe` bug and threw before this file's body ever ran - see
# setup.ps1 for that fix. Both call sites now use bare "pwsh" (no .exe),
# matching scripts/posix/workstation.sh's already-correct cross-platform
# pattern. Lesson: a fix verified only on this Windows machine can still be
# wrong for Linux/macOS - re-check the actual CI run result, don't assume.
& pwsh -NoLogo -NoProfile -File (Join-Path $Root "scripts\ci\validate.ps1")
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

$Platform = if ($env:OS -eq "Windows_NT") {
    "Windows"
} elseif ($IsMacOS) {
    "macOS"
} elseif ($IsLinux) {
    "Linux"
} else {
    $PSVersionTable.OS
}

Write-Host "DRY RUN"
Write-Host "OS:   $Platform"
Write-Host "Repo: $Root"
Write-Host "Would install platform packages, fonts, shell configuration, editor config,"
Write-Host "git hooks, global workstation command and autosync service."
