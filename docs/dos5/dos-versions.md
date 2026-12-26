---
title: DOS Versions Compared
description: How MS-DOS 5, MS-DOS 6.22 and Windows 95 differ in their commands, which of them CK-DOS 5.0 follows, and how VERSION= in CONFIG.SYS chooses between them.
---
# DOS Versions Compared

The commands of MS-DOS changed between versions: MS-DOS 6.22 asks before `COPY` overwrites a file, MS-DOS 5 does not. `CK-DOS 5.0` behaves like **MS-DOS 5** unless you choose otherwise. One line in `CONFIG.SYS` chooses the behaviour of **MS-DOS 6.22**, the last MS-DOS sold on its own, or of the DOS in **Windows 95**.

## Which Version Should I Use?

| You want | Line in `C:\CONFIG.SYS` |
|---|---|
| MS-DOS 5 behaviour, old batch files, Windows 3.1 | none (`5.00` is the default) |
| The commands of MS-DOS 6.22: a question before `COPY` or `XCOPY` overwrites a file, readable numbers (`1,234,567`), its `MEM`, two seconds for `F5` and `F8` at the start | `VERSION=6.22` |
| Programs that ask for DOS 7 before they use FAT32 or long filenames, and `DIR` as in Windows 95 | `VERSION=7.10` |

Restart after the change; `VER` shows the version in use. `CONFIG.SYS` accepts `5.00` to `7.10`. Any other number is reported as an unrecognized command and the version stays `5.00`.

If only the overwrite question matters to you, keep the default version and put `SET COPYCMD=/-Y` (always ask) into `AUTOEXEC.BAT`. `SET COPYCMD=/Y` turns the question off in every version.

> **Note:** `VERSION=` does not switch FAT32 or long filenames on or off. Both work in every version; long filenames need `CKLFN`. See [Disks, FAT32 & Long Filenames](storage-and-lfn.md).

## What `VERSION=` Changes

### Commands

| | `5.00` to `6.19` (default `5.00`) | `6.20` to `6.99` | `7.00` to `7.10` |
|---|---|---|---|
| Model | MS-DOS 5 | MS-DOS 6.22 | MS-DOS 6.22, with the `DIR` of Windows 95 |
| `COPY` or `XCOPY` onto an existing file | overwrites it | asks `Overwrite B (Yes/No/All)?` | asks |
| Numbers in `DIR`, `CHKDSK` and `FORMAT` | `12345` | `12,345` | `12,345` |
| Last lines of `DIR` | files and folders counted together | files and folders counted together | `file(s)` and `dir(s)` counted apart |
| `/?` and `HELP` | without the switches of 6.x | with them | with them |

From `6.20` on these commands also work differently. In this table `7.10` is the same as `6.22`:

| Command | `VERSION=5.00` | `VERSION=6.22` |
|---|---|---|
| `CHKDSK` | errorlevel `0`, also if there are errors | errorlevel `255` if errors were found, also if `/F` repaired them; `0` if `/F` only freed lost clusters |
| `DISKCOPY /M` | not known | accepted |
| `DOSKEY`, `SHARE` | say that they are installed | say nothing when they load |
| `FIND` | errorlevel `0`, also if nothing was found or a file is missing | `0` found, `1` not found, `2` a file could not be read |
| `FORMAT` | tests bad clusters again; no `/C` | keeps bad clusters marked; `/C` tests them again |
| `LH` with a wrong switch | `Invalid switch` | `Unrecognized switch`, or `A bad UMB number has been specified` |
| `MEM` | report of MS-DOS 5; `/P` lists the programs, `/D`, `/C` | report of MS-DOS 6.22; `/C`, `/D`, `/F`, `/M name`; `/P` waits after each screen |
| `SYS` without room for `COMMAND.COM` | reports it, then `System transferred`, errorlevel `0` | errorlevel `1` |
| `XCOPY /E` | needs `/S` as well | includes `/S` |

The separator in the numbers is the one of your country: with `COUNTRY=049,,C:\DEV\COUNTRY.SYS` it is `12.345`. The report of `CHKDSK` on a FAT32 disk has no separators.

### Start of the PC

