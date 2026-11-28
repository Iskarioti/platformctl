# Getting Started

**Read this first.** Everything else under `docs/` is reference material for a
specific subsystem - this page is the one narrated path from "just cloned the
repo" to "shipping real work," across every persona this workstation serves
(PhD/CS researcher, AI Engineer, DevSecOps engineer, Platform Engineer,
Systems Engineer). If you only read one doc, read this one.

## 1. First machine setup

Windows (PowerShell):
```powershell
git clone <repo-url>
cd platformctl
.\bootstrap.ps1
```

Linux or macOS:
```bash
git clone <repo-url>
cd platformctl
./bootstrap
```

This installs fonts, shell/prompt, editor profiles, the `workstation` command
itself, and (Windows only) WSL. It ends by running `doctor` and `enforce`
automatically - if `enforce` reports `NON-COMPLIANT`, read its summary before
doing anything else.

**Windows: one more required step.** `.\bootstrap.ps1` sets up WSL itself but
deliberately does NOT reach into it to install the DevSecOps/research
toolchains unattended (that needs an interactive sudo password, and a
distro's very first launch can itself block on a username/password prompt -
not something to fire silently from a Windows script). It prints the exact
command to run once it finishes - also here for reference:
```bash
wsl
cd <this repo's path, e.g. /mnt/c/Users/you/platformctl>
./wsl/bootstrap.sh
```
Linux/macOS's own `./bootstrap` has no such gap - it installs the DevSecOps
toolchain, the research-computing toolchain, and everything else in the one
command, no second step required.

## 2. Every normal morning

Two different `doctor` commands exist here on purpose, not by accident - they
check different things:

```bash
wsl                  # Windows only - everything below runs inside WSL/Linux/macOS
workstation doctor   # START HERE. This repo's own health check: tool presence,
                     # security-scan freshness, dev-service drift, lab state,
                     # template lifecycle - "is my workstation itself OK."
platformctl doctor   # A separate, narrower CLI: checks basic engineering-tool
                     # presence (git/docker/ssh/az/openssl), Azure login status,
                     # and system resources. The wider `platformctl` CLI also has
                     # `net`/`tls`/`docker`/`incident` subcommands for deeper
                     # network/TLS/container/incident-response diagnostics -
                     # reach for those when something's broken at that level.
```

Don't start any dev-services, models, or labs until you actually need them -
none of them auto-start after bootstrap.

## 3. Pick what you're doing today

| I want to... | Type this |
|---|---|
| Start a new project | `workstation project templates` (see the table below), then `workstation project init <template> <name> --area <area>` |
| Stand up Postgres/Redis/Kafka/etc. for local dev | `workstation services up core` (or `redis`, `kafka`, `messaging`, `all`, ... - `workstation services list`) |
| Run a local LLM | `workstation models up` then `workstation models pull gemma3:4b` |
| Validate an architecture before production (Kubernetes, Redis Cluster, RAG pipeline, agent mesh, ...) | `workstation lab list`, then `workstation lab up <name>` |
| Run a security scan (SAST/secrets/vulns/IaC) | `workstation security scan .` (or `workstation security doctor` to check the toolchain first) |
| Diagnose/analyze a network (DNS, path, ports, packet capture) | `workstation network doctor` (dig/mtr/nmap/tcpdump/tshark/iperf3/whois/snmpwalk/ipcalc - see `docs/network-tools.md`) |
| Write a LaTeX/Quarto paper | `workstation project init research-paper my-thesis --area labs` |
| Do Python/notebook research | `workstation project init research-python my-analysis --area labs` |
| See what's running, with health status | `workstation dashboard` (or `workstation dashboard enable` for an always-on background service) |
| Switch Neovim/editor style | `workstation editor list` / `workstation editor profile <name>` |
| Track ML experiments | `workstation services up mlflow` - shares `postgres`/`garage` with `langfuse` |
| Prove backups actually restore | `workstation dr-drill` - rehearses backup+restore into a throwaway dir, never touches the real one |
| Check a machine's dev-services match what's declared | `workstation drift-check` |
| Scaffold a new shared dev-service | `workstation services scaffold <name>` |
| See which templates/services actually get used | `workstation catalog stats` |

