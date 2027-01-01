# Matrix Swarm (matrixone)

```bash
curl -fsSL https://keepdevops.github.io/matrixone/install.sh | bash
```

One command installs runtime libs (if needed), `llama-server`, a small default GGUF, the platform release binaries, a launcher, and runs a health check. Use `--yes` to skip the sudo prompt, or `--no-models` to skip the GGUF download.

**The local-first multi-agent coding swarm.** Privacy-first, no cloud, no API keys. Turns your Apple Silicon or NVIDIA box into a 16-agent dev team.

This repository holds the public website and installation material. Application source is not published here. Platform binaries are published under [Releases](https://github.com/keepdevops/matrixone/releases). The npm package is [`@keepdevops/matrix`](https://www.npmjs.com/package/@keepdevops/matrix).

**Product site:** [https://keepdevops.github.io/matrixone/](https://keepdevops.github.io/matrixone/)

Owner: Bret Kuhne / Coficube. [AGPL-3.0](LICENSE) (see also [COPYRIGHT](COPYRIGHT)).

## Install

```bash
curl -fsSL https://keepdevops.github.io/matrixone/install.sh | bash
# non-interactive:
curl -fsSL https://keepdevops.github.io/matrixone/install.sh | bash -s -- --yes
```

Then start:

```bash
matrixone
# stop: matrixone stop
```

Full steps and flags: [INSTALL.md](INSTALL.md).

## System requirements

| Platform | Arch | Notes |
|----------|------|-------|
| macOS | `arm64` (Apple Silicon) | Full support, including MLX (release asset pending) |
| Linux | `x64` | Release binaries published (`matrix-linux-x64.tar.gz`) |
| Linux | `arm64` | Release asset not published yet |

From the product package metadata (`package.json` `os` / `cpu`) and the CLI guardrails: **darwin-arm64**, **linux-x64**, **linux-arm64**. Windows and Intel macOS are not supported by the published CLI.

Also needed to run (the installer installs or reuses these when possible):

- Node.js ≥ 18 and npm ≥ 9
- Local GGUF and/or MLX model files
- `llama-server` on `PATH` for llama.cpp agents
- Linux runtime: `libpq5`, `libprometheus-cpp-core1.0`, `libgomp1` (or dnf equivalents)
- Optional: Docker for vLLM / pgvector RAG
- Optional on Apple Silicon: `mlx-lm` for MLX agents

Details: [INSTALL.md](INSTALL.md).

## License

[GNU Affero General Public License v3](LICENSE). Copyright (c) 2026 Bret Kuhne / Coficube. See [COPYRIGHT](COPYRIGHT) for commercial licensing contact notes.
