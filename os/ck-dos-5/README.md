# CK-DOS 5.0 (`os/ck-dos-5`)

`os/ck-dos-5` is an independent, MIT-licensed 16-bit DOS operating system tree
evolved from the open-source MS-DOS 4.00 codebase together with clean-room,
first-party CK-DOS 5.0 kernel enhancements and full-screen utilities.

- **Zero proprietary binary tools or prebuilt objects:** Every `.EXE`, `.COM`,
  `.SYS`, `.BIN`, `.OBJ`, and `.LIB` artifact is compiled and linked from source
  using the native CK-DOS Base toolchain (`ckcl`, `ckmasm`, `cklink`, `cklib`,
  `cknmake`, `ckexe2bin`, `ckmkimg`, `ckdist`) and the clean-room `runtime/`
  libraries.
- **First-party full-screen DOSUI applications (Copyright (c) 2026 C. Klukas, clean-room MIT):**
  - `src/CMD/DOSUI/` — `DOSUI` 8086 text-mode UI, menu, modal dialog, and
    `INT 33h` mouse framework.
  - `src/CMD/EDIT/` — **CK Edit** (shipped under the compatible executable name
    `EDIT.COM`), an independent clean-room full-screen ASCII text editor with
    pull-down menus, mouse navigation, clipboard, search/replace, and embedded
    context help (`EDITHLP.ASM`).
  - `src/CMD/HELP/` — **CK Help** (shipped as `HELP.COM`), an independent
    clean-room full-screen command reference browser built from the authored
    topic corpus in `src/CMD/HELP/topics.json` (`HELPDATA.INC`, written by
    `ckdist gen-docs`).
  - `src/CMD/QBASIC/` — **CK Basic** (shipped under the compatible executable
    name `QBASIC.EXE`), an independent clean-room QBasic-compatible IDE and
    interpreter compiled with `ckcl -AM -FPa` and `MLIBCE.LIB`.
- **First-party disk and file commands (Copyright (c) 2026 C. Klukas, MIT):**
  - `src/CMD/SCANDISK/` — `SCANDISK.EXE`, checks and repairs FAT12, FAT16 and
    FAT32 drives, `src/CMD/UNDELETE/` — `UNDELETE.EXE`, brings back deleted
    files with their long names, and `src/CMD/UNFORMAT/` — `UNFORMAT.EXE`,
    brings back a formatted disk from what `FORMAT` saved on it, or from its
    directories; all work on `src/CMD/DISKVOL/`.
  - `src/CMD/MOVE/` — `MOVE.EXE`, `src/CMD/DELTREE/` — `DELTREE.EXE` and
    `src/CMD/CHOICE/` — `CHOICE.COM`, the file and batch commands of MS-DOS 6.22.
- **Clean-room memory, storage & LFN subsystems (Copyright (c) 2026 C. Klukas, MIT):**
  - `src/DEV/HIMEM/` & `src/DEV/EMM386/` — `HIMEM.SYS` (XMS 3.0 + HMA + UMB) and
    `EMM386.EXE` (386 V86 monitor, EMS 4.0 `RAM`/`NOEMS`, UMB, VCPI 1.0, VDS,
    Win 3.x GEMMIS, Ring-0 idle `HLT`).
  - `src/BOOT/MSBOOT32.ASM`, `src/DOS/FAT32API.ASM`, and FAT32/LBA disk tools
    (`SYS`, `FORMAT`, `CHKDSK`, `FDISK`) — BIOS EDD LBA (>8.4 GB) and native
    pure-8086 FAT32 support plus `CONFIG.SYS VERSION=x.yy`.
  - `src/CMD/CKLFN/` & `src/CMD/COMMAND/TLFN.ASM` — UMB-loadable VFAT Long
    Filename driver (`CKLFN.COM`, 0 B low RAM) and LFN-aware `COMMAND.COM`.
- **Zero proprietary MS-DOS 5/6/7 or third-party DOS code:** All extensions and
  utilities in `os/ck-dos-5` are original clean-room implementations authored
  from public specifications and from what the real systems do when they run,
  built atop the MIT MS-DOS 4.00 open-source base.
- **Behaviour:** as MS-DOS 5.00, or as MS-DOS 6.22 with `VERSION=6.22` in
  `CONFIG.SYS`; `docs/dos5/dos-versions.md` lists the differences.
- **Frozen MS-DOS 4.00 reference preserved separately:** The 654-hash-verified
  MS-DOS 4.00 source tree in `third_party/ms-dos-4` carries only the fixes
  listed under `local_changes` in `docs/MSDOS_SOURCE.lock.json`.
