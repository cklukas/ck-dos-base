---
title: High Memory, UMBs & Kernel Architecture
description: How CK-DOS 5.0 achieves 621.0 KB of free conventional RAM using HIMEM.SYS, DOS=HIGH, DOS=UMB, DEVICEHIGH=, LOADHIGH, the *HIGH= table directives, and kernel slimming.
---
# High Memory, UMBs & Kernel Architecture

The defining upgrade of `CK-DOS 5.0` over 1988-era DOS 4 is **conventional-memory liberation**: booting `CK-DOS 5.0` on a 286/386+ system with `HIMEM.SYS` and `DOS=HIGH,UMB` leaves **`635,872` bytes (`621.0 KB`)** for the largest executable program block while keeping `ANSI.SYS` and `DOSKEY.COM` resident in Upper Memory (`FILES=30`, `BUFFERS=20`, `DEVICEHIGH=ANSI.SYS`, `LH DOSKEY`; they take nothing low, so the figure is the same without them). Adding `FCBSHIGH=4,0 LASTDRIVEHIGH=E STACKSHIGH=9,128` gives `638,464` bytes; with `DOS` low (no `HIMEM.SYS`) it is `585,920`.

## 1. Kernel Slimming over MS-DOS 4.00

Before relocating a single byte to high memory, `os/ck-dos-5/` removes three major sources of conventional-memory bloat inherited from DOS 4.00:

1. **No Mandatory `SHARE.EXE` on >32 MB FAT16 Hard Disks (~13.5 KB saved):** MS-DOS 4.00 forced `SYSINIT1` to load `SHARE.EXE` whenever a FAT16 partition exceeded 32 MB so legacy 16-bit FCB calls could not corrupt 32-bit sector numbers. `CK-DOS 5.0` folds that >32 MB FCB safety check directly into `DOS/FCBIO.ASM` (`SHARE.EXE` remains available when explicit network/file locking is desired).
2. **Dead DOS 4 Subsystems Stripped (-14,295 lines):** Removes `DOS/IFS.ASM`, `DOS/EXTATTR.ASM`, `CMD/IFSFUNC/`, `CMD/FILESYS/`, and EMS `BUFFERS /X` (`SAVE_USER_MAP` on every `INT 21h` entry), while preserving the standard `INT 2Fh AX=11xxh` redirector ABI for `MSCDEX` and network drives.
3. **Lean Default Startup:** Eliminates default `FASTOPEN` and `APPEND` residency in `CONFIG.SYS` / `AUTOEXEC.BAT`.

## 2. Clean-Room `HIMEM.SYS` (`os/ck-dos-5/src/DEV/HIMEM/`)

`HIMEM.SYS` (`2,872` bytes) is a clean-room XMS 3.0 driver (`INT 2Fh AX=4300h/4310h`) providing:

- **A20 Gate Management (Functions `03h–07h`):** Supports PS/2 System Control Port A (`0x92`) fast A20 and AT 8042 keyboard controller fallback with local enable nesting.
- **High Memory Area Ownership (Functions `01h–02h`):** Arbitrates the 64 KB minus 16 bytes HMA region (`FFFF:0010h..FFFF:FFFFh`) for `DOS=HIGH`.
- **Extended Memory Blocks (Functions `08h–0Fh`, `88h–89h`):** Allocates, locks, queries, and copies extended memory above 1 MB via `INT 15h AH=87h` protected-mode block moves.
- **Upper Memory Block Provider (Functions `10h–11h`):** Scans `D000h–DFFFh` for ROM-free upper RAM (and enables shadow RAM on i440FX PAM registers when available) so `DOS=UMB` can link upper memory without needing a V86 monitor.

## 3. `DOS=HIGH` Kernel & Buffer Relocation into HMA

When `CONFIG.SYS` specifies `DEVICE=C:\DOS\HIMEM.SYS` and `DOS=HIGH`:

