#!/bin/bash
# Download and unpack all external dependencies needed to build nexus5x-android17.
# Set CLEAN_ZIPS=1 (default in CI) to remove downloaded archives after extraction.
set -euo pipefail

TOP=$(cd "$(dirname "$0")/.." && pwd)
BASE=${BASE:-"$(cd "$TOP/.." && pwd)/nexus5x-linux-6.12-wip"}
CLEAN_ZIPS=${CLEAN_ZIPS:-0}

mkdir -p "$TOP/downloads/linux-firmware" "$TOP/downloads/mesa" \
         "$TOP/downloads/gsi/extracted" "$TOP/downloads/emu/extracted" \
         "$TOP/tools" "$TOP/src" "$HOME/.konan"

# 1. Base kernel/dts/busybox/mkbootimg repository
if [ ! -d "$BASE/.git" ]; then
    echo ">>> Cloning base repository into $BASE"
    git clone --depth 1 https://github.com/kaiwalyakhasnis/nexus5x-linux-6.12-ubuntu-26.04LTS.git "$BASE"
fi

# 2. Linux kernel 6.12.112 + BusyBox 1.36.1
cd "$TOP/downloads"
[ -f linux-6.12.112.tar.xz ] || curl -fLO https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-6.12.112.tar.xz
[ -f busybox-1.36.1.tar.bz2 ] || curl -fLO https://busybox.net/downloads/busybox-1.36.1.tar.bz2

# 3. Linux firmware (GPU A420 microcode + QCA6174 Wi-Fi + regulatory DB)
LF="https://git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git/plain"
RD="https://git.kernel.org/pub/scm/linux/kernel/git/wens/wireless-regdb.git/plain"
for f in firmware-6.bin notice_ath10k_firmware-6.txt; do
    [ -f "linux-firmware/$f" ] || curl -fL -o "linux-firmware/$f" "$LF/ath10k/QCA6174/hw3.0/$f?h=20241210"
done
for f in qcom/a420_pm4.fw qcom/a420_pfp.fw LICENSE.qcom; do
    [ -f "linux-firmware/${f#qcom/}" ] || curl -fL -o "linux-firmware/${f#qcom/}" "$LF/$f?h=20241210"
done
for f in regulatory.db regulatory.db.p7s; do
    [ -f "linux-firmware/$f" ] || curl -fL -o "linux-firmware/$f" "$RD/$f?h=master-2024-10-07"
done

sha256sum -c <<'SUMS'
04d3bad5efa3f9fbe3ba53fd3e25fa9b0585ed227eea8111303b4e08861f979d  linux-firmware/firmware-6.bin
8ce5c6ea0542bf4aac31fc3ae16a39792ad22d0eae4543063fac56fb3380f021  linux-firmware/notice_ath10k_firmware-6.txt
92eec693a0a9ec460be6bb3ff9e22b259b2f906eddd2984dd90654b5ecfa0f18  linux-firmware/regulatory.db
4242d15defb0608b917a2c3cd0dbea21c026a4acc905093e8947dd494c2e26b1  linux-firmware/regulatory.db.p7s
52eced2d9a908651d3f34ad5f68fc5f17d2c46c00b20530bbf1bedd54e5d5512  linux-firmware/a420_pm4.fw
cca23b697d4a08d8146893985f8196960106a936de74d9a60d6e70cca79d46eb  linux-firmware/a420_pfp.fw
be904cd28cb292b80cdb6cf412ab0d9159d431671e987ad433c1f62e0988a9bc  linux-firmware/LICENSE.qcom
SUMS

# 4. Mesa 26.0.3
if [ ! -f "$TOP/downloads/mesa/mesa-26.0.3.tar.xz" ]; then
    echo ">>> Downloading Mesa 26.0.3"
    curl -fL -o "$TOP/downloads/mesa/mesa-26.0.3.tar.xz" https://archive.mesa3d.org/mesa-26.0.3.tar.xz
fi
echo "ddb7443d328e89aa45b4b6b80f077bf937f099daeca8ba48cabe32aab769e134  $TOP/downloads/mesa/mesa-26.0.3.tar.xz" | sha256sum -c

