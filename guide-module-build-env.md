# Mini-guide — Building out-of-tree modules against *your* kernel

> **Read this before starting the modules homework.** The lesson showed you *what* an out-of-tree
> build looks like. This guide covers the two things around it that no lesson covered and that eat
> everyone's time: **pointing kbuild at the right kernel tree**, and **getting the `.ko` onto the
> board**.
>
> ⚠️ **Why it matters:** a module is not a normal program. It is only valid for **one exact kernel
> build**. Get the tree wrong and everything compiles perfectly — and then refuses to load.
>
> 👉 For **which toolchain to install and where to get sources**, use
> **[`system-setup.md`](../system-setup.md)** — the single source of truth for the whole course, and
> what keeps everyone on the same compiler. Don't substitute whatever your distribution happens to
> ship; small toolchain differences produce confusing, hard-to-compare failures. **If you are using
> the course Docker image from that document, everything below already works inside it** — verified,
> including the QEMU parts.

---

## 1. What `KDIR` must point at

An out-of-tree build is really the **kernel's own build system** compiling your file:

```makefile
obj-m += hello.o

KDIR ?= /lib/modules/$(shell uname -r)/build

all:
	$(MAKE) -C $(KDIR) M=$(PWD) modules
clean:
	$(MAKE) -C $(KDIR) M=$(PWD) clean
```

- `-C $(KDIR)` — *run make inside the kernel tree* (that's where the rules live).
- `M=$(PWD)` — *but build the code in this directory*. **Must be an absolute path.**

So `KDIR` has to be a kernel tree that is **configured and built**, not just unpacked. kbuild needs:

| It needs | Which comes from |
|---|---|
| `.config` + `include/generated/autoconf.h` | `make <board>_defconfig` |
| the host tools in `scripts/` | any build |
| `Module.symvers` (the symbol/CRC table) | a full `make modules` |

**You already have such a tree — the one from the kernel homework.** Use it. That is the whole point:
the module must match the kernel you built and booted.

```bash
export ARCH=arm64
export CROSS_COMPILE=aarch64-linux-gnu-   # the prefix from system-setup.md §3
export KDIR=~/work/rpi-linux                   # your kernel tree from last time

make -C $KDIR M=$PWD modules
```

> **Native vs cross.** On your laptop, `/lib/modules/$(uname -r)/build` is a symlink your distro's
> `linux-headers` package provides — that's the *native* case, and it works fine for experimenting.
> For the Pi it is **wrong**: it would build an x86 module. Set `KDIR`, `ARCH` and `CROSS_COMPILE`
> explicitly.

> **Only have a source tree, not a full build?** `make modules_prepare` gets a tree far enough to
> compile external modules — but it does **not** produce `Module.symvers`, so modpost warns about
> missing symbol versions. Prefer the real, fully built tree.

---

## 2. `vermagic` — the string that decides whether it loads

Every `.ko` is stamped with a **version magic** string:

```text
vermagic: 6.18.44-v8-yourname+ SMP preempt mod_unload modversions aarch64
          └──────── uname -r ────────┘ └──── config-derived flags ────┘
```

Read it before you copy anything to the board:

```bash
modinfo ./hello.ko | grep vermagic     # what the module expects
# on the board:
uname -r                               # what the kernel is
```

### ⚠️ The release half is *not* what decides it

It is tempting to read that string as "this module belongs to exactly this kernel". It isn't —
and the kernel source says so out loud (`kernel/module/version.c`):

```c
/* First part is kernel version, which we ignore if module has crcs. */
int same_magic(const char *amagic, const char *bmagic, bool has_crcs)
{
	if (has_crcs) {
		amagic += strcspn(amagic, " ");     /* skip past the release string */
		bmagic += strcspn(bmagic, " ");
	}
	return strcmp(amagic, bmagic) == 0;
}
```

`bcm2711_defconfig` sets **`CONFIG_MODVERSIONS=y`**, so your modules carry a `__versions` section of
**per-symbol CRCs**, and the kernel therefore compares only the **flags tail** — `SMP preempt
mod_unload modversions aarch64`. The real compatibility check is those CRCs: a checksum of the type
signature of every kernel symbol your module uses.

The practical consequence, which surprises people:

> **A module built against a kernel that differs only in `CONFIG_LOCALVERSION` loads fine.** Your
> marker is *not* what binds the module to your kernel.

That is MODVERSIONS working as designed: it lets a module survive kernel rebuilds that don't change
the ABI it actually uses, and adding your name to the version string is exactly such a rebuild.

### So what does make it refuse?

| What differs | Result | Where the reason appears |
|---|---|---|
| Only `CONFIG_LOCALVERSION` | **loads** | — |
| A different kernel **version** (`struct module` changed size) | refuses | `dmesg`: `.gnu.linkonce.this_module section size must match the kernel's built struct module size at run time` |
| A nearby version where `struct module` is the **same size** | refuses | `dmesg`: `disagrees about version of symbol module_layout` |
| A flag in the tail (`SMP`, `preempt`, `mod_unload`, `modversions`) | refuses | `dmesg`: `version magic '…' should be '…'` |
| A subtler ABI change — a struct the module uses moved | refuses | `dmesg`: `disagrees about version of symbol <name>` |
| The module has **no** `__versions` at all (built with `CONFIG_MODVERSIONS=n`) | refuses | ⚠️ **nothing** — see below |
| Wrong architecture entirely | refuses | `dmesg`: complaint about the ELF header |

They are checked roughly in that order, so the first one that trips is the message you get.

`insmod` itself only ever receives an **errno**, so it can only say `Invalid module format`. Look in
`dmesg` for the reason:

```bash
dmesg | tail -3
```

> ⚠️ **One case is genuinely silent.** If the module has no `__versions` section, the kernel bails out
> through `try_to_force_load()`, which returns `-ENOEXEC` **without logging anything** when
> `CONFIG_MODULE_FORCE_LOAD` is off (the default). `insmod` says `Invalid module format`, `dmesg` says
> nothing at all, and you are left staring at an empty ring buffer. If that happens to you, compare
> `modinfo` output between the module and a known-good one — a missing `modversions` in the vermagic
> tail is the tell.

---

## 3. What the build produces

```text
hello.c        your source
hello.o        compiled object
hello.mod.c    generated by modpost — metadata, vermagic, license
hello.mod.o    compiled metadata
hello.ko       ← the loadable module (object + .modinfo section)
modules.order  build bookkeeping
Module.symvers symbols this directory exports
.*.cmd         hidden dependency/command files
```

`hello.ko` is an ELF **relocatable object** with an extra `.modinfo` section. Confirm what you made:

```bash
file hello.ko                 # ELF 64-bit LSB relocatable, ARM aarch64
modinfo hello.ko              # license, description, author, parm, vermagic, depends
```

---

## 4. Common build failures

| Message | Cause |
|---|---|
| `No rule to make target 'modules'` | `KDIR` isn't a kernel tree (typo, or you pointed at the source *tarball* dir) |
| `/lib/modules/<ver>/build: No such file or directory` | no headers package (native), or you never set `KDIR` (cross) |
| The `.ko` is x86 when you wanted arm64 | `ARCH` / `CROSS_COMPILE` not set — `sudo` also drops them, repeat them on the `sudo` line |
| `modpost: "foo" undefined!` | you called a symbol the kernel doesn't export (or its provider module isn't built alongside) |
| `module license 'unspecified' taints kernel` | `MODULE_LICENSE()` missing |
| `WARNING: modpost: missing MODULE_LICENSE()` at build time | same thing, caught earlier |
| Everything rebuilds every time | you're building in a directory kbuild also uses; keep your module in its **own** directory |

