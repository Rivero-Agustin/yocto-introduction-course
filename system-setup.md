# Host setup for the Embedded Linux & Yocto course

> **This is the single source of truth for the course build environment.** Every lesson and every
> homework assumes what is described here. If a lesson document disagrees with this file, this file
> wins — tell us and we will fix the lesson.

Practical work is done on an **x86-64 Linux** machine running **Ubuntu 24.04 LTS**. You will need at
least **100 GB** of free storage (Part II — Yocto — is what eats it; Part I needs about 10 GB).

There are two ways to get set up. **The Docker image is the recommended one**, and it is what we
support: it pins the same compiler and the same package versions for everybody, which removes a whole
category of "it works on mine" problems from the homework.

---

## 1. Option A (recommended) — the course Docker image

Everything below is already inside it: the Yocto build-host packages, the kernel build dependencies,
the arm64 cross-toolchain and QEMU.

```bash
# once
git clone <this repo> && cd <this repo>
docker build --build-arg username=$(id -un) \
             --build-arg uid=$(id -u) \
             --build-arg gid=$(id -g) \
             -t elc:24.04 .

# every time — mount your work directory
docker run -it --rm -v "$HOME/elc:/home/$(id -un)/work" \
           -w "/home/$(id -un)/work" elc:24.04
```

Why the `--build-arg` lines: they create the in-container user with **your** uid/gid, so files the
container writes into the mounted directory belong to you on the host instead of to `root`. The build
works without them (you get a `dev` user at uid 1000), but then bind-mounted files may end up with
awkward ownership.

> **Keep your work in the mounted directory.** Anything written elsewhere in the container is lost
> when it exits (`--rm`). Kernel trees are large — mount a host directory with room to spare.

The image is **complete** — you should never need to `apt install` anything inside it. If you do find
something missing, that is a bug in the image; tell us rather than installing it locally, so that the
next person doesn't hit it too.

⚠️ **One exception: loop devices.** Building a partitioned disk image (the Part I wrap-up) uses
`losetup`, and a default container has no loop devices. For that step only:

```bash
docker run -it --rm --privileged -v /dev:/dev \
           -v "$HOME/elc:/home/$(id -un)/work" -w "/home/$(id -un)/work" elc:24.04
```

`--privileged` hands the container real access to your host's devices, so use it only for that step
and prefer the plain `docker run` above the rest of the time.

Docker on Ubuntu:

```bash
sudo apt-get install -y docker.io
sudo usermod -aG docker "$USER"      # then log out and back in
```

---

## 2. Option B — install natively on Ubuntu 24.04

Use this if you would rather not use Docker. It is the same set of packages the image installs.

**Yocto build-host dependencies** (Part II):

```bash
sudo apt-get install -y build-essential chrpath cpio debianutils diffstat file flex bison \
  gettext gawk gcc g++ gcc-multilib g++-multilib git iputils-ping libacl1 liblz4-tool locales \
  rsync python3 python3-git python3-setuptools python3-jinja2 python3-pexpect python3-pip \
  python3-subunit python3-pyelftools python3-cryptography python3-pil swig socat texinfo \
  unzip wget xz-utils zstd xmlstarlet libssl-dev zlib1g-dev tmux
```

**Kernel build dependencies** (Part I) — these are *not* covered by the list above, and every one of
them is needed:

```bash
sudo apt-get install -y bc kmod libncurses-dev libelf-dev
```

| Package | Why |
|---|---|
| `bc` | the kernel's own build scripts use it. Not part of `build-essential` |
| `kmod` | provides **`depmod`**. Without it `make modules_install` prints one easily-missed warning and **still exits 0** — your modules end up on the card unindexed, and `modprobe` cannot find them on the target |
| `libncurses-dev` | what `menuconfig` is drawn with |
| `libelf-dev` | needed by parts of the kernel build that touch ELF |

**QEMU** — needed only if you have no Raspberry Pi 4 and will take the QEMU route.

⚠️ **Ubuntu 24.04's QEMU is too old, and there is no apt route to a newer one.** The Part I capstone
boots the image you build with `-M raspi4b`, and that machine type first appears in **QEMU 9.0**;
24.04 ships **8.2.2**. The Ubuntu Cloud Archive does not help — `dalmatian`, `epoxy` and `flamingo`
were each checked and all still resolve `qemu-system-arm` to `1:8.2.2+ds-0ubuntu1.18`. So on a native
host you have to build it, which is one of the several reasons the Docker image is the recommended
option: **it already contains a QEMU that has `raspi4b`.**

```bash
sudo apt-get install -y build-essential ninja-build pkg-config python3 python3-venv \
                        libglib2.0-dev libpixman-1-dev libslirp-dev libfdt-dev zlib1g-dev \
                        curl xz-utils

curl -fsSLO https://download.qemu.org/qemu-11.0.3.tar.xz
echo "da5fcffc32762820568b828ed430a728864d34d50b6d2f30358597760cbb0523  qemu-11.0.3.tar.xz" \
  | sha256sum -c -
tar xf qemu-11.0.3.tar.xz && cd qemu-11.0.3
./configure --prefix=/usr/local --target-list=aarch64-softmmu --enable-slirp \
            --disable-docs --disable-gtk --disable-sdl --disable-vnc \
            --disable-curses --disable-spice --disable-guest-agent
make -j"$(nproc)" && sudo make install
```

Check it took:

```bash
qemu-system-aarch64 -M help | grep raspi4b     # raspi4b  Raspberry Pi 4B (revision 1.5)
```

