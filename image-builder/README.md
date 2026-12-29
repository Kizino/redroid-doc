# Build a redroid image with Google Play and a current Mesa

Adds these to the published `redroid/redroid:14.0.0-latest`, without building AOSP:

- Google Play (MindTheGapps) and Houdini (runs ARM apps on x86), via
  [redroid-script](https://github.com/ayasa520/redroid-script)
- Mesa 26.3.3 for Intel GPUs (OpenGL ES `iris`, Vulkan `anv`). The published images ship Mesa 24.0.8,
  which does not know newer GPUs such as Arrow Lake (`8086:7d51`)

## Build

Needs an x86_64 host with Docker and git, and about 5 GB of disk.

```bash
cd image-builder
./build-image.sh                        # -> local/redroid:14-gapps-houdini-mesa26.3.3
MESA_VERSION=<version> ./build-image.sh # another version from https://archive.mesa3d.org/
```

Finished steps are skipped on the next run. `BASE`, `IMAGE`, `WORK` (build directory) and `JOBS`
(compile jobs) can be set the same way.

| Step | File |
| --- | --- |
| 1. Add Google Play and Houdini | `build-image.sh` |
| 2. Compile Mesa with the Android NDK | `mesa/Dockerfile`, `mesa/build.sh` |
| 3. Patch redroid's `gralloc.gbm.so` | `mesa/patch-gralloc.sh` |
| 4. Put Mesa and gralloc on top | `mesa/Dockerfile.image` |

## Run

```bash
docker run -itd --privileged --name redroid14 \
    -v ~/data14:/data \
    -p 127.0.0.1:5555:5555 \
    local/redroid:14-gapps-houdini-mesa26.3.3 \
    androidboot.redroid_gpu_mode=host \
    androidboot.use_memfd=true \
    ro.product.cpu.abilist=x86_64,arm64-v8a,x86,armeabi-v7a,armeabi \
    ro.product.cpu.abilist64=x86_64,arm64-v8a \
    ro.product.cpu.abilist32=x86,armeabi-v7a,armeabi \
    ro.dalvik.vm.isa.arm=x86 \
    ro.dalvik.vm.isa.arm64=x86_64 \
    ro.enable.native.bridge.exec=1 \
    ro.enable.native.bridge.exec64=1 \
    ro.vendor.enable.native.bridge.exec=1 \
    ro.vendor.enable.native.bridge.exec64=1 \
    ro.dalvik.vm.native.bridge=libhoudini.so

# must name your GPU and the new Mesa version
docker exec redroid14 dumpsys SurfaceFlinger | grep GLES
```

## Good to know

- **Build Mesa for 64-bit and 32-bit.** `media.codec`, which encodes the screen for scrcpy, is a 32-bit
  process and hangs on the old Mesa.
- **gralloc must be patched.** It divides by zero (`SIGFPE`) on buffer formats that only a newer Mesa can
  create. The patch changes 2 bytes per file and refuses a file it does not recognise.
- **Black screen**, `Kernel does not support memory pressure events` in logcat: boot the host with `psi=1`.
- **`system_server` restarts in a loop**: `modprobe -a iptable_mangle ip6table_mangle ip6table_raw xt_bpf xt_owner`
- **Play says the device is not certified**: register its Google Services Framework ID at
  <https://www.google.com/android/uncertified>. This is not `settings get secure android_id`. Read it on the
  host, from the `/data` volume:
  ```bash
  sqlite3 ~/data14/data/com.google.android.gsf/databases/gservices.db \
    "select value from main where name='android_id'"
  ```
- **Bluetooth and the Google setup wizard crash at boot.** Harmless; turn them off with
  `docker exec redroid14 pm disable-user --user 0 com.android.bluetooth` (and `com.google.android.setupwizard`).
- **No Magisk on purpose.** With it, `magiskpolicy` crashed at every boot.
- **Android 14 on purpose.** redroid-script has no Houdini for 15, and 16 needs a real `/dev/ashmem`.
