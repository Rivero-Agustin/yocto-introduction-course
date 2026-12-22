# Linux Kernel Build Notes (RPi 4 / QEMU virt)

## Source & Build Environment
- Host: Ubuntu 24.04 on WSL2 (x86_64)
- Cross-compiler: `aarch64-linux-gnu-gcc (Ubuntu 13.3.0-6ubuntu2~24.04.2) 13.3.0`
- Kernel tree: Raspberry Pi downstream (`https://github.com/raspberrypi/linux.git`)
- Branch: `rpi-6.18.y` (default branch, since no individual branch/tag was assigned)
- Commit: ca2c39bc467c8206359cc8029119d3a75e642a53

## Checkpoints Summary

**1. Downstream vs. mainline**
Raspberry Pi 4 uses the vendor/downstream tree (`raspberrypi/linux`) rather than mainline because it includes the board-specific BCM2711 drivers, VideoCore/firmware interfaces, device tree overlays, and `bcm2711_defconfig`.

**2. Configuration and personal marker (Checkpoints 2–3)**
Base config: `arch/arm64/configs/bcm2711_defconfig`. Running `make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- bcm2711_defconfig` generates the full `.config` file.
In `make menuconfig`, `CONFIG_LOCALVERSION` (under *General setup*) already contained `-v8`. Since it replaces rather than appends, I changed it to `-v8-Rivero-Agustin` to keep `-v8` intact.
Before compiling, I verified it with `grep CONFIG_LOCALVERSION .config` and `make kernelrelease`, which printed `6.18.70-v8-Rivero-Agustin+`.

**3. Cross-compilation and artifacts (Checkpoint 4)**
Built with `ARCH=arm64` and `CROSS_COMPILE=aarch64-linux-gnu-` using `make -j$(nproc) Image modules dtbs`.
This produces three outputs:
- Kernel image: `arch/arm64/boot/Image`
- Loadable modules: `*.ko` across `drivers/`, `fs/`, `net/`, etc.
- DTBs and overlays: `arch/arm64/boot/dts/broadcom/bcm2711-rpi-4-b.dtb` and `arch/arm64/boot/dts/overlays/*.dtbo`

Confirmed architecture without booting via `file arch/arm64/boot/Image` (`Linux kernel ARM64 boot executable Image, little-endian`).

**4. Card deployment and modules (Checkpoint 5)**
On a physical RPi 4 SD card, the FAT32 boot partition holds `Image`, the `.dtb`, `overlays/`, U-Boot, and firmware (FAT is required because the Pi's GPU/EEPROM firmware only reads FAT during early boot). The ext4 rootfs partition holds `/lib/modules/<release>/`, installed with `make INSTALL_MOD_PATH=<rootfs> modules_install` from the exact same build so version magic matches.
Since I used QEMU, I skipped flashing a physical SD card and tested `modules_install` into a local staging directory (`rootfs-staging`) to verify `kmod`/`depmod` generated `modules.dep`.

**5. Boot on QEMU `virt` (Checkpoint 6)**
Because I do not have a Raspberry Pi 4 on hand, I booted the same `bcm2711_defconfig` `Image` under `qemu-system-aarch64 -M virt` (avoiding `-M raspi4b` since its serial console does not accept interactive input).
To reach userspace without a full rootfs image, I built a statically linked ARM64 BusyBox (`1.36.1`) and packed it into an `initramfs.cpio.gz` passed via `-initrd`, with an `/init` script mounting `/proc`, `/sys`, and `/dev`. On `virt`, the PL011 UART is `console=ttyAMA0`.

```bash
qemu-system-aarch64 \
  -machine virt -cpu cortex-a72 -m 1G -display none \
  -chardev stdio,id=ser0,mux=on,logfile=serial-boot.log,signal=off \
  -serial chardev:ser0 -mon chardev=ser0 \
  -kernel linux/arch/arm64/boot/Image \
  -initrd initramfs.cpio.gz \
  -append "console=ttyAMA0 rdinit=/init"
```

## Stretch Goal (reasoned on paper — QEMU does not emulate UART baud timing)
Dropping the console from 115200 bps to 9600 bps cuts serial throughput by 12x (~11,520 B/s down to ~960 B/s at 8N1). Because early kernel `printk` calls write synchronously to the UART, the CPU stalls waiting for the TX FIFO to drain for every boot line, easily adding 10–20+ seconds to boot time depending on log volume.
On a production device that must keep logs without slowing down boot, I would pass `quiet` (or a lower `loglevel`, e.g. `loglevel=3`) on the kernel command line so messages are still recorded in the in-memory ring buffer (`dmesg`) and persisted by userspace logging (`journald`/syslog) without printing every line over the serial port during boot.

## Problems & Fixes
- Disabled `CONFIG_TC` in BusyBox 1.36.1 before cross-compiling because Ubuntu 24.04 kernel headers removed legacy `CBQ` definitions.

