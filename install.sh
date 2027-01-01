#!/usr/bin/env bash
# Matrix Swarm (matrixone) one-command installer for keepdevops/matrixone.
#
#   curl -fsSL https://keepdevops.github.io/matrixone/install.sh | bash
#   curl -fsSL https://keepdevops.github.io/matrixone/install.sh | bash -s -- --yes
#
# Detects OS/CPU, reuses PATH tools, installs missing runtime deps (with one
# sudo prompt, or --yes), downloads the platform release, llama-server, one
# small default GGUF, writes config + launcher, then health-checks. Idempotent.
set -euo pipefail

INSTALLER_VERSION="2.1.0"
REPO="${MATRIXONE_REPO:-keepdevops/matrixone}"
GGML_REPO="ggml-org/llama.cpp"
NODE_DIST_BASE="https://nodejs.org/dist"
NODE_DIST_VERSION="v22.24.0"
DEFAULT_MODEL_REPO="bartowski/Llama-3.2-1B-Instruct-GGUF"
DEFAULT_MODEL_FILE="Llama-3.2-1B-Instruct-Q4_K_M.gguf"
DEFAULT_MODEL_SUBDIR="small"
NPM_PKG="@keepdevops/matrix"
BREW_SKIP_NOTED=0

PREFIX="${MATRIXONE_HOME:-${HOME}/.local/share/matrixone}"
BIN_DIR="${MATRIXONE_BIN:-${HOME}/.local/bin}"
TAG=""
ASSUME_YES=0
WITH_MODELS=1
DO_UNINSTALL=0
SHOW_VERSION=0

usage() {
  cat <<EOF
Matrix Swarm (matrixone) installer v${INSTALLER_VERSION}

Usage:
  install.sh [options]

Options:
  --yes, -y          Do not prompt before using sudo for missing packages
  --dir DIR          Install root (default: ~/.local/share/matrixone)
  --tag TAG          Release tag (default: latest)
  --no-models        Do not download the default GGUF
  --uninstall        Remove this install, launcher, and installer-owned config
  --version          Print installer and installed versions
  -h, --help         Show this help
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --yes|-y) ASSUME_YES=1 ;;
    --dir) shift; PREFIX="${1:?--dir needs a directory}" ;;
    --tag) shift; TAG="${1:?--tag needs a tag}" ;;
    --no-models) WITH_MODELS=0 ;;
    --uninstall) DO_UNINSTALL=1 ;;
    --version) SHOW_VERSION=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "[matrixone-install] unknown flag: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

log() { echo "[matrixone-install] $*" >&2; }
warn() { echo "[matrixone-install] WARN: $*" >&2; }
fail() { echo "[matrixone-install] ERROR: $*" >&2; exit 1; }
need_cmd() { command -v "$1" >/dev/null 2>&1 || fail "'$1' is required on PATH"; }

have_sudo() { command -v sudo >/dev/null 2>&1; }

confirm_sudo() {
  local reason="$1"
  if [ "${ASSUME_YES}" -eq 1 ]; then return 0; fi
  if [ ! -t 0 ]; then
    warn "non-interactive and no --yes: not installing (${reason})"
    return 1
  fi
  printf '[matrixone-install] %s\nInstall with sudo / package manager now? [y/N] ' "${reason}"
  read -r ans
  case "${ans}" in y|Y|yes|YES) return 0 ;; *) return 1 ;; esac
}

require_sudo_ok() {
  confirm_sudo "$1" || fail "aborted (install not approved). Re-run with --yes, or install the prerequisite yourself."
}

run_sudo() {
  if [ "$(id -u)" -eq 0 ]; then
    local -a args=()
    while [ $# -gt 0 ]; do
      case "$1" in
        -E) shift ;;
        *) args+=("$1"); shift ;;
      esac
    done
    "${args[@]}"
    return
  fi
  have_sudo || fail "sudo is required to install: $*"
  sudo "$@"
}

OS="$(uname -s)"
ARCH="$(uname -m)"
case "${OS}/${ARCH}" in
  Darwin/arm64) PLAT="darwin-arm64"; GGML_ASSET_SUFFIX="macos-arm64" ;;
  Linux/x86_64) PLAT="linux-x64"; GGML_ASSET_SUFFIX="ubuntu-x64" ;;
  Linux/aarch64|Linux/arm64) PLAT="linux-arm64"; GGML_ASSET_SUFFIX="ubuntu-arm64" ;;
  Darwin/x86_64)
    fail "Intel macOS is not supported. Use Apple Silicon (arm64) or Linux x64/arm64."
    ;;
  *)
    fail "unsupported platform ${OS}/${ARCH}. Supported: macOS arm64, Linux x64, Linux arm64."
    ;;
