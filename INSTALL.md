# Install Matrix Swarm (matrixone)

This repository publishes install material and release binaries. Application source is not included here.

Supported platforms match the product CLI and `package.json` `os` / `cpu` fields:

| OS | Arch | Release asset |
|----|------|---------------|
| macOS | `arm64` (Apple Silicon) | `matrix-darwin-arm64.tar.gz` |
| Linux | `x64` (`x86_64`) | `matrix-linux-x64.tar.gz` |
| Linux | `arm64` / `aarch64` | `matrix-linux-arm64.tar.gz` |

Releases: https://github.com/keepdevops/matrixone/releases

---

## Path 1, one-line installer (recommended)

```bash
curl -fsSL https://raw.githubusercontent.com/keepdevops/matrixone/main/install.sh | bash
```

What it does:

1. Detects `darwin-arm64`, `linux-x64`, or `linux-arm64`
2. Downloads the newest GitHub Release asset `matrix-<platform>.tar.gz` from `keepdevops/matrixone`
3. Verifies SHA-256 when `matrix-<platform>.tar.gz.sha256` is present
4. Extracts under `~/.matrix/release` (override with `MATRIXONE_INSTALL_DIR`)
5. Optionally installs the npm CLI when `npm` is on `PATH` (`MATRIXONE_SKIP_NPM=1` to skip)

Useful flags / env:

```bash
./install.sh                     # latest release
./install.sh --tag v2.1.0        # pin a tag
./install.sh --dir ~/apps/matrix # custom extract parent
MATRIXONE_SKIP_NPM=1 ./install.sh
```

---

## Path 2, npm CLI

```bash
npm install -g @keepdevops/matrix
```

The published package stages the React UI and configs. Platform binaries are expected as release assets named `matrix-<platform>-<arch>.tar.gz` at tag `v<version>` (see `scripts/postinstall.mjs` in the application source). Prefer Path 1 when you want binaries from this public repo's Releases first.

After install:

```bash
matrix --help
# typical: matrix init --preset 16gb
# then:    matrix
```

Open http://localhost:3000, configure agents, launch the swarm.

---

## Path 3, manual release download

1. Open https://github.com/keepdevops/matrixone/releases
2. Download `matrix-<platform>.tar.gz` for your machine
3. Extract:

```bash
tar -xzf matrix-linux-x64.tar.gz
# yields matrix-linux-x64/bin/{proxy,coordinator} and config presets
```

The tarball layout matches the upstream release workflow: `bin/proxy`, `bin/coordinator`, and `config/*.json` presets (`default`, `16gb`, `32gb`, `8agents`).

---

## System requirements

| Tool | Version / notes |
|------|-----------------|
| Node.js | ≥ 18 (npm ≥ 9) |
| Models | Local GGUF and/or MLX weights |
| llama.cpp | `llama-server` on `PATH` for LLAMA agents |
| MLX | Apple Silicon only; `pip install mlx-lm` when using MLX agents |
| Docker | Optional; vLLM Model Runner and/or pgvector RAG |

### macOS (Apple Silicon)

- macOS on `arm64`
- Xcode Command Line Tools only needed if you rebuild from private source
- Homebrew OpenSSL notes are not required for the prebuilt release tarball

### Linux (x64 / arm64)

- Prebuilt `proxy` and `coordinator` binaries from Releases
- Runtime libraries for the Linux coordinator build (Debian/Ubuntu example):

```bash
sudo apt-get install -y libpq5 libprometheus-cpp-core1.0
```

- For vLLM backends: NVIDIA GPU + CUDA 12+ and Docker Model Runner (as documented in the product site)
- CPU-only llama.cpp works without a GPU, slower

---

## After install

1. Place models under a directory and set `MATRIX_MODEL_DIR` if needed
2. Start the stack with `matrix` (npm CLI) or run the extracted `bin/proxy` and `bin/coordinator` with a swarm config from `config/`
3. Open http://localhost:3000 → Configure → Launch Swarm

No license activation step is required for AGPL use. Commercial licensing: see [COPYRIGHT](COPYRIGHT).

## Product site

[https://keepdevops.github.io/matrixone/](https://keepdevops.github.io/matrixone/)
