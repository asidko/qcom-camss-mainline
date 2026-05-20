# Build from source

When the prebuilt `qcom-camss.ko` from the release page doesn't match your `uname -r`, rebuild against your tree.

## Requirements

- aarch64 Linux build environment (real host or container)
- Build deps: `build-base`, `bison`, `flex`, `elfutils-dev`, `openssl-dev`, `perl`, `ncurses-dev`, `gawk`, `gmp-dev`, `bc`, `cpio`, `python3`, `findutils`
- ~12 GB RAM, ~6 GB disk
- Your phone's `/proc/config.gz` (so the rebuilt kernel produces vermagic byte-identical to the running one)
- SSH access to the phone

## Recipe — Docker on macOS Apple Silicon

`pmbootstrap` rejects macOS arm64 (`Unsupported machine type 'arm64'`). Build inside an Alpine aarch64 container via OrbStack or Docker Desktop.

Two macOS-specific gotchas:

- **OrbStack VM RAM defaults to 4 GiB.** `docker run --memory=12g` does *not* override the VM size — container OOMs at the VM cap. Raise the VM: `orb config set memory_mib 12288 && orb stop && orb start`. Verify with `docker info | grep -i 'Total Memory'`.
- **Docker `--tmpfs` defaults to `noexec`.** Kernel-tree `scripts/basic/fixdep` is built in the tmpfs and then *executed*; permission denied. Use `--tmpfs /build:size=7g,rw,exec`.

```bash
# Fetch the phone's running .config (sets UTS_RELEASE -> vermagic correctly)
ssh redmi sudo cat /proc/config.gz > ./running-config.gz

# Drive the build inside Alpine aarch64
docker run --rm -it \
  --memory=11g \
  --tmpfs /build:size=8g,rw,exec \
  -v "$PWD":/work \
  alpine:edge sh -c '
    apk add --no-cache build-base bison flex elfutils-dev openssl-dev perl \
        ncurses-dev gawk gmp-dev bc cpio python3 findutils
    cp /work/linux-sm7125-6.14.7.tar.gz /build/
    cd /build && tar -xzf linux-sm7125-6.14.7.tar.gz
    cd linux-sm7125-6.14.7
    zcat /work/running-config.gz > .config
    patch -p1 < /work/patches/0001-media-qcom-camss-Fix-lane_regs_sc7180-for-CSIPHY-v1.patch
    patch -p1 < /work/patches/0002-media-qcom-camss-Add-v1.2.2-common-reg-0x0884-write.patch
    patch -p1 < /work/patches/0003-media-qcom-camss-vfe-clear-output-buf-in-flush_buffers.patch
    make ARCH=arm64 KBUILD_BUILD_VERSION="1-postmarketos-qcom-sm7125" olddefconfig
    # default target = vmlinux + modules; make modules alone fails modpost for =y exports
    time make ARCH=arm64 KBUILD_BUILD_VERSION="1-postmarketos-qcom-sm7125" -j8
    cp drivers/media/platform/qcom/camss/qcom-camss.ko /work/
'

# Verify vermagic matches running kernel
strings ./qcom-camss.ko | grep '^vermagic'
ssh redmi uname -r
```

Wall time on Apple M1 with the gotchas resolved: ~22 minutes for the full build.

The tarball `linux-sm7125-6.14.7.tar.gz` is the pmaports-pinned source:

```
https://github.com/sm7125-mainline/linux/archive/sm7125-6.14.7.tar.gz
sha512: 11c619335ee39c73f7a67d890f3fa1e4b80836e0223bb406f82dec1c81e154384b6093af48ce280e51d4927b14cf0f8f2736cb49ea56fd751981ac6b3c693d37
```

## Recipe — on-device build

The phone has the toolchain already. Slower than M1 but works without a separate host. Same Docker recipe, just done directly with `apk add` and a `git clone` of the kernel source on the phone. Expect ~60-90 minutes wall time. Disk: ~6 GB free in `/home/user/`.

## Why the default target, not just `make modules`

`make modules` alone produces `modules-only.symvers` containing exports from `=m` configs only. Modpost then fails with thousands of `undefined!` errors for `=y` exports (`crypto_unregister_shashes`, `kernel_neon_begin`, etc.). The full default target builds `vmlinux` first, which generates a complete `Module.symvers` that modpost can resolve modules against. Same wall time either way — the modules step is dominant.

## Install the rebuilt `.ko`

```bash
scp qcom-camss.ko redmi:/tmp/qcom-camss.ko.new
ssh redmi 'set -e
KO=/lib/modules/$(uname -r)/kernel/drivers/media/platform/qcom/camss/qcom-camss.ko
sudo cp "$KO" /root/qcom-camss.ko.orig
sudo install -m644 /tmp/qcom-camss.ko.new "$KO"
sudo depmod -a "$(uname -r)"
sudo reboot'
```

After reboot, open Snapshot — preview, capture, record.

## Build tested against

- macOS 26 (Darwin 25), OrbStack, Apple M1
- pmOS edge `linux-postmarketos-qcom-sm7125 6.14.7-r0` on Xiaomi Redmi Note 9 Pro