esac

AUTH_HEADER=()
if [ -n "${GITHUB_TOKEN:-}" ]; then AUTH_HEADER=(-H "Authorization: Bearer ${GITHUB_TOKEN}")
elif [ -n "${GH_TOKEN:-}" ]; then AUTH_HEADER=(-H "Authorization: Bearer ${GH_TOKEN}"); fi

installed_version() {
  if [ -f "${PREFIX}/VERSION" ]; then cat "${PREFIX}/VERSION"; else echo "none"; fi
}

if [ "${SHOW_VERSION}" -eq 1 ]; then
  echo "installer: ${INSTALLER_VERSION}"
  echo "installed: $(installed_version)"
  echo "prefix:    ${PREFIX}"
  echo "platform:  ${PLAT}"
  exit 0
fi

if [ "${DO_UNINSTALL}" -eq 1 ]; then
  log "uninstalling from ${PREFIX}"
  # Stop a health-check / leftover stack if the launcher marker exists.
  if [ -f "${PREFIX}/.matrixone-installer" ]; then
    if [ -x "${BIN_DIR}/matrixone" ]; then
      "${BIN_DIR}/matrixone" stop >/dev/null 2>&1 || true
    fi
    pkill -f "${PREFIX}/bin/coordinator" >/dev/null 2>&1 || true
    pkill -f "${PREFIX}/bin/proxy" >/dev/null 2>&1 || true
  fi
  rm -f "${BIN_DIR}/matrixone"
  rm -rf "${PREFIX}"
  if [ -f "${HOME}/.matrix/run/.matrixone-installer" ]; then
    rm -f "${HOME}/.matrix/run/swarm-config.json" \
          "${HOME}/.matrix/run/.matrixone-installer"
  fi
  log "uninstall complete"
  exit 0
fi

need_cmd curl
need_cmd tar
need_cmd mktemp
need_cmd uname
need_cmd find

# Platforms without a published matrix-* asset yet.
case "${PLAT}" in
  darwin-arm64|linux-arm64)
    fail "${PLAT} release asset is not available yet on https://github.com/${REPO}/releases (need matrix-${PLAT}.tar.gz). linux-x64 is published today."
    ;;
esac

note_brew_skipped() {
  [ "${BREW_SKIP_NOTED}" -eq 1 ] && return 0
  BREW_SKIP_NOTED=1
  local prefix
  prefix="$(command -v brew >/dev/null 2>&1 && brew --prefix 2>/dev/null || echo "(unknown)")"
  log "Homebrew at ${prefix} is not writable by $(id -un). Skipping brew installs; using download fallbacks instead."
}

brew_usable() {
  command -v brew >/dev/null 2>&1 || return 1
  local prefix
  prefix="$(brew --prefix 2>/dev/null)" || return 1
  [ -n "${prefix}" ] || return 1
  if [ -w "${prefix}" ]; then return 0; fi
  note_brew_skipped
  return 1
}

prepend_path() {
  case ":${PATH}:" in
    *":$1:"*) ;;
    *) export PATH="$1:${PATH}" ;;
  esac
}

node_major() {
  command -v node >/dev/null 2>&1 || { echo 0; return; }
  node -p 'parseInt(process.versions.node.split(".")[0],10)' 2>/dev/null || echo 0
}

node_official_arch() {
  case "${PLAT}" in
    darwin-arm64) echo "darwin-arm64" ;;
    linux-x64) echo "linux-x64" ;;
    linux-arm64) echo "linux-arm64" ;;
    *) return 1 ;;
  esac
}

