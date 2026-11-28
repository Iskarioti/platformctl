#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

# Same PATH caveat as scripts/posix/security.sh/research.sh: invoked from
# Windows this runs as a non-login `wsl.exe -- bash <script>`, which never
# sources .bashrc/.profile.
export PATH="$HOME/.local/bin:$PATH"

usage() {
  cat <<'USAGE'
workstation network commands:
  install   (re)install the network toolchain for this platform
  doctor    verify the network engineering/security toolchain is installed
USAGE
}

# security.sh/research.sh's own MISS messages pointed at a "workstation
# <toolchain> install" command that never actually existed (found live while
# building this file - fixed there too). Implemented for real here from the
# start rather than repeating that gap a third time.
network_install() {
  case "$(uname -s)" in
    Linux)  "$ROOT/platform/linux/install-network-tools.sh" ;;
    Darwin) "$ROOT/platform/macos/install-network-tools.sh" ;;
    *) echo "ERROR: unsupported platform: $(uname -s)" >&2; exit 3 ;;
  esac
}

doctor_line() {
  local state="$1" name="$2" detail="${3:-}"
  printf '%-5s %-12s %s\n' "$state" "$name" "$detail"
}

network_doctor() {
  echo "=== Network Doctor ==="

  # dig has no --version; it prints its own banner via -v instead - the one
  # exception to the generic loop below, same idea as security.sh's cosign
  # special case.
  if command -v dig >/dev/null 2>&1; then
    doctor_line PASS "dig" "$(dig -v 2>&1 | head -n1)"
  else
    doctor_line MISS "dig" "run: workstation network install (or re-run bootstrap)"
  fi

  for tool in traceroute mtr nmap tcpdump tshark iperf3 whois snmpwalk ipcalc; do
    if command -v "$tool" >/dev/null 2>&1; then
      doctor_line PASS "$tool" "$("$tool" --version 2>&1 | head -n1)"
    else
      doctor_line MISS "$tool" "run: workstation network install (or re-run bootstrap)"
    fi
  done

  # nc (OpenBSD netcat) rejects long options outright ("invalid option") -
  # confirmed live, the one other exception alongside dig above. -h prints
  # its usage banner, whose first line is still a real, identifying version
  # string ("OpenBSD netcat (Debian patchlevel ...)").
  if command -v nc >/dev/null 2>&1; then
    doctor_line PASS "nc" "$(nc -h 2>&1 | head -n1)"
  else
    doctor_line MISS "nc" "run: workstation network install (or re-run bootstrap)"
  fi
}

ACTION="${1:-help}"
shift || true

case "$ACTION" in
  install) network_install ;;
  doctor) network_doctor ;;
  help|-h|--help) usage ;;
  *) echo "Unknown network action: $ACTION" >&2; usage >&2; exit 2 ;;
esac
