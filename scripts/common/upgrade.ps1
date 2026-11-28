[CmdletBinding()]
param(
    [string[]]$Scope,
    [switch]$Unattended
)

$ErrorActionPreference = "Continue"
$Root = Resolve-Path (Join-Path $PSScriptRoot "..\..")
$Config = Get-Content (Join-Path $Root "workstation.json") -Raw | ConvertFrom-Json

$StateDir = Join-Path $Root ".state"
New-Item -ItemType Directory -Force -Path $StateDir | Out-Null
$LogPath = Join-Path $StateDir ("upgrade-{0}.log" -f (Get-Date -Format "yyyy-MM-dd"))

# Retention: 56+ of these had piled up with zero rotation, every single one
# since 2026-08-29 - harmless in size, but it's exactly the kind of
# unbounded local state this repo's autosync/autoupgrade logging elsewhere
# already avoids. Prune anything older than 90 days, once per run.
Get-ChildItem -Path $StateDir -Filter "upgrade-*.log" -ErrorAction SilentlyContinue |
    Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-90) } |
    Remove-Item -Force -ErrorAction SilentlyContinue

function Write-Log {
    param([string]$Message)
    $Line = "[{0}] {1}" -f (Get-Date -Format "yyyy-MM-ddTHH:mm:ssK"), $Message
    Write-Host $Line
    Add-Content -LiteralPath $LogPath -Value $Line
}

if (-not $Config.autoUpdate -or -not $Config.autoUpdate.enabled) {
    Write-Log "SKIP: autoUpdate.enabled is false (or unset) in workstation.json."
    exit 0
}

$RequestedScope = if ($Scope -and $Scope.Count -gt 0) { $Scope } else { $Config.autoUpdate.scope }
if (-not $RequestedScope -or $RequestedScope -contains "all") {
    $RequestedScope = @("packages", "vscodeExtensions", "fonts")
}

if ($Unattended) {
    $WindowStart = $Config.autoUpdate.schedule.windowStart
    $WindowEnd = $Config.autoUpdate.schedule.windowEnd

    if ($WindowStart -and $WindowEnd) {
        $Fmt = "HH:mm"
        $Culture = [System.Globalization.CultureInfo]::InvariantCulture
        $Start = [datetime]::ParseExact($WindowStart, $Fmt, $Culture)
        $End = [datetime]::ParseExact($WindowEnd, $Fmt, $Culture)
        $Now = [datetime]::ParseExact((Get-Date -Format $Fmt), $Fmt, $Culture)

        $InWindow = if ($Start -le $End) {
            $Now -ge $Start -and $Now -lt $End
        } else {
            # Window wraps past midnight, e.g. 22:00-06:00.
            $Now -ge $Start -or $Now -lt $End
        }

        if (-not $InWindow) {
            Write-Log "SKIP: outside configured update window ($WindowStart-$WindowEnd)."
            exit 0
        }
    }

    if ($Config.autoUpdate.skipIfContainersRunning) {
        # Original bug found live, 2026-10-20: a blanket "any container
        # running at all = someone's doing active work" check was always
        # true once `dev-redis`/`dev-redisinsight` autostart actually worked
        # (they run 24/7 by design), silently neutering autoupgrade. Fixed
        # then by naming those two containers as an exclusion list.
        #
        # SECOND real bug found 2026-11-11, same symptom: that hardcoded
        # list went stale the moment more always-on baseline infrastructure
        # joined the machine - `k3d-platform-labs-*` (the labs cluster) and
        # `ollama-local` (the shared models runtime) are now ALSO
        # `restart: unless-stopped`, always running, yet weren't in the
        # list. Confirmed live: `docker inspect` on each shows
        # `unless-stopped`, and 10 of the last 13 daily
        # `.state/upgrade-*.log` files never reached "upgrade completed" -
        # the exact same regression, recurring, because a name-based
        # allowlist can never keep up with new baseline services added
        # later. Fixed properly this time: ask Docker itself whether a
        # running container has a persistent restart policy
        # (`unless-stopped`/`always`) - that's precisely what distinguishes
        # deliberate, permanent infrastructure from genuinely ad-hoc active
        # work (a lab someone just spun up, a dev container mid-session),
        # since this repo's own autostart convention always uses
        # `unless-stopped` and a VS Code Dev Container never sets a restart
        # policy at all. Self-healing going forward - no list to maintain.
        $Containers = & docker ps --format "{{.Names}}" 2>$null
        if ($LASTEXITCODE -eq 0) {
            $ActiveContainers = @($Containers | Where-Object {
                $Policy = (& docker inspect $_ --format "{{.HostConfig.RestartPolicy.Name}}" 2>$null)
                $Policy -ne "unless-stopped" -and $Policy -ne "always"
            })
            if ($ActiveContainers.Count -gt 0) {
                Write-Log "SKIP: containers currently running without a persistent restart policy ($($ActiveContainers -join ', ')); not disturbing active work."
                exit 0
            }
        }
    }
}