install_node_official_tarball() {
  local arch slug url tmp dest
  arch="$(node_official_arch)" || fail "no official Node tarball mapping for ${PLAT}"
  slug="node-${NODE_DIST_VERSION}-${arch}"
  url="${NODE_DIST_BASE}/${NODE_DIST_VERSION}/${slug}.tar.gz"
  dest="${PREFIX}/tools"
  mkdir -p "${dest}"
  if [ -x "${dest}/${slug}/bin/node" ]; then
    prepend_path "${dest}/${slug}/bin"
    log "node $(node -v) from ${dest}/${slug}"
    return 0
  fi
  log "downloading official Node ${NODE_DIST_VERSION} (${arch})..."
  tmp="$(mktemp -d)"
  curl -fL --retry 3 -o "${tmp}/node.tgz" "${url}" \
    || { rm -rf "${tmp}"; warn "official Node download failed"; return 1; }
  tar -xzf "${tmp}/node.tgz" -C "${dest}"
  rm -rf "${tmp}"
  [ -x "${dest}/${slug}/bin/node" ] || { warn "official Node tarball missing bin/node"; return 1; }
  prepend_path "${dest}/${slug}/bin"
  log "node $(node -v) installed under ${dest}/${slug}"
}

ensure_node() {
  local maj tools_node
  maj="$(node_major)"
  if [ "${maj}" -ge 18 ]; then
    log "node $(node -v) (reusing PATH)"
    return 0
  fi
  tools_node="$(find "${PREFIX}/tools" -maxdepth 3 -type f -path '*/bin/node' 2>/dev/null | head -1 || true)"
  if [ -n "${tools_node}" ] && [ -x "${tools_node}" ]; then
    prepend_path "$(dirname "${tools_node}")"
    maj="$(node_major)"
    if [ "${maj}" -ge 18 ]; then
      log "node $(node -v) (reusing ${PREFIX}/tools)"
      return 0
    fi
  fi

  case "${OS}" in
    Darwin)
      if brew_usable; then
        if confirm_sudo "Node.js >= 18 is missing (found ${maj}). Will run: brew install node"; then
          brew install node || warn "brew install node failed"
        else
          log "brew node install declined; trying official Node tarball"
          install_node_official_tarball || true
        fi
      else
        install_node_official_tarball || true
      fi
      ;;
    Linux)
      if command -v apt-get >/dev/null 2>&1; then
        if confirm_sudo "Node.js >= 18 is missing (found ${maj}). Will install Node via NodeSource 20.x."; then
          curl -fsSL https://deb.nodesource.com/setup_20.x | run_sudo -E bash - \
            || warn "NodeSource setup failed"
          run_sudo apt-get install -y nodejs || warn "apt install nodejs failed"
        else
          log "NodeSource install declined; trying official Node tarball"
          install_node_official_tarball || true
        fi
      else
        install_node_official_tarball || true
      fi
      ;;
  esac
  maj="$(node_major)"
  if [ "${maj}" -lt 18 ]; then
    warn "Node >= 18 still missing after package install; trying the official tarball"
    install_node_official_tarball || true
    maj="$(node_major)"
  fi
  [ "${maj}" -ge 18 ] || fail "Node >= 18 still missing after install (found $(node -v 2>/dev/null || echo none))"
  log "node $(node -v)"
}

ensure_linux_runtime_libs() {
  [ "${OS}" = Linux ] || return 0
  local need=()
  if command -v apt-get >/dev/null 2>&1; then
    dpkg -s libpq5 >/dev/null 2>&1 || need+=(libpq5)
    dpkg -s libprometheus-cpp-core1.0 >/dev/null 2>&1 || need+=(libprometheus-cpp-core1.0)
    # ggml-org llama-server prebuilts need OpenMP at runtime
    dpkg -s libgomp1 >/dev/null 2>&1 || need+=(libgomp1)
    if [ "${#need[@]}" -eq 0 ]; then
      log "linux runtime libs (apt) present"
      return 0
    fi
    if ! confirm_sudo "Missing packages: ${need[*]}"; then
      warn "runtime libs not installed; coordinator or llama-server may fail to load"
      return 0
    fi
    run_sudo apt-get update -qq || warn "apt-get update failed"
    run_sudo apt-get install -y "${need[@]}" || warn "could not install ${need[*]}"
    return 0
  fi
  if command -v dnf >/dev/null 2>&1; then
    # Fedora/RHEL package names differ; best-effort equivalents.
    local dnf_need=()
    rpm -q libpq >/dev/null 2>&1 || dnf_need+=(libpq)
    rpm -q prometheus-cpp >/dev/null 2>&1 || dnf_need+=(prometheus-cpp)
    rpm -q libgomp >/dev/null 2>&1 || dnf_need+=(libgomp)
    if [ "${#dnf_need[@]}" -eq 0 ]; then
      log "linux runtime libs (dnf) present"
      return 0
    fi
    if ! confirm_sudo "Missing packages: ${dnf_need[*]}"; then
      warn "runtime libs not installed; coordinator may fail to load"
      return 0
    fi
    run_sudo dnf install -y "${dnf_need[@]}" || warn "could not install ${dnf_need[*]}"
    return 0
  fi
  warn "not apt/dnf based; install libpq and prometheus-cpp runtime libs yourself if the coordinator fails to load"
}