| | `VERSION=5.00` | `VERSION=6.22` |
|---|---|---|
| Start | no message, no waiting; `F5` and `F8` count if you press them before CK-DOS starts | `Starting CK-DOS...` and two seconds for `F5` or `F8` |
| `PATH` and `PROMPT` if neither file sets them | empty, `C>` | `C:\DOS` (if it exists), `$P$G` |
| `SHELL=` names a program that does not exist | the PC stops with `Bad or missing Command Interpreter` | the same message, then `C:\COMMAND.COM` starts |
| `INSTALL=` starts a program that does not stay in memory | the program runs, then `Error in CONFIG.SYS line` follows | the program runs |

### When the Overwrite Question Appears

From `6.20` on, `COPY` and `XCOPY` ask only when you type them at the prompt. As in MS-DOS 6.22, they do **not** ask in a batch file, in `FOR`, or in `COMMAND /C`, so existing batch files keep working. The first of these that applies decides:

1. `/Y` (do not ask) or `/-Y` (ask) on the command line.
2. The variable `COPYCMD`: `/Y` means do not ask, any other value means ask.
3. The version, as in the table above.

The question goes to the screen even if you redirect the output of the command, as with `COPY A B >NUL`.

## The Same in Every Version

These commands and additions of MS-DOS 6.22 do not get in the way of MS-DOS 5 habits, so CK-DOS always has them:

| Command | Use |
|---|---|
| `MOVE`, `DELTREE`, `CHOICE` | move files and rename folders, delete a folder with its contents, ask for a key in a batch file |
| `SCANDISK` | check and repair disks, see [Checking and Repairing](storage-and-lfn.md#check-and-repair-scandisk-and-chkdsk) |
| `UNDELETE`, `UNFORMAT` | bring back deleted files and formatted disks, see [Getting Files Back](storage-and-lfn.md#get-files-back-undelete-and-unformat) |

`/?` and `HELP` list the following switches only from `6.20` on, but they always work:

| Command | Addition | Effect in CK-DOS |
|---|---|---|
| `COPY`, `XCOPY` | `/Y`, `/-Y`, `COPYCMD` | as in MS-DOS 6.22 |
| `COMMAND` | `/K command`; `/Y` with `/C` or `/K` | runs the command and stays; asks before each line of a batch file |
| `DIR` | `/C`, `/CH`, `/O:C` (compression ratio) | accepted, no effect: there are no compressed drives |
| `LH` | `/L:region`, `/S` before the program | accepted, no effect: CK-DOS picks the memory block itself |

So do these parts of the startup files:

| Where | Addition | Effect in CK-DOS |
|---|---|---|
| `CONFIG.SYS` | `[MENU]`, `[COMMON]` and other blocks, `MENUITEM=`, `SUBMENU=`, `MENUDEFAULT=`, `MENUCOLOR=`, `INCLUDE=` | start menus, see [Start Menu](configuration-recipes.md#8-start-menu-one-pc-several-setups) |
| `CONFIG.SYS` | `SET`, `NUMLOCK=`, `SWITCHES=/N` and `/F`, a question for one line as in `DEVICE?=` | as in MS-DOS 6.22, see [CONFIG.SYS Commands](configuration-recipes.md#configsys-commands) |
| `CONFIG.SYS` | `DEVICEHIGH /L:region=` | `/L:0` loads the driver into conventional memory; other regions have no effect |
| Start of the PC | `F5`, `F8`, Shift | skip both startup files, or confirm each line |

The programs that MS-DOS 6.22 no longer installs, such as `BACKUP`, `COMP`, `EDLIN`, `JOIN` and `RECOVER`, stay available with `VERSION=6.22` and work as in MS-DOS 5.

## Wildcards: `*` and `?`

Here MS-DOS 5 and 6.22 agree with each other, and Windows 95 differs. In CK-DOS the choice depends on whether `CKLFN` is loaded, not on `VERSION=`.

| | MS-DOS 5 and 6.22; CK-DOS without `CKLFN` | Windows 95; CK-DOS with `CKLFN` |
|---|---|---|
| `*` | everything after it in the name or extension is ignored | the text after it counts |
| `?` | one character, or none at the end of the name or extension | exactly one character |
| `DIR *1.TXT` | lists every `.TXT` file | lists `A1.TXT`, not `A2.TXT` |
| `DEL *1.TXT` | **deletes every `.TXT` file** | see below |

With `CKLFN` loaded, `DEL`, `REN`, `COPY`, `MOVE`, `DELTREE` and `ATTRIB` act on exactly the files that `DIR` lists for the same pattern, whether it matches their short or their long name. To see what `DEL` will delete, type `DIR` with the same pattern first. A pattern without an extension is the exception: as in MS-DOS, `DIR A*` means `A*.*`, while `DEL A*` only takes files without an extension.

`FOR`, `IF EXIST`, `XCOPY` and `REPLACE` follow the MS-DOS rule in every case, as they do in Windows 95.

## What CK-DOS Does Differently on Purpose

CK-DOS follows MS-DOS closely, but not where MS-DOS loses data or where its answer helps nobody. A batch file or a book may expect the behaviour of MS-DOS, so here are the differences you can notice.

### Prompt and Batch Files

| Command | MS-DOS | CK-DOS |
|---|---|---|
| `DIR SUB\` | `Invalid directory` | lists the directory `SUB`, as Windows 95 does |
| Names in quotes: `DIR "A.TXT"`, `ATTRIB "A.TXT"` | an error, or a list of all files | the file `A.TXT`, also without `CKLFN` |
| `TRUENAME /?` | takes `/?` for a file name | shows help. `/?` in quotes is never help |
| `LH /L:1` and `LH /S` in version 5.00 | `Invalid switch` | accepted |

### Files

| Command | MS-DOS | CK-DOS |
|---|---|---|
| `XCOPY /S` with an empty folder | 5.00: errorlevel `1`, although all files were copied | errorlevel `0` |
| `MOVE` onto the same file under another drive letter (`SUBST`) | deletes the file | refuses: `Source and destination are the same` |
| `MOVE D E\F`, where `D` is a folder and `F` a file in another folder | fails, and `F` is deleted | fails, and `F` stays |
| `MOVE` over a file on another drive that is too full | the old file is lost | the old file stays |
| `MOVE`, `DELTREE`: `F7` as answer to a question | counts as `A` (All) | is ignored |
| `MOVE`, `DELTREE`, `CHOICE` with answers from a file that ends too early | wait forever | end |
| `FIND /C`, `FIND /N` with several files | count wrong in a file after one of more than 255 lines | count right |
| `COMP A.TXT/A B.TXT`, `COMP DIR1\ DIR2\` | the names are not found | work |
| `EXPAND` with an error | 6.22: errorlevel `0` | errorlevel `1`; the output of a damaged file is deleted |

### Disks

| Command | MS-DOS | CK-DOS |
|---|---|---|
| `FORMAT` of an empty disk that was formatted before | replaces the saved data, so `UNFORMAT` brings back an empty disk | says `The disk is empty; its older UNFORMAT information is kept.`; `UNFORMAT` brings back the files |
| Place of the data for `UNFORMAT` | first free clusters, which new files overwrite first | end of the disk |
| `UNFORMAT /PARTN`, `MIRROR` | save and restore the partition table | not available; keep the output of `FDISK /STATUS` on paper |
| `UNDELETE` with `/LOAD`, `/S`, `/T` and others | a resident part records deleted files | not available. `UNDELETE` uses what DOS leaves in the directory, and finds long names too |
| `UNDELETE` on a `SUBST` drive | refused | works |
| `SCANDISK` | can write an undo disk | no undo disk, `/UNDO` is refused; use `/CHECKONLY` to look before you repair |
| `CHKDSK` in 6.22 | recommends `SCANDISK` each time | reports the disk only |
| `FDISK /MBR 7` without a disk 7 | `Invalid parameter`, errorlevel `0` | the same message, errorlevel `1` |
| `FDISK /STATUS` | | has a column `System` with the file system |

`BACKUP` is safer in these points. MS-DOS and CK-DOS can restore each other's backups:

- If source and target are the same disk through `SUBST` or `ASSIGN`, both refuse. MS-DOS has erased the root directory of the target by then; CK-DOS checks first.
- A file that needs three or more diskettes is saved whole. MS-DOS can lose a part of it without an error.
- If the list of files on the diskette is full, CK-DOS asks for the next one. MS-DOS goes on and reports success.
- If a diskette is still full after its root directory was erased, CK-DOS ends with `Target cannot be used for backup` and errorlevel `4`. MS-DOS asks for one diskette after the other.

### Memory, Country and Devices

| Part | MS-DOS | CK-DOS |
|---|---|---|
| `EMM386 OFF` | works if nothing uses its memory | always refused |
| `EMM386.EXE` switches `A=`, `B=`, `D=`, `H=`, `L=`, `WIN=`, `ROM=` and others | reserve or limit memory | accepted without effect. To leave more extended memory free, give the size of the expanded memory, as in `EMM386.EXE 1024 RAM` |
| `HIMEM.SYS` switches such as `/MACHINE:` and `/TESTMEM:` | adapt it to the PC | accepted without effect |
| Disk cache | 6.22: `SMARTDRV.EXE` | `SMARTDRV.SYS`, as in MS-DOS 5. It writes to the disk at once and does not cache partitions that need LBA |
| `COUNTRY=` formats | 5.00 and 6.22 differ for some countries | those of 6.22 in every version, for example `12/26/26` for `001` and `26/12/26` for `033` |
| `COUNTRY=` without a code page | 5.00: `437` for Germany | `850` for Germany, as in 6.22 |
| `KEYB` | 5.00 has fewer layouts | those of 6.22 in every version, with `PL`, `HU`, `CZ`, `SL`, `YU`, `BR` and `JP` |
| `GRAPHICS` for a second printer type | 5.00: `Unable to reload with profile supplied` after an HP printer | changes to the new type |
| `SETVER` | takes any name; the first list of programs differs in 6.22 | refuses names such as `A..`; the first list is that of 5.00 |
| `DEBUG`, command `W`, when the disk is too full | can delete the old file | `Insufficient space on disk`; the old file stays |

The default code page also decides how accented letters in file names are capitalized. It is `850` instead of the `437` of MS-DOS 5 for `031`, `033`, `039`, `044`, `046` and `049`, and instead of `863` for `002`; for `081` it is `437` instead of `932`. To keep the old one, name it: `COUNTRY=049,437,C:\DEV\COUNTRY.SYS`.

`EDIT`, `HELP`, `QBASIC` and `DOSSHELL` are programs of CK-DOS with their own screens and texts. `EDIT` does not need `QBASIC.EXE`. `DOSSHELL` always uses text mode and does not switch between running programs.

## Not Part of CK-DOS

`VERSION=6.22` changes how commands behave; it does not add programs. A batch file or a program that checks for version 6 and then calls one of these will not find it:

| Missing | Use instead |
|---|---|
| `DEFRAG` | `SCANDISK /FRAGMENT C:\*.*` shows which files are in pieces |
| `MEMMAKER` | the [Configuration Recipes](configuration-recipes.md) |
| `SMARTDRV.EXE` | `DEVICE=C:\DEV\SMARTDRV.SYS` in `CONFIG.SYS` |
| `MSBACKUP` | `BACKUP` and `RESTORE` |
| `MSCDEX` | the `MSCDEX.EXE` that came with your CD-ROM drive or DOS; CK-DOS has the interface for it |
| `MIRROR` | `FORMAT` saves the data for `UNFORMAT` itself |
| `FASTHELP` | `HELP`, or a command with `/?` |
| `INSTALLHIGH=` in `CONFIG.SYS` | `LH` in `AUTOEXEC.BAT` |
| `DBLSPACE`, `DRVSPACE` | a larger disk: FAT32 drives can be over 2 GB |
| `MSAV`, `VSAFE`, `INTERLNK`, `INTERSVR`, `POWER`, `MSD`, `EGA.SYS`, `MSHERC` | nothing |

## Other Ways to Set a Version

- For one old program: `SETVER TOOL.EXE 4.00`, with `DEVICE=C:\DOS\SETVER.EXE` in `CONFIG.SYS`. Only that program sees the other version.
- For programmers: `INT 21h AH=30h` returns the version set with `VERSION=` or `SETVER`; `AX=3306h` always returns the true version `5.00`, as in MS-DOS 5.

## Where These Facts Come From

The behaviour of MS-DOS 5.00, MS-DOS 6.22 and Windows 95 on this page was recorded by running the real systems. There is no real DOS 7.10 on its own to compare with: from `7.00` on, only `DIR` follows Windows 95, everything else follows MS-DOS 6.22.
