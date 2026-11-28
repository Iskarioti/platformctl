#Requires -RunAsAdministrator
$ErrorActionPreference = "Stop"

$packages = @(
    @{ Name = "PowerShell 7";       Id = "Microsoft.PowerShell" },
    @{ Name = "Windows Terminal";   Id = "Microsoft.WindowsTerminal" },
    @{ Name = "Visual Studio Code"; Id = "Microsoft.VisualStudioCode" },
    @{ Name = "LibreWolf";          Id = "LibreWolf.LibreWolf" },
    @{ Name = "Alacritty";          Id = "Alacritty.Alacritty" },
    # SkipUpgrade: Bing Wallpaper's winget-advertised "newer" version
    # (2.0.0.1) is durably broken on this class of machine - confirmed live,
    # repeatedly (2026-09-13/14), every retry and every --scope fails with
    # MSI 1603, and the uninstall/reinstall dance to work around it kills the
    # running app every single run for no actual gain (it always falls back
    # to the same 1.1.459 anyway). Skipping the upgrade attempt entirely
    # avoids that pointless churn; the fallback-version logic above stays in
    # the codebase for any OTHER package that hits the same "install
    # technology is different" message for real.
    @{ Name = "Bing Wallpaper";     Id = "Microsoft.BingWallpaper"; SkipUpgrade = "2.0.0.1 is a known-broken winget package (MSI 1603, confirmed repeatedly) - see docs/desktop-appearance.md" },
    @{ Name = "MiKTeX";             Id = "MiKTeX.MiKTeX" },
    @{ Name = "Pandoc";             Id = "JohnMacFarlane.Pandoc" },
    @{ Name = "Quarto";             Id = "Posit.Quarto" },
    @{ Name = "pixi";               Id = "prefix-dev.pixi" },
    @{ Name = "PowerToys";          Id = "Microsoft.PowerToys" },
    @{ Name = "Git";                Id = "Git.Git" },
    @{ Name = "GitHub CLI";         Id = "GitHub.cli" },
    @{ Name = "Azure CLI";          Id = "Microsoft.AzureCLI" },
    @{ Name = "jq";                 Id = "jqlang.jq" },
    @{ Name = "7-Zip";              Id = "7zip.7zip" },
    @{ Name = "Wireshark";          Id = "WiresharkFoundation.Wireshark" },
    @{ Name = "Nmap";               Id = "Insecure.Nmap" },
    @{ Name = "WireGuard";          Id = "WireGuard.WireGuard" },
    @{ Name = "Logi Options+";      Id = "Logitech.OptionsPlus" },
    @{ Name = "Microsoft Teams";    Id = "Microsoft.Teams" },
    @{ Name = "Outlook for Windows"; Id = "Microsoft.Outlook" }
    # @{ Name = "Python 3.14"; Id = "Python.Python.3.14" }

    # Claude Code and Codex CLI moved OFF winget entirely (2026-10-21, "to
    # get the best out of the applications") - see
    # windows/11-install-native-ai-tools.ps1 for the real reasons (confirmed
    # via each vendor's own docs, not guessed): winget installs of these
    # don't auto-update by default, and winget's own upgrade attempt
    # genuinely fails while the tool is running (the "remove: Access is
    # denied" friction the old ProcessName flag here used to work around -
    # removed along with the packages, since there's nothing left for it to
    # guard). The Claude desktop app (Anthropic.Claude) was never managed by
    # this list in the first place and is also now handled by that script.
)

$failed = @()

# Confirmed live (2026-10-20): calling `winget list --id X` once per package
# just to answer "is this already installed" was the single biggest
# bootstrap/upgrade time cost in this script - winget's own process
# activation overhead (COM/MSIX cold-start, roughly 1-3s per invocation) paid
# 22 separate times for a question one unfiltered `winget list` already
# answers for every package at once. Captured here once and matched against
# in-memory below instead. Post-install/upgrade verification further down
# still calls `winget list --id X` individually each time - that genuinely
# needs a fresh read after a mutating operation, this cached snapshot can't
# answer that.
$InstalledListOutput = winget list --source winget 2>$null | Out-String

