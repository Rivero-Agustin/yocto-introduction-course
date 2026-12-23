# Embedded Linux & Yocto course — standard build environment.
#
# Ubuntu 24.04, matching system-setup.md. Contains everything needed for BOTH parts of
# the course: the Yocto build-host dependencies (Part II) and the kernel cross-build
# toolchain (Part I).
#
# Build (defaults work as-is; override to match your host user so files written into a
# bind mount keep your ownership rather than root's):
#
#   docker build -t elc:24.04 .
#   docker build --build-arg username=$(id -un) --build-arg uid=$(id -u) \
#                --build-arg gid=$(id -g) -t elc:24.04 .
#
# Run, with your work directory mounted:
#
#   docker run -it --rm -v "$PWD:/home/dev/work" -w /home/dev/work elc:24.04
#
# Two stages: QEMU is compiled in the first and copied into the second, so the
# course image does not carry ~1 GB of build dependencies it never uses again.

# ===========================================================================
# STAGE 1 — QEMU, built from source.
#
# Why not apt? Because the no-hardware route boots the Pi image with
# `-M raspi4b`, and Ubuntu 24.04 ships QEMU 8.2.2, which does not have that
# machine at all — hw/arm/raspi4b.c first appears in QEMU 9.0.0. There is no
# apt route to a newer one on 24.04: the Ubuntu Cloud Archive pockets
# (dalmatian, epoxy, flamingo) were each checked and all still resolve
# qemu-system-arm to 1:8.2.2+ds-0ubuntu1.18.
#
# Pinned to an exact release and checksummed, for the same reason the capstone
# asks students to pin theirs: "latest" is not a version.
# ===========================================================================
FROM ubuntu:24.04 AS qemu-build

