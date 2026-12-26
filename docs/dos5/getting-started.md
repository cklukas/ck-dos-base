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
| `ckdos-5.00-floppy-1440k.img` / `disk2.img` | 2×1.44 MB FAT12 floppy set | **Disk 1**: bootable setup & rescue disk (`INSTALL.BAT`, `HIMEM.SYS`, `EMM386.EXE`, `CKLFN.COM`, `EDIT`, `HELP`, `SCANDISK`, `UNDELETE`, `UNFORMAT`, `MOVE`, `DELTREE`, `CHOICE` and all other commands and drivers); **Disk 2**: `QBASIC.EXE` (CK Basic) and the CK-DOS Shell (`DOSSHELL.COM`, `DOSSHELL.EXE`) |
| `ckdos-5.00-floppy-720k-disk1..3.img` | 3×720 KB FAT12 floppy set | For XT and PS/2 machines. **Disk 1**: boot, `INSTALL.BAT`, `HIMEM.SYS`, `EDIT`, and what a new hard disk needs (`FDISK`, `FORMAT`, `SYS`, `CHKDSK`, `XCOPY`); **Disk 2**: `HELP`, `EMM386.EXE`, `CKLFN.COM`, `SCANDISK`, `UNDELETE`, `UNFORMAT`, `MOVE`, `DELTREE`, `CHOICE`, `BACKUP`, `RESTORE`, code pages, `COUNTRY.SYS`, `SMARTDRV.SYS`; **Disk 3**: `QBASIC.EXE` (CK Basic) and the CK-DOS Shell |
| `ckdos-5.00-hdd-32m.vhd` | 32 MB Fixed VHD hard disk | Pre-installed bootable `C:` drive with `DOS=HIGH,UMB`, `C:\DOS` (all commands and programs), `C:\DEV` (device drivers, code pages, `COUNTRY.SYS`, `KEYBOARD.SYS`), and `C:\DEVTOOLS` (16-bit self-hosting SDK + `MLIBCE.LIB`) |
| `ckdos-5.00-boot.iso` | El-Torito ISO-9660 CD-ROM | Bootable CD-ROM image carrying the 1.44 MB boot image plus the full `DOS/`, `DEV/`, and `DEVTOOLS/` trees |
| `ckdos-5.00-files.zip` | Standard ZIP archive | Complete loose file hierarchy for CompactFlash / XT-IDE cards, SD adapters, or host directory mounts |

### Where the Files Are After the Installation

This is the state after all disks of the set are copied, see [section 4](#4-installing-onto-a-blank-hard-disk-fat16-or-fat32). `INSTALL` copies only the disk it is on.

| Directory | Contents |
|---|---|
| `C:\` | `IO.SYS`, `MSDOS.SYS` (both hidden), `COMMAND.COM`, `CONFIG.SYS`, `AUTOEXEC.BAT` |
| `C:\DOS` | commands and programs, `HIMEM.SYS`, `EMM386.EXE` |
| `C:\DEV` | `ANSI.SYS`, `RAMDRIVE.SYS`, `SMARTDRV.SYS` and other drivers, `COUNTRY.SYS`, `KEYBOARD.SYS`, code pages (`*.CPI`) |

Lines for `CONFIG.SYS` in books about MS-DOS name `C:\DOS` for all of these. Change it to `C:\DEV` for the files in the last row.

## 3. Recommended Startup Configuration

Out of the box on 286/386+ machines, a clean `CONFIG.SYS` and `AUTOEXEC.BAT` leaves **635,760 to 638,352 bytes** (620.9–623.4 KB) of conventional RAM free (about 1 KB less if the BIOS keeps 1 KB for itself, as QEMU does) while keeping `ANSI.SYS` and `DOSKEY` in Upper Memory:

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

Want EMS 4.0 gaming memory (`EMM386.EXE`), `VERSION=7.10` FAT32/LFN tools, Windows 3.1, a vintage 8086 setup, or a menu that offers several setups at the start? See **[Configuration Recipes](configuration-recipes.md)**.

The commands behave as in MS-DOS 5. To get those of MS-DOS 6.22, add `VERSION=6.22` as the first line of `CONFIG.SYS`; **[DOS Versions Compared](dos-versions.md)** lists what changes and where CK-DOS differs from MS-DOS.

If a new `CONFIG.SYS` or `AUTOEXEC.BAT` does not work, restart and press `F5` to skip both files, or `F8` to confirm each line. With the default version press the key before CK-DOS starts, while the BIOS shows its messages; with `VERSION=6.22` you have two seconds after `Starting CK-DOS...`.

## 4. Installing onto a Blank Hard Disk (FAT16 or FAT32)

1. Boot `ckdos-5.00-floppy-1440k.img` (or `ckdos-5.00-floppy-720k-disk1.img`) in drive `A:` alongside a target hard disk (including >8.4 GB BIOS LBA disks).
2. If the hard disk has no active partition yet, run `FDISK`, create a Primary DOS Partition, mark it Active, and reboot onto `A:`.
   - Use `FDISK /STATUS` anytime for a non-interactive partition overview, or `FDISK /MBR` to write clean LBA+CHS MBR boot code.
3. Run `INSTALL` at the `A:\>` prompt (for a standard FAT16/auto install), **or** format manually as bootable native FAT32:
   ```dos
   FORMAT C: /S /FS:FAT32 /V:CKDOS500
   ```
   Then copy `A:\DOS\*.*` and `A:\DEV\*.*` to `C:\DOS\` and `C:\DEV\`.
4. Eject floppy `A:` and boot directly from `C:`.
5. Copy the other disks of the set. Insert each one in `A:` and type:
   - 1.44 MB disk 2 or 720 KB disk 3 (CK Basic and the CK-DOS Shell):
     ```dos
     C:\DOS\XCOPY A:\DOS\*.* C:\DOS\
     ```
   - 720 KB disk 2 (`HELP`, `EMM386.EXE`, `CKLFN.COM`, `SCANDISK`, `COUNTRY.SYS`, `SMARTDRV.SYS` and more):
     ```dos
     C:\DOS\XCOPY A:\DOS\*.* C:\DOS\
     C:\DOS\XCOPY A:\DEV\*.* C:\DEV\
     ```

See **[Disks, FAT32 & Long Filenames](storage-and-lfn.md)** for checking disks and bringing back deleted files, and for details on >2 GB FAT32 volumes, `ckmkimg --fs fat32` host image creation, and `CKLFN.COM`.

## 5. Staging Bare Boot Payloads for Virtual Machine Bundles

Downstream emulators and VM frontends can stage bare `boot/dos4/` and `boot/dos5/` directories directly (including `MSBOOT.BIN`, `MSBOOT32.BIN`, `EMM386.EXE`, and `CKLFN.COM`) without building `.vhd` or `.iso` wrappers:

```sh
./build/ckdist stage-vm --os all --repo-root . --tool-dir build --output vm-stage
```
