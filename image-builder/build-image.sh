#!/bin/bash
# Build the phone image: redroid 14 + Google Play (MindTheGapps) + ARM translation (Houdini) +
# a current Mesa for Intel GPUs. Steps whose result already exists are skipped.
#   ./build-image.sh                       # versions pinned below
#   MESA_VERSION=26.3.4 ./build-image.sh   # newer Mesa: https://archive.mesa3d.org/
set -euo pipefail
cd "$(dirname "$0")"

MESA_VERSION="${MESA_VERSION:-26.3.3}"
BASE="${BASE:-local/redroid:14-gapps-houdini}"
IMAGE="${IMAGE:-$BASE-mesa$MESA_VERSION}"
WORK="${WORK:-$PWD/work}"   # ~5 GB: sources, NDK, build output
SCRIPT_REPO=https://github.com/ayasa520/redroid-script.git
SCRIPT_COMMIT=9b1a3478
BUILDER=local/mesa-android-builder
OUT="$WORK/mesa/out-$MESA_VERSION/vendor"

# 1. redroid + Google Play + Houdini. The host may have no python, so redroid-script runs in a
#    container and only assembles the files; its own `docker build` call is stubbed out.
if ! docker image inspect "$BASE" >/dev/null 2>&1; then
  echo "== building $BASE"
  mkdir -p "$WORK/gapps"
  [ -d "$WORK/gapps/redroid-script" ] || git clone -q "$SCRIPT_REPO" "$WORK/gapps/redroid-script"
  git -C "$WORK/gapps/redroid-script" fetch -q origin
  git -C "$WORK/gapps/redroid-script" checkout -q --force "$SCRIPT_COMMIT"
  docker run --rm -v "$WORK/gapps:/work" -w /work/redroid-script -e XDG_CACHE_HOME=/work/cache \
    python:3.12-slim sh -ec '
      pip install -q --root-user-action=ignore -r requirements.txt
      sed "s/^    subprocess.run(\[args.container.*/    pass/" redroid.py > redroid_nobuild.py
      ! cmp -s redroid.py redroid_nobuild.py || { echo "redroid.py changed: build call not found" >&2; exit 1; }
      python3 redroid_nobuild.py -a 14.0.0 -mtg -i'
  docker pull -q redroid/redroid:14.0.0-latest
  docker build -q -t "$BASE" "$WORK/gapps/redroid-script"
fi

# 2. Mesa (the first build also downloads the ~1 GB Android NDK)
if [ ! -f "$OUT/lib/libvulkan_intel.so" ]; then   # the last library to be installed
  echo "== compiling Mesa $MESA_VERSION"
  mkdir -p "$WORK/mesa"
  docker build -q -t "$BUILDER" -f mesa/Dockerfile mesa
  docker run --rm -e MESA_VERSION="$MESA_VERSION" ${JOBS:+-e JOBS="$JOBS"} \
    -v "$WORK/mesa:/work" -v "$PWD/mesa/build.sh:/build.sh:ro" "$BUILDER" bash /build.sh
  rm -rf "$WORK/mesa/out-$MESA_VERSION"
  mv "$WORK/mesa/out" "$WORK/mesa/out-$MESA_VERSION"
fi

# 3. patch redroid's gralloc and put both on top of the base image
echo "== packaging $IMAGE"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
c=$(docker create "$BASE")
docker cp "$c:/vendor/lib64/hw/gralloc.gbm.so" "$tmp/g64.so"
docker cp "$c:/vendor/lib/hw/gralloc.gbm.so" "$tmp/g32.so"
docker rm "$c" >/dev/null 2>&1 || true   # ZFS sometimes says "busy"; harmless
mesa/patch-gralloc.sh "$tmp/g64.so" "$OUT/lib64/gralloc.gbm.so"
mesa/patch-gralloc.sh "$tmp/g32.so" "$OUT/lib/gralloc.gbm.so"
docker build -q --build-arg BASE="$BASE" -f mesa/Dockerfile.image -t "$IMAGE" "$OUT"
echo "built $IMAGE"
