---
title: CK Edit & CK Help
description: Full-screen mouse- and keyboard-driven text editor (EDIT.COM) and hyperlinked command reference browser (HELP.COM) in CK-DOS 5.0.
---
# CK Edit (`EDIT.COM`) & CK Help (`HELP.COM`)

Alongside [CK Basic](ck-basic.md), `CK-DOS 5.0` ships two compact, fast `.COM` full-screen utilities built in pure 8086 assembly atop the shared **`DOSUI`** text interface library (`os/ck-dos-5/src/CMD/DOSUI/`):

- **CK Edit** (`os/ck-dos-5/src/CMD/EDIT/` → **`EDIT.COM`**, ~40 KB)
- **CK Help** (`os/ck-dos-5/src/CMD/HELP/` → **`HELP.COM`**, ~39 KB)

Both are `Copyright (c) 2026 C. Klukas`, independently engineered clean-room under the MIT License without any Microsoft MS-DOS 5.0 source code or `DOSHELP.HLP` text, and assemble directly with `ckmasm` + `cklink` + `ckexe2bin`.

## CK Edit (`EDIT.COM`)

```text
EDIT [[drive:][path]filename] [/B] [/G] [/H] [/NOHI]
EDIT /?
```

**CK Edit** provides a classic drop-down menu, mouse-aware full-screen editor for `CONFIG.SYS`, `AUTOEXEC.BAT`, batch scripts, C, and assembly sources on plain 8086 real-mode machines:

- **Menus (`Alt+F`, `Alt+E`, `Alt+S`, `Alt+O`, `Alt+H`):** `New`, `Open...` (with interactive directory & drive browser), `Save`, `Save As...`, `Exit`; `Cut`, `Copy`, `Paste`, `Clear` clipboard operations; `Find...`, `Repeat Last Find` (`F3`), `Change...`; customizable foreground/background colors, scrollbars, and tab stops saved in `QBASIC.INI`.
- **Keyboard & Mouse Support:** Standard `Shift+Arrow` selection, `Ctrl+Ins` / `Shift+Ins` / `Shift+Del` clipboard shortcuts, classic WordStar cursor diamonds (`Ctrl+E/X/S/D`), clickable scroll rails, menu headers, dialog buttons, and status-bar `<F1=Help>` hotzones via `INT 33h`.
- **Embedded Help (`EDITHLP.ASM`):** Context-sensitive survival guide and keyboard reference linked directly into `EDIT.COM`, so `F1` always works even from a single floppy with no external `.HLP` file needed.

## CK Help (`HELP.COM`)

```text
HELP [topic]
```

**CK Help** is `CK-DOS 5.0`'s standalone full-screen command documentation browser:

- **All Topics in One File:** every command and driver, and guides for `CONFIG`, `AUTOEXEC` and `VERSION`, are compiled into `HELP.COM`, so `HELP` works from any directory or diskette. Switches that belong to one DOS version are shown only when `VERSION=` selects it.
- **Instant Incremental Filter & Hyperlinks:**
  - Launch `HELP` to browse the alphabetical topic list on the left and live documentation pane on the right, or `HELP CONFIG` / `HELP EMM386` / `HELP CKLFN` / `HELP QBASIC` to jump straight to a topic.
  - Press `Tab` to focus the `Search:` bar and narrow topics as you type.
  - Press `Tab` again to read: `Up`, `Down`, `PgUp`, `PgDn`, `Home` and `End` scroll the text, `Left` and `Right` select a `See also:` link and `Enter` follows it. Arrows at the right edge show that there is more. With an `INT 33h` mouse driver click a link, or the right edge to scroll.

## The Short Help: `/?`

Every command followed by `/?` prints its purpose, syntax and parameters, and does nothing else: `FORMAT C: /?` does not format. The output can be redirected, as in `DIR /? >DIR.TXT` or `FORMAT /? | MORE`.

- `ECHO`, `REM`, `SET`, `PROMPT`, `IF`, `FOR`, `GOTO` and `PAUSE` take `/?` as help only if nothing else is on the line, because text or another command can follow them.
- `LOADFIX PROGRAM /?` and `DEBUG PROGRAM /?` pass the `/?` to the program, and `DOSKEY X=DIR /?` defines a macro.
- `/?` in quotes is text.

`/?`, `HELP` and the reference below are made from one source, `os/ck-dos-5/src/CMD/HELP/topics.json`. `ckdist` writes the `/?` text to the end of each program file (`src/INC/HELPSW.INC` reads it), so a program shows its help when it is alone on a diskette, and the text takes no memory. `COMMAND.COM` holds the texts of the internal commands in the same way; without its file (`COMSPEC`) they cannot be shown.

For a single-page web view of every topic embedded in `HELP.COM`, see the auto-generated [Command Reference](command-reference.md).
