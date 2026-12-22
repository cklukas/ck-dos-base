---
title: Memory Management, HMA, UMBs & EMM386.EXE
description: Plain-English and technical guide to CK-DOS 5.0's memory architecture — about 621–623 KB (635,744–638,336 bytes) of free conventional RAM via HIMEM.SYS, DOS=HIGH,UMB, IO.SYS/COMMAND.COM HMA relocation, *HIGH= tables, and clean-room EMM386.EXE (EMS 4.0, UMB, VCPI 1.0, VDS).
---
# Memory Management, HMA, UMBs & `EMM386.EXE`

<!--
RE-MEASURE (integrator): the byte figures in this page were measured on
ck-dos-base joint-docs-quality-20261218 (396f9ed plus that branch's kernel
and COMMAND changes) with the release ckdos 3bccb38fd2a2: a fresh 32 MB
disk, --cpu i386dx, --extended-memory 4, MEM /C "Largest executable program
size".  396f9ed itself gave 635,744 / 638,336 / 579,184 the same way.
Re-measure after the joint merge.  The full-stack row and the QEMU column
are older (c7256a5 and earlier) and were not re-measured.

EMM386 (integrator): these sentences are true at 396f9ed and must be revisited
if the emm386 track lands Windows 3.1 386 Enhanced mode or DOS/4GW support
for EMM386.EXE:
  - section 4, "Windows 3.1 and DOS/4GW" paragraph (not yet supported);
  - section 4, VCPI bullet ("DOS/4GW programs such as DOOM do not run yet");
  - section 6, Windows 3.1 note ("without EMM386.EXE");
  - configuration-recipes.md #3 and #5, and HELP CONFIG/EMM386 (topics.json).
-->
The hallmark of `CK-DOS 5.0` is **maximum conventional RAM without compromising compatibility**. With `HIMEM.SYS` and `DOS=HIGH,UMB`, `CK-DOS 5.0` leaves **`635,744` bytes (`620.8 KB`)** for the largest executable program. Measured on a fresh 32 MB disk with an `i386dx` CPU, 4 MB of extended memory and this `CONFIG.SYS`: `FILES=30`, `BUFFERS=20`, `DEVICE=HIMEM.SYS`, `DOS=HIGH,UMB` (`DEVICEHIGH=ANSI.SYS` and `LH DOSKEY` take nothing low, so the figure is the same with them). Adding `FCBSHIGH=4,0 LASTDRIVEHIGH=E STACKSHIGH=9,128` gives `638,336` bytes (`623.4 KB`); with `DOS` low (`FILES=30 BUFFERS=20` alone, no `HIMEM.SYS`) it is `579,216` bytes (`565.6 KB`).

> [!TIP]
> **Looking for copy-and-paste `CONFIG.SYS` / `AUTOEXEC.BAT` examples?** Jump straight to **[Configuration Recipes](configuration-recipes.md)** for 7 measured, plain-English setups (everyday work, gaming, Windows 3.1, FAT32+LFN, and 8086/XT).

---

## 1. DOS Memory Regions Explained (For Non-DOS Experts)

```mermaid
flowchart TB
    XMS["Extended Memory / XMS (>1 MB): Managed by HIMEM.SYS; backs EMM386 EMS pool, Windows 3.x, DOS extenders"]
    HMA["High Memory Area / HMA (1024-1088 KB, FFFF:0010h): Holds IO.SYS Bios_Code + MSDOS.SYS + BUFFERS + COMMAND.COM"]
    UMB["Upper Memory Area / UMBs (640-1024 KB, A000h-FFFFh): Video RAM, BIOS ROMs, EMS Page Frame, and free UMB pockets for drivers/TSRs"]
    CONV["Conventional Memory (0-640 KB, 0000h-9FFFh): DOS data + about 610-623 KB FREE for applications & games"]

    XMS --- HMA
    HMA --- UMB
    UMB --- CONV
```

