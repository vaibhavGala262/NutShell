#!/usr/bin/env bash
#
# NutShell installer
#
#   curl -fsSL https://raw.githubusercontent.com/vaibhavGala262/NutShell/main/install.sh | bash
#
# Options (pass after `bash -s --`, or use the environment variables):
#   -v, --version <tag>   Install a specific release, e.g. v1.0.0   (NUTSHELL_VERSION)
#   -d, --dir <path>      Install directory                         (NUTSHELL_INSTALL_DIR)
#   -h, --help            Show this help
#
# Default install directory: /usr/local/bin when run as root (or if it is
# writable), otherwise ~/.local/bin. This script never calls sudo.
#
# Example:
#   curl -fsSL .../install.sh | bash -s -- --version v1.0.0
#
# All logic lives in main(), which is invoked on the very last line, so a
# partially downloaded script can never execute half-way.

set -euo pipefail

REPO="vaibhavGala262/NutShell"
BINARY="nutshell"

VERSION="${NUTSHELL_VERSION:-latest}"
INSTALL_DIR="${NUTSHELL_INSTALL_DIR:-}"
# Override the download location (mirrors / testing). Must contain the release
# assets and SHA256SUMS directly.
BASE_URL="${NUTSHELL_BASE_URL:-}"

TMP_DIR=""

say() { printf '==> %s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

usage() {
  cat <<'USAGE'
NutShell installer

Usage:
  curl -fsSL https://raw.githubusercontent.com/vaibhavGala262/NutShell/main/install.sh | bash
  curl -fsSL https://raw.githubusercontent.com/vaibhavGala262/NutShell/main/install.sh | bash -s -- [options]

Options:
  -v, --version <tag>   Install a specific release (default: latest)
  -d, --dir <path>      Install directory
                        (default: /usr/local/bin if writable, else ~/.local/bin)
  -h, --help            Show this help

Environment variables: NUTSHELL_VERSION, NUTSHELL_INSTALL_DIR
USAGE
}

cleanup() {
  if [ -n "${TMP_DIR}" ] && [ -d "${TMP_DIR}" ]; then
    rm -rf "${TMP_DIR}"
  fi
}

have() { command -v "$1" >/dev/null 2>&1; }

# download <url> <output-file>
download() {
  if have curl; then
    curl -fsSL --retry 3 --connect-timeout 15 -o "$2" "$1"
  elif have wget; then
    wget -q --tries=3 --timeout=15 -O "$2" "$1"
  else
    die "need either curl or wget to download files"
  fi
}

sha256_of() {
  if have sha256sum; then
    sha256sum "$1" | awk '{print $1}'
  elif have shasum; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    die "need sha256sum or shasum to verify the download"
  fi
}

parse_args() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -v|--version)
        [ "$#" -ge 2 ] || die "$1 needs a value"
        VERSION="$2"
        shift 2
        ;;
      -d|--dir)
        [ "$#" -ge 2 ] || die "$1 needs a value"
        INSTALL_DIR="$2"
        shift 2
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      *)
        die "unknown option: $1 (try --help)"
        ;;
    esac
  done
}

detect_arch() {
  local machine
  machine="$(uname -m)"
  case "${machine}" in
    x86_64|amd64)  echo "x86_64" ;;
    aarch64|arm64) echo "aarch64" ;;
    *) die "unsupported CPU architecture: ${machine} (prebuilt binaries: x86_64, aarch64)" ;;
  esac
}

detect_os() {
  local os
  os="$(uname -s)"
  case "${os}" in
    Linux) ;;
    Darwin)
      die "prebuilt binaries are Linux-only for now. On macOS build from source:
  git clone https://github.com/${REPO}.git && cd NutShell && make release && sudo make install"
      ;;
    *) die "unsupported operating system: ${os}" ;;
  esac
}

resolve_base_url() {
  if [ -n "${BASE_URL}" ]; then
    echo "${BASE_URL%/}"
    return
  fi
  if [ "${VERSION}" = "latest" ]; then
    echo "https://github.com/${REPO}/releases/latest/download"
    return
  fi
  # Accept "1.2.0" as well as "v1.2.0"; reject anything odd in the tag.
  case "${VERSION}" in
    [0-9]*) VERSION="v${VERSION}" ;;
  esac
  case "${VERSION}" in
    *[!A-Za-z0-9._-]*|"") die "invalid version: ${VERSION}" ;;
  esac
  echo "https://github.com/${REPO}/releases/download/${VERSION}"
}

choose_install_dir() {
  if [ -n "${INSTALL_DIR}" ]; then
    return
  fi
  if [ "$(id -u)" -eq 0 ] || [ -w /usr/local/bin ]; then
    INSTALL_DIR="/usr/local/bin"
  else
    [ -n "${HOME:-}" ] || die "HOME is not set; pass --dir <path>"
    INSTALL_DIR="${HOME}/.local/bin"
  fi
}

main() {
  parse_args "$@"
  detect_os

  local arch asset base
  arch="$(detect_arch)"
  asset="${BINARY}-linux-${arch}"
  base="$(resolve_base_url)"

  TMP_DIR="$(mktemp -d)"
  trap cleanup EXIT

  say "Downloading ${asset} (${VERSION})"
  download "${base}/${asset}" "${TMP_DIR}/${asset}" \
    || die "could not download ${base}/${asset}
Check the version exists: https://github.com/${REPO}/releases"

  say "Verifying checksum"
  download "${base}/SHA256SUMS" "${TMP_DIR}/SHA256SUMS" \
    || die "could not download SHA256SUMS; refusing to install an unverified binary"

  local expected actual
  expected="$(awk -v f="${asset}" '($2 == f || $2 == "*" f) { print $1; exit }' "${TMP_DIR}/SHA256SUMS")"
  [ -n "${expected}" ] || die "${asset} is not listed in SHA256SUMS"
  actual="$(sha256_of "${TMP_DIR}/${asset}")"
  if [ "${expected}" != "${actual}" ]; then
    die "checksum mismatch for ${asset}
  expected: ${expected}
  actual:   ${actual}"
  fi

  choose_install_dir
  mkdir -p "${INSTALL_DIR}" 2>/dev/null || true
  if [ ! -d "${INSTALL_DIR}" ] || [ ! -w "${INSTALL_DIR}" ]; then
    die "cannot write to ${INSTALL_DIR}
Re-run as root (e.g. 'curl ... | sudo bash') or choose another folder with --dir <path>"
  fi

  say "Installing to ${INSTALL_DIR}/${BINARY}"
  chmod 0755 "${TMP_DIR}/${asset}"
  # Copy next to the destination, then rename: atomic, and safe even if an
  # old copy of nutshell is currently running.
  cp "${TMP_DIR}/${asset}" "${INSTALL_DIR}/.${BINARY}.tmp.$$"
  mv -f "${INSTALL_DIR}/.${BINARY}.tmp.$$" "${INSTALL_DIR}/${BINARY}"

  say "Installed NutShell (${VERSION}) to ${INSTALL_DIR}/${BINARY}"

  case ":${PATH}:" in
    *":${INSTALL_DIR}:"*) say "Run it with: ${BINARY}" ;;
    *)
      warn "${INSTALL_DIR} is not on your PATH."
      printf '    Add this line to ~/.bashrc (or ~/.zshrc), then restart your terminal:\n'
      printf '      export PATH="%s:$PATH"\n' "${INSTALL_DIR}"
      printf '    Or run it directly: %s/%s\n' "${INSTALL_DIR}" "${BINARY}"
      ;;
  esac
}

main "$@"
