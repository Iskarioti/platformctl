#!/usr/bin/env bash
set -euo pipefail

# Network engineering / network security toolchain - see
# platform/linux/install-network-tools.sh for the full rationale per tool.
# Homebrew has a formula for every one of these (confirmed against
# formulae.brew.sh before writing this list - see this repo's own history of
# a wrong cask name silently breaking CI for exactly why that's not optional).
#
# "wireshark" here is the formula (CLI-only: tshark/dumpcap, no Qt GUI) -
# the GUI app is the separate "wireshark-app" cask already installed by
# platform/macos/bootstrap.sh. macOS ships a BSD nc and a basic whois
# already, but the Homebrew formulae are kept current and consistent with
# the Linux toolchain rather than relying on whatever shipped with the OS.

brew install \
  bind mtr nmap tcpdump wireshark netcat iperf3 whois net-snmp ipcalc

# net-snmp is keg-only on Homebrew (macOS already ships its own, conflicting
# net-snmp - confirmed via formulae.brew.sh, not guessed), so its binaries
# are NOT linked onto PATH by default the way every other formula here is.
# Flagged rather than force-linked (which would override whatever macOS's
# own copy is there for) - this repo has no real Mac to verify the right
# call on, same caveat as mactex-no-gui/pixi in install-research-tools.sh.
# If `workstation network doctor` reports snmpwalk MISS on a real Mac, add
# "$(brew --prefix net-snmp)/bin" to PATH (e.g. in ~/.zprofile).

echo "Network toolchain installed. Run 'workstation network doctor' to verify."
