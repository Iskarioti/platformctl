[CmdletBinding()]
param(
    [Parameter(Position=0)]
    [string]$Command = "help",

    [Parameter(ValueFromRemainingArguments=$true)]
    [string[]]$Rest
)

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $Root

function Invoke-RepoScript {
    param(
        [Parameter(Mandatory)]
        [string]$Path,
        [string[]]$Arguments = @()
    )

    $Full = Join-Path $Root $Path
    if (-not (Test-Path -LiteralPath $Full -PathType Leaf)) {
        throw "Required setup component not found: $Full"
    }

    Write-Host "Running: $Path"
    # Real bug found 2026-11-11, confirmed via GitHub Actions job logs: this
    # literal "pwsh.exe" name only resolves on Windows. On ubuntu-latest and
    # macos-latest there is no file named pwsh.exe at all - only "pwsh" (no
    # extension) - so this threw CommandNotFoundException (terminating,
    # since $ErrorActionPreference = "Stop") before the target script ever
    # ran, for every command routed through Invoke-RepoScript, including
    # "dry-run" - which is exactly why "Dry-run setup engine" kept failing
    # on macOS/Linux CI even after scripts/ci/dry-run.ps1's own internal
    # pwsh.exe call (same bug) was fixed - this call never let it get that
    # far. scripts/posix/workstation.sh already uses bare "pwsh" correctly;
    # this now matches that established, actually-cross-platform pattern.
    pwsh -NoLogo -NoProfile -File $Full @Arguments
    exit $LASTEXITCODE
}

# Real bug found live, 2026-10-20: every one of this file's "run this
# command inside WSL" call sites used `wsl.exe -d Ubuntu-24.04 -- bash -lc
# 'workstation "$@"' workstation <name> @Arguments` - passing extra
# arguments as SEPARATE argv entries after the bash -c script string, on
# the assumption bash would see them as $1/$2/... via "$@". Confirmed via a
# controlled wsl.exe round-trip (direct argc/arg dump, reproduced
# identically from PowerShell AND from a plain bash shell, so this is a
# wsl.exe/WSL-interop behavior on this machine, not a PowerShell quoting
# artifact) that those extra argv entries never actually reach bash's
# positional parameters at all - $# was 0 every time, regardless of how
# many arguments were passed or whether they came from literals, a
# variable, or an array splat. This silently broke every argument to EVERY
# WSL-routed command that takes one: `workstation restore <file>` lost the
# backup-file argument entirely; `workstation editor install/doctor/apply`
# always ran bare `editor` with no subcommand; `workstation backup
# <output-path>` lost its path. Fixed by building the ENTIRE command as one
# interpolated string instead of relying on wsl.exe's argv passthrough -
# verified this form actually works. Each argument is individually
# single-quoted (correctly escaping any literal single quote) before being
# interpolated, since this switches from "argv passed to a subprocess" to
# "text embedded in a shell command line" - without this, a project/backup/
# scratch name containing a shell metacharacter would be a command
# injection, not just a quoting bug.
function ConvertTo-ShellQuoted {
    param([string]$Value)
    "'" + ($Value -replace "'", "'\''") + "'"
}

function Invoke-WslCommand {
    param(
        # The base command and its fixed subcommand, e.g. @("workstation",
        # "backup") or @("platformctl", "serve") - kept separate from
        # $Arguments only so call sites read clearly; every token here is
        # quoted the same as a real argument, so a literal is exactly as
        # safe passed here as hardcoded directly into the script string.
        [Parameter(Mandatory)]
        [string[]]$CommandParts,
        [string[]]$Arguments = @()
    )

    $Script = (($CommandParts + $Arguments) | ForEach-Object { ConvertTo-ShellQuoted $_ }) -join ' '
    & wsl.exe -d Ubuntu-24.04 -- bash -lc $Script
    exit $LASTEXITCODE
}