# 5. Android NDK r28c
if [ ! -d "$TOP/tools/android-ndk-r28c" ]; then
    echo ">>> Downloading Android NDK r28c"
    curl -fL -o "$TOP/downloads/android-ndk-r28c-linux.zip" https://dl.google.com/android/repository/android-ndk-r28c-linux.zip
    unzip -q "$TOP/downloads/android-ndk-r28c-linux.zip" -d "$TOP/tools"
    [ "$CLEAN_ZIPS" = "1" ] && rm -f "$TOP/downloads/android-ndk-r28c-linux.zip"
fi

# 6. Kotlin 2.2.21 (compiler + Kotlin/Native)
if [ ! -d "$TOP/tools/kotlinc" ]; then
    echo ">>> Downloading Kotlin compiler 2.2.21"
    curl -fL -o "$TOP/downloads/kotlin-compiler-2.2.21.zip" https://github.com/JetBrains/kotlin/releases/download/v2.2.21/kotlin-compiler-2.2.21.zip
    unzip -q "$TOP/downloads/kotlin-compiler-2.2.21.zip" -d "$TOP/tools"
    [ "$CLEAN_ZIPS" = "1" ] && rm -f "$TOP/downloads/kotlin-compiler-2.2.21.zip"
fi

if [ ! -d "$HOME/.konan/kotlin-native-prebuilt-linux-x86_64-2.2.21" ]; then
    echo ">>> Downloading Kotlin/Native 2.2.21"
    curl -fL -o "$TOP/downloads/kotlin-native-prebuilt-linux-x86_64-2.2.21.tar.gz" https://github.com/JetBrains/kotlin/releases/download/v2.2.21/kotlin-native-prebuilt-linux-x86_64-2.2.21.tar.gz
    tar xzf "$TOP/downloads/kotlin-native-prebuilt-linux-x86_64-2.2.21.tar.gz" -C "$HOME/.konan"
    [ "$CLEAN_ZIPS" = "1" ] && rm -f "$TOP/downloads/kotlin-native-prebuilt-linux-x86_64-2.2.21.tar.gz"
fi

# 7. Python venv for Mesa (meson, ninja, mako, packaging, pyyaml)
if [ ! -x "$TOP/tools/venv/bin/meson" ]; then
    echo ">>> Creating Python venv for Mesa"
    python3 -m venv "$TOP/tools/venv"
    "$TOP/tools/venv/bin/pip" install --quiet --upgrade pip
    "$TOP/tools/venv/bin/pip" install --quiet meson ninja mako packaging pyyaml
fi

# 8. Android 17 GSI (CP3A.260905.010)
if [ ! -f "$TOP/downloads/gsi/extracted/system.img" ]; then
    GSI_ZIP="$TOP/downloads/gsi/aosp_arm64-exp-CP3A.260905.010-16176746-4a869a69.zip"
    if [ ! -f "$GSI_ZIP" ]; then
        echo ">>> Downloading Android 17 GSI (CP3A.260905.010)"
        curl -fL -o "$GSI_ZIP" https://dl.google.com/developers/android/cinnamonbun/images/gsi/aosp_arm64-exp-CP3A.260905.010-16176746-4a869a69.zip
    fi
    echo "4a869a6959a50fee15ff871ce378853ced4485f2aa456eb64dbdbf7a2c0408aa  $GSI_ZIP" | sha256sum -c
    unzip -q -o "$GSI_ZIP" system.img -d "$TOP/downloads/gsi/extracted"
    [ "$CLEAN_ZIPS" = "1" ] && rm -f "$GSI_ZIP"
fi

# 9. Android 17 Emulator arm64-v8a vendor image
if [ ! -f "$TOP/downloads/emu/extracted/arm64-v8a/vendor.img" ]; then
    EMU_ZIP="$TOP/downloads/emu/arm64-v8a-37.0_r06.zip"
    if [ ! -f "$EMU_ZIP" ]; then
        echo ">>> Downloading Android 17 emulator image (arm64-v8a-37.0_r06)"
        curl -fL -o "$EMU_ZIP" https://dl.google.com/android/repository/sys-img/android/arm64-v8a-37.0_r06.zip
    fi
    unzip -q -o "$EMU_ZIP" "arm64-v8a/vendor.img" -d "$TOP/downloads/emu/extracted"
    [ "$CLEAN_ZIPS" = "1" ] && rm -f "$EMU_ZIP"
fi

echo ">>> All sources and tools are ready."
