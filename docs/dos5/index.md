---
layout: home
title: CK-DOS 5.0
description: Clean-room 16-bit DOS with up to 623 KB free conventional RAM, EMM386.EXE (EMS 4.0/UMB/VCPI/VDS), native pure-8086 FAT32 & LBA (>8.4 GB), hybrid Long Filenames (CKLFN), CK Basic, CK Edit, and CK Help.
hero:
  name: CK-DOS 5.0
  text: High-Memory 16-Bit DOS with FAT32, LBA, EMM386 & Long Filenames
  tagline: Up to 623 KB (638,352 bytes) free conventional RAM, clean-room EMM386.EXE, native pure-8086 FAT32 & LBA (>8.4 GB), optional 0-byte-low-RAM Long Filenames (CKLFN), CK Basic, CK Edit, and CK Help — built 100% from C and assembly source under the MIT License.
  image:
    src: ../images/hero-dos5.jpg
    alt: CK-DOS 5.0 workstation running CK Basic IDE with DOS=HIGH and high free conventional memory
  actions:
    - text: Getting Started
      link: getting-started.md
      theme: brand
    - text: CONFIG.SYS Recipes
      link: configuration-recipes.md
      theme: alt
    - text: FAT32 & Long Filenames
      link: storage-and-lfn.md
      theme: alt
    - text: Command Reference
      link: command-reference.md
      theme: alt
features:
  - title: Up to 623 KB Free Conventional RAM
    details: Relocates IO.SYS code, MSDOS.SYS code, disk buffers, and COMMAND.COM into HMA (DOS=HIGH) and system tables/drivers/TSRs into Upper Memory (DOS=UMB, DEVICEHIGH=, LH, *HIGH=).
    link: memory-management.md
  - title: Clean-Room EMM386.EXE
    details: Full 386 V86 memory manager providing EMS 4.0 (RAM/NOEMS), Upper Memory Blocks, VCPI 1.0, VDS DMA, and Ring-0 idle HLT; Windows 3.1 (386 Enhanced and Standard mode) and DOS/4GW games such as DOOM run over it.
    link: memory-management.md
  - title: Native Pure-8086 FAT32 & LBA (>8.4 GB)
    details: Boots and manages FAT32 volumes on BIOS LBA disks (design limit 2 TiB; tested to 17 GiB) with FDISK, FORMAT /FS:FAT32, SYS, CHKDSK /F, and ckmkimg — even on original 8086 CPUs.
    link: storage-and-lfn.md
  - title: Hybrid VFAT Long Filenames (CKLFN)
    details: Load LH CKLFN.COM into Upper Memory (0 B conventional RAM) for 255-char filenames with spaces in COMMAND.COM and DOS 7 apps, backed by kernel cache hooks and 8.3 orphan cleanup.
    link: storage-and-lfn.md
  - title: Check, Repair & Recover
    details: SCANDISK checks and repairs FAT12, FAT16 and FAT32 drives, UNDELETE brings back deleted files with their long names, UNFORMAT a formatted disk.
    link: storage-and-lfn.md
  - title: Plain-English CONFIG.SYS Recipes
    details: Ready-to-copy CONFIG.SYS and AUTOEXEC.BAT templates for everyday work, FAT32+LFN, DOS gaming (EMS/VCPI), Windows 3.1/WfW 3.11, vintage 8086 PCs, and a start menu that offers several setups.
    link: configuration-recipes.md
  - title: MS-DOS 5, 6.22 or Windows 95 Behaviour
    details: Commands behave like MS-DOS 5 by default. VERSION=6.22 or VERSION=7.10 in CONFIG.SYS chooses the commands of MS-DOS 6.22 or the DIR of Windows 95. One page lists every difference.
    link: dos-versions.md
  - title: CK Basic, CK Edit, CK Help & 100% Source Build
    details: Full-screen QBASIC.EXE, EDIT.COM, HELP.COM, and DOSSHELL — zero prebuilt binaries and zero proprietary MS-DOS 5/6/7 or QBasic code.
    link: provenance.md
---

## Architecture at a Glance

`CK-DOS 5.0` (`os/ck-dos-5/`) combines a slimmed, DOS 5.0-ABI-aligned evolution of the MIT-licensed MS-DOS 4.00 kernel with clean-room, first-party 16-bit memory managers, storage engines, and full-screen applications (`Copyright (c) 2026 C. Klukas`). For drop-in compatibility with classic DOS scripts, books, and tools, executables use standard filenames (`HIMEM.SYS`, `EMM386.EXE`, `QBASIC.EXE`, `EDIT.COM`, `HELP.COM`, `DOSKEY.COM`, `SETVER.EXE`, `LOADFIX.COM`, `EXPAND.EXE`, `MOVE.EXE`, `SCANDISK.EXE`, `UNDELETE.EXE`, plus `CKLFN.COM`).

```mermaid
flowchart LR
    subgraph LowRAM["Conventional RAM (0-640 KB)"]
        LOW["BIOS Data + DOS Data (~14.5 KB)"]
        FREE["620-623 KB Free Application Arena"]
    end
    subgraph UMB["Upper Memory (C800h-EFFFh)"]
        TBL["FCBSHIGH / LASTDRIVEHIGH / STACKSHIGH"]
        TSR["DEVICEHIGH=ANSI.SYS + LH DOSKEY + LH CKLFN"]
    end
    subgraph HMA["High Memory Area (FFFF:0010h)"]
        KRN["IO.SYS Bios_Code + MSDOS.SYS + BUFFERS=20 + COMMAND.COM"]
    end
    MM["HIMEM.SYS + optional EMM386.EXE"] --> HMA
    MM --> UMB
    LOW --> FREE
```

## Quick Boot in QEMU

```sh
# Boot the 32 MB pre-installed CK-DOS 5.0 hard disk (includes C:\DOS + C:\DEVTOOLS):
qemu-system-i386 -m 16M -drive file=dist/ckdos-5.00-hdd-32m.vhd,format=vpc -boot c

# Or boot from the 1.44 MB install diskette or El-Torito CD-ROM ISO:
qemu-system-i386 -m 16M -fda dist/ckdos-5.00-floppy-1440k.img -boot a
qemu-system-i386 -m 16M -cdrom dist/ckdos-5.00-boot.iso -boot d
```

New to DOS? Start with [Getting Started](getting-started.md) and our plain-English [Configuration Recipes](configuration-recipes.md) (`CONFIG.SYS` & `AUTOEXEC.BAT`).