fetch_json() {
  curl -fsSL "${AUTH_HEADER[@]}" -H "Accept: application/vnd.github+json" \
    -H "X-GitHub-Api-Version: 2022-11-28" "$1"
}

latest_ggml_tag() {
  command -v python3 >/dev/null 2>&1 || fail "python3 is required to pick a ggml-org llama.cpp release"
  fetch_json "https://api.github.com/repos/${GGML_REPO}/releases?per_page=15" | python3 -c '
import json,sys
want=sys.argv[1]
for rel in json.load(sys.stdin):
    for a in rel.get("assets") or []:
        name=a.get("name") or ""
        if name==f"llama-{rel.get("tag_name")}-bin-{want}.tar.gz":
            print(rel["tag_name"]); sys.exit(0)
sys.exit(1)
' "${GGML_ASSET_SUFFIX}"
}

write_llama_wrapper() {
  local dest="$1"
  local real="$2"
  local libdir="${3:-}"
  mkdir -p "$(dirname "${dest}")"
  if [ -n "${libdir}" ]; then
    cat > "${dest}" <<EOF
#!/usr/bin/env bash
set -euo pipefail
HERE="${libdir}"
export LD_LIBRARY_PATH="\${HERE}\${LD_LIBRARY_PATH:+:\${LD_LIBRARY_PATH}}"
export DYLD_LIBRARY_PATH="\${HERE}\${DYLD_LIBRARY_PATH:+:\${DYLD_LIBRARY_PATH}}"
exec "${real}" "\$@"
EOF
  else
    cat > "${dest}" <<EOF
#!/usr/bin/env bash
set -euo pipefail
exec "${real}" "\$@"
EOF
  fi
  chmod +x "${dest}"
  printf '%s\n' "${dest}" > "${PREFIX}/llama/LLAMA_SERVER"
}

install_llama_from_ggml() {
  local tag asset url tmp found dest
  dest="${PREFIX}/llama/llama-server"
  tag="$(latest_ggml_tag)" || { warn "could not find ggml-org/llama.cpp release with llama-*-bin-${GGML_ASSET_SUFFIX}.tar.gz"; return 1; }
  asset="llama-${tag}-bin-${GGML_ASSET_SUFFIX}.tar.gz"
  url="https://github.com/${GGML_REPO}/releases/download/${tag}/${asset}"
  log "downloading ${asset}..."
  tmp="$(mktemp -d)"
  if ! curl -fL --retry 3 -o "${tmp}/${asset}" "${url}"; then
    rm -rf "${tmp}"
    warn "ggml llama-server download failed"
    return 1
  fi
  tar -xzf "${tmp}/${asset}" -C "${tmp}"
  found="$(find "${tmp}" -type f -name llama-server | head -1 || true)"
  if [ -z "${found}" ]; then
    rm -rf "${tmp}"
    warn "llama-server not inside ${asset}"
    return 1
  fi
  rm -rf "${PREFIX}/llama/pkg"
  mkdir -p "${PREFIX}/llama/pkg"
  cp -a "$(dirname "${found}")/." "${PREFIX}/llama/pkg/"
  chmod +x "${PREFIX}/llama/pkg/llama-server"
  write_llama_wrapper "${dest}" "${PREFIX}/llama/pkg/llama-server" "${PREFIX}/llama/pkg"
  rm -rf "${tmp}"
  log "llama-server ${tag} (ggml-org prebuild)"
}

