---
title: Command Reference
description: Auto-generated encyclopedia of all 87 CK-DOS 5.0 commands, full-screen DOSUI applications, and memory utilities.
---
# CK-DOS 5.0 Command Reference

> [!NOTE]
> Auto-generated deterministically by `ckdist gen-docs` from `os/ck-dos-5/src/CMD/HELP/topics.json` (`c1818ec81e5d`, 87 topics). Run `ckdist gen-docs --check` in CI to verify synchronization.

The summary, the syntax, the parameters and the remarks below them are what the command prints with `/?`. `HELP [topic]` shows the whole topic in the full-screen **CK Help** (`HELP.COM`). Lines marked with a version are shown only when `VERSION=` selects one, see [DOS Versions](dos-versions.md).

## Quick Index

| Command | Summary |
|---|---|
| [`APPEND`](#append) | Lets programs open data files of other directories as if they were in the current one. |
| [`ASSIGN`](#assign) | Sends the disk operations for one drive to another drive. |
| [`ATTRIB`](#attrib) | Shows or changes the attributes of files. |
| [`AUTOEXEC`](#autoexec) (`AUTOEXEC.BAT`) | Runs automatically at boot right after CONFIG.SYS. |
| [`BACKUP`](#backup) | Saves files to another disk, on as many disks as it needs. |
| [`BREAK`](#break) | Shows or sets how often DOS looks for Ctrl+C. |
| [`CALL`](#call) | Runs a batch file from another one and comes back. |
| [`CD`](#cd) (`CHDIR`) | Shows or changes the current directory. |
| [`CHCP`](#chcp) | Shows or sets the active code page. |
| [`CHKDSK`](#chkdsk) | Checks a disk and reports its space and the free memory. |
| [`CHOICE`](#choice) | Waits until one of the given keys is pressed. |
| [`CKLFN`](#cklfn) (`LFN`) | Lets commands and programs use long file names. |
| [`CLS`](#cls) | Empties the screen and puts the cursor at the top. |
| [`COMMAND`](#command) | Starts another copy of the command processor. |
| [`COMP`](#comp) | Shows the bytes in which files differ. |
| [`CONFIG`](#config) (`CONFIG.SYS`) | Sets up memory, drivers and DOS itself when the PC starts. |
| [`COPY`](#copy) | Copies files to another place or name, or joins them. |
| [`CTTY`](#ctty) | Changes the device that commands are typed on and printed to. |
| [`DATE`](#date) | Shows or sets the date. |
| [`DEBUG`](#debug) | Tests and changes programs and shows memory. |
| [`DEL`](#del) (`ERASE`) | Deletes files. |
| [`DELTREE`](#deltree) | Deletes directories with everything in them. |
| [`DIR`](#dir) | Lists files and directories. |
| [`DISKCOMP`](#diskcomp) | Compares two diskettes track by track. |
| [`DISKCOPY`](#diskcopy) | Copies a whole diskette to another one of the same type. |
| [`DOSKEY`](#doskey) | Recalls and edits command lines, and runs macros. |
| [`DOSSHELL`](#dosshell) | Starts the CK-DOS Shell to manage files and start programs. |
| [`ECHO`](#echo) | Shows a text, or sets whether batch files show their commands. |
| [`EDIT`](#edit) | Starts the CK-DOS Editor to create and change text files. |
| [`EDLIN`](#edlin) | Edits a text file line by line. |
| [`EMM386`](#emm386) (`EMM386.EXE`) | Shows the state of EMM386, or as a driver provides expanded and upper memory. |
| [`EXE2BIN`](#exe2bin) | Converts an .EXE program to a plain memory image. |
| [`EXIT`](#exit) | Ends COMMAND.COM and returns to the program that started it. |
| [`EXPAND`](#expand) | Expands files of installation disks that are stored in compressed form. |
| [`FASTOPEN`](#fastopen) | Keeps the places of files and directories in memory to open them faster. |
| [`FC`](#fc) | Shows where files differ, as text or byte by byte. |
| [`FDISK`](#fdisk) | Creates, shows and deletes the partitions of a hard disk. |
| [`FIND`](#find) | Shows the lines of files that contain a text. |
| [`FOR`](#for) | Runs a command for each file or word of a list. |
| [`FORMAT`](#format) | Prepares a disk for DOS and checks it. |
| [`GOTO`](#goto) | Goes on with another line of a batch file. |
| [`GRAFTABL`](#graftabl) | Loads the characters above 127 for the graphics mode of a CGA. |
| [`GRAPHICS`](#graphics) | Lets Shift+Print Screen print graphics screens. |
| [`HELP`](#help) | Shows help for all commands of CK-DOS on the full screen. |
| [`HIMEM`](#himem) (`HIMEM.SYS`) | Provides extended memory and the high memory area (HMA). |
| [`IF`](#if) | Runs a command only if a condition is true. |
| [`JOIN`](#join) | Makes a drive appear as a directory of another drive. |
| [`KEYB`](#keyb) | Selects the keyboard layout of a country. |
| [`LABEL`](#label) | Gives a disk a name, or shows or removes it. |
| [`LH`](#lh) (`LOADHIGH`) | Loads a program into upper memory and leaves more memory to others. |
| [`LOADFIX`](#loadfix) | Runs a program that does not work in the lowest 64 KB of memory. |
| [`MD`](#md) (`MKDIR`) | Makes a new, empty directory. |
| [`MEM`](#mem) | Shows how much memory is used and free. |
| [`MODE`](#mode) | Sets up printers, serial ports, the screen and the keyboard. |
| [`MORE`](#more) | Shows text one screen at a time. |
| [`MOVE`](#move) | Puts files into another directory, or gives a file or directory a new name. |
| [`NLSFUNC`](#nlsfunc) | Loads the country information that CHCP needs. |
| [`PATH`](#path) | Shows or sets the directories in which DOS looks for programs. |
| [`PAUSE`](#pause) | Stops a batch file until a key is pressed. |
| [`PRINT`](#print) | Prints text files while you go on working. |
| [`PROMPT`](#prompt) | Changes the prompt that DOS shows when it waits for a command. |
| [`QBASIC`](#qbasic) | Starts CK Basic to write and run BASIC programs. |
| [`RD`](#rd) (`RMDIR`) | Removes an empty directory. |
| [`RECOVER`](#recover) | Saves what can be read of a file on a damaged disk. |
| [`REM`](#rem) | Marks a line of a batch file or of CONFIG.SYS as a remark. |
| [`REN`](#ren) (`RENAME`) | Gives files new names. |
| [`REPLACE`](#replace) | Replaces files in a directory with newer ones, or adds files. |
| [`RESTORE`](#restore) | Restores files that BACKUP has saved. |
| [`SCANDISK`](#scandisk) | Checks disks for errors and repairs them. |
| [`SET`](#set) | Shows, sets or removes variables of the environment. |
| [`SETVER`](#setver) | Sets the DOS version that a program is told. |
| [`SHARE`](#share) | Lets several programs use the same files safely. |
| [`SHIFT`](#shift) | Moves the parameters of a batch file one place down. |
| [`SORT`](#sort) | Sorts the lines of a text. |
| [`SUBST`](#subst) | Gives a directory a drive letter. |
| [`SYS`](#sys) | Copies the system files and COMMAND.COM to a disk. |
| [`TIME`](#time) | Shows or sets the time. |
| [`TREE`](#tree) | Shows the directories of a drive as a tree. |
| [`TRUENAME`](#truename) | Shows the full real name of a file or directory. |
| [`TYPE`](#type) | Shows the contents of a text file. |
| [`UNDELETE`](#undelete) | Brings back files that DEL has deleted. |
| [`UNFORMAT`](#unformat) | Restores a disk that was formatted by mistake. |
| [`VER`](#ver) | Shows the DOS version. |
| [`VERIFY`](#verify) | Shows or sets whether DOS checks what it writes to disks. |
| [`VERSION`](#version) | Selects the DOS version that CK-DOS behaves like. |
| [`VOL`](#vol) | Shows the label and the serial number of a disk. |
| [`XCOPY`](#xcopy) | Copies files and directories with everything in them. |

## Detailed Command Entries

### APPEND

**Search directories for data files** — Lets programs open data files of other directories as if they were in the current one.

```text
APPEND [[drive:]path[;...]] [/X[:ON|:OFF]]
       [/PATH:ON|/PATH:OFF] [/E]
APPEND ;
```

- `[drive:]path`: A directory to search. Separate several with semicolons.
- `/X, /X:ON`: Searches the directories also when a program looks for files or starts another program.
- `/X:OFF`: Searches them only when a file is opened. This is the default.
- `/PATH:ON`: Searches them also for names that already have a path. This is the default.
- `/PATH:OFF`: Searches them only for names without a path.
- `/E`: Keeps the list in the environment variable APPEND. Only for the first APPEND after the start.
- `;`: Clears the list.

Without parameters APPEND shows the list.

Programs find the file, but one that saves it writes a new copy to the current directory. Clear the list with APPEND ; before you work with programs that save files.

**See also:** [`ASSIGN`](#assign) · [`PATH`](#path) · [`SUBST`](#subst)

### ASSIGN

**Use another drive** — Sends the disk operations for one drive to another drive.

```text
ASSIGN [x[:]=y[:] [...]]
ASSIGN /STATUS
```

- `x`: The drive letter that programs use.
- `y`: The drive that is used instead.
- `/STATUS`: Lists the assignments. /STA and /S do the same.

Without parameters ASSIGN takes all assignments back.

ASSIGN is for old programs that insist on a drive such as A:. SUBST does the same in a safer way: SUBST A: C:\ instead of ASSIGN A=C. Do not use FORMAT, DISKCOPY, BACKUP, LABEL or PRINT on an assigned drive.

**See also:** [`JOIN`](#join) · [`SUBST`](#subst)

### ATTRIB

**File attributes** — Shows or changes the attributes of files.

```text
ATTRIB [+R|-R] [+A|-A] [+S|-S] [+H|-H]
       [[drive:][path]filename] [/S]
```

- `+`: Turns the attribute on.
- `-`: Turns the attribute off.
- `R`: Read-only: the file cannot be changed or deleted.
- `A`: Archive: the file has changed since the last backup.
- `S`: System file.
- `H`: Hidden: DIR does not list the file.
- `/S`: Includes the files in all directories below.

Without a file name ATTRIB works on all files of the current directory. Several attributes can be given at once, as in ATTRIB +R -A *.TXT.

With CKLFN loaded ATTRIB takes long names, in quotes if they have spaces, and lists them.

**See also:** [`COPY`](#copy) · [`DEL`](#del) · [`DIR`](#dir) · [`XCOPY`](#xcopy)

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

Use LH (Load High) to place background helpers like DOSKEY (command history) and CKLFN (long filenames) in upper memory. Edit the file with EDIT C:\AUTOEXEC.BAT.

**See also:** [`CKLFN`](#cklfn) · [`CONFIG`](#config) · [`DOSKEY`](#doskey) · [`LH`](#lh) · [`PATH`](#path)

### BACKUP

**Back up files** — Saves files to another disk, on as many disks as it needs.

```text
BACKUP source drive: [/S] [/M] [/A] [/F[:size]]
       [/D:date [/T:time]]
       [/L[:[drive:][path]logfile]]
```

- `source`: The files, directory or drive to save.
- `drive:`: The drive that takes the backup.
- `/S`: Includes subdirectories.
- `/M`: Leaves out files that are already saved and have not changed.
- `/A`: Adds the files to an existing backup instead of replacing it.
- `/F[:size]`: Size for disks that have to be formatted: 160, 180, 320, 360, 720, 1200 or 1440 KB.
- `/D:date`: Saves only files changed on or after this date.
- `/T:time`: Saves only files changed at or after this time. Goes with /D.
- `/L[:logfile]`: Writes a list of the files. Without a name the list is BACKUP.LOG in the root directory of the source drive.

BACKUP packs the files, so only RESTORE can read them. New disks are formatted first; FORMAT.COM has to be in the PATH.

Errorlevel: 0 done, 1 no files found, 2 some files not saved, 3 ended with Ctrl+C, 4 other error.

**See also:** [`FORMAT`](#format) · [`RESTORE`](#restore) · [`XCOPY`](#xcopy)

### BREAK

**Extended Ctrl+C checking** — Shows or sets how often DOS looks for Ctrl+C.

```text
BREAK [ON|OFF]
```

- `ON`: Checks for Ctrl+C at every DOS call.
- `OFF`: Checks only when a program uses the keyboard, the screen or a printer.

Without parameters BREAK shows the setting.

BREAK=ON is also a line for CONFIG.SYS.

**See also:** [`CTTY`](#ctty) · [`VERIFY`](#verify)

### CALL

**Call a batch file from another** — Runs a batch file from another one and comes back.

```text
CALL [drive:][path]filename [parameters]
```

- `filename`: The batch file to run.
- `parameters`: What the batch file gets as %1, %2 and so on.

Without CALL the first batch file ends when it starts the second. CALL also runs programs and internal commands.

**See also:** [`GOTO`](#goto) · [`IF`](#if) · [`SHIFT`](#shift)

### CD

**Current directory** — Shows or changes the current directory.

- **Spellings:** `CD`, `CHDIR`

```text
CD [drive:][path]
CD ..
```

- `..`: Goes to the directory above.

CHDIR is the same command. CD drive: shows the current directory of that drive, CD alone that of the current one.

CD \ goes to the root directory. A path with a drive letter changes the directory of that drive without going there; type the letter alone, such as D:, to change the drive.

With CKLFN loaded CD takes and shows long names: CD "My Documents".

**See also:** [`CKLFN`](#cklfn) · [`DIR`](#dir) · [`MD`](#md) · [`RD`](#rd) · [`TRUENAME`](#truename)

### CHCP

**Active code page** — Shows or sets the active code page.

```text
CHCP [nnn]
```

- `nnn`: The number of a code page that is prepared, such as 437 or 850.

Without a number CHCP shows the active code page.

NLSFUNC has to be loaded first, and each device needs its code pages, see MODE.

**See also:** [`KEYB`](#keyb) · [`MODE`](#mode) · [`NLSFUNC`](#nlsfunc)

### CHKDSK

**Check a disk (FAT12, FAT16, FAT32)** — Checks a disk and reports its space and the free memory.

```text
CHKDSK [drive:][[path]filename] [/F] [/V]
```

- `drive:`: The disk to check, without it the current one.
- `filename`: Files to check for pieces in different places.
- `/F`: Repairs the errors that are found.
- `/V`: Lists every file that is checked.

Without /F CHKDSK changes nothing. With /F it asks whether lost clusters become files, named FILE0000.CHK and so on, or free space.

Do not repair a disk while Windows runs. SCANDISK can do more, and shows what it does.

Errorlevel: 0; with VERSION=6.20 or higher 255 if errors were found, also if /F repaired them, but 0 if /F only freed lost clusters.

**See also:** [`FDISK`](#fdisk) · [`FORMAT`](#format) · [`MEM`](#mem) · [`RECOVER`](#recover) · [`SCANDISK`](#scandisk)

### CHOICE

**Ask for a key in a batch file** — Waits until one of the given keys is pressed.

```text
CHOICE [/C[:]choices] [/N] [/S] [/T[:]c,nn] [text]
```

- `/C[:]choices`: The keys to choose from. Without /C they are Y and N.
- `/N`: Does not show the keys after the text.
- `/S`: Tells capital and small letters apart.
- `/T[:]c,nn`: Chooses c after nn seconds, 0 to 99.
- `text`: What to show first. Put it in quotes if it contains a /.

The errorlevel is the place of the key in the list: 1 for the first, 2 for the second. It is 0 after Ctrl+C and 255 after an error.

IF ERRORLEVEL is true for the number and all above it, so ask for the highest first: IF ERRORLEVEL 2 GOTO NO, then IF ERRORLEVEL 1 GOTO YES.

**See also:** [`GOTO`](#goto) · [`IF`](#if) · [`PAUSE`](#pause)

### CKLFN

**Long filenames (CKLFN.COM)** — Lets commands and programs use long file names.

- **Spellings:** `CKLFN`, `LFN`

```text
[LH] CKLFN [/U]
```

- `LH`: Puts CKLFN into upper memory.
- `/U`: Removes CKLFN from memory.

CKLFN gives programs the long name functions of Windows 95 (INT 21h AH=71h) on FAT12, FAT16 and FAT32 drives. Names have up to 255 characters. Load it in AUTOEXEC.BAT with LH C:\DOS\CKLFN.COM. It steps back while Windows 3.x runs.

Put names with spaces in quotes, as in MD "My Files". DIR, MD, RD, CD, COPY, TYPE, REN, DEL, ATTRIB, COMP, DELTREE, FC and MOVE take long names.

Long names are stored in Unicode and shown in the active code page: 437, 850, 852, 860, 862, 863 or 865. A character that it does not have is shown as _.

**See also:** [`AUTOEXEC`](#autoexec) · [`CONFIG`](#config) · [`DIR`](#dir) · [`LH`](#lh) · [`VERSION`](#version)

### CLS

**Clear the screen** — Empties the screen and puts the cursor at the top.

```text
CLS
```

With ANSI.SYS loaded the colours that are set stay.

**See also:** [`ECHO`](#echo) · [`PROMPT`](#prompt)

### COMMAND

**Command processor** — Starts another copy of the command processor.

```text
COMMAND [[drive:]path] [device] [/E:nnnnn] [/P]
        [/MSG] [/F] [/D] [/C command]    (before version 6.20)
        [/MSG] [/F] [/D] [/Y] [/C command | /K command]    (from version 6.20 on)
```

- `[drive:]path`: The directory of COMMAND.COM. It sets COMSPEC.
- `device`: The device for input and output, see CTTY.
- `/E:nnnnn`: Size of the environment in bytes, 160 to 32768.
- `/P`: Stays in memory: EXIT does not end it.
- `/MSG`: Keeps the error messages in memory. Goes with /P.
- `/F`: Answers disk errors with Fail instead of asking.
- `/D`: With /P, does not run AUTOEXEC.BAT and does not ask for date and time.
- `/Y` (from version 6.20 on): With /C or /K, asks before each command, also in a batch file.
- `/C command`: Runs the command and ends. Must be the last parameter.
- `/K command` (from version 6.20 on): Runs the command and stays. Must be the last parameter.

Programs start COMMAND.COM to let you type commands; EXIT takes you back. The line SHELL=C:\COMMAND.COM C:\ /E:512 /P in CONFIG.SYS gives the first one a larger environment.

/K and /Y work with every VERSION=. COMMAND /Y /C TEST.BAT goes through a batch file line by line: answer Y or N, Esc runs the rest, F5 skips it.

**See also:** [`CTTY`](#ctty) · [`EXIT`](#exit) · [`PATH`](#path) · [`SET`](#set)

### COMP

**Compare files byte by byte** — Shows the bytes in which files differ.

```text
COMP [file1] [file2] [/D] [/A] [/L] [/N=number] [/C]
```

- `file1, file2`: The files to compare: names, wildcards or directories.
- `/D`: Shows differences as decimal numbers instead of hexadecimal ones.
- `/A`: Shows differences as characters.
- `/L`: Shows line numbers instead of offsets.
- `/N=number`: Compares only this number of lines of each file.
- `/C`: Ignores the case of the letters A to Z.

COMP asks for names that are missing.

COMP gives up after ten differences and does not compare files of different size, unless /N is given. FC finds lines that were added or removed.

With CKLFN loaded names in quotes can be long names.

**See also:** [`DISKCOMP`](#diskcomp) · [`FC`](#fc)

### CONFIG

**CONFIG.SYS startup file** — Sets up memory, drivers and DOS itself when the PC starts.

- **Spellings:** `CONFIG`, `CONFIG.SYS`

```text
DEVICE=C:\DOS\HIMEM.SYS
DEVICE=C:\DOS\EMM386.EXE RAM
DOS=HIGH,UMB
FILES=30
```

CONFIG.SYS in the root directory runs first at boot. Put HIMEM.SYS first; DOS=HIGH,UMB then moves DOS out of conventional memory. EMM386.EXE RAM adds expanded memory, NOEMS gives more upper memory instead.

DEVICEHIGH= loads a driver into upper memory, INSTALL= a program. FILESHIGH=, FCBSHIGH=, LASTDRIVEHIGH= and STACKSHIGH= put the tables of DOS there.

SET NAME=value sets a variable. NUMLOCK=OFF turns Num Lock off. A ? before the = asks at each start, as in DEVICE?=.

F5 at the start skips CONFIG.SYS and AUTOEXEC.BAT, F8 asks before each of their lines. Before VERSION=6.20 there is no time to wait for them: press the key before CK-DOS starts.

Start menu: the block [MENU] has a line MENUITEM=block,text for each choice, and may have SUBMENU=block,text, MENUDEFAULT=block,seconds and MENUCOLOR=text,background. A line [block] begins the lines of a choice, [COMMON] those of all; INCLUDE=block adds another block. GOTO %CONFIG% in AUTOEXEC.BAT follows the choice.

For Windows 3.1 keep the default version. VERSION=6.22 selects the behaviour of MS-DOS 6.22, 7.10 is for programs that ask for DOS 7.

**See also:** [`AUTOEXEC`](#autoexec) · [`EMM386`](#emm386) · [`HIMEM`](#himem) · [`MEM`](#mem) · [`VERSION`](#version)

### COPY

**Copy or combine files** — Copies files to another place or name, or joins them.

```text
COPY [/A|/B] source [/A|/B] [+ source [/A|/B] ...]
     [destination [/A|/B]] [/V]
     [/Y|/-Y]    (from version 6.20 on)
```

- `source`: The files to copy. Files joined with + become one.
- `destination`: The directory or name for the copy. Without it the copy goes to the current directory.
- `/A`: Text file: the file ends at the first Ctrl+Z.
- `/B`: Binary file: the whole file counts.
- `/V`: Checks that the copy can be read.
- `/Y` (from version 6.20 on): Overwrites files without asking.
- `/-Y` (from version 6.20 on): Asks before it overwrites a file.

(from version 6.20 on) SET COPYCMD=/Y or /-Y sets the default. Otherwise COPY asks when it is typed, but not in a batch file.

/Y, /-Y and COPYCMD work with every VERSION=. Before 6.20 COPY overwrites files without asking unless /-Y is given; from 6.20 on it asks at the prompt.

COPY CON FILE.TXT writes what you type to a file, up to Ctrl+Z. COPY A.TXT+B.TXT C.TXT joins two files.

With CKLFN loaded COPY takes long names in quotes and keeps the spelling of the new name: COPY C:\CONFIG.SYS "My Backup.txt".

**See also:** [`CKLFN`](#cklfn) · [`DEL`](#del) · [`DIR`](#dir) · [`MOVE`](#move) · [`REN`](#ren) · [`XCOPY`](#xcopy)

### CTTY

**Controlling terminal** — Changes the device that commands are typed on and printed to.

```text
CTTY device
```

- `device`: Such as AUX, COM1 or COM2. CTTY CON goes back to the keyboard and the screen.

Programs that use the screen or keyboard directly do not follow CTTY.

**See also:** [`COMMAND`](#command) · [`MODE`](#mode)

### DATE

**System date** — Shows or sets the date.

```text
DATE [date]
```

- `date`: The new date in the form of your country, for example 12-31-26.

Without a date DATE shows the current one and asks for a new one. Press Enter to keep it.

The years 1980 to 2099 are possible. COUNTRY= in CONFIG.SYS sets the form.

**See also:** [`TIME`](#time) · [`VER`](#ver)

### DEBUG

**Program debugger** — Tests and changes programs and shows memory.

```text
DEBUG [[drive:][path]filename [parameters]]
```

- `filename`: The file to load.
- `parameters`: The command line for the program that is tested.

In DEBUG type ? for a list of its commands and Q to leave.

DEBUG assembles and unassembles 8086 instructions, runs a program step by step and shows and changes registers, memory, ports and disk sectors. A wrong command can damage a disk.

**See also:** [`EXE2BIN`](#exe2bin) · [`MEM`](#mem)

### DEL

**Delete files** — Deletes files.

- **Spellings:** `DEL`, `ERASE`

```text
DEL [drive:][path]filename [/P]
```

- `filename`: The files to delete. The name of a directory stands for all files in it.
- `/P`: Asks before each file.

ERASE is the same command.

DEL asks before it deletes all files of a directory. It skips read-only files and does not delete directories, see RD and DELTREE. UNDELETE may bring a file back if nothing was written since.

With CKLFN loaded DEL takes long names in quotes and deletes just the files that DIR lists for the same pattern. Without it, all characters after a * are ignored: DEL A*1.TXT also deletes AB2.TXT.

**See also:** [`CKLFN`](#cklfn) · [`DELTREE`](#deltree) · [`DIR`](#dir) · [`RD`](#rd) · [`UNDELETE`](#undelete)

### DELTREE

**Delete a directory with its contents** — Deletes directories with everything in them.

```text
DELTREE [/Y] [drive:]path [[drive:]path ...]
```

- `/Y`: Deletes without asking.
- `path`: A directory or file. Wildcards take directories and files.

DELTREE also deletes hidden, system and read-only files. Be careful with wildcards.

With CKLFN loaded DELTREE takes long names in quotes.

**See also:** [`DEL`](#del) · [`RD`](#rd)

### DIR

**Directory listing** — Lists files and directories.

```text
DIR [drive:][path][filename] [/P] [/W]
    [/A[[:]attributes]] [/O[[:]order]] [/S] [/B] [/L]
    [/C[H]]    (from version 6.20 on)
```

- `/P`: Waits after each screen.
- `/W`: Lists only names, side by side.
- `/A`: Lists all entries, or those with the attributes: D directories, R read-only, H hidden, S system, A archive. - before a letter means not.
- `/O`: Sorts by N name, E extension, S size, D date, G directories first. - before a letter reverses. /O alone sorts by G and N.
- `/C[H]` (from version 6.20 on): Accepted for compressed drives, which CK-DOS does not have.
- `/S`: Includes all directories below.
- `/B`: Lists only names, without heading and totals.
- `/L`: Shows names in small letters.

SET DIRCMD= sets switches for every DIR. A switch with -, such as /-W, turns one of them off.

VERSION= selects the look: that of MS-DOS 5 by default, numbers as 12,345 from 6.20 on, the columns of Windows 95 from 7.00 on. /C, /CH and /O:C are accepted with every version.

With CKLFN loaded DIR shows long names too and takes them in quotes: DIR "My Notes".

**See also:** [`ATTRIB`](#attrib) · [`CD`](#cd) · [`CKLFN`](#cklfn) · [`TREE`](#tree)

### DISKCOMP

**Compare diskettes** — Compares two diskettes track by track.

```text
DISKCOMP [drive1: [drive2:]] [/1] [/8]
```

- `drive1:, drive2:`: The drives of the diskettes. For one drive DISKCOMP asks you to change them.
- `/1`: Compares only the first side.
- `/8`: Compares only 8 sectors of each track.

Files copied with COPY are at other places of the diskette, so compare those with COMP or FC.

Errorlevel: 0 equal, 1 different, 2 ended with Ctrl+C, 4 wrong drive or parameter, or a read error.

**See also:** [`COMP`](#comp) · [`DISKCOPY`](#diskcopy) · [`FC`](#fc)

### DISKCOPY

**Copy diskettes** — Copies a whole diskette to another one of the same type.

```text
DISKCOPY [drive1: [drive2:]] [/1] [/V]
         [/M]    (from version 6.20 on)
```

- `drive1:`: The drive of the diskette to copy.
- `drive2:`: The drive of the copy. It can be the same: DISKCOPY asks you to change the diskettes.
- `/1`: Leaves out the second side.
- `/V`: Checks the copy.
- `/M` (from version 6.20 on): Accepted: the diskette is copied in several passes from memory, as always in CK-DOS.

Everything on the second diskette is lost.

A diskette that is not formatted is formatted while it is written.

Errorlevel: 0 done, 1 a track could not be read or written, 2 ended with Ctrl+C, 4 wrong drive or parameter, or another error.

**See also:** [`DISKCOMP`](#diskcomp) · [`FORMAT`](#format) · [`XCOPY`](#xcopy)

### DOSKEY

**Command history and macros** — Recalls and edits command lines, and runs macros.

```text
DOSKEY [/REINSTALL] [/BUFSIZE=size] [/MACROS]
       [/HISTORY] [/INSERT|/OVERSTRIKE]
       [macroname=[text]]
```

- `/REINSTALL`: Installs a new copy.
- `/BUFSIZE=size`: Memory for commands and macros in bytes, up to 4096. Only when DOSKEY is loaded.
- `/MACROS`: Lists the macros. /M does the same.
- `/HISTORY`: Lists the commands in memory. /H does the same.
- `/INSERT`: New text moves the old text to the right.
- `/OVERSTRIKE`: New text replaces the old text. This is the default.
- `macroname`: The name of a macro. Without text the macro is deleted.
- `text`: The commands of the macro.

Keys: Up and Down recall commands, Esc clears the line, F7 lists the commands, Alt+F7 deletes them, F8 searches, F9 takes a command by its number, Alt+F10 deletes the macros.

In a macro $T separates commands, $1 to $9 stand for the parameters and $* for all of them, $L $G $B for < > and |, $$ for $.

Load DOSKEY with LH DOSKEY in AUTOEXEC.BAT. Example: DOSKEY D=DIR /W $*

**See also:** [`AUTOEXEC`](#autoexec) · [`HELP`](#help) · [`LH`](#lh) · [`PROMPT`](#prompt)

### DOSSHELL

**CK-DOS Shell file manager** — Starts the CK-DOS Shell to manage files and start programs.

```text
DOSSHELL [/T[:res]] [/G[:res]] [/B]
```

- `/T[:res]`: Text mode. L or 1 shows 25 rows, M, H or 2 shows 50.
- `/G[:res]`: Accepted; the shell stays in text mode.
- `/B`: Black and white.

The shell shows drives, directories and files, and copies, moves, renames and starts them with the keyboard or the mouse. F3 or Alt+F4 ends it.

**See also:** [`DIR`](#dir) · [`EDIT`](#edit) · [`HELP`](#help) · [`QBASIC`](#qbasic)

### ECHO

**Show text, or commands** — Shows a text, or sets whether batch files show their commands.

```text
ECHO [ON|OFF]
ECHO text
ECHO.
```

- `ON`: Shows each command of a batch file before it runs.
- `OFF`: Does not show them.
- `text`: The text to show.

Without parameters ECHO shows the setting, ECHO. shows an empty line.

@ in front of a single command hides that command: @ECHO OFF.

**See also:** [`CLS`](#cls) · [`PROMPT`](#prompt) · [`TYPE`](#type)

### EDIT

**CK Edit text editor (EDIT.COM)** — Starts the CK-DOS Editor to create and change text files.

```text
EDIT [[drive:][path]filename] [/B] [/G] [/H] [/NOHI]
```

- `filename`: The file to edit.
- `/B`: Black and white.
- `/G`: Faster output on a CGA screen, which may flicker.
- `/H`: As many rows as the display can show.
- `/NOHI`: Only the eight dark colours.

The editor has menus, a clipboard, search and replace, and uses the mouse. F1 shows its help.

First-party MIT software by C. Klukas; no Microsoft editor code or help text is used.

**See also:** [`AUTOEXEC`](#autoexec) · [`CONFIG`](#config) · [`EDLIN`](#edlin) · [`HELP`](#help) · [`QBASIC`](#qbasic)

### EDLIN

**Line editor** — Edits a text file line by line.

```text
EDLIN [drive:][path]filename [/B]
```

- `filename`: The file to edit. It is created if it does not exist.
- `/B`: Loads the whole file, past a Ctrl+Z.

In EDLIN type ? for a list of its commands, E to save and leave, Q to leave without saving.

**See also:** [`EDIT`](#edit) · [`TYPE`](#type)

### EMM386

**Expanded and upper memory (386 and higher)** — Shows the state of EMM386, or as a driver provides expanded and upper memory.

- **Spellings:** `EMM386`, `EMM386.EXE`

```text
EMM386 [ON|OFF|AUTO] [W=ON|W=OFF]
DEVICE=[drive:][path]EMM386.EXE [RAM|NOEMS] [memory]
       [MIN=size] [FRAME=address|FRAME=NONE|/Pmmmm]
       [I=mmmm-nnnn] [X=mmmm-nnnn] [NOVCPI]
```

- `ON, AUTO`: Accepted; EMM386 is always active.
- `OFF`: Refused: EMM386 cannot be turned off.
- `W=`: Accepted for a Weitek coprocessor, without effect.
- `RAM`: Provides expanded memory and upper memory.
- `NOEMS`: Provides upper memory only, 64 KB more of it.
- `memory`: Expanded memory in KB.
- `MIN=size`: Expanded memory in KB that is kept free for it.
- `FRAME=, /P`: Segment address of the page frame, such as E000. FRAME=NONE: no page frame.
- `I=`: Uses this address range for upper memory.
- `X=`: Leaves this address range alone.
- `NOVCPI`: No VCPI for DOS extenders.

The DEVICE line stands in CONFIG.SYS after HIMEM.SYS. DOS=UMB lets DOS use the upper memory, see LH and CONFIG.

Windows 3.1 runs over EMM386 in standard and 386 enhanced mode. First-party MIT software by C. Klukas.

**See also:** [`CONFIG`](#config) · [`HIMEM`](#himem) · [`LH`](#lh) · [`MEM`](#mem)

### EXE2BIN

**Convert EXE to binary** — Converts an .EXE program to a plain memory image.

```text
EXE2BIN [drive:][path]input [[drive:][path]output]
```

- `input`: The .EXE file.
- `output`: The file to create. Without it the name of the input with the extension .BIN.

The program must be smaller than 64 KB and have no stack segment. If it starts at 100h the output is a .COM file. If it needs segment addresses EXE2BIN asks for the segment it will be loaded to.

**See also:** [`DEBUG`](#debug) · [`MEM`](#mem)

### EXIT

**Leave the command processor** — Ends COMMAND.COM and returns to the program that started it.

```text
EXIT
```

EXIT does nothing in the first COMMAND.COM and in one started with /P.

**See also:** [`COMMAND`](#command)

### EXPAND

**Expand compressed files** — Expands files of installation disks that are stored in compressed form.

```text
EXPAND [drive:][path]filename [...] destination
```

- `filename`: The files to expand, without wildcards.
- `destination`: A new name for one file, or an existing directory or drive for several.

A file that is not compressed is copied as it is. The files of MS-DOS 5 and 6 disks can be expanded.

Errorlevel: 0 done, 1 error.

**See also:** [`COPY`](#copy) · [`REPLACE`](#replace) · [`XCOPY`](#xcopy)

### FASTOPEN

**Remember where files are** — Keeps the places of files and directories in memory to open them faster.

```text
FASTOPEN drive:[[=]n] [drive:[[=]n] ...] [/X]
```

- `drive:`: A hard disk.
- `n`: How many names to keep, 10 to 999.
- `/X`: Keeps them in expanded memory.

Load it once, in AUTOEXEC.BAT or with INSTALL= in CONFIG.SYS. Do not use it together with Windows or with programs that reorder a disk.

**See also:** [`CONFIG`](#config) · [`LH`](#lh)

### FC

**Compare files and show differences** — Shows where files differ, as text or byte by byte.

```text
FC [/A] [/C] [/L] [/LBn] [/N] [/T] [/W] [/nnnn]
   file1 file2
FC /B file1 file2
```

- `/A`: Shows only the first and last line of each difference.
- `/B`: Compares byte by byte. Default for .EXE .COM .SYS .OBJ .LIB .BIN files.
- `/C`: Ignores the case of letters.
- `/L`: Compares as text, line by line.
- `/LBn`: Gives up after n lines that differ, 100 without this switch.
- `/N`: Shows line numbers.
- `/T`: Compares tabs as they are, not as the spaces they stand for.
- `/W`: Treats several blanks and tabs as one.
- `/nnnn`: This number of lines must match again after a difference, 2 without this switch.

Wildcards compare sets of files. With CKLFN loaded names in quotes can be long names.

**See also:** [`COMP`](#comp) · [`DISKCOMP`](#diskcomp) · [`FIND`](#find)

### FDISK

**Hard disk partitions** — Creates, shows and deletes the partitions of a hard disk.

```text
FDISK
FDISK /STATUS
FDISK /MBR [disk]
FDISK disk /PRI:size [/EXT:size] [/LOG:size] [/Q]
```

- `/STATUS`: Lists the disks and partitions.
- `/MBR`: Writes new startup code to the disk; the partitions stay.
- `disk`: The number of the disk, 1 for the first.
- `/PRI:size`: Creates a primary partition of this size in MB, without menus.
- `/EXT:size`: Creates an extended partition.
- `/LOG:size`: Creates a logical drive in it.
- `/Q`: Does not restart the PC afterwards.

Without parameters FDISK shows its menus. Deleting a partition destroys the files on it.

FDISK knows FAT12, FAT16 and FAT32 partitions on disks of up to 2 TB (LBA). Restart after a change, then use FORMAT on each new drive.

**See also:** [`CHKDSK`](#chkdsk) · [`FORMAT`](#format) · [`SYS`](#sys)

### FIND

**Search files for text** — Shows the lines of files that contain a text.

```text
FIND [/V] [/C] [/N] [/I] "text"
     [[drive:][path]filename ...]
```

- `/V`: Shows the lines that do not contain the text.
- `/C`: Shows only how many lines there are.
- `/N`: Shows line numbers.
- `/I`: Ignores the case of the letters A to Z.
- `"text"`: The text, always in quotes. A quote in it is written twice.
- `filename`: The files to search, without wildcards.

Without a file name FIND reads the keyboard or the output of another command: DIR | FIND "TXT".

Errorlevel: 0 done, also if a file does not exist, 2 wrong command line. With VERSION=6.20 or higher: 0 found, 1 not found, 2 wrong command line or a file does not exist.

**See also:** [`MORE`](#more) · [`SORT`](#sort) · [`TYPE`](#type)

### FOR

**Repeat a command** — Runs a command for each file or word of a list.

```text
FOR %variable IN (list) DO command [parameters]
```

- `%variable`: A letter. In batch files write %%variable.
- `(list)`: File names, wildcards or words, separated by blanks.
- `command`: The command; %variable in it becomes the file name or word.

Example: FOR %F IN (*.TXT *.DOC) DO TYPE %F. A FOR cannot run another FOR.

**See also:** [`IF`](#if) · [`SET`](#set)

### FORMAT

**Format a disk (FAT12, FAT16, FAT32)** — Prepares a disk for DOS and checks it.

```text
FORMAT drive: [/V[:label]] [/Q] [/U] [/F:size]
       [/B|/S] [/FS:FAT32]
FORMAT drive: /T:tracks /N:sectors [/V[:label]] [/Q]
       [/U] [/B|/S]
FORMAT drive: [/1] [/4] [/V[:label]] [/Q] [/U] [/B|/S]
FORMAT drive: /8 [/1] [/4] [/Q] [/U] [/B|/S]
```

- `/V[:label]`: The volume label. Without /V FORMAT asks for it.
- `/Q`: Quick: clears a formatted disk without checking it.
- `/U`: Checks the disk again and, on diskettes, overwrites all data. Nothing is saved for UNFORMAT.
- `/F:size`: Diskette size in KB: 160, 180, 320, 360, 720, 1200 or 1440.
- `/T:tracks`: Tracks per side.
- `/N:sectors`: Sectors per track.
- `/1`: One side only.
- `/4`: A 360 KB diskette in a 1.2 MB drive.
- `/8`: Eight sectors per track. Such a disk gets no volume label.
- `/B`: Leaves room for the system files.
- `/S`: Copies the system files, so that the disk can start DOS.
- `/C` (from version 6.20 on): Tries bad clusters again. Goes with every form.
- `/FS:FAT32`: Makes the hard disk drive FAT32.

FORMAT erases the disk. Without /U it first saves what UNFORMAT needs to bring the files back. Switches of different forms cannot be combined.

FAT32 is possible from 33 MB on; drives over 2 GB are always FAT32.

/SELECT, /BACKUP and /AUTOTEST are for other programs: they format without some or all of the questions.

Errorlevel: 0 done, 3 ended with Ctrl+C, 4 error, 5 the question was answered with N.

**See also:** [`CHKDSK`](#chkdsk) · [`DISKCOPY`](#diskcopy) · [`FDISK`](#fdisk) · [`LABEL`](#label) · [`SYS`](#sys) · [`UNFORMAT`](#unformat)

### GOTO

**Jump within a batch file** — Goes on with another line of a batch file.

```text
GOTO label
```

- `label`: A line that begins with a colon and this name. The first eight characters count.

Example: GOTO END jumps to the line :END. A label that does not exist ends the batch file.

**See also:** [`CALL`](#call) · [`IF`](#if)

### GRAFTABL

**Characters for CGA graphics** — Loads the characters above 127 for the graphics mode of a CGA.

```text
GRAFTABL [nnn]
GRAFTABL /STATUS
```

- `nnn`: The code page of the characters: 437, 850, 860, 863 or 865.
- `/STATUS`: Shows which code page is loaded. /STA does the same.

An EGA or VGA has these characters itself.

**See also:** [`CHCP`](#chcp) · [`MODE`](#mode)

### GRAPHICS

**Print graphics screens** — Lets Shift+Print Screen print graphics screens.

```text
GRAPHICS [type] [[drive:][path]filename] [/R] [/B]
         [/LCD] [/PRINTBOX:STD|/PRINTBOX:LCD]
```

- `type`: The printer: GRAPHICS, GRAPHICSWIDE, THERMAL, COLOR1, COLOR4, COLOR8, or for HP printers HPDEFAULT, LASERJET, LASERJETII, DESKJET, PAINTJET, QUIETJET, QUIETJETPLUS, RUGGEDWRITER, RUGGEDWRITERWIDE, THINKJET.
- `filename`: A file with printer descriptions. Without it GRAPHICS.PRO is used.
- `/R`: Keeps the black background instead of printing on white paper.
- `/B`: Prints the background colour. Only for COLOR4 and COLOR8.
- `/LCD`: Uses the proportions of an LCD screen.
- `/PRINTBOX:`: Selects the proportions: STD or LCD. /PB: does the same.

**See also:** [`MODE`](#mode) · [`PRINT`](#print)

### HELP

**CK Help (HELP.COM)** — Shows help for all commands of CK-DOS on the full screen.

```text
HELP [topic]
```

- `topic`: A command, or a topic such as CONFIG, AUTOEXEC, HIMEM or VERSION.

A command followed by /? shows a short help without HELP.

Tab moves between the list, the search field and the text. In the text Up, Down, PgUp and PgDn scroll, Left and Right select a link and Enter follows it. Type in the search field to shorten the list. Esc ends HELP.

First-party MIT software and texts by C. Klukas; no Microsoft help text is used.

**See also:** [`AUTOEXEC`](#autoexec) · [`CONFIG`](#config) · [`EDIT`](#edit) · [`VERSION`](#version)

### HIMEM

**Extended memory driver (XMS 3.0)** — Provides extended memory and the high memory area (HMA).

- **Spellings:** `HIMEM`, `HIMEM.SYS`

```text
DEVICE=[drive:][path]HIMEM.SYS [/INT15=kb]
       [/NUMHANDLES=n] [/HMAMIN=kb] [/NOUMB]
```

- `/INT15=kb`: Leaves this extended memory to programs that use INT 15h, 64 KB or more.
- `/NUMHANDLES=n`: Number of memory blocks that programs can use, 1 to 128; 32 without this switch.
- `/HMAMIN=kb`: Smallest use of the HMA that is allowed, 0 to 63.
- `/NOUMB`: Provides no upper memory.

HIMEM.SYS stands first in CONFIG.SYS, before DOS=HIGH and EMM386.EXE. It needs a 286 or higher. Without EMM386 it also provides upper memory where the PC allows it.

The other switches of MS-DOS, such as /MACHINE: and /TESTMEM:, are accepted without effect. First-party MIT software by C. Klukas.

**See also:** [`CONFIG`](#config) · [`EMM386`](#emm386) · [`LH`](#lh) · [`MEM`](#mem)

### IF

**Run a command on a condition** — Runs a command only if a condition is true.

```text
IF [NOT] ERRORLEVEL number command
IF [NOT] text1==text2 command
IF [NOT] EXIST filename command
```

- `NOT`: Runs the command if the condition is false.
- `ERRORLEVEL number`: True if the last program ended with this number or a higher one.
- `text1==text2`: True if both texts are equal; the case counts.
- `EXIST filename`: True if there is such a file.
- `command`: The command to run.

If a text can be empty put both in quotes: IF "%1"=="" GOTO USAGE. To test for a directory use EXIST C:\DIR\NUL.

**See also:** [`CHOICE`](#choice) · [`FOR`](#for) · [`GOTO`](#goto)

### JOIN

**Show a drive as a directory** — Makes a drive appear as a directory of another drive.

```text
JOIN [drive1: [drive2:]path]
JOIN drive1: /D
```

- `drive1:`: The drive to join.
- `drive2:`: The drive with the directory.
- `path`: A directory below the root. It must be empty; if it does not exist it is created.
- `/D`: Takes the join of the drive back.

Without parameters JOIN lists the joined drives.

The drive cannot be used by its own letter while it is joined. Do not use CHKDSK, DISKCOPY, FORMAT or LABEL on it.

**See also:** [`ASSIGN`](#assign) · [`SUBST`](#subst)

### KEYB

**Keyboard layout** — Selects the keyboard layout of a country.

```text
KEYB [xx[,[nnn][,[drive:][path]filename]]] [/E]
     [/ID:nnn]
```

- `xx`: The layout: BE BR CF CZ DK FR GR HU IT JP LA NL NO PL PO SF SG SL SP SU SV UK US YU.
- `nnn`: The code page.
- `filename`: The file with the layouts, KEYBOARD.SYS without it.
- `/E`: The PC has an enhanced keyboard with 101 or 102 keys.
- `/ID:nnn`: Selects one of several keyboards of a country.

Without parameters KEYB shows the layout and the code page. Ctrl+Alt+F1 switches to the U.S. layout, Ctrl+Alt+F2 back.

GR is Germany, SP Spain, SV Sweden, SU Finland, SF and SG French and German Switzerland, CF Canada, LA Latin America, PO Portugal, YU former Yugoslavia, SL Slovakia. Name the directory that holds KEYBOARD.SYS, as in LH KEYB GR,,C:\DEV\KEYBOARD.SYS

**See also:** [`CHCP`](#chcp) · [`MODE`](#mode) · [`NLSFUNC`](#nlsfunc)

### LABEL

**Volume label** — Gives a disk a name, or shows or removes it.

```text
LABEL [drive:][label]
```

- `drive:`: The disk, without it the current one.
- `label`: The new label, up to 11 characters. Without it LABEL shows the old one and asks.

An empty answer deletes the label after a question. These characters are not allowed: * ? / \ | . , ; : + = < > [ ] ( ) & ^ and quotes.

LABEL refuses drives of SUBST, ASSIGN and JOIN and network drives.

**See also:** [`FORMAT`](#format) · [`VOL`](#vol)

### LH

**Load a program into upper memory** — Loads a program into upper memory and leaves more memory to others.

- **Spellings:** `LH`, `LOADHIGH`

```text
LH [drive:][path]filename [parameters]    (before version 6.20)
LH [/L:region[,minsize][;...]] [/S]    (from version 6.20 on)
   [drive:][path]filename [parameters]    (from version 6.20 on)
```

- `filename`: The program to load.
- `parameters`: What the program gets as its command line.
- `/L:region` (from version 6.20 on): Accepted: CK-DOS selects the memory block itself.
- `/S` (from version 6.20 on): Accepted, without effect.

LOADHIGH is the same command. A program that does not fit is loaded into conventional memory.

LH needs HIMEM.SYS or EMM386.EXE and DOS=UMB in CONFIG.SYS. It is meant for programs that stay in memory, such as DOSKEY and CKLFN. MEM /C shows the result.

/L and /S are accepted with every VERSION=.

**See also:** [`CONFIG`](#config) · [`EMM386`](#emm386) · [`HIMEM`](#himem) · [`MEM`](#mem)

### LOADFIX

**Load a program above 64 KB** — Runs a program that does not work in the lowest 64 KB of memory.

```text
LOADFIX [drive:][path]filename [parameters]
```

- `filename`: The program, batch file or command to run.
- `parameters`: What it gets as its command line.

Use it if a program ends with "Packed file is corrupt".

With DOS=HIGH programs can be loaded so low that some old packed ones fail. LOADFIX takes the memory below 64 KB until the program ends.

**See also:** [`LH`](#lh) · [`MEM`](#mem) · [`SETVER`](#setver)

### MD

**Create a directory** — Makes a new, empty directory.

- **Spellings:** `MD`, `MKDIR`

```text
MD [drive:]path
```

- `path`: The new directory. The one above it must exist.

MKDIR is the same command.

With CKLFN loaded MD takes long names in quotes: MD "Project Notes".

**See also:** [`CD`](#cd) · [`CKLFN`](#cklfn) · [`DIR`](#dir) · [`RD`](#rd)

### MEM

**Memory report** — Shows how much memory is used and free.

```text
MEM [/PROGRAM|/DEBUG|/CLASSIFY]    (before version 6.20)
MEM [/CLASSIFY|/DEBUG|/FREE|/MODULE name]    (from version 6.20 on)
    [/ALL] [/PAGE]    (from version 6.20 on)
```

- `/PROGRAM, /P` (before version 6.20): Lists the programs in memory and their addresses.
- `/DEBUG, /D` (before version 6.20): Lists drivers and other details too.
- `/CLASSIFY, /C` (before version 6.20): Lists programs by size, in conventional and in upper memory.
- `/CLASSIFY, /C` (from version 6.20 on): Lists programs by size, and a summary.
- `/DEBUG, /D` (from version 6.20 on): Lists all programs and drivers with their addresses.
- `/FREE, /F` (from version 6.20 on): Lists the free memory.
- `/MODULE, /M` (from version 6.20 on): Shows the memory of one program.
- `/ALL, /A` (from version 6.20 on): Shows the free part of the high memory area too.
- `/PAGE, /P` (from version 6.20 on): Waits after each screen.

The switches and the look depend on VERSION=: those of MS-DOS 5 by default, those of MS-DOS 6.22 from 6.20 on.

Use MEM /C to see what LH and DEVICEHIGH= have placed into upper memory.

**See also:** [`CONFIG`](#config) · [`EMM386`](#emm386) · [`HIMEM`](#himem) · [`LH`](#lh) · [`LOADFIX`](#loadfix)

### MODE

**Set up devices** — Sets up printers, serial ports, the screen and the keyboard.

```text
MODE LPTn[:] [COLS=c] [LINES=l] [RETRY=r]
MODE LPTn[:]=COMm[:]
MODE COMm[:] [BAUD=b] [PARITY=p] [DATA=d] [STOP=s]
     [RETRY=r]
MODE [display][,n]
MODE CON[:] [COLS=c] [LINES=n]
MODE CON[:] [RATE=r DELAY=d]
MODE device CP PREPARE=((nnn [...]) filename)
MODE device CP SELECT=nnn
MODE device CP REFRESH
MODE [device] [CP] [/STATUS]
```

- `LPTn`: A printer: LPT1 to LPT3. =COMm sends its output to a serial port.
- `COLS=c`: Characters per line: 80 or 132 for a printer, 40 or 80 for the screen.
- `LINES=l`: Lines per inch: 6 or 8.
- `LINES=n`: Rows on the screen: 25, 43 or 50. Needs ANSI.SYS.
- `RETRY=r`: What to do if the device is busy: E error, B report busy, P try on, R report ready, N nothing.
- `COMm`: A serial port: COM1 to COM4.
- `BAUD=b`: Speed: 110, 150, 300, 600, 1200, 2400, 4800, 9600 or 19200. Two digits are enough.
- `PARITY=p`: N none, E even, O odd, M mark, S space.
- `DATA=d`: Data bits: 5 to 8.
- `STOP=s`: Stop bits: 1, 1.5 or 2.
- `display`: 40, 80, BW40, BW80, CO40, CO80 or MONO.
- `RATE=r`: Speed of a key that is held down: 1 to 32.
- `DELAY=d`: Time until it repeats: 1 to 4 quarters of a second.
- `CP`: Code pages: PREPARE loads them from a file such as EGA.CPI, SELECT selects one, REFRESH loads them again.
- `/STATUS`: Shows the state of a device, or of all.

Short forms: MODE COM1:9600,N,8,1,P and MODE LPT1:132,8. Code pages need DISPLAY.SYS or PRINTER.SYS in CONFIG.SYS.

**See also:** [`CHCP`](#chcp) · [`CTTY`](#ctty) · [`GRAPHICS`](#graphics) · [`KEYB`](#keyb)

### MORE

**Show text screen by screen** — Shows text one screen at a time.

```text
MORE < [drive:][path]filename
command | MORE
```

- `filename`: The file to show.
- `command`: The command whose output is shown.

Press a key for the next screen, Ctrl+C to stop.

**See also:** [`FIND`](#find) · [`SORT`](#sort) · [`TYPE`](#type)

### MOVE

**Move and rename files** — Puts files into another directory, or gives a file or directory a new name.

```text
MOVE [/Y|/-Y] [drive:][path]filename[,...] destination
MOVE [/Y|/-Y] [drive:][path]directory newname
```

- `filename`: The files to move: names separated by commas, or wildcards.
- `destination`: The drive or directory to move them to. A single file can get a new name.
- `directory`: The directory to rename. It stays where it is.
- `newname`: Its new name.
- `/Y`: Overwrites files and creates the destination directory without asking.
- `/-Y`: Asks, in batch files too.

Without a switch SET COPYCMD=/Y or /-Y decides. Otherwise MOVE asks when it is typed, but not in a batch file.

With CKLFN loaded MOVE takes long names in quotes.

**See also:** [`COPY`](#copy) · [`MD`](#md) · [`REN`](#ren)

### NLSFUNC

**National language support** — Loads the country information that CHCP needs.

```text
NLSFUNC [[drive:][path]filename]
```

- `filename`: The file with the country information. Without it the one of the COUNTRY= line in CONFIG.SYS, or COUNTRY.SYS in the root directory.

NLSFUNC is loaded once, in AUTOEXEC.BAT or with INSTALL= in CONFIG.SYS.

**See also:** [`CHCP`](#chcp) · [`KEYB`](#keyb) · [`MODE`](#mode)

### PATH

**Where DOS looks for programs** — Shows or sets the directories in which DOS looks for programs.

```text
PATH [[drive:]path[;...]]
PATH ;
```

- `path`: The directories, separated by semicolons.
- `;`: Clears the list: only the current directory is searched.

Without parameters PATH shows the list.

DOS looks in the current directory first and takes .COM before .EXE before .BAT.

**See also:** [`APPEND`](#append) · [`AUTOEXEC`](#autoexec) · [`SET`](#set)

### PAUSE

**Wait for a key** — Stops a batch file until a key is pressed.

```text
PAUSE [text]
```

- `text`: A remark. It is shown only while ECHO is on.

Ctrl+C at a PAUSE ends the batch file. CHOICE can ask for certain keys.

**See also:** [`CHOICE`](#choice) · [`ECHO`](#echo) · [`REM`](#rem)

### PRINT

**Print in the background** — Prints text files while you go on working.

```text
PRINT [/D:device] [/B:size] [/U:ticks] [/M:ticks]
      [/S:ticks] [/Q:number] [/T]
      [[drive:][path]filename ...] [/C] [/P]
```

- `/D:device`: The printer: PRN, LPT1 to LPT3 or COM1 to COM4.
- `/B:size`: Buffer in bytes, 512 to 16384; 512 without this switch.
- `/U:ticks`: How long to wait for a busy printer, 1 to 255; 1 without this switch.
- `/M:ticks`: How long PRINT may send characters at a time, 1 to 255; 2 without this switch.
- `/S:ticks`: How long programs run in between, 1 to 255; 10 without this switch.
- `/Q:number`: Number of files that can wait, 4 to 32; 10 without this switch.
- `/T`: Stops printing and empties the queue.
- `filename`: The files to print.
- `/C`: Removes the file before it and the files after it from the queue.
- `/P`: Adds the file before it and the files after it to the queue.

/D /B /U /M /S and /Q work only the first time. Without parameters PRINT shows the queue.

A tick is 1/18 second.

**See also:** [`COPY`](#copy) · [`MODE`](#mode) · [`TYPE`](#type)

### PROMPT

**Command prompt** — Changes the prompt that DOS shows when it waits for a command.

```text
PROMPT [text]
```

- `text`: Characters and these codes:
- `$P`: drive and directory
- `$G`: >
- `$L`: <
- `$B`: |
- `$Q`: =
- `$$`: $
- `$N`: drive
- `$D`: date
- `$T`: time
- `$V`: DOS version
- `$_`: new line
- `$H`: backspace: deletes the character before it
- `$E`: Esc, for ANSI.SYS

PROMPT alone sets the prompt back to drive and >. PROMPT $P$G shows the directory.

**See also:** [`AUTOEXEC`](#autoexec) · [`ECHO`](#echo) · [`SET`](#set)

### QBASIC

**CK Basic** — Starts CK Basic to write and run BASIC programs.

```text
QBASIC [/B] [/EDITOR] [/G] [/H] [/MBF] [/NOHI]
       [[/RUN] [drive:][path]filename]
```

- `/B`: Black and white.
- `/EDITOR`: Starts the CK-DOS Editor (EDIT.COM) instead.
- `/G`: Faster output on a CGA screen, which may flicker.
- `/H`: As many rows as the display can show.
- `/MBF`: Reads and writes numbers in files in the old Microsoft binary format.
- `/NOHI`: Only the eight dark colours.
- `/RUN`: Runs the program at once.
- `filename`: The program to load, .BAS without an extension.

CK Basic has procedures, menus, breakpoints and an Immediate window. First-party MIT software by C. Klukas; no Microsoft QBasic code or help text is used.

**See also:** [`EDIT`](#edit) · [`HELP`](#help)

### RD

**Remove a directory** — Removes an empty directory.

- **Spellings:** `RD`, `RMDIR`

```text
RD [drive:]path
```

- `path`: The directory. It must be empty and not the current one.

RMDIR is the same command.

Hidden files count too: DIR /A shows them. DELTREE removes a directory with its contents.

With CKLFN loaded RD takes long names in quotes.

**See also:** [`CD`](#cd) · [`DELTREE`](#deltree) · [`DIR`](#dir) · [`MD`](#md)

### RECOVER

**Read a damaged file** — Saves what can be read of a file on a damaged disk.

```text
RECOVER [drive:][path]filename
RECOVER drive:
```

- `filename`: The file, without wildcards.
- `drive:`: A disk with a damaged directory. RECOVER replaces the root directory with files named FILEnnnn.REC.

RECOVER drive: loses the names of ALL files and directories, so it asks first. Try CHKDSK and SCANDISK before.

The recovered file lacks the sectors that cannot be read, so check it.

**See also:** [`CHKDSK`](#chkdsk) · [`SCANDISK`](#scandisk)

### REM

**Remark in a batch file** — Marks a line of a batch file or of CONFIG.SYS as a remark.

```text
REM [text]
```

- `text`: Any text. DOS does not run it.

ECHO OFF hides the remarks when the batch file runs.

**See also:** [`CONFIG`](#config) · [`ECHO`](#echo) · [`PAUSE`](#pause)

### REN

**Rename files** — Gives files new names.

- **Spellings:** `REN`, `RENAME`

```text
REN [drive:][path]filename1 filename2
```

- `filename1`: The files to rename.
- `filename2`: The new name, without drive and path.

RENAME is the same command.

Wildcards rename several files: REN *.TXT *.BAK. MOVE renames directories.

With CKLFN loaded REN takes long names in quotes, renames directories too and keeps the spelling of the new name.

**See also:** [`CKLFN`](#cklfn) · [`COPY`](#copy) · [`MOVE`](#move)

### REPLACE

**Replace files** — Replaces files in a directory with newer ones, or adds files.

```text
REPLACE [drive1:][path1]filename [drive2:][path2]
        [/A] [/P] [/R] [/W]
REPLACE [drive1:][path1]filename [drive2:][path2]
        [/P] [/R] [/S] [/W] [/U]
```

- `filename`: The new files.
- `[drive2:][path2]`: The directory with the old files.
- `/A`: Adds only files that are missing. Not together with /S or /U.
- `/P`: Asks before each file.
- `/R`: Replaces read-only files too.
- `/S`: Replaces files in all directories below. Not together with /A.
- `/W`: Waits for a diskette before it starts.
- `/U`: Leaves newer files as they are. Not together with /A.

Errorlevel: 0 done, 2 no files found, 3 path not found, 5 access denied, 8 not enough memory, 11 wrong parameter.

**See also:** [`COPY`](#copy) · [`XCOPY`](#xcopy)

### RESTORE

**Restore files of BACKUP** — Restores files that BACKUP has saved.

```text
RESTORE drive1: drive2:[path[filename]] [/S] [/P]
        [/B:date] [/A:date] [/E:time] [/L:time] [/M]
        [/N] [/D]
```

- `drive1:`: The drive with the backup.
- `drive2:`: The drive to restore to.
- `path, filename`: The files to restore, with the directory they were saved from.
- `/S`: Includes subdirectories.
- `/P`: Asks before it replaces read-only files and files that have changed since the backup.
- `/B:date`: Leaves out files changed after this date.
- `/A:date`: Leaves out files changed before this date.
- `/E:time`: Leaves out files changed later than this time.
- `/L:time`: Leaves out files changed earlier than this time.
- `/M`: Leaves out files that are still as they were saved.
- `/N`: Leaves out every file that is still there.
- `/D`: Lists the files of the backup and restores nothing.

Errorlevel: 0 done, 1 no files found, 2 some files not restored, 3 ended with Ctrl+C, 4 other error.

**See also:** [`BACKUP`](#backup) · [`COPY`](#copy) · [`XCOPY`](#xcopy)

### SCANDISK

**Check and repair disks** — Checks disks for errors and repairs them.

```text
SCANDISK [drive: ...|/ALL] [/CHECKONLY]
         [/AUTOFIX [/NOSAVE]] [/SURFACE] [/NOSUMMARY]
         [/MONO]
SCANDISK /FRAGMENT [drive:][path]filename
```

- `drive:`: The drives to check, without them the current one.
- `/ALL`: Checks all hard disk drives.
- `/CHECKONLY`: Reports errors and changes nothing.
- `/AUTOFIX`: Repairs errors without asking. Lost clusters become files.
- `/NOSAVE`: With /AUTOFIX, turns lost clusters into free space.
- `/SURFACE`: Reads the whole drive after the other checks.
- `/NOSUMMARY`: Ends without a summary of each drive.
- `/MONO`: For a monochrome screen.
- `/FRAGMENT`: Tells whether files are stored in one piece. Takes wildcards.

Errorlevel: 0 no errors, 1 wrong parameter, 2 not enough memory, 3 ended by the user, 4 surface scan ended by the user, 254 errors repaired, 255 errors left.

This SCANDISK keeps no undo disk, so /UNDO is refused. It does not check compressed drives.

**See also:** [`CHKDSK`](#chkdsk) · [`RECOVER`](#recover)

### SET

**Environment variables** — Shows, sets or removes variables of the environment.

```text
SET [name=[value]]
```

- `name`: The name of the variable. The case does not count.
- `value`: Its new value. Without one the variable is removed.

Without parameters SET lists all variables.

Batch files read a variable as %name%. DOS and its commands use COMSPEC, PATH, PROMPT, APPEND, COPYCMD, DIRCMD and TEMP. COMMAND /E sets the room for them.

**See also:** [`COMMAND`](#command) · [`PATH`](#path) · [`PROMPT`](#prompt)

### SETVER

**DOS version for single programs** — Sets the DOS version that a program is told.

```text
SETVER [drive:path] filename n.nn
SETVER [drive:path] filename /DELETE [/QUIET]
SETVER [drive:path]
```

- `drive:path`: Where SETVER.EXE is, which holds the list.
- `filename`: The name of the program, without a path.
- `n.nn`: The version, 2.11 to 9.99.
- `/DELETE`: Removes the program from the list. /D does the same.
- `/QUIET`: With /DELETE, prints nothing.

Without a file name SETVER shows the list. On a started DOS, changes work after a restart, and only with DEVICE=C:\DOS\SETVER.EXE in CONFIG.SYS. At the CK-DOS/VM prompt they work at once.

VERSION= in CONFIG.SYS sets the version for all programs.

Errorlevel: 0 done, 1 wrong switch, 2 wrong file name, 4 wrong version, 5 not in the list, 6 SETVER.EXE not found, 7 wrong drive, 8 too many parameters, 9 missing parameter, 13 list full.

**See also:** [`CONFIG`](#config) · [`VER`](#ver) · [`VERSION`](#version)

### SHARE

**File sharing and locking** — Lets several programs use the same files safely.

```text
SHARE [/F:space] [/L:locks]
```

- `/F:space`: Memory for the names of open files in bytes; 2048 without this switch.
- `/L:locks`: Number of file parts that can be locked at a time; 20 without this switch.

SHARE is needed for networks and for programs that run side by side, as in Windows. Load it in AUTOEXEC.BAT or with INSTALL= in CONFIG.SYS. /NC is accepted without effect, as in MS-DOS 5.

**See also:** [`CONFIG`](#config) · [`LH`](#lh)

### SHIFT

**Move batch parameters** — Moves the parameters of a batch file one place down.

```text
SHIFT
```

%1 becomes %0, %2 becomes %1 and so on.

SHIFT gives access to more than nine parameters, and lets a loop handle one after the other.

**See also:** [`CALL`](#call) · [`GOTO`](#goto)

### SORT

**Sort lines of text** — Sorts the lines of a text.

```text
SORT [/R] [/+n] < filename1 [> filename2]
command | SORT [/R] [/+n] [> filename2]
```

- `/R`: Sorts from Z to A and from 9 to 0.
- `/+n`: Compares from column n on.
- `filename1`: The file to sort.
- `filename2`: The file for the result, which must be another one.
- `command`: The command whose output is sorted.

SORT ignores the case of letters and follows the country that is set. It sorts up to 64 KB.

**See also:** [`FIND`](#find) · [`MORE`](#more)

### SUBST

**Drive letter for a directory** — Gives a directory a drive letter.

```text
SUBST [drive1: [drive2:]path]
SUBST drive1: /D
```

- `drive1:`: The new drive letter.
- `[drive2:]path`: The directory it stands for.
- `/D`: Removes the drive letter.

Without parameters SUBST lists the letters in use.

Letters after E: need LASTDRIVE= in CONFIG.SYS. Do not use CHKDSK, DISKCOMP, DISKCOPY, FDISK, FORMAT, LABEL, RECOVER or SYS on such a drive.

**See also:** [`ASSIGN`](#assign) · [`JOIN`](#join)

### SYS

**Make a disk start DOS** — Copies the system files and COMMAND.COM to a disk.

```text
SYS [drive1:][path] drive2:
```

- `[drive1:][path]`: Where the system files are; without it the root directory of the current drive.
- `drive2:`: The disk that is to start DOS.

The files on the disk stay. SYS copies IO.SYS, MSDOS.SYS and COMMAND.COM and writes the startup sector, also on FAT32 drives. It does not copy CONFIG.SYS and AUTOEXEC.BAT.

**See also:** [`FDISK`](#fdisk) · [`FORMAT`](#format)

### TIME

**System time** — Shows or sets the time.

```text
TIME [time]
```

- `time`: The new time, such as 14:30, 14:30:15 or 2:30p.

Without a time TIME shows the current one and asks for a new one. Press Enter to keep it.

COUNTRY= in CONFIG.SYS sets the form.

**See also:** [`DATE`](#date)

### TREE

**Directory tree** — Shows the directories of a drive as a tree.

```text
TREE [drive:][path] [/F] [/A]
```

- `path`: The directory to start with.
- `/F`: Shows the files too.
- `/A`: Draws the lines with + - \ and | for printers without line characters.

**See also:** [`CHKDSK`](#chkdsk) · [`DIR`](#dir)

### TRUENAME

**Real name of a file** — Shows the full real name of a file or directory.

```text
TRUENAME [drive:][path][filename]
```

The answer looks through SUBST, ASSIGN and JOIN. Without parameters it is the current directory.

**See also:** [`ASSIGN`](#assign) · [`CD`](#cd) · [`SUBST`](#subst)

### TYPE

**Show a text file** — Shows the contents of a text file.

```text
TYPE [drive:][path]filename
```

- `filename`: The file to show, without wildcards.

TYPE FILE | MORE stops after each screen. TYPE stops at the first Ctrl+Z. With CKLFN loaded it takes long names in quotes.

**See also:** [`COPY`](#copy) · [`EDIT`](#edit) · [`MORE`](#more)

### UNDELETE

**Bring back deleted files** — Brings back files that DEL has deleted.

```text
UNDELETE [[drive:][path]filename] [/LIST|/ALL] [/DOS]
```

- `filename`: The files, all of the current directory without it.
- `/LIST`: Lists the deleted files and changes nothing.
- `/ALL`: Brings back all files without asking. The missing first letter becomes # or another character that makes the name unique.
- `/DOS`: Uses what DOS leaves in the directory. This is the only way of this UNDELETE.

Use it at once: a new file can take the place of a deleted one.

The resident ways of MS-DOS 6 (/DT, /DS, /LOAD, /UNLOAD, /S, /T, /PURGE) are not part of CK-DOS and are refused. /STATUS says so.

UNDELETE does not work while Windows runs.

**See also:** [`CHKDSK`](#chkdsk) · [`DEL`](#del) · [`UNFORMAT`](#unformat)

### UNFORMAT

**Bring back a formatted disk** — Restores a disk that was formatted by mistake.

```text
UNFORMAT drive: [/J]
UNFORMAT drive: [/U] [/L] [/TEST] [/P]
```

- `/J`: Compares what FORMAT saved with the disk and writes nothing.
- `/U`: Rebuilds the disk without what FORMAT saved.
- `/L`: As /U, and lists all files found.
- `/TEST`: As /U, but only shows the result and writes nothing.
- `/P`: As /U, and sends the list to the printer on LPT1.

Use it before anything else is written to the disk.

FORMAT without /U saves the boot sector, the FAT and the root directory at the end of the disk. UNFORMAT puts them back, and the files are where they were. It also understands what FORMAT and MIRROR of MS-DOS 5 and 6 save.

Without that data, or with /U, UNFORMAT searches the disk for directories. Those of the root come back as SUBDIR.1, SUBDIR.2 and so on. Files of the root are not found, and a file that was not in one piece can be cut off or deleted: UNFORMAT asks first. What the root directory holds now stays.

/PARTN of MS-DOS is not part of CK-DOS. UNFORMAT writes nothing while Windows runs. The errorlevel is always 0.

**See also:** [`FORMAT`](#format) · [`SCANDISK`](#scandisk) · [`UNDELETE`](#undelete)

### VER

**DOS version** — Shows the DOS version.

```text
VER [/R]
```

- `/R`: Shows the revision too, and whether DOS is in the high memory area.

VERSION= in CONFIG.SYS changes the version that programs are told and the behaviour of some commands. SETVER does so for single programs.

**See also:** [`SETVER`](#setver) · [`VERSION`](#version)

### VERIFY

**Check what is written** — Shows or sets whether DOS checks what it writes to disks.

```text
VERIFY [ON|OFF]
```

- `ON`: Checks everything that is written. Writing takes longer.
- `OFF`: Does not check it. This is the default.

Without parameters VERIFY shows the setting.

**See also:** [`BREAK`](#break) · [`CHKDSK`](#chkdsk) · [`COPY`](#copy)

### VERSION

**DOS version selection (CONFIG.SYS)** — Selects the DOS version that CK-DOS behaves like.

```text
VERSION=n.nn
```

- `n.nn`: 5.00 to 7.10. Without the line it is 5.00.

5.00 is right for most programs and for Windows 3.1. From 6.20 on COPY and XCOPY ask before they overwrite a file, and DIR, MEM, FORMAT and others work and look as in MS-DOS 6.22; /? and HELP show the switches of that version. 7.10 is for programs that ask for DOS 7, and gives DIR the look of Windows 95.

Restart after the change. FAT32 and long filenames do not depend on VERSION=.

**See also:** [`CONFIG`](#config) · [`SETVER`](#setver) · [`VER`](#ver)

### VOL

**Volume label** — Shows the label and the serial number of a disk.

```text
VOL [drive:]
```

- `drive:`: The disk, without it the current one.

**See also:** [`DIR`](#dir) · [`LABEL`](#label)

### XCOPY

**Copy files and directories** — Copies files and directories with everything in them.

```text
XCOPY source [destination] [/A|/M] [/D:date] [/P]
      [/S [/E]] [/V] [/W]    (before version 6.20)
      [/S] [/E] [/V] [/W] [/Y|/-Y]    (from version 6.20 on)
```

- `source`: The files or the directory to copy.
- `destination`: Where to copy them, without it the current directory.
- `/A`: Leaves out files that are already saved and have not changed.
- `/M`: As /A, and marks them as saved.
- `/D:date`: Leaves out files changed before this date.
- `/P`: Asks before each file.
- `/S`: Includes the directories below, except empty ones.
- `/E` (before version 6.20): With /S, creates empty directories too.
- `/E` (from version 6.20 on): Includes the directories below, empty ones too.
- `/V`: Checks the copies.
- `/W`: Waits for a key before it starts.
- `/Y` (from version 6.20 on): Overwrites files without asking.
- `/-Y` (from version 6.20 on): Asks before it overwrites a file.

(from version 6.20 on) SET COPYCMD=/Y or /-Y sets the default. Otherwise XCOPY asks when it is typed, but not in a batch file.

/Y, /-Y and COPYCMD work with every VERSION=.

XCOPY does not copy hidden and system files. If the destination does not exist it asks whether it is a file or a directory; end the name with \ for a directory.

Errorlevel: 0 done, 1 no files found, 2 ended with Ctrl+C, 4 wrong parameter or another error. Before 6.20 /E without /S gives 1.

**See also:** [`BACKUP`](#backup) · [`COPY`](#copy) · [`DISKCOPY`](#diskcopy) · [`REPLACE`](#replace)

