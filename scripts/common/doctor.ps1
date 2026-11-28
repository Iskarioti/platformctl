$ErrorActionPreference = "Continue"
$Root = Resolve-Path (Join-Path $PSScriptRoot "..\..")

$Platform = if ($env:OS -eq "Windows_NT") {
    "Windows"
} elseif ($IsMacOS) {
    "macOS"
} elseif ($IsLinux) {
    "Linux"
} else {
    $PSVersionTable.OS
}

Write-Host "=== Workstation Doctor ===" -ForegroundColor Cyan
Write-Host "Repository: $Root"
Write-Host "Version:    $((Get-Content (Join-Path $Root 'VERSION') -Raw).Trim())"
Write-Host "Platform:   $Platform"
Write-Host ""

foreach ($Tool in @("git","gh","code","oh-my-posh","zoxide","fzf","jq","devcontainer")) {
    $Cmd = Get-Command $Tool -ErrorAction SilentlyContinue
    if ($Cmd) {
        Write-Host ("PASS  {0,-12} {1}" -f $Tool, $Cmd.Source)
    } else {
        Write-Warning ("MISS  {0}" -f $Tool)
    }
}

# Security/research/network tools install into ~/.local/bin or the distro's
# own package manager on WSL/Linux/macOS only (Windows dispatches
# "workstation security/research/network" into WSL rather than installing
# anything natively - see docs/security-scanning.md, docs/research-
# computing.md and docs/network-tools.md) - only check them here, not on
# native Windows, to avoid a misleading MISS for tools that were never meant
# to exist there. (Windows still gets Wireshark/nmap natively via winget,
# per windows/10-install-tools.ps1 - that's a separate, deliberate GUI/
# convenience install, not what this doctor check is verifying.)
if ($env:OS -ne "Windows_NT") {
    $env:PATH = "$HOME/.local/bin:$env:PATH"
    Write-Host ""
    Write-Host "Security/research/network toolchains (workstation security|research|network doctor for detail):"
    foreach ($Tool in @("semgrep","gitleaks","trufflehog","trivy","grype","syft","cosign","conftest","checkov","pdflatex","biber","latexmk","pandoc","quarto","pixi","dig","traceroute","mtr","nmap","tcpdump","tshark","nc","iperf3","whois","snmpwalk","ipcalc")) {
        $Cmd = Get-Command $Tool -ErrorAction SilentlyContinue
        if ($Cmd) {
            Write-Host ("PASS  {0,-12} {1}" -f $Tool, $Cmd.Source)
        } else {
            Write-Host ("MISS  {0,-12} run: workstation security|research|network install (or re-run bootstrap)" -f $Tool)
        }
    }
}