ensure_llama_server() {
  mkdir -p "${PREFIX}/llama"
  local dest="${PREFIX}/llama/llama-server"
  local candidate=""

  if [ -x "${dest}" ]; then
    log "llama-server already at ${dest}"
    printf '%s\n' "${dest}" > "${PREFIX}/llama/LLAMA_SERVER"
    return 0
  fi

  if command -v llama-server >/dev/null 2>&1; then
    candidate="$(command -v llama-server)"
  elif [ -x "${HOME}/llama.cpp/build/bin/llama-server" ]; then
    candidate="${HOME}/llama.cpp/build/bin/llama-server"
  fi
  if [ -n "${candidate}" ]; then
    log "using llama-server already present: ${candidate}"
    write_llama_wrapper "${dest}" "${candidate}"
    return 0
  fi

  if [ "${OS}" = Darwin ] && brew_usable; then
    if brew list llama.cpp >/dev/null 2>&1; then
      candidate="$(brew --prefix llama.cpp)/bin/llama-server"
      if [ -x "${candidate}" ]; then
        write_llama_wrapper "${dest}" "${candidate}"
        log "llama-server from Homebrew"
        return 0
      fi
    fi
    if confirm_sudo "llama-server missing. Will run: brew install llama.cpp"; then
      if brew install llama.cpp; then
        candidate="$(brew --prefix llama.cpp)/bin/llama-server"
        write_llama_wrapper "${dest}" "${candidate}"
        log "llama-server from Homebrew"
        return 0
      fi
      warn "brew install llama.cpp failed; falling back to ggml-org prebuild"
    else
      log "brew install declined; falling back to ggml-org prebuild"
    fi
  fi

  if ! install_llama_from_ggml; then
    warn "llama-server was not installed; you can place one on PATH later and re-run"
  fi
}

ensure_model() {
  [ "${WITH_MODELS}" -eq 1 ] || { log "skipping default GGUF (--no-models)"; return 0; }
  local dir="${PREFIX}/models/${DEFAULT_MODEL_SUBDIR}"
  local path="${dir}/${DEFAULT_MODEL_FILE}"
  mkdir -p "${dir}"
  if [ -f "${path}" ] && [ -s "${path}" ]; then
    log "model already present: ${path}"
    printf '%s\n' "${path}"
    return 0
  fi
  local url="https://huggingface.co/${DEFAULT_MODEL_REPO}/resolve/main/${DEFAULT_MODEL_FILE}"
  log "downloading default GGUF ${DEFAULT_MODEL_FILE} (one small starter model)..."
  if ! curl -fL --retry 3 -o "${path}.partial" "${url}"; then
    rm -f "${path}.partial"
    warn "default GGUF download failed; continuing without a bundled model"
    return 0
  fi
  mv "${path}.partial" "${path}"
  log "model saved: ${path}"
  printf '%s\n' "${path}"
}

download_release() {
  local asset="matrix-${PLAT}.tar.gz"
  local base="https://github.com/${REPO}/releases"
  local url rel_tag archive code

  if [ -n "${TAG}" ]; then
    url="${base}/download/${TAG}/${asset}"
    rel_tag="${TAG}"
  else
    code="$(curl -sI -L -o /dev/null -w '%{http_code}' "${base}/latest/download/${asset}" || true)"
    if [ "${code}" != "200" ]; then
      fail "no ${asset} on the latest ${REPO} release yet. See https://github.com/${REPO}/releases"
    fi
    rel_tag="$(curl -fsSLI "${base}/latest" | tr -d '\r' | awk -F'/tag/' 'tolower($0) ~ /^location:/ {print $2; exit}')"
    rel_tag="${rel_tag%%\?*}"
    rel_tag="${rel_tag%/}"
    [ -n "${rel_tag}" ] || rel_tag="latest"
    url="${base}/latest/download/${asset}"
  fi

  if [ -f "${PREFIX}/VERSION" ] && [ "$(cat "${PREFIX}/VERSION")" = "${rel_tag}" ] \
     && [ -x "${PREFIX}/bin/coordinator" ] && [ -x "${PREFIX}/bin/proxy" ]; then
    log "already installed ${rel_tag} at ${PREFIX} (idempotent skip of download)"
    printf '%s\n' "${rel_tag}"
    return 0
  fi

  log "release ${rel_tag} -> ${asset}"
  mkdir -p "${PREFIX}"
  archive="${PREFIX}/${asset}"
  curl -fL --retry 3 -o "${archive}" "${url}" || fail "download failed: ${url}"
  if curl -fsSL -o "${archive}.sha256" "${url}.sha256" 2>/dev/null; then
    log "verifying SHA-256..."
    if command -v sha256sum >/dev/null 2>&1; then
      ( cd "${PREFIX}" && sha256sum -c "$(basename "${archive}.sha256")" ) >&2
    elif command -v shasum >/dev/null 2>&1; then
      ( cd "${PREFIX}" && shasum -a 256 -c "$(basename "${archive}.sha256")" ) >&2
    else
      warn "no sha256sum/shasum; skipping checksum verify"
    fi
  else
    warn "no sidecar .sha256 for ${asset}; continuing without checksum verify"
  fi

  local tmp
  tmp="$(mktemp -d)"
  tar -xzf "${archive}" -C "${tmp}"
  local stage
  stage="$(find "${tmp}" -maxdepth 2 -type d -name "matrix-${PLAT}" | head -1 || true)"
  [ -n "${stage}" ] || fail "archive did not contain matrix-${PLAT}/"
  if [ ! -f "${stage}/bin/proxy" ] || [ ! -f "${stage}/bin/coordinator" ]; then
    fail "archive missing bin/proxy or bin/coordinator"
  fi

  mkdir -p "${PREFIX}/bin" "${PREFIX}/config"
  cp -f "${stage}/bin/proxy" "${stage}/bin/coordinator" "${PREFIX}/bin/"
  chmod +x "${PREFIX}/bin/proxy" "${PREFIX}/bin/coordinator"
  if [ -d "${stage}/config" ]; then
    cp -f "${stage}/config/"*.json "${PREFIX}/config/" 2>/dev/null || true
  fi
  rm -rf "${tmp}"
  printf '%s\n' "${rel_tag}" > "${PREFIX}/VERSION"
  printf '%s\n' "${rel_tag}"
}

