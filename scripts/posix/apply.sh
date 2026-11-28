#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
QUIET=0
[[ "${1:-}" == "--quiet" ]] && QUIET=1

copy_managed() {
  local src="$1"
  local dst="$2"
  mkdir -p "$(dirname "$dst")"

  if [[ -f "$dst" ]] && cmp -s "$src" "$dst"; then
    [[ "$QUIET" -eq 0 ]] && echo "UNCHANGED $dst"
    return 0
  fi

  if [[ -f "$dst" ]]; then
    cp -f "$dst" "$dst.backup.$(date +%Y%m%d-%H%M%S)"
  fi

  cp -f "$src" "$dst"
  [[ "$QUIET" -eq 0 ]] && echo "COPIED    $dst"
}

ensure_source_block() {
  local rcfile="$1"
  local managed="$2"
  mkdir -p "$(dirname "$rcfile")"
  touch "$rcfile"
  if ! grep -Fq '# >>> workstation-managed >>>' "$rcfile" 2>/dev/null; then
    cat >> "$rcfile" <<EOF2

# >>> workstation-managed >>>
[[ -f "$managed" ]] && source "$managed"
# <<< workstation-managed <<<
EOF2
  fi
}

ensure_tpm() {
  local tpm_dir="$HOME/.tmux/plugins/tpm"
  [[ -d "$tpm_dir" ]] && return 0
  command -v git >/dev/null 2>&1 || return 0
  git clone --depth 1 https://github.com/tmux-plugins/tpm "$tpm_dir" >/dev/null 2>&1 \
    || echo "WARNING: could not clone tmux plugin manager (tpm) - tmux plugins won't load until this succeeds." >&2
}

copy_managed "$ROOT/shell/oh-my-posh/tokyonight-architect.omp.json" "$HOME/.config/oh-my-posh/tokyonight-architect.omp.json"
copy_managed "$ROOT/shell/tmux/architect.tmux.conf" "$HOME/.config/tmux/tmux.conf"
copy_managed "$ROOT/shell/ripgrep/architect.ripgreprc" "$HOME/.config/ripgrep/ripgreprc"
copy_managed "$ROOT/shell/alacritty/architect.alacritty.toml" "$HOME/.config/alacritty/alacritty.toml"
copy_managed "$ROOT/vscode/settings.json" "$HOME/.config/workstation/vscode-settings.json"
ensure_tpm

case "$(uname -s)" in
  Linux)
    copy_managed "$ROOT/shell/bash/architect.bashrc" "$HOME/.config/workstation/architect.bashrc"
    copy_managed "$ROOT/shell/zsh/architect.zshrc" "$HOME/.config/workstation/architect.zshrc"
    ensure_source_block "$HOME/.bashrc" '$HOME/.config/workstation/architect.bashrc'
    if [[ -f "$HOME/.zshrc" ]] || command -v zsh >/dev/null 2>&1; then
      ensure_source_block "$HOME/.zshrc" '$HOME/.config/workstation/architect.zshrc'
    fi
    ;;
  Darwin)
    copy_managed "$ROOT/shell/zsh/architect.zshrc" "$HOME/.config/workstation/architect.zshrc"
    ensure_source_block "$HOME/.zshrc" '$HOME/.config/workstation/architect.zshrc'
    ;;
esac

# Fleet-awareness groundwork - see scripts/windows/apply.ps1 for the full
# rationale, including the real "hostname alone collides between Windows
# and its own WSL distro" bug found live and fixed there too - filename
# includes the platform for exactly that reason.
mkdir -p "$ROOT/.state"
HOST_NAME="$(hostname)"
PLATFORM_TAG="$(uname -s | tr '[:upper:]' '[:lower:]')"
cat > "$ROOT/.state/last-apply-$HOST_NAME-$PLATFORM_TAG.json" <<JSON
{
  "hostname": "$HOST_NAME",
  "platform": "$(uname -s)",
  "version": "$(tr -d '[:space:]' < "$ROOT/VERSION")",
  "appliedAtUtc": "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
}
JSON

# Real bug found 2026-11-28: as the script's LAST statement, a bare
# `test && echo` pattern leaks the test's own exit status as the whole
# script's exit code when it's false - under `set -e` this didn't abort
# early (confirmed: every real step above it still ran to completion every
# time), but `apply.sh --quiet` has always wrongly reported failure (exit 1)
# on every genuinely successful run. An `if` block is exempt from this -
# its condition's exit status never leaks past the block.
if [[ "$QUIET" -eq 0 ]]; then
  echo "POSIX configuration applied using cp only."
fi
