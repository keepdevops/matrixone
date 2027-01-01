# Matrix Swarm (matrixone)

**The local-first multi-agent coding swarm.** Privacy-first, no cloud, no API keys. Turns your Apple Silicon or NVIDIA box into a 16-agent dev team.

This repository holds the public website and installation material. Application source is not published here. Platform binaries are published under [Releases](https://github.com/keepdevops/matrixone/releases). The npm package is [`@keepdevops/matrix`](https://www.npmjs.com/package/@keepdevops/matrix).

**Product site:** [https://keepdevops.github.io/matrixone/](https://keepdevops.github.io/matrixone/)

Owner: Bret Kuhne / Coficube. [AGPL-3.0](LICENSE) (see also [COPYRIGHT](COPYRIGHT)).

## Install

Quick install (downloads the latest matching binary release for your machine):

```bash
curl -fsSL https://raw.githubusercontent.com/keepdevops/matrixone/main/install.sh | bash
```

Or install the npm CLI (it expects matching binaries from Releases via postinstall when configured):

```bash
npm install -g @keepdevops/matrix
```

Full steps: [INSTALL.md](INSTALL.md).

## System requirements

| Platform | Arch | Notes |
|----------|------|-------|
| macOS | `arm64` (Apple Silicon) | Full support, including MLX |
| Linux | `x64`, `arm64` | llama.cpp / vLLM (CUDA) path |

From the product package metadata (`package.json` `os` / `cpu`) and the CLI guardrails: **darwin-arm64**, **linux-x64**, **linux-arm64**. Windows and Intel macOS are not supported by the published CLI.

Also needed to run:

- Node.js ≥ 18 and npm ≥ 9
- Local GGUF and/or MLX model files
- `llama-server` on `PATH` for llama.cpp agents
- Optional: Docker for vLLM / pgvector RAG
- Optional on Apple Silicon: `mlx-lm` for MLX agents

Details: [INSTALL.md](INSTALL.md).

## License

[GNU Affero General Public License v3](LICENSE). Copyright (c) 2026 Bret Kuhne / Coficube. See [COPYRIGHT](COPYRIGHT) for commercial licensing contact notes.