ensure_npm_ui_optional() {
  # Optional: stage the published npm package web UI beside the binaries.
  command -v npm >/dev/null 2>&1 || { warn "npm not on PATH; UI package skipped (binaries still installed)"; return 0; }
  local app="${PREFIX}/app"
  if [ -d "${app}/dist/web" ] && [ -f "${app}/package.json" ]; then
    log "npm UI package already staged at ${app}"
    # Refresh binaries into the package tree for the matrix CLI layout.
    mkdir -p "${app}/dist/bin"
    cp -f "${PREFIX}/bin/proxy" "${PREFIX}/bin/coordinator" "${app}/dist/bin/"
    chmod +x "${app}/dist/bin/proxy" "${app}/dist/bin/coordinator"
    return 0
  fi
  log "staging ${NPM_PKG} UI into ${app} (MATRIX_SKIP_POSTINSTALL=1)..."
  local tmp
  tmp="$(mktemp -d)"
  if (
    cd "${tmp}"
    MATRIX_SKIP_POSTINSTALL=1 npm pack "${NPM_PKG}" >/dev/null
  ); then
    local tgz
    tgz="$(find "${tmp}" -maxdepth 1 -name '*.tgz' | head -1 || true)"
    if [ -n "${tgz}" ]; then
      mkdir -p "${app}"
      tar -xzf "${tgz}" -C "${app}" --strip-components=1
      mkdir -p "${app}/dist/bin"
      cp -f "${PREFIX}/bin/proxy" "${PREFIX}/bin/coordinator" "${app}/dist/bin/"
      chmod +x "${app}/dist/bin/proxy" "${app}/dist/bin/coordinator"
      log "npm UI staged"
    else
      warn "npm pack produced no tarball; continuing without UI package"
    fi
  else
    warn "npm pack ${NPM_PKG} failed; continuing without UI package"
  fi
  rm -rf "${tmp}"
}

write_starter_config() {
  local model_path="${1:-}"
  local src="${PREFIX}/config/default.json"
  local out="${PREFIX}/config/starter.json"
  mkdir -p "${PREFIX}/config"
  if [ ! -f "${src}" ]; then
    warn "missing ${src}; writing a minimal starter config"
    cat > "${out}" <<EOF
{
  "agents": [
    {
      "name": "architect",
      "engine": "llama",
      "model": "${model_path}",
      "port": 8081,
      "system_prompt": "You are a helpful software architect."
    }
  ]
}
EOF
  else
    command -v python3 >/dev/null 2>&1 || fail "python3 is required to rewrite starter config"
    python3 - "${src}" "${out}" "${model_path}" <<'PY'
import json, sys
src, out, model = sys.argv[1:4]
doc = json.load(open(src, encoding="utf-8"))
agents = doc.get("agents") or []
for a in agents:
    if isinstance(a, dict):
        if model:
            a["model"] = model
        a["engine"] = "llama"
doc["agents"] = agents
with open(out, "w", encoding="utf-8") as fh:
    json.dump(doc, fh, indent=2)
    fh.write("\n")
PY
  fi
  mkdir -p "${HOME}/.matrix/run"
  cp -f "${out}" "${HOME}/.matrix/run/swarm-config.json"
  cp -f "${out}" "${PREFIX}/bin/swarm-config.json"
  printf 'installer %s\n' "${INSTALLER_VERSION}" > "${HOME}/.matrix/run/.matrixone-installer"
  printf 'installer %s\n' "${INSTALLER_VERSION}" > "${PREFIX}/.matrixone-installer"
  if [ -n "${model_path}" ]; then
    log "starter roster: agents use ${model_path}"
  else
    log "starter roster written (no bundled model path)"
  fi
}