- **Conventional Memory (`0–640 KB`):** Where standard 16-bit DOS programs load and run. Every kilobyte freed here helps demanding DOS games, compilers, and editors run smoothly.
- **Upper Memory Blocks (`640 KB–1 MB`, "UMBs"):** Unused address gaps between the video adapter and system BIOS (`C800h–EFFFh`). `DEVICEHIGH=`, `LH`, and `*HIGH=` park drivers, TSRs, and system tables here at zero conventional RAM cost.
- **High Memory Area (`1024–1088 KB`, "HMA"):** A special 64 KB minus 16 bytes window directly above 1 MB addressable in 16-bit real mode once the A20 address line is enabled. `DOS=HIGH` relocates `IO.SYS` code, `MSDOS.SYS` code, `BUFFERS=`, and `COMMAND.COM` resident code here.
- **Extended Memory ("XMS", `>1 MB`):** Linear RAM above 1 MB managed by `HIMEM.SYS` (`INT 2Fh 4310h`).
- **Expanded Memory ("EMS", `INT 67h`):** Bank-switched 16 KB pages mapped into a 64 KB window (the "page frame", usually `D000h`), provided from XMS on 386+ CPUs by `EMM386.EXE RAM`.

### Measured Free Conventional Memory (`FILES=30 BUFFERS=20`)

Largest executable program, as `MEM /C` reports it (1 KB = 1,024 bytes):

| Configuration | `CK-DOS/VM` (640 KB) | `QEMU` (639 KB, 1 KB EBDA; older build) |
|---|---:|---:|
| `DOS` low (no `HIMEM.SYS`) | `579,216` B (`565.6 KB`) | `578,352` B |
| `HIMEM.SYS` + `DOS=HIGH,UMB` | **`635,744` B** (`620.8 KB`) | `634,848` B (`620.0 KB`) |
| + `FCBSHIGH=4,0 LASTDRIVEHIGH=E STACKSHIGH=9,128` | **`638,336` B** (`623.4 KB`) | `637,440` B (`622.5 KB`) |
| Full stack: FAT32 + `VERSION=7.10` + `EMM386.EXE RAM` + `*HIGH=` + `DEVICEHIGH=ANSI.SYS` + `LH DOSKEY` + `LH CKLFN` (older build) | `625,760` B (`611.1 KB`) | `624,768` B |

The full-stack EMS pool is `EMM386.EXE`'s default: 1,888 KB with 4 MB of extended memory, 8 MB once there are 16 MB or more.

---

## 2. Kernel Slimming & Low-Memory Savings

Before relocating a single byte to high memory, `os/ck-dos-5/` removes major conventional-RAM overhead inherited from DOS 4.00:

1. **No Mandatory `SHARE.EXE` on >32 MB Partitions (~13.5 KB saved):** 16-bit FCB safety checks live directly inside `DOS/FCBIO.ASM` (`SHARE.EXE` remains available when explicit network/file locking is desired).
2. **Dead DOS 4 Subsystems Stripped (-14,295 lines):** Removes `DOS/IFS.ASM`, `DOS/EXTATTR.ASM`, `CMD/IFSFUNC/`, `CMD/FILESYS/`, and EMS `BUFFERS /X`, while preserving the standard `INT 2Fh AX=11xxh` redirector ABI for `MSCDEX` and network drives.
3. **Shared `STACKS` Handler (+1,440 B saved):** `BIOS/MSSTACK.INC` shares one compact interrupt handler body across all hardware stack slots.
4. **Idle `HLT` Power Efficiency:** `CON`, `ANSI.SYS`, and clean-room `EMM386.EXE` halt the CPU while waiting at the DOS prompt instead of busy-spinning.

---

## 3. Clean-Room `HIMEM.SYS` (`os/ck-dos-5/src/DEV/HIMEM/`)

`HIMEM.SYS` (`2,864` bytes) is a clean-room XMS 3.0 driver (`INT 2Fh AX=4300h/4310h`) providing:

- **A20 Gate Management (Functions `03h–07h`):** PS/2 System Control Port A (`0x92`) fast A20 and AT 8042 keyboard controller fallback; every local enable checks the hardware state so programs that toggle A20 directly behind XMS still get clean `IO.SYS` and `MSDOS.SYS` service.
- **HMA Arbitration (Functions `01h–02h`):** Allocates `FFFF:0010h..FFFF:FFFFh` for `DOS=HIGH`.
- **Extended Memory Blocks (Functions `08h–0Fh`, `88h–89h`):** Allocates, locks, queries, and copies extended memory above 1 MB via `INT 15h AH=87h`.
- **Built-in UMB Provider (Functions `10h–11h`):** Scans `D000h–DFFFh` for ROM-free upper RAM (enabling i440FX PAM shadow RAM when present) so `DOS=UMB` works even without `EMM386.EXE`.

