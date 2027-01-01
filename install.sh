#!/usr/bin/env bash
# Matrix Swarm (matrixone): download the latest (or tagged) platform binary
# tarball from keepdevops/matrixone Releases.
#
# Usage:
#   ./install.sh
#   ./install.sh --tag v2.1.0 --dir ~/apps/matrix
#   curl -fsSL https://raw.githubusercontent.com/keepdevops/matrixone/main/install.sh | bash
set -euo pipefail

REPO="${MATRIXONE_REPO:-keepdevops/matrixone}"
API_BASE="${MATRIXONE_API_BASE:-https://api.github.com}"
INSTALL_DIR="${MATRIXONE_INSTALL_DIR:-${HOME}/.matrix/release}"
TAG=""
SKIP_NPM="${MATRIXONE_SKIP_NPM:-0}"
TMP_DIR=""

cleanup() {
  if [[ -n "${TMP_DIR}" && -d "${TMP_DIR}" ]]; then
    rm -rf "${TMP_DIR}"
  fi
}
trap cleanup EXIT

usage() {
  sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
  cat <<'EOF'

Flags:
  --dir DIR     Extract parent directory (default: ~/.matrix/release)
  --tag TAG     Release tag (default: latest non-draft release)
  --skip-npm    Do not run npm install -g @keepdevops/matrix
  -h, --help    Show this help

Env:
  MATRIXONE_INSTALL_DIR, MATRIXONE_REPO, MATRIXONE_API_BASE, MATRIXONE_SKIP_NPM
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --dir)
      shift
      INSTALL_DIR="${1:?--dir needs a directory}"
      ;;
    --tag)
      shift
      TAG="${1:?--tag needs a tag name}"
      ;;
    --skip-npm) SKIP_NPM=1 ;;
    -h|--help) usage; exit 0 ;;
    *)
      echo "install.sh: unknown flag: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
  shift
done

die() { echo "install.sh: $*" >&2; exit 1; }
log() { echo "install.sh: $*"; }
need_cmd() { command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"; }

need_cmd uname
need_cmd tar
need_cmd mktemp
need_cmd python3
if ! command -v curl >/dev/null 2>&1 && ! command -v wget >/dev/null 2>&1; then
  die "need curl or wget"
fi

OS="$(uname -s | tr '[:upper:]' '[:lower:]')"
ARCH="$(uname -m)"
case "${OS}" in
  linux) OS="linux" ;;
  darwin) OS="darwin" ;;
  *) die "unsupported OS $(uname -s). Need macOS arm64 or Linux x64/arm64." ;;
esac
case "${ARCH}" in
  x86_64|amd64) ARCH="x64" ;;
  aarch64|arm64) ARCH="arm64" ;;
  *) die "unsupported architecture ${ARCH}." ;;
esac
PLATFORM="${OS}-${ARCH}"
case "${PLATFORM}" in
  darwin-arm64|linux-x64|linux-arm64) ;;
  *)
    die "no install mapping for ${PLATFORM}. Supported: darwin-arm64, linux-x64, linux-arm64."
    ;;
esac
log "platform ${PLATFORM}"

ASSET_NAME="matrix-${PLATFORM}.tar.gz"

fetch_release_json() {
  local url
  if [ -n "${TAG}" ]; then
    url="${API_BASE}/repos/${REPO}/releases/tags/${TAG}"
  else
    url="${API_BASE}/repos/${REPO}/releases/latest"
  fi
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL \
      -H "Accept: application/vnd.github+json" \
      -H "X-GitHub-Api-Version: 2022-11-28" \
      "${url}"
  else
    wget -qO- \
      --header="Accept: application/vnd.github+json" \
      --header="X-GitHub-Api-Version: 2022-11-28" \
      "${url}"
  fi
}

download_file() {
  local url="$1" out="$2"
  if command -v curl >/dev/null 2>&1; then
    curl -fL --retry 3 --retry-delay 2 -o "${out}" "${url}"
  else
    wget -O "${out}" "${url}"
  fi
}

TMP_DIR="$(mktemp -d)"
log "querying GitHub Releases for ${REPO}${TAG:+ (tag ${TAG})}..."
RELEASE_JSON_FILE="${TMP_DIR}/release.json"
fetch_release_json > "${RELEASE_JSON_FILE}" || die "could not fetch release metadata from ${REPO}"

PICK="$(
  ASSET_NAME="${ASSET_NAME}" RELEASE_JSON_FILE="${RELEASE_JSON_FILE}" python3 - <<'PY'
