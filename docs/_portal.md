Welcome to **CK-DOS Base** — an open-source, MIT-licensed 16-bit DOS platform and zero-blob native C/C++20 cross-toolchain (`ckcl`, `ckmasm`, `cklink`, `cklib`, `cknmake`, `ckexe2bin`, `ckmkimg`, `ckdist`) that compiles **two complete 16-bit operating systems** 100% from source on Linux, macOS, and Windows:

| Feature | **CK-DOS 5.0** (`os/ck-dos-5/`) | **CK-DOS 4.0 & SDK** (`third_party/ms-dos-4/`) |
|---|---|---|
| **Target Era & Role** | Modernized clean-room DOS with FAT32, LBA, EMM386, Long Filenames & TUI suite | Frozen 1988 MS-DOS 4.00 byte-exact reference & SDK manual |
| **Free Conventional RAM** | **620–623 KB** (`635,760`–`638,352` B: `HIMEM` + `DOS=HIGH,UMB` + `*HIGH=`), **610 KB** with `EMM386 RAM` + `CKLFN` | ~540–572 KB conventional memory |
| **Storage & Filenames** | BIOS EDD **LBA** (>8.4 GB), native pure-8086 **FAT32** (design limit 2 TiB; tested to 17 GiB), **`CKLFN.COM`** 255-char Long Filenames (0 B low RAM in UMB) | Classic CHS FAT12 / FAT16 (8.3 filenames) |
| **Command Behaviour** | MS-DOS 5 by default; MS-DOS 6.22 or Windows 95 `DIR` with `VERSION=` | MS-DOS 4.00 |
| **Check & Recover** | `SCANDISK`, `CHKDSK`, `UNDELETE`, `UNFORMAT` (FAT12/16/32 and long names) | `CHKDSK`, `RECOVER` |
| **Full-Screen TUI Apps** | **CK Basic** (`QBASIC.EXE`), **CK Edit** (`EDIT.COM`), **CK Help** (`HELP.COM`), **CK-DOS Shell** (`DOSSHELL`) | Classic line-oriented `EDLIN.COM` & `SELECT` installer |
| **Memory & CLI Tools** | `HIMEM.SYS`, `EMM386.EXE` (EMS 4.0/UMB/VCPI/VDS), `DOS=HIGH,UMB`, `*HIGH=`, `VERSION=x.yy`, `DOSKEY`, `SETVER`, `LOADFIX`, `EXPAND`, `MOVE`, `DELTREE`, `CHOICE`, start menus in `CONFIG.SYS`, universal `/?` | `XMA2EMS.SYS` / `XMAEM.SYS` EMS 4.0, `SHARE.EXE`, `FASTOPEN.EXE`, `APPEND.EXE`, **654/654** SHA-256 build gate |
| **Bootable Media** | `2×1.44 MB` set, `3×720 KB` set, `32 MB` VHD, custom FAT32 HDD (`ckmkimg`), El-Torito ISO, ZIP | `1.44 MB` floppy, `2×720 KB` set, `32 MB` VHD, El-Torito ISO, ZIP |

Choose a manual below — or switch between **CK-DOS 5.0** and **CK-DOS 4.0 & SDK** at any time using the site selector next to the **CK-DOS** emblem in the header.
