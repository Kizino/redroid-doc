#!/bin/bash
# Build Mesa for redroid (Android 14 / SDK 34, x86_64) with the Android NDK.
# Runs inside the builder image (Dockerfile here); started by ../build-image.sh, which mounts
# the work directory (sources, NDK, output) at /work.
# Output: /work/out/vendor/... (drop-in for redroid's /vendor)
set -euo pipefail

MESA_VERSION="${MESA_VERSION:?set by build-image.sh}"
NDK_VERSION="${NDK_VERSION:-r29}"
SDK="${SDK:-34}"                       # Android 14
JOBS="${JOBS:-$(nproc)}"
SRC=/work/src/mesa-$MESA_VERSION
NDK=/work/ndk/android-ndk-$NDK_VERSION
TOOLS=/work/host-tools-$MESA_VERSION   # must come from the same Mesa sources

# 1. sources + NDK ---------------------------------------------------------------
mkdir -p /work/src /work/ndk
if [ ! -d "$SRC" ]; then
  curl -fL -o /work/src/mesa-$MESA_VERSION.tar.xz https://archive.mesa3d.org/mesa-$MESA_VERSION.tar.xz
  tar -C /work/src -xf /work/src/mesa-$MESA_VERSION.tar.xz
fi
if [ ! -d "$NDK" ]; then
  curl -fL -o /work/ndk/ndk.zip https://dl.google.com/android/repository/android-ndk-$NDK_VERSION-linux.zip
  unzip -q /work/ndk/ndk.zip -d /work/ndk && rm /work/ndk/ndk.zip
fi

# 2. native helper compilers (mesa_clc, vtn_bindgen2): Intel drivers precompile internal
#    shaders with them at build time. Only these tools use LLVM; the Android libs don't.
if [ ! -x "$TOOLS/bin/mesa_clc" ]; then
  rm -rf /work/build-host
  meson setup /work/build-host "$SRC" \
    -Dprefix="$TOOLS" -Dbuildtype=release -Dstrip=true \
    -Dplatforms= -Dgallium-drivers= -Dvulkan-drivers= \
    -Dglx=disabled -Degl=disabled -Dgbm=disabled -Dopengl=false \
    -Dmesa-clc=enabled -Dinstall-mesa-clc=true \
    -Dprecomp-compiler=enabled -Dinstall-precomp-compiler=true
  meson compile -C /work/build-host -j "$JOBS"
  meson install -C /work/build-host
fi
export PATH="$TOOLS/bin:$PATH"

# 3+4. Mesa for Android, once per ABI: 64-bit (vendor/lib64) and 32-bit (vendor/lib).
#      redroid runs some vendor services 32-bit (e.g. media.codec, used for screen video),
#      and they'd otherwise still load the old Mesa 24 and hang on the new iGPU.
ARCHES="${ARCHES:-x86_64 x86}"
TC=$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin
rm -rf /work/out
build_arch() {   # $1 = cpu_family (x86_64|x86), $2 = clang triple prefix, $3 = libdir
  local fam=$1 triple=$2 libdir=$3 cpu=$1
  [ "$fam" = x86 ] && cpu=i686
  cat > /work/android-$fam.cross <<EOC
[binaries]
ar = '$TC/llvm-ar'
c = ['$TC/$triple$SDK-clang']
cpp = ['$TC/$triple$SDK-clang++', '-fno-exceptions', '-fno-unwind-tables', '-fno-asynchronous-unwind-tables', '--start-no-unused-arguments', '-static-libstdc++', '--end-no-unused-arguments']
c_ld = 'lld'
cpp_ld = 'lld'
strip = '$TC/llvm-strip'
pkg-config = ['/usr/bin/false']

[host_machine]
system = 'android'
cpu_family = '$fam'
cpu = '$cpu'
endian = 'little'
EOC
  rm -rf /work/build-android-$fam
  meson setup /work/build-android-$fam "$SRC" --cross-file /work/android-$fam.cross \
    -Dprefix=/vendor -Dlibdir=$libdir -Dbuildtype=release -Dstrip=true \
    -Dplatforms=android -Dplatform-sdk-version="$SDK" \
    -Dandroid-stub=true -Dandroid-libbacktrace=disabled \
    -Dallow-fallback-for=libdrm \
    -Dmesa-clc=system -Dprecomp-compiler=system \
    -Dgallium-drivers=iris -Dvulkan-drivers=intel \
    -Degl=enabled -Dgbm=enabled -Dgles1=enabled -Dgles2=enabled -Dglx=disabled \
    -Degl-lib-suffix=_mesa -Dgles-lib-suffix=_mesa \
    -Dllvm=disabled -Dxmlconfig=disabled -Dexpat=disabled -Dzstd=disabled \
    -Dintel-rt=disabled -Dshader-cache=enabled -Dtools=
  meson compile -C /work/build-android-$fam -j "$JOBS"
  DESTDIR=/work/out meson install -C /work/build-android-$fam
}
for a in $ARCHES; do
  case $a in
    x86_64) build_arch x86_64 x86_64-linux-android lib64 ;;
    x86)    build_arch x86 i686-linux-android lib ;;
  esac
done
echo "=== installed libraries:"
find /work/out/vendor/lib* -name '*.so*' | sort