import json, os
name = os.environ["ASSET_NAME"]
with open(os.environ["RELEASE_JSON_FILE"], encoding="utf-8") as fh:
    data = json.load(fh)
tag = data.get("tag_name") or ""
assets = data.get("assets") or []
exact = None
for a in assets:
    n = a.get("name") or ""
    url = a.get("browser_download_url") or ""
    if n == name and url:
        exact = (n, url, tag)
        break
if not exact:
    names = ", ".join(sorted((a.get("name") or "") for a in assets)) or "(no assets)"
    print(f"NONE\t{tag}\t{names}")
else:
    n, url, tag = exact
    print(f"OK\t{tag}\t{n}\t{url}")
PY
)"

STATUS="$(printf '%s' "${PICK}" | cut -f1)"
REL_TAG="$(printf '%s' "${PICK}" | cut -f2)"
if [ "${STATUS}" != "OK" ]; then
  FOUND="$(printf '%s' "${PICK}" | cut -f3-)"
  die "no asset named ${ASSET_NAME} on release '${REL_TAG:-unknown}'. Assets: ${FOUND}"
fi
ASSET_URL="$(printf '%s' "${PICK}" | cut -f4)"
log "release ${REL_TAG} → ${ASSET_NAME}"

ARCHIVE="${TMP_DIR}/${ASSET_NAME}"
download_file "${ASSET_URL}" "${ARCHIVE}" || die "download failed: ${ASSET_URL}"

SUM_URL="${ASSET_URL}.sha256"
SUM_FILE="${ARCHIVE}.sha256"
if download_file "${SUM_URL}" "${SUM_FILE}" 2>/dev/null; then
  log "verifying SHA-256..."
  if command -v sha256sum >/dev/null 2>&1; then
    ( cd "${TMP_DIR}" && sha256sum -c "$(basename "${SUM_FILE}")" ) || die "SHA-256 mismatch"
  elif command -v shasum >/dev/null 2>&1; then
    ( cd "${TMP_DIR}" && shasum -a 256 -c "$(basename "${SUM_FILE}")" ) || die "SHA-256 mismatch"
  else
    log "warning: no sha256sum/shasum; skipping checksum verify"
  fi
else
  log "no ${ASSET_NAME}.sha256 beside the asset; skipping checksum verify"
fi

mkdir -p "${INSTALL_DIR}"
INSTALL_DIR="$(cd "${INSTALL_DIR}" && pwd)"
log "extracting into ${INSTALL_DIR}..."
tar -xzf "${ARCHIVE}" -C "${INSTALL_DIR}"

STAGE_DIR="${INSTALL_DIR}/matrix-${PLATFORM}"
[ -d "${STAGE_DIR}" ] || die "archive did not contain matrix-${PLATFORM}/"
[ -f "${STAGE_DIR}/bin/proxy" ] || die "missing ${STAGE_DIR}/bin/proxy"
[ -f "${STAGE_DIR}/bin/coordinator" ] || die "missing ${STAGE_DIR}/bin/coordinator"
chmod +x "${STAGE_DIR}/bin/proxy" "${STAGE_DIR}/bin/coordinator"

if [ "${SKIP_NPM}" != "1" ] && command -v npm >/dev/null 2>&1; then
  log "installing npm package @keepdevops/matrix (MATRIX_SKIP_POSTINSTALL=1)..."
  MATRIX_SKIP_POSTINSTALL=1 npm install -g @keepdevops/matrix \
    || log "warning: npm install failed; binaries are still in ${STAGE_DIR}"
  # Best-effort: copy release binaries into the global package dist/bin if present
  PKG_ROOT="$(npm root -g 2>/dev/null)/@keepdevops/matrix" || true
  if [ -d "${PKG_ROOT}" ]; then
    mkdir -p "${PKG_ROOT}/dist/bin"
    cp -f "${STAGE_DIR}/bin/proxy" "${STAGE_DIR}/bin/coordinator" "${PKG_ROOT}/dist/bin/"
    chmod +x "${PKG_ROOT}/dist/bin/proxy" "${PKG_ROOT}/dist/bin/coordinator"
    log "copied binaries into ${PKG_ROOT}/dist/bin"
  fi
else
  log "skipping npm install"
fi

cat <<EOF
install.sh: done.
  Binaries: ${STAGE_DIR}/bin/{proxy,coordinator}
  Configs:  ${STAGE_DIR}/config/
  CLI:      matrix   (after npm install -g @keepdevops/matrix)
  Site:     https://keepdevops.github.io/matrixone/
EOF
