---
title: Provenance & Clean-Room Licensing
description: MIT licensing, clean-room engineering rules, C. Klukas authorship of CK-DOS 5.0's memory, FAT32, LFN, and full-screen suite components, and classic filename compatibility.
---
# Provenance & Clean-Room Licensing

`CK-DOS 5.0` is 100% open-source software distributed under the **MIT License**.

## Two Clearly Separated Provenance Layers

1. **MIT-Licensed MS-DOS 4.00 Base (`third_party/ms-dos-4/src` → `os/ck-dos-5/src`):**
   - `os/ck-dos-5/src` was seeded from the MIT-licensed MS-DOS 4.00 source release published by Microsoft and IBM in 2024 (with encoding repairs from `chasonr/MS-DOS` `release-1`).
   - Prior to seeding `os/ck-dos-5/src`, **all 55 historical prebuilt binary executables, object modules, and OMF libraries** (`.EXE`, `.COM`, `.OBJ`, `.LIB`, `.SYS`) were stripped. An automated test (`dos5_tree_contains_zero_prebuilt_binaries`) enforces that zero binary blobs ever enter `os/ck-dos-5/src`.

2. **First-Party Clean-Room CK-DOS 5.0 Components (`Copyright (c) 2026 C. Klukas`):**
   - **Full-Screen Applications:** **CK Basic** (`os/ck-dos-5/src/CMD/QBASIC/` → `QBASIC.EXE`), **CK Edit** (`os/ck-dos-5/src/CMD/EDIT/` → `EDIT.COM`), **CK Help** (`os/ck-dos-5/src/CMD/HELP/` → `HELP.COM`), and the **`DOSUI`** framework (`os/ck-dos-5/src/CMD/DOSUI/`).
   - **Memory Management & High-Memory Extensions:** `HIMEM.SYS` (`DEV/HIMEM/`), `EMM386.EXE` (`DEV/EMM386/` — 386 V86 monitor, EMS 4.0, UMBs, VCPI 1.0, VDS, Ring-0 idle `HLT`), `DOS=HIGH` HMA relocation (`IO.SYS` `Bios_Code`, `MSDOS.SYS`, `BUFFERS=`, `COMMAND.COM`), `DOS=UMB` / `DEVICEHIGH=` / `LH`, `*HIGH=` system table directives, and `VERSION=x.yy`.
   - **Storage, FAT32 & Hybrid Long Filenames:** BIOS EDD LBA (`INT 13h 41h–43h`) & `0Eh`/`0Fh` partitions, 2-stage FAT32 boot loader (`BOOT/MSBOOT32.ASM`), pure-8086 FAT32 kernel (`DOS/FAT32API.ASM`, `INT 21h 7300h–7305h`, `440Dh 48xxh`), FAT32/LBA disk utilities (`SYSFAT32.ASM`, `FMTFAT32.ASM`, `CHKF32.ASM`, `FDBOOT.ASM`, `FDLBA.C`), UMB-loadable VFAT Long Filename driver `CKLFN.COM` (`CMD/CKLFN/`), kernel `INT 2Fh AH=CEh` cache hook + 8.3 orphan-LFN cleanup, and LFN-aware `COMMAND.COM` (`CMD/COMMAND/TLFN.ASM`).
   - **DOS 5 and 6.22 Commands:** `DOSKEY.COM` (`CMD/DOSKEY/`), `SETVER.EXE` (`CMD/SETVER/`), `LOADFIX.COM` (`CMD/LOADFIX/`), `EXPAND.EXE` (`CMD/EXPAND/`), `MOVE.EXE` (`CMD/MOVE/`), `DELTREE.EXE` (`CMD/DELTREE/`), and `CHOICE.COM` (`CMD/CHOICE/`).
   - **Disk Repair and Recovery:** `SCANDISK.EXE` (`CMD/SCANDISK/`), `UNDELETE.EXE` (`CMD/UNDELETE/`), and `UNFORMAT.EXE` (`CMD/UNFORMAT/`), with their common disk access in `CMD/DISKVOL/`.
   - **Runtime Libraries & Cross-Toolchain:** `SLIBCE.LIB`, `MLIBCE.LIB` (including clean-room software IEEE-754 `float`/`double` and `<math.h>`), `COMSUBS.LIB`, `CASSFAR.LIB`, and the native/16-bit toolchain (`ckcl`, `ckmasm`, `cklink`, `cklib`, `cknmake`, `ckexe2bin`, `ckmkimg` with FAT12/16/32 support, `ckdist`).

> [!IMPORTANT]
> **Zero Proprietary or Third-Party DOS Code:** Every DOS 5/7 extension, memory manager, FAT32 module, LFN driver, and full-screen application in `CK-DOS 5.0` was written from scratch from public specifications (IBM PC BIOS, Phoenix EDD, LIM EMS 4.0, XMS 3.0, VCPI 1.0, VDS, Microsoft `FATGEN103`, RBIL `INT 21h 71xxh/73xxh`, and QuickBASIC language documentation). Zero Microsoft MS-DOS 5.0/6.x/7.x/Win9x or QBasic source code, disassembly, `DOSHELP.HLP` text, `QBASIC.HLP` data, FreeDOS, EDR-DOS, JEMM, or DOSLFN code was used.
>
> How the commands behave (messages, errorlevels, results on disk) was learned by running MS-DOS 5.00, MS-DOS 6.22 and Windows 95 and comparing what they do. Their programs were not disassembled, and no text or code was taken from their files.

## Classic Executable Filenames vs. Application Branding

For 100% drop-in compatibility with existing DOS batch files, `QBASIC /EDITOR` handoffs, `CONFIG.SYS` templates, and third-party installers, `CK-DOS 5.0` names its compiled binaries using standard DOS 5 filenames (`QBASIC.EXE`, `EDIT.COM`, `HELP.COM`, `HIMEM.SYS`, `EMM386.EXE`) without redundant duplicate files, while clearly identifying the first-party clean-room applications (**CK Basic**, **CK Edit**, **CK Help**, **CKLFN**) and `Copyright (c) 2026 C. Klukas` in `Help → About...` dialogs, built-in `HELP` descriptions, and this documentation.
