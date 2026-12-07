#!/usr/bin/env bash
# Cross-compile CLIProxyAPI for bp (Linux, 32-bit ARMv7).
# CGO is off, as in upstream's "no-plugin" builds: no dynamic library plugins,
# but a static binary that needs no C toolchain for ARM.
#   deploy/bp/build.sh [output]      (default: dist/bp/cli-proxy-api)
set -euo pipefail
repo="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$repo"
out="${1:-$repo/dist/bp/cli-proxy-api}"

# Go lives under ~/.local on burst (anything outside /home is lost).
for g in "$HOME"/.local/go*/bin; do [ -x "$g/go" ] && PATH="$g:$PATH"; done
command -v go >/dev/null || { echo "go not found (install it under ~/.local/goX.Y)" >&2; exit 1; }

version="$(git describe --tags --always 2>/dev/null || echo dev)"
commit="$(git rev-parse --short HEAD)"
date="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

# Same model catalog refresh as upstream's release workflow; restored afterwards.
if [ "${REFRESH_MODELS:-1}" = 1 ]; then
  bash .github/scripts/refresh-model-catalogs.sh || echo "warning: model catalog refresh failed, using embedded catalog" >&2
fi

# 32-bit fix: moego (the JSON library) writes Go string headers with the
# length at offset 8, which is only right on 64-bit. On ARMv7 strings decode
# as "" (model catalog "has empty id", no Claude models). Patch a copy of the
# module and build with a temporary modfile, so upstream files stay untouched.
patch_dir="$repo/deploy/bp/patches"
work="$(mktemp -d)"; trap 'rm -rf "$work"; [ "${REFRESH_MODELS:-1}" = 1 ] && git checkout -q -- internal/registry/models || true' EXIT
moego_ver="$(go list -m -f '{{.Version}}' github.com/MoeForge/moego)"
moego_src="$(go mod download -json "github.com/MoeForge/moego@$moego_ver" | sed -n 's/.*"Dir": "\(.*\)",/\1/p')"
cp -r "$moego_src" "$work/moego"; chmod -R u+w "$work/moego"
for p in "$patch_dir"/moego-*.patch; do patch -s -d "$work/moego" -p1 <"$p"; done
cp go.mod "$work/go.mod"; cp go.sum "$work/go.sum"
go mod edit -modfile="$work/go.mod" -replace "github.com/MoeForge/moego=$work/moego"
modflag="-modfile=$work/go.mod"

mkdir -p "$(dirname "$out")"
CGO_ENABLED=0 GOOS=linux GOARCH=arm GOARM=7 go build "$modflag" -trimpath -buildvcs=false \
  -ldflags="-s -w -X main.Version=${version} -X main.Commit=${commit} -X main.BuildDate=${date}" \
  -o "$out" ./cmd/server/
echo "built $out ($version, $(du -h "$out" | cut -f1))"