Write-Log "Starting workstation upgrade. Scope: $($RequestedScope -join ', ')"
$Failures = 0

function Invoke-ScopeScript {
    param(
        [string]$Label,
        [string]$RelativePath,
        [string[]]$Arguments = @()
    )
    $Path = Join-Path $Root $RelativePath
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        Write-Log "SKIP $Label`: script not found: $RelativePath"
        return
    }
    Write-Log "RUN $Label ($RelativePath)"
    & pwsh.exe -NoLogo -NoProfile -File $Path @Arguments 2>&1 | ForEach-Object { Write-Log "  $_" }
    if ($LASTEXITCODE -ne 0) {
        Write-Log "FAIL $Label (exit $LASTEXITCODE)"
        $script:Failures++
    } else {
        Write-Log "DONE $Label"
    }
}

foreach ($Item in $RequestedScope) {
    switch ($Item) {
        "packages" {
            # windows\11-install-native-ai-tools.ps1 (Claude Code, Codex CLI,
            # Claude desktop) deliberately needs no elevation - unlike
            # winget's package list below, run it unconditionally rather
            # than gating it behind the same admin check that's only there
            # because 10-install-tools.ps1 itself requires admin. A
            # non-elevated `workstation upgrade` run should still be able to
            # keep these current/self-healing.
            Invoke-ScopeScript -Label "packages (native AI tools)" -RelativePath "windows\11-install-native-ai-tools.ps1"

            $IsAdmin = ([Security.Principal.WindowsPrincipal] `
                [Security.Principal.WindowsIdentity]::GetCurrent()
            ).IsInRole([Security.Principal.WindowsBuiltinRole]::Administrator)

            if (-not $IsAdmin) {
                Write-Log "SKIP packages: winget package upgrade requires an elevated session (windows/10-install-tools.ps1 requires admin)."
                continue
            }
            # windows\10-install-tools.ps1 itself now reinstates managed app
            # configuration/state (e.g. relaunching Bing Wallpaper if a
            # reinstall stopped it) at its own tail, unconditionally - moved
            # there (2026-09-14) so it's self-contained for ANY caller, not
            # just this one. No separate step needed here any more.
            Invoke-ScopeScript -Label "packages" -RelativePath "windows\10-install-tools.ps1"
        }
        "vscodeExtensions" {
            Invoke-ScopeScript -Label "vscodeExtensions" -RelativePath "scripts\windows\configure-vscode.ps1"
        }
        "fonts" {
            Invoke-ScopeScript -Label "fonts" -RelativePath "windows\41-install-fonts.ps1"
        }
        default {
            Write-Log "SKIP unknown scope item: $Item"
        }
    }
}

Write-Log "workstation upgrade completed. Failures: $Failures"
if ($Failures -gt 0) { exit 1 }
exit 0
