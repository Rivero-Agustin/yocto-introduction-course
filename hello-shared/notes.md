# Notes — Cross-Compiled C Application and Shared Library

## Toolchain used
- Host: Ubuntu (WSL2, x86_64)
- Cross-compiler: `aarch64-linux-gnu-gcc` (`gcc-aarch64-linux-gnu`Ubuntu package)
- Version: aarch64-linux-gnu-gcc (Ubuntu 13.3.0-6ubuntu2~24.04.1) 13.3.0

## Build command
```bash
export CROSS_COMPILE=aarch64-linux-gnu-
make clean && make
```

## Runtime dynamic loader choice
I used -Wl,-rpath,'$$ORIGIN' in the Makefile instead of LD_LIBRARY_PATH.

Linking with -L. -lmessage only resolves symbols at build time and adds libmessage.so as a NEEDED entry in hello. Setting RUNPATH to $ORIGIN tells the dynamic loader on the target to search for libmessage.so in the same directory as the executable. That way both files can be copied to any folder on an ARM64 board and run directly with ./hello, without hardcoding host paths or setting environment variables manually.

## Checkpoint questions

### Position-independent code (-fPIC)
-fPIC compiles code that does not depend on being loaded at a fixed memory address. Shared libraries need this so the OS can map libmessage.so at any virtual address and share its memory pages across multiple processes.

### Why compiling on x86_64 does not mean it runs on x86_64
Cross-compilation generates AArch64 (ARM64) machine instructions and links against ARM64 libraries. An x86_64 Linux PC has a different CPU instruction set and cannot execute ARM64 binaries natively.

### Dynamic linkage inspection (readelf)
1. NEEDED entry in hello: libmessage.so (plus libc.so.6).
2. print_message symbol: Undefined (UND) in hello, and defined in libmessage.so.
3. C output routine library: libc.so.6 provides the output function (puts).
4. How the runtime dynamic loader finds `libmessage.so` on another machine: `readelf -d hello` shows `RUNPATH` set to `[$ORIGIN]`.

### Problems solved
The Makefile template defaults CROSS_COMPILE to aarch64-linux- (Bootlin). Since I used the Ubuntu cross-toolchain, I exported CROSS_COMPILE=aarch64-linux-gnu- before running make so it picks up the installed compiler and readelf.

### Optional target run
Skipped (no ARM64 hardware available).
