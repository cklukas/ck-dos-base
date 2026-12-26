---
title: Configuration Recipes (CONFIG.SYS & AUTOEXEC.BAT)
description: Ready-to-copy CONFIG.SYS and AUTOEXEC.BAT templates for everyday work, FAT32 & Long Filenames, classic DOS gaming (EMS/VCPI), Windows 3.1, and vintage 8086 PCs — explained in plain English.
---
# Configuration Recipes (`CONFIG.SYS` & `AUTOEXEC.BAT`)

You do not need to be a DOS expert to get great memory, large disks, and long filenames in `CK-DOS 5.0`. Pick the scenario that matches what you want to do, copy the two small text files into `C:\`, and reboot.

---

## 30-Second Primer: What Are These Two Files?

Every time `CK-DOS 5.0` starts up, it reads two plain text files in the root folder of `C:\` (you can edit them right inside DOS with `EDIT C:\CONFIG.SYS` and `EDIT C:\AUTOEXEC.BAT`):

1. **`C:\CONFIG.SYS`** runs **first**, before the command prompt exists. It loads low-level hardware and memory managers (`HIMEM.SYS`, `EMM386.EXE`, `ANSI.SYS`) and tells DOS where to put its own code and internal tables.
2. **`C:\AUTOEXEC.BAT`** runs **second**, just like typing commands automatically at the `C:\>` prompt. It sets your `PATH`, command prompt style, and loads optional background helpers ("TSRs") like `DOSKEY` (command history) or `CKLFN` (Long Filenames).

### DOS Memory Terms in Plain English

Classic PC hardware divides RAM into five regions. Knowing these five names makes every `CONFIG.SYS` option immediately obvious:

| Memory Term | Where It Lives | Plain-English Meaning |
|---|---|---|
| **Conventional Memory** | `0–640 KB` | The **most precious space**. Almost every DOS program and game must fit here. The goal of `CONFIG.SYS` is to move everything else *out* of this 640 KB box. |
| **Upper Memory (UMBs)** | `640 KB–1 MB` | Spare address pockets between video RAM and BIOS ROMs (`C800h–EFFFh`). `DEVICEHIGH=` and `LH` ("Load High") park drivers and background tools here so they use **0 bytes** of Conventional Memory. |
| **High Memory Area (HMA)** | First `64 KB` above `1 MB` | A special 64 KB pocket unlocked by `HIMEM.SYS`. Adding `DOS=HIGH` moves `IO.SYS`, `MSDOS.SYS`, disk buffers, and `COMMAND.COM` up here automatically. |
| **Extended Memory (XMS)** | Everything above `1 MB` | Modern linear RAM managed by `HIMEM.SYS`. Used by Windows 3.x, `EMM386.EXE`, RAM disks, and 32-bit DOS extenders (like DOOM / DOS/4GW). |
| **Expanded Memory (EMS)** | Bank-switched from XMS | An older paged memory standard (`INT 67h`) needed by classic 1980s/1990s games (Wing Commander, Ultima, etc.) and spreadsheets (Lotus 1-2-3). Provided on 386+ PCs by `EMM386.EXE RAM`. |

---

## Which Recipe Should I Copy?

Free conventional RAM is the largest executable program `MEM /C` reports (1 KB = 1,024 bytes), measured in `CK-DOS/VM` with 4 MB of extended memory.

| What You Want to Do | Best Recipe | Free Conventional RAM |
|---|---|---|
| General DOS work, CK Basic, CK Edit, programming | **[#1 Everyday Workstation](#1-everyday-workstation-recommended-default)** | **623.4 KB** (`638,384 B`) |
| Long filenames (`My Document.txt`) & >2 GB FAT32 tools | **[#2 Modern FAT32 and Long Filenames](#2-modern-fat32-and-long-filenames)** | **622.8 KB** (`637,792 B`; 0 B used by `CKLFN`) |
| Classic DOS games needing EMS 4.0 or VCPI 1.0 | **[#3 DOS Gaming with EMS and VCPI (`EMM386 RAM`)](#3-dos-gaming-with-ems-and-vcpi-emm386exe-ram)** | **610.2 KB** (`624,848 B`) + the default EMS pool |
| Many drivers (CD-ROM, mouse, network, LFN) without EMS | **[#4 Maximum Upper Memory (`EMM386 NOEMS`)](#4-maximum-upper-memory-emm386exe-noems)** | **610.2 KB** (`624,848 B`) + extra 64 KB UMBs |
| Running Windows 3.1 or Windows for Workgroups 3.11 | **[#5 Windows 3.1 and WfW 3.11 Safe Setup](#5-windows-31-and-wfw-311-safe-setup)** | **622.8 KB** (`637,792 B`) |
| Squeezing out the last 1.5 KB for pure DOS only | **[#6 Pure-DOS Maximum RAM (`FILESHIGH=`)](#6-pure-dos-maximum-conventional-ram-fileshigh)** | **624.9 KB** (`639,888 B`) |
| Original 8086 / 8088 / PC-XT (no RAM above 640 KB) | **[#7 Vintage 8086, 8088, and PC-XT](#7-vintage-8086-8088-and-pc-xt)** | **570.2 KB** (`583,856 B`; FAT32 & LBA still work!) |

> [!TIP]
> **Why does QEMU show ~1,024 bytes less free RAM than CK-DOS/VM?**
> QEMU's SeaBIOS reserves 1 KB at the top of conventional memory (`9FC0:0`, `654,336` bytes total) for its Extended BIOS Data Area (EBDA), while CK-DOS/VM provides the full `655,360` bytes (`640.0 KB`). Expect each figure above to be about 1 KB lower there.

---

## 1. Everyday Workstation (Recommended Default)

Best all-around configuration for 286, 386, 486, and Pentium machines (and emulators). Leaves **638,384 bytes** free in `CK-DOS/VM` while keeping `ANSI.SYS` and `DOSKEY` in Upper Memory, and Windows 3.1 runs with it in 386 Enhanced mode.

```ini
; C:\CONFIG.SYS — Everyday Workstation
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
REM C:\AUTOEXEC.BAT — Everyday Workstation
PATH C:\DOS;C:\DEVTOOLS
PROMPT $P$G
LH C:\DOS\DOSKEY >NUL
VER
```

**What each line does:**
- `FILES=30` & `BUFFERS=20` — Lets programs open up to 30 files at once and caches 20 disk sectors in HMA.
- `FCBSHIGH=4,0`, `LASTDRIVEHIGH=E`, `STACKSHIGH=9,128` — Moves three small DOS system tables into Upper Memory, freeing 2,592 bytes of conventional RAM (raise `LASTDRIVEHIGH=Z` if you have many drives or CD-ROMs).
- `DEVICE=C:\DOS\HIMEM.SYS` — Unlocks Extended Memory (XMS), HMA, and Upper Memory (`D000h–DFFFh`).
- `DOS=HIGH,UMB` — Relocates `IO.SYS` code, `MSDOS.SYS` code, disk buffers, and `COMMAND.COM` resident code into HMA, and enables Upper Memory Blocks (`DEVICEHIGH=` / `LH`).
- `DEVICEHIGH=C:\DEV\ANSI.SYS` & `LH C:\DOS\DOSKEY` — Loads colored console escape codes and Up/Down command-line history into Upper Memory at **zero** conventional RAM cost.

---

## 2. Modern FAT32 and Long Filenames

Use this when working with large (>2 GB) FAT32 hard drives, modern host-shared disk images, or 255-character filenames with spaces (like `My Project Notes.txt`).

```ini
; C:\CONFIG.SYS — FAT32 + Long Filenames Workstation
VERSION=7.10
FILES=40
BUFFERS=20
FCBSHIGH=4,0
LASTDRIVEHIGH=Z
STACKSHIGH=9,128
DEVICE=C:\DOS\HIMEM.SYS
DOS=HIGH,UMB
DEVICEHIGH=C:\DEV\ANSI.SYS
```

```bat
@ECHO OFF
REM C:\AUTOEXEC.BAT — FAT32 + Long Filenames Workstation
PATH C:\DOS;C:\DEVTOOLS
PROMPT $P$G
LH C:\DOS\DOSKEY >NUL
LH C:\DOS\CKLFN.COM
VER
```

**What's new here:**
- `VERSION=7.10` — Tells DOS 7 / FAT32-aware third-party utilities that native FAT32 and LFN APIs (`INT 21h 73xxh` / `71xxh`) are present. All built-in CK-DOS 5 utilities accept `5.00` through `7.10` seamlessly. `DIR` then uses the layout of Windows 95, and `COPY` and `XCOPY` ask before they overwrite a file at the prompt; `SET COPYCMD=/Y` turns that off. For MS-DOS 6.22 behaviour, use `VERSION=6.22`; see [DOS Versions Compared](dos-versions.md). *(Remove `VERSION=7.10` if you also launch Windows 3.1 on this disk.)*
- `LH C:\DOS\CKLFN.COM` — Loads the clean-room VFAT Long Filename driver completely into Upper Memory (**0 bytes** of conventional RAM!). Immediately enables quoted long filenames in `DIR`, `MD`, `RD`, `CD`, `COPY`, `TYPE`, `REN`, and `DEL`. Run `CKLFN /U` anytime if you want to unload it.

---

## 3. DOS Gaming with EMS and VCPI (`EMM386.EXE RAM`)

Use this on 386+ machines when running classic games or applications that require **Expanded Memory (EMS 4.0)**, **VCPI 1.0**, or **VDS** (such as Wing Commander, Ultima, Lotus 1-2-3, or Paradox). It leaves **624,848 bytes** of conventional RAM and the default EMS pool (1,888 KB with 4 MB of extended memory, 8 MB with 16 MB or more); `CKLFN` and FAT32 work with it too. DOS/4GW games such as DOOM run with it (VCPI), and so does Windows 3.1 in 386 Enhanced and Standard mode.

```ini
; C:\CONFIG.SYS — Classic DOS Gaming (EMS 4.0 + UMB + VCPI 1.0)
FILES=40
BUFFERS=20
FCBSHIGH=4,0
LASTDRIVEHIGH=E
STACKSHIGH=9,128
DEVICE=C:\DOS\HIMEM.SYS
DEVICE=C:\DOS\EMM386.EXE RAM
DOS=HIGH,UMB
DEVICEHIGH=C:\DEV\ANSI.SYS
```

```bat
@ECHO OFF
REM C:\AUTOEXEC.BAT — Classic DOS Gaming
PATH C:\DOS;C:\DEVTOOLS
PROMPT $P$G
LH C:\DOS\DOSKEY >NUL
REM Optional: uncomment below for Long Filenames (loads in UMB, 0 B low RAM)
REM LH C:\DOS\CKLFN.COM
VER
```

**Useful `EMM386.EXE` options if a specific PC or sound/network card needs tuning:**
- `FRAME=E000` — Move the 64 KB EMS page frame to `E000h` if another adapter uses `D000h`.
- `X=C800-CFFF` — Exclude a memory range used by a SCSI, network, or XT-IDE option ROM so `EMM386` does not map UMBs over it.
- `I=B000-B7FF` — Include the unused monochrome VGA region (`B000h–B7FFh`) for an extra 32 KB of UMBs on color VGA systems.
- `4096` — Cap EMS pool to 4,096 KB (leaving the rest as XMS).
- Type `EMM386` at the `C:\>` prompt anytime to inspect active V86 status, EMS pool size, page frame, UMBs, and VCPI.

---

## 4. Maximum Upper Memory (`EMM386.EXE NOEMS`)

If **none** of your programs need Expanded Memory (EMS), replace `RAM` with `NOEMS`. `EMM386.EXE` skips the 64 KB EMS page frame and hands all of `D000h–EFFFh` over as Upper Memory Blocks — ideal when loading a CD-ROM driver (`MSCDEX`), mouse driver, network stack, `ANSI.SYS`, `DOSKEY`, and `CKLFN` all in Upper Memory at once.

```ini
; C:\CONFIG.SYS — Maximum Upper Memory (No EMS Page Frame)
FILES=40
BUFFERS=20
FCBSHIGH=4,0
LASTDRIVEHIGH=Z
STACKSHIGH=9,128
DEVICE=C:\DOS\HIMEM.SYS
DEVICE=C:\DOS\EMM386.EXE NOEMS
DOS=HIGH,UMB
DEVICEHIGH=C:\DEV\ANSI.SYS
```

```bat
@ECHO OFF
REM C:\AUTOEXEC.BAT — Maximum Upper Memory
PATH C:\DOS;C:\DEVTOOLS
PROMPT $P$G
LH C:\DOS\DOSKEY >NUL
LH C:\DOS\CKLFN.COM
VER
```

---

## 5. Windows 3.1 and WfW 3.11 Safe Setup

`CK-DOS 5.0` runs **Windows 3.1** in 386 Enhanced mode and in Standard mode (`WIN /S`) with `HIMEM.SYS`, `DOS=HIGH,UMB`, `FCBSHIGH=`, `LASTDRIVEHIGH=`, `STACKSHIGH=` and `DEVICEHIGH=ANSI.SYS`. This recipe leaves `EMM386.EXE` out, which keeps more conventional memory; add `DEVICE=C:\DOS\EMM386.EXE RAM` after `HIMEM.SYS` when DOS programs outside Windows need EMS (Windows 3.1 starts over it in both modes):

> [!WARNING]
> **Rules for Windows 3.1:**
> 1. **`EMM386.EXE` is optional.** Windows 3.1 runs with and without it; load it only if DOS programs need EMS.
> 2. **Use `FILES=`, not `FILESHIGH=`**, and keep the default `VERSION=5.00`: those are the settings Windows 3.1 has been tested with.
> 3. **Keep Windows 3.1's own installation directory (`C:\WINDOWS`) on a FAT16 partition** (32-bit Disk/File Access in WfW 3.11 assumes FAT16).

```ini
; C:\CONFIG.SYS — Windows 3.1 / WfW 3.11 Safe Setup
FILES=40
BUFFERS=20
FCBSHIGH=4,0
LASTDRIVEHIGH=E
STACKSHIGH=9,128
DEVICE=C:\DOS\HIMEM.SYS
REM EMM386.EXE is optional here: add DEVICE=C:\DOS\EMM386.EXE RAM for DOS EMS
DOS=HIGH,UMB
DEVICEHIGH=C:\DEV\ANSI.SYS
```

```bat
@ECHO OFF
REM C:\AUTOEXEC.BAT — Windows 3.1 / WfW 3.11 Safe Setup
PATH C:\DOS;C:\WINDOWS;C:\DEVTOOLS
PROMPT $P$G
LH C:\DOS\DOSKEY >NUL
REM CKLFN automatically suspends during Windows 3.x Enhanced Mode (INT 2Fh 1605h/1606h)
LH C:\DOS\CKLFN.COM
VER
```

---

## 6. Pure-DOS Maximum Conventional RAM (`FILESHIGH=`)

If you run **pure DOS only** (`FILESHIGH=` is untested with Windows 3.1) and want every last byte of conventional RAM for a huge real-mode DOS game or compiler, change `FILES=30` to `FILESHIGH=30` and stick with `HIMEM.SYS` (no `EMM386.EXE` low footprint):

```ini
; C:\CONFIG.SYS — Pure-DOS Maximum Conventional RAM (624.9 KB Free)
FILESHIGH=30
BUFFERS=20
FCBSHIGH=4,0
LASTDRIVEHIGH=E
STACKSHIGH=9,128
DEVICE=C:\DOS\HIMEM.SYS
DOS=HIGH,UMB
```

```bat
@ECHO OFF
REM C:\AUTOEXEC.BAT — Pure-DOS Maximum Conventional RAM
PATH C:\DOS;C:\DEVTOOLS
PROMPT $P$G
LH C:\DOS\DOSKEY >NUL
VER
```

This moves **all four** DOS system tables (`FILES`, `FCBS`, `LASTDRIVE`, `STACKS` = 4,096 bytes) into Upper Memory alongside `IO.SYS` + `MSDOS.SYS` + `BUFFERS` + `COMMAND.COM` in HMA.

---

## 7. Vintage 8086, 8088, and PC-XT

On an original 8086/8088 PC-XT with 640 KB RAM (no extended memory above 1 MB), skip `HIMEM.SYS` and `EMM386.EXE`. Because CK-DOS 5's BIOS LBA, native FAT32 kernel, `CKLFN.COM`, and disk utilities are **pure 8086 code**, large hard disks (e.g., via XT-IDE BIOS) and FAT32 partitions still work out of the box!

```ini
; C:\CONFIG.SYS — Vintage 8086 / PC-XT (640 KB Real Mode)
FILES=20
BUFFERS=15
STACKS=0,0
```

```bat
@ECHO OFF
REM C:\AUTOEXEC.BAT — Vintage 8086 / PC-XT
PATH C:\DOS
PROMPT $P$G
VER
```

---

## 8. Start Menu: One PC, Several Setups

With a menu in `CONFIG.SYS` you choose a setup each time the PC starts. This works with every `VERSION=`.

```ini
; C:\CONFIG.SYS
[MENU]
MENUITEM=GAMES,Games with EMS memory
MENUITEM=WIN31,Windows 3.1
MENUDEFAULT=GAMES,10
MENUCOLOR=15,1

