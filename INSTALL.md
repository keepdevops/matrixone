# Install Matrix Swarm (matrixone)

```bash
curl -fsSL https://keepdevops.github.io/matrixone/install.sh | bash
```

One command leaves a working install: runtime libs (if needed), `llama-server`, one small default GGUF, platform release binaries, config, launcher, and a health check.

Application source is not included in this repository. Releases: https://github.com/keepdevops/matrixone/releases

## Supported platforms

| OS | Arch | Release asset |
|----|------|---------------|
| Linux | `x64` (`x86_64`) | `matrix-linux-x64.tar.gz` (published) |
| macOS | `arm64` (Apple Silicon) | `matrix-darwin-arm64.tar.gz` (not available yet) |
| Linux | `arm64` / `aarch64` | `matrix-linux-arm64.tar.gz` (not available yet) |

The installer detects OS/CPU and prints a clear "not available yet" message for platforms without a published asset.

## One-line installer

```bash
curl -fsSL https://keepdevops.github.io/matrixone/install.sh | bash
# skip the sudo prompt:
curl -fsSL https://keepdevops.github.io/matrixone/install.sh | bash -s -- --yes
# skip the default GGUF:
curl -fsSL https://keepdevops.github.io/matrixone/install.sh | bash -s -- --yes --no-models
```

What it does:

1. Detects `linux-x64`, `darwin-arm64`, or `linux-arm64`
2. Reuses Node, `llama-server`, and package-manager libs already on PATH
3. Installs missing pieces (asks once before sudo, or use `--yes`)
4. On Linux: installs `libpq5`, `libprometheus-cpp-core1.0`, and `libgomp1` via apt, or dnf equivalents
5. On macOS: uses Homebrew only when `brew --prefix` is writable; otherwise skips brew with a one-line note and uses download fallbacks
6. Installs `llama-server` from ggml-org prebuilts (or reuses PATH / Homebrew)
7. Downloads one small default GGUF unless `--no-models`
8. Downloads `matrix-<platform>.tar.gz`, writes starter config (no manual exports), adds the `matrixone` launcher, and health-checks the coordinator

Useful flags:

| Flag | Meaning |
|------|---------|
| `--yes` / `-y` | Do not prompt before sudo / package installs |
| `--dir DIR` | Install root (default `~/.local/share/matrixone`) |
| `--tag TAG` | Pin a release tag |
| `--no-models` | Skip the default GGUF download |
| `--uninstall` | Remove the install, launcher, and installer-owned config |
| `--version` | Print installer / installed versions |

## After install

```bash
matrixone          # start coordinator + proxy (and UI when staged)
matrixone stop     # stop
```

Open http://localhost:3000 when the npm UI package was staged. Models live under `~/.local/share/matrixone/models`. Env defaults are written to `~/.local/share/matrixone/env.sh` (`MATRIX_MODEL_DIR`, `MATRIX_LLAMA_SERVER`).

Uninstall:

```bash
curl -fsSL https://keepdevops.github.io/matrixone/install.sh | bash -s -- --uninstall
```

## Manual / npm path

```bash
npm install -g @keepdevops/matrix
```

Prefer the one-line installer when you want binaries, `llama-server`, a starter model, and config from this public repo's Releases in one step.

## System requirements

| Tool | Notes |
|------|-------|
| Node.js | ≥ 18 (npm ≥ 9) |
| Models | Local GGUF (installer can fetch one small default) |
| llama.cpp | `llama-server` (installer fetches ggml-org prebuilts) |
| Linux libs | `libpq5`, `libprometheus-cpp-core1.0`, `libgomp1` (apt) or dnf equivalents |
| MLX | Apple Silicon only; optional |
| Docker | Optional; vLLM / pgvector RAG |

## Product site

[https://keepdevops.github.io/matrixone/](https://keepdevops.github.io/matrixone/)
