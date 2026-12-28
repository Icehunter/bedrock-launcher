#!/usr/bin/env bash
# Builds ANGLE's libEGL and libGLESv2 from deps/angle into out/angle/.
# Fetches depot_tools into .cache/ when missing, and ANGLE's third-party code
# with gclient. Targets the macOS version in scripts/macos-min-version. Skips
# the build when the inputs match the stamp in out/angle/.commit.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/deps/angle"
OUT="$ROOT/out/angle"
DEPOT_REV=a03dfbf7f2d1cefa2795d81d59ca4f16c8616a8f
DEPOT="$ROOT/.cache/depot_tools"
COMMIT="$(git -C "$SRC" rev-parse HEAD)"
MACOS_MIN="$(cat "$ROOT/scripts/macos-min-version")"
INPUTS="$(cat "$ROOT/scripts/angle-args.gn" "$ROOT/scripts/build-angle.sh" | shasum -a 256 | cut -d' ' -f1)"
STAMP="$COMMIT macos-$MACOS_MIN $INPUTS"

if [ -f "$OUT/.commit" ] && [ "$(cat "$OUT/.commit")" = "$STAMP" ] \
  && [ -f "$OUT/libEGL.dylib" ] && [ -f "$OUT/libGLESv2.dylib" ]; then
  echo "build-angle: up to date"
  exit 0
fi

# Leave a different existing tools checkout available to its other users.
if [ "$(git -C "$DEPOT" rev-parse HEAD 2>/dev/null || true)" != "$DEPOT_REV" ]; then
  DEPOT="$ROOT/.cache/depot_tools-$DEPOT_REV"
  if [ ! -d "$DEPOT/.git" ]; then
    git init -q "$DEPOT"
    git -C "$DEPOT" remote add origin https://chromium.googlesource.com/chromium/tools/depot_tools.git
  fi
  if [ "$(git -C "$DEPOT" rev-parse HEAD 2>/dev/null || true)" != "$DEPOT_REV" ]; then
    git -C "$DEPOT" fetch --depth 1 origin "$DEPOT_REV"
    git -C "$DEPOT" checkout --detach "$DEPOT_REV"
  fi
fi
export DEPOT_TOOLS_UPDATE=0
if [ ! -f "$DEPOT/python3_bin_reldir.txt" ]; then
  "$DEPOT/ensure_bootstrap"
fi
export PATH="$DEPOT:$PATH"

cd "$SRC"
if [ ! -f .gclient ]; then
  python3 scripts/bootstrap.py
fi
# The Vulkan build has no OpenCL targets. Keep existing custom settings.
if ! grep -q 'checkout_angle_cl_deps' .gclient; then
  sed -i '' -E 's/("custom_vars"[[:space:]]*:[[:space:]]*\{)/\1"checkout_angle_cl_deps": False, /' .gclient
fi
gclient sync -D --no-history
# Siso also writes .ninja_log. Only a Ninja-only directory needs migration.
if [ -f out/mac/.ninja_log ] && [ ! -f out/mac/.siso_deps ]; then
  gn clean out/mac
fi
mkdir -p out/mac
{
  cat "$ROOT/scripts/angle-args.gn"
  echo "mac_deployment_target = \"$MACOS_MIN\""
  echo "mac_min_system_version = \"$MACOS_MIN\""
} >out/mac/args.gn
gn gen out/mac
autoninja -C out/mac libEGL libGLESv2

mkdir -p "$OUT"
for f in libEGL.dylib libGLESv2.dylib; do
  rm -f "$OUT/$f"
  /bin/cp "out/mac/$f" "$OUT/$f"
  # ANGLE builds these with a relative install name; give them a bundle-safe one.
  install_name_tool -id "@rpath/$f" "$OUT/$f"
done
echo "$STAMP" >"$OUT/.commit"
echo "build-angle: built $COMMIT"