ARG QEMU_VERSION=11.0.3
ARG QEMU_SHA256=da5fcffc32762820568b828ed430a728864d34d50b6d2f30358597760cbb0523

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
        build-essential ca-certificates curl xz-utils \
        ninja-build pkg-config python3 python3-venv \
        libglib2.0-dev libpixman-1-dev libslirp-dev libfdt-dev zlib1g-dev \
    && rm -rf /var/lib/apt/lists/*

RUN curl -fsSL "https://download.qemu.org/qemu-${QEMU_VERSION}.tar.xz" -o /tmp/qemu.tar.xz \
    && echo "${QEMU_SHA256}  /tmp/qemu.tar.xz" | sha256sum -c - \
    && mkdir -p /tmp/qemu-src \
    && tar xf /tmp/qemu.tar.xz -C /tmp/qemu-src --strip-components=1

# Only the aarch64 system emulator: the whole course is arm64, and building the
# full target list costs many minutes for emulators nobody here starts.
# --enable-slirp is not optional — `virt` creates a default user-mode NIC, and
# without slirp QEMU refuses to start with "network backend 'user' is not
# compiled into this binary".
RUN cd /tmp/qemu-src \
    && ./configure \
        --prefix=/usr/local \
        --target-list=aarch64-softmmu \
        --enable-slirp \
        --disable-docs --disable-gtk --disable-sdl --disable-vnc \
        --disable-curses --disable-spice --disable-guest-agent \
    && make -j"$(nproc)" \
    && make install DESTDIR=/qemu-out

# ===========================================================================
# STAGE 2 — the course image itself.
# ===========================================================================
FROM ubuntu:24.04

# Identity of the in-container user. These MUST have literal defaults: a Dockerfile is
# not a shell, so ${USER}/${UID} from your terminal are not visible here and would
# expand to empty strings.
ARG username=dev
ARG uid=1000
ARG gid=1000

ENV DEBIAN_FRONTEND=noninteractive \
    TZ=Etc/UTC

# ---------------------------------------------------------------------------
# 1. Yocto build-host dependencies (Part II)
#    Mirrors the list in the Yocto Project quick-start for Ubuntu.
# ---------------------------------------------------------------------------
RUN apt-get update && apt-get install -y --no-install-recommends \
        build-essential chrpath cpio debianutils diffstat file flex bison gettext gawk \
        gcc g++ gcc-multilib g++-multilib git iputils-ping libacl1 liblz4-tool locales \
        rsync python3 python3-git python3-setuptools python3-jinja2 python3-pexpect \
        python3-pip python3-subunit python3-pyelftools python3-cryptography python3-pil \
        swig socat texinfo unzip wget xz-utils zstd xmlstarlet \
        libssl-dev zlib1g-dev tmux \
    && rm -rf /var/lib/apt/lists/*

# ---------------------------------------------------------------------------
# 2. Linux kernel build dependencies (Part I)
#    bc          — the kernel's own build scripts need it; absent from the base image
#                  and NOT pulled in by build-essential. Its absence shows up as a
#                  confusing failure partway through a kernel build.
#    kmod        — provides depmod, which 'make modules_install' runs to write the
#                  modules.dep index. Without it the install prints one easily-missed
#                  warning and STILL EXITS 0, leaving modules on the card unindexed so
#                  that modprobe cannot find them on the target.
#    libncurses-dev — what menuconfig is drawn with. (Not libncurses5-dev: that is a
#                  transitional package on 24.04.)
#    libelf-dev  — needed by parts of the kernel build that touch ELF.
#    sudo        — the course material uses it, and the base image has no sudo at all
#                  even though the user is added to the sudo group below.
#    curl        — the homework fetches busybox with it, and the capstone's reference
#                  build script uses `curl -fsSL`. wget alone is not enough.
# ---------------------------------------------------------------------------
RUN apt-get update && apt-get install -y --no-install-recommends \
        bc kmod libncurses-dev libelf-dev sudo ca-certificates curl \
    && rm -rf /var/lib/apt/lists/*

# ---------------------------------------------------------------------------
# 3. arm64 cross-compilation toolchain  ->  CROSS_COMPILE=aarch64-linux-gnu-
#    Pinned by the image, so every student is on the same compiler.
# ---------------------------------------------------------------------------
RUN apt-get update && apt-get install -y --no-install-recommends \
        crossbuild-essential-arm64 \
    && rm -rf /var/lib/apt/lists/*

# ---------------------------------------------------------------------------
# 4. QEMU — for students without a Raspberry Pi 4, and for testing in general.
#    Comes from stage 1 above, not from apt: the capstone's no-hardware route
#    needs `-M raspi4b`, which 24.04's QEMU 8.2.2 does not have. See stage 1.
#    Only the shared libraries the built binary links against are installed
#    here; the ~1 GB of build dependencies stay behind in the builder stage.
#    ipxe-qemu is no longer needed either. It existed to supply the option ROM
#    that 'virt' wants for its default virtio-net device ("failed to find
#    romfile efi-virtio.rom"), and Debian/Ubuntu strip those blobs out of their
#    QEMU package. An upstream build ships pc-bios/efi-virtio.rom itself.
# ---------------------------------------------------------------------------
RUN apt-get update && apt-get install -y --no-install-recommends \
        libglib2.0-0t64 libpixman-1-0 libslirp0 libfdt1 \
    && rm -rf /var/lib/apt/lists/*
COPY --from=qemu-build /qemu-out/usr/local /usr/local

# ---------------------------------------------------------------------------
# 5. Disk-image assembly + device trees.
#    The image-assembly mini-guide uses sfdisk/parted to write a partition
#    table into a file, mkfs.vfat for the boot partition and mtools to copy
#    into it. Only truncate, losetup, lsblk and mkfs.ext4 are already present.
#    device-tree-compiler provides dtc, which the device-tree lesson uses to
#    decompile a .dtb and check an override landed. (The kernel tree also
#    builds its own at scripts/dtc/dtc, but the slides call plain `dtc`.)
#    fakeroot lets mkimage.sh build a root-owned ext4, with device nodes, without
#    being root -- which is what keeps the capstone working inside this container.
#    NOTE: losetup needs loop devices, which a default container does not get. The
#    mini-guide teaches loop devices, but mkimage.sh deliberately avoids them, so
#    only the by-hand walkthrough needs:  docker run --privileged -v /dev:/dev ...
# ---------------------------------------------------------------------------
RUN apt-get update && apt-get install -y --no-install-recommends \
        fdisk parted dosfstools mtools u-boot-tools device-tree-compiler fakeroot \
    && rm -rf /var/lib/apt/lists/*

RUN locale-gen en_US.UTF-8
ENV LANG=en_US.UTF-8 \
    LC_ALL=en_US.UTF-8

# ---------------------------------------------------------------------------
# 5. The user.
#    ubuntu:24.04 already ships a user 'ubuntu' at uid 1000, so a plain
#    'useradd -u 1000' fails with "UID 1000 is not unique" — which is the uid most
#    Linux desktop users have. Rename the existing account in that case instead.
# ---------------------------------------------------------------------------
RUN if getent passwd ${uid} >/dev/null; then \
        old_user="$(getent passwd ${uid} | cut -d: -f1)"; \
        old_group="$(getent group ${gid} | cut -d: -f1)"; \
        usermod  -l ${username} -d /home/${username} -m "${old_user}"; \
        [ -n "${old_group}" ] && groupmod -n ${username} "${old_group}" || true; \
    else \
        groupadd -g ${gid} ${username} 2>/dev/null || true; \
        useradd -m -d /home/${username} -s /bin/bash -u ${uid} -g ${gid} ${username}; \
    fi \
    && usermod -s /bin/bash -aG sudo ${username} \
    && echo "${username} ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/${username} \
    && chmod 0440 /etc/sudoers.d/${username}

USER ${username}
WORKDIR /home/${username}
CMD ["/bin/bash"]
