# `provided.ko` — the module handed out with the modules homework

> **For instructors.** Checkpoints 1 and 2 of the homework, and hand-in deliverable 6, need a
> prebuilt `.ko` that the student did **not** compile. This directory holds the source; the binary
> has to be built once per course run and attached to the assignment.

## It must fail to load — for the *right* reason

The obvious approach — build it against the course kernel but with a different
`CONFIG_LOCALVERSION` — **does not work**. `bcm2711_defconfig` sets `CONFIG_MODVERSIONS=y`, and the
kernel then ignores the release half of `vermagic` outright:

```c
/* kernel/module/version.c — the comment is the kernel's own */
/* First part is kernel version, which we ignore if module has crcs. */
```

Such a module **loads fine**, and checkpoint 2 has nothing to teach. Verified — see
`../homework-test/NOTES.md`.

The other tempting approach — building it with `CONFIG_MODVERSIONS=n` so the full string is
compared — does fail, but **silently**: `try_to_force_load()` returns `-ENOEXEC` without logging,
so `dmesg` is empty and the homework's "always check `dmesg`" lesson backfires.

## So: build it against a different kernel *version*

That gives a real ABI mismatch, and a real message in the ring buffer (measured, 6.1 module on a 6.18
kernel):

```text
module provided: .gnu.linkonce.this_module section size must match the kernel's built
                 struct module size at run time
```

`struct module` changed size between 6.1 and 6.18, and that check comes before the per-symbol CRCs —
so this is what students will actually see. A smaller ABI difference would instead surface as
`disagrees about version of symbol <name>`.

```bash
git clone --depth=1 --branch rpi-6.1.y https://github.com/raspberrypi/linux.git linux-6.1
cd linux-6.1
export ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-
make bcm2711_defconfig
./scripts/config --set-str CONFIG_LOCALVERSION "-v8"
make olddefconfig
make -j$(nproc) modules          # needed for Module.symvers — 'make vmlinux' is not enough
cd ../provided
make KDIR=../linux-6.1
```

Keep the **flags tail** identical to the students' (`SMP preempt mod_unload modversions aarch64`) so
the failure lands on the CRC check rather than on the tail comparison — stock `bcm2711_defconfig` on
6.1 gives exactly that.

⚠️ **Don't hand out a 6.1 branch as anyone's kernel-homework assignment**, or `provided.ko` will load
for that student. The solution covers that case, but it is cleaner to avoid it.