switch ($Command.ToLowerInvariant()) {
    "bootstrap" {
        if ($IsWindows -or $env:OS -eq "Windows_NT") {
            Invoke-RepoScript -Path "platform\windows\bootstrap.ps1" -Arguments $Rest
        } elseif ($IsMacOS) {
            & bash (Join-Path $Root "platform/macos/bootstrap.sh") @Rest
            exit $LASTEXITCODE
        } elseif ($IsLinux) {
            & bash (Join-Path $Root "platform/linux/bootstrap.sh") @Rest
            exit $LASTEXITCODE
        } else {
            throw "Unsupported platform."
        }
    }

    "apply" {
        if ($IsWindows -or $env:OS -eq "Windows_NT") {
            Invoke-RepoScript -Path "scripts\windows\apply.ps1" -Arguments $Rest
        } else {
            & bash (Join-Path $Root "scripts/posix/apply.sh") @Rest
            exit $LASTEXITCODE
        }
    }

    "validate" { Invoke-RepoScript -Path "scripts\ci\validate.ps1" -Arguments $Rest }
    "doctor"   { Invoke-RepoScript -Path "scripts\common\doctor.ps1" -Arguments $Rest }
    "enforce"  {
        if ($IsWindows -or $env:OS -eq "Windows_NT") {
            Invoke-RepoScript -Path "scripts\common\enforce.ps1" -Arguments $Rest
        } else {
            & bash (Join-Path $Root "scripts/posix/enforce.sh") @Rest
            exit $LASTEXITCODE
        }
    }
    "project" {
        if ($IsWindows -or $env:OS -eq "Windows_NT") {
            Invoke-RepoScript -Path "scripts\common\project.ps1" -Arguments $Rest
        } else {
            & bash (Join-Path $Root "scripts/posix/project.sh") @Rest
            exit $LASTEXITCODE
        }
    }
    "services" {
        $SubAction = if ($Rest.Count -gt 0) { $Rest[0] } else { "" }
        if ($SubAction -eq "autostart") {
            $AutostartArgs = @($Rest | Select-Object -Skip 1)
            Invoke-RepoScript -Path "scripts\common\services-autostart-control.ps1" -Arguments $AutostartArgs
        } elseif ($IsWindows -or $env:OS -eq "Windows_NT") {
            Invoke-RepoScript -Path "scripts\common\services.ps1" -Arguments $Rest
        } else {
            & bash (Join-Path $Root "scripts/posix/services.sh") @Rest
            exit $LASTEXITCODE
        }
    }
    "security" {
        if ($IsWindows -or $env:OS -eq "Windows_NT") {
            Invoke-RepoScript -Path "scripts\common\security.ps1" -Arguments $Rest
        } else {
            & bash (Join-Path $Root "scripts/posix/security.sh") @Rest
            exit $LASTEXITCODE
        }
    }
    "research" {
        if ($IsWindows -or $env:OS -eq "Windows_NT") {
            Invoke-RepoScript -Path "scripts\common\research.ps1" -Arguments $Rest
        } else {
            & bash (Join-Path $Root "scripts/posix/research.sh") @Rest
            exit $LASTEXITCODE
        }
    }
    "network" {
        if ($IsWindows -or $env:OS -eq "Windows_NT") {
            Invoke-RepoScript -Path "scripts\common\network.ps1" -Arguments $Rest
        } else {
            & bash (Join-Path $Root "scripts/posix/network.sh") @Rest
            exit $LASTEXITCODE
        }
    }
    "catalog" {
        if ($IsWindows -or $env:OS -eq "Windows_NT") {
            Invoke-RepoScript -Path "scripts\common\catalog.ps1" -Arguments $Rest
        } else {
            & bash (Join-Path $Root "scripts/posix/catalog.sh") @Rest
            exit $LASTEXITCODE
        }
    }
    "models" {
        if ($IsWindows -or $env:OS -eq "Windows_NT") {
            Invoke-RepoScript -Path "scripts\common\models.ps1" -Arguments $Rest
        } else {
            & bash (Join-Path $Root "scripts/posix/models.sh") @Rest
            exit $LASTEXITCODE
        }
    }

    "lab" {
        if ($IsWindows -or $env:OS -eq "Windows_NT") {
            Invoke-RepoScript -Path "scripts\common\labs.ps1" -Arguments $Rest
        } else {
            & bash (Join-Path $Root "scripts/posix/labs.sh") @Rest
            exit $LASTEXITCODE
        }
    }

    "editor" {
        if ($IsWindows -or $env:OS -eq "Windows_NT") {
            Invoke-WslCommand -CommandParts @("workstation", "editor") -Arguments $Rest
        } else {
            & bash (Join-Path $Root "scripts/posix/editor.sh") @Rest
            exit $LASTEXITCODE
        }
    }

    "sync"     { Invoke-RepoScript -Path "scripts\common\autosync.ps1" -Arguments @("--once") + $Rest }
    "publish"  { Invoke-RepoScript -Path "scripts\github\publish.ps1" -Arguments $Rest }
    "autosync" { Invoke-RepoScript -Path "scripts\common\autosync-control.ps1" -Arguments $Rest }

    "update" {
        git pull --rebase --autostash
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

        foreach ($Action in @("validate","apply","doctor")) {
            & pwsh -NoLogo -NoProfile -File (Join-Path $Root "setup.ps1") $Action
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
        exit 0
    }

    "upgrade"  { Invoke-RepoScript -Path "scripts\common\upgrade.ps1" -Arguments $Rest }
    "autoupgrade" { Invoke-RepoScript -Path "scripts\common\autoupgrade-control.ps1" -Arguments $Rest }

    "dashboard" {
        $SubAction = if ($Rest.Count -gt 0) { $Rest[0] } else { "" }
        if ($SubAction -in @("enable", "disable", "status")) {
            Invoke-RepoScript -Path "scripts\common\dashboard-control.ps1" -Arguments $Rest
        } elseif ($IsWindows -or $env:OS -eq "Windows_NT") {
            Invoke-WslCommand -CommandParts @("platformctl", "serve") -Arguments $Rest
        } else {
            & platformctl serve @Rest
            exit $LASTEXITCODE
        }
    }

    "backup" {
        if ($IsWindows -or $env:OS -eq "Windows_NT") {
            Invoke-WslCommand -CommandParts @("workstation", "backup") -Arguments $Rest
        } else {
            & bash (Join-Path $Root "scripts/posix/backup.sh") @Rest
            exit $LASTEXITCODE
        }
    }

    "changelog" { Invoke-RepoScript -Path "scripts\common\changelog-preview.ps1" -Arguments $Rest }

    "ssh-import" {
        if ($IsWindows -or $env:OS -eq "Windows_NT") {
            Invoke-WslCommand -CommandParts @("workstation", "ssh-import") -Arguments $Rest
        } else {
            & bash (Join-Path $Root "wsl/import-windows-ssh-keys.sh") @Rest
            exit $LASTEXITCODE
        }
    }

    "restore" {
        if ($IsWindows -or $env:OS -eq "Windows_NT") {
            Invoke-WslCommand -CommandParts @("workstation", "restore") -Arguments $Rest
        } else {
            & bash (Join-Path $Root "scripts/posix/restore.sh") @Rest
            exit $LASTEXITCODE
        }
    }

    "dr-drill" {
        if ($IsWindows -or $env:OS -eq "Windows_NT") {
            Invoke-WslCommand -CommandParts @("workstation", "dr-drill") -Arguments $Rest
        } else {
            & bash (Join-Path $Root "scripts/posix/dr-drill.sh") @Rest
            exit $LASTEXITCODE
        }
    }

    "drift-check" {
        if ($IsWindows -or $env:OS -eq "Windows_NT") {
            Invoke-WslCommand -CommandParts @("workstation", "drift-check") -Arguments $Rest
        } else {
            & bash (Join-Path $Root "scripts/posix/drift-check.sh") @Rest
            exit $LASTEXITCODE
        }
    }

    "rename-device" {
        if ($IsWindows -or $env:OS -eq "Windows_NT") {
            Invoke-RepoScript -Path "scripts\common\rename-device.ps1" -Arguments $Rest
        } else {
            & bash (Join-Path $Root "scripts/posix/rename-device.sh") @Rest
            exit $LASTEXITCODE
        }
    }

    "dry-run" { Invoke-RepoScript -Path "scripts\ci\dry-run.ps1" -Arguments $Rest }

    default {
        # Plugin/drop-in commands: a script in scripts/posix/commands/<name>.sh
        # is picked up by scripts/posix/workstation.sh (see its own comment
        # for the full rationale) without either dispatcher needing an edit -
        # new commands no longer require touching BOTH this switch and that
        # one by hand. Windows routes into WSL for this the same way it
        # already does for "editor"/"dashboard"/"backup"/etc - plugin
        # commands are POSIX scripts, same as those. Falls through to the
        # help text below for the literal "help" command, a genuinely
        # unknown command, or when WSL isn't set up at all.
        if (($Command -ne "help") -and ($IsWindows -or $env:OS -eq "Windows_NT") -and
            (Get-Command wsl.exe -ErrorAction SilentlyContinue)) {
            Invoke-WslCommand -CommandParts @("workstation", $Command) -Arguments $Rest
        }
        @"
workstation setup commands  (new here? see docs/getting-started.md)

Workstation health:
  bootstrap                         install/adapt everything for this platform
                                     (fonts, shell, editor, DevSecOps/research
                                     toolchains, Docker/WSL)
  apply                             copy canonical configs to live destinations
  validate                          validate source and safety invariants
  doctor                            inspect installed workstation health
  enforce [--repair]                verify development-policy compliance

Start a project:
  scratch <name>                    low-ceremony experimentation space at ~/scratch
                                     (WSL) - no devcontainer/CI/policy required. Not
                                     sure yet if this is a real project? Start here.
  scratch list|clean|promote        list/prune scratch spaces, or graduate one into
                                     a real governed project (see: workstation scratch help)
  project templates                 list approved project templates
  project init <template> <name>    create a governed project
  project adopt [path|name|git-url] [--area ...]  register an existing/cloned project, or clone a
                                        git URL into --area's root first (then register it)
  project check [path]              validate a project against policy
  project doctor [path]             show project/toolchain health
  project open [path]               validate and open project in VS Code

Local infrastructure:
  services init                     create shared Docker dev network + credentials
  services list                     show predefined Docker development services
  services up [service|profile...]  start services; default profile is core
  services project-up [path]        start services declared by a governed project
  services doctor                   check shared development service health
  services down                     stop catalog containers, preserve data
  services autostart enable|disable|status [service ...]
                                     survive Docker/WSL restart + PC reboot (default:
                                     redis redisinsight)
  models up|down|status             shared local Ollama runtime for testing models
  models pull|list|run <model>      manage/use models in the shared runtime
  lab list|info|up|status|test|...  pre-production architecture validation labs (see docs/labs.md)

Quality & security:
  security scan [path]              semgrep/gitleaks/trufflehog/trivy/checkov
  security sbom [path] [out]        CycloneDX SBOM via syft
  security doctor                   verify security toolchain installed
  research doctor                   verify research (LaTeX/pandoc/quarto/pixi) toolchain
  network doctor                    verify network toolchain (dig/mtr/nmap/tcpdump/tshark/...)
  catalog stats                     which templates/services actually get used
  catalog costs                     illustrative cloud-cost sizing for what's running now

Editor & shell:
  editor install|apply|doctor       manage Neovim/NvChad/Vim editor profiles

Automation & maintenance:
  sync                              validate -> apply -> commit -> push once
  autosync enable|disable           manage background platformctl autosync
  autosync pause [minutes]|resume   skip autosync's git-sync step during active multi-step work
  upgrade [--Scope packages,...]    upgrade installed components (winget/VS Code/fonts)
  autoupgrade enable|disable|once   manage off-hours background component upgrades
  dashboard [--port N]              run the platformctl web control plane once (foreground)
  dashboard enable|disable|status   always-on background dashboard service (auto-restart, starts at login)
  backup [output-path]              encrypted backup of control-plane/dev-service secrets and volumes
  restore <backup-file> [--yes]     restore a backup created by "backup"
  dr-drill                          rehearse backup+restore into a throwaway dir - proves it actually works
  drift-check                       compare running dev-services against development/catalog.json
  changelog [since-commit]          draft a CHANGELOG.md section from Conventional Commits (preview only)
  ssh-import                        copy Windows SSH keys into WSL (WSL only)
  publish [owner/repo]              create/publish the GitHub repository
  update                            pull/rebase, validate, apply, doctor
  dry-run                           CI-safe platform simulation
"@ | Write-Host
    }
}
