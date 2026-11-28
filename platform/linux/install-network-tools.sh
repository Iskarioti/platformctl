#!/usr/bin/env bash
set -euo pipefail

# Network engineering / network security toolchain: DNS (dig/host/nslookup),
# path diagnostics (traceroute, mtr), port/service discovery (nmap), packet
# capture (tcpdump, tshark), raw socket testing (nc), throughput testing
# (iperf3), registration lookups (whois), SNMP device polling (snmpwalk and
# friends), and subnet arithmetic (ipcalc). Managed via "workstation network",
# see scripts/posix/network.sh and docs/network-tools.md.
#
# Every one of these is a real, current distro package (confirmed against
# apt-cache for this repo's own WSL distro before writing this list - see
# platform/macos/bootstrap.sh's CHANGELOG entry for why that discipline
# matters here specifically: a guessed-wrong package name silently breaks
# CI/bootstrap weeks later). Unlike install-security-tools.sh, sudo is fine
# here - these are standard distro packages already installed the normal way
# everywhere else in bootstrap.sh (base tool list, install-wireshark.sh),
# not a pip/GitHub-release-only tool with no distro package at all.
#
# Wireshark (GUI) is installed separately by install-wireshark.sh - this
# script adds tshark (its CLI/capture-engine sibling) for scripted/headless
# capture, which the GUI install doesn't include.

if command -v apt-get >/dev/null 2>&1; then
  if [[ -z "${PLATFORMCTL_APT_UPDATED:-}" ]]; then
    sudo apt-get update
  fi
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y \
    dnsutils traceroute mtr nmap tcpdump tshark netcat-openbsd iperf3 \
    whois snmp ipcalc
elif command -v dnf >/dev/null 2>&1; then
  sudo dnf install -y \
    bind-utils traceroute mtr nmap tcpdump wireshark-cli nmap-ncat iperf3 \
    whois net-snmp-utils ipcalc
elif command -v pacman >/dev/null 2>&1; then
  sudo pacman -Sy --needed --noconfirm \
    bind traceroute mtr nmap tcpdump wireshark-cli openbsd-netcat iperf3 \
    whois net-snmp ipcalc
else
  echo "Network toolchain was not installed: no supported package manager (apt, dnf, pacman) found." >&2
fi

echo "Network toolchain installed. Run 'workstation network doctor' to verify."
