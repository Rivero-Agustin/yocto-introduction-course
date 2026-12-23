# Kernel Modules Homework Notes (QEMU virt / RPi 4 kernel)

## Environment
- Host: Ubuntu 24.04 on WSL2 (x86_64)
- Cross-compiler: `aarch64-linux-gnu-gcc (Ubuntu 13.3.0-6ubuntu2~24.04.2) 13.3.0`
- Kernel tree (`KDIR`): `~/curso-iomico-embedded-linux/kernel-lab/linux` (`rpi-6.18.y`, commit `ca2c39bc467c8206359cc8029119d3a75e642a53`)
- Running kernel: `6.18.70-v8-Rivero-Agustin+` on `qemu-system-aarch64 -M virt` with a BusyBox initramfs (rebuilt with `cpio | gzip` whenever modules change, since stock `bcm2711_defconfig` disables `CONFIG_VIRTIO_BLK` and `CONFIG_NET_9P_VIRTIO`).

---

## Checkpoints 1 & 2 — Provided module (`mismatched.ko`)
- **Inspection (`modinfo provided/mismatched.ko`):**
  - License: `GPL`
  - Author: `Embedded Linux & Yocto Course`
  - Description: `Course sample module`
  - Parameter: `name:who to greet (charp)`
  - vermagic: `6.18.70-v8+ SMP preempt mod_unload modversions aarch64`
- **Where metadata lives:** Inside the `.modinfo` ELF section of the `.ko` relocatable object (`readelf -S provided/mismatched.ko`). That is why `modinfo` reads it directly from the binary without any separate file.
- **Comparison with running board:** Checked with `uname -r` (`6.18.70-v8-Rivero-Agustin+`). The release string in `vermagic` did not match my `LOCALVERSION`, yet `insmod /root/mismatched.ko` **succeeded** and logged `provided: hello, world!` (internal module name is `provided`, not `mismatched`).
- **Why it loaded:** `bcm2711_defconfig` enables `CONFIG_MODVERSIONS=y`. When per-symbol CRCs are present, `same_magic()` ignores the release prefix of `vermagic` and only checks the flags tail (`SMP preempt mod_unload modversions aarch64`) plus the symbol CRCs. Because both kernels share the same 6.18 ABI and flags, the module loaded cleanly.
- **Verification after load:** Confirmed `provided` in `lsmod` with `Used by = 0`, read `world` from `/sys/module/provided/parameters/name`, unloaded with `rmmod provided`, confirmed `provided: goodbye, world!` in `dmesg` and confirmed it disappeared from `lsmod`.

---

## Checkpoint 3 — `hello_agustin` module
- Entry points: `module_init()` (returns `0` on success; non-zero aborts loading and fails `insmod`) and `module_exit()`.
- Output uses `pr_info()` into the kernel ring buffer, read with `dmesg`.
- `MODULE_LICENSE("GPL")` is mandatory to avoid build warnings and tainting the kernel with proprietary/unspecified license (`P`).
- Added `module_param(name, charp, 0644)` with default `"world"` so it is readable under `/sys/module/hello_agustin/parameters/name`.
- Cross-compiled against my kernel tree with `ARCH=arm64`, `CROSS_COMPILE=aarch64-linux-gnu-`, and `KDIR=~/curso-iomico-embedded-linux/kernel-lab/linux`. Verified `file hello_agustin.ko` (ARM aarch64 relocatable) and `modinfo` (`vermagic: 6.18.70-v8-Rivero-Agustin+ ...`).

---

## Checkpoint 4 — Autoload at boot
- Installed into the initramfs tree with `make -C $KDIR M=$PWD INSTALL_MOD_PATH=$ROOTFS modules_install`, then generated `/lib/modules/6.18.70-v8-Rivero-Agustin+/modules.dep` with `depmod -b $ROOTFS 6.18.70-v8-Rivero-Agustin+`.
- **Init system & BusyBox catch:** My initramfs uses a custom `/init` shell script with BusyBox. I created `/etc/modprobe.d/hello_agustin.conf` with `options hello_agustin name=Agustin`, but BusyBox's default `CONFIG_MODPROBE_SMALL` ignores `/etc/modprobe.d/` and loaded the default `"world"`. To fix it, I passed the parameter directly on the `modprobe` call in `/init`: `modprobe hello_agustin name=Agustin`.
- After rebooting without typing any commands (`cp4-autoload.log`), `dmesg` shows `hello_agustin: Hello, Agustin!`, `lsmod` shows `hello_agustin 12288 0 - Live ... (O)`, and `cat /sys/module/hello_agustin/parameters/name` returns `Agustin`.

