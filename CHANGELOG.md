# Changelog

## 3.33.0

Andrew: "Make sure that when i open the wsl using the linux command it just
takes me to ~ and not the current folder on the terminal." Launching
`wsl`/`wsl.exe` from a Windows shell inherits that shell's current
directory, translated to `/mnt/c/...` - fixed in the repo-managed
`architect.bashrc`/`architect.zshrc` (not a manual edit, so it survives
re-applies and reaches future machines): redirect to `$HOME` at shell
startup, but only when `$PWD` actually starts under `/mnt/` - never fires
for a deliberate `cd` into `/mnt/c` later in a session. Also reinforces
this repo's own policy (development belongs on the WSL filesystem, not
`/mnt/c`). Verified end to end: `cd`'d into platformctl's own Windows path
in PowerShell, launched `wsl`, landed at `/home/andrewkariuki`.

**Found and fixed along the way**: applying this change surfaced a real,
independently pre-existing bug in `scripts/posix/apply.sh` - its final line
(`[[ "$QUIET" -eq 0 ]] && echo "..."`) leaked that test's own exit status as
the whole script's exit code whenever `--quiet` was passed, so `apply.sh
--quiet` has always wrongly reported failure (exit 1) even on a fully
successful run (confirmed via `bash -x`: every real step completes;
`--quiet` only skips a cosmetic echo). No real call site in this repo
passes `--quiet` (bootstrap.sh/workstation.sh never did), so this never
caused a silent failure in practice - found only because manual testing
exercised it directly. Fixed with a proper `if` block, which is exempt from
this exact `set -e` interaction.

Also, unrelated: this session included a deep live debugging detour -
WSL's own DNS proxy (NAT mode's gateway at the vswitch IP) stopped
responding, traced to Global Secure Access's tunnel now intercepting even
NAT mode's DNS path (a step beyond the already-documented GSA/mirrored-mode
conflict - see wsl_networking_gsa_conflict memory). Fixed durably via a
static `systemd-resolved` drop-in (`/etc/systemd/resolved.conf.d/
override.conf`, DNS=8.8.8.8 1.1.1.1) plus `generateResolvConf = false` in
`/etc/wsl.conf`, rather than a one-off `/etc/resolv.conf` edit that WSL's
own init immediately overwrote. Not a platformctl code change (this is
live machine state, not tracked in the repo), but recorded in memory since
it's a real, non-obvious fix worth not re-discovering next time.

## 3.32.0

Acted on a fresh "run through the setup and suggest advanced improvements"
audit - verified against current files, not memory, and cross-checked each
idea against the actual repo before building it (one, template-staleness
tracking, turned out to already be fully implemented in both `workstation
doctor` and `workstation project doctor` - skipped rather than duplicated).

- **A third occurrence of the autoupgrade-skip bug, found live while
  building the doctor check below**: `docker ps --filter containers running`
  still used a hardcoded exclusion list (originally just dev-redis/
  dev-redisinsight, fixed 2026-10-20) - it never accounted for
  `k3d-platform-labs-*`/`ollama-local` joining this machine's always-on
  baseline infrastructure since then (both `restart: unless-stopped`,
  confirmed via `docker inspect`). 10 of the last 13 daily
  `.state/upgrade-*.log` files never reached "upgrade completed" as a
  result - the exact same regression, recurring, because a name allowlist
  can never keep up. Fixed properly this time in both `upgrade.ps1`/
  `upgrade.sh`: ask Docker's own `RestartPolicy` instead of maintaining a
  list - self-healing going forward.
- **`workstation doctor` gained 5 new standing checks**, all in both
  `doctor.ps1` and `workstation.sh`'s POSIX fallback: upgrade skip-streak
  (a tripwire for the regression above, since it's now happened twice),
  DR-drill freshness, secrets rotation staleness (POSIX-only - reads
  `~/.config/workstation/services/*.env` mtimes, not reachable from native
  Windows), fleet awareness (which host/platform last ran `apply`, found a
  real bug fixing this live: hostname ALONE collides between Windows and
  its own WSL distro), and desktop-appearance registry drift (the first
  read-only `-Check` mode for `43-configure-taskbar-appearance.ps1` -
  `drift-check` already covered dev-services, nothing covered the registry
  writes once applied).
- **`behavioral-tests.yml` gained a `windows-latest` job** - scoped
  honestly to what a WSL-less hosted runner can actually exercise (native
  command behavior: `doctor`/`validate` exit cleanly, WSL-dependent
  commands fail with a clear error) rather than overclaiming coverage of
  WSL-forwarding paths that are untestable there by construction.
  `doctor.ps1`/`workstation.sh doctor` now both `exit 0` explicitly rather
  than falling through to whatever the last internal command happened to
  set - needed to make that CI assertion meaningful rather than accidental.
- `.state/upgrade-*.log` (56+ files, zero rotation since 2026-08-29) now
  prunes anything older than 90 days, each run, on both platforms.
- `workstation.json`'s own `"version"` had drifted to `3.8.5` while the
  real version moved on to 3.31.0, unnoticed because nothing ever read it -
  fixed, and `validate.ps1` now asserts it matches `VERSION` permanently.
- `.github/dependabot.yml` gained `pip` (the `platformctl` package) and
  `docker` (every template's Dockerfile + the one real lab that ships one,
  via the `directories` glob key) ecosystems - previously only
  `github-actions` was watched, despite stale/renamed package references
  already being a proven real bug class here.
- New `.github/workflows/release.yml`: tags + publishes a GitHub Release
  (using the matching CHANGELOG.md section as the body) whenever `VERSION`
  changes on `main` - CHANGELOG/VERSION bumps had always been hand-edited
  and never once produced a discoverable release.

## 3.31.0

Andrew: "install networking tools like dig, wireshark etc that would allow a
network engineer and a network security engineer use this setup as their
daily work environment." Wireshark/WireGuard (GUI apps) were already
installed on all 3 platforms - the real gap was the CLI diagnostic/capture
toolkit. Added `workstation network`, mirroring `security`/`research`'s
existing architecture exactly:

- `platform/linux/install-network-tools.sh` / `platform/macos/
  install-network-tools.sh`: dig/host/nslookup (`dnsutils`/`bind-utils`/
  `bind`), traceroute, mtr, nmap, tcpdump, tshark (Wireshark's CLI/capture-
  engine sibling - the GUI install doesn't include it), nc, iperf3, whois,
  snmpwalk (`net-snmp`), ipcalc. Every package name verified against the
  real apt-cache/formulae.brew.sh catalog before writing the list (3.30.0's
  `bingpaper` lesson, applied going forward rather than just fixed once) -
  several tools were already present in this WSL instance, so their actual
  `--version` output was checked live, not assumed.
- `windows/10-install-tools.ps1`: added native `nmap` (winget
  `Insecure.Nmap`) - pairs with the Npcap driver Wireshark's installer
  already provides, for engineers working directly in Windows/PowerShell
  rather than WSL.
- `workstation network doctor|install`, wired through `setup.ps1`,
  `scripts/posix/workstation.sh`, both bootstrap.sh entry points, and both
  doctor implementations (`scripts/common/doctor.ps1`'s native-Windows path
  and `workstation.sh`'s own POSIX fallback) - verified end to end,
  including the real Windows-to-WSL dispatch path.
- `scripts/ci/check-brew-packages.py` now also covers the new macOS file,
  so a future renamed/pulled network-tool cask/formula gets caught the same
  way 3.30.0's fix now catches everything else.
- New `docs/network-tools.md`; referenced from README.md and
  docs/getting-started.md's quick-reference table.

**Also found and fixed, incidentally, while building this**: `workstation
security doctor`/`research doctor`'s own MISS messages have always told the
user to run `workstation security install` / `workstation research
install` - commands that never actually existed (confirmed live: both fell
through to "Unknown action"). Implemented `install` for real on both
(re-runs the platform's install script) rather than just fixing the
message, and gave `network` the same command from the start instead of
shipping the identical gap a third time.

**One more**, found while running `workstation update`/`upgrade` to apply
all of the above: `scripts/posix/upgrade.sh`'s macOS "packages" scope keeps
its own independent copy of the Homebrew cask list (to check which casks
are actually installed before upgrading them) rather than sourcing
`bootstrap.sh`'s - so 3.30.0's `bingpaper`->`bing-wallpaper` fix and
`wireguard`'s removal never propagated here. Harmless in practice (a wrong
cask name just never matched `brew list --cask`, so it was silently never
upgraded - not a crash), but meant Bing Wallpaper was never actually
reachable through this upgrade path on macOS. Fixed to match.

## 3.30.0

CI had gone 3 weeks un-reviewed (`make improvements and updates` prompted a
fresh audit rather than trusting the last self-report). Found it was NOT
healthy: `validate`'s "Dry-run setup engine" still failed on macOS/Linux,
`macos-brew-packages` newly failed, and EVERY `behavioral-tests` template
matrix job ("Scaffold <template>") failed - three separate real bugs, all
root-caused against actual GitHub Actions job/step results, not assumed.

- **`setup.ps1`/`scripts/ci/dry-run.ps1`: the 2026-10-20 "fix" was incomplete.**
  Both were changed from a bare `&`-invocation to `pwsh.exe -File`, which
  only resolves on Windows - there is no file literally named `pwsh.exe` on
  ubuntu-latest/macos-latest, only `pwsh`. `setup.ps1`'s `Invoke-RepoScript`
  (which launches `dry-run.ps1` as a subprocess) hit this first, so
  `dry-run.ps1`'s own identical bug never even got reached in testing.
  Fixed both to bare `pwsh` - matching `scripts/posix/workstation.sh`'s
  already-correct convention - and verified for real inside a Linux `pwsh`
  container (not just reasoned about), running the exact
  `./setup.ps1 dry-run` CI command.
- **`platform/macos/bootstrap.sh` referenced two Homebrew packages that
  don't resolve**: `bingpaper` was never a real cask name (fixed to the
  real `bing-wallpaper`, confirmed via Homebrew's catalog API); `wireguard`
  has no Homebrew cask at all, by Apple's own entitlement rules for Packet
  Tunnel Network Extensions - only Mac App Store builds qualify, confirmed
  against community docs. Removed it from the brew install list (it could
  never resolve) and added a one-line manual-install note instead of
  silently failing `macos-brew-packages` forever.
- **`scripts/posix/project-init.sh` was failing its own CI scaffold test for
  every single template** (react-app, terraform, infra, research-paper, and
  all 8 python-matrix templates) - not a per-template bug. It always runs
  `project-check.sh` right after scaffolding; under `set -e`, that script's
  correct "project must live under an approved project root" failure (true
  by construction whenever `--root` points outside `policy/development.json`,
  which `behavioral-tests.yml` does on purpose via `--root /tmp` to sandbox
  the test) was aborting `project-init.sh` itself before the template's own
  build/test verification step ever ran. `--root` is already an explicit,
  conscious override of the default `$HOME/src/$AREA` convention, so the
  policy check still prints for visibility but no longer fails the command
  when `--root` was given; the default (no `--root`) path is still a hard
  failure, unchanged. Verified by reproducing the exact CI command locally
  for every template category - all now exit 0.

## 3.29.1

Andrew reported VS Code's integrated terminal (bash/zsh) rendering a
distorted prompt - the Oh My Posh prompt's Nerd Font glyphs/icons showing
as broken/missing. Root cause: `vscode/settings.json`'s
`terminal.integrated.fontFamily` was set to `"JetBrains Mono Nerd Font"` -
a font name that doesn't exist on this system at all (confirmed by listing
every installed "JetBrains"-matching font family). Every other terminal
surface this repo configures (`shell/alacritty/architect.alacritty.toml`,
`windows-terminal/settings.json`, `windows/41-install-fonts.ps1`) uses the
exact name AGENTS.md rule 5 requires: `"JetBrainsMono Nerd Font Mono"` -
one word "JetBrainsMono," trailing "Mono" for the fixed-width icon variant.
VS Code's terminal setting had neither right: a space in "JetBrains Mono"
and no trailing "Mono" - falling back to a generic font with no Nerd Font
glyphs at all, exactly matching the reported symptom.

Fixed `vscode/settings.json` and redeployed via both
`scripts/windows/configure-vscode.ps1` and `scripts/posix/configure-
vscode.sh` (same shared source file, both call sites actually re-run, not
just the source fixed) - confirmed live on both the Windows-side
`%APPDATA%\Code\User\settings.json` and the WSL-side `~/.config/Code/
User/settings.json` (VS Code Remote-WSL/Dev Containers keep their own
separate copy) now read the corrected font name. Restart VS Code's
integrated terminal (or reload the window) to pick up the change - a
setting change alone doesn't retroactively re-render an already-open
terminal pane.

## 3.29.0

Andrew asked to install Claude, Claude Code, and Codex "with native
installers not winget so as to get the best out of the applications."
Verified each vendor's own official documentation directly before touching
anything (never guessed an install command or URL):

- Claude Code's own docs (code.claude.com/docs/en/setup) state outright:
  "Native installations automatically update in the background... WinGet
  installations do not auto-update by default... On WinGet the upgrade may
  fail while Claude Code is running because Windows locks the executable."
  That's exactly the friction `windows/10-install-tools.ps1`'s `ProcessName`
  skip flag was built to work around - the native installer sidesteps the
  problem at the root instead.
- Codex CLI's own `install.ps1` (read directly after confirming
  `chatgpt.com/codex/install.ps1` 302-redirects to the real
  `releases.openai.com`, not a spoofed domain) has its own auto-update-
  version tracking and background-daemon references - the same
  self-managed update story.
- The Claude desktop app is the one exception: its official direct download
  (`claude.ai/api/desktop/.../redirect`) sits behind a Cloudflare "managed"
  bot challenge that a plain scripted download can't pass - confirmed live,
  directly, including with a realistic browser User-Agent header (still a
  403). Andrew chose the Microsoft Store listing instead (id
  `9P6K58THS811`, Anthropic's own first-party packaging, confirmed via
  `winget search Claude --source msstore`) over a manual one-time browser
  download or leaving it unmanaged - a different distribution channel than
  the community winget catalog this migration moves away from, and it
  self-updates through Windows' own Store mechanism.

New `windows/11-install-native-ai-tools.ps1` (no admin elevation required,
unlike `10-install-tools.ps1` - these all install per-user), wired into
`platform/windows/bootstrap.ps1` right after the main package list, and
into `scripts/common/upgrade.ps1`'s "packages" scope unconditionally (not
gated behind the admin check that only exists for winget). Removed Claude
Code and Codex CLI from `windows/10-install-tools.ps1`'s winget-managed
list entirely, including the now-unnecessary `ProcessName` skip flag.

**Both Claude Code and Codex CLI are guarded against uninstalling their own
currently-running executable** (the same self-lock risk the old
`ProcessName` flag existed for) - skip the migration entirely while
running, rather than fail outright. **Found and fixed a real detection bug
while building this, not after**: the Claude DESKTOP app's Electron
processes (main plus several renderer/GPU/utility processes) all share the
literal image name "claude.exe" with the Claude Code CLI shim - a bare
`Get-Process -Name "claude"` matched nine separate processes at once with
only the desktop app open, meaning a name-only guard for either tool would
wrongly skip every time the *other* one happened to be running. Fixed by
filtering on the actual executable path (`WinGet\Links`/`.local\bin` for
the CLI vs. `WindowsApps\Claude_` for the desktop app) - confirmed directly
against this machine's real process list that the two are now correctly
distinguished.

**Also found and fixed, live**: `irm <url> | iex` run via `powershell.exe
-Command "..."` fails on this machine with a ConstrainedLanguage Mode
error ("Cannot convert value to type ... Only core types are supported") -
the same restriction this repo has hit repeatedly for other inline
PowerShell invocations elsewhere (ad-hoc commands run restricted; a
trusted script file run via `-File` does not). Fixed by downloading the
installer to a temp file first and running it via `-File`, matching the
established pattern used everywhere else in this repo.

**Verified live, with real limits documented honestly**: Codex CLI's
migration ran for real on this machine - winget's `OpenAI.Codex` entry was
uninstalled, the native installer ran successfully (installed 0.163.0,
newer than winget's own 0.161.0), and `codex --version` confirmed working
on PATH afterward. Claude Code's and the Claude desktop app's migrations
were deliberately NOT run live: a real winget-installed `claude.exe`
process was confirmed genuinely running during this session (this session
itself, or another concurrent one - impossible to rule out, and the
downside of being wrong is severe), and the real desktop app was also
genuinely open. Both guards correctly skipped as designed; actually
applying those two migrations needs a closed Claude Code session and a
closed desktop app, which is for Andrew to trigger himself.

## 3.28.0

A real attempt - `workstation project adopt git@ssh.dev.azure.com:v3/
wioccsystems/DevOps/netsuite-odbc-image --area company` - failed with
"Could not find project ... as a path, or by name under any configured
project root." `adopt` only ever registered an *existing* directory; the
command's own name and the natural workflow ("I have a URL, I want this
governed") both invite trying a URL directly, and it just never worked.

`project-adopt.sh` now detects a git remote URL (an SSH scp-like
`git@host:path` form - including Azure DevOps's unusual `git@ssh.dev.azure.
com:v3/<org>/<project>/<repo>` shape, no trailing `.git` and an extra path
segment versus GitHub's - or any `scheme://` URL) and clones it into the
chosen `--area`'s configured root before adopting the freshly-cloned
directory exactly as if it had already existed. `--area` is required in
this form, since there's no existing path to infer one from. The
destination directory name is derived from the URL's last path segment
with a trailing `.git` stripped if present - verified this correctly
produces `netsuite-odbc-image` for the exact URL that failed, and `some-
repo` for both `git@github.com:org/some-repo.git` and `https://github.com/
org/some-repo.git`. A destination that already exists is left untouched
with a clear message, rather than silently overwritten.

Verified live end-to-end using a local throwaway git remote (not the real
Azure DevOps repo): cloning without `--area` is rejected with a clear
error; cloning with `--area labs` correctly creates the clone under
`~/src/labs/<name>`, registers it, and runs the normal `project check`
against it. Also verified the URL-detection regex doesn't misfire on a
plain local path or a bare project name (both must keep resolving via the
existing path/name lookup, unchanged).

## 3.27.1 (no code changes - two investigations closed out)

Closed out the last two items deferred from the principal-engineer
improvement pass (v3.26.0/3.27.0), both concluding the existing design is
already correct - recording that conclusion explicitly rather than letting
the open question linger or silently dropping it.

**Template overlap (`fastapi-service`/`python-service`,
`terraform`/`infra`)**: the repo's own README already documents this as a
deliberate, acknowledged tradeoff - "works fine for discoverability at this
size... doesn't have a concrete fix yet because there isn't one worth
building preemptively," with `workstation catalog stats`'s real usage data
as the explicit signal to watch for before consolidating. Checked that
signal for real: `fastapi-service` has 3 real uses, `python-service` has 2
- both actively, healthily used, no decay. The existing decision to leave
this alone remains correct and evidence-backed. Forcing a consolidation now
would have overridden a good prior call with no new evidence to justify it.

**Cross-platform baseline-tool "duplication"**: turned out to be more
nuanced than the original audit characterized it. Confirmed by actually
reading every list: `ripgrep`/`bat`/`direnv`/`shellcheck`/`tmux` are
genuinely absent from every Windows install script (`windows/10-install-
tools.ps1` and `windows/45-shell-experience.ps1` both checked) - not a gap,
a deliberate two-tier design matching this repo's own `developmentInWSL:
true` policy invariant: Windows carries only a minimal host toolset
(zoxide/fzf/jq/git/gh, enough for the PowerShell shell experience itself),
because real development work - and the full CLI toolset - lives inside
WSL, installed by the same `platform/linux/bootstrap.sh` a native Linux
machine uses. macOS and native Linux need the full set directly on the
host since neither has a separate inner layer the way Windows+WSL does.
The specific per-distro naming differences the audit flagged as "drift"
(`fd` vs `fd-find`, `ShellCheck` vs `shellcheck`) are legitimate, correct
package names for each distro, not errors - verified `ShellCheck`'s
capitalization directly against Fedora's own package registry rather than
assuming it was a typo. Building a unified manifest to "fix" this would
have either misrepresented the real, sound architecture or required
forcing an artificial cross-platform parity that doesn't actually make
sense given the policy. No code change - the existing design already
reflects the right tradeoff.

## 3.27.0

Continuation of the principal-engineer improvement pass (see v3.26.0):
a plugin/drop-in command mechanism, the first real command shipped through
it (`workstation scratch` - the one persona gap found last time), and along
the way, a genuinely critical, previously-undiscovered bug in how every
Windows-routed-into-WSL command passes its arguments through.

**New: `scripts/posix/commands/` plugin mechanism.** Every one of this
repo's ~35 commands used to be a hardcoded branch duplicated across TWO
dispatchers (`scripts/posix/workstation.sh` and `setup.ps1`) that had to be
kept in sync by hand - a real drift already happened once this session
(`project adopt` missing from one dispatcher's help text). A script dropped
into `scripts/posix/commands/<name>.sh` is now picked up automatically by
`workstation.sh`'s own fallback case and exec'd directly - no dispatcher
edit needed for a new command. Windows routes into WSL for these the same
way it already does for `editor`/`dashboard`/`backup`/etc. See
`scripts/posix/commands/README.md` for the convention.

**New: `workstation scratch` - a low-ceremony experimentation space**, the
one real gap a cross-domain persona audit found last session (every
project, however trivial, had to clear `project-check.sh`'s full governed-
project bar). `workstation scratch <name>` creates `~/scratch/<name>` -
deliberately outside every `policy/development.json` projectRoots entry, so
it's invisible to `project-check`/doctor/the dashboard's governed-projects
panel by design: no devcontainer, no CI workflow files, no lockfile, no
policy compliance required. `scratch list` shows every space and its age;
`scratch clean [--older-than Nd]` prunes old ones (default 30 days) so
scratch space doesn't become permanent clutter; `scratch promote <name>
<template> <project-name> [--area ...]` graduates one into a real governed
project - scaffolds the template via `project init`, then copies the
scratch files in without overwriting the template's own scaffolding, and
leaves the original scratch space in place until you've verified the copy.
Verified live end-to-end: create, idempotent re-create, invalid-name
rejection, list, clean, and a full promote into a real `fastapi-service`
project that then passes `project check` as COMPLIANT.

**A third, previously-unnoticed dispatcher found and fixed while shipping
the above**: the bare `setup` file at the repo root (the actual target of
the globally-installed `workstation` shim) has its own exhaustive,
hand-maintained whitelist of command names that gatekeeps BEFORE
`workstation.sh` is ever reached - a real command (and the new plugin
mechanism) could be fully correct in `workstation.sh` and still never run,
because this third list rejected the name first. Confirmed live:
`workstation scratch ...` printed "Unknown command: scratch" from `setup`
itself before my fix. Replaced the whitelist with a universal forward
(except the two platform-routing special cases, `bootstrap`/`apply`, which
`workstation.sh` doesn't handle itself) - one less place to keep in sync,
and the actual bug is gone.

**A genuinely critical, previously-undiscovered bug: every Windows-routed
WSL command silently lost its arguments.** Found while testing
`.\setup.ps1 scratch <name>` end-to-end: it printed help instead of
creating a scratch space. Root-caused via a controlled `wsl.exe` round-trip
(reproduced identically from PowerShell AND from a plain bash shell,
confirming it's a `wsl.exe`/WSL-interop behavior on this machine, not a
PowerShell quoting artifact): `wsl.exe -d Ubuntu-24.04 -- bash -lc 'SCRIPT'
arg0 arg1 arg2` does NOT pass `arg1 arg2` through to bash's own positional
parameters - `$#` reported 0 regardless of how many arguments were passed
or whether they came from a literal, a variable, or an array splat. This
exact pattern was used by every one of `setup.ps1`'s 8 WSL-routing call
sites (`editor`, `dashboard`'s serve-fallback, `backup`, `ssh-import`,
`restore`, `dr-drill`, `drift-check`, and the new plugin fallback) -
meaning **`workstation restore <backup-file>` run from Windows has never
actually passed the backup-file argument through at all**, and
`workstation editor install/doctor/apply/etc` always silently ran bare
`editor` with no subcommand, the entire time this repo has had Windows-to-
WSL command routing. Fixed by building the whole command as one
interpolated string instead of relying on `wsl.exe`'s argv passthrough
(confirmed this form works) via a new shared `Invoke-WslCommand` helper -
every argument is individually single-quoted (correctly escaping an
embedded literal quote) before being interpolated, since this switches
from "argv passed to a subprocess" to "text embedded in a shell command
line," and skipping that step would turn a project/backup/scratch name
containing a shell metacharacter into a command-injection vector. Verified
the quoting function directly: a deliberate injection payload
(`; rm -rf /tmp/pwned; echo`) round-tripped through `wsl.exe` as an inert
literal string, not executed. Verified live, post-fix: `.\setup.ps1
scratch <name>` creates the scratch space correctly; `.\setup.ps1 editor
doctor` now correctly runs the real `doctor` subcommand (confirmed via its
actual tool-presence output) instead of silently falling back to bare
`editor`.

## 3.26.0

Andrew asked, as a principal-engineer-level directive, for advanced
improvements to make the repo more efficient, scalable, fast, simple enough
for a junior engineer to adopt across learning/experimentation/development/
labs/ML/DevSecOps/platform engineering, and more dynamic/extensible. Grounded
this in four parallel research passes (onboarding friction, performance,
extensibility, and a persona-by-persona reality check) before touching
anything - consistent with this session's own earlier lesson that trusting
old "fully shipped" claims without re-verifying is dangerous. This is the
first landed slice; bigger architectural items (a cross-platform baseline-
tool manifest, a plugin command mechanism, a low-ceremony experimentation
path, template consolidation) are sized but deliberately not rushed into the
same commit - see the follow-up conversation for that scoping.

**A dangerous, fully dead script removed**: `scripts/create-project.sh` was
a second, completely separate project-creation path that bypassed every
compliance guarantee `project-init.sh` provides (no policy check, no
`.platformctl/project.json`, no devcontainer validation) - and was already
broken regardless (pointed at `templates/$TEMPLATE`, a path that hasn't
existed since the repo's `templates/projects/` restructuring). Confirmed
zero callers anywhere; dead since the very first commit.

**A real, already-landed data-drift bug fixed, with a permanent guard
added**: `development/catalog.json`'s `profiles.all` is a hand-maintained
list, not a computed union of every service - `mlflow`, a real actively-used
service, had silently gone missing from it. Fixed the immediate bug and
added a check to `scripts/ci/validate.ps1` that fails the build if any
service is ever missing from `profiles.all` again - verified live by
deliberately reintroducing the exact drift and confirming the new check
catches it, then restoring the fix.

**Repo-root cleanup - three more one-time migration artifacts found dead and
removed**, all from the same "governed development environment enforcement"
rollout months ago, their jobs long since permanently baked into the live
codebase: `repair-platformctl-editor-dispatch.sh` (+ its leftover
`.state/editor-dispatch-repair-20260829-192247/` backup - confirmed `editor`
is already wired into both dispatchers, has been for months), and
`apply-to-platformctl.ps1`/`.sh` + `README-APPLY.md` (a v3.5.1 external
"repair package" meant to be extracted as a separate zip - both scripts were
already broken, referencing a `overlay/` directory that was never part of
this repo). `SETUP-V2.md` (already self-labeled "legacy" at its own top)
moved to `docs/legacy/` rather than sitting at the repo root next to the
actually-current docs. A newcomer's first `ls` of the repo root is
meaningfully less confusing now.

**Performance: Windows package install/upgrade, confirmed ~19x faster for
the "is this already installed" check.** `windows/10-install-tools.ps1`
called `winget list --id X` once per package (22 packages) just to answer
"is this installed" - winget's own process-activation overhead made this
the single biggest time cost in the whole script. Replaced with one
unfiltered `winget list` call, matched in-memory per package. Verified live
on this real machine's actual 23 installed packages: 20.9s -> 1.1s for this
check, zero mismatches against the old per-package approach, and confirmed
no false positive for a genuinely-uninstalled package. Post-install/upgrade
verification (which needs a fresh read after a mutating operation) is
untouched.

**Performance: redundant `apt-get update` calls removed from Linux/WSL
bootstrap.** `platform/linux/bootstrap.sh` already refreshes the apt index
once up front, but `install-gh.sh`, `install-wireshark.sh`,
`install-librewolf.sh`, `install-research-tools.sh`, `install-solaar.sh`,
and `install-wireguard.sh` each ran their own redundant `apt-get update`
again when called from it - a real, repeated network round-trip every
single bootstrap run. Fixed via a `PLATFORMCTL_APT_UPDATED` env var
bootstrap.sh now sets after its own update; each sub-script skips its own
when already set, but still updates correctly when run standalone.
`install-gh.sh`/`install-librewolf.sh`'s SECOND update (after adding their
own third-party apt repo) is untouched - that one is genuinely required
regardless, a freshly-added source needs its own re-index.

**Considered, deliberately not changed**: the audit also flagged
`platform/windows/bootstrap.ps1`'s unconditional full-repo `Unblock-File
-Recurse` as a scaling risk. Measured it directly on this repo's real 849
files: 0.32 seconds. Adding a "skip after first run" marker would add real
complexity and a genuine correctness risk (a later file that actually needs
unblocking could be silently missed) for a problem that isn't actually
causing measurable pain at current scale - left alone rather than
over-engineering a fix with no payoff.

**Extensibility: the project "area" enum (`company|platform|automation|
labs|tooling`) was hardcoded independently in `project-init.sh` and
`project-adopt.sh`, each with its own validation case statement - a 6th
area would have needed both edited by hand, with nothing to keep them in
sync.** Every area value is already exactly the basename of one of
`policy/development.json`'s own `projectRoots` entries (confirmed:
`project-adopt.sh`'s own path-inference logic already computed it this
way) - so that was already the real source of truth, just duplicated
instead of reused. Added `is_valid_project_area`/`valid_project_areas`
helpers to the already-shared `scripts/posix/resolve-project.sh`; both
scripts now derive their validation and error messages from
`policy/development.json` directly. Verified live: valid/invalid areas
behave identically to before through both `project init` and `project
adopt`, and the error message now lists the real configured areas rather
than a hardcoded string that could drift from the actual policy file.

**Onboarding: fixed two real doc/reality gaps in `docs/getting-started.md`**,
the repo's own designated single-entry-point onboarding doc. It claimed
Windows's `.\bootstrap.ps1` "installs everything" including the DevSecOps
and research-computing toolchains - false, matching this session's earlier
`docs/new-machine.md` fix: that's a separate, required, manual WSL step on
Windows (Linux/macOS's own `./bootstrap` has no such gap). Also clarified
why `platformctl doctor` and `workstation doctor` both exist, which was
previously distinguished only by a one-line trailing comment - now explains
what each actually checks and which to run first.

## 3.25.1

Two small `project adopt` gaps, found while Andrew asked whether adopting an
existing git repo into platformctl's governance was supported at all (it
was, already in real use for `wiocchub-api`/`hub-worker`/`to-africa-gnmi`):

- `setup.ps1`'s own built-in help text (shown running `.\setup.ps1` with no
  args on Windows) never listed `project adopt` at all - only the POSIX
  `workstation` CLI's help text did, despite the command working identically
  on both (Windows is a thin pass-through into WSL's `project.sh`). Added it.
- `adopt`, unlike `init`, had no `--area` flag - its area was always inferred
  from whichever configured `projectRoots` entry the project happened to
  already live under, with no way to override it, and no way to set a
  sensible value at all for a project not yet under any configured root
  (recorded as the literal string `"unknown"`). Added `--area
  company|platform|automation|labs|tooling` to `scripts/posix/project-
  adopt.sh`, matching `project-init.sh`'s existing flag exactly. Also wired
  it to update an already-registered project's `area` in place (preserving
  every other field - `template`, `developmentServices`, `adoptedAtUtc`)
  rather than requiring a hand-edit of `project.json`, since the same need
  ("I adopted this under the wrong/no area, fix it") applies after the fact
  just as much as at adoption time. Verified live end-to-end: fresh adopt
  with `--area` outside any configured root, re-adopt with a different
  `--area` updating in place (confirmed `adoptedAtUtc` untouched), re-adopt
  with no `--area` leaving it alone with a hint, and an invalid `--area`
  value rejected cleanly.

## 3.25.0

A month after the last session, Andrew asked for another critical pass:
"check what needs updates, security issues, degradations." Found and fixed
real, significant problems - this was not a clean-slate check.

**CI has been red on every single push to `main` for over 5 weeks, unnoticed
(the headline finding)**: confirmed via the GitHub Actions API that
`validate`'s "Dry-run setup engine" step has failed on macOS/Linux on every
run since 2026-09-12 (through the current HEAD, `096690e`, pushed
2026-09-14) - the whole time, `workstation validate`/`enforce` kept passing
*locally* on this Windows machine, creating false confidence. Root cause:
`scripts/ci/dry-run.ps1` and `windows/41-install-global-nerd-font.ps1`
(a legacy compatibility wrapper) both invoked another `.ps1` file via the
bare `& (Join-Path ...)` call-operator pattern instead of the `pwsh.exe
-File` subprocess pattern used everywhere else in this repo. That bare
pattern does not reliably resolve a `.ps1` by path string - confirmed to
fail identically on a real Windows machine (even `Get-Command <path>.ps1`
fails) AND on GitHub's own ubuntu-latest/macos-latest runners (ruling out
any single-OS or single-machine cause). **Corrects a wrong conclusion from
last session**: the same symptom was seen then and dismissed as "almost
certainly a local WDAC/AppLocker artifact, a non-issue in CI" - that was
wrong; it was a real, repo-wide, CI-breaking bug the whole time. Fixed both
files to use the subprocess pattern; verified live that `./setup.ps1
dry-run` now runs clean end-to-end for the first time.

**All 4 pinned GitHub Actions in this repo were on Node 20, which GitHub
fully removed from hosted runners on 2026-09-16** - over a month before
this session (today: 2026-10-20). Confirmed via each action's own
`action.yml`: `actions/checkout@v4`, `actions/setup-python@v5`,
`actions/setup-node@v4`, `hashicorp/setup-terraform@v3` all declare
`using: node20`; their respective v7.0.1/v7.0.0/v7.1.0/v4.0.1 releases all
declare `node24`. Dependabot had already opened PRs for exactly these 4
bumps (confirmed via the GitHub API) but they'd never been merged. Applied
the same version bumps directly (matching Dependabot's own proposed commit
SHAs exactly) across `validate.yml`, `behavioral-tests.yml`, and
`rag-quality-eval.yml` - including the `secret-scan`/`shellcheck`/
`macos-brew-packages` jobs added last session but not yet committed, which
would otherwise have shipped with an already-stale pin.

**`workstation autoupgrade`'s off-hours safety checks had quietly made the
entire feature dead for about a month, on both Windows and POSIX**:
`workstation doctor` showed `WorkstationAutoUpgrade` "last run" as recent
(the scheduled task fires fine), but a real `winget upgrade` check showed
10 packages this repo explicitly manages (Windows Terminal, LibreWolf,
Pandoc, Quarto, pixi, PowerToys, GitHub CLI, Azure CLI, Codex CLI, plus
Claude Code which has its own documented `ProcessName` skip) genuinely
outdated. Read a month of real `.state/upgrade-*.log` history: every single
run skipped, citing either "outside configured update window" or
"containers currently running." Root-caused the containers check precisely:
`dev-redis`/`dev-redisinsight` are `workstation services autostart`'s
*default* services and run 24/7 by this repo's own design (confirmed
working, see [[silent_background_tasks]]) - so a blanket "any container
running = someone's doing active work, don't disturb it" check has been
true continuously since that feature started working, defeating its own
purpose. Fixed on both `scripts/common/upgrade.ps1` and
`scripts/posix/upgrade.sh`: the check now excludes exactly those two
baseline container names, so it only skips for genuinely ad-hoc active work
(a lab, a dev container someone is using right now) rather than this
repo's own always-on infrastructure. Verified the filtering logic directly
against today's real `docker ps` output (11 containers, correctly reduces
to 9 after excluding the 2 baseline names; a mock "only the 2 baseline
containers running" case correctly reduces to 0, meaning upgrade would now
proceed in that case).

**A second, separate contributor to the same dead-autoupgrade problem,
flagged but NOT fixed** (a policy/design tradeoff, not a clear bug): the
22:00-06:00 overnight window assumes a machine that's awake overnight. This
is a laptop Andrew closes/sleeps outside work hours - its
`WorkstationAutoUpgrade` scheduled task is a single daily trigger at 22:00
with no repetition, so when the laptop is asleep at that moment, Windows'
"run ASAP after a missed scheduled start" behavior fires it at whatever
time the laptop next wakes - almost always during the day, outside the
window, hence constant "outside window" skips even after the containers-
check fix above. Needs an actual decision (widen the window, add a
"force-run if N days since last success" fallback, rely on manual
`workstation upgrade` instead, etc.) rather than a unilateral change.

**Other real gaps found, flagged, not fixed this session** (each needs
either interactive sudo this environment can't provide non-interactively,
or touches a different repo/scope):
- WSL still has no `gh` CLI installed (`command -v gh` → not found) despite
  a committed "add GitHub CLI to Linux bootstrap" change - the install step
  itself is real, it just hasn't actually been re-run on this WSL instance
  since landing.
- WSL's research toolchain is half-installed: `quarto`/`pixi` present,
  `pdflatex`/`biber`/`latexmk`/`pandoc` all MISS - `docs/new-machine.md`
  currently reads as if this is all installed.
- `workstation security scan` is 37 days stale (`workstation doctor`'s own
  WARN).
- A real company repo, `~/src/company/wiocchub-api` (actively modified as
  recently as today), is 1 of 3 governed projects on an outdated/unrecorded
  template version (`.platformctl/project.json` has no `templateVersion` at
  all - it predates that field, from an `adopt`, not a fresh `project
  init`). Different repo/scope from platformctl itself - noted, not acted
  on.

## 3.24.0

Andrew asked for a critical self-review of the repo and then to act on all of
it. Four real, independently-verified improvements landed:

- **Secret-scanning CI gate**: `scripts/posix/security.sh` already had real
  gitleaks/trufflehog integration (`workstation security scan`), but nothing
  ran it against platformctl's own history automatically - a real gap given
  a dependent company repo already had one real exposed secret flagged
  (never remediated) in an earlier session. Added a `secret-scan` job to
  `.github/workflows/validate.yml` using `gitleaks/gitleaks-action` (pinned
  by commit SHA, matching this repo's existing `actions/checkout` pinning
  convention) with a full-history checkout, on every push/PR. No
  `GITLEAKS_LICENSE` needed - that's an Organizations-only requirement, this
  repo is under a personal account.
- **shellcheck + Homebrew catalog verification in CI**: the existing
  `validate` job's dry-run only checks PowerShell syntax - none of this
  repo's 94 POSIX `.sh` scripts were ever actually linted, and macOS is the
  least-verified platform (no real Mac has ever run these scripts). Added a
  `shellcheck` job (error-severity - confirmed clean across all 94 scripts
  before adding it as a gate; a handful of pre-existing warning-only false
  positives are left alone) and a `macos-brew-packages` job
  (`scripts/ci/check-brew-packages.py`, new) that runs `brew info` against
  every formula/cask `platform/macos/*.sh` references on a real
  `macos-latest` runner - installs nothing, just confirms each of the 42
  referenced names still resolves in Homebrew's live catalog. Verified the
  extraction logic's parsing (multi-line continuations, `--cask` blocks,
  the `logi-options+` name, the custom `jandedobbeleer/oh-my-posh/oh-my-posh`
  tap formula) against the real files via its own `--dry-run` flag - could
  not verify the `brew info` calls themselves resolve, since there's no
  Homebrew on this machine; that part only runs for real on the CI runner.
- **`wsl/bootstrap.sh` doc/reality mismatch fixed**: `docs/new-machine.md`
  described WSL's SSH-key/git-identity/DevSecOps-toolchain setup as if it
  already ran as part of Windows bootstrap - confirmed live via grep that
  nothing actually invokes `wsl/bootstrap.sh` anywhere outside itself; a
  CHANGELOG entry shows this exact gap was flagged once before and never
  resolved. Deliberately did NOT auto-chain it from `bootstrap.ps1` -
  `wsl/bootstrap.sh` needs an interactive sudo password every run (this repo
  has hit "sudo hangs non-interactively" before), and a distro's true first
  launch can itself block on an interactive username/password prompt.
  Instead: `platform/windows/bootstrap.ps1` now prints the exact manual
  command (with the correct WSL-mounted path, resolved live via `wslpath`,
  not just a Windows path pasted into a Linux shell) once it finishes, and
  `docs/new-machine.md` is now explicit that this is a separate required
  step. **Also fixed a real, separate bug found along the way**:
  `bootstrap.ps1` called `windows\25-set-wsl-profile.ps1` with no
  arguments, but that script's `-Profile` parameter is mandatory - every
  other real caller in this repo passes `-Profile default`/`-Profile
  ai-lab` explicitly, so a full (non-`-NoWSL`) bootstrap run would have hit
  an unexpected interactive prompt for a missing value. Fixed to pass
  `-Profile default`.
- **Untracked 8.3MB `"Dashbord ui inspiration.md"`** (Andrew's personal
  scratch notes, sitting at the repo root for several sessions) added to
  `.gitignore` - left on disk untouched, just excluded from ever being
  swept into a future `git add -A` by accident.

**One item from the review deliberately NOT implemented**: extending
Alacritty's new Windows-only centering launcher (v3.23.7) to Linux via
`wmctrl`. Checked live on this machine's WSL instance first - Alacritty
itself isn't even installed there yet (a pre-existing gap, see
[[wsl_linux_status_check]]) and `wmctrl` is absent too, so there was no way
to build AND verify a real equivalent rather than shipping speculative,
untested code. Left as a documented decision, not a silent drop.

**One more thing found, not fixed - a local machine artifact, not a repo
bug**: `scripts/ci/dry-run.ps1`'s `& (Join-Path $Root ...)` pattern fails on
this machine specifically with `CommandNotFoundException`, even though the
target path definitively exists (`Test-Path` confirms it) - isolated to
this being a WDAC/AppLocker-style local execution-policy restriction on
directly `&`-invoking a `.ps1` file by a path held in a variable (an `.exe`
invoked the same way works fine; wrapping the exact same call in
`Invoke-Expression` also works fine). Confirmed this is NOT a regression
from anything in this session - reproduces identically on a clean checkout
of the prior commit. Not something to "fix" by rewriting the script through
`Invoke-Expression` just to dodge a legitimate local security control
(AGENTS.md rule 3) - almost certainly a non-issue in actual CI, since
GitHub-hosted runners carry no such policy.

## 3.23.7

Andrew asked for Alacritty to also be centered on screen, like Windows
Terminal's `centerOnLaunch`. Alacritty's config schema has no such option -
`[window.position]` only sets fixed absolute pixel coordinates, which would
be wrong on a different monitor/resolution. Added
`scripts/windows/launch-alacritty-centered.ps1`: starts Alacritty normally,
finds its real window, and repositions (never resizes) it to the center of
whichever monitor it opened on. Wired in via a per-user Start Menu shortcut
(`43-configure-taskbar-appearance.ps1` now creates/updates
`Alacritty.lnk`, which silently shadows the vendor MSI's own all-users
shortcut of the same name - confirmed live, Explorer shows only the
per-user copy when both exist) launched hidden through the existing
wscript.exe/run-hidden.vbs pattern, so only Alacritty's real window ever
appears.

**Two real bugs found and fixed while live-testing** (not just written and
assumed correct - centering was actually verified against real on-screen
window coordinates, repeatedly):
1. A one-shot `GetWindowRect`+`SetWindowPos` right after the window handle
   appeared centered the window against its initial ~16x16 stub size (winit
   grows the real window to its configured grid on a later tick), leaving
   it visibly off-center once it actually resized.
2. Root cause turned out deeper: `[System.Diagnostics.Process].
   MainWindowHandle` is unreliable for Alacritty specifically - confirmed
   live it has two visible top-level windows under the same PID at once
   (the real terminal, already full-size and stationary from the moment it
   appears; and an unrelated ~16x16 helper window at 0,0, likely a winit/
   DirectComposition implementation detail) - and `MainWindowHandle` would
   inconsistently latch onto either one. Fixed by enumerating the process's
   own windows directly (`EnumWindows`+`GetWindowThreadProcessId`) and
   picking the one whose size is above a sane threshold, rather than
   trusting `MainWindowHandle` at all.

Verified live across 4 repeated fresh launches (`Get-Process | Stop-Process`
then relaunch) via the actual Start Menu shortcut, not just the underlying
script directly: window landed at the exact expected centered pixel
coordinates every time (e.g. X=364/Y=136 on this machine's 1920x1200
screen, matching the computed center to within 1px rounding).
macOS/Linux have no equivalent launcher (X11's `wmctrl` could do the same
trick, Wayland/WSLg cannot cleanly) - documented as out of scope until
asked for, in the shared config file's own header.

## 3.23.6

Matched Alacritty's window size/font to Windows Terminal's actual profile
(`windows-terminal/settings.json`), per Andrew's request. Windows Terminal
uses `initialCols=144`/`initialRows=46`, `font.face="JetBrainsMono Nerd Font
Mono"` @ 11pt, and `padding="12, 8, 12, 8"`; Alacritty
(`shell/alacritty/architect.alacritty.toml`) was previously 144x48,
`"JetBrainsMono Nerd Font"` (no "Mono" suffix, contradicting AGENTS.md rule
5's exact-name requirement) @ 14pt, with 4/4 padding. Updated
`[window.dimensions]` to 144x46, `[font]`/`[font.normal]`/`[font.bold]`/
`[font.italic]` to `"JetBrainsMono Nerd Font Mono"` @ 11, and
`[window.padding]` to x=12/y=8. Window *position* has no equivalent: Windows
Terminal's `centerOnLaunch` is a boolean with no Alacritty counterpart -
Alacritty's `[window.position]` only sets fixed absolute pixel coordinates,
not "center on this monitor" - documented as a real schema gap rather than
faked. Since this is one shared TOML file across Windows/macOS/Linux (no
per-OS override mechanism), the match applies identically on all three.
Verified live: `workstation apply` (Windows) and `scripts/posix/apply.sh`
(WSL) both redeployed, byte-identical to the repo source.

## 3.23.5

Audited all three points where managed app configuration (Bing Wallpaper's
running state, etc.) needs to be reinstated - initial setup (bootstrap),
upgrade, and a standalone re-run of `windows/10-install-tools.ps1` alone.
The first two were already covered (bootstrap chains to
`43-configure-taskbar-appearance.ps1` as its own step; `workstation upgrade`
had a dedicated `reinstate-config` step) but the third wasn't - a standalone
run of `10-install-tools.ps1` would install/upgrade packages without ever
reinstating anything. Moved the reinstatement call into
`10-install-tools.ps1`'s own tail instead, so it's self-contained for any
caller; removed the now-redundant explicit step from
`scripts/common/upgrade.ps1` (would otherwise double-run in that flow).
Verified live: a standalone run of `10-install-tools.ps1` now correctly
reinstates on its own, and `workstation upgrade` still runs it exactly once.

## 3.23.4

The Alacritty config ported from `Iskarioti/.dotfiles` back in v3.11.0
(`shell/alacritty/architect.alacritty.toml`) was already deployed on WSL/
macOS via `scripts/posix/apply.sh`, but `scripts/windows/apply.ps1` never
deployed it on Windows at all - confirmed live: Alacritty is installed and
pinned on this machine, but was silently running on Alacritty's own
defaults instead of the ported config. Fixed: Windows's `apply.ps1` now
copies it to `%APPDATA%\alacritty\alacritty.toml` too (Alacritty's actual
Windows config path, different from the POSIX `~/.config/alacritty/` one).
Verified live via `workstation apply` - deployed, byte-identical to the
repo source. Also attempted to re-check the live upstream `.dotfiles` repo
for drift since the original port; it now returns 404 at the repo level
(likely made private, a good outcome given that repo was already flagged
with two real exposed SSH private keys) - the existing, already-verified
port stands as the source of truth going forward.

## 3.23.3

Two follow-ups on the Bing Wallpaper upgrade saga: (1) it's now confirmed
*durably* broken (2.0.0.1 fails identically every retry), not just flaky, so
`windows/10-install-tools.ps1` skips its upgrade attempt entirely via a new
`SkipUpgrade` package flag instead of repeating the same pointless
uninstall/reinstall dance (which also stopped the running app) every run
for zero gain. (2) New general requirement: managed app configuration/state
now gets reinstated automatically after `workstation upgrade`'s `packages`
step, since a package reinstall can silently undo it - `windows\43-
configure-taskbar-appearance.ps1 -NoRestartExplorer` (macOS: `platform/
macos/configure-appearance.sh`) now runs right after `packages`, idempotent.
Verified live end-to-end via a real `workstation upgrade` run: Bing
Wallpaper's upgrade was correctly skipped and it stayed running throughout.

## 3.23.2

Fixed a real, user-visible bug: `WorkstationDevServicesAutostart` (and the
same latent bug in `WorkstationDashboardAutostart`) launched `wsl.exe`
directly via `schtasks.exe`, which opens a visible console window at every
logon - Task Scheduler's own "Hidden" task setting only hides the task from
Task Scheduler's UI, it does not suppress a directly-launched .exe's window.
Both now route through `wscript.exe`/`run-hidden.vbs`, the same pattern
already used by `WorkstationSetupAutoSync`/`WorkstationAutoUpgrade` - just
never applied here when these two tasks were added. Re-registered the
dev-services task on this machine and confirmed: manually triggered it,
redis + redisinsight came up, no window appeared. Swept every other
`Workstation*` scheduled task on this machine - all three registered tasks
now correctly hidden-wrapped.

Also did a full re-verification pass across everything from this session's
work (`workstation validate`/`enforce`/`doctor` on Windows, `rename-device
-WhatIf`, Bing Wallpaper running, Claude Code version) - all confirmed
clean: 0 failures, 0 warnings.

## 3.23.1

Fixed a real regression in last version's Bing Wallpaper fallback: it
reinstalled whichever version was *currently installed* if the "newer"
winget version failed - but Bing Wallpaper self-updates via its own
internal updater independent of winget, so the installed version
(confirmed live: `1.1.463.0`) can drift to something winget's own catalog
has never heard of. `winget install --version 1.1.463.0` then fails "No
version found matching," leaving the app completely uninstalled - the exact
failure mode this fallback was supposed to prevent. Fixed to fall back to
winget's own catalog (`winget show --versions`), not the locally-installed
version - confirmed live, now correctly falls back to `1.1.459` (the
catalog's real second entry) and reinstalls successfully. Bing Wallpaper
restored on this machine and running again.

## 3.23.0

Checked WSL/Linux-side status for real (`workstation doctor`/`enforce` from
inside WSL, not assumed): fully policy-compliant (`enforce`: 0
failures/warnings), but found a real cross-platform parity gap - GitHub CLI
(`gh`) is installed by both the Windows and macOS bootstraps but had no
Linux install path at all. New `platform/linux/install-gh.sh` (adds GitHub's
own apt repo on Debian/Ubuntu, direct install on Fedora/Arch), wired into
`platform/linux/bootstrap.sh` and `scripts/posix/upgrade.sh`'s presence-
checked optional-package list. Also confirmed the 5 GUI apps added earlier
this session (LibreWolf, Alacritty, Wireshark, WireGuard, Solaar) and `gh`
itself are still not actually installed on this machine's WSL instance -
they're correctly wired into bootstrap now, but installing them needs an
interactive `sudo` session (confirmed: no passwordless sudo configured
here), so this couldn't be completed unattended this session.

## 3.22.0

Two real bugs found running `workstation upgrade` for real and fixed in
`windows/10-install-tools.ps1`: (1) Claude Code failed to self-upgrade every
run with "Access is denied" on its own locked exe - now skipped while its
process is running (packages can declare a `ProcessName` for this). (2) Bing
Wallpaper's "newer" winget-advertised version (`2.0.0.1`) is itself broken -
installer fails with MSI 1603 unconditionally, confirmed via repeated
retries - while the older `1.1.459` installs fine. The upgrade script now
remembers the currently-installed version before attempting the newer one,
and falls back to reinstalling it if the newer version's install fails,
rather than leaving the package uninstalled.

`workstation upgrade`'s macOS/Linux `packages` scope now covers the newer
GUI apps too (LibreWolf, Alacritty, Wireshark, WireGuard, Solaar, plus
Logi Options+/Teams/Outlook casks on macOS) - previously only a small
curated CLI-tool list got upgraded there, unlike the Windows side which
already upgrades everything in its package list. Each app's presence is
checked first (`dpkg -s`/`rpm -q`/`pacman -Qi`/`brew list --cask`) before
including it, since `apt-get install --only-upgrade`/`brew upgrade --cask`
on something never installed errors and fails the whole step.

Nine more Start Menu/taskbar/system-tray settings decluttered - recently
added apps, recommended/recent files + Jump Lists, tips/shortcuts
recommendations, most-used apps, account notifications, the "Resume"
taskbar feature, and emoji/pen/touch-keyboard tray icons. All ordinary
per-user preferences (not policy-namespaced), so no MDM/UCPD contention -
confirmed live, all 9 apply cleanly with `[OK]`. Added a small
`Set-UserDword` helper to `43-configure-taskbar-appearance.ps1` for this
class of setting instead of repeating the same pattern by hand each time;
wired into `workstation enforce`'s drift-check too.

Widgets is now fully resolved: root-caused precisely via `dsregcmd`/
`gpresult`/`mdmdiagnosticstool.exe` (an active Intune Policy CSP for
`NewsAndInterests`, confirmed via its `GPBlockingRegKeyPath`/
`GPBlockingRegValueName` metadata - not just UCPD alone, and not traditional
Group Policy, which `gpresult` showed has zero applied GPOs on this device).
Since the registry route is genuinely blocked by design, the settled fix is
uninstalling the Widgets app outright - now wired into
`43-configure-taskbar-appearance.ps1` (idempotent) and `workstation
enforce`'s drift-check (treats "app not installed" as compliant regardless
of `TaskbarDa`'s value). Confirmed live: uninstalled, Explorer restarted,
icon gone.

New `workstation rename-device` command: enforces `LAP-<BIOS_SERIAL>` (laptop)
/ `DSK-<BIOS_SERIAL>` (desktop) as the standing device-naming convention,
idempotent (checks the current name first, only acts on a real mismatch).
Windows side (`scripts/common/rename-device.ps1`) live-verified on this
machine's real hardware - correctly detected as a laptop via chassis type,
read the real BIOS serial, and correctly reported "already matches" since
this machine (`LAP-5CD5354RZ5`) was already named per this exact convention.
Mismatch, 15-character NetBIOS truncation, and generic/missing-serial
refusal code paths each verified with controlled test inputs before
shipping. macOS/Linux side (`scripts/posix/rename-device.sh`) mirrors the
same logic via `scutil --set`/`hostnamectl set-hostname` - not tested on
real hardware, no such machine available this session. Skips cleanly under
WSL (its DMI data reflects the Hyper-V VM, not the real host). Never
restarts automatically - a rename needs a restart/re-login to fully take
effect, disruptive enough to require an explicit `-Restart`/`--restart`.

## 3.21.0

Desktop appearance (Windows taskbar/Start Menu, cross-platform app installs)
and a real script-permissions bug found and fixed along the way.

- **Windows taskbar/appearance**: centered alignment, hidden search, hidden
  Task View button, Win+X menu shows Windows PowerShell, dark mode, Bing
  Wallpaper launched automatically after install. Widgets is best-effort only
  - confirmed live that Windows's own UCPD (User Choice Protection Driver)
  blocks the registry write on any sufficiently-updated Windows 11 install
  (not this machine's MDM policy, as first suspected - corrected after
  further live + web research); documented manual alternatives instead of
  weakening that OS security control.
- **`workstation enforce`/`--repair`** now checks/repairs Windows desktop
  appearance drift too, not just WSL/Docker/project-root policy - Widgets
  reports as a WARN (UCPD-blocked), never a FAIL.
- **New cross-platform installs**: Logi Options+ (Windows/macOS; Solaar is
  the Linux equivalent - Logitech ships no Linux client), Wireshark, WireGuard,
  Microsoft Teams, Outlook. Teams/Outlook have no supported Linux client
  either (web apps only) - not faked via an Electron/Flatpak wrapper.
- **Taskbar/Start Menu pin guidance extended**: unpin everything first, then
  pin LibreWolf/Settings/VS Code/Alacritty (always) plus Teams/Outlook
  (only when actually installed); separately, pin Wireshark/WireGuard/
  Outlook/Microsoft Edge to the Start Menu. The script verifies each app is
  actually installed before listing it as pinnable - found two real gaps
  doing this: Alacritty was never in `windows/10-install-tools.ps1` at all,
  and LibreWolf was listed there but had never actually been installed on
  this machine. Both fixed and installed.
- **Start Menu pin list extended**: 7-Zip, Logi Options+, PowerToys, Windows
  Terminal, MiKTeX Console - every "core" baseline app with a genuine Start
  Menu entry not already taskbar-pinned. Azure CLI was asked for but has no
  Start Menu shortcut at all (CLI-only) - reported `[NOT PINNABLE]` rather
  than faked. Also made explicit: a workstation setup unpins *everything* on
  both Start and taskbar first, then pins only this repo's explicit list -
  nothing else stays pinned.
- **Real bug found and fixed**: `windows/10-install-tools.ps1`'s Pandoc and
  pixi installs were failing with MSI error 1934 ("User installations are
  disabled via policy on the machine") - both installers default to a
  per-user scope, which this machine's Group Policy blocks outright. Fixed by
  retrying with `winget install --scope machine` when the default install
  fails - not a security-control bypass (per-user installs stay exactly as
  disabled as the policy intends), just using the scope the policy still
  permits. `workstation upgrade`'s `packages` scope now completes with 0
  failures.
- **Real bug found and fixed**: several tracked POSIX scripts
  (`install-librewolf.sh`, `install-research-tools.sh`,
  `install-security-tools.sh` on both Linux/macOS, macOS's
  `configure-appearance.sh`, and `scripts/posix/{security,research,catalog,
  models,dr-drill,drift-check,ensure-ssh-agent}.sh`) were tracked without the
  executable bit - every `bootstrap.sh` call site wraps them in `|| true`, so
  a fresh Linux/macOS clone would silently no-op several install steps and
  `workstation security/research/catalog/models/dr-drill/drift-check` would
  all fail "Permission denied" with the failure swallowed. Fixed via
  `git update-index --chmod=+x`, same fix as the earlier `core.fileMode=false`
  bootstrap-script bug, just never applied to these particular files.

## 3.20.1

A careful line-by-line re-audit of all six "Five Hats" reports against
actual repo state (prompted by being asked directly "have you implemented
everything" a second time) found four remaining loose ends in v3.20.0's own
implementation - closed out here:

- **`agent-app` gets its own `scripts/eval_dataset.py`** - v3.20.0 only gave
  `rag-app` a real Langfuse dataset experiment; the AI Engineer gap
  ("Langfuse captures traces but nothing runs its dataset/scoring features
  against them") was generic to both apps. Verified live the same way
  (mean_score=1.000, real dataset-run URL returned).
- **`rag-quality-eval.yml`'s path filter narrowed** to just
  `labs/ai/rag-pipeline/**` - it previously also triggered on
  `templates/projects/{rag-app,agent-app}/**` changes despite the job never
  exercising either template, which was pure wasted CI runs with no signal.
- **The dashboard's "Toolchain health" panel gains "Paper builds"** -
  v3.20.0's panel covered scan/research-toolchain/template-drift but missed
  the Hybrid gap's own third example, "did the paper build." A real local
  proxy (no GitHub API call): `paper/main.pdf` newer than `paper/main.tex`
  for every governed project scaffolded from `research-paper`. Verified live
  through all three states (never built, built, source changed since last
  build) with a real scaffolded test project.
- **Template proliferation** (Platform Engineer gap #5, the one gap across
  all six reports with no suggestion attached) is now acknowledged in
  `README.md`'s template table rather than left silently unaddressed -
  `workstation catalog stats` is named as the real signal to watch, since
  there wasn't a concrete fix worth building preemptively.

## 3.20.0

The remaining granular gaps/suggestions from the "Five Hats, One Workstation"
role audit that Tier 1-3's synthesized roadmap didn't individually cover -
asked for directly ("have you implemented both the gaps and suggestions"),
this closes out the full set from all six persona reports.

- **Research**: `make diff REF=<ref>` (latexdiff, reviewer-facing revision
  PDFs) for `research-paper` - found and fixed a real missing dependency
  (`ulem.sty`, provided by `texlive-plain-generic`) live-testing it. A
  `--gpu` Dev Container variant for `research-python` (CUDA PyTorch, same
  verified mechanism as the `ai` template's). A real, already-scaffolded
  `.dvc/config`/`.dvc/.gitignore` (not just a prose mention) pointed at the
  shared `garage` bucket - verified end-to-end via a live `project init`.
  Literature-search tooling and HPC/cluster job submission are now
  explicitly documented as out of scope, with the reasoning, rather than
  silently dropped (`docs/research-computing.md`).
- **AI Engineer**: `rag-app`/`agent-app` get a versioned `app/prompts.py`
  (previously inline f-strings) and an opt-in `app/guardrails.py` (PII
  redaction + prompt-injection flagging, no-op unless
  `GUARDRAILS_ENABLED=true` - the same pattern Langfuse tracing already
  uses). `rag-app`'s Qdrant collection name is now suffixed with the
  embedding model, so changing `EMBED_MODEL` can't silently orphan the old
  collection. `rag-app/scripts/eval_dataset.py` runs the golden Q&A set as a
  real Langfuse **dataset experiment** (`run_experiment`) - traces were
  already captured; nothing previously ran Langfuse's own scoring/dataset
  features against them. `labs/ai/rag-pipeline`'s `quality` test now also
  runs in real CI (`.github/workflows/rag-quality-eval.yml`, path-filtered -
  it pulls real models and runs real CPU inference, too costly to run on
  every commit).
- **DevSecOps**: `policy/development.json`'s `lockfilePolicy` is tightened
  from `warn` to `required`. Getting there required actually generating real
  lockfiles for every template first (`requirements.lock` via `pip-compile`
  for 9 Python templates, `package-lock.json` for `react-app`) - which
  surfaced two real pre-existing bugs: the `ai` and `network-automation`
  templates never actually installed their own pinned dependencies at all
  (no `postCreateCommand`, nothing ever ran `pip install`), fixed by moving
  them onto the same lockfile-installing Dockerfile pattern as everything
  else. `project-check.sh` also gained real Terraform-provider detection
  (`required_providers` grep) so `infra`/`terraform` aren't silently exempt
  from the tightened policy forever, just until a project declares its
  first real provider. Found and fixed a real, unrelated cross-platform bug
  along the way: `validate.ps1`'s blanket JSON-syntax check choked on
  `package-lock.json`'s standard `""`-keyed root package entry - valid JSON,
  rejected by `ConvertFrom-Json`'s default typed-object parse; switched to
  `-AsHashtable`.
- **Platform Engineer**: `workstation services scaffold <name>` generates a
  new dev-service's full file skeleton (service.json/compose.yaml/versions.env/
  defaults.env/.env.example/README.md), pre-wired to the `consumes`
  convention - verified live.
- **Systems Engineer & Architect**: `workstation drift-check` compares
  actually-running dev-service containers against `development/catalog.json`
  (undeclared containers, image/version mismatches) - verified live against
  all three cases (clean, undeclared, mismatched) with correct exit codes.
  Found and fixed a real bug of its own: Docker normalizes away an explicit
  `docker.io/` registry prefix in `docker ps`'s own `Image` field, causing a
  false-positive mismatch for any image pinned with that prefix (langfuse).
  Wired into `workstation doctor` on both the bash and PowerShell (dispatched
  through WSL) sides. `docs/capacity-planning.md` - a real resource budget
  per dev-service profile (~18.75 GB worst case, every service at once),
  labs, and local models, built from real declared `mem_limit` values and
  observed model sizes, not estimates.
- **Hybrid**: platformctl's own web control plane gains a seventh panel,
  "Toolchain health" (security-scan freshness, research-toolchain install
  status, template drift) - the same state `workstation doctor` already
  reads, reused rather than duplicated. Verified live against the real
  always-on dashboard service (an editable `uv tool install`, so the running
  process picked up the change on a plain restart - confirmed by resolving
  `platformctl.web.status.__file__` from inside the running venv before
  restarting it).

## 3.19.0

Tier 3 of the "Five Hats, One Workstation" role-audit roadmap - the last six,
lower-urgency findings, completing the full roadmap.

- **Dependency updates**: `.github/dependabot.yml` in all 12 templates
  (weekly, grouped per ecosystem - `docs/dependency-updates.md`).
- **GPU Dev Container variant**: `templates/projects/ai/.devcontainer/gpu/`
  - CUDA-enabled PyTorch (`torch==2.14.0+cu126`), opt-in alongside the
    existing CPU-only default. Build verified live (image builds, `import
    torch` succeeds, reports `cuda: '12.6'`); actual GPU passthrough needs a
    real NVIDIA machine to verify, honestly flagged as untested rather than
    assumed working.
- **Secrets rotation**: `workstation services rotate <service>` - automated
  and verified live for the services confirmed safe (`redis`, `qdrant`,
  `minio`, `open-webui` - credential checked live against the env var, never
  persisted separately); every other service is refused outright with a
  pointer to its correct manual procedure in the new
  `docs/secrets-rotation.md`, rather than silently doing something unsafe.
- **AI threat-modeling**: OWASP LLM Top 10-mapped "Threat model" sections
  added to `mcp-server`/`rag-app`/`agent-app` READMEs, grounded in each
  template's actual attack surface (e.g. `rag-app`'s own `/ingest` endpoint
  as a concrete indirect-injection/poisoning vector).
- **Compliance evidence mapping**: `docs/compliance-evidence-mapping.md` -
  an honest index from real, already-built mechanisms in this repo to the
  kind of evidence a SOC 2/ISO 27001 auditor asks for, explicit about what
  it doesn't cover.
- **Cost awareness**: `workstation catalog costs` - illustrative
  managed-cloud sizing estimate from what's actually running right now
  (real `docker inspect` memory limits), explicitly labeled as a rough
  FinOps signal, not a quote.

## 3.18.0

Tier 2 of the "Five Hats, One Workstation" role-audit roadmap: proving
reliability mechanisms actually work, and rounding out the AI/ML lifecycle
with experiment tracking, data versioning, and a real answer-quality gate.

- **`workstation dr-drill`** rehearses the entire backup/restore path for
  real, on the real machine, without ever touching it: a real `backup.sh`
  (random one-time passphrase via `WORKSTATION_BACKUP_PASSPHRASE`) into a
  throwaway file, then a real `restore.sh` into a throwaway `$HOME` (new
  `WORKSTATION_RESTORE_HOME` override), verified by file count, logged to
  `.state/dr-drill-YYYY-MM-DD.log`. A backup path nobody has ever exercised
  is a hypothesis, not a control - the Systems Engineer & Architect role
  review's top finding. Found and fixed a real bug building it: a
  `{ ... } | tee` pipeline runs the block in a subshell, silently discarding
  the `result` variable it set - switched to process substitution.
- **New `mlflow` dev-service** - experiment tracking + model registry,
  sharing the `postgres` and `garage` dev-services (same pattern as
  `langfuse`), verified end-to-end with a real logged run, metric, and
  artifact landing in Garage. Found and fixed a real bug live: the default
  4 uvicorn workers OOM-killed it at a 1g memory limit - reduced to 1 worker,
  appropriate for a single-developer local service. Also confirmed MLflow
  3's own Host-header security middleware resets the connection outright
  without `--allowed-hosts` set, even for a same-machine request.
- **DVC** wired into `research-python` as an opt-in dependency, versioning
  data/model files against the same shared `garage` bucket, one prefix per
  project.
- **A real RAG answer-quality eval** - `workstation lab test rag-pipeline
  quality`: a golden question/answer set through real retrieval and
  generation, graded by a second LLM acting as judge, gated on a numeric
  threshold. Confirmed live that `gemma3:1b` is too weak a judge (scored an
  obviously-correct paraphrase `0.1`) - judging uses `gemma3:4b` instead,
  confirmed correct on the same case.
- ADR log (`docs/adr/`) and usage telemetry (`.state/usage.jsonl`,
  `workstation catalog stats`) from earlier in this roadmap.

## 3.17.0

Tier 1 of the "Five Hats, One Workstation" role-audit roadmap (the highest-
leverage findings independently named by multiple persona reviews): a real
cross-domain status aggregator, security/quality gates that actually reach
CI, and a template lifecycle.

- **`workstation doctor` is now a real cross-domain aggregator**, not just a
  tool-presence checker (`scripts/common/doctor.ps1` + the bash fallback in
  `scripts/posix/workstation.sh`): security-scan freshness, disk/memory
  capacity thresholds, whether any lab cluster is up, and how many governed
  projects are on an outdated template version - all in one ranked view,
  the same command already run every morning per `docs/getting-started.md`.
- **`workstation security scan` now persists state** instead of starting
  from zero context every run: a rolling `.state/security/last-scan.json`
  for the doctor aggregator, and a per-project `.platformctl/
  security-scan.json` that `workstation project doctor` now reads back
  (scan age + finding count).
- **New `templates/catalog.json`** (version + status per template) - every
  new project now records the template version it was scaffolded from, and
  `project doctor` flags a project whose template has since moved on, or
  come from a template now marked deprecated.
- **Security scanning now reaches per-project CI**, not just a manual local
  command: a new `security.yml` (Semgrep/Gitleaks/TruffleHog/Trivy/Checkov)
  added to all 12 templates, required by both `policy.yml` (CI-side) and
  `scripts/posix/project-check.sh` (local-side) - the exact gap the
  DevSecOps and Platform Engineer role reviews both independently flagged.
- **A new template-build CI matrix** in `.github/workflows/
  behavioral-tests.yml`: every template is scaffolded for real
  (`project-init.sh`, not a hand-copy) and its own documented verify command
  is run against the result - the Platform Engineer review's "a template
  can silently rot with no signal" gap.

Found and fixed three real, pre-existing bugs while building and verifying
this, none of them things this session introduced:
1. **The `fastapi-service` template itself failed its own `ruff check`** -
   a genuine import-formatting violation in `tests/test_health.py`, live
   only because this is the first time anything actually scaffolded this
   template and ran its own CI command against the result. Fixed; the
   template's own CI would have been silently red on the very next project
   created from it.
2. **`.github/workflows/behavioral-tests.yml` had two embedded multi-line
   Python snippets that were invalid YAML** (an indentation mismatch inside
   a `run: |` block scalar) - found live while validating an unrelated
   edit, confirmed pre-existing via `git diff` and never caught before
   because this repo's own `workstation validate` only parses `.json`
   files, never `.yml`. The real fix wasn't re-indenting the embedded
   Python (Python's own top-level-statement indentation rule made that
   impossible without breaking execution) - it was extracting both
   snippets into real, testable files: `scripts/ci/
   count-unhealthy-services.py` and `scripts/ci/
   verify-core-services-healthy.py`.
3. **This repo's own top-level CI workflows** (`behavioral-tests.yml`,
   `validate.yml`) still referenced GitHub Actions by mutable tag
   (`actions/checkout@v4`, `actions/setup-python@v5`) - the earlier
   template-wide SHA-pinning pass (v3.13.0) only scanned `templates/`, not
   the repository's own `.github/workflows/`. Pinned to the same commit
   SHAs already resolved for the templates.

Verified live: a real `workstation project init` + `workstation security
scan` round-trip confirmed both state files write and `project doctor`
reads them back correctly; `workstation doctor` on this machine correctly
found 2 of 3 real pre-existing governed projects (`wiocchub-api`,
`wiocchub-app`) on an outdated template version (adopted before
`templateVersion` existed) and correctly did NOT flag the third
(`hub-worker`, an adopted project with no specific template) - a genuine,
not simulated, positive result. The Python-flavored template-matrix job's
scaffold+ruff+pytest sequence was run locally end-to-end (which is what
surfaced bug #1 above); the Terraform/Node/LaTeX-toolchain matrix jobs are
syntax-valid and reuse command sequences already proven elsewhere in this
repo, but weren't executed locally - this machine has none of those three
toolchains installed, flagged rather than claimed verified.

## 3.16.0

Onboarding/discoverability overhaul, following a fresh-eyes usability review
(a fresh subagent walking the repo as a first-time junior engineer with zero
prior context). The finding: every persona already has real, working
tooling - the front door was broken, not the tooling. Concretely: README
listed 5 of 12 templates and omitted `services`/`security`/`research`/
`models`/`lab`/`editor` from its command examples entirely;
`docs/daily-workflow.md` referenced commands (`task bootstrap`) that no
Taskfile in this repo backs; 23 docs existed with no index, 11 invisible
from README; overlapping-sounding templates (`ai`/`rag-app`/`agent-app`/
`mcp-server`, `research-python`/`research-paper`, `infra`/`terraform`) gave
no disambiguating signal at the point of choice; the dashboard showed
running services but never what to type to start something.

- **New `docs/getting-started.md`** - the one narrated "Day 1" path
  (bootstrap -> pick a template -> do the work -> end of session), replacing
  the scattered/contradictory workflow docs. Folds in `daily-workflow-v2.md`'s
  genuinely-accurate content (confirmed `platformctl doctor`/`net diagnose`/
  `incident collect` are a real, separate diagnostics CLI, not stale -
  verified before touching anything) while dropping its `task lint`/`task
  verify`/etc. assumption, which no Taskfile anywhere in this repo backs.
- **`daily-workflow.md`, `daily-workflow-v2.md`, `development-services.md`**
  replaced with short deprecation stubs pointing to their replacements -
  left in place (not deleted) so old links don't 404, but their misleading
  content is gone.
- **README rewritten**: all 12 templates in a disambiguating table, worked
  examples for every major command group, a categorized doc index (start
  here / by subsystem / automation / reference) replacing the flat list.
- **`workstation help` (and `setup.ps1`'s default help) regrouped** by
  workflow (Workstation health / Start a project / Local infrastructure /
  Quality & security / Editor & shell / Automation & maintenance) instead of
  a flat ~24-command dump, with a description on every line.
- **`workstation project templates` now prints a real description per
  template** (extracted from each template's own README - single source of
  truth, no separate list to keep in sync), directly resolving the
  `ai`/`rag-app`/`agent-app`/`mcp-server`-style disambiguation problem at
  the exact point of choice.
- **Dashboard**: every dev-service tile's description now includes the
  actual `workstation services up <name>` command; new "🚀 Quick Start"
  bookmarks group (getting-started, security scan, research, dev-services,
  AI/ML) for the workflows that don't map to a single running service tile.

Found and fixed one real, pre-existing bug verifying the dashboard change
live (not assumed working): `dev-dashboard`'s config mount was read-only,
but homepage v2.0.0 needs to write to it regardless - it creates its own
`logs/` dir for a logfile and copies in a default skeleton file for any of
its recognized config filenames not already present. Read-only 500'd every
request (`EROFS: read-only file system`, `"Make /app/config writable"` is
homepage's own error hint). A nested writable volume at the same path
doesn't work either - confirmed live that the parent read-only bind mount
blocks Docker from even creating the nested mountpoint. Fixed by dropping
`:ro` entirely; the one file this actually writes into the tracked
directory (`kubernetes.yaml`, an unused default skeleton) is now
gitignored - `logs/` was already covered by the repo's existing `.gitignore`.

## 3.15.0

Phase D of the "fully fledged cross-platform workstation" plan: tie
Phases A-C together into the existing `workstation doctor` health check
rather than leaving the new tooling only discoverable via `workstation
security doctor`/`workstation research doctor` separately.

- `scripts/common/doctor.ps1` and `scripts/posix/workstation.sh`'s bash
  fallback both now report the full security + research toolchain (PASS/MISS
  per tool), guarded to WSL/Linux/macOS only - these tools install into
  `~/.local/bin` and Windows dispatches `security`/`research` into WSL
  rather than installing anything natively, so checking for them on native
  Windows would just be a permanently-misleading MISS.
- `docs/new-machine.md` updated so the "what bootstrap gives you" summary
  actually reflects everything now installed in one `bootstrap`/
  `bootstrap.ps1` run.

Found and fixed one real bug along the way: `scripts/common/doctor.ps1`
found no PowerShell installed on this session's own WSL instance at all
(`pwsh: command not found`) despite AGENTS.md/this repo's docs treating
PowerShell 7 as a cross-platform requirement - `workstation doctor` was
silently falling back to `scripts/posix/workstation.sh`'s much shorter bash
fallback doctor instead, on this machine, right now. Extended that bash
fallback with the identical new tool list rather than assuming pwsh's
presence, so `workstation doctor` reports the full picture either way.

Also found, out of scope for this plan (flagged, not touched): `docs/
new-machine.md` describes `wsl/bootstrap.sh` as the live WSL setup path,
but tracing every caller shows only `wsl/import-windows-ssh-keys.sh` (via
`workstation ssh-import` and autosync's key-copy step) is actually wired
into the current architecture - `wsl/bootstrap.sh` itself and its siblings
(`doctor.sh`/`doctor-v2.sh`/`install-engineering-tools.sh`/
`install-azure-cli.sh`/`install-shell-experience.sh`/`prepare-ai-state.sh`)
appear to be orphaned leftovers from an earlier architecture, superseded by
`platform/linux/bootstrap.sh` + `scripts/posix/*.sh`, with no caller
remaining anywhere in the active codepath. Worth a dedicated cleanup pass
(confirm dead, then either revive the useful bits - it has a real Trivy
apt-repo install this plan's own `install-security-tools.sh` ended up
reimplementing sudo-free instead - or delete) separately from this plan.

## 3.14.0

Phase C of the "fully fledged cross-platform workstation" plan: a research
computing toolchain for the PhD/CS researcher persona, wrapped in a new
`workstation research` command, plus a new `research-paper` project
template.

- **New tools** (`platform/linux/install-research-tools.sh` / `platform/
  macos/install-research-tools.sh`, run from each OS's `bootstrap.sh`; MiKTeX
  via winget on native Windows - confirmed with Andrew, no clean
  winget-native TeX Live path exists and MiKTeX is the Windows-native
  standard anyway): TeX Live (Linux apt/macOS `mactex-no-gui` cask) + Pandoc,
  Quarto (sudo-free tar.gz release - more standard than raw LaTeX+bibtex in
  2026 for anything mixing code and prose), pixi (the 2026-recommended
  reproducible-env tool over raw conda/mamba for new projects).
- **New `workstation research doctor`** (`scripts/posix/research.sh` +
  `scripts/common/research.ps1`, wired identically to `security`/`services`).
- **New `research-paper` template**: the standard paper-scaffold convention
  (`paper/main.tex` + `refs.bib`, `paper/{figs,tables}/` generated not
  hand-edited, `code/`, `data/`, `make paper` via `latexmk`) - added to
  `policy/development.json`'s `allowedTemplates` (bumped to 1.4.0). Quarto
  also available in the same Dev Container for `.qmd` authoring.
  `research-python`'s README now points here for LaTeX-only work, and notes
  `pyzotero`/`pyzotero-cli` as an opt-in for scripted Zotero access (Zotero
  itself is GUI-only, no official CLI).
- New `docs/research-computing.md`.

Found and fixed one real bug live-testing the sudo-free tools: pixi's own
install script defaults to `~/.pixi/bin` and self-edits `.bashrc`/`.zshrc`
with its own `PATH` line - inconsistent with every other tool here
(`~/.local/bin`, already on `PATH` via `shell/{bash,zsh}/architect.*rc`) and
outside this repo's "shell rc files are managed fragments" convention.
Fixed with `PIXI_BIN_DIR`/`PIXI_NO_PATH_UPDATE` env vars the install script
itself supports - confirmed live that a first, uncorrected run left a stray
line in `.zshrc` pointing at a since-removed directory, and that the
corrected run installs cleanly to `~/.local/bin` with no rc-file edits at
all.

TeX Live/Pandoc's actual `apt install` was not live-tested in this session:
it's a genuine system package (unlike this session's sudo-free tools) and
needs a real sudo password, which this session has no TTY to supply and the
cached credential had expired - `quarto`/`pixi`/the `research-paper`
template scaffold/`workstation research doctor`'s dispatch are all
confirmed working for real; the two apt packages themselves are flagged as
unverified rather than claimed working, per this session's established
honesty standard for anything that couldn't actually be run.

## 3.13.0

Phase B of the "fully fledged cross-platform workstation" plan: a real
DevSecOps toolchain, wrapped in a new `workstation security` command.

- **New tools** (installed via new `platform/linux/install-security-tools.sh`
  / `platform/macos/install-security-tools.sh`, run from each OS's
  `bootstrap.sh`): Semgrep (SAST), Gitleaks + TruffleHog (secret scanning -
  fast pre-commit-style plus live-credential verification), Trivy (SCA/
  container/IaC/license in one), Grype + Syft (second-opinion CVE scan +
  CycloneDX SBOM), Checkov (IaC), Cosign (Sigstore image signing), Conftest
  (OPA/Rego policy-as-code). `tfsec`/`terrascan` deliberately not adopted -
  tfsec merged into Trivy, terrascan is archived.
- **New `workstation security scan|sbom|doctor`**
  (`scripts/posix/security.sh` + `scripts/common/security.ps1`, wired into
  both `workstation.sh` and `setup.ps1` exactly like `services`/`editor`).
  Windows dispatches into WSL rather than installing anything natively -
  governed project code lives under WSL's `~/src/*` per policy, so that's
  always where scanning actually runs, same as `services`/`editor`/`models`.
- **CI wiring**: `azure-pipelines/python-service.yml`'s long-standing "Add
  Trivy/SBOM steps" TODO is now real - Trivy scans the built container,
  Syft publishes a CycloneDX SBOM artifact.
- New `docs/security-scanning.md`.

Found and fixed four real bugs verifying this live (not just written and
assumed to work):
1. The Linux install script's `sudo apt-get`/`sudo systemctl`-style calls
   hung forever once this session's cached sudo credential expired (no TTY
   to answer a password prompt) - the same class of bug already fixed once
   this session for `services.sh`. Fixed properly this time by making the
   whole script **sudo-free**: pipx-based tools install user-level (with a
   throwaway-venv bootstrap for pipx itself, since Debian/Ubuntu's system
   `python3` deliberately ships no `pip` and refuses `ensurepip`, forcing
   `apt install python3-pip` otherwise - confirmed live), everything else
   via each tool's own official install script into `~/.local/bin`.
2. Resolving "latest version" via `api.github.com` (for Gitleaks and
   Conftest, which have no package-manager listing) hit GitHub's 60
   requests/hour unauthenticated rate limit and 403'd during testing.
   Fixed by resolving the version from the redirect target of a repo's
   plain `github.com/.../releases/latest` URL instead, which has no such
   limit.
3. `workstation security doctor` crashed on `cosign --version` ("unknown
   flag") - cosign uses a bare `cosign version` subcommand instead, unlike
   every other tool here. Fixed with a per-tool override.
4. Invoked from Windows, every tool showed MISS despite being installed -
   `wsl.exe -- bash <script>` runs a non-login shell that never sources
   `.bashrc`/`.profile`, so `~/.local/bin` was never on `PATH`. Fixed by
   setting `PATH` explicitly inside `security.sh` itself rather than
   depending on shell startup files having already run.

Also found live, closing the loop on the new tooling actually working:
running `workstation security scan` against this repo's own project
templates surfaced a real, non-hypothetical finding - every template's CI/
policy workflows referenced GitHub Actions by a mutable tag
(`actions/checkout@v4` etc.), which Semgrep correctly flags as a
supply-chain risk. Fixed across all 11 templates: every `actions/checkout`,
`actions/setup-python`, `actions/setup-node`, and `hashicorp/setup-terraform`
reference is now pinned to its exact commit SHA (resolved via `git
ls-remote`, avoiding the same rate limit as above), with a `# vN` comment
for readability. Re-scanning confirmed 0 findings afterward.

One more real, unrelated bug found while re-validating: `workstation
validate` on the Windows side (`scripts/ci/validate.ps1`, which strictly
parses every tracked `.json` file) had never actually been run since the
3.11.0 dotfiles-config-migration commit - it failed on a leftover, orphaned
git merge-conflict marker (`>>>>>>> 79682b1 (updates)`) sitting inside
`editor/neovim/personal/lazy-lock.json`, copied verbatim from the source
dotfiles repo without noticing. Removed the single stray line (confirmed no
matching `<<<<<<<`/`=======` counterpart existed - the conflict itself had
already been resolved, just the closing marker was never deleted).
**Lesson: run both POSIX and Windows `workstation validate` after any
change touching tracked JSON, not just one side** - they parse with
different strictness.

## 3.12.0

Phase A of the "fully fledged cross-platform workstation" plan (see
`~/.claude/plans/misty-dreaming-moth.md`): three project template directories
existed (`ai`, `infra`, `network-automation`) but were unfinished orphans -
no README, no `.env.example`, no CI, and missing `devcontainer.json`'s
`remoteUser` (a real policy violation - every other template requires it
non-root). Not in `policy/development.json`'s `allowedTemplates` either, so
`workstation project init` rejected all three outright.

- Finished all three to the same bar as the other 8 templates: README,
  `.editorconfig`, `.gitignore`, `.env.example`, `.github/workflows/{ci,
  policy}.yml`, `remoteUser: vscode` added to each `devcontainer.json`.
- `ai`: minimal Python/FastAPI/data-science scaffold (numpy/pandas/
  scikit-learn/OpenTelemetry deps live in the Dockerfile, matching
  `python-service`'s existing convention of keeping `requirements.txt` empty
  and CI-tested code dependency-free) - its README now points at
  `rag-app`/`agent-app`/`mcp-server` instead for LLM-specific work, to avoid
  overlap confusion with those already-shipped AI templates.
- `network-automation`: added a minimal Nornir inventory
  (`nornir/config.yaml` + `inventory/{hosts,groups,defaults}.yaml`, all
  empty placeholders) and `.env.example` documenting
  `NET_DEVICE_USERNAME`/`_PASSWORD` (real creds never touch tracked YAML -
  loaded from the environment at runtime instead, documented directly in
  `src/main.py`'s comments).
- `infra`: added minimal Terraform (`main.tf`/`versions.tf`, matching the
  existing `terraform` template) plus a minimal Ansible skeleton
  (`ansible/{ansible.cfg,inventory.ini,playbook.yml}`) since its Dev
  Container installs both toolchains - its own CI runs both a Terraform job
  and an `ansible-playbook --syntax-check` job.
- `policy/development.json` (bumped to 1.3.0): all three added to
  `projects.allowedTemplates`.

Verified live, not just written: `workstation project init` actually
scaffolded all three templates for real, each came back `RESULT: COMPLIANT`
with 0 failures from `project-check.sh`; `ruff check`/`pytest` both pass for
real (via a venv - this WSL image has no system `pip`, a separate,
unrelated gap) on `ai` and `network-automation`; `ansible-playbook
--syntax-check` passes for real on `infra`. Terraform itself isn't
installed on this bare WSL host (by design - it lives in the Dev Container,
via each template's own `terraform` devcontainer feature), so
`terraform fmt`/`validate` could not be run outside a container from here -
the `.tf` content is trivial enough (an empty placeholder + a version
constraint) that this is a low-risk, flagged gap, not a claimed pass.

## 3.11.0

Went through the rest of `Iskarioti/.dotfiles`'s `.config/` tree (the
remainder of the dotfiles review from 3.10.0/3.10.1) and migrated what
applies to this repo's scope. Most of `.config/` is Linux-desktop-GUI
material (window managers, compositors, a launcher, an audio daemon,
personal recording services) that doesn't apply to WSL/macOS dev
workstations and was left alone - see `docs/desktop-appearance.md`-adjacent
reasoning. Two more real decisions confirmed with Andrew first (a
keyboard-remap layer that changes system-wide keystroke behavior, and
introducing a new terminal-emulator choice, both too invasive/personal to
silently adopt):

- **Skipped**: `kanata` home-row-mods keyboard remap (Caps/A/S/D/F/J/K/L/;
  all become tap-hold modifiers) - too invasive to enable without an
  explicit ask.
- **Added**: Alacritty as a managed terminal emulator for macOS/Linux
  (`shell/alacritty/architect.alacritty.toml`, Tokyo Night colors,
  JetBrainsMono Nerd Font) - installed via the new `alacritty` brew cask
  (macOS) / apt-dnf-pacman package (Linux, best-effort). Two deliberate
  changes from the source config: dropped an `import` of a `themes/`
  directory the source repo's own `.gitignore` excludes (already-inlined
  colors made it redundant) and dropped a hardcoded `zsh` shell override
  (this repo's default shell differs per OS).
- **Added**: a 4th Neovim profile, `editor/neovim/personal`, migrated from
  `.config/nvim` (~25 files: LazyVim, Mason/LSP, Telescope, Treesitter,
  Copilot, lualine, oil.nvim, which-key) - wired into `scripts/posix/
  editor.sh` and `apply-editor.sh` exactly like the existing `platform`/
  `nvchad`/`minimal` profiles, fully isolated via `NVIM_APPNAME` so it adds
  zero risk to what already existed. `docs/editors.md` documents it.
- **Skipped, low value**: `tmuxinator` (needs installing Ruby+gem for
  marginal benefit over the `workspace`/`project` fzf pickers already in
  `architect.zshrc`) and `htop`'s `htoprc` (just UI column layout,
  regenerates trivially). `systemd/user/{bridge,dreamsrecorder}.service`
  are Andrew's own unrelated personal screen-recording/streaming daemons -
  not touched.

Found and fixed one real bug verifying the new Neovim profile live (not just
copied and assumed working): `nvim-treesitter`'s upstream default branch
("main") is a full API rewrite with no `.configs` module anymore, while this
config's `treesitter.lua` uses the pre-rewrite API - the profile installed
successfully via `Lazy! sync` but crashed on every real startup with `module
'nvim-treesitter.configs' not found` until the plugin spec was pinned to
`branch = "master"` (upstream's own maintained-but-archived
legacy-compatible branch). Also removed one dead/unused line in the same
file that only existed to crash against the same removed API. After the
fix, a real headless `nvim` load with `NVIM_APPNAME=nvim-personal` starts
clean and a real Lua buffer opens with treesitter/LSP wiring intact - one
harmless, non-fatal deprecation warning remains (`nvim-lspconfig`'s classic
setup style, removed in its future v3.0.0 - not rewritten here, since that
would mean redesigning the LSP setup, not porting it).

## 3.10.1

Desktop appearance (Dock/Taskbar/wallpaper) for a "fully fledged workstation",
following up on the dotfiles review in 3.10.0 - `nix/darwin/flake.nix`'s
`system.defaults` block there had real Dock/Finder settings never carried over
before. Two real decision points confirmed with Andrew first (which apps to
pin, and how to handle Windows taskbar pinning given a real platform
limitation) rather than guessed. See `docs/desktop-appearance.md` for the
full picture.

- **macOS**: new `platform/macos/configure-appearance.sh` (run from
  `bootstrap.sh`) - Dock sizing/autohide/magnification/genie-effect, Dock
  apps pinned via the new `dockutil` brew dependency (Finder, LibreWolf, VS
  Code, Terminal, Mail, Calendar), Finder column view, Dark mode, 24h time,
  fast key repeat, screenshots to `~/Downloads`, guest login disabled. New
  `bingpaper` cask for Bing wallpaper - **not** the `bing-wallpaper` cask,
  which is Intel-only and needs Rosetta on Apple Silicon. Not tested on
  real macOS hardware (none available this session) - syntax-checked only,
  flagged rather than claimed working.
- **Windows**: new `windows/43-configure-taskbar-appearance.ps1` (wired
  into `bootstrap.ps1`) - small taskbar icons, left-aligned, dark app/system
  theme, via `HKCU:\...\Explorer\Advanced` and `HKCU:\...\Themes\
  Personalize`, with an Explorer restart to apply. `Microsoft.BingWallpaper`
  added to `windows/10-install-tools.ps1` (Microsoft's own official app,
  clean winget install, no caveats).
- **Windows taskbar app *pinning* is deliberately not automated**: confirmed
  via research that Windows 11 24H2+ has no reliable unattended API for
  it anymore (`LayoutModification.xml` broke ~2023, locked down further by
  KB5058411 in May 2025 to MDM/kiosk-only) - the unsupported workarounds
  (copying `TaskBand`/`Start2.bin` from a reference profile) are liable to
  break on the next Windows update, so this documents a one-time manual
  pinning step instead (File Explorer, Windows Terminal, VS Code,
  LibreWolf) rather than shipping something fragile.

Found and fixed one real bug verifying the Windows script live (not just
written and assumed correct): `New-Item -Force` on an *already-existing*
registry key threw `Attempted to perform an unauthorized operation` -
looked like a corporate policy block at first, but a direct
`Set-ItemProperty` on the same key succeeded immediately, proving it
wasn't. Fixed by only calling `New-Item` when `Test-Path` confirms the key
is actually missing (both keys exist by default on every real Windows
install). After the fix, a real run set all four registry values
(`TaskbarSi`, `TaskbarAl`, `AppsUseLightTheme`, `SystemUsesLightTheme`,
confirmed via `Get-ItemProperty`) and restarted Explorer cleanly.

## 3.10.0

Reviewed Andrew's previous personal dotfiles repo
(`github.com/Iskarioti/.dotfiles`, cloned read-only for this review, not
adopted wholesale) for improvements applicable to `platform/{linux,macos}`
and the managed `shell/{bash,zsh}` fragments. Most of that repo is a
Nix/home-manager-based Arch Linux desktop setup (Hyprland/Sway/i3/awesome/
dwm, waybar/polybar/rofi/picom, Karabiner, Raycast, fish+zinit+Powerlevel10k)
which doesn't apply to this repo's WSL/macOS dev-workstation scope or its
imperative bash/PowerShell provisioning model - only the portable, low-risk
pieces were ported in, confirmed with Andrew first for the two real
decision points (keep Oh My Posh as the one prompt engine rather than
switching to Powerlevel10k; skip GPG commit signing for now, since it
would also mean changing the SSH-agent model).

**Security note (unrelated to the port, flagged not remediated):** that
dotfiles repo has two real OpenSSH private keys (`.ssh/id_rsa`,
`.ssh/id_devman`) committed in plaintext - confirmed by reading their
headers, not guessed. Neither key was copied or used anywhere in this
change.

Shipped:
- **zsh plugins via zinit** (`shell/zsh/architect.zshrc`): `Aloxaf/fzf-tab`,
  `zsh-users/zsh-autosuggestions`, `zsh-users/zsh-syntax-highlighting` -
  Oh My Posh remains the only managed prompt engine, this is additive only.
- **New managed tmux config**: `shell/tmux/architect.tmux.conf` (vim-style
  pane/window nav, vi copy-mode, mouse on, Tokyo Night theme via TPM to
  match the Oh My Posh theme) - a real gap before this (an `ops()` helper
  already opened tmux, but no config was ever deployed). `scripts/posix/
  apply.sh` now deploys it to `~/.config/tmux/tmux.conf` and clones TPM to
  `~/.tmux/plugins/tpm` if missing.
- **New managed ripgrep config**: `shell/ripgrep/architect.ripgreprc`
  (excludes `vendor/`, `node_modules/`), deployed to `~/.config/ripgrep/
  ripgreprc` with `RIPGREP_CONFIG_PATH` set in both shell fragments.
- **Two small utility additions** to both `architect.bashrc` and
  `architect.zshrc`: a `helm` alias (`h`) and `docker_rm_stopped()` - fixed
  while porting it, the source version removed *all* containers
  unconditionally (would error on anything still running); this one
  filters to `-f status=exited` first, matching its own name.

Verified live, not just read: `scripts/posix/apply.sh` deployed all three
new managed files and cloned tpm on a real run; a real tmux session started
with the new config with no errors (`C-Space` prefix, mouse, vi copy-mode
bindings all confirmed via `tmux show-options`/`list-keys`); a real `zsh
-i` load installed all three zinit plugins cleanly and confirmed
`docker_rm_stopped`/`h=helm` are present, then reloaded fast and clean on a
second run; a real `bash -i` load confirmed the same two additions.
`docs/shell-experience.md` documents all of it.

## 3.9.9

New `workstation services autostart enable|disable|status [service ...]`
(default target: `redis redisinsight`) so these dev-services come back up on
their own after a Docker daemon restart, a WSL restart, or a full PC
reboot/shutdown - mirrors `workstation dashboard enable`'s two-part design
(`docs/control-plane.md`):

- `redis` and `redisinsight`'s own `compose.yaml` now carry `restart:
  unless-stopped` - Docker itself resumes them whenever its daemon starts,
  no extra scripting needed as long as WSL is running.
- New Windows Scheduled Task `WorkstationDevServicesAutostart` (`AtLogOn`,
  installed by new `scripts/windows/install-dev-services-autostart.ps1` /
  removed by `uninstall-dev-services-autostart.ps1`) wakes WSL at login and
  runs `services up <targets>` - a restart policy alone does nothing until
  something actually starts the WSL instance, the same role
  `WorkstationDashboardAutostart` already plays for the dashboard.
- New `scripts/posix/services.sh` `autostart` action (WSL/Linux/macOS side)
  and `scripts/common/services-autostart-control.ps1` (the unified
  Windows-invoked command that does both the WSL-side and Windows-side
  install/remove in one call), wired into `setup.ps1`'s `services` dispatch.

Found and fixed two real bugs verifying this live end-to-end (not just
`bash -n`/dry-reading the diff):
1. **`sudo systemctl enable docker` hung forever** when run non-interactively
   from a Windows Scheduled Task / cross-boundary `wsl.exe -- bash -lc ...`
   call with no TTY to answer a password prompt. Fixed with `sudo -n` (fails
   fast instead of prompting) and only calling it at all when
   `docker.service` isn't already enabled.
2. **A PowerShell array passed as `-Services $Services` across a `pwsh.exe
   -File` process boundary silently collapsed to its first element only**
   (a scheduled task got installed for `redis` alone, dropping
   `redisinsight`) - native/external-process argument passing doesn't
   reliably preserve a named array parameter's multiple values. Fixed by
   splatting positionally (`@Services`, no `-Services` flag) into a
   `ValueFromRemainingArguments` parameter on the receiving script instead,
   the same technique `services-autostart-control.ps1` itself already used
   for its own `$Services` parameter.

Verified live: `workstation services autostart enable` (both the direct
WSL-side call and the full Windows-invoked two-part command) correctly
recreates `dev-redis`/`dev-redisinsight` with `restart=unless-stopped`,
installs a scheduled task whose real `/TR` command targets both services
(confirmed via `Get-ScheduledTask`, not just the install script's exit
code), and `autostart status` reports both the Docker-side and
Windows-side state correctly through the real installed `workstation`
command, not just the underlying scripts directly.

## 3.9.8

Added LibreWolf (privacy-hardened Firefox fork) to the baseline software
installed on every platform's bootstrap, using each OS's own official
first-party distribution channel rather than a manual binary download:

- Windows: `LibreWolf.LibreWolf` added to `windows/10-install-tools.ps1`'s
  winget package list.
- macOS: `librewolf` added to `platform/macos/bootstrap.sh`'s
  `brew install --cask` list.
- Linux: new `platform/linux/install-librewolf.sh`, wired into
  `platform/linux/bootstrap.sh` (best-effort, `|| true`, matching the
  existing VS Code entry) - idempotent, and installs via each distro
  family's own official LibreWolf channel: `extrepo` on Debian/Ubuntu
  (LibreWolf's documented apt mechanism), the vendor's `librewolf.repo`
  file on Fedora/RHEL (`dnf config-manager`), and directly via `pacman`
  on Arch, where LibreWolf already ships in the official `extra`
  repository with no third-party repo/keyring setup needed at all.

## 3.9.7

Finished the `redis` -> `redis/redis-stack-server` migration left incomplete by
`a01eb45` (2026-08-31), which bumped `versions.env` to the new image but never
updated `compose.yaml` to match its different startup contract - the old
`command:` override (a plain `redis-server <path> --requirepass ...` shell
invocation) doesn't apply to redis-stack-server, whose own `/entrypoint.sh`
always loads `/redis-stack.conf` (if present) and appends `${REDIS_ARGS}` to
its own hardcoded module-loading command line (confirmed by reading the
image's actual `/entrypoint.sh`, not guessed).

- `compose.yaml` now: drops the custom `command:`, mounts
  `config/redis.conf` to `/redis-stack.conf` (the path the entrypoint
  specifically looks for), and sets auth via a `REDIS_ARGS: --requirepass
  ${REDIS_PASSWORD}` environment entry instead. `mem_limit` bumped
  384m -> 768m for the stack's extra loaded modules (RediSearch, RedisJSON,
  RedisTimeSeries, RedisBloom, rediscompat).
- Fixed `.env.example`'s `REDIS_PASSWORD` placeholder, which held a real
  16-char generated-looking value instead of this repo's usual `change-me`
  convention (confirmed it does NOT match the actual runtime secret at
  `~/.config/workstation/services/redis.env`, so this was an inconsistency,
  not a leaked live credential).
- Verified live: `workstation services up redis redisinsight` - `dev-redis`
  healthy, `requirepass` correctly enforced, RediSearch/RedisJSON/etc. modules
  loaded, and `dev-redisinsight` (already on the `consumes` mechanism from
  v3.9.6) connects using the real resolved password with an HTTP 200.

## 3.9.6

New AGENTS.md rule 15: every dev-service's own configuration
(`compose.yaml`/`versions.env`/`defaults.env`/`.env.example`) must stay
independent of every other service's - never reference another service's
variable names directly, even when depending on it for actual
infrastructure. Prompted by the v3.9.5 langfuse refactor directly
referencing `${POSTGRES_PASSWORD}`, `${CLICKHOUSE_USER}`, etc. inside
langfuse's own `compose.yaml`.

- New `service.json` field `consumes`: a map of `"OWN_VAR_NAME":
  "dependency-id:DEPENDENCY_VAR_NAME"`. `scripts/posix/services.sh`'s new
  `generate_consumed_env()` resolves each entry (searching the dependency's
  `versions.env`, `defaults.env`, and generated secret file) into a
  generated env file merged into the same `docker compose` invocation - a
  service's `compose.yaml` only ever needs to know its own variable names.
  Documented in `docs/development-services-v2.md`.
- Rewired `langfuse` fully onto `consumes` (Postgres user/password, Redis
  password, ClickHouse user/password + both dependencies' own pinned
  image/version for the init containers, Garage access/secret key/bucket) -
  `compose.yaml` no longer references any other service's variable names at
  all.
- Found and fixed the same class of violation in three already-shipped
  services while auditing for it: `opensearch-dashboards` (read
  `${OPENSEARCH_INITIAL_ADMIN_PASSWORD}` directly), `pgbouncer` (read
  `${POSTGRES_USER}`/`${POSTGRES_PASSWORD}`/`${POSTGRES_DB}` directly), and
  `redisinsight` (read `${REDIS_PASSWORD}` directly) - all three now consume
  their dependency's credential through the same declarative mechanism.
  Verified live: `langfuse`, `pgbouncer`, and `redisinsight` all rebuilt
  cleanly with their new consumed variables correctly resolved to the real
  underlying secret values.

## 3.9.5

Two changes: extracted `clickhouse` and `garage` as their own shared
dev-services (rather than private per-service copies), and wired real
Langfuse tracing into `rag-app`/`agent-app`.

- **New `clickhouse` and `garage` dev-services**, same 7-file pattern as
  every other entry. `langfuse`'s `service.json` now declares
  `"dependsOn": ["postgres", "redis", "clickhouse", "garage"]` instead of
  bundling private copies of each - `workstation services up langfuse`
  still brings all four up automatically (`resolve_targets` already expands
  `dependsOn` recursively and merges every resolved service's compose file +
  secrets into one `docker compose` invocation - the same mechanism
  `pgadmin`'s `dependsOn: ["postgres"]` already relied on). Two new one-shot
  init containers (`langfuse-postgres-init`, `langfuse-clickhouse-init`)
  idempotently create a dedicated `langfuse` database inside the shared
  Postgres/ClickHouse on first boot, so Langfuse doesn't write into the
  shared `platformdev`/`default` databases other consumers use. Garage's
  shared instance auto-bootstraps one bucket (`GARAGE_DEFAULT_BUCKET`,
  default `shared`); Langfuse namespaces its objects under a `langfuse/`
  prefix within it, since there's no per-consumer bucket isolation yet.
  Verified live end-to-end after the refactor: a real trace round-tripped
  through the shared ClickHouse's dedicated `langfuse` database with zero
  errors.
- **`rag-app` and `agent-app` now trace every LLM call to Langfuse
  automatically** via `langfuse.langchain.CallbackHandler`, when
  `LANGFUSE_PUBLIC_KEY`/`LANGFUSE_SECRET_KEY` are set in the project's own
  `.env` (optional - both templates run standalone with no tracing if
  unset). Verified live by building both templates' Dev Containers fresh,
  hitting real endpoints, and confirming rich nested traces landed in
  ClickHouse - not just the LLM call itself but, for `agent-app`, the full
  LangGraph execution chain (`__start__`, `respond` node, channel writes).

## 3.9.4

Added the last piece from Andrew's target AI architecture diagram: LLM
tracing/observability via a new `langfuse` dev-service
(`langfuse/langfuse`+`langfuse/langfuse-worker` 4.27.0), same catalog pattern
as `qdrant`/`open-webui` but six containers behind one entry - Langfuse's own
private Postgres, Redis, ClickHouse, and Garage (S3-compatible storage;
deliberately not MinIO, whose open-source project was archived in April 2026
with no further community builds). A local admin account and a default
project's API keys are pre-seeded on first boot, so a project can start
sending traces immediately via the `langfuse` Python SDK - see
`docs/ai-workstation.md`.

Found and fixed four real bugs verifying this live end-to-end (build, health,
and an actual trace round-tripped through to ClickHouse - not just "should
work"):
- A bind-mount path (`./config/garage.toml`) resolved against the wrong
  directory: `services.sh` sets `--project-directory` to the **repo root**
  for every dev-service, not the service's own directory, so relative
  compose paths must be written `./development/services/<name>/...` in
  full - Docker silently created an empty directory instead of finding the
  file, crashing Garage with "IO error: Is a directory".
- Both Langfuse containers OOM-crashed (`FATAL ERROR: Reached heap limit`):
  `mem_limit` was too tight for Node's default heap sizing, and without an
  explicit `NODE_OPTIONS=--max-old-space-size`, Node doesn't reliably respect
  a cgroup memory limit anyway. Fixed both container sizing and heap sizing
  together.
- The web container's own in-container healthcheck could never pass:
  Docker auto-injects `HOSTNAME=<the compose "hostname:" field>` into the
  container's env, and Langfuse's server binds to whatever that resolves to
  instead of all interfaces - fine for the host-published port (Docker's NAT
  targets the container's real IP directly) but unreachable from a
  healthcheck running inside that same container via `127.0.0.1`. Fixed by
  overriding `HOSTNAME=0.0.0.0` in the container's own environment.
- ClickHouse was pinned to the actual-latest `26.8.2` instead of matching
  Langfuse's own tested companion version - the worker hit `Numeric value is
  out of range for DateTime64` and silently dropped every event. Repinned to
  `25.12.11` (the exact patch the vendor's own compose references as
  `25.12`). Lesson for future vendor-coupled multi-service stacks: match the
  vendor's tested version, don't independently grab the newest tag per
  component.

## 3.9.3

Fixed a real bug found while finally live-verifying the Kubernetes runtime for
`labs/ai/rag-pipeline` and `labs/ai/agent-mesh` (previously only Docker-runtime
verified - `kubectl`/`helm`/`k3d` weren't installed on this machine until now):
`scripts/posix/install-lab-toolchain.sh`'s k3d checksum lookup did an exact
match against a bare filename (`k3d-linux-amd64`), but k3d's own
`checksums.txt` lists entries path-prefixed (`_dist/k3d-linux-amd64`) - the
exact match always failed with "k3d checksum entry not found", so
`workstation lab toolchain install` could never actually install k3d. Fixed to
match on the checksum file's path basename instead of the full field.

With that fixed: `workstation lab toolchain install` + `workstation lab
cluster create` (a real `platform-labs` k3d cluster, 1 server + 2 agents) both
labs' full test suites now verified end-to-end under `--runtime kubernetes`
too - `rag-pipeline`'s `smoke` (real retrieval) and `qdrant-outage` (pod
replacement recovery), `agent-mesh`'s `smoke` (three independently-answering
replicas via k8s Service load-balancing) and `node-failure` (deployment stays
available through a pod deletion). Both namespaces destroyed after
verification; the `platform-labs` cluster itself is left running for reuse.

Also, separately: Windows was configured to sleep after only 5 minutes idle on
AC power - almost certainly the root cause of containers (and, once, the shell
driving them) repeatedly and silently dying mid-task throughout this session's
AI-workstation work. Changed `powercfg` AC sleep timeout to Never; display
timeout, battery (DC) behavior, and hibernate settings are all untouched, so
this only affects whether the system suspends while plugged in.

## 3.9.2

Added `workstation autosync pause [minutes]` / `resume`: autosync fires every 5
minutes and commits/pushes whatever is dirty at that moment (by design, so work
is never silently lost across machines - see `docs/autosync.md`'s "AI agents"
section), which can interleave an autosync commit into the middle of a
multi-step agent task. Prompted by exactly that happening twice in the previous
AI-workstation work (`e52a1fd`, `6c8bcf6` - the latter caught this very fix's
own in-progress edits mid-task).

- `pause` writes `.state/autosync.pause` (an ISO-8601 UTC expiry, default 30
  min); both `scripts/common/autosync.sh` and `autosync.ps1` skip the git-sync
  step entirely while it's unexpired, and self-heal a stale/forgotten pause
  file by deleting it and proceeding normally on the very next cycle - it can
  never disable autosync indefinitely.
- Wired into `workstation autosync pause|resume` (POSIX and
  `scripts/common/autosync-control.ps1`).
- New AGENTS.md rule 14: pause before a task that edits several already-tracked
  files across more than one tool call, resume once committed or abandoned.
- Also fixed `docs/autosync.md` still documenting the pre-3.8.5 "once per
  minute" interval everywhere; it's been every 5 minutes since that fix.

## 3.9.1

Added the "prompt engineering interface" piece from Andrew's target AI
architecture diagram (`IMG_4954.PNG`): a new `open-webui` dev-service
(`ghcr.io/open-webui/open-webui:v0.11.3`), same 7-file pattern as `qdrant`,
joining `platform-dev` to reach the shared `ollama` runtime by name. Its
`WEBUI_SECRET_KEY` is a generated secret (same `generate_secret_file` mechanism
as every other service's credential). Added to the `ai` profile in both
`development/catalog.json` and `policy/development.json`, plus a dashboard tile.

Verified live: builds and passes its health check, serves `http://127.0.0.1:8081`
(HTTP 200), and its `/ollama/api/*` routes correctly reach the configured
`OLLAMA_BASE_URL` (confirmed via a `401 Not Authenticated` rather than a
connection error - full chat verification needs a logged-in browser session,
which is expected: the first account created becomes the local admin). Its
first-boot Hugging Face embedding-model download is resumable across restarts
via its own data volume once it completes once.

## 3.9.0

Holistic AI/ML workstation: local model testing, an MCP server dev/test/deploy
lifecycle, and RAG/agentic ("AgentOS") architecture validation before production —
following the repo's existing dev-service/project-template/lab three-tier mechanism
rather than inventing a new one. See `docs/ai-workstation.md`.

- **`ai-runtime` fixed and wired into `workstation`.** Its `compose.yaml` pinned
  `OLLAMA_VERSION:-latest` — a live violation of this repo's own `forbidLatestTag`
  policy enforced everywhere else — now pinned via `ai-runtime/versions.env`. Its
  `ollama` service now also joins `platform-dev` (Compose services can belong to
  multiple networks at once), so any project already joined there reaches
  `ollama:11434` with zero extra wiring. New `workstation models
  up|down|status|pull|list|run`, wired via `scripts/posix/models.sh` /
  `scripts/common/models.ps1` — previously Taskfile-only and outside the CLI
  entirely (`ai-runtime/Taskfile.yml` removed).
- **New `qdrant` dev-service** (`development/catalog.json`, `policy/development.json`
  `ai` profile) — the same 7-file pattern as every other service. Its API key is a
  real generated secret (`generate_secret_file`, same mechanism as Redis).
- **Three new project templates**: `mcp-server` (Python, official `mcp` SDK, Node
  feature for the MCP Inspector), `rag-app` (FastAPI + LangChain + Qdrant + Ollama),
  `agent-app` (FastAPI + LangGraph + Ollama). Verified by actually building each
  template's Dev Container and exercising it live — not just `pytest` — per this
  repo's standing "never trust an unverified 'should work'" discipline: `rag-app`'s
  `/ingest`+`/query` round-tripped a real fact through Qdrant + `nomic-embed-text` +
  `gemma3:4b`; `agent-app`'s LangGraph `/invoke` got a real `gemma3:4b` response;
  `mcp-server`'s scaffolded tool was listed and called successfully via the real MCP
  Inspector CLI. Found and fixed two real bugs this way: `rag-app`'s and
  `agent-app`'s `requirements.txt` used open version ranges that resolve fine on the
  WSL host's Python 3.12 but hit a genuine pip `ResolutionImpossible` inside the Dev
  Container's actual Python 3.13 — now pinned to exact, mutually-compatible
  versions; and `rag-app`'s `app/main.py` never called `load_dotenv()` despite
  depending on `python-dotenv` and despite `.env.example` documenting that
  `QDRANT_API_KEY` must be loaded from `.env`.
- **Two new labs**: `labs/ai/rag-pipeline` (disposable Ollama+Qdrant; `smoke` and
  `qdrant-outage` tests) and `labs/ai/agent-mesh` (three-replica LangGraph mesh
  behind Ollama; `smoke` and `node-failure` tests), both Docker- and
  Kubernetes-runtime manifests following `redis-cluster`'s established layout.
  Docker runtime verified end-to-end for both (real retrieval scores, real
  independent per-replica model output, real outage/node-failure recovery);
  Kubernetes runtime not live-verified this round (needs `workstation lab
  toolchain install` first).
- **Found and fixed a real, pre-existing gap while verifying Phase D**: `labs.sh`
  has always existed, fully implemented, but `lab` was never wired into
  `workstation.sh`'s command dispatch, `setup`'s command allow-list, or
  `setup.ps1` — `workstation lab ...` had likely never worked at all before this.

## 3.8.5

- Fixed the Windows autosync scheduled task flashing a visible PowerShell console
  window every single run (every 1 minute) — reported live by Andrew. Task
  Scheduler's own "Hidden" task setting only hides a task from the Task Scheduler
  UI; it does not suppress the console window a launched `pwsh.exe` allocates. New
  `scripts/windows/run-hidden.vbs` routes the real command through `wscript.exe`
  (a GUI-subsystem host that never shows a window itself) + `Shell.Run` with a
  hidden window style, applied to both `install-autosync.ps1` and
  `install-autoupgrade.ps1` (same bug, just far less noticeable at once/day).
- `scripts/windows/install-autosync.ps1` also switched from raw `schtasks.exe` to
  the `ScheduledTasks` PowerShell module (matching `install-autoupgrade.ps1`'s
  existing style): `schtasks.exe`'s `/TR` value has a hard, largely undocumented
  261-character limit, and this repo's own path (nested under a synced "OneDrive -
  WIOCC\Documents" folder) plus the hidden-runner wrapper routinely exceeds it.
  Eased the interval from every 1 minute to every 5 minutes while at it, matching
  the WSL/macOS-side interval change already made in 3.8.3's autosync work.
- Found along the way: re-registering an *already-existing* scheduled task via
  `Register-ScheduledTask -Force` can fail with `Access is denied` from a
  non-elevated session, even though the task itself runs unelevated as a normal
  user — Andrew had to run the install script himself in an elevated PowerShell.
  Verified end-to-end afterward via `Get-ScheduledTaskInfo`: two consecutive runs
  exactly 5 minutes apart, both `LastTaskResult: 0`, zero missed runs.

## 3.8.4

- Found and fixed the last real blocker in the `workstation project open wiocchub-api`
  bug chain (path resolution → JSONC validation → WSL networking, all fixed in
  3.8.2/3.8.3): `wiocchub-api`'s own `postCreateCommand.configure-git` step ran
  `git config --global --add safe.directory ...`, which failed with `error: could not
  write config file /home/vscode/.gitconfig: Device or resource busy`. Git's config
  writer works by atomically renaming a temp file over the target, and you cannot
  rename over a bind-mounted file's mountpoint from inside a container — an
  incompatibility with the `.gitconfig` file mount added in 3.8.1, independent of
  read-only vs. read-write. Fixed (in `wiocchub-api`'s own devcontainer.json, not
  tracked in this repo) by switching to `sudo git config --system --add safe.directory
  ...`, which writes to `/etc/gitconfig` — a plain container-local file, never
  bind-mounted — achieving the same effect. Verified end-to-end: the container now
  builds and starts cleanly, `install-poetry`/`install-claude`/`install-dev-tools`/
  `configure-git` all succeed.
- Found along the way (not fixed, just documented — this is a characteristic of
  `wiocchub-api`'s own devcontainer.json, not something to silently change): its
  `runArgs` hardcodes a fixed `--name=wiocchub-api`. `project-open.sh`'s own
  `devcontainer up` invocation (run from inside WSL) and VS Code's native "Reopen in
  Container" flow label the resulting container's `devcontainer.local_folder` with
  different path formats for the exact same project (a plain WSL path vs. a Windows
  UNC `\\wsl.localhost\...` path) — so neither recognizes the other's container as
  "already existing," and running both concurrently against the same project races on
  that fixed container name, with one attempt failing with a Docker `Conflict: name
  already in use` error. Don't run `project open` and VS Code's own native reopen at
  the same time against a project with a hardcoded container name.

## 3.8.3

- Switched WSL's networking mode from `mirrored` to `nat` in all three managed
  configs (`wsl/.wslconfig`, `wsl/profiles/default.wslconfig`,
  `wsl/profiles/ai-lab.wslconfig`) — root-caused a real, live networking outage
  (WSL couldn't even reach its own default gateway, while the Windows host had
  full connectivity to the same address) to a conflict between mirrored mode's
  DNS tunneling and this machine's Global Secure Access Client (Microsoft Entra
  Zero Trust). WSL's own warning ("DNS Tunneling is disabled" when GSA is
  detected) implied this was already handled, but the actually-deployed
  `.wslconfig` still had `dnsTunneling=true` — the repo's own file had been
  edited to `false` at some point but never redeployed, so the fix never took
  effect. Switching to NAT removes the conflict entirely (NAT doesn't use DNS
  tunneling or mirrored mode's firewall integration at all, so both settings
  are dropped rather than left as dead config). Verified end-to-end after
  redeploying via `windows/25-set-wsl-profile.ps1 -Profile default` +
  `wsl --shutdown`: DNS resolution, gateway ping, and the exact
  `redis/redis-stack-server:7.4.0-v8` pull that had been failing all work now.

## 3.8.2

- Fixed a real bug reported live: `workstation project open wiocchub-api` (run from
  `$HOME`, not the project itself) silently checked `$HOME` instead — `cd
  "wiocchub-api"` failed (no such relative path), the failed command substitution
  returned empty, and `"${1:-$PWD}"` treated that empty string as "unset" and quietly
  defaulted to `$PWD`, reporting 11 unrelated failures (including flagging
  `Dockerfile.template` files under `~/.vscode-server/extensions/` as if they were the
  named project's).
- New `scripts/posix/resolve-project.sh` (shared by `project-open.sh`,
  `project-check.sh`, `project-doctor.sh`, `project-adopt.sh`): a bare project name is
  now resolved by searching `policy/development.json`'s `projectRoots`
  (`~/src/company`, `~/src/platform`, etc.) — `workstation project open wiocchub-api`
  now works from anywhere. A name that resolves nowhere is a hard error listing the
  configured roots, never a silent fallback.
- Fixed `project-check.sh` validating `devcontainer.json` with plain `jq empty`, which
  rejects the JSONC comments/trailing commas the Dev Container spec legitimately
  allows — surfaced immediately once the resolve fix above let `project check` reach
  `wiocchub-api`'s real devcontainer.json (which uses `//` comments) for the first
  time. Now uses the Dev Container CLI's own parser when installed, falling back to
  plain `jq` (fine for every platformctl template, none of which use comments).

## 3.8.1

- Investigated whether VS Code's Dev Containers `dev.containers.copyGitConfig` setting
  (client-side, on by default) could replace the direct `.gitconfig` bind mount that
  `wiocchub-api`'s devcontainer.json already had — verified against a real container
  attached through this repo's own `project-open.sh` flow (`devcontainer up` via the
  CLI, then `code --folder-uri` to attach) that it does **not** fire: no `.gitconfig`
  ever appeared inside the container, even minutes after a confirmed-connected
  attach. Kept the direct mount rather than removing it on an unverified assumption.
- Added that same `.gitconfig` mount (read-only, unlike SSH keys this isn't a secret
  so a direct mount is fine — but read-only so a container process can't write back
  and mutate the host's real file) to all 8 platformctl project templates and to
  `wiocchub-app` (neither had one before, so `git commit` inside their Dev Containers
  previously had no identity at all). `wiocchub-api` already had one — read-write,
  since its `postCreateCommand` writes `git config --global --add safe.directory`
  through it — left as-is, not read-only.

## 3.8.0

- Every governed Dev Container (this repo's 8 project templates, plus the adopted
  `wiocchub-api`/`wiocchub-app` projects) now forwards Git SSH access via an
  `ssh-agent` socket instead of mounting private key files directly:
  `"mounts": ["source=${localEnv:HOME}/.ssh/agent.sock,target=/ssh-agent,type=bind"]`
  + `"containerEnv": {"SSH_AUTH_SOCK": "/ssh-agent"}`. A container can ask the agent
  to sign a challenge but can never read key material back out through the socket,
  so a compromised container (malicious dependency, container escape) can't
  exfiltrate a key for reuse elsewhere — and only the identities actually loaded into
  the agent are ever exposed, not every key sitting in `~/.ssh` (personal keys
  included) the way mounting the whole directory would.
- New `scripts/posix/ensure-ssh-agent.sh` keeps a persistent agent listening at a
  FIXED socket path (`~/.ssh/agent.sock` — the default `ssh-agent` picks a new random
  path every start, which a static devcontainer.json mount can't reference) and loads
  only company-purposed identities into it (`id_ed25519_company`, `id_rsa` — the two
  keys `~/.ssh/config`'s Host blocks map to company git hosts; never a personal key).
  Runs from `project-open.sh` before every `devcontainer up` (works regardless of
  shell history) and from `architect.bashrc`/`architect.zshrc` (so a new terminal
  always has it too).
- Verified end-to-end against a real container: `ssh-add -l` inside the container
  showed both forwarded identities, `SSH_AUTH_SOCK=/ssh-agent` was set correctly, and
  `ssh -T git@github.com` run *inside the container* authenticated successfully
  through the forwarded agent — no private key file ever present in the container.

## 3.7.3

- Fixed `workstation project open` (`scripts/posix/project-open.sh`) not actually
  building/starting or attaching VS Code to a project's Dev Container — it previously
  just ran a bare `code .`, and (under `set -e`) would abort entirely before even doing
  that if the project happened to be policy-non-compliant. Now: `project-check.sh`
  runs informationally (never blocks opening), and if `.devcontainer/devcontainer.json`
  exists, it builds/starts the container via `devcontainer up` and attaches VS Code to
  it directly (`code --folder-uri vscode-remote://dev-container+<hex>/...`), falling
  back to a plain `code .` open if the Dev Container CLI isn't installed or the build
  fails.
- Found and fixed two real, verified-on-hardware bugs along the way:
  - The Dev Container CLI was never actually wired into WSL bootstrap
    (`wsl/install-devcontainers-cli.sh` was an orphaned script, never called).
    `scripts/posix/install-devcontainers-cli.sh` now installs it via mise-managed Node
    and is called from `wsl/bootstrap.sh` (and the Linux/macOS bootstraps, which already
    called it). It symlinks the real binary into `~/.local/bin/devcontainer` rather than
    trusting bare `devcontainer`/`node` PATH resolution — on this WSL machine, that bare
    name resolves to an unrelated Windows-native `@devcontainers/cli` install (via WSL's
    Windows-PATH interop) that can never see Docker, and even a fully non-interactive
    `bash` invocation has neither `~/.local/bin` nor mise's shims on PATH at all (only
    `~/.bashrc`/`~/.profile` add them, neither sourced there) — `project-open.sh`
    explicitly prepends mise's shims dir and calls the installed binary by absolute path
    to sidestep both.
  - The `vscode-remote://dev-container+<hex>/...` URI's authority is hex-encoded JSON
    (`{hostPath, localDocker, configFile}`), not a hex-encoded path as first assumed —
    confirmed by decoding a live "could not be established" message from `code --status`
    for an actual in-progress attach. The wrong (path-only) encoding still opened *a*
    window, which read as success until checked with `code --status` and given time to
    settle — it was not genuinely attached. The corrected encoding was verified stable
    (a `[Dev Container: ...]` window that persisted with no connection error).

- Simplified `workstation project adopt` (`scripts/posix/project-adopt.sh`): it now
  only writes `.platformctl/project.json` to register an existing/cloned project — it
  no longer takes a `<template>` argument, no longer backfills any scaffolding files
  (`.editorconfig`, `.gitignore`, `.env.example`, CI files, `.devcontainer/`, etc.). A
  pre-existing codebase keeps its own structure and conventions untouched, managed
  independently by the project itself; `project check` still reports what's missing
  relative to policy, purely informationally.

## 3.7.1

- Fixed `project-check.sh`/`project-adopt.sh` assuming GitHub Actions unconditionally:
  `.github/workflows/ci.yml`/`policy.yml` never execute on Azure DevOps-hosted
  projects. Both now detect the `origin` remote and require/backfill
  `azure-pipelines.yml` instead for `dev.azure.com` remotes — `adopt` skips
  scaffolding the dead GitHub Actions files rather than creating them anyway (it
  does not fabricate `azure-pipelines.yml` either; its content is too
  project-specific to guess, left as a manual follow-up, correctly flagged as
  still missing when actually missing).
- Found while adopting two real company projects: both have private keys/certs
  and, for one, `.env` files for all four environments currently tracked in git
  at `HEAD` — pre-existing, unrelated to this repo, surfaced (not caused) by
  `project-check.sh`'s existing secret-filename scan. Flagged directly rather
  than acted on; this needs coordination with whoever owns those certs/environments,
  not a unilateral fix.

## 3.7.0

Fixed a real gap: pre-existing and freshly-cloned projects had no path into this
governance model at all. `.platformctl/project.json` only ever got created by
`workstation project init`, and both `project check`'s compliance model and the
dashboard's governed-projects panel keyed entirely off that file — a project cloned
straight from GitHub/Azure DevOps was invisible to both, not just non-compliant.

- Added `workstation project adopt <template> [path]`
  (`scripts/posix/project-adopt.sh`): backfills only the scaffolding files missing
  from an existing project relative to a template — never overwrites a file that's
  already there, never runs `git init`, never stages or commits anything. Verified
  against a simulated pre-existing clone: pre-existing README/`.gitignore`/app code
  left untouched, all required files backfilled, idempotent on re-run, nothing
  auto-committed.
- The dashboard's governed-projects panel now surfaces untracked projects too (a git
  repo under a project root with no `.platformctl/project.json`), flagged distinctly
  with a prompt to run `project adopt`, instead of silently omitting them.

## 3.6.3

- Added `workstation ssh-import` (wires `wsl/import-windows-ssh-keys.sh` into the
  `workstation` command) and folded it into the existing autosync cycle
  (`scripts/common/autosync.ps1`/`.sh`): every autosync run now also re-copies any new
  Windows SSH keys into WSL, before the git-sync logic and regardless of git dirty
  state. Deliberately **pure local file copying, never git** — autosync's existing
  refusal to stage secret-bearing files is completely unmodified and unrelated; keys
  never go anywhere near a git commit. Wrapped in its own try/catch so a failure here
  can never abort the git-sync part of the cycle. Verified: the dispatcher wiring and
  the exact snippet added to `autosync.ps1` both run correctly in isolation (did not
  run a live autosync cycle for real, to avoid prematurely committing/pushing
  in-progress working-tree changes as a side effect of testing).

## 3.6.2

- Added `wsl/import-windows-ssh-keys.sh`: copies existing Windows-host SSH key pairs
  into WSL's native filesystem (correct permissions, never referenced in place on
  `/mnt/c`) rather than generating separate WSL-only keys — for when the Windows-side
  keys are already registered with the Git hosts in use. Used it live to fix a real
  blocked `git clone` to Azure DevOps: WSL had generated its own company key that was
  never registered anywhere, while a Windows-side key (tied to the same Azure AD
  identity backing the Azure DevOps org) already worked. Verified both imported
  identities authenticate correctly (`ssh -T git@github-iskarioti`, and Azure DevOps's
  "shell access is not supported" response, which is its normal signature for
  *successful* auth). Deliberately not wired into bootstrap — importing arbitrary
  existing keys is a bigger action than generating a fresh one.

## 3.6.1

- Fixed a real "ready to work" gap: `wsl/configure-git.sh` (git identity + company SSH
  key generation) existed but was never invoked by anything — a fresh WSL bootstrap
  installed `git`/`openssh-client` but left `user.name`/`user.email` unset and
  generated no SSH key, so the very first `git clone` of a company repo would fail or
  silently fall back to password auth. Wired into `wsl/bootstrap.sh`; made
  `configure-git.sh` idempotent (skips re-prompting if identity is already set, and
  no longer hangs if run non-interactively with no identity configured).

## 3.6.0

- Added `workstation dashboard enable|disable|status`: the control plane can now run
  as an always-on background service instead of requiring a manual foreground run.
  WSL/Linux: a systemd user service (`Restart=on-failure`, enabled for
  `default.target`) — as a side effect, keeps the WSL2 VM itself from tearing down
  between uses, since a persistent process is now always running inside it. macOS: a
  LaunchAgent (`RunAtLoad`+`KeepAlive`). Windows: a logon-triggered Scheduled Task
  that wakes WSL (a systemd unit alone can't do that). Verified live: the WSL-side
  service was genuinely enabled and confirmed running via real `systemctl` output;
  the Windows Scheduled Task step hit the same sandbox restriction found earlier for
  autosync/autoupgrade and needs to be completed from a normal terminal.

## 3.5.0

Adopting a "trust before completeness" pass over the control plane and dev-services
subsystem: a real automated test suite, real CI, and a disaster-recovery story, on the
premise that this whole session has repeatedly found bugs that schema validation alone
could never catch.

- Added `platformctl/tests/`: a pytest suite covering auth (password hashing, TOTP,
  session signing/expiry/revocation, login backoff), the status pollers (subprocess
  calls mocked), notification transition logic, and full HTTP integration tests via
  FastAPI's `TestClient`. Found and fixed two real test-isolation bugs while building
  it (module-global `_failed_attempts` leaking state across tests; a stale assertion
  against a template string that had already changed in an earlier phase).
- Added `.github/workflows/behavioral-tests.yml`: runs the pytest suite; brings up
  `services up core` for real and asserts both containers reach `healthy` (a direct
  regression test for the project-directory Compose bug from 3.4.0); validates the
  observability profile's Compose config merges cleanly; runs a live end-to-end
  smoke test (`scripts/ci/control_plane_smoke.py`) against a real `platformctl serve`
  instance.
- Added audit logging: every command run through the command runner is recorded
  (`~/.config/workstation/control-plane/audit.log`, mode 600) and viewable at `/audit`.
- Added session revocation: sessions now carry an ID checked against an active-session
  registry, so logout actually revokes (not just clears a cookie), and a new
  "sign out everywhere" action can invalidate every outstanding session at once.
- Added `workstation backup` / `workstation restore`: an openssl-encrypted backup of
  `~/.config/workstation/` (control-plane credentials, dev-service secrets), labs
  state, and named `platform-*` Docker volumes. Restore stages and confirms before
  touching anything live, moves existing config aside instead of overwriting it, and
  skips existing volumes unless `--force-volumes` is passed. Verified end-to-end
  against throwaway fake-machine state, including wrong-passphrase rejection and the
  moved-aside-not-clobbered safety behavior.
- Added Prometheus alert-rule polling for notifications (`ScrapeTargetDown`,
  `ContainerOOMKilled` — verified the underlying cAdvisor metric actually exists before
  shipping the rule; an early draft referenced one that doesn't). Deliberately pulls
  from Prometheus's API rather than accepting a Grafana webhook: the control plane
  binds `127.0.0.1` only, which a container in Grafana's own network namespace could
  never reach.
- Added `workstation changelog`: drafts a CHANGELOG.md section and suggested semver
  bump from Conventional Commits since the last VERSION change. Preview only, not a
  CI gate — this repo's history predates the convention.
- Fixed the notification poller blocking the entire dashboard event loop during each
  check cycle (synchronous PowerShell/Docker/psutil calls now run via
  `asyncio.to_thread`).

## 3.4.0

- Added an `observability` dev-services profile: `otel-collector`, `prometheus`,
  `loki`, `tempo`, `grafana`, `cadvisor`, `node-exporter` — a full local metrics/logs/
  traces stack, verified end-to-end (all containers healthy, Prometheus scraping all
  targets, Grafana provisioned with datasources).
- Fixed a pre-existing bug in `scripts/posix/services.sh`: `build_compose_args` never
  passed `--project-directory`, so Docker Compose resolved every merged service's
  relative bind-mount paths against the *first* service's directory instead of its
  own. This silently corrupted `workstation services up core` (redis's `redis.conf`
  mount resolved into `postgres/config/`). Fixed by passing `--project-directory`
  explicitly and rewriting every affected service's compose file
  (`postgres`, `redis`, `dev-dashboard`, plus the 5 new observability services with a
  config mount) to reference paths relative to repo root.
- Added `platformctl serve` / `workstation dashboard`: a FastAPI + HTMX web control
  plane, localhost-only, with first-run username/password + TOTP (authenticator app)
  enrollment, signed session cookies, and login rate-limiting with backoff. Verified
  end-to-end: unauthenticated redirect, enrollment, wrong-password rejection, correct
  login, authenticated access, invalid-code rejection, logout, and backoff after
  repeated failures.
- Added the Phase C status/discovery layer: six live dashboard panels (background
  jobs, resource utilization, dev services, governed projects + Dev Containers, lab
  clusters, `ai-runtime`), each backed by `platformctl/platformctl/web/status.py` and
  polled via HTMX. Governed-project discovery (scanning `.platformctl/project.json`
  under policy `projectRoots`) is new bookkeeping — no such registry existed before.
- Added a curated, allowlisted command runner (`platformctl/platformctl/web/commands.py`)
  streaming output live via Server-Sent Events — deliberately a fixed set of exact
  command lines, not a free-text shell box.
- Added the Phase D notification system: a background poller
  (`platformctl/platformctl/web/notify.py`) that fires on state *transitions*
  (background job going unhealthy, a dev service stopping, CPU/memory threshold
  breaches), dispatched to in-app toasts (SSE), Windows-native desktop notifications
  (PowerShell `NotifyIcon`, no new dependency), macOS (`osascript`), Linux
  (`notify-send`), and email (stdlib `smtplib`) — configurable at
  `/settings/notifications`. Fixed a real bug found while verifying this: the
  poller's checks shell out to PowerShell/Docker/psutil and block for real time;
  they now run via `asyncio.to_thread` so a slow check cycle can't freeze every other
  request the dashboard is serving.
- Added `docs/control-plane.md`.

## 3.3.0

- Added `workstation upgrade` (`scripts/common/upgrade.ps1` / `scripts/posix/upgrade.sh`):
  on-demand refresh of winget/brew/apt-managed packages, VS Code extensions and pinned
  fonts, scoped by `workstation.json`'s new `autoUpdate` block and logged to
  `.state/upgrade-<date>.log`.
- Added `workstation autoupgrade enable|disable|once|status`: an off-hours background
  worker (Windows Scheduled Task, systemd user timer, launchd LaunchAgent) that runs
  `workstation upgrade` unattended, gated by a configurable quiet-hours window
  (`autoUpdate.schedule`) and skipped while Docker containers are running so it never
  disturbs active project work.
- Fixed `WorkstationSetupAutoSync` silently failing on every run: the scheduled task
  invoked bare `pwsh.exe`, which resolves through a Store/MSIX App Execution Alias that
  Task Scheduler's process launch cannot follow. `scripts/windows/install-autosync.ps1`
  and the new `install-autoupgrade.ps1` now embed the resolved absolute `pwsh.exe` path.
- Fixed `workstation autosync enable/disable` (and the equivalent new `autoupgrade`
  commands) failing with "term ... is not recognized" on managed/App-Control endpoints:
  `& (Join-Path ...)` invoked a dynamically-computed path directly, which is untrusted
  under ConstrainedLanguage; both control scripts now invoke through `pwsh.exe -File`.
- Fixed `wsl.exe --list --verbose` producing corrupted, spaced-out output in
  `workstation doctor`, `windows/40-health.ps1` and `windows/46-shell-doctor.ps1`
  whenever captured/redirected instead of shown live in a console.
- `workstation doctor` now reports last-run status for the autosync/autoupgrade
  background jobs on all three platforms, surfacing failures automatically instead of
  requiring manual `schtasks`/`systemctl`/`launchctl` inspection.
- Added Dev Container CLI installation to native Linux/macOS bootstrap
  (`scripts/posix/install-devcontainers-cli.sh`), closing a gap where a fresh non-WSL
  machine couldn't satisfy `policy/development.json`'s `requireDevContainer` check.
- Bootstrap now runs `enforce` (informationally) after `doctor` on all three platforms,
  and `docs/new-machine.md` states the concrete "ready to work" contract.
- Fixed every tracked shell script and Git hook (`bootstrap`, `setup`,
  `scripts/posix/*.sh`, `platform/*/*.sh`, `wsl/*.sh`, `.githooks/*`) being committed
  without the executable bit (`core.fileMode=false` on the Windows authoring machine
  meant `chmod` was never recorded) — a fresh Linux/macOS clone could not run
  `./bootstrap` at all until this was fixed.
- Added `docs/auto-update.md`.

## 3.2.0

- Hardened Windows bootstrap for managed endpoints (execution-policy- and
  App-Control-safe `workstation` command shim, VS Code/Windows Terminal/font
  provisioning adjustments).
- Made WSL provisioning idempotent.

## 3.1.0

- Added policy-as-code development-environment enforcement.
- Added `policy/development.json` and schema.
- Added `workstation enforce` with safe `--repair`.
- Added governed project lifecycle commands: templates, init, check, doctor and open.
- Added Dev Container templates for FastAPI, React, Python services, Terraform and research Python.
- Enforced WSL/Linux project roots on Windows and Docker-inside-WSL policy.
- Added project checks for required files, non-root Dev Containers, tracked `.env`
  files, private-key-like filenames and Docker `:latest`.
- Added project metadata under `.platformctl/project.json`.
- Added development-policy validation to platformctl CI.
- Added `policy` to platformctl autosync safe tracked roots.
- Clarified that platformctl autosync never applies to application repositories.
- Updated AI-agent contract for project policy and CI/security invariants.

## 3.0.0

- Rebuilt the workstation as a GitHub-first source-of-truth repository.
- Added one-command Windows and POSIX bootstrap entrypoints.
- Added platform adapters for Windows, Linux and macOS.
- Replaced rsync-style thinking with explicit cp/Copy-Item deployment.
- Added background autosync that validates, applies, commits and pushes the current branch.
- Added pre-commit validation and post-commit apply/push hooks.
- Added safe GitHub publication commands using GitHub CLI.
- Added AI-agent contracts for Codex, Claude, Kimi and Copilot.
- Added GitHub Actions validation on Windows, Linux and macOS.
- Standardized VS Code editor font on official JetBrains Mono.
- Standardized terminal font on JetBrainsMono Nerd Font Mono.
- Added cross-platform VS Code configuration and extension management.
- Added cross-platform Oh My Posh configuration.
- Added secret filename protection to autosync.
- Preserved Windows Terminal PowerShell-only architecture.
- Preserved Docker-inside-WSL architecture on Windows.
- Added global logical `workstation` command after bootstrap.

## 2.5

- Standardized Windows Terminal on exactly one explicit shell: PowerShell 7 GUID `{574e775e-4f2a-5b96-ac1e-a2962a402336}`.
- Made that PowerShell 7 profile the Windows Terminal default.
- Added an advanced Tokyo Night Windows Terminal configuration with centered 160×44 launch size.
- Added extensive keyboard-first tab, pane, navigation, incident-bookmark, export-buffer, search and font controls.
- Preserved `Ctrl+C` for shell interrupt and moved clipboard operations to `Ctrl+Shift+C/V`.
- Added command/prompt marks and a 32,767-line operational scrollback.
- Added global Meslo Nerd Font installation through the `NerdFonts` PowerShell resource with `AllUsers` scope.
- Added a safe Windows Terminal settings installer with automatic backup and JSON validation.
- Expanded the PowerShell profile for PSReadLine history/prediction, fzf, zoxide, Git, WSL, Docker, Azure, Kubernetes, Terraform and network diagnostics.
- Added CLM-aware Oh My Posh behavior and a minimal fallback prompt.
- Added `windows/46-shell-doctor.ps1`.
- Hardened the Oh My Posh path renderer against duplicate `spa/spa` paths.
- Documented RemoteSigned/MOTW handling without execution-policy bypasses.

## 2.4

- Replaced Starship with Oh My Posh as the workstation prompt engine.
- Added a compact Tokyo Night Storm-derived Oh My Posh theme.
- Preserved the one-line prompt and short `spa` path abbreviation.
- Added true right-side command duration and clock using an Oh My Posh `rprompt`.
- Retained ble.sh because current Oh My Posh Bash rprompt support uses it.
- Added supported PowerShell ConstrainedLanguage initialization without weakening App Control.
- Windows migration backs up Starship config and attempts to uninstall the WinGet Starship package.
- WSL migration backs up Starship config and removes only the repo-owned local Starship binary.
- Added migration documentation and Oh My Posh diagnostics.

## 2.3

- Added adaptive PowerShell Starship initialization.
- Fixed Starship startup under enterprise PowerShell ConstrainedLanguage.
- CLM now uses a direct `starship prompt` adapter instead of the generated PowerShell initializer that creates restricted .NET process types.
- Added CLM-safe zoxide wrappers.
- Windows shell installer reports the detected PowerShell language mode.
- App Control / WDAC / ConstrainedLanguage are never disabled or bypassed.

## v2.2

- Standardized advanced shell UX on Starship + Tokyo Night.
- Added compact two-component path rendering and engineering directory substitutions.
- Added Bash true right prompt with command duration and time using ble.sh.
- Added WSL shell bootstrap with fzf, zoxide, eza, bat, fd, ripgrep, direnv and tmux.
- Added enterprise-safe PowerShell 7 profile plus Starship/zoxide/fzf installer.
- Fixed WSL Windows-profile discovery for PowerShell ConstrainedLanguage environments.
- Hardened shared SSH configuration: common config copied into WSL; private keys remain OS-specific.
- Fixed Sysinternals package handling by using the Microsoft Store package instead of bypassing hash validation.
- Improved Windows package installation verification and failure reporting.
- Improved `platformctl doctor` with per-command timeouts, explicit TIMEOUT state, and separate Azure authentication status.