- `SYSCONF.ASM` initializes `HIMEM.SYS` in Pass 0 so XMS and A20 services are live before final kernel placement.
- `MSDOS.SYS` keeps its data (about 5.2 KB, everything below `DosCodeStart`) plus tiny `INT 20h–28h` entry stubs in low conventional RAM, directly behind the BIOS and `HIMEM.SYS`, and relocates the `DOSGROUP` code and `BUFFERS=20` disk sector buffers to `FFFF:0010h`. The code reaches its data through `DosDSeg`, never through `CS`; constant tables that only the code reads (the `INT 21h` dispatch and error-map tables, the `INT 2Fh AX=12xxh` table, the file-name character table) are part of the code, as in MS-DOS 5, and move with it. The entry stubs test A20 by address wrap (`0000:0080h` against `FFFF:0090h`) and ask the XMS driver for a local enable when it is off.
- `IO.SYS` is split the same way. Its device headers, request and BDS tables, buffers and the stubs every interrupt vector and device entry points at stay low at `0070h`; its code (`Bios_Code`) moves to `FFFF:00E0h`, into the gap `MSDOS.SYS` leaves between its data and its code (`BIOS_HMA_GAP`, `0A00h` bytes). The stubs reach that code through far pointers that `SYSINIT` patches when it moves the code (`BCODE_PTRS`), and turn A20 on through XMS before they enter it. As in MS-DOS 5 they never turn it off again, so a program that turns A20 off (XMS `AH=04h`/`06h`, port `92h`, the `EXEPACK` wrap) still gets its disk, `INT 2Fh` and device calls answered; `HIMEM.SYS` looks at the hardware on every local enable, not only when its count is zero. Every return from the ROM's `INT 13h` into that code goes through one low thunk (`ORIG13_CALL`) that turns A20 on again. If the code ever outgrows the gap, `SYSINIT` puts it in conventional memory behind the DOS data instead (`ckdos_dos5_kernel_a20_entries` fails then). With `DOS` low the BIOS code stays in conventional memory in the kernel's block, as MS-DOS 5 keeps its BIOS code between its DOS data and DOS code, and the DOS code follows its data in a segment of its own; nothing is left in the gap. That costs 512 bytes against the unsplit BIOS (largest executable program 584,848 instead of 585,360 with `FILES=30 BUFFERS=20`): the stubs and the far pointers, and the code that reaches its data through `BiosDataSeg`, make the BIOS 432 bytes larger, and the separate paragraphs of the BIOS code and the DOS code take the rest. With `DOS=HIGH` the largest executable program is 632,496 (625,648 before; MS-DOS 5: 637,104), with the resident `COMMAND.COM` of the next point still in conventional memory.
- Because the data (including the `INT 21h AH=52h` list of lists) stays in the first 64 KB, Windows 3.1 and Windows for Workgroups 3.11 run in 386 Enhanced mode with `DOS=HIGH`.
- `BIOS/MSDISK.ASM` transparently bounces disk transfers targeting `ES >= F000h` through a low sector buffer so ISA DMA/BIOS `INT 13h` never wraps across the 1 MB boundary, while allowing direct transfers into `D000h` UMBs.
- Unused HMA bytes (`15,088` with `FILES=30 BUFFERS=20`, after the BIOS code, the kernel and the buffers) are exposed via the standard DOS 5 **`INT 2Fh AX=4A01h / 4A02h`** suballocator.
- The first `COMMAND.COM` takes 2,336 bytes of them for its resident code, as MS-DOS 5's does, and keeps only its data (2,400 bytes) in conventional memory; later shells share that code. Without the HMA the code sits behind the data (4,720 bytes in all). With both, and `FILES=30 BUFFERS=20`, the largest executable program is 635,872 bytes with `HIMEM.SYS` and `DOS=HIGH,UMB` (638,464 with `FCBSHIGH=4,0 LASTDRIVEHIGH=E STACKSHIGH=9,128` added) and 585,920 with `DOS` low (583,760 with `HIMEM.SYS` loaded).

## 4. `DOS=UMB`, `DEVICEHIGH=`, `LOADHIGH` (`LH`) and the `*HIGH=` tables

When `DOS=UMB` (or `DOS=HIGH,UMB`) is active:

- `SYSINIT1` bridges the top of conventional RAM (`9FFFh`) into the UMB MCB chain (`D000h–DFFFh`) via a reserved system bridge arena, supporting `INT 21h AX=5802h/5803h` (*Get/Set UMB Link State*) and high-first allocation strategies (`0040h` / `0080h`).
- `DEVICEHIGH=` in `CONFIG.SYS` loads character/block drivers such as `ANSI.SYS` into upper memory, falling back cleanly to conventional RAM if no UMB is large enough.
- `LOADHIGH` (`LH`) in `COMMAND.COM` links UMBs and sets high-first allocation across child `EXEC` (`INT 21h AH=4Bh`) so TSRs like `DOSKEY.COM` reside in UMBs (`CS=D000h+`) with zero conventional-RAM footprint.
- `FILESHIGH=`, `FCBSHIGH=`, `LASTDRIVEHIGH=` and `STACKSHIGH=` (the MS-DOS 7 directives) take the values of `FILES=`, `FCBS=`, `LASTDRIVE=` and `STACKS=` and put that table into an upper memory block of its own, which `MEM /D` lists as a system data block. Without `DOS=UMB`, or without a free block larger than the table, the table stays in conventional memory. When a table is given twice, the last line counts. With the default `FILES=30 BUFFERS=20 DEVICE=\DOS\HIMEM.SYS DOS=HIGH,UMB`, writing all four in their high form gives programs 4,096 more bytes; the three without `FILESHIGH=` give 2,592.
- **Windows 3.1 and `FILESHIGH=`:** Windows 3.1 does not start when the file table is in upper memory. In 386 enhanced mode DOSMGR stops with "Unsupported MS-DOS version", and in standard mode Windows exits with "Incorrect MS-DOS version". Both look for the file table entries of the files they open only in the first 512 KB. `FCBSHIGH=`, `LASTDRIVEHIGH=` and `STACKSHIGH=` work with Windows 3.1 in both modes, and each DOS virtual machine keeps its own current directories with `LASTDRIVEHIGH=`.

## 5. DOS 5.0 Kernel ABI & Resident `SETVER`

`CK-DOS 5.0` implements the documented DOS 5.0 kernel contract expected by memory managers, Windows 3.x, and DOS extenders:

| Interface | Behavior |
|---|---|
| `INT 21h AH=30h` | Returns reported version `5.00` by default, or the per-executable version configured in the resident `SETVER` table (`SETVER.EXE`). |
| `INT 21h AX=3306h` | *Get True DOS Version*: always returns `BL=5, BH=0`, `DL=0`, and `DH=10h` when DOS is resident in HMA. |
| `INT 21h AH=52h` (`SysVars`) | List of Lists aligned to exact DOS 5.0 field offsets (`+34h..+43h`: `SETVER` table pointer, `A20` fix routine offset, HMA buffer state, boot drive, 386 move flag, extended memory KB). |
| `INT 21h AX=5802h / 5803h` | Queries or updates UMB MCB chain link state (`0` = unlinked, `1` = linked). |
| `INT 21h AX=4B05h` | *Set Execution State* hook for DOS 5 version-aware loaders. |