[COMMON]
DEVICE=C:\DOS\HIMEM.SYS
DOS=HIGH,UMB
FILES=30

[GAMES]
DEVICE=C:\DOS\EMM386.EXE RAM

[WIN31]
STACKS=9,256
```

```bat
@ECHO OFF
REM C:\AUTOEXEC.BAT
PATH C:\DOS
PROMPT $P$G
GOTO %CONFIG%
:GAMES
LH C:\DOS\DOSKEY
GOTO END
:WIN31
C:\WINDOWS\WIN
:END
```

- `MENUITEM=block,text` adds a choice, nine at most. `SUBMENU=block,text` opens another menu; `Backspace` returns to the first one.
- `MENUDEFAULT=block,seconds` starts that block when nobody presses a key (up to 90 seconds). Lines such as `DEVICE?=` then run without their question, so an unattended PC starts. `MENUCOLOR=text,background` takes color numbers from 0 to 15.
- Lines above the first block and in `[COMMON]` run for every choice. `INCLUDE=block` inserts the lines of another block.
- The variable `CONFIG` holds the name of the chosen block, so `GOTO %CONFIG%` works in `AUTOEXEC.BAT`.
- `VERSION=` above the first block or in `[COMMON]` counts from the start and stays in force after `F5`. Inside another block it counts only when you choose that block.

**When a setup does not start:** press `F5` to skip `CONFIG.SYS` and `AUTOEXEC.BAT`, or `F8` to confirm each line with `Y` or `N` (`Esc` accepts the rest, `F5` skips it). Both also work in the menu. With `VERSION=6.20` or higher you have two seconds after `Starting CK-DOS...`; otherwise press the key before that point, while the PC still tests its memory. `SWITCHES=/N` turns the keys off, `SWITCHES=/F` removes the two seconds.

---

## Quick Verification & Troubleshooting

After editing `CONFIG.SYS` or `AUTOEXEC.BAT` and rebooting, run these built-in commands to verify everything landed where you expected:

| Command | What to Look For |
|---|---|
| `MEM /C` | Shows every driver and TSR separated cleanly into **Conventional Memory** vs. **Upper Memory**, plus **Largest executable program size** and `CK-DOS is resident in the High Memory Area.` |
| `MEM /D` | Detailed low-level address map of every device driver, MCB arena, `FILES=`, `FCBS=`, `LASTDRIVE=`, and `STACKS=`. |
| `EMM386` | Prints `Status: Active (V86 Mode)`, EMS pool size, page frame (`D000h` or `NONE`), UMB status, and VCPI 1.0 status. |
| `VER` | Confirms `CK-DOS Version 5.00` (default) or `CK-DOS Version 7.10` (with `VERSION=7.10`). |
| `FDISK /STATUS` | Lists all disks, drive letters, sizes, and `FAT16` / `FAT32` partition types without entering menus. |
| `CHKDSK C:` | Checks disk integrity (FAT12/FAT16/FAT32 + VFAT LFNs); add `/F` to repair errors. |
| `HELP CONFIG` | Opens the built-in full-screen `CONFIG.SYS` reference right inside DOS! |

### Common Beginner Questions

- **"Did my driver actually load into Upper Memory?"**
  Run `MEM /C`. If `ANSI`, `DOSKEY`, or `CKLFN` appears under **Upper Memory**, it is using **0 bytes** of conventional RAM. If it appears under **Conventional Memory**, make sure `DOS=HIGH,UMB` is in `CONFIG.SYS` and check `Largest available upper memory block` (switch `EMM386.EXE RAM` to `NOEMS` if UMBs are full).
- **"Why did a program say `Incorrect DOS version`?"**
  If it is an old DOS 3.3/4.0 program, use `SETVER PROGRAM.EXE 4.00` (and add `DEVICE=C:\DOS\SETVER.EXE` in `CONFIG.SYS`). If it is a newer DOS 7 / FAT32 / LFN utility, add `VERSION=7.10` in `CONFIG.SYS`.
- **"Can I turn Long Filenames off without rebooting?"**
  Yes — run `CKLFN /U`. CK-DOS 5's kernel automatically takes back 8.3 orphan-LFN cleanup the instant `CKLFN` unloads.