## 4. Which project template?

`workstation project templates` lists all of these with a one-line
description; the table below is the same information for quick reference
when you're not sure which of several similar-sounding ones you want.

| Template | Use it for |
|---|---|
| `fastapi-service` | a general-purpose Python/FastAPI service |
| `python-service` | a general-purpose Python service, no web framework assumed |
| `react-app` | a React/Vite frontend |
| `terraform` | Terraform-only infrastructure |
| `infra` | Terraform **+ Ansible** together, plus Azure CLI/kubectl/helm - broader than `terraform` |
| `network-automation` | Netmiko/Nornir/NAPALM/Scrapli network-device automation |
| `ai` | classical ML/data-science (FastAPI, numpy, pandas, scikit-learn) - **not** LLM-specific |
| `rag-app` | a retrieval-augmented-generation service (Qdrant + local model runtime) |
| `agent-app` | a LangGraph-based agentic service |
| `mcp-server` | a Model Context Protocol server |
| `research-python` | Python/JupyterLab research and analysis |
| `research-paper` | a LaTeX/Quarto paper - **not** a code project |

## 5. Doing the work (inside a Dev Container)

```bash
cd ~/src/<area>/<project>
git fetch --all --prune && git switch main && git pull --ff-only
git switch -c feature/<ticket>-<description>
code .                      # reopen in Dev Container when prompted
```

Every template's own README documents its exact lint/test commands (e.g.
`ruff check .` + `pytest -q` for Python ones, `terraform validate` for
Terraform, `make paper` for `research-paper`) - there's no single universal
"task verify" across templates, each one is self-contained and documents
itself.

Before pushing, run a security scan if the change touches anything
security-sensitive:
```bash
workstation security scan .
```

Push from WSL, not from inside the Dev Container, unless you've deliberately
forwarded Git credentials into it:
```bash
exit
git push -u origin HEAD
```

## 6. Heavier local model work

Switch the WSL resource profile before a large model:
```powershell
.\windows\25-set-wsl-profile.ps1 -Profile ai-lab   # Windows PowerShell, not WSL
```
```bash
workstation models up
workstation models pull gemma3:12b
```
Return to the default profile afterward the same way (`-Profile default`).
Native-Windows NPU/OpenVINO benchmarking is separate: `.\windows\50-npu-lab.ps1`.

## 7. Incident / diagnostics work

Always from WSL directly, never from inside a project's Dev Container:
```bash
platformctl net diagnose <host> --port <port>
platformctl incident collect --host <host> --port <port>
```

## 8. End of a work session

```bash
git status && git push        # from WSL
docker system df              # check Docker disk usage periodically
workstation services down     # stop dev-services you started (keeps data)
workstation lab destroy <name> --runtime <docker|kubernetes> --yes   # if you ran a lab
```

## Where to go deeper

- `docs/development-services-v2.md` - the full dev-service catalog
- `docs/labs.md` - pre-production architecture validation
- `docs/security-scanning.md` - the DevSecOps toolchain in detail
- `docs/secrets-rotation.md` - which secrets rotate automatically vs. by hand
- `docs/dependency-updates.md` - Dependabot + the tightened lockfile policy
- `docs/research-computing.md` - the research-computing toolchain in detail
- `docs/ai-workstation.md` - the full AI/ML lifecycle
- `docs/reliability.md` - backup/restore, `dr-drill`, changelog drafting
- `docs/capacity-planning.md` - a real resource budget per dev-service/lab/model
- `docs/compliance-evidence-mapping.md` - real mechanisms mapped to SOC2/ISO27001-style evidence
- `docs/editors.md` / `docs/shell-experience.md` / `docs/desktop-appearance.md` - environment/appearance
- `docs/architecture.md` - why this repo is built the way it is
- `docs/adr/` - dated, never-deleted architecture decision records