---

## Checkpoint 5 — Deliberate crash (`crashme`)
- Wrote `crashme.c` using a `static int * volatile null_ptr = NULL;` and writing `*null_ptr = 0xdead;` inside `crash_init()` (`volatile` prevents GCC from optimizing out the UB NULL dereference). Kept it under `/root/crashme.ko` only (never autoloaded).
- **Plain Oops (`cp5-oops.log`):**
  - `insmod /root/crashme.ko` printed `Segmentation fault` and was killed, while the shell stayed alive.
  - **Where it died:** `pc : crash_init+0x30/0xff8 [crashme]` on `Unable to handle kernel NULL pointer dereference at virtual address 0000000000000000`.
  - **How it got there (`Call trace:`, read top to bottom from fault point back to caller):** `crash_init` ← `do_one_initcall` ← `do_init_module` ← `load_module` ← `__do_sys_init_module` ← `__arm64_sys_init_module` ← `invoke_syscall` ← `el0_svc...`. Also `Modules linked in: crashme(O+)` shows the `+` flag, meaning it died while loading.
  - **Tainted field:** During the dump it shows `O` (`OOT_MODULE`, out-of-tree module). Once the Oops handler finishes (`oops_end()`), the kernel also sets flag `D` (`TAINT_DIE`), signaling that the kernel hit an oops and can no longer trust its own memory/lock state.
  - **Resolving `crash_init+0x30/0xff8` to a source line:** Using `scripts/decode_stacktrace.sh` from the kernel tree (or `aarch64-linux-gnu-addr2line` against `crashme.ko` built with debug symbols).
- **Actual panic (`cp5-panic.log`):**
  - Added `oops=panic` to the kernel command line (`-append "console=ttyAMA0 rdinit=/init oops=panic"`, equivalent to `CONFIG_PANIC_ON_OOPS` or `/proc/sys/kernel/panic_on_oops=1`).
  - Loading `crashme.ko` ended in `Kernel panic - not syncing: Oops: Fatal exception` and halted the guest completely.
  - **Production trade-off:** Enabling `panic_on_oops` (paired with a hardware watchdog) is useful on unattended embedded devices so a corrupted kernel reboots cleanly instead of silently corrupting data or hanging with stuck locks. You would leave it off during interactive debugging or on systems where you want a chance to collect logs/diagnostics before rebooting.

---

## Questions

1. **Building a module for my board vs. another board:** I pointed kbuild (`make -C $KDIR M=$PWD modules`) at my already configured and built kernel tree with `ARCH=arm64` and `CROSS_COMPILE=aarch64-linux-gnu-`. For a different board, I would need that board's configured/built kernel tree (`KDIR`), and if its CPU architecture differed, a different `ARCH` and `CROSS_COMPILE` toolchain.
2. **Debugging a `.ko` that refuses to load:** First, run `dmesg | tail` right after `insmod` fails (`insmod` only reports the errno like `Invalid module format`, while `dmesg` logs the actual mismatch). Second, compare `modinfo <file>.ko` (`vermagic`, `depends`) against `uname -r` and a working module on the target (especially to catch silent failures when `modversions` is missing). Third, check `file <file>.ko` to verify architecture/ELF format.
3. **Why modules must match one exact kernel while user-space programs don't:** User-space programs talk to the kernel through a stable syscall ABI that Linux keeps backwards-compatible. Kernel modules link directly against internal kernel functions and data structures (`struct module`, etc.) whose layouts and signatures change freely between kernel versions and `.config` options.
4. **Why a module bug takes down the kernel vs. a user-space segfault:** User-space processes run unprivileged (EL0) in their own isolated virtual address space, so a bad pointer just traps and the kernel kills that process. A module runs in kernel space (EL1) with full privilege and shared memory, so a bug can corrupt kernel structures or hold locks forever. When reviewing driver code, you have to be strict about pointer checks, bounds, error-path cleanup, and locking—there is no safety net.
