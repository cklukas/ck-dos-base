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
| A question before `COPY` or `XCOPY` overwrites a file, and `DIR` with readable numbers (`1,234,567`) | `VERSION=6.22` |
| Programs that ask for DOS 7 before they use FAT32 or long filenames, and `DIR` as in Windows 95 | `VERSION=7.10` |

Restart after the change; `VER` shows the version in use. `CONFIG.SYS` accepts `5.00` to `7.10`. Any other number is reported as an unrecognized command and the version stays `5.00`.

If only the overwrite question matters to you, keep the default version and put `SET COPYCMD=/-Y` (always ask) into `AUTOEXEC.BAT`. `SET COPYCMD=/Y` turns the question off in every version.

> **Note:** `VERSION=` does not switch FAT32 or long filenames on or off. Both work in every version; long filenames need `CKLFN`. See [Disks, FAT32 & Long Filenames](storage-and-lfn.md).

## What `VERSION=` Changes

| | `5.00` to `6.19` (default `5.00`) | `6.20` to `6.99` | `7.00` to `7.10` |
|---|---|---|---|
| Model | MS-DOS 5 | MS-DOS 6.22 | MS-DOS 6.22, with the `DIR` of Windows 95 |
| `COPY` or `XCOPY` onto an existing file | overwrites it | asks `Overwrite B (Yes/No/All)?` | asks |
| Numbers in `DIR` | `12345` | `12,345` | `12,345` |
| `/?` and `HELP` | without the switches of 6.x | with them | with them |
| Last lines of `DIR` | files and folders counted together | files and folders counted together | `file(s)` and `dir(s)` counted apart |
| Start | no message, no waiting; `F5` and `F8` count if you press them before CK-DOS starts | `Starting CK-DOS...` and two seconds for `F5` or `F8` | as `6.20` |
| `PATH` and `PROMPT` if neither file sets them | empty, `C>` | `C:\DOS` (if it exists), `$P$G` | as `6.20` |
| Version that programs see (`INT 21h AH=30h`) | as set | as set | as set |

The separator in the numbers is the one of your country: with `COUNTRY=049,,C:\DOS\COUNTRY.SYS` it is `12.345`.

### When the Overwrite Question Appears

From `6.20` on, `COPY` and `XCOPY` ask only when you type them at the prompt. As in MS-DOS 6.22, they do **not** ask in a batch file, in `FOR`, or in `COMMAND /C`, so existing batch files keep working. The first of these that applies decides:

1. `/Y` (do not ask) or `/-Y` (ask) on the command line.
2. The variable `COPYCMD`: `/Y` means do not ask, any other value means ask.
3. The version, as in the table above.

The question goes to the screen even if you redirect the output of the command, as with `COPY A B >NUL`.

## The Same in Every Version

These additions of MS-DOS 6.22 do not get in the way of MS-DOS 5 habits, so CK-DOS always accepts them. `/?` and `HELP` list them only from `6.20` on:

| Command | Addition | Effect in CK-DOS |
|---|---|---|
| `COPY`, `XCOPY` | `/Y`, `/-Y`, `COPYCMD` | as in MS-DOS 6.22 |
| `COMMAND` | `/K command`; `/Y` with `/C` or `/K` | runs the command and stays; asks before each line of a batch file |
| `CONFIG.SYS` | `[MENU]`, `[COMMON]` and other blocks, `MENUITEM=`, `SUBMENU=`, `MENUDEFAULT=`, `MENUCOLOR=`, `INCLUDE=` | start menus, see [Start Menu](configuration-recipes.md#8-start-menu-one-pc-several-setups) |
| `CONFIG.SYS` | `SET`, `NUMLOCK=`, `SWITCHES=/N` and `/F`, a question for one line as in `DEVICE?=` | as in MS-DOS 6.22 |
| Start of the PC | `F5`, `F8`, Shift | skip both startup files, or confirm each line |
| `DIR` | `/C`, `/CH`, `/O:C` (compression ratio) | accepted, no effect: there are no compressed drives |
| `LH` | `/L:region`, `/S` before the program | accepted, no effect: CK-DOS picks the memory block itself. A mistake in them is reported in the words of the chosen version |
| `VER` | `/R` | shows the revision and whether DOS is in the HMA |

## Wildcards: `*` and `?`

Here MS-DOS 5 and 6.22 agree with each other, and Windows 95 differs. In CK-DOS the choice depends on whether `CKLFN` is loaded, not on `VERSION=`.

| | MS-DOS 5 and 6.22; CK-DOS without `CKLFN` | Windows 95; CK-DOS with `CKLFN` |
|---|---|---|
| `*` | everything after it in the name or extension is ignored | the text after it counts |
| `?` | one character, or none at the end of the name or extension | exactly one character |
| `DIR *1.TXT` | lists every `.TXT` file | lists `A1.TXT`, not `A2.TXT` |
| `DEL *1.TXT` | **deletes every `.TXT` file** | see below |

With `CKLFN` loaded, `DEL`, `REN` and `COPY` act on exactly the files that `DIR` lists for the same pattern, whether it matches their short or their long name. To see what `DEL` will delete, type `DIR` with the same pattern first. A pattern without an extension is the exception: as in MS-DOS, `DIR A*` means `A*.*`, while `DEL A*` only takes files without an extension.

`FOR`, `IF EXIST`, `ATTRIB`, `XCOPY` and `REPLACE` follow the MS-DOS rule in every case, as they do in Windows 95.

## What CK-DOS Does Differently on Purpose

- `DIR SUB\` lists the directory `SUB`, as in Windows 95. MS-DOS 5 and 6.22 answer `Invalid directory`.
- `XCOPY FILE FILE` with `VERSION=6.22` prints the name of the file before `File cannot be copied onto itself`, as MS-DOS 5 does; MS-DOS 6.22 leaves the name out.
- `TRUENAME /?` shows help; MS-DOS takes `/?` for a file name. `/?` in quotes is never help. `SORT`, `LABEL`, `EXPAND`, `EMM386` and `HELP` accept `/?` behind other parameters too.

## Not Part of CK-DOS

`VERSION=6.22` changes how the existing commands behave; it does not add programs. Of those that were new in MS-DOS 6, CK-DOS has `MOVE`, `DELTREE`, `CHOICE`, `UNDELETE` and `SCANDISK`, in every version. It does not have `DEFRAG`, `MEMMAKER`, `DBLSPACE`/`DRVSPACE`, `MSBACKUP`, `MSAV`, `INTERLNK`, `POWER` and `MSD`. A batch file or program that checks for version 6 and then calls one of them will not find it.

## Other Ways to Set a Version

- For one old program: `SETVER TOOL.EXE 4.00`, with `DEVICE=C:\DOS\SETVER.EXE` in `CONFIG.SYS`. Only that program sees the other version.
- For programmers: `INT 21h AH=30h` returns the version set with `VERSION=` or `SETVER`; `AX=3306h` always returns the true version `5.00`, as in MS-DOS 5.

## How This Is Checked

The behaviour on this page was recorded on real MS-DOS 5.00, MS-DOS 6.22 and Windows 95 systems. The same commands run on CK-DOS in the test suite of CK-DOS/VM (`tests/kernel/test_ckdos5_compat.py`), and the output must match those recordings.
