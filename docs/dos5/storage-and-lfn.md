---
title: Disks, FAT32 & Long Filenames
description: Plain-English guide to CK-DOS 5.0's BIOS LBA (>8.4 GB disks), native pure-8086 FAT32 file system, disk utilities (FDISK, FORMAT, SYS, CHKDSK, SCANDISK, UNDELETE, UNFORMAT, ckmkimg), and hybrid VFAT Long Filenames (CKLFN.COM).
---
# Disks, FAT32 & Long Filenames

Traditional 1991 MS-DOS 5.0 was limited to **2 GB partitions**, **8.4 GB hard disks**, and **8.3 filenames** (`MYFILE.TXT`). `CK-DOS 5.0` lifts all three limits with 100% clean-room, pure-8086 code — while staying backward-compatible with classic DOS programs, Windows 3.1, and modern host operating systems (macOS, Linux, Windows).

| Capability | Classic 1991 MS-DOS 5.0 | `CK-DOS 5.0` |
|---|---|---|
| **Maximum Hard Disk Size** | 8.4 GB (CHS 1024-cylinder limit) | Design limit **2 TiB** via BIOS EDD LBA (`INT 13h AH=41h–43h`); tested to 17 GiB |
| **Maximum Partition Size** | 2 GB (FAT16) | Design limit **2 TiB** via native pure-8086 **FAT32** (`0Bh`/`0Ch`); tested to 17 GiB |
| **Partition Types Supported** | `01h`, `04h`, `05h`, `06h` | Adds **`0Bh`/`0Ch` (FAT32)**, **`0Eh` (LBA FAT16)**, **`0Fh` (LBA Extended / Chained EBR)** |
| **Filenames** | `8.3` uppercase only (`REPORT.TXT`) | **Up to 255 characters**, spaces & mixed case via **`CKLFN.COM`** (`0 B` low RAM in UMB!) |
| **Existing VFAT Disk Safety** | Classic DOS tools can corrupt LFN entries | Kernel skips `0x0F` LFN entries safely & cleans up orphan LFNs on 8.3 `DEL`/`REN`/`RD` |
| **Minimum CPU** | 8086 | **Pure 8086** (LBA, FAT32, and `CKLFN` all run on 8086/286/386+!) |

---

## 1. Plain-English Guide: FAT12, FAT16, FAT32 & LBA

### What Is a File System (FAT12 / FAT16 / FAT32)?
Every formatted disk keeps an index table (the **File Allocation Table**) tracking which clusters hold each file:
- **FAT12** — Used on floppy disks (`360 KB`–`1.44 MB`).
- **FAT16** — Classic hard-disk format for partitions from `16 MB` up to **`2 GB`**. Best choice if you want to install Windows 3.1 onto `C:`.
- **FAT32** — Modern DOS/Windows 95 OSR2+ format for partitions from **`33 MB`** up to a design limit of **`2 TiB`** (tested to 17 GiB), with much smaller clusters (less wasted disk space) and a growable root directory (no 512-file root limit!).

### What Is LBA vs. CHS?
- **CHS (Cylinder / Head / Sector)** is the 1981 IBM PC disk addressing scheme. It maxes out at 1024 cylinders (~504 MB on old BIOSes, ~7.84 GB with BIOS translation).
- **LBA (Logical Block Addressing)** simply numbers every 512-byte sector sequentially (`0, 1, 2, ...` up to 4 billion sectors = 2 TiB) via BIOS Extended Disk Services (`INT 13h AH=41h–43h`).
- `CK-DOS 5.0` asks the BIOS for LBA support (`INT 13h AH=41h`) before it uses it, at boot in `MSBOOT`/`MSBOOT32`, `MSLOAD`, and `IO.SYS`, and falls back to CHS on older machines and SCSI adapter BIOSes without the extensions. Sectors beyond the CHS limit then cannot be read, and the boot stops with its disk error message rather than reading the wrong sector.
- On FAT32, the boot loaders follow `BPB_ExtFlags` as the kernel does: with FAT mirroring disabled they read the active FAT it names rather than the first FAT.
- A chain of extended boot records that loops back to an EBR it has already passed ends there: each logical drive is installed once, whatever order the EBRs are in on disk.

---

## 2. Partitioning, Formatting & Checking FAT32 Disks

All disk tools of `CK-DOS 5.0` understand LBA hard disks (>8.4 GB) and native FAT32:

### Quick Workflow on a Blank Hard Disk Inside DOS
1. **Check disks & drive letters:**
   ```dos
   FDISK /STATUS
   ```
   Prints every hard disk, drive letter, size in MB, and file system (`FAT16` or `FAT32`) without opening interactive menus.
2. **Partition (or repair an MBR):**
   - Run `FDISK` interactively to create a Primary or Extended (`0Fh`) / Logical (`0Ch`) partition and mark the boot partition Active. Reboot after changing partitions.
   - Run `FDISK /MBR` (or `FDISK /MBR 2` for the second disk) to install clean-room LBA+CHS boot code into the Master Boot Record without touching your partition table.
3. **Format as bootable FAT32:**
   ```dos
   FORMAT C: /S /FS:FAT32 /V:CKDOS32
   ```
   - Partitions larger than **2 GB** format as FAT32 automatically; `/FS:FAT32` forces FAT32 on smaller partitions (33 MB+).
   - `/S` installs the clean-room 2-stage FAT32 boot loader (`MSBOOT32`) and copies `IO.SYS`, `MSDOS.SYS`, and `COMMAND.COM` so `C:` boots directly.
   - `/Q` performs an instant Quick Format on an existing FAT32 volume.
   - Without `/U`, `FORMAT` first saves what `UNFORMAT` needs to bring the old files back, see [below](#get-files-back-undelete-and-unformat).
4. **Make an already-formatted FAT32 drive bootable:**
   ```dos
   SYS C: D:
   ```
   Writes the FAT32 boot loader (`MSBOOT32`) while preserving the drive's BPB, FSInfo sector, and existing files, and copies `IO.SYS`, `MSDOS.SYS`, and `COMMAND.COM`.
5. **Check it:**
   ```dos
   SCANDISK C:
   ```

### Check and Repair: `SCANDISK` and `CHKDSK`

Both programs check FAT12, FAT16 and FAT32 drives, with or without long filenames.

| | `SCANDISK` | `CHKDSK` |
|---|---|---|
| Look only | `SCANDISK C: /CHECKONLY` | `CHKDSK C:` |
| Repair | `SCANDISK C:` asks at each error, `/AUTOFIX` does not ask | `CHKDSK C: /F` |
| Search for damaged places | yes, asks at the end or with `/SURFACE` | no |
| Files in pieces | `SCANDISK /FRAGMENT C:\DATA\*.*` | `CHKDSK C:\DATA\*.*` |
| Shows disk space and free memory | no | yes |

- Lost clusters, parts of files that belong to no file any more, become files named `FILE0000.CHK` and so on in the root directory, or free space. Both programs ask; with `/AUTOFIX` add `/NOSAVE` to free them without asking.
- `SCANDISK` keeps no undo disk: a repair cannot be taken back. Use `/CHECKONLY` first if the disk matters to you.
- Do not repair a disk while Windows runs.

### Get Files Back: `UNDELETE` and `UNFORMAT`

**A deleted file.** Use `UNDELETE` at once, because any new file can take the place of the deleted one:

```dos
UNDELETE /LIST
UNDELETE
UNDELETE C:\LETTERS\*.TXT /ALL
```

The first line shows the deleted files of the current directory, the second asks for each one whether you want it back. DOS keeps the name without its first letter, so `UNDELETE` asks for that letter. `/ALL` does not ask; the letter becomes `#`, as in `#ETTER.TXT`. A file that had a long name gets it back with its first letter, also without a question about it.

A file that was stored in several pieces may come back with wrong contents, so look at it before you rely on it.

**A formatted disk.** `FORMAT` without `/U` saves the boot sector, the FAT and the root directory in free space at the end of the disk. As long as you have written nothing new to it, `UNFORMAT` brings all files back to their old places, with their long names:

```dos
FORMAT A: /Q
UNFORMAT A: /J
UNFORMAT A:
```

`UNFORMAT A: /J` checks what `FORMAT` saved and writes nothing. `UNFORMAT A:` asks and then restores the disk.

| Situation | What happens |
|---|---|
| `FORMAT /U` was used | nothing is saved, and everything on a diskette is overwritten |
| There is not enough free space for the saved data | `FORMAT` says that the disk cannot be unformatted and asks whether to go on |
| `FORMAT /S`, and the system files do not fit beside the old files | `FORMAT` asks before it copies them |
| The empty disk is formatted once more | the older data is kept, and `UNFORMAT` still brings the files back |
| No saved data | `UNFORMAT A: /U` searches the disk for folders. Those of the root directory come back as `SUBDIR.1`, `SUBDIR.2` and so on; files of the root directory are not found, and files in several pieces can be cut off or deleted after a question. Try it with `/TEST` first, which writes nothing |

`UNFORMAT` also understands the data of `FORMAT` and `MIRROR` of MS-DOS 5 and 6, and their `UNFORMAT` that of CK-DOS on FAT12 and FAT16 disks. It does not restore partition tables.

### Creating Ready-to-Boot FAT32 Disk Images on Your Host Computer (`ckmkimg`)
You can build a bootable FAT32 hard-disk image directly on macOS, Linux, Windows (or inside DOS with `CKMKIMG.EXE`) — no loopback mounts or root privileges required:

```sh
# Create a 512 MB bootable FAT32 raw hard-disk image (use .vhd for Fixed VHD):
./build/ckmkimg hdd \
  --fs fat32 \
  --size-mb 512 \
  -l CKDOS32 \
  -b vm-stage/boot/dos5/MSBOOT32.BIN \
  -o fat32-disk.img \
  vm-stage/boot/dos5/IO.SYS=IO.SYS \
  vm-stage/boot/dos5/MSDOS.SYS=MSDOS.SYS \
  vm-stage/boot/dos5/COMMAND.COM=COMMAND.COM
```

Every FAT32 image written by `ckmkimg` and modified by `CK-DOS 5.0` passes host `/sbin/fsck_msdos -n` with zero errors or warnings and mounts directly on macOS, Linux, and Windows.

### File Sharing (`SHARE.EXE`) and FCBs on FAT32

`SHARE.EXE` (from `CONFIG.SYS` with `INSTALL=C:\DOS\SHARE.EXE`, or from `AUTOEXEC.BAT`) works on FAT12, FAT16 and FAT32 drives as in MS-DOS 5: `INT 21h AH=5Ch` byte-range locks, sharing modes that refuse conflicting opens with error `05h` (extended error `20h`/`21h`), and `INT 24h` for compatibility-mode and FCB conflicts. Every handle open on a FAT32 file sees its full 28-bit first cluster, including clusters another handle allocated after the file was opened.

Old programs that use FCBs (`INT 21h AH=0Fh`-`28h`) can read and write FAT32 files too, also when `FCBS=` is exhausted and DOS rebuilds a file's handle from the FCB: the FCB keeps the low 16 bits of the first cluster, as in MS-DOS 5, and DOS takes the high bits from the file's directory entry. As before, a file whose directory entry lies beyond sector 65,535 of the drive cannot be rebuilt that way; such an FCB then reports an error instead of touching another file's clusters.

---

## 3. Long Filenames (`CKLFN.COM`) Explained

### How the Hybrid Architecture Works
Instead of bloating the resident kernel for users who don't need Long Filenames, `CK-DOS 5.0` uses a **two-layer Hybrid Architecture**:

```mermaid
flowchart LR
    APP["DOS 7 App or COMMAND.COM (MD My Notes, INT 21h 71xxh)"]
    TSR["CKLFN.COM (UMB TSR, 0 B low RAM, INT 21h 7139h-71A8h)"]
    KRN["MSDOS.SYS Kernel (INT 2Fh CEh Cache Hook + 8.3 Orphan Cleanup)"]
    DISK["FAT12 / FAT16 / FAT32 Volume (Win95 / macOS / Linux Compatible)"]

    APP --> TSR
    TSR --> KRN
    KRN --> DISK
```

1. **Always-On Kernel Safety (`MSDOS.SYS`):**
   - Ignores VFAT `0x0F` directory entries safely during 8.3 directory scans (never misreads an LFN entry as a volume label or garbage filename).
   - Whether or not `CKLFN` is loaded, deleting, renaming, or removing a file/folder by its 8.3 short name automatically clears its associated `0x0F` LFN slots, also where they begin in an earlier cluster of the directory, so no orphan LFN entries are left behind.
   - Exposes a signature-gated cached directory/FAT/cluster hook (`INT 2Fh AH=CEh BX='CK'`) so `CKLFN.COM` works through DOS's own sector cache with zero cache incoherency.
2. **Optional UMB-Loadable Driver (`CKLFN.COM`, 14.3 KB):**
   - Loaded via `LH C:\DOS\CKLFN.COM` in `AUTOEXEC.BAT` -> uses **0 bytes of conventional RAM**!
   - Implements the standard Windows 95 / DOS 7 Long Filename API (`INT 21h AH=71h`: `7139h` MKDIR, `713Ah` RMDIR, `713Bh` CHDIR, `7141h` UNLINK, `7143h` CHMOD/size/timestamps, `7147h` GETCWD, `714Eh`/`714Fh`/`71A1h` FindFirst/Next/Close with LFN wildcards, `7156h` RENAME including case-only renames, `7160h` Short/Long/Canonical TRUENAME, `716Ch` Extended Open/Create, `71A0h` Get Volume Info, `71A6h` Get File Info by Handle, `71A7h` FILETIME conversion, `71A8h` Generate Short Name).
   - Stores long names on disk in Unicode (UTF-16) and shows them in the active code page (`CHCP`, `COUNTRY=`): 437, 850, 852, 860, 862, 863 and 865; a character the active code page lacks shows as `_`, and other code pages are read as 437. Upper case follows the country table, as for 8.3 names.
   - Automatically generates unique Windows-compatible 8.3 short aliases (`MYVERY~1.TXT`, `MYVERY~2.TXT`, ...) so older 8.3 programs can still open every file you create!
   - Unloads cleanly anytime via `CKLFN /U` and suspends automatically while Windows 3.x Enhanced Mode runs (`INT 2Fh 1605h/1606h`).

### Everyday Long-Filename Commands in `COMMAND.COM`
Once `CKLFN.COM` is loaded, `COMMAND.COM` automatically activates LFN support (and falls back cleanly to classic 8.3 behavior when `CKLFN` is not loaded). Wrap any name containing spaces in double quotes `"..."`:

```dos
MD "My Project Notes"
CD "My Project Notes"
CD
COPY C:\CONFIG.SYS "Backup Configuration File.txt"
TYPE "Backup Configuration File.txt"
REN "Backup Configuration File.txt" "Final Configuration Document.txt"
DIR
DIR /B
DEL "Final Configuration Document.txt"
```

`MOVE` and `DELTREE` take long names too. `MOVE` puts files into another folder or gives a folder a new name; `DELTREE` deletes a folder with everything in it:

```dos
CD \
COPY C:\CONFIG.SYS "Old Configuration.txt"
MOVE "Old Configuration.txt" "My Project Notes"
MOVE "My Project Notes" "Finished Project"
DELTREE "Finished Project"
```

Sample `DIR` output: the MS-DOS 5 listing (exact free space beyond 4 GB on FAT32), each entry with its 8.3 alias and its full Long Filename:

```text
 Volume in drive C is CKDOS5
 Volume Serial Number is 1988-0401
 Directory of C:\My Project Notes

.            <DIR>     12-18-26  12:06a .
..           <DIR>     12-18-26  12:06a ..
FINALC~1 TXT       170 12-18-26  12:06a Final Configuration Document.txt
        3 file(s)        170 bytes
                    49146880 bytes free
```

With or without `CKLFN`, `DIR` takes the MS-DOS 5 switches `/A[:]attr` (`H S D R A`, `-` negates), `/O[:]order` (`N E S D G`, `-` reverses), `/S`, `/B` (full paths with `/S`), `/L`, `/W` and `/P`, and presets from `SET DIRCMD=`; `/-x` turns a preset off. `/W` prints five names to a row with folders in brackets, `/S` ends with the total of all folders, and after a `/P` pause the listing names the folder it goes on with. Without `CKLFN` its output is that of MS-DOS 5; unlike there, a quoted argument and a folder with a trailing `\` (`DIR ONE\`) are accepted.

With `CKLFN` loaded:

- `DIR` adds each long name to its line. As in Windows 95, `/W` prints the 8.3 names, `/O:N`, `/O:E` and the folders of `/S` go by them, and `/L` leaves the long name beside an 8.3 name as it is.
- Redirection takes long and quoted names: `DIR >"My list.txt"`, `ECHO more >>"My list.txt"`, `SORT <"My list.txt"`. A new file keeps its lower case, as with `COPY`. Without `CKLFN` a quote in the name is a syntax error, as in MS-DOS 5.
- New names follow Windows 95: dots and blanks at the end are dropped (`MD notes.` makes `notes`), and `" * : < > ? |`, control characters or a name of a device (`REN A.TXT con`) are refused. A path longer than 259 characters is an error, never cut.
- `DEL` of a long wildcard asks for each file with `/P`, showing its full long path. Without `/P` it skips read-only files and reports `Access denied` only when nothing could be deleted, as the MS-DOS 5 FCB delete does.
- `COPY A+B dest`, `COPY`, `REN` and `MD` keep a lower-case or mixed-case 8.3 name as typed (`readme.txt` beside the alias `README.TXT`), as Windows 95 does; `REN readme.txt README.TXT` gives the upper-case name again. Without `CKLFN` names are upper-cased as in MS-DOS 5.
- `ATTRIB`, `COMP` and `FC` take long names in quotes; `UNDELETE` and `UNFORMAT` bring them back.
- `XCOPY`, `REPLACE`, `BACKUP`, `FIND` and `PRINT` work with the 8.3 names. `XCOPY` and `BACKUP` do not keep long names.
- `COPY` into a folder keeps the long name of every file, also with wildcards (`COPY *.txt D:\BACKUP`). A wildcard in the destination works on the 8.3 names: `COPY *.txt *.bak` turns `My letter.txt` into `MYLETT~1.BAK`. The messages of `COPY` and its overwrite question show 8.3 names. A `COPY` that fails before it writes leaves no empty file behind.

---

## 4. Compatibility Guide: `VERSION=5.00`, `6.22` and `7.10`

By default, `CK-DOS 5.0` reports **DOS `5.00`** so classic DOS 5 software and Windows 3.1 run without complaints — while FAT32 (`INT 21h 73xxh`) and `CKLFN` (`INT 21h 71xxh`) APIs are **always active** regardless of version number.

Add `VERSION=7.10` to `C:\CONFIG.SYS` only when a third-party DOS 7 utility explicitly checks for version 7.1+ before calling FAT32 or LFN APIs:

| Software / Environment | Recommended `VERSION=` | Notes |
|---|---|---|
| **All programs of CK-DOS 5** | Any from `5.00` to `7.10` | The version changes how some of them behave, see below. |
| **Windows 3.1 / WfW 3.11** | Keep default (`5.00`) | Keep `C:\WINDOWS` on FAT16 and use `FILES=`; `EMM386.EXE` is optional. |
| **DOS 7 / Win9x FAT32 & LFN tools** (e.g., DJGPP / GCC, 4DOS, Volkov/DOS Navigator, DOS zip tools) | `VERSION=7.10` + `LH CKLFN` | `INT 21h AH=30h` reports `7.10`; `AX=3306h` keeps the true version `5.00`, as in MS-DOS 5. |
| **Vintage DOS 3.3 / 4.0 tools** | Default (`5.00`) + `SETVER` | Use `SETVER TOOL.EXE 4.00` for per-program version spoofing. |
| **Host macOS / Linux / Windows / Windows 95–98 dual-boot** | Any | Standard `FATGEN103` FAT32 + VFAT UCS-2 LFNs; passes `/sbin/fsck_msdos -n` with 0 errors. |

`VERSION=` also chooses how `COPY`, `XCOPY`, `DIR`, `FORMAT`, `CHKDSK` and other commands behave (MS-DOS 5, MS-DOS 6.22 or Windows 95), and `CKLFN` changes which files `*` and `?` match. [DOS Versions Compared](dos-versions.md) explains both.

---

## 5. Developer Reference: Kernel FAT32 & LFN APIs

| Interrupt / Function | Purpose |
|---|---|
| `INT 21h AX=7300h` | Get/Set Drive Lock Flags |
| `INT 21h AX=7302h` | Get Extended Drive Parameter Block (61-byte FAT32 DPB) |
| `INT 21h AX=7303h` | Get Extended Free Disk Space (32-bit cluster counts, >2 GB exact) |
| `INT 21h AX=7304h` | Set DPB for Formatting / FSInfo Sync |
| `INT 21h AX=7305h` | Extended Absolute Disk Read/Write (32-bit LBA sectors) |
| `INT 21h AX=440Dh` Cat `48h` | FAT32 Generic Disk IOCTLs (`4Ah`/`6Ah` Lock, `4Bh`/`6Bh` Unlock, `60h` Ext BPB, `66h` Media ID, `6Ch` Lock State, `71h` First Cluster) |
| `INT 21h AH=71h` (via `CKLFN.COM`) | Full VFAT Long Filename API (`7139h`, `713Ah`, `713Bh`, `7141h`, `7143h`, `7147h`, `714Eh`/`4Fh`/`A1h`, `7156h`, `7160h`, `716Ch`, `71A0h`, `71A6h`, `71A7h`, `71A8h`) |
| `INT 2Fh AH=CEh BX=434Bh` | CK-DOS 5 internal kernel hook (`CE00h` probe, `CE01h–06h` cached dir/FAT/alloc for `CKLFN`, `CE10h` late UMB publish, `CE11h` `VERSION=`, `CE20h` `CKLFN` presence) |