---

## 5. Getting the `.ko` onto the board

Your board runs a minimal system — don't assume you have networking or a package manager. Pick
whichever of these works for you and say which one in your notes.

**a) Mount the SD card on your host** *(always works, needs a power cycle each time)*

```bash
lsblk                                  # find your card — CHECK THIS
sudo mount /dev/sdX2 /mnt/root
sudo cp hello.ko /mnt/root/root/
sync && sudo umount /mnt/root
```

**b) `scp` over the network** *(fastest loop — if the board has an IP)*

```bash
ip addr                                # on the board: do you have an address?
scp hello.ko root@<board-ip>:/root/
```

**c) A USB stick** — plug it into the Pi, `mount /dev/sda1 /mnt`, copy.

**d) Over the serial console** — a last resort, but genuinely useful when nothing else is available:
base64 the file on the host, paste it into the console, decode on the board. Fine for a few kB;
painful beyond that.

```bash
base64 -w0 hello.ko            # host: copy the output
# board:
base64 -d > hello.ko           # paste, then Ctrl-D
```

**e) Running under QEMU instead of a board** — the fastest dev loop of all, and it is why QEMU is a
perfectly good way to do this homework. Two options, and the obvious one needs a config change first:

⚠️ **`bcm2711_defconfig` cannot do 9p/virtfs as shipped.** It builds `CONFIG_NET_9P=m` and
`CONFIG_9P_FS=m` but **not `CONFIG_NET_9P_VIRTIO`** — only the `FD` transport — so `trans=virtio`
has no driver behind it. It also has **no `CONFIG_VIRTIO_BLK` or `CONFIG_VIRTIO_MMIO` at all**, so
you cannot attach a virtio disk either. Enable them in `menuconfig` and rebuild if you want this:

```bash
# host, on the qemu command line:
-virtfs local,path=$PWD,mount_tag=hw,security_model=none
# guest:
mount -t 9p -o trans=virtio hw /mnt
```

**Simplest thing that works with the stock config:** rebuild your **initramfs** with the new `.ko`
in it each time. One line, no guest-side drivers needed, and the boot-time load still works because
your `rcS` / `modules-load.d` runs on every boot:

```bash
cp hello.ko rootfs/root/ && (cd rootfs && find . | cpio -o -H newc | gzip -1) > rootfs.cpio.gz
qemu-system-aarch64 -M virt -cpu cortex-a72 -m 2048 -nographic \
  -kernel ~/work/rpi-linux/arch/arm64/boot/Image -initrd rootfs.cpio.gz \
  -append "console=ttyAMA0 rdinit=/sbin/init"
```

> Note `rdinit=/sbin/init`. The kernel looks for **`/init`** in an initramfs; if your rootfs puts
> init somewhere else you must say so, or you get `VFS: Unable to mount root fs` instead of a boot.

> **Dev loop tip:** the edit→build→load cycle is where you'll spend the hour. Whichever transfer you
> pick, make it a one-line script before you start iterating — you will run it a dozen times.

---

## 6. `/lib/modules/<release>/build` on the target is a broken symlink

After `modules_install`, the board has `/lib/modules/<release>/build` pointing at the path of your
*host's* kernel tree, which doesn't exist on the Pi. That is **normal** for a cross-built system.

The consequence: **you cannot build modules on the board.** Everything gets cross-compiled on the
host and copied over. If a tutorial tells you to `apt install raspberrypi-kernel-headers` and build
natively on the Pi, that tutorial is solving a different problem than yours.

---

## 7. Space and time

- The module build itself is **seconds** — all the cost was in last week's kernel build.
- Keep your kernel tree from the kernel homework. If you deleted it, you need it back **built**
  before anything here works. Budget the rebuild time accordingly.