foreach ($pkg in $packages) {
    Write-Host ""
    Write-Host "=== $($pkg.Name) [$($pkg.Id)] ===" -ForegroundColor Cyan

    # Matches the Id column specifically (Id followed by whitespace) rather
    # than a bare substring search, same conservative idiom already used
    # elsewhere in this file for version-parsing - a package's winget Id is
    # a globally unique dotted identifier, not realistically a substring of
    # an unrelated package's Name column, but matching it as a bare
    # substring would still risk a false positive for a short Id.
    $AlreadyInstalled = $InstalledListOutput -match ([regex]::Escape($pkg.Id) + '\s')
    if ($AlreadyInstalled) {
        Write-Host "Already installed. Checking for upgrade..."

        if ($pkg.ProcessName -and (Get-Process -Name $pkg.ProcessName -ErrorAction SilentlyContinue)) {
            Write-Host "Skipping upgrade - $($pkg.ProcessName) is currently running and would fail to" -ForegroundColor Yellow
            Write-Host "replace its own locked exe (confirmed live: winget reports Access is denied)." -ForegroundColor Yellow
            continue
        }

        if ($pkg.SkipUpgrade) {
            Write-Host "Skipping upgrade - $($pkg.SkipUpgrade)" -ForegroundColor Yellow
            continue
        }

        # Captured (not streamed) so a specific winget message can be detected
        # below - some packages (confirmed live: Bing Wallpaper) report "the
        # install technology is different from the current version installed"
        # instead of actually upgrading, and would otherwise silently never
        # update since the post-upgrade verification below only checks the
        # package is STILL present, which it always is in this case.
        $upgradeOutput = winget upgrade --id $pkg.Id --exact --source winget --silent `
            --accept-package-agreements --accept-source-agreements 2>&1 | Out-String
        Write-Host $upgradeOutput.Trim()

        if ($upgradeOutput -match "install technology is different") {
            # Fallback target must come from WINGET'S OWN CATALOG (`winget show
            # --versions`), NOT the currently-installed version - confirmed live
            # (2026-09-14) that these can diverge: Bing Wallpaper self-updates
            # via its own internal updater independent of winget (observed
            # installed version 1.1.463.0, which winget's catalog has never
            # heard of - only 2.0.0.1 and 1.1.459 are real install targets).
            # The first version reinstall attempt used that drifted version as
            # a fallback, got "No version found matching," and left Bing
            # Wallpaper completely uninstalled with no recovery - a real
            # regression this replaces. The catalog's second-newest entry
            # (skipping whichever "latest" just failed) is what's actually
            # guaranteed installable.
            $versionsOutput = winget show --id $pkg.Id --versions --source winget | Out-String
            $availableVersions = [regex]::Matches($versionsOutput, '(?m)^\s*(\d+(?:\.\d+)+)\s*$') |
                ForEach-Object { $_.Groups[1].Value }
            $fallbackVersion = $availableVersions | Select-Object -Skip 1 -First 1

            Write-Host "Upgrade blocked by differing install technology - uninstalling and" -ForegroundColor Yellow
            Write-Host "reinstalling $($pkg.Name) instead..." -ForegroundColor Yellow
            winget uninstall --id $pkg.Id --exact --source winget --silent | Out-Null
            winget install --id $pkg.Id --exact --source winget --silent `
                --accept-package-agreements --accept-source-agreements

            winget list --id $pkg.Id --exact --source winget 2>$null | Out-Null
            if ($LASTEXITCODE -ne 0 -and $fallbackVersion) {
                Write-Warning "Reinstall failed - falling back to winget's previous catalog version ($fallbackVersion) rather than leaving $($pkg.Name) uninstalled."
                winget install --id $pkg.Id --version $fallbackVersion --exact --source winget --silent `
                    --accept-package-agreements --accept-source-agreements

                winget list --id $pkg.Id --exact --source winget 2>$null | Out-Null
                if ($LASTEXITCODE -ne 0) {
                    Write-Warning "Fallback install also failed - $($pkg.Name) may now be uninstalled. Install it manually: winget install --id $($pkg.Id) --version $fallbackVersion --source winget"
                }
            }
        }

        # winget legitimately returns non-zero here when there's simply no
        # upgrade available - only treat it as a real failure if the package
        # can no longer be found at all afterward.
        winget list --id $pkg.Id --exact --source winget 2>$null | Out-Null
        if ($LASTEXITCODE -ne 0) {
            $failed += $pkg
            Write-Warning "Verification failed for $($pkg.Id)"
        }
        continue
    }

    Write-Host "Installing..."
    winget install --id $pkg.Id --exact --source winget --silent `
        --accept-package-agreements --accept-source-agreements

    if ($LASTEXITCODE -ne 0) {
        # Some MSI installers default to a per-user scope, which this machine's
        # Group Policy blocks outright (MSI error 1934: "User installations are
        # disabled via policy"). Confirmed live (Pandoc, pixi) - retrying with
        # --scope machine (this script already requires an elevated session)
        # installs system-wide instead, which the policy does NOT block. Not a
        # security-control bypass (AGENTS.md rule 3): per-user installs stay
        # exactly as disabled as the policy intends, this just uses the scope
        # the policy still permits.
        Write-Warning "Default install failed for $($pkg.Id) - retrying with --scope machine (per-user installs may be policy-disabled on this device)..."
        winget install --id $pkg.Id --exact --source winget --silent --scope machine `
            --accept-package-agreements --accept-source-agreements

        if ($LASTEXITCODE -ne 0) {
            $failed += $pkg
            Write-Warning "Installation failed for $($pkg.Id)"
            continue
        }
    }

    winget list --id $pkg.Id --exact --source winget 2>$null | Out-Null
    if ($LASTEXITCODE -ne 0) {
        $failed += $pkg
        Write-Warning "Post-install verification failed for $($pkg.Id)"
    }
}