> **Why `--enable-slirp`:** the `virt` machine creates a default user-mode NIC, and a QEMU built
> without slirp refuses to start with `network backend 'user' is not compiled into this binary`.
>
> **You no longer need `ipxe-qemu`.** It existed to supply the option ROM `virt` wants for that same
> NIC (`failed to find romfile "efi-virtio.rom"`), because Debian and Ubuntu strip those blobs out of
> their QEMU package. An upstream build ships `pc-bios/efi-virtio.rom` itself.
>
> If you install Ubuntu's `qemu-system-arm` **as well**, mind your `PATH`: `/usr/local/bin` normally
> comes first, so the one you built wins — `qemu-system-aarch64 --version` tells you which you have.

You also need the `en_US.UTF-8` locale enabled:

```bash
locale -a | grep -i en_US.utf8      # if missing: sudo locale-gen en_US.UTF-8
```

---

## 3. Cross-compilation toolchain

The image (and Option B above) installs Ubuntu's arm64 cross-toolchain via
`crossbuild-essential-arm64`, so the prefix used **throughout the course** is:

```bash
export ARCH=arm64
export CROSS_COMPILE=aarch64-linux-gnu-
```

Check it:

```bash
aarch64-linux-gnu-gcc --version      # aarch64-linux-gnu-gcc (Ubuntu 13.3.0-...) 13.3.0
```

> **Using a Bootlin toolchain instead?** The prebuilt toolchains at
> **https://toolchains.bootlin.com/** work fine, but their **prefix is different** —
> `aarch64-linux-` rather than `aarch64-linux-gnu-`. Every command in the lessons and homework uses
> the `aarch64-linux-gnu-` prefix, so you would have to adjust `CROSS_COMPILE` accordingly. If you
> are not sure which you have, ask the shell:
> ```bash
> ls /usr/bin/*aarch64*gcc; ls <toolchain>/bin/*gcc
> ```
> and use everything up to and including the final `-`.

---

## 4. Verify before you start

Run this and expect no `MISSING`:

```bash
for c in aarch64-linux-gnu-gcc make bc bison flex depmod cpio rsync python3 \
         qemu-system-aarch64; do
  printf '%-24s %s\n' "$c" "$(command -v $c || echo MISSING)"
done
for h in /usr/include/ncurses.h /usr/include/openssl/bio.h /usr/include/libelf.h; do
  printf '%-30s %s\n' "$h" "$([ -f "$h" ] && echo ok || echo MISSING)"
done
```

`command -v` is not enough for QEMU — a QEMU that exists but is too old fails only much later, at the
one step you needed it for. Check the machine type itself:

```bash
qemu-system-aarch64 -M help | grep -q raspi4b && echo "raspi4b ok" || echo "raspi4b MISSING"
```

---

## 5. Software sources used in the course

| What | Where |
|---|---|
| U-Boot | https://github.com/u-boot/u-boot.git |
| Raspberry Pi kernel | https://github.com/raspberrypi/linux — the `rpi-6.18.y` branch family |
| Mainline LTS kernel | https://cdn.kernel.org/pub/linux/kernel/v6.x/ |

The Raspberry Pi 4 needs the **downstream** `raspberrypi/linux` tree, not mainline: the board's
`bcm2711_defconfig` only exists there. Clone shallow — a full clone is ~20 years of history:

```bash
git clone --depth=1 --branch rpi-6.18.y https://github.com/raspberrypi/linux.git ~/work/rpi-linux
```

> **Why 6.18.** It is the current **LTS**, and it is also the Raspberry Pi tree's **default branch**,
> so the two agree — the course does not have to teach one kernel version and demo another. Being an
> LTS matters here: a plain stable series is maintained for a couple of months, so a course pinned to
> one goes stale before it has been taught twice.
>
> `rpi-6.18.y` is a **moving branch**. It is fine for following along, but the capstone asks you to
> pin an exact revision — that is the whole point of checkpoint 6. Note the commit you cloned:
> `git -C ~/work/rpi-linux log -1 --format=%H`.

> ⚠️ **Clone it into `~/work`, not your home directory.** In the container `~/work` is the bind mount
> from §1 — the one directory that survives the container exiting. A tree cloned to `~/rpi-linux`
> lives in the container's own filesystem and is gone the moment you close the shell, taking 2 GB of
> download and an hour of build with it. The homework walkthroughs all use `~/work/rpi-linux`, and
> the modules lesson builds against that exact path. Not using the container? `~/work` is then just a
> directory; make it.

That is about **2.0 GB** on disk, and a full `Image modules dtbs` build roughly doubles it. The build
itself is about **120 minutes of CPU time** — divide by your core count for the wall clock (~60 min on
2 cores, ~15 min on 8, ~4 min on 32). Always use `-j$(nproc)`.

---

## 6. "It failed and the error makes no sense"

Missing build dependencies rarely announce themselves. The build fails somewhere unrelated, partway
through. Work down this list before debugging anything else:

| Error mentions | Install |
|---|---|
| `bc: command not found` | `bc` |
| `flex` / `bison` / `yacc` | `flex`, `bison` |
| `openssl/bio.h`, `opensslconf.h` | `libssl-dev` |
| `curses.h`, or `menuconfig` won't open | `libncurses-dev` |
| `elf.h` / `libelf` | `libelf-dev` |
| `'make modules_install' requires depmod` | `kmod` — **and note the build still exits 0**, so scroll back and look for it |
| `aarch64-linux-gnu-gcc: not found` | the cross-toolchain (§3), or you have a different prefix |
| `unsupported machine type: raspi4b` | a distro QEMU older than 9.0 — build QEMU as in §2 |
| `failed to find romfile "efi-virtio.rom"` | `ipxe-qemu`, if you are on Ubuntu's QEMU. A QEMU built from source ships the ROM itself |

Still stuck? Run the build **without** `-j` once. Parallel builds interleave output, so the real error
often scrolls past; a serial build shows you the actual first failure.
