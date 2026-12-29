# Builder for a newer Mesa (iris GL ES + anv Vulkan, EGL, GBM) for redroid (Android 14, x86_64).
# redroid's images all ship Mesa 24.0.8, which doesn't know the Arrow Lake iGPU (0x7d51).
# Used by ../build-image.sh. Sources/NDK/output live in /work (volume), not in the image.
FROM docker.io/library/debian:trixie
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates curl unzip xz-utils git pkg-config ninja-build meson \
      python3 python3-mako python3-yaml python3-packaging python3-ply \
      bison flex glslang-tools spirv-tools \
      build-essential clang-19 llvm-19-dev libclang-19-dev libclang-cpp19-dev \
      libclc-19-dev libllvmspirvlib-19-dev llvm-spirv-19 libspirv-cross-c-shared-dev \
      zlib1g-dev libexpat1-dev libdrm-dev libelf-dev \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /work