# Sysinternals Suite
#
# Treat an existing installation as success regardless of whether it came
# from the winget community source or Microsoft Store. WinGet may return a
# non-zero code when "install" encounters an already-installed package with
# no available upgrade, which must not fail the workstation bootstrap.

Write-Host ""
Write-Host "=== Sysinternals Suite ===" -ForegroundColor Cyan

$SysinternalsWingetId = "Microsoft.Sysinternals.Suite"
$SysinternalsStoreId  = "9P7KNL5RWT25"
$SysinternalsInstalled = $false

# Check community WinGet package first.
winget list --id $SysinternalsWingetId --exact 2>$null | Out-Null
if ($LASTEXITCODE -eq 0) {
    Write-Host "Sysinternals Suite is already installed [$SysinternalsWingetId]."
    $SysinternalsInstalled = $true
}

# Check Microsoft Store package.
if (-not $SysinternalsInstalled) {
    winget list --id $SysinternalsStoreId --exact 2>$null | Out-Null

    if ($LASTEXITCODE -eq 0) {
        Write-Host "Sysinternals Suite is already installed [$SysinternalsStoreId]."
        $SysinternalsInstalled = $true
    }
}

# Install only when neither package is present.
if (-not $SysinternalsInstalled) {
    Write-Host "Installing Sysinternals Suite..."

    winget install `
        --id $SysinternalsStoreId `
        --exact `
        --source msstore `
        --accept-package-agreements `
        --accept-source-agreements

    # Do not rely only on winget's install exit code.
    # Verify actual installed state after the operation.
    winget list --id $SysinternalsStoreId --exact 2>$null | Out-Null

    if ($LASTEXITCODE -eq 0) {
        Write-Host "Sysinternals Suite installed successfully."
        $SysinternalsInstalled = $true
    }
}

if (-not $SysinternalsInstalled) {
    $failed += @{
        Name = "Sysinternals Suite"
        Id   = $SysinternalsStoreId
    }

    Write-Warning "Sysinternals Suite could not be verified as installed."
    Write-Warning "Installer security/hash validation was not bypassed."
}

Write-Host ""
if ($failed.Count -gt 0) {
    Write-Warning "One or more baseline packages failed:"
    $failed | ForEach-Object { Write-Warning " - $($_.Name) [$($_.Id)]" }
    throw "Baseline Windows tool installation did not complete successfully."
}

Write-Host "All baseline Windows tools are installed and verified." -ForegroundColor Green

# Reinstate managed app configuration/state right here too, not just in the
# two callers that already chain to this (platform/windows/bootstrap.ps1 runs
# it as a separate later step; scripts/common/upgrade.ps1 runs it right after
# this script as its own "reinstate-config" step) - confirmed live (2026-09-13/
# 14) that a package reinstall (Bing Wallpaper, specifically) can leave an app
# installed but not running, and this makes that self-healing regardless of
# how/when this script gets invoked, rather than depending on every current
# and future caller remembering to chain it. Idempotent and cheap either way -
# a harmless no-op if nothing actually needed restoring, and if a caller also
# runs it again right after (bootstrap does), that second run is a no-op too.
$AppearanceScript = Join-Path $PSScriptRoot "43-configure-taskbar-appearance.ps1"
if (Test-Path -LiteralPath $AppearanceScript -PathType Leaf) {
    Write-Host ""
    Write-Host "Reinstating managed app configuration/state..." -ForegroundColor Cyan
    & pwsh.exe -NoLogo -NoProfile -File $AppearanceScript -NoRestartExplorer
}
