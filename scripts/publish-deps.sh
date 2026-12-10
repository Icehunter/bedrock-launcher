#!/usr/bin/env bash
# Packages the prebuilt dependency prefixes in .cache/ and uploads them as
# assets of the ci-deps release, so CI cold builds download instead of
# compiling. Run scripts/build-client.sh and scripts/build-gplay.sh first if
# a prefix is missing; they produce what this script packages.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MACOS_MIN="$(cat "$ROOT/scripts/macos-min-version")"
RELEASE="ci-deps"
REPO="Icehunter/bedrock-launcher"

names=(
  "openssl-3.5.9-macos-$MACOS_MIN"
  "protobuf-21.12-macos-$MACOS_MIN"
)

stage="$ROOT/.cache/publish-deps"
rm -rf "$stage"
mkdir -p "$stage"

for name in "${names[@]}"; do
  prefix="$ROOT/.cache/$name"
  case "$name" in
    openssl-*) guards=("lib/libssl.a" "lib/libcrypto.a") ;;
    protobuf-*) guards=("lib/libprotobuf.a" "bin/protoc") ;;
    *) echo "publish-deps: unknown dependency $name" >&2; exit 1 ;;
  esac
  for g in "${guards[@]}"; do
    if [ ! -f "$prefix/$g" ]; then
      echo "publish-deps: $prefix/$g missing; build it first" >&2
      exit 1
    fi
  done
  tar -czf "$stage/$name.tar.gz" -C "$ROOT/.cache" "$name"
  (cd "$stage" && shasum -a 256 "$name.tar.gz" > "$name.tar.gz.sha256")
done

if ! gh release view "$RELEASE" --repo "$REPO" >/dev/null 2>&1; then
  gh release create "$RELEASE" --repo "$REPO" --title "CI dependency bundles" \
    --notes "Prebuilt static dependencies for CI cold builds. Assets are keyed by dependency version and minimum macOS version. scripts/lib-prebuilt.sh restores them into .cache/ before a build falls back to compiling from source."
fi
gh release upload "$RELEASE" "$stage"/*.tar.gz "$stage"/*.sha256 --repo "$REPO" --clobber
echo "publish-deps: uploaded ${#names[@]} bundles to $RELEASE"