write_env_and_launcher() {
  mkdir -p "${PREFIX}" "${BIN_DIR}"
  local llama_bin node_bin_dir
  llama_bin="${PREFIX}/llama/llama-server"
  if [ -f "${PREFIX}/llama/LLAMA_SERVER" ]; then
    llama_bin="$(cat "${PREFIX}/llama/LLAMA_SERVER")"
  fi
  node_bin_dir=""
  if [ -d "${PREFIX}/tools" ]; then
    node_bin_dir="$(find "${PREFIX}/tools" -maxdepth 2 -type d -name bin 2>/dev/null | head -1 || true)"
  fi
  cat > "${PREFIX}/env.sh" <<EOF
# Generated by matrixone install.sh. Safe to re-run the installer to refresh.
export MATRIX_MODEL_DIR="${PREFIX}/models"
export MATRIX_LLAMA_SERVER="${llama_bin}"
export MATRIX_BIND_HOST="\${MATRIX_BIND_HOST:-127.0.0.1}"
export MATRIX_PROXY_PORT="\${MATRIX_PROXY_PORT:-3002}"
export MATRIX_COORDINATOR_PORT="\${MATRIX_COORDINATOR_PORT:-8000}"
export MATRIX_UI_PORT="\${MATRIX_UI_PORT:-3000}"
if [ -d "${PREFIX}/llama/pkg" ]; then
  export LD_LIBRARY_PATH="${PREFIX}/llama/pkg\${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}"
  export DYLD_LIBRARY_PATH="${PREFIX}/llama/pkg\${DYLD_LIBRARY_PATH:+:\$DYLD_LIBRARY_PATH}"
fi
EOF
  if [ -n "${node_bin_dir}" ]; then
    cat >> "${PREFIX}/env.sh" <<EOF
case ":\${PATH}:" in
  *":${node_bin_dir}:"*) ;;
  *) export PATH="${node_bin_dir}:\${PATH}" ;;
esac
EOF
  fi

  cat > "${BIN_DIR}/matrixone" <<EOF
#!/usr/bin/env bash
set -euo pipefail
PREFIX="${PREFIX}"
# shellcheck disable=SC1091
. "\${PREFIX}/env.sh"

cmd="\${1:-start}"
case "\${cmd}" in
  stop)
    pkill -f "\${PREFIX}/bin/coordinator" >/dev/null 2>&1 || true
    pkill -f "\${PREFIX}/bin/proxy" >/dev/null 2>&1 || true
    echo "[matrixone] stopped"
    exit 0
    ;;
  start|"")
    ;;
  *)
    echo "usage: matrixone [start|stop]" >&2
    exit 2
    ;;
esac

mkdir -p "\${PREFIX}/run/logs" "\${HOME}/.matrix/run"
cp -f "\${PREFIX}/config/starter.json" "\${PREFIX}/run/swarm-config.json"
cp -f "\${PREFIX}/config/starter.json" "\${HOME}/.matrix/run/swarm-config.json"

# Prefer the npm-staged matrix CLI when present (includes React UI).
if [ -f "\${PREFIX}/app/bin/matrix.mjs" ] && command -v node >/dev/null 2>&1; then
  cd "\${PREFIX}/app"
  exec node "\${PREFIX}/app/bin/matrix.mjs" --config "\${PREFIX}/config/starter.json"
fi

echo "[matrixone] coordinator: http://127.0.0.1:\${MATRIX_COORDINATOR_PORT}"
"\${PREFIX}/bin/coordinator" --config "\${PREFIX}/run/swarm-config.json" \\
  >"\${PREFIX}/run/logs/coordinator.log" 2>&1 &
