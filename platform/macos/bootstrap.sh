#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

NO_AUTOSYNC=0
NO_AUTOUPGRADE=0
for arg in "$@"; do
  [[ "$arg" == "--no-autosync" ]] && NO_AUTOSYNC=1
  [[ "$arg" == "--no-autoupgrade" ]] && NO_AUTOUPGRADE=1
done

if ! command -v brew >/dev/null 2>&1; then
  echo "Installing Homebrew..."
  NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  if [[ -x /opt/homebrew/bin/brew ]]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
  elif [[ -x /usr/local/bin/brew ]]; then
    eval "$(/usr/local/bin/brew shellenv)"
  fi
fi

brew update
brew install \
  git gh jq fzf zoxide ripgrep fd bat eza tmux direnv shellcheck powershell \
  docker docker-compose colima dockutil
# Real bug found 2026-11-11, confirmed via the macos-brew-packages CI job
# (scripts/ci/check-brew-packages.py) going live-genuinely-red, not a false
# positive: "bingpaper" was never a real cask name - the correct one is
# "bing-wallpaper", confirmed resolving in Homebrew's current catalog.
brew install --cask \
  visual-studio-code \
  librewolf \
  alacritty \
  bing-wallpaper \
  logi-options+ \
  wireshark-app \
  microsoft-teams \
  microsoft-outlook \
  font-jetbrains-mono \
  font-jetbrains-mono-nerd-font
brew install jandedobbeleer/oh-my-posh/oh-my-posh

# WireGuard has no Homebrew cask at all, by the project's own design, not
# drift: its macOS GUI needs Packet Tunnel Network Extension entitlements
# Apple only grants to Mac App Store builds - confirmed via Homebrew/WireGuard
# community docs. `wireguard-tools` (CLI-only, no GUI/tunnel-manager UI) is a
# real formula but not a substitute. No non-interactive install path exists
# (unlike the formula/cask list above); left as a manual step, same reasoning
# as bootstrap.ps1 not silently automating the WSL Linux-account prompt.
echo "NOTE: install WireGuard for macOS manually from the Mac App Store - no Homebrew cask exists for it."

if ! colima status >/dev/null 2>&1; then
  colima start
fi

"$ROOT/scripts/posix/install-devcontainers-cli.sh" || true
"$ROOT/platform/macos/install-security-tools.sh" || true
"$ROOT/platform/macos/install-research-tools.sh" || true
"$ROOT/platform/macos/install-network-tools.sh" || true
"$ROOT/platform/macos/configure-appearance.sh" || true

"$ROOT/scripts/posix/apply.sh"
"$ROOT/scripts/posix/configure-vscode.sh"
"$ROOT/scripts/posix/install-git-hooks.sh"
"$ROOT/scripts/posix/install-workstation-command.sh"

if [[ "$NO_AUTOSYNC" -eq 0 ]]; then
  "$ROOT/scripts/posix/install-autosync.sh"
fi

if [[ "$NO_AUTOUPGRADE" -eq 0 ]]; then
  "$ROOT/scripts/posix/install-autoupgrade.sh"
fi

"$ROOT/setup" doctor
echo "macOS workstation bootstrap completed."

# Informational: report development-policy compliance without failing bootstrap
# over it (enforce.sh legitimately reports non-zero when policy is unmet).
"$ROOT/scripts/posix/enforce.sh" || true
