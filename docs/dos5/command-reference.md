---
title: Command Reference
description: Auto-generated encyclopedia of all 71 CK-DOS 5.0 commands, full-screen DOSUI applications, and memory utilities.
---
# CK-DOS 5.0 Command Reference

> [!NOTE]
> Auto-generated deterministically by `ckdist gen-docs` from `os/ck-dos-5/src/CMD/HELP/topics.json` (`be4e87c1afaa`, 71 topics). Run `ckdist gen-docs --check` in CI to verify synchronization.

Every CK-DOS 5.0 internal command and external utility supports `COMMAND /?` for concise inline usage and `HELP [topic]` for the full-screen **CK Help** (`HELP.COM`) hyperlinked browser.

## Quick Index

| Command | Summary |
|---|---|
| [`ATTRIB`](#attrib) | Displays or changes read-only and archive file attributes. |
| [`AUTOEXEC`](#autoexec) (`AUTOEXEC.BAT`) | Runs automatically at boot right after CONFIG.SYS. |
| [`BACKUP`](#backup) | Backs up files from one disk onto another. |
| [`BREAK`](#break) | Controls extended Ctrl+C checking. |
| [`CALL`](#call) | Calls a batch or executable file and returns. |
| [`CD`](#cd) (`CHDIR`) | Displays or changes the current directory (folder). |
| [`CHCP`](#chcp) | Displays or changes the active code page. |
| [`CHKDSK`](#chkdsk) | Checks a disk for errors and reports space and memory. |
| [`CKLFN`](#cklfn) (`LFN`) | Enables 255-char Long Filenames with 0 B low RAM in UMB. |
| [`CLS`](#cls) | Clears the screen. |
| [`COMMAND`](#command) | Starts a secondary DOS command processor. |
| [`COMP`](#comp) | Compares the contents of two files. |
| [`CONFIG`](#config) (`CONFIG.SYS`) | Plain-English guide to CONFIG.SYS memory and boot setup. |
| [`COPY`](#copy) | Copies one or more files to another name or folder. |
| [`CTTY`](#ctty) | Changes the controlling terminal device. |
| [`DATE`](#date) | Displays or sets the system date. |
| [`DEBUG`](#debug) | Loads a program for testing with the DOS debugger. |
| [`DEL`](#del) (`ERASE`) | Deletes files; /P asks before deleting each file. |
| [`DIR`](#dir) | Lists files and folders; supports /P, /W, FAT32, LFN. |
| [`DISKCOMP`](#diskcomp) | Compares the contents of two diskettes. |
| [`DISKCOPY`](#diskcopy) | Copies the whole contents of one diskette to another. |
| [`DOSKEY`](#doskey) | Edits command lines, recalls commands, and creates macros. |
| [`DOSSHELL`](#dosshell) | Starts the full-screen menu-driven file manager and launcher. |
| [`ECHO`](#echo) | Displays text or controls command echoing. |
| [`EDIT`](#edit) | Starts CK Edit (EDIT.COM) to create and edit text files. |
| [`EDLIN`](#edlin) | Edits a text file one numbered line at a time. |
| [`EMM386`](#emm386) (`EMM386.EXE`) | Provides EMS 4.0, UMBs, VCPI 1.0, and VDS. |
| [`EXE2BIN`](#exe2bin) | Converts an executable file to binary format. |
| [`EXIT`](#exit) | Exits a secondary command processor. |
| [`EXPAND`](#expand) | Decompresses one or more compressed distribution files. |
| [`FC`](#fc) | Compares two files and lists the differences. |
| [`FDISK`](#fdisk) | Creates, views, and repairs MBR partitions (2 TiB limit). |
| [`FIND`](#find) | Searches files for a text string. |
| [`FOR`](#for) | Runs a command for each item in a set. |
| [`FORMAT`](#format) | Prepares a floppy or hard-disk partition for DOS. |
| [`GOTO`](#goto) | Branches to a label in the current batch file. |
| [`HELP`](#help) | Opens CK Help to browse all 71 CK-DOS 5 topics. |
| [`HIMEM`](#himem) (`HIMEM.SYS`) | Enables RAM above 1 MB (XMS) and HMA for DOS=HIGH. |
| [`IF`](#if) | Conditionally runs a batch command. |
| [`JOIN`](#join) | Joins a disk drive to a directory on another drive. |
| [`LABEL`](#label) | Creates, changes, or deletes a disk volume label. |
| [`LH`](#lh) (`LOADHIGH`) | Loads a TSR into Upper Memory (UMBs) to save low RAM. |
| [`LOADFIX`](#loadfix) | Ensures a program is loaded above the first 64 KB of conventional memory. |
| [`MD`](#md) (`MKDIR`) | Creates a new directory (folder). |
| [`MEM`](#mem) | Shows conventional, upper (UMB), HMA, XMS, and EMS RAM. |
| [`MORE`](#more) | Displays output one screen at a time. |
| [`PATH`](#path) | Displays or sets the executable search path. |
| [`PAUSE`](#pause) | Suspends batch processing until a key is pressed. |
| [`PROMPT`](#prompt) | Changes the command prompt. |
| [`QBASIC`](#qbasic) | Starts CK Basic (QBASIC.EXE) to edit and run BASIC. |
| [`RD`](#rd) (`RMDIR`) | Removes an empty directory (folder). |
| [`RECOVER`](#recover) | Recovers a file or a disk with damaged sectors. |
| [`REM`](#rem) | Adds a comment to a batch file. |
| [`REN`](#ren) (`RENAME`) | Renames a file or folder. |
| [`REPLACE`](#replace) | Replaces or adds files from one directory to another. |
| [`RESTORE`](#restore) | Restores files that were saved by BACKUP. |
| [`SET`](#set) | Displays, sets, or removes environment variables. |
| [`SETVER`](#setver) | Sets the DOS version reported to specific older programs. |
| [`SHIFT`](#shift) | Shifts batch parameters %1 through %9. |
| [`SORT`](#sort) | Sorts text and writes the result. |
| [`SUBST`](#subst) | Substitutes a drive letter for a path. |
| [`SYS`](#sys) | Writes the boot sector and copies CK-DOS system files. |
| [`TIME`](#time) | Displays or sets the system time. |
| [`TREE`](#tree) | Displays the directory structure of a drive. |
| [`TRUENAME`](#truename) | Displays the fully resolved path. |
| [`TYPE`](#type) | Prints the contents of a text file to the screen. |
| [`VER`](#ver) | Displays the active CK-DOS 5 operating-system version. |
| [`VERIFY`](#verify) | Controls write verification. |
| [`VERSION`](#version) | Sets the global DOS version reported (default 5.00). |
| [`VOL`](#vol) | Displays a disk volume label. |
| [`XCOPY`](#xcopy) | Copies files and directory trees. |

## Detailed Command Entries

### ATTRIB

**File attributes** — Displays or changes read-only and archive file attributes.

```text
ATTRIB [+R|-R] [+A|-A] [drive:][path]file [/S]
```

ATTRIB reports the read-only and archive attributes of every matching file. A plus or minus operand sets or clears an attribute before the report is written.

This build parses only the R and A attribute letters; hidden and system letters are not accepted. /S extends the operation to matching files in every directory below the named path.

**See also:** [`DEL`](#del) · [`DIR`](#dir) · [`XCOPY`](#xcopy)

### AUTOEXEC

**Startup batch file (AUTOEXEC.BAT)** — Runs automatically at boot right after CONFIG.SYS.

- **Spellings:** `AUTOEXEC`, `AUTOEXEC.BAT`

```text
PATH C:\DOS;C:\DEVTOOLS
PROMPT $P$G
LH C:\DOS\DOSKEY >NUL
LH C:\DOS\CKLFN.COM
```

C:\AUTOEXEC.BAT runs DOS commands each time the PC starts. Use PATH so DOS finds commands from any folder, and PROMPT $P$G to show the current drive and path.

Use LH (Load High) to place background helpers like DOSKEY (command history) and CKLFN (Long Filenames) in Upper Memory (0 bytes of low RAM). Edit with EDIT C:\AUTOEXEC.BAT.

**See also:** [`CKLFN`](#cklfn) · [`CONFIG`](#config) · [`DOSKEY`](#doskey) · [`LH`](#lh) · [`PATH`](#path)

### BACKUP

**Back up files** — Backs up files from one disk onto another.

```text
BACKUP src drive: [/S] [/M] [/A] [/F[:size]]
       [/D:date] [/T:time] [/L[:logfile]]
```

Copies matching files to the target drive without copying the two hidden system files. /S includes subfolders, /M copies modified files, and /A appends to an existing backup.

/D and /T filter by date and time. Floppies are formatted by default (/F chooses 360, 720, 1200, or 1440 KB). /L writes a backup log file.

**See also:** [`FORMAT`](#format) · [`RESTORE`](#restore) · [`XCOPY`](#xcopy)

### BREAK

**Extended Ctrl+C checking** — Controls extended Ctrl+C checking.

```text
BREAK [ON|OFF]
```

With no operand, BREAK reports the current state. ON and OFF change the shell's extended Ctrl+C checking setting.

**See also:** [`CTTY`](#ctty) · [`VERIFY`](#verify)

### CALL

**Call a command or batch file** — Calls a batch or executable file and returns.

```text
CALL [drive:][path]file [arguments]
```

CALL searches the current directory and PATH for a batch file, passes its arguments, and resumes the caller when the batch finishes.

If the target is not a batch file, CALL executes the supplied command line and returns after it completes.

**See also:** [`GOTO`](#goto) · [`IF`](#if) · [`SHIFT`](#shift)

### CD

**Current directory** — Displays or changes the current directory (folder).

- **Spellings:** `CD`, `CHDIR`

```text
CD [drive:][path]
```

Without a path, CD shows your current drive and folder (for example C:\DOCS). Type CD .. to go up one folder, or CD \ to jump to the top-level root folder.

A drive letter plus path changes the active folder on that drive without switching to it; type a drive letter alone (such as D:) to switch drives.

When CKLFN is loaded, CD accepts and displays Long Filenames with spaces when wrapped in quotes, such as CD "My Documents".

**See also:** [`CKLFN`](#cklfn) · [`DIR`](#dir) · [`MD`](#md) · [`RD`](#rd) · [`TRUENAME`](#truename)

### CHCP

**Active code page** — Displays or changes the active code page.

```text
CHCP [nnn]
```

Without a number, CHCP reports the active code page. Supplying a prepared three-digit code-page identifier switches the active console and device code page when NLSFUNC is loaded.

**See also:** [`CTTY`](#ctty) · [`VER`](#ver)

### CHKDSK

**Check a disk (FAT12, FAT16, FAT32)** — Checks a disk for errors and reports space and memory.

```text
CHKDSK [drive:][[path]file] [/F] [/V]
```

Scans FAT12, FAT16, and native FAT32 drives for errors and reports total, used, and free space (including volumes over 2 GB). Walks 28-bit FAT32 chains and checks VFAT entries.

/F repairs problems on disk, including lost clusters and out-of-sync FAT32 FSInfo counts; it asks whether to convert lost chains to FILEnnnn.CHK files or free them. Without /F, CHKDSK changes nothing. As in MS-DOS 5, a damaged file is named by its full path. /V lists every file checked.

**See also:** [`FDISK`](#fdisk) · [`FORMAT`](#format) · [`MEM`](#mem) · [`RECOVER`](#recover)

### CKLFN

**VFAT Long Filenames driver (CKLFN.COM)** — Enables 255-char Long Filenames with 0 B low RAM in UMB.

- **Spellings:** `CKLFN`, `LFN`

```text
[LH] CKLFN
CKLFN /U
```

Enables Windows 95/98-compatible VFAT Long Filenames (up to 255 chars with spaces and mixed case) on FAT12, FAT16, and FAT32 drives via INT 21h AH=71h.

Load in AUTOEXEC.BAT with LH C:\DOS\CKLFN.COM (0 B low RAM). Enables quoted names in DIR, MD, RD, CD, COPY, TYPE, REN, DEL. CKLFN /U unloads; auto-suspends in Win 3.x.

Long names are kept in Unicode on disk and shown in the active code page (CHCP): 437, 850, 852, 860, 862, 863 or 865; a character it lacks shows as _.

**See also:** [`AUTOEXEC`](#autoexec) · [`CONFIG`](#config) · [`DIR`](#dir) · [`LH`](#lh) · [`VERSION`](#version)

### CLS

**Clear the screen** — Clears the screen.

```text
CLS
```

CLS clears the current text console using its configured blank cell and returns the cursor to the home position.

**See also:** [`ECHO`](#echo) · [`PROMPT`](#prompt)

### COMMAND

**Command processor** — Starts a secondary DOS command processor.

```text
COMMAND [drive:][path] [/P] [/F] [/D] [/E:nnnnn]
        [/MSG] [/Y] [/C string | /K string]
```

Starts another copy of COMMAND.COM. /P makes it permanent (EXIT will not close it). /C runs one command and exits; /K runs it and stays (either must come last and cancels /P). /E sets environment size (160-32768).

/D skips the date and time prompt, /F fails critical errors automatically, and /MSG keeps extended messages resident (requires /P). /Y with /C or /K asks before each line of a batch file.

**See also:** [`EXIT`](#exit) · [`PATH`](#path) · [`SET`](#set)

### COMP

**Compare file contents** — Compares the contents of two files.

```text
COMP [drive:][path]file1 [drive:][path]file2
```

COMP compares two files byte for byte and prints the offset and both values at each difference. It abandons a pair after ten mismatches.

Either operand may be left out; COMP then prompts for the missing name. Files of unequal size are reported without being compared, and after each pair it asks whether to compare more files.

**See also:** [`DISKCOMP`](#diskcomp) · [`FC`](#fc)

### CONFIG

**CONFIG.SYS startup directives** — Plain-English guide to CONFIG.SYS memory and boot setup.

- **Spellings:** `CONFIG`, `CONFIG.SYS`

```text
DEVICE=C:\DOS\HIMEM.SYS   &  DOS=HIGH,UMB
DEVICE=C:\DOS\EMM386.EXE RAM | NOEMS
FILES=30 | FILESHIGH=30   FCBSHIGH=4,0
LASTDRIVEHIGH=E  STACKSHIGH=9,128  VERSION=7.10
```

C:\CONFIG.SYS runs first at boot. Put HIMEM.SYS first with DOS=HIGH,UMB to load DOS into HMA (~620-623 KB free). Add EMM386.EXE RAM on 386+ for EMS/VCPI, or NOEMS for max UMBs.

FCBSHIGH=, LASTDRIVEHIGH=, STACKSHIGH= save low RAM and work with Windows 3.1. For Win 3.1 keep FILES= and VERSION=5.00 (EMM386.EXE optional); use VERSION=7.10 for DOS 7 tools.

SET NAME=value sets a variable; NUMLOCK=ON|OFF. A ? before the = (DEVICE?=) asks at each start. F8 at the start asks for every line, F5 skips CONFIG.SYS and AUTOEXEC.BAT.

Start menu: [MENU] with MENUITEM=block,text (or SUBMENU=), MENUDEFAULT=block,seconds and MENUCOLOR=text,background. Then a [block] of lines for each choice, [COMMON] for all, INCLUDE=block. GOTO %CONFIG% in AUTOEXEC.BAT follows the choice.

**See also:** [`AUTOEXEC`](#autoexec) · [`EMM386`](#emm386) · [`HIMEM`](#himem) · [`MEM`](#mem) · [`VERSION`](#version)

### COPY

**Copy or combine files** — Copies one or more files to another name or folder.

```text
COPY source [+ source ...] [destination] [/A] [/B] [/V] [/Y|/-Y]
```

COPY copies a file to a new name or folder. Joining sources with plus signs (+) merges them into one destination file. If you omit destination, files copy into the current folder.

/A treats files as text (stopping at Ctrl+Z), /B copies exact raw bytes (recommended for binary files), and /V verifies writes. /-Y asks before an existing file is overwritten (Yes, No or All), /Y does not ask.

By default COPY overwrites without asking, as MS-DOS 5 does. With VERSION=6.22 or higher in CONFIG.SYS it asks at the prompt, but not in batch files, FOR or COMMAND /C, as MS-DOS 6.22 does. SET COPYCMD=/Y or SET COPYCMD=/-Y chooses for COPY and XCOPY.

When CKLFN is loaded, wrap names containing spaces in quotes: COPY C:\CONFIG.SYS "My Backup Config.txt". A long or lower-case destination (also of A+B) keeps its exact spelling beside an upper-case 8.3 alias, as in Windows 95.

**See also:** [`CKLFN`](#cklfn) · [`DEL`](#del) · [`DIR`](#dir) · [`REN`](#ren) · [`TYPE`](#type)

### CTTY

**Controlling terminal** — Changes the controlling terminal device.

```text
CTTY device
```

CTTY redirects standard console input and output for the command processor to a character device such as AUX, COM1, or CON. CTTY CON restores the local keyboard and screen.

**See also:** [`CHCP`](#chcp) · [`ECHO`](#echo)

### DATE

**System date** — Displays or sets the system date.

```text
DATE [mm-dd-yy]
```

With no operand, DATE displays the current date and prompts for a replacement. Enter accepts the current value.

Accepted dates use month, day, and year fields and must fall from 1980 through 2099.

**See also:** [`TIME`](#time) · [`VER`](#ver)

### DEBUG

**Program debugger** — Loads a program for testing with the DOS debugger.

```text
DEBUG [[drive:][path]file [arguments]]
```

DEBUG loads the named file together with any following arguments and then presents its own prompt. Without a file it starts with an empty workspace.

Single-letter commands assemble, compare, dump, enter, fill, go, add hexadecimal values, read ports, load, move, name, write ports, proceed, quit, show registers, search, trace, unassemble, and write.

The X commands manage expanded memory: XA allocates pages, XD releases a handle, XM maps a page, and XS reports handle status.

**See also:** [`EXE2BIN`](#exe2bin) · [`MEM`](#mem)

### DEL

**Delete files** — Deletes files; /P asks before deleting each file.

- **Spellings:** `DEL`, `ERASE`

```text
DEL [drive:][path]file [/P]
```

DEL removes matching files (wildcards like *.BAK are supported). With CKLFN loaded, DEL, REN and COPY act only on the files DIR lists for the pattern, by their short or long name: DEL A*1.TXT leaves AB2.TXT alone, which MS-DOS 5 and 6.22 would delete. Folders are not deleted; use RD to remove an empty folder.

/P prompts for confirmation before each deletion. When CKLFN is loaded, quoted Long Filenames and LFN wildcards work directly; /P then asks with each full long path. Read-only files are skipped, and if nothing could be deleted DEL reports Access denied.

Even without CKLFN loaded, deleting a file by its 8.3 short name automatically cleans up its VFAT long-filename entries so no orphan entries remain.

**See also:** [`CKLFN`](#cklfn) · [`COPY`](#copy) · [`DIR`](#dir) · [`RD`](#rd) · [`REN`](#ren)

### DIR

**Directory listing** — Lists files and folders; supports /P, /W, FAT32, LFN.

```text
DIR [drive:][path][file] [/P] [/W]
    [/A[[:]attr]] [/O[[:]order]] [/S] [/B] [/L] [/C[H]]
```

Lists files, folders, sizes, dates, times, and free disk space (including volumes larger than 2 GB on FAT32). /P pauses per screen and /W uses wide columns.

Switches: /A[:]HSDRA (- negates) selects by attribute, /O[:]NESDG (- reverses) sorts, /S includes subfolders, /B prints bare names (full paths with /S), /L lower case. /C, /CH and /O:C of MS-DOS 6.22 are accepted; there is no compressed drive for them to report on. Preset switches in SET DIRCMD=; /-x turns one off.

When CKLFN is loaded, DIR shows both the 8.3 short alias and the full Long Filename and accepts quoted names with spaces such as DIR "My Notes". VERSION= in CONFIG.SYS selects the layout: MS-DOS 5 by default, MS-DOS 6.22 from 6.20 on (numbers as 12,345), Windows 95 from 7.00 on.

**See also:** [`ATTRIB`](#attrib) · [`CD`](#cd) · [`CKLFN`](#cklfn) · [`TREE`](#tree)

### DISKCOMP

**Compare diskettes** — Compares the contents of two diskettes.

```text
DISKCOMP [drive1: [drive2:]] [/1] [/8]
```

DISKCOMP compares two diskettes track by track and names each track and side that differs. Given fewer than two drives it prompts for each diskette in turn.

/1 compares the first side only. /8 compares only the first eight sectors of each track.

**See also:** [`COMP`](#comp) · [`DISKCOPY`](#diskcopy) · [`FORMAT`](#format)

### DISKCOPY

**Copy diskettes** — Copies the whole contents of one diskette to another.

```text
DISKCOPY [drive1: [drive2:]] [/1]
```

DISKCOPY duplicates an entire diskette and formats the target when its layout does not already match the source. Given fewer than two drives it prompts for the diskettes to swap.

/1 copies the first side only. Whatever the target diskette held before is replaced.

**See also:** [`DISKCOMP`](#diskcomp) · [`FORMAT`](#format) · [`XCOPY`](#xcopy)

### DOSKEY

**Command history and macros** — Edits command lines, recalls commands, and creates macros.

```text
DOSKEY [/REINSTALL] [/BUFSIZE=size] [/MACROS] [/HISTORY]
       [/INSERT|/OVERSTRIKE] [macroname=[text]]
```

Enables Up/Down arrow command history and line editing. Load with LH DOSKEY in AUTOEXEC.BAT to keep it in Upper Memory (0 B low RAM). /REINSTALL installs a new copy.

/BUFSIZE sets the history and macro buffer size; /HISTORY lists past commands; /MACROS lists macros. Macro text supports $1-$9 arguments and $T command separators.

**See also:** [`AUTOEXEC`](#autoexec) · [`HELP`](#help) · [`LH`](#lh) · [`PROMPT`](#prompt)

### DOSSHELL

**CK-DOS Shell visual file manager** — Starts the full-screen menu-driven file manager and launcher.

```text
DOSSHELL [/T[:res]] [/G[:res]] [/B]
```

DOSSHELL opens a visual, keyboard- and mouse-driven interface for browsing drives and folders, copying/moving/renaming files, and launching programs without typing commands.

/T starts in text mode, /G requests graphics mode where supported, and /B selects monochrome colors. Press F3 or Alt+F4 to return to the DOS prompt.

**See also:** [`DIR`](#dir) · [`EDIT`](#edit) · [`HELP`](#help) · [`QBASIC`](#qbasic)

### ECHO

**Display text and command echo** — Displays text or controls command echoing.

```text
ECHO [ON|OFF|text]
```

ECHO ON and ECHO OFF control batch command display. With no operand, ECHO reports that state; any other operand is printed as text.

**See also:** [`PROMPT`](#prompt) · [`TYPE`](#type)

### EDIT

**CK Edit full-screen text editor (EDIT.COM)** — Starts CK Edit (EDIT.COM) to create and edit text files.

```text
EDIT [[drive:][path]file] [/B] [/G] [/H] [/NOHI]
```

Full-screen ASCII text editor with menus, mouse support, clipboard, search, and replace. Great for editing C:\CONFIG.SYS and C:\AUTOEXEC.BAT. Press F1 inside EDIT for help.

/B monochrome, /G fast CGA, /H 43/50 rows, /NOHI no bright backgrounds. Clean-room MIT code by C. Klukas; zero Microsoft MS-DOS EDIT or QBasic source/help used.

**See also:** [`AUTOEXEC`](#autoexec) · [`CONFIG`](#config) · [`EDLIN`](#edlin) · [`HELP`](#help) · [`QBASIC`](#qbasic)

### EDLIN

**Line editor** — Edits a text file one numbered line at a time.

```text
EDLIN [drive:][path]file [/B]
```

EDLIN requires a file name. An existing file is loaded for editing and a new name starts an empty one. Its own prompt accepts commands that act on line numbers.

/B reads the whole file instead of stopping at the first end-of-file character, which matters for files that carry one in the middle.

**See also:** [`EDIT`](#edit) · [`TYPE`](#type)

### EMM386

**Expanded memory & UMB manager (386+)** — Provides EMS 4.0, UMBs, VCPI 1.0, and VDS.

- **Spellings:** `EMM386`, `EMM386.EXE`

```text
DEVICE=C:\DOS\EMM386.EXE [RAM|NOEMS] [FRAME=xxxx]
       [I=xxxx-yyyy] [X=xxxx-yyyy] [size_kb]
EMM386
```

Clean-room 386 memory manager loaded in CONFIG.SYS right after HIMEM.SYS. RAM provides EMS 4.0 expanded memory (for classic games/apps) plus UMBs; NOEMS skips EMS for +64 KB more UMBs.

Includes VCPI 1.0, VDS DMA, and idle HLT. Windows 3.1 runs over it (386 Enhanced and Standard); DOS/4GW (DOOM) through VCPI. Typing EMM386 shows status. MIT license, C. Klukas.

**See also:** [`CONFIG`](#config) · [`HIMEM`](#himem) · [`LH`](#lh) · [`MEM`](#mem)

### EXE2BIN

**Convert EXE to binary** — Converts an executable file to binary format.

```text
EXE2BIN [drive:][path]input [[drive:][path]output]
```

EXE2BIN turns a relocatable executable into a plain memory image. The input name is required; without an output name the input name is reused with a BIN extension.

A file that still needs segment fix-ups cannot be converted until a base segment is supplied, and EXE2BIN prompts for that value in hexadecimal. Files it cannot convert are reported and left alone.

**See also:** [`DEBUG`](#debug) · [`MEM`](#mem)

### EXIT

**Exit the command prompt** — Exits a secondary command processor.

```text
EXIT
```

EXIT ends a secondary COMMAND.COM shell and returns to the parent program or command processor. It has no effect in a permanent top-level shell started with /P.

**See also:** [`CALL`](#call) · [`HELP`](#help)

### EXPAND

**Expand compressed files** — Decompresses one or more compressed distribution files.

```text
EXPAND [drive:][path]source [[drive:][path]destination]
```

EXPAND unpacks distribution files stored in compressed format and writes the expanded output to the named destination file or directory.

Already-uncompressed input files are copied unchanged so setup scripts can process mixed media uniformly.

**See also:** [`COPY`](#copy) · [`REPLACE`](#replace) · [`XCOPY`](#xcopy)

### FC

**Compare two files** — Compares two files and lists the differences.

```text
FC [/A] [/C] [/L] [/LB:n] [/N] [/T] [/W] [/nnnn] f1 f2
FC /B file1 file2
```

/B compares byte-by-byte (default for EXE, OBJ, LIB, COM, BIN, SYS); other files compare as text lines. /A abbreviates blocks, /C ignores case, /W compresses spaces, /N numbers lines.

/T keeps literal tabs, /nnnn sets resync matching lines, and /LB:n sets the internal line buffer. Byte mode rejects /L and /N.

**See also:** [`COMP`](#comp) · [`FIND`](#find)

### FDISK

**Hard-disk partition manager (LBA/FAT32)** — Creates, views, and repairs MBR partitions (2 TiB limit).

```text
FDISK
FDISK /STATUS
FDISK /MBR [disk]
```

Manages MBR partitions on BIOS CHS and LBA disks (including >8.4 GB drives) with FAT12, FAT16, FAT32 (0Bh/0Ch), and LBA Extended (0Fh). Run FDISK for the menu, reboot, then FORMAT.

FDISK /STATUS prints a quick summary of all drives and partitions. FDISK /MBR [disk] writes clean-room LBA+CHS boot code without erasing your partition table.

**See also:** [`CHKDSK`](#chkdsk) · [`FORMAT`](#format) · [`SYS`](#sys)

### FIND

**Search files for text** — Searches files for a text string.

```text
FIND [/V] [/C] [/N] "string" [[drive:][path]file ...]
```

FIND prints every line of the named files that contains the quoted string, and repeats the file name as a heading. With no file operand it reads the standard input, so it can end a pipe.

The comparison keeps letter case. /V prints the lines that do not contain the string, /C prints only the count of matching lines, and /N puts the line number in front of each line.

**See also:** [`MORE`](#more) · [`SORT`](#sort) · [`TYPE`](#type)

### FOR

**Repeat a command** — Runs a command for each item in a set.

```text
FOR %variable IN (set) DO command
```

FOR substitutes one percent variable into the command for each item in the parenthesized set.

Items containing DOS wildcards expand to matching directory entries before execution.

**See also:** [`IF`](#if) · [`SET`](#set)

### FORMAT

**Format a disk (FAT12, FAT16, FAT32)** — Prepares a floppy or hard-disk partition for DOS.

```text
FORMAT drive: [/V[:label]] [/S] [/B] [/FS:FAT32]
       [/F:size] [/T:tracks] [/N:sectors] [/1] [/4] [/8]
       [/AUTOTEST]
```

Erases and initializes a disk. /V sets the volume name, /S installs bootable system files (MSBOOT32 on FAT32), and /B reserves room for them. Partitions >2 GB auto-select FAT32.

Pass /FS:FAT32 to force FAT32 on partitions >=33 MB. For floppies, /F picks 360/720/1200/1440 KB (or use /T and /N); /1, /4 and /8 select one side, 360 KB in a 1.2 MB drive, and 8 sectors per track. /SELECT, /BACKUP, and /AUTOTEST run unattended.

**See also:** [`CHKDSK`](#chkdsk) · [`DISKCOPY`](#diskcopy) · [`FDISK`](#fdisk) · [`LABEL`](#label) · [`SYS`](#sys)

### GOTO

**Branch within a batch file** — Branches to a label in the current batch file.

```text
GOTO label
```

GOTO searches labels in the current batch file and continues after the matching label. It is rejected outside batch execution.

**See also:** [`CALL`](#call) · [`IF`](#if)

### HELP

**CK Help command reference (HELP.COM)** — Opens CK Help to browse all 71 CK-DOS 5 topics.

```text
HELP [topic]
```

Opens the full-screen CK-DOS 5 guide. Pass a topic such as HELP CONFIG, HELP AUTOEXEC, HELP EMM386, or HELP CKLFN to jump right to it. Tab to Search, then type to filter; Esc exits.

Clean-room MIT software and help text by C. Klukas; zero Microsoft DOSHELP.HLP code or text is used.

**See also:** [`AUTOEXEC`](#autoexec) · [`CONFIG`](#config) · [`EDIT`](#edit) · [`QBASIC`](#qbasic) · [`VER`](#ver)

### HIMEM

**Extended memory (XMS 3.0) & HMA driver** — Enables RAM above 1 MB (XMS) and HMA for DOS=HIGH.

- **Spellings:** `HIMEM`, `HIMEM.SYS`

```text
DEVICE=C:\DOS\HIMEM.SYS
```

Essential first driver in CONFIG.SYS on any 286/386+ PC. Manages Extended Memory (XMS 3.0), controls A20, and unlocks the 64 KB High Memory Area (HMA) so DOS=HIGH leaves ~620 KB low RAM free.

Without EMM386, HIMEM.SYS also provides Upper Memory Blocks (D000h-DFFFh) for DOS=UMB, DEVICEHIGH=, and LH. Clean-room MIT code by C. Klukas.

**See also:** [`CONFIG`](#config) · [`EMM386`](#emm386) · [`LH`](#lh) · [`MEM`](#mem)

### IF

**Conditional command execution** — Conditionally runs a batch command.

```text
IF [NOT] condition command
```

IF supports ERRORLEVEL n, EXIST path, and string1==string2 conditions. NOT may invert a condition.

The trailing command runs only when the resulting condition is true.

**See also:** [`FOR`](#for) · [`GOTO`](#goto)

### JOIN

**Join a drive to a path** — Joins a disk drive to a directory on another drive.

```text
JOIN [drive1: [drive2:]path] [/D]
```

With no operands JOIN lists the joins in effect. Given a drive and a path, the whole of that drive appears below the named directory, which has to exist and be empty.

/D cancels the join for the named drive. A drive cannot be joined to itself, and a joined drive is no longer reached through its own letter.

**See also:** [`SUBST`](#subst) · [`TREE`](#tree)

### LABEL

**Volume label** — Creates, changes, or deletes a disk volume label.

```text
LABEL [drive:][label]
```

LABEL shows the current label and serial number of the selected drive and then writes the new one. A label holds up to eleven characters and follows the file-name character rules.

With no label on the command line LABEL prompts for one; an empty answer offers to delete the existing label. Substituted, assigned, and network drives are refused.

**See also:** [`FORMAT`](#format) · [`VOL`](#vol)

### LH

**Load a program into upper memory** — Loads a TSR into Upper Memory (UMBs) to save low RAM.

- **Spellings:** `LH`, `LOADHIGH`

```text
LOADHIGH [drive:][path]filename [parameters]
LH [/L:region] [drive:][path]filename [parameters]
```

Loads background tools (TSRs) such as DOSKEY.COM or CKLFN.COM into Upper Memory Blocks above 640 KB so they consume 0 bytes of conventional RAM.

Requires DOS=UMB (or DOS=HIGH,UMB) plus HIMEM.SYS or EMM386.EXE. Falls back to low RAM if no UMB fits. Check results with MEM /C.

The switches /L:region and /S of MS-DOS 6.22 are accepted, but CK-DOS chooses the memory block itself.

**See also:** [`AUTOEXEC`](#autoexec) · [`CKLFN`](#cklfn) · [`CONFIG`](#config) · [`EMM386`](#emm386) · [`MEM`](#mem)

### LOADFIX

**Load above the first 64 KB** — Ensures a program is loaded above the first 64 KB of conventional memory.

```text
LOADFIX [drive:][path]filename [parameters]
```

Some older packed executables fail with a packed-file error when DOS frees low conventional memory and loads them below segment 1000h (64 KB).

LOADFIX reserves any free memory below 64 KB before launching the target program and releases that reservation when the program terminates.

**See also:** [`LH`](#lh) · [`MEM`](#mem) · [`SETVER`](#setver)

### MD

**Create a directory** — Creates a new directory (folder).

- **Spellings:** `MD`, `MKDIR`

```text
MD [drive:]path
```

MD creates one new folder; its parent folder must already exist.

When CKLFN is loaded, you can create folders with long names and spaces using quotes, such as MD "Project Notes". A lower-case name such as MD notes keeps its case.

**See also:** [`CD`](#cd) · [`CKLFN`](#cklfn) · [`DIR`](#dir) · [`RD`](#rd)

### MEM

**Memory report** — Shows conventional, upper (UMB), HMA, XMS, and EMS RAM.

```text
MEM [/C|/CLASSIFY] [/D|/DEBUG] [/P|/PROGRAM]
```

Shows total/free memory and the largest program you can run. Conventional RAM (0-640 KB) runs DOS apps and games; Upper Memory (640 KB-1 MB) holds drivers and TSRs.

/C (/CLASSIFY) lists each program in Conventional vs. Upper Memory (best after tuning CONFIG.SYS). /P (/PROGRAM) prints addresses; /D (/DEBUG) prints full MCB and driver maps.

**See also:** [`CONFIG`](#config) · [`EMM386`](#emm386) · [`HIMEM`](#himem) · [`LH`](#lh) · [`LOADFIX`](#loadfix)

### MORE

**Page output** — Displays output one screen at a time.

```text
MORE < [drive:][path]file
command | MORE
```

MORE reads the standard input and writes it one screen at a time, waiting for a key at the foot of each screen. It accepts no command-line operands, so its input has to be redirected or piped.

The page height follows the current text mode and falls back to twenty-five lines when that mode cannot be read.

**See also:** [`FIND`](#find) · [`SORT`](#sort) · [`TYPE`](#type)

### PATH

**Executable search path** — Displays or sets the executable search path.

```text
PATH [[drive:]path[;...]]
```

Without an operand, PATH displays the executable search path. PATH ; clears it; any other value replaces it.

Unqualified batch and executable names are searched through the semicolon-separated directories.

**See also:** [`CD`](#cd) · [`SET`](#set) · [`TRUENAME`](#truename)

### PAUSE

**Pause a batch file** — Suspends batch processing until a key is pressed.

```text
PAUSE
```

PAUSE prints a continuation message and suspends the active batch flow until the session receives a key.

**See also:** [`ECHO`](#echo) · [`REM`](#rem)

### PROMPT

**Command prompt format** — Changes the command prompt.

```text
PROMPT [text]
```

PROMPT stores the supplied pattern in the PROMPT environment variable. With no operand, it restores the native default.

Dollar codes insert values such as drive, path, time, date, version, punctuation, escape, backspace, and a literal dollar sign.

**See also:** [`ECHO`](#echo) · [`SET`](#set)

### QBASIC

**CK Basic environment & interpreter** — Starts CK Basic (QBASIC.EXE) to edit and run BASIC.

```text
QBASIC [/B] [/EDITOR] [/G] [/H] [/MBF] [/NOHI]
       [[/RUN] [drive:][path]file]
```

Edits and runs structured BASIC (.BAS) with SUB/FUNCTION procedures, menus, stepping, and an Immediate window. /RUN executes directly; /EDITOR opens EDIT.COM; /MBF uses MBF floats.

Clean-room MIT implementation by C. Klukas from public specs and behavioral tests; zero Microsoft QBasic source code or help data.

**See also:** [`EDIT`](#edit) · [`HELP`](#help)

### RD

**Remove a directory** — Removes an empty directory (folder).

- **Spellings:** `RD`, `RMDIR`

```text
RD [drive:]path
```

RD deletes one empty folder. You cannot delete the folder you are currently inside or a folder that still contains files.

When CKLFN is loaded, quoted Long Filename folders can be removed directly. Without CKLFN, removing an 8.3 folder also cleans up any VFAT long-filename entries.

**See also:** [`CD`](#cd) · [`CKLFN`](#cklfn) · [`DEL`](#del) · [`DIR`](#dir) · [`MD`](#md)

### RECOVER

**Recover a damaged file** — Recovers a file or a disk with damaged sectors.

```text
RECOVER [drive:][path]file
RECOVER drive:
```

Given a file, RECOVER reads it sector by sector and rebuilds it from the sectors that still read. The file keeps its name and loses whatever the damaged sectors held.

Given only a drive, RECOVER rebuilds the whole root directory and names what it finds FILE0001.REC upwards, so every file has to be identified by hand. Substituted, assigned, and network drives are refused.

**See also:** [`CHKDSK`](#chkdsk) · [`DISKCOPY`](#diskcopy)

### REM

**Batch-file comment** — Adds a comment to a batch file.

```text
REM [comment]
```

REM ignores the remainder of its line. It is commonly used to annotate batch files without changing execution.

**See also:** [`CALL`](#call) · [`GOTO`](#goto)

### REN

**Rename files or directories** — Renames a file or folder.

- **Spellings:** `REN`, `RENAME`

```text
REN [drive:][path]source destination
```

REN gives a file or folder a new name in the same directory. Wildcards may be used for batch renames on 8.3 names.

When CKLFN is loaded, quoted Long Filenames (including case-only renames such as REN "notes.txt" "Notes.txt") are supported, and the new name keeps its case as typed (REN readme.txt README.TXT drops the lower-case long name). Without CKLFN, renaming an 8.3 name cleans up stale VFAT LFN entries automatically.

**See also:** [`CKLFN`](#cklfn) · [`COPY`](#copy) · [`DEL`](#del) · [`DIR`](#dir)

### REPLACE

**Replace files** — Replaces or adds files from one directory to another.

```text
REPLACE source [drive:][path] [/A] [/P] [/R] [/S]
        [/U] [/W]
```

Copies matching files over same-named files in the target directory (default: current directory). /A adds only missing files (cannot combine with /S or /U).

/S scans target subdirectories, /U replaces only older target files, /P prompts per file, /R allows overwriting read-only files, and /W waits for a key before starting.

**See also:** [`COPY`](#copy) · [`XCOPY`](#xcopy)

### RESTORE

**Restore backed-up files** — Restores files that were saved by BACKUP.

```text
RESTORE drive: [drive:][path]file [/S] [/P] [/M] [/N]
        [/B:date] [/A:date] [/E:time] [/L:time]
```

Reads a BACKUP set from the source drive and restores matching files. /S includes subdirectories, /P prompts before replacing hidden/read-only files, /M modified, /N missing.

/B and /A filter files dated on/before or on/after a date; /E and /L filter files timed at/earlier or at/later than a time.

**See also:** [`BACKUP`](#backup) · [`COPY`](#copy) · [`XCOPY`](#xcopy)

### SET

**Environment variables** — Displays, sets, or removes environment variables.

```text
SET [name=[value]]
```

Without an assignment, SET lists environment variables. NAME=value creates or replaces a value; NAME= removes it.

Variable names are matched without regard to case and are stored in canonical uppercase.

**See also:** [`PATH`](#path) · [`PROMPT`](#prompt)

### SETVER

**Per-program DOS version table** — Sets the DOS version reported to specific older programs.

```text
SETVER [drive:path] [filename n.nn]
SETVER [drive:path] filename /DELETE [/QUIET]
```

Overrides the DOS version reported (INT 21h AH=30h) for individual vintage utilities (e.g. SETVER OLDAPP.EXE 4.00). Load DEVICE=C:\DOS\SETVER.EXE in CONFIG.SYS so entries apply.

/DELETE removes an entry; /QUIET hides prompts. To change the global DOS version (e.g. 7.10 for FAT32/LFN tools), use CONFIG.SYS VERSION=7.10 instead.

**See also:** [`CONFIG`](#config) · [`LOADFIX`](#loadfix) · [`VER`](#ver) · [`VERSION`](#version)

### SHIFT

**Shift batch parameters** — Shifts batch parameters %1 through %9.

```text
SHIFT
```

SHIFT discards the current %1 batch argument and moves the remaining positional arguments down one number.

**See also:** [`CALL`](#call) · [`GOTO`](#goto)

### SORT

**Sort text** — Sorts text and writes the result.

```text
SORT [/R] [/+n]
SORT [/R] [/+n] < input > output
```

SORT reads the standard input, orders the lines it finds, and writes them to the standard output. It accepts no file operands, so its input and output have to be redirected or piped.

/R reverses the order. /+n starts each comparison at column n instead of the first column.

**See also:** [`FIND`](#find) · [`MORE`](#more)

### SUBST

**Substitute a drive for a path** — Substitutes a drive letter for a path.

```text
SUBST [drive1: [drive2:]path] [/D]
```

With no operands SUBST lists the substitutions in effect. Given a free drive letter and a path, that letter then stands for the path in every command that follows.

/D cancels the substitution for the named drive. A drive cannot be substituted for a path that lies on itself.

**See also:** [`JOIN`](#join) · [`PATH`](#path) · [`TRUENAME`](#truename)

### SYS

**Make a disk bootable (FAT12/16/32)** — Writes the boot sector and copies CK-DOS system files.

```text
SYS [source-drive:] target-drive:
```

SYS makes a formatted floppy or hard-disk partition bootable by writing the proper boot sector and copying IO.SYS and MSDOS.SYS (on FAT32 also COMMAND.COM) to target-drive:.

Supports FAT12, FAT16, and native FAT32 volumes (including LBA partitions above 8.4 GB). On FAT32, SYS installs the 2-stage MSBOOT32 boot loader and preserves the partition BPB and FSInfo sector.

Target-drive: cannot be a network, SUBST, or ASSIGN drive.

**See also:** [`FDISK`](#fdisk) · [`FORMAT`](#format) · [`VER`](#ver)

### TIME

**System time** — Displays or sets the system time.

```text
TIME [hh:mm[:ss]]
```

With no operand, TIME displays the current time and prompts for a replacement. Enter accepts the current value.

Hours use 0 through 23; minutes and seconds use 0 through 59. A fractional suffix is accepted and ignored.

**See also:** [`DATE`](#date) · [`VER`](#ver)

### TREE

**Directory tree** — Displays the directory structure of a drive.

```text
TREE [drive:][path] [/F] [/A]
```

TREE walks the directories below the named path, or below the current directory when no path is given, and draws each level with the line-drawing characters of the active code page.

/F also lists the files in every directory it reaches. /A draws the tree with plain text characters instead, for printers and code pages that cannot show the line-drawing set.

**See also:** [`CD`](#cd) · [`DIR`](#dir) · [`JOIN`](#join)

### TRUENAME

**Resolve a DOS path** — Displays the fully resolved path.

```text
TRUENAME [drive:][path]
```

TRUENAME resolves the supplied DOS path against the current drive and directory and prints its canonical drive-qualified form.

**See also:** [`CD`](#cd) · [`PATH`](#path)

### TYPE

**Display a text file** — Prints the contents of a text file to the screen.

```text
TYPE [drive:][path]file
```

TYPE prints a text file to the screen without modifying it. Pipe into MORE (TYPE README.TXT | MORE) to read long files one page at a time.

When CKLFN is loaded, quoted Long Filenames with spaces work directly: TYPE "Release Notes.txt".

**See also:** [`CKLFN`](#cklfn) · [`DIR`](#dir) · [`ECHO`](#echo) · [`MORE`](#more)

### VER

**CK-DOS 5 version** — Displays the active CK-DOS 5 operating-system version.

```text
VER [/R]
```

VER prints the active CK-DOS version banner (CK-DOS Version 5.00 by default, or the version configured with VERSION=x.yy in CONFIG.SYS such as 7.10).

Individual executables can still receive custom version numbers via SETVER.

/R adds the revision and whether DOS is in low memory or in the HMA.

**See also:** [`CONFIG`](#config) · [`HELP`](#help) · [`SETVER`](#setver) · [`VERSION`](#version) · [`VOL`](#vol)

### VERIFY

**Write verification** — Controls write verification.

```text
VERIFY [ON|OFF]
```

With no operand, VERIFY reports the current state. ON and OFF change the shell's write-verification setting.

**See also:** [`BREAK`](#break) · [`COPY`](#copy)

### VERSION

**CONFIG.SYS global DOS version directive** — Sets the global DOS version reported (default 5.00).

```text
VERSION=major.minor   (in CONFIG.SYS, e.g. 7.10)
```

CK-DOS defaults to 5.00 for Windows 3.1 and DOS 5 compatibility. VERSION=7.10 in CONFIG.SYS makes INT 21h AH=30h report 7.10 for FAT32/LFN tools; AX=3306h stays 5.00.

The version also selects how the commands behave. CONFIG.SYS accepts VERSION= from 5.00 to 7.10. 5.00: as MS-DOS 5. 6.20 to 6.99: as MS-DOS 6.22, COPY and XCOPY ask before they overwrite a file (at the prompt, not in batch files) and DIR prints 12,345. 7.00 and higher: DIR also counts files and folders apart, as Windows 95.

All built-in CK-DOS 5 utilities accept 5.00-7.10. Keep default 5.00 for Windows 3.1 / WfW 3.11. For single older programs needing 3.30 or 4.00, use SETVER instead.

**See also:** [`CKLFN`](#cklfn) · [`CONFIG`](#config) · [`SETVER`](#setver) · [`VER`](#ver)

### VOL

**Disk volume identity** — Displays a disk volume label.

```text
VOL [drive:]
```

VOL prints the volume label and serial number for the selected drive, or for the current drive when none is supplied.

**See also:** [`DIR`](#dir) · [`VER`](#ver)

### XCOPY

**Copy directory trees** — Copies files and directory trees.

```text
XCOPY source [dest] [/A|/M] [/D:date] [/E] [/P]
      [/S] [/V] [/W] [/Y|/-Y]
```

Copies matching files into dest (default: current directory), buffering multiple files in RAM for speed. /S copies non-empty subdirectories; /E also copies empty ones.

/A copies files with the archive bit set; /M also clears it. /D copies files on/after date, /P prompts, /V verifies writes, and /W waits for a key first.

/-Y asks before an existing file is overwritten (Yes, No or All), /Y does not. The default is that of COPY: no question, unless VERSION= is 6.20 or higher and XCOPY runs at the prompt. SET COPYCMD=/Y or /-Y presets it.

**See also:** [`COPY`](#copy) · [`REPLACE`](#replace) · [`TREE`](#tree)

