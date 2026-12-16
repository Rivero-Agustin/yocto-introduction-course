# U-Boot Build Notes (RPi 4 target / QEMU test)

## Environment
- Host: Ubuntu 24.04 on WSL2 (x86_64)
- Toolchain: `aarch64-linux-gnu-gcc` 13.3.0 (`gcc-aarch64-linux-gnu`)
- U-Boot version: `v2024.10`

## Part 1 — Build & Questions

**Full clone vs. shallow single-branch clone (Task 1.1)**
A full clone downloads the entire Git history and branches, which takes more time and disk space but is needed if you want to inspect history (`git log`, `git bisect`) or switch between versions. A shallow single-branch clone (`--depth 1 --branch v2024.10`) only fetches that specific tag, so it is much faster when you just need to build a known release.

**Board, defconfig, and toolchain (Tasks 1.2–1.3)**
Raspberry Pi 4 is a 64-bit ARM (`arm64` / AArch64) board, so it needs the ARM64 cross-compiler (`CROSS_COMPILE=aarch64-linux-gnu-`, `ARCH=arm64`). From `doc/board/broadcom/raspberrypi.rst`, I used `rpi_4_defconfig` (the unified `rpi_arm64_defconfig` also targets 64-bit Pi boards).

**DTB naming pattern (Task 1.6)**
The pattern is `<soc>-rpi-<model>-<variant>.dtb`. For Raspberry Pi 4 (BCM2711) it is `bcm2711-rpi-4-b.dtb`. For a Raspberry Pi 2 Model B (BCM2836) it would be `bcm2836-rpi-2-b.dtb`.

## Part 2 — Firmware, SD Image, and QEMU Test

**Raspberry Pi 4 firmware blobs (Task 2.2)**
RPi 4 needs `start4.elf`, `fixup4.dat`, and `overlays/disable-bt.dtbo`. It skips `bootcode.bin` because the Pi 4 runs its first boot stage from an onboard SPI EEPROM instead of reading it from the SD card. The `start4.elf` / `fixup4.dat` filenames differ from earlier models (`start.elf` / `fixup.dat`) because the BCM2711 has a different GPU (VideoCore VI instead of VideoCore IV) and requires its own firmware.

**Virtual SD card and QEMU setup (Tasks 2.4–2.6)**
Since I do not have a physical Raspberry Pi 4, I created a 64 MB FAT32 image (`sdcard.img`) with an MS-DOS partition table and copied the RPi 4 boot files (`u-boot.bin`, `bcm2711-rpi-4-b.dtb`, `start4.elf`, `fixup4.dat`, `config.txt`, and `overlays/disable-bt.dtbo`) into it with `mtools`.

QEMU does not emulate the Raspberry Pi VideoCore GPU boot stages (`start4.elf`/`config.txt`), and Ubuntu 24.04 ships QEMU 8.2 (before `raspi4b` support). To verify U-Boot interactively, I built a second out-of-tree config (`qemu_arm64_defconfig`) from the same `v2024.10` source and ran it on QEMU's `virt` machine with `sdcard.img` attached via `virtio`. The serial log and FAT32 partition listing (`ls virtio 0:1`) are in `serial-output.log`.

## Build & Run Commands
```bash
# U-Boot for RPi 4
export ARCH=arm64
export CROSS_COMPILE=aarch64-linux-gnu-
make O=build-rpi4 rpi_4_defconfig
make O=build-rpi4 -j$(nproc)

# U-Boot for QEMU virt
make O=build-qemu qemu_arm64_defconfig
make O=build-qemu -j$(nproc)

# Boot in QEMU and log console output
qemu-system-aarch64 \
  -machine virt -cpu cortex-a57 -m 1G -display none \
  -chardev stdio,id=ser0,mux=on,logfile=serial-output.log,signal=off \
  -serial chardev:ser0 -mon chardev=ser0 \
  -bios u-boot/build-qemu/u-boot.bin \
  -drive if=none,file=sdcard.img,format=raw,id=hd0 \
  -device virtio-blk-device,drive=hd0
```

