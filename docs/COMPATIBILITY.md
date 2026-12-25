# Compatibility & Verification Status

`CK-DOS Base` builds and verifies both **`CK-DOS 5.0`** (`os/ck-dos-5`) and **`CK-DOS 4.0`** (`third_party/ms-dos-4`) 100% from source on Linux, macOS, and Windows with zero historical DOS binary dependencies.

## Completed Native & Self-Hosting Capabilities

- **C89 Compiler (`ckcl`):** Small (`-AS`) and Medium (`-AM`) memory models, software IEEE-754 single/double floating-point (`-FPa`), `__far` / `__near` / `__interrupt` qualifiers, and clean-room `SLIBCE.LIB` + `MLIBCE.LIB` + 21 standard headers.
- **MASM-Compatible Assembler (`ckmasm`):** Full 8086/286/386 OMF object generation verified byte-for-byte across all 311 standalone MS-DOS 4.00 assembly objects plus all `CK-DOS 5.0` kernel/driver/DOSUI modules.
- **OMF Linker, Librarian & Converters (`cklink`, `cklib`, `ckexe2bin`, `cknmake`):** `.DOSSEG` segment ordering, `.LIB` dictionary generation, flat `.COM`/`.SYS` conversion, and `MAKEFILE` execution.
- **Disk & Release Media Packager (`ckmkimg`, `ckdist`):** Bootable FAT12 floppies (`360k`–`1440k`), MBR-partitioned FAT16 and **FAT32** LBA Fixed `.VHD`/raw hard disks, El-Torito bootable `.ISO` images, `.ZIP` archives, and deterministic reference documentation generation (`ckdist gen-docs`).
- **`CK-DOS 4.0` Byte-Exact Gate:** All **654** SHA-256 checksums in `docs/build-manifest.json` are verified byte-for-byte on every CI push across Ubuntu, macOS, Windows, and `ckgit@rpi4`.
- **`CK-DOS 5.0` High-Memory, Storage, LFN & TUI Suite:**
  - **Memory:** Clean-room `HIMEM.SYS`, `EMM386.EXE` (EMS 4.0 `RAM`/`NOEMS`, UMBs, VCPI 1.0, VDS, Ring-0 idle `HLT`, Windows 3.1 386 Enhanced and Standard mode, DOS/4GW through VCPI), `DOS=HIGH,UMB` relocating `IO.SYS` `Bios_Code`, `MSDOS.SYS`, `BUFFERS=`, and `COMMAND.COM` to HMA (`635,792` B free in CK-DOS/VM; `638,384` B with `FCBSHIGH=`/`LASTDRIVEHIGH=`/`STACKSHIGH=`; `625,760` B with full FAT32 + `EMM386 RAM` + `ANSI.SYS` + `DOSKEY` + `CKLFN`, measured on an older build; Windows 3.1 runs with or without `EMM386.EXE`, see `docs/dos5/configuration-recipes.md`), and `MEM /C /D /P`.
  - **Storage & Long Filenames:** BIOS EDD LBA (>8.4 GB disks, `0Eh`/`0Fh` chained EBRs), native pure-8086 FAT32 (`MSBOOT32`, `0Bh`/`0Ch`, `INT 21h 7300h–7305h`, `440Dh 48xxh`, FSInfo sync, verified up to 17 GiB), `CONFIG.SYS VERSION=x.yy`, FAT32+LBA `FDISK`/`FORMAT`/`SYS`/`CHKDSK`, and hybrid VFAT Long Filenames (`LH CKLFN.COM` in UMB using 0 B low RAM + kernel `INT 2Fh AH=CEh` cache hook & 8.3 orphan cleanup + LFN-aware `COMMAND.COM`), verified with `/sbin/fsck_msdos -n` (`rc=0`).
  - **Command Behaviour:** `COPY`, `XCOPY`, `DEL`, `REN` and `DIR` follow MS-DOS 5; `VERSION=6.22` or `7.10` chooses MS-DOS 6.22 or the `DIR` of Windows 95. Differences and exceptions: [DOS Versions Compared](dos5/dos-versions.md).
  - **Applications & CLI:** **CK Basic** (`QBASIC.EXE`), **CK Edit** (`EDIT.COM`), **CK Help** (`HELP.COM`), **CK-DOS Shell** (`DOSSHELL`), `DOSKEY.COM`, `SETVER.EXE`, `LOADFIX.COM`, `EXPAND.EXE`, and `/?` help with syntax and parameters for every command.