if ($env:OS -eq "Windows_NT") {
    Write-Host ""
    Write-Host "PowerShell:"
    Write-Host "  Version:      $($PSVersionTable.PSVersion)"
    Write-Host "  LanguageMode: $($ExecutionContext.SessionState.LanguageMode)"
    Write-Host "  Profile:      $PROFILE"

    if (Get-Command wsl.exe -ErrorAction SilentlyContinue) {
        Write-Host ""
        ((wsl.exe --list --verbose 2>$null) -join "`n") -replace "`0", "" | Write-Host
    }

    Write-Host ""
    Write-Host "Background automation:"
    foreach ($TaskName in @("WorkstationSetupAutoSync", "WorkstationAutoUpgrade")) {
        $Info = Get-ScheduledTaskInfo -TaskName $TaskName -ErrorAction SilentlyContinue
        if (-not $Info) {
            Write-Host ("MISS  {0,-24} not installed" -f $TaskName)
            continue
        }

        # Task Scheduler result codes are signed 32-bit values surfaced as
        # unsigned; 0 is success.
        if ($Info.LastTaskResult -eq 0) {
            Write-Host ("PASS  {0,-24} last run {1}" -f $TaskName, $Info.LastRunTime)
        } else {
            Write-Warning ("FAIL  {0} last run {1} result 0x{2:X8} (next: {3})" `
                -f $TaskName, $Info.LastRunTime, $Info.LastTaskResult, $Info.NextRunTime)
        }
    }
} else {
    Write-Host ""
    Write-Host "Background automation:"

    if ($IsLinux) {
        foreach ($Unit in @("workstation-autosync.timer", "workstation-autoupgrade.timer")) {
            $Active = & systemctl --user is-active $Unit 2>$null
            if ($LASTEXITCODE -ne 0) {
                Write-Host ("MISS  {0,-32} not installed" -f $Unit)
                continue
            }
            $LastResult = & systemctl --user show ($Unit -replace '\.timer$', '.service') `
                --property=Result --value 2>$null
            if ($LastResult -eq "success" -or -not $LastResult) {
                Write-Host ("PASS  {0,-32} {1}" -f $Unit, $Active)
            } else {
                Write-Warning ("FAIL  {0} last result: {1}" -f $Unit, $LastResult)
            }
        }
    } elseif ($IsMacOS) {
        foreach ($Label in @("com.workstation.autosync", "com.workstation.autoupgrade")) {
            $Status = & launchctl list $Label 2>$null
            if ($LASTEXITCODE -ne 0) {
                Write-Host ("MISS  {0,-32} not installed" -f $Label)
            } else {
                Write-Host ("PASS  {0,-32} loaded" -f $Label)
            }
        }
    }
}

Write-Host ""
Write-Host "Cross-domain status (the single view a fully-fledged workstation needs -"
Write-Host "security/research/capacity/labs/templates, not just tool presence):"

# --- Security scan freshness ---
$ScanState = Join-Path $Root ".state\security\last-scan.json"
if (Test-Path $ScanState) {
    $Scan = Get-Content $ScanState -Raw | ConvertFrom-Json
    # ConvertFrom-Json already turns an ISO-8601 "...Z" string into a correctly
    # UTC-kinded [datetime] - found live that re-parsing it via
    # [datetime]::Parse() implicitly stringifies it first using the current
    # culture's month/day order, then reparses that ambiguous string under a
    # different rule, silently swapping month and day (12 Sep <-> 9 Dec) and
    # reporting the scan as 88 days old when it was seconds old. Use the
    # value ConvertFrom-Json already produced correctly instead of touching it.
    $Age = (Get-Date).ToUniversalTime() - $Scan.scannedAtUtc
    $AgeDays = [math]::Floor($Age.TotalDays)
    $State = if ($AgeDays -le 14) { "PASS" } else { "WARN" }
    Write-Host ("{0}  {1,-18} {2}d ago against '{3}', {4} tool(s) reported findings" `
        -f $State, "security scan", $AgeDays, $Scan.target, $Scan.findingsCount)
} else {
    Write-Host ("{0}  {1,-18} never run - workstation security scan ." -f "WARN", "security scan")
}

# --- Upgrade skip-streak: this exact regression (a container-presence check
# silently neutering autoupgrade for weeks/months, unnoticed because nothing
# ever surfaced it) has now happened TWICE - 2026-10-20 (dev-redis/
# dev-redisinsight) and 2026-11-11 (k3d-platform-labs-*/ollama-local, found
# live: 10 of the last 13 daily logs never reached "upgrade completed").
# Both were fixed at the root cause, but a regression class that has
# recurred twice deserves a standing tripwire, not just a one-off fix.
$UpgradeLogs = Get-ChildItem -Path (Join-Path $Root ".state") -Filter "upgrade-*.log" -ErrorAction SilentlyContinue |
    Sort-Object Name -Descending | Select-Object -First 10
if ($UpgradeLogs.Count -gt 0) {
    $SkipStreak = 0
    $Checked = 0
    foreach ($LogFile in $UpgradeLogs) {
        $Checked++
        $Content = Get-Content -LiteralPath $LogFile.FullName -Raw -ErrorAction SilentlyContinue
        if ($Content -and $Content -match "upgrade completed") { break }
        $SkipStreak++
    }
    $UpgradeState = if ($SkipStreak -ge 5) { "WARN" } else { "PASS" }
    Write-Host ("{0}  {1,-18} {2} consecutive run(s) with no completion (of last {3} checked)" `
        -f $UpgradeState, "upgrade history", $SkipStreak, $Checked)
}

# --- DR drill freshness - same staleness idiom as the security scan above.
# `.state/dr-drill-YYYY-MM-DD.log` has existed since 2026-09-12 with exactly
# one entry ever - this just gives that fact a visible home in doctor
# instead of requiring someone to remember to go look in .state/ by hand.
$DrDrillLogs = Get-ChildItem -Path (Join-Path $Root ".state") -Filter "dr-drill-*.log" -ErrorAction SilentlyContinue |
    Sort-Object Name -Descending
if ($DrDrillLogs.Count -gt 0) {
    if ($DrDrillLogs[0].Name -match 'dr-drill-(\d{4}-\d{2}-\d{2})\.log') {
        $DrillDate = [datetime]::ParseExact($Matches[1], "yyyy-MM-dd", $null)
        $DrillAgeDays = [math]::Floor(((Get-Date) - $DrillDate).TotalDays)
        $DrillState = if ($DrillAgeDays -le 30) { "PASS" } else { "WARN" }
        Write-Host ("{0}  {1,-18} {2}d ago - workstation dr-drill" -f $DrillState, "dr drill", $DrillAgeDays)
    }
} else {
    Write-Host ("{0}  {1,-18} never run - workstation dr-drill" -f "WARN", "dr drill")
}

# --- Desktop appearance registry drift (Windows-only - no registry on
# Linux/macOS to drift; see windows\43-configure-taskbar-appearance.ps1
# -Check for the per-key breakdown this summarizes). ---
if ($env:OS -eq "Windows_NT") {
    $AppearanceScript = Join-Path $Root "windows\43-configure-taskbar-appearance.ps1"
    if (Test-Path -LiteralPath $AppearanceScript) {
        & pwsh -NoLogo -NoProfile -File $AppearanceScript -Check *> $null
        if ($LASTEXITCODE -eq 0) {
            Write-Host ("{0}  {1,-18} matches expected values - 43-configure-taskbar-appearance.ps1 -Check" -f "PASS", "appearance")
        } else {
            Write-Host ("{0}  {1,-18} drifted from expected values - 43-configure-taskbar-appearance.ps1 -Check" -f "WARN", "appearance")
        }
    }
}

# --- Capacity ---
if ($env:OS -eq "Windows_NT") {
    $SystemDrive = Get-PSDrive -Name ($Root.Path.Substring(0,1)) -ErrorAction SilentlyContinue
    if ($SystemDrive) {
        $FreePct = [math]::Round(($SystemDrive.Free / ($SystemDrive.Used + $SystemDrive.Free)) * 100)
        $DiskState = if ($FreePct -lt 10) { "WARN" } else { "PASS" }
        Write-Host ("{0}  {1,-18} {2}% free on {3}:" -f $DiskState, "disk", $FreePct, $SystemDrive.Name)
    }
    $Os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
    if ($Os) {
        $FreeMemMB = [math]::Round($Os.FreePhysicalMemory / 1024)
        $MemState = if ($FreeMemMB -lt 512) { "WARN" } else { "PASS" }
        Write-Host ("{0}  {1,-18} {2} MB free" -f $MemState, "memory", $FreeMemMB)
    }
} else {
    $DiskLine = (df -k $Root.Path 2>$null | Select-Object -Last 1) -split '\s+'
    if ($DiskLine.Count -ge 5) {
        $FreePct = 100 - [int]($DiskLine[4] -replace '%', '')
        $DiskState = if ($FreePct -lt 10) { "WARN" } else { "PASS" }
        Write-Host ("{0}  {1,-18} {2}% free" -f $DiskState, "disk", $FreePct)
    }
    if ($IsLinux) {
        $MemLine = (free -m 2>$null | Select-String "^Mem:") -replace '\s+', ' '
        if ($MemLine) {
            $Fields = "$MemLine".Split(' ')
            if ($Fields.Count -ge 7) {
                $FreeMemMB = [int]$Fields[6]
                $MemState = if ($FreeMemMB -lt 512) { "WARN" } else { "PASS" }
                Write-Host ("{0}  {1,-18} {2} MB available" -f $MemState, "memory", $FreeMemMB)
            }
        }
    }
}

# --- Labs currently up ---
if (Get-Command k3d -ErrorAction SilentlyContinue) {
    $Clusters = & k3d cluster list --no-headers 2>$null
    if ($Clusters) {
        Write-Host ("PASS  {0,-18} k3d cluster(s) present - workstation lab status <name>" -f "labs")
    } else {
        Write-Host ("INFO  {0,-18} no k3d clusters (workstation lab list)" -f "labs")
    }
}

# --- Dev-service drift against development/catalog.json ---
# Docker only exists inside WSL on this architecture (docs/adr/0002) - this
# doctor.ps1 process itself runs as native Windows pwsh, so dispatch through
# wsl.exe rather than assume docker is somehow on the Windows PATH.
if ($env:OS -eq "Windows_NT") {
    if (Get-Command wsl.exe -ErrorAction SilentlyContinue) {
        $DriftPolicy = Get-Content (Join-Path $Root "policy\development.json") -Raw | ConvertFrom-Json
        $DriftDistro = $DriftPolicy.windows.wslDistribution
        $RunningCount = (wsl.exe -d $DriftDistro -- bash -lc 'docker ps --filter "name=^dev-" --format "{{.Names}}" 2>/dev/null | wc -l' 2>$null | Select-Object -Last 1)
        if ($RunningCount -and [int]$RunningCount -gt 0) {
            wsl.exe -d $DriftDistro -- bash -lc 'workstation drift-check' *> $null
            if ($LASTEXITCODE -eq 0) {
                Write-Host ("PASS  {0,-18} {1} running dev-service(s), none drifted from development/catalog.json" -f "drift", $RunningCount)
            } else {
                Write-Host ("WARN  {0,-18} running dev-service(s) don't match development/catalog.json - workstation drift-check" -f "drift")
            }
        }
    }
} elseif (Get-Command docker -ErrorAction SilentlyContinue) {
    $RunningCount = (docker ps --filter "name=^dev-" --format "{{.Names}}" 2>$null | Measure-Object -Line).Lines
    if ($RunningCount -gt 0) {
        & bash (Join-Path $Root "scripts/posix/drift-check.sh") *> $null
        if ($LASTEXITCODE -eq 0) {
            Write-Host ("PASS  {0,-18} {1} running dev-service(s), none drifted from development/catalog.json" -f "drift", $RunningCount)
        } else {
            Write-Host ("WARN  {0,-18} running dev-service(s) don't match development/catalog.json - workstation drift-check" -f "drift")
        }
    }
}

# --- Template drift across every governed project this machine knows about ---
$TemplateCatalogPath = Join-Path $Root "templates\catalog.json"
$PolicyPath = Join-Path $Root "policy\development.json"
if ((Test-Path $TemplateCatalogPath) -and (Test-Path $PolicyPath)) {
    $Catalog = (Get-Content $TemplateCatalogPath -Raw | ConvertFrom-Json).templates
    $Policy = Get-Content $PolicyPath -Raw | ConvertFrom-Json
    $Outdated = 0
    $Total = 0
    foreach ($ProjRootRaw in $Policy.projectRoots) {
        $ProjRoot = $ProjRootRaw -replace '^~', $HOME
        if (-not (Test-Path $ProjRoot)) { continue }
        Get-ChildItem -Path $ProjRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
            $MetaPath = Join-Path $_.FullName ".platformctl\project.json"
            if (Test-Path $MetaPath) {
                $Total++
                $Meta = Get-Content $MetaPath -Raw | ConvertFrom-Json
                $Entry = $Catalog.($Meta.template)
                if ($Entry -and $Meta.templateVersion -ne $Entry.version) { $Outdated++ }
            }
        }
    }
    if ($Total -gt 0) {
        $TplState = if ($Outdated -gt 0) { "WARN" } else { "PASS" }
        Write-Host ("{0}  {1,-18} {2}/{3} project(s) on an outdated template version" `
            -f $TplState, "templates", $Outdated, $Total)
    }
}

# --- Fleet awareness: every host that has ever applied this repo's config,
# and when - see scripts/windows/apply.ps1's comment for why this exists.
$LastApplyFiles = Get-ChildItem -Path (Join-Path $Root ".state") -Filter "last-apply-*.json" -ErrorAction SilentlyContinue
if ($LastApplyFiles.Count -gt 0) {
    foreach ($ApplyFile in ($LastApplyFiles | Sort-Object Name)) {
        $ApplyInfo = Get-Content -LiteralPath $ApplyFile.FullName -Raw | ConvertFrom-Json
        Write-Host ("INFO  {0,-18} {1} ({2}) applied v{3} at {4}" `
            -f "fleet", $ApplyInfo.hostname, $ApplyInfo.platform, $ApplyInfo.version, $ApplyInfo.appliedAtUtc)
    }
}

Write-Host ""
git -C $Root status --short

# doctor is informational-only - it should never fail the calling process
# based on some incidental internal command's exit code (previously this
# just fell through to whatever `git status` happened to set $LASTEXITCODE
# to - reliable in practice, but not a deliberate contract). Explicit now,
# so a future CI job asserting "doctor exits 0" is testing something real.
exit 0
