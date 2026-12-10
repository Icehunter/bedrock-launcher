#!/usr/bin/env bash
# Shared helper for build-client.sh and build-gplay.sh.
#
# fetch_prebuilt NAME downloads the bundle NAME.tar.gz published in the
# ci-deps release of this repository, verifies it against the .sha256 sidecar
# next to it, and extracts it into .cache/. Returns non-zero when the bundle
# is missing or fails verification, so callers fall back to building from
# source. The helper locates the repository on its own.

fetch_prebuilt() {
  local name="$1"
  local root cache dest tmp want got
  root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  cache="$root/.cache"
  dest="$cache/$name"
  tmp="$cache/.prebuilt-$name"
  local base="https://github.com/Icehunter/bedrock-launcher/releases/download/ci-deps"

  mkdir -p "$cache" "$tmp"
  if ! curl -fsSL -o "$tmp/$name.tar.gz" "$base/$name.tar.gz" \
     || ! curl -fsSL -o "$tmp/$name.tar.gz.sha256" "$base/$name.tar.gz.sha256"; then
    rm -rf "$tmp"
    echo "fetch_prebuilt: no ci-deps bundle for $name; building from source" >&2
    return 1
  fi
  want="$(cut -d' ' -f1 < "$tmp/$name.tar.gz.sha256")"
  got="$(shasum -a 256 "$tmp/$name.tar.gz" | cut -d' ' -f1)"
  if [ "$want" != "$got" ]; then
    echo "fetch_prebuilt: checksum mismatch for $name; building from source" >&2
    rm -rf "$tmp"
    return 1
  fi
  rm -rf "$dest"
  tar -xzf "$tmp/$name.tar.gz" -C "$cache"
  rm -rf "$tmp"
  echo "fetch_prebuilt: restored $name from ci-deps"
}