---

## 4. Clean-Room `EMM386.EXE` (`os/ck-dos-5/src/DEV/EMM386/`)

`EMM386.EXE` (`18,400` bytes) is a clean-room 80386 protected-mode / Virtual-8086 (V86) memory manager loaded right after `HIMEM.SYS` in `CONFIG.SYS`:

```ini
DEVICE=C:\DOS\HIMEM.SYS
DEVICE=C:\DOS\EMM386.EXE RAM
DOS=HIGH,UMB
```

**Windows 3.1 and DOS/4GW:** not yet supported with `EMM386.EXE`. Windows 3.1 refuses 386 Enhanced mode while it is loaded, and `WIN /S` hangs; DOS/4GW programs such as DOOM do not run under it either. Start Windows 3.1 and DOS/4GW games from a `CONFIG.SYS` with `HIMEM.SYS` and no `EMM386.EXE` ([recipe #5](configuration-recipes.md#5-windows-31-and-wfw-311-safe-setup)). The MS-DOS 4 `EMM386.SYS` stays on the disk until `EMM386.EXE` passes Windows 3.1 and DOOM.

### Supported Standards & Features
- **LIM EMS 4.0 (`INT 67h AH=40h–5Dh`):** Full expanded memory manager with up to 64 handles and 32 MB EMS backed by a locked XMS EMB (keeping the conventional-RAM resident footprint compact at ~12.2 KB).
- **Upper Memory Blocks (`RAM` and `NOEMS` modes):** Maps real physical RAM into unused adapter ROM regions (`C800h–EFFFh`) and hooks the XMS `10h`/`11h` UMB calls so `DOS=UMB`, `DEVICEHIGH=`, `LH`, and `*HIGH=` automatically claim all EMM386 UMBs. Use **`NOEMS`** to skip the 64 KB EMS page frame and gain an extra 64 KB of UMB space.
- **VCPI 1.0 (`INT 67h AX=DE00h–DE0Ch`):** The interface 386 DOS extenders use to run beside a V86 memory manager. DOS/4GW programs such as DOOM do not run yet (see above).
- **Virtual DMA Services (`INT 4Bh AX=8102h–810Ch`):** Translates V86 addresses for bus-mastering SCSI/disk DMA controllers, including a 16 KB contiguous DMA bounce buffer.
- **Windows 3.x Startup (`INT 2Fh AX=1605h` + `EMMXXXX0` IOCTL):** Answers the broadcast with its virtual mode switch, through which Windows turns EMM386 off and on around its own virtual machine manager, and hands over the EMS pages and upper memory as they are mapped in a Global EMM Import structure (version 1.00, laid out as MS-DOS 5's EMM386 does), so Windows 3.1 / WfW 3.11 386 Enhanced Mode starts over `EMM386.EXE RAM` and its DOS boxes keep the UMBs.
- **A20 and DMA:** A20 through port `92h` and through the 8042 output port (`D1h`/`D0h`) is virtual; VDS locks of regions DMA cannot reach in place (not contiguous, above 16 MB, across a 64/128 KB boundary) go through a 16 KB DMA buffer. All RAM is identity-mapped, also above 64 MB.
- **Ring-0 Idle `HLT` (`GP_HLT`):** When a V86 program (such as `CON` or `ANSI.SYS`) executes `STI; HLT`, `EMM386.EXE` halts in Ring 0 until the next hardware IRQ and reflects that IRQ back to V86 rather than busy-spinning.
- **Command-Line Switches & Status:** Supports `RAM`, `NOEMS`, `NOVCPI`, `FRAME=xxxx`, `I=xxxx-yyyy`, `X=xxxx-yyyy`, and `<size_kb>`. Running `EMM386` at the DOS prompt displays active mode, EMS pool, page frame, UMB, and VCPI status.

---

## 5. `DOS=HIGH`: HMA Relocation of `IO.SYS`, `MSDOS.SYS`, Buffers & `COMMAND.COM`

When `CONFIG.SYS` loads `HIMEM.SYS` and specifies `DOS=HIGH`:

- **`MSDOS.SYS` Split:** Low conventional RAM keeps only `DOSGROUP` data (~5.4 KB, including the `INT 21h AH=52h` List of Lists below 64 KB for Windows 3.x compatibility) plus tiny A20-checking entry stubs. All kernel code, constant dispatch/error tables, and `BUFFERS=20` sector buffers relocate to `FFFF:0010h`.
- **`IO.SYS` Split (`Bios_Data` vs. `Bios_Code`):** Device headers, BDS tables, DMA/sector buffers, the 16-byte low EDD LBA Disk Address Packet, and low interrupt/device stubs stay at `0070h`. Relocatable resident BIOS code (`Bios_Code`, including LBA and FAT32 disk I/O) moves to `FFFF:00E0h` inside the `BIOS_HMA_GAP` (`0B00h`) left ahead of `DosCodeStart`. Every ROM `INT 13h` return passes through `ORIG13_CALL` so A20 is guaranteed active before re-entering HMA code.
- **HMA Suballocator (`INT 2Fh AX=4A01h / 4A02h`) & `COMMAND.COM`:** Remaining HMA space after `IO.SYS`, `MSDOS.SYS`, and `BUFFERS=` is exposed via the standard DOS 5 HMA suballocator. `COMMAND.COM` places its resident code (`2,336` bytes) in HMA and keeps only ~2.5 KB of data/environment in conventional memory.

---

## 6. `DOS=UMB`, `DEVICEHIGH=`, `LOADHIGH` (`LH`), `*HIGH=` & `MEM`

- **`DEVICEHIGH=` and `LH`:** Load character/block drivers (`ANSI.SYS`) and TSRs (`DOSKEY.COM`, `CKLFN.COM`) directly into Upper Memory Blocks, falling back cleanly to conventional memory if no UMB fits.
- **MS-DOS 7 `*HIGH=` Table Directives:** `FILESHIGH=`, `FCBSHIGH=`, `LASTDRIVEHIGH=`, and `STACKSHIGH=` move DOS's system tables into UMBs (saving up to 4,096 bytes of conventional RAM).
  - **Windows 3.1 Note:** Windows 3.1 runs in 386 Enhanced mode with `HIMEM.SYS`, `DOS=HIGH,UMB`, `FCBSHIGH=`, `LASTDRIVEHIGH=`, `STACKSHIGH=` and `DEVICEHIGH=ANSI.SYS`, and `WIN /S` (Standard mode) runs, both without `EMM386.EXE`. `FILESHIGH=` has not been tested with Windows 3.1; use `FILES=` there.
- **`MEM` Switches:** Run `MEM /C` (`/CLASSIFY`) for a clear Conventional vs. Upper Memory table, `MEM /P` (`/PROGRAM`) for loaded program addresses, or `MEM /D` (`/DEBUG`) for the complete MCB, driver, and system-table dump.

---

## 7. DOS Kernel ABI, `VERSION=x.yy`, and `SETVER`

| Interface | Behavior |
|---|---|
| `CONFIG.SYS VERSION=x.yy` | Sets the DOS version `INT 21h AH=30h` reports (default `5.00`; e.g., `VERSION=7.10` for FAT32/LFN-aware DOS 7 tools); `x` is 1–99, `yy` up to two digits. Native CK-DOS 5 utilities accept `5.00–7.10`. |
| `INT 21h AH=30h` | Returns active DOS version (`5.00` or `VERSION=x.yy`), or the per-executable override configured in `SETVER.EXE`. |
| `INT 21h AX=3306h` | *Get True DOS Version*: always `BL=5, BH=0` (as in MS-DOS 5, `VERSION=` and `SETVER` do not change it), `DL=0`, and `DH=10h` when DOS is resident in HMA. |
| `INT 21h AH=52h` (`SysVars`) | List of Lists aligned to exact DOS 5.0 offsets (`+34h..+43h`: `SETVER`, A20 fix, HMA buffers, boot drive, 386 flag, extended memory KB). |
| `INT 21h AX=5802h / 5803h` | Queries or updates UMB MCB chain link state (`0` = unlinked, `1` = linked). |
| `INT 21h AX=4B05h` | *Set Execution State* hook for DOS 5 version-aware loaders. |
