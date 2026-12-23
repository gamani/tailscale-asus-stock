#!/bin/sh
# Builds ts.gz: tailscaled and the tailscale CLI in one small static binary.
# Needs git, gzip and Go (a recent Go downloads the exact version Tailscale asks for).
#
#   ./build.sh [tag]            default: v1.106.7, for ARMv7
#   GOARCH=arm64 ./build.sh     for a 64-bit router
set -e
cd "$(dirname "$0")"
VERSION=${1:-v1.106.7}
SRC=build/tailscale-$VERSION
: "${GOARCH:=arm}"
[ "$GOARCH" = arm ] && : "${GOARM:=7}"
export GOARCH GOARM GOOS=linux CGO_ENABLED=0

mkdir -p build
[ -d "$SRC" ] || git -c advice.detachedHead=false clone -q --depth 1 --branch "$VERSION" https://github.com/tailscale/tailscale.git "$SRC"
( cd "$SRC" && go build -trimpath -buildvcs=false -tags "$(cat ../../tags.txt)" \
    -ldflags "-s -w -X tailscale.com/version.longStamp=${VERSION#v} -X tailscale.com/version.shortStamp=${VERSION#v}" \
    -o ../tailscaled ./cmd/tailscaled )
gzip -9 -n -c build/tailscaled > ts.gz
ls -l build/tailscaled ts.gz