echo "[matrixone] proxy:       http://127.0.0.1:\${MATRIX_PROXY_PORT}"
"\${PREFIX}/bin/proxy" >"\${PREFIX}/run/logs/proxy.log" 2>&1 &
echo "[matrixone] started (no npm UI package). Logs: \${PREFIX}/run/logs/"
echo "[matrixone] stop with: matrixone stop"
wait
EOF
  chmod +x "${BIN_DIR}/matrixone"
  case ":${PATH}:" in
    *":${BIN_DIR}:"*) ;;
    *)
      warn "add ${BIN_DIR} to PATH to run 'matrixone' from any directory"
      ;;
  esac
  log "launcher: ${BIN_DIR}/matrixone"
}

health_check() {
  # shellcheck disable=SC1091
  . "${PREFIX}/env.sh"
  [ -x "${PREFIX}/bin/coordinator" ] || fail "health: coordinator missing"
  [ -x "${PREFIX}/bin/proxy" ] || fail "health: proxy missing"
  if [ -x "${MATRIX_LLAMA_SERVER}" ]; then
    "${MATRIX_LLAMA_SERVER}" --version >/dev/null 2>&1 \
      || "${MATRIX_LLAMA_SERVER}" -h >/dev/null 2>&1 \
      || warn "health: llama-server did not run (--version/-h)"
  else
    warn "health: llama-server missing; install later or re-run"
  fi

  local logf pid
  logf="$(mktemp)"
  mkdir -p "${PREFIX}/run"
  cp -f "${PREFIX}/config/starter.json" "${PREFIX}/run/swarm-config.json"
  (
    # shellcheck disable=SC1091
    . "${PREFIX}/env.sh"
    cd "${PREFIX}/run"
    "${PREFIX}/bin/coordinator" --config "${PREFIX}/run/swarm-config.json" >"${logf}" 2>&1
  ) &
  pid=$!
  local ok=0 n=0
  while [ "${n}" -lt 40 ]; do
    n=$((n + 1))
    if curl -fsS --max-time 1 "http://127.0.0.1:8000/api/health" >/dev/null 2>&1 \
       || curl -fsS --max-time 1 "http://127.0.0.1:8000/health" >/dev/null 2>&1; then
      ok=1
      break
    fi
    if ! kill -0 "${pid}" 2>/dev/null; then
      break
    fi
    sleep 0.5
  done
  if kill -0 "${pid}" 2>/dev/null; then
    kill -TERM "${pid}" 2>/dev/null || true
    wait "${pid}" 2>/dev/null || true
  fi
  pkill -f "${PREFIX}/bin/coordinator" >/dev/null 2>&1 || true
  if [ "${ok}" -ne 1 ]; then
    warn "health: coordinator did not answer /api/health in time (see ${logf}). Binaries are installed."
    return 0
  fi
  rm -f "${logf}"
  log "health check passed (coordinator answered)"
}

# ── main ─────────────────────────────────────────────────────────────────────
log "platform ${PLAT}"
log "install root ${PREFIX}"
mkdir -p "${PREFIX}"

ensure_node
ensure_linux_runtime_libs
ensure_llama_server

command -v python3 >/dev/null 2>&1 || fail "python3 is required to finish the install (starter config / release parsing)"

REL_TAG="$(download_release)"
log "using release ${REL_TAG}"

MODEL_PATH=""
if [ "${WITH_MODELS}" -eq 1 ]; then
  MODEL_PATH="$(ensure_model || true)"
else
  MODEL_PATH="${PREFIX}/models/${DEFAULT_MODEL_SUBDIR}/${DEFAULT_MODEL_FILE}"
  mkdir -p "$(dirname "${MODEL_PATH}")"
fi

write_starter_config "${MODEL_PATH}"
ensure_npm_ui_optional
write_env_and_launcher
health_check

cat <<EOF

[matrixone-install] done (${REL_TAG}).

  Start:     ${BIN_DIR}/matrixone
         or: . ${PREFIX}/env.sh && ${BIN_DIR}/matrixone
  Stop:      ${BIN_DIR}/matrixone stop
  UI:        http://localhost:3000  (when the npm UI package staged)
  Models:    ${PREFIX}/models
  Uninstall: curl -fsSL https://keepdevops.github.io/matrixone/install.sh | bash -s -- --uninstall

EOF
