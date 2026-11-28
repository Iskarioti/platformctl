# Network Tools (network engineering / network security)

`workstation network` - the diagnostic/capture toolchain a network engineer
or network security engineer needs day to day, installed on WSL/Linux and
macOS (governed project/engineering work lives under WSL's `~/src/*` per
policy, so these tools live there too - see `scripts/common/network.ps1` for
the Windows-side dispatch into WSL, matching `security`/`research`).

```bash
workstation network doctor    # verify every tool is installed
workstation network install   # (re)install the toolchain for this platform
```

## Toolchain

| Category | Tool | Why this one |
|---|---|---|
| DNS lookup | `dig` (`dnsutils`/`bind-utils`/`bind`) | the standard DNS debugging tool; also brings `host`, `nslookup` |
| Path diagnostics | `traceroute`, `mtr` | mtr combines ping+traceroute into one continuous, live view |
| Port/service discovery | `nmap` | the standard port scanner/service-fingerprinting tool |
| Packet capture | `tcpdump`, `tshark` | tcpdump for quick filters at the CLI; tshark for Wireshark-grade dissection without a display |
| Raw socket testing | `nc` (OpenBSD netcat) | arbitrary TCP/UDP connect/listen testing |
| Throughput testing | `iperf3` | the standard tool for measuring real link bandwidth |
| Registration lookups | `whois` | domain/IP allocation lookups |
| SNMP device polling | `snmpwalk` (net-snmp) | querying switches/routers/APs that expose SNMP |
| Subnet arithmetic | `ipcalc` | fast CIDR/netmask/broadcast calculations |

[Wireshark](https://www.wireshark.org) (the GUI) and
[WireGuard](https://www.wireguard.com) are installed separately as desktop
apps on every platform (`windows/10-install-tools.ps1`,
`platform/macos/bootstrap.sh`, `platform/linux/install-wireshark.sh` /
`install-wireguard.sh`) - see `docs/desktop-appearance.md`. `tshark` above is
Wireshark's CLI/capture-engine sibling, for scripted or headless capture the
GUI install doesn't include. Windows also gets `nmap` natively via winget
(`Insecure.Nmap`), pairing with the Npcap driver Wireshark's own installer
already provides, for engineers who want it directly in PowerShell/Windows
Terminal without going through WSL.

## Installation

`platform/linux/install-network-tools.sh` and `platform/macos/
install-network-tools.sh` (both run from their OS's `bootstrap.sh`, and both
individually callable via `workstation network install`). Unlike
`install-security-tools.sh`, these are ordinary distro packages (apt/dnf/
pacman/brew already ship every one of them), so plain `sudo apt-get install`/
`brew install` is used directly - no pipx/GitHub-release fallback needed.

`net-snmp` is keg-only on Homebrew (macOS already ships its own, conflicting
copy) and is not linked onto PATH automatically - if `workstation network
doctor` reports `snmpwalk` MISS on a real Mac, add
`$(brew --prefix net-snmp)/bin` to PATH.

Live-verified against this repo's own WSL distro (Ubuntu 24.04) before
writing the package list - `dig`, `traceroute`, `mtr`, `nmap`, `tcpdump`, `nc`
and `iperf3` were already present and their actual `--version`/`-v`/`-h`
output checked directly, rather than assumed; `tshark`, `whois`, `snmpwalk`
and `ipcalc` were confirmed as real current `apt-cache` package names the
same way the CI-breaking `bingpaper`/`wireguard` Homebrew mistakes (see
CHANGELOG 3.30.0) made unavoidable practice for this repo going forward.
