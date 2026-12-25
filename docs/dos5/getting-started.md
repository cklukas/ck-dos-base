---
title: Getting Started with CK-DOS 5.0
description: Build CK-DOS 5.0 from source on Linux, macOS, or Windows, boot release images in QEMU or real hardware, install to FAT16 or FAT32 hard disks, and pick a startup configuration.
---
# Getting Started with CK-DOS 5.0

## 1. Building From Source

`CK-DOS 5.0` requires only a C11 and C++20 host compiler plus CMake (3.21+). No external assemblers, Watcom/MSVC compilers, DOS emulators, or Python scripts are needed:

```sh
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build --config Release --parallel
ctest --test-dir build --build-config Release --output-on-failure

# Build CK-DOS 5.0 (or --os all for both 4.0 and 5.0) into dist/:
./build/ckdist release \
  --os dos5 \
  --repo-root . \
  --tool-dir build \
  --output dist
```

## 2. Release Media (`dist/ckdos-5.00-*`)

Every `ckdist release` build emits five ready-to-use `CK-DOS 5.0` media formats:

| Artifact | Format | Contents |
|---|---|---|
| `ckdos-5.00-floppy-1440k.img` / `disk2.img` | 2×1.44 MB FAT12 floppy set | **Disk 1**: bootable setup & rescue disk (`IO.SYS`, `MSDOS.SYS`, `COMMAND.COM`, `HIMEM.SYS`, `EMM386.EXE`, `CKLFN.COM`, `EDIT.COM`, `HELP.COM`, `INSTALL.BAT`, and all other `DOS/` + `DEV/` utilities); **Disk 2**: `QBASIC.EXE` (CK Basic) and the CK-DOS Shell (`DOSSHELL.COM`, `DOSSHELL.EXE`) |
| `ckdos-5.00-floppy-720k-disk1..3.img` | 3×720 KB FAT12 floppy set | Vintage XT/PS2 3-diskette set: **Disk 1** (Boot + Setup + `HIMEM.SYS` + `EDIT`), **Disk 2** (Utilities, `HELP`, `EMM386.EXE`, `CKLFN.COM`, Drivers), **Disk 3** (`QBASIC.EXE` — CK Basic / Supplemental) |
| `ckdos-5.00-hdd-32m.vhd` | 32 MB Fixed VHD hard disk | Pre-installed bootable `C:` drive with `DOS=HIGH,UMB`, `C:\DOS` (all 65 payloads including `EMM386.EXE`, `CKLFN.COM`, **CK Basic**, **CK Edit**, **CK Help**), and `C:\DEVTOOLS` (16-bit self-hosting SDK + `MLIBCE.LIB`) |
| `ckdos-5.00-boot.iso` | El-Torito ISO-9660 CD-ROM | Bootable CD-ROM image carrying the 1.44 MB boot image plus the full `DOS/`, `DEV/`, and `DEVTOOLS/` trees |
| `ckdos-5.00-files.zip` | Standard ZIP archive | Complete loose file hierarchy for CompactFlash / XT-IDE cards, SD adapters, or host directory mounts |

## 3. Recommended Startup Configuration

Out of the box on 286/386+ machines, a clean `CONFIG.SYS` and `AUTOEXEC.BAT` leaves **635,792 to 638,384 bytes** (620.9–623.4 KB) of conventional RAM free in `CK-DOS/VM` (about 1 KB less in QEMU, whose SeaBIOS keeps a 1 KB EBDA) while keeping `ANSI.SYS` and `DOSKEY` in Upper Memory:

```ini
; C:\CONFIG.SYS
FILES=30
BUFFERS=20
FCBSHIGH=4,0
LASTDRIVEHIGH=E
STACKSHIGH=9,128
DEVICE=C:\DOS\HIMEM.SYS
DOS=HIGH,UMB
DEVICEHIGH=C:\DEV\ANSI.SYS
```

```bat
@ECHO OFF
PATH C:\DOS;C:\DEVTOOLS
PROMPT $P$G
LH C:\DOS\DOSKEY >NUL
REM Uncomment below for 255-character Long Filenames (0 B low RAM in UMB!):
REM LH C:\DOS\CKLFN.COM
VER
```

Want EMS 4.0 gaming memory (`EMM386.EXE`), `VERSION=7.10` FAT32/LFN tools, Windows 3.1 safety, or a vintage 8086 setup? See our plain-English **[Configuration Recipes](configuration-recipes.md)** guide with 7 ready-to-copy templates!

## 4. Installing onto a Blank Hard Disk (FAT16 or FAT32)

1. Boot `ckdos-5.00-floppy-1440k.img` in drive `A:` alongside a target hard disk (including >8.4 GB BIOS LBA disks).
2. If the hard disk has no active partition yet, run `FDISK`, create a Primary DOS Partition, mark it Active, and reboot onto `A:`.
   - Use `FDISK /STATUS` anytime for a non-interactive partition overview, or `FDISK /MBR` to write clean LBA+CHS MBR boot code.
3. Run `INSTALL` at the `A:\>` prompt (for a standard FAT16/auto install), **or** format manually as bootable native FAT32:
   ```dos
   FORMAT C: /S /FS:FAT32 /V:CKDOS500
   ```
   Then copy `A:\DOS\*.*` and `A:\DEV\*.*` to `C:\DOS\` and `C:\DEV\`.
   For CK Basic and the CK-DOS Shell, insert `ckdos-5.00-floppy-1440k-disk2.img` and run `XCOPY A:\DOS\*.* C:\DOS\`.
4. Eject floppy `A:` and boot directly from `C:`.

See **[Disks, FAT32 & Long Filenames](storage-and-lfn.md)** for full details on >2 GB FAT32 volumes, `ckmkimg --fs fat32` host image creation, and `CKLFN.COM`.

## 5. Staging Bare Boot Payloads for Virtual Machine Bundles

Downstream emulators and VM frontends can stage bare `boot/dos4/` and `boot/dos5/` directories directly (including `MSBOOT.BIN`, `MSBOOT32.BIN`, `EMM386.EXE`, and `CKLFN.COM`) without building `.vhd` or `.iso` wrappers:

```sh
./build/ckdist stage-vm --os all --repo-root . --tool-dir build --output vm-stage
```
