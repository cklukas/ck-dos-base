/* Copyright (c) 2026 C. Klukas. All rights reserved.
 * SPDX-License-Identifier: MIT
 *
 * SCNUI.C -- the screen of ScanDisk: the list of what is checked, the
 * questions, the summary and the log.
 */
#include "SCANDISK.H"

#include <ctype.h>
#include <dos.h>
#include <io.h>
#include <stdio.h>
#include <string.h>

/* DOSSHELL/DSHUI.ASM */
void __far dsh_ui_init(unsigned save_seg, unsigned bw_mode, unsigned rows);
void __far dsh_ui_done(void);
void __far dsh_ui_begin_frame(void);
void __far dsh_ui_end_frame(void);
void __far dsh_ui_fill(unsigned row, unsigned col, unsigned ch, unsigned attr, unsigned count);
void __far dsh_ui_write(unsigned row, unsigned col, unsigned attr, const char *str);
void __far dsh_ui_shadow_rect(unsigned top, unsigned left, unsigned bottom, unsigned right, unsigned attr);
void __far dsh_ui_cursor(unsigned row, unsigned col);
unsigned long __far dsh_ui_event(void);
unsigned __far dsh_ui_poll_key(void);

#define SAVE_PARAS 1100U                /* DOSUI: the caller's screen and a frame */
#define ROWS       25
#define PHASE_ROW  6
#define WHERE_ROW  15
#define BAR_WIDTH  60
#define TEXT_LINES 14
#define TEXT_WIDTH 62

#define KEY_ESC   27
#define KEY_ENTER 13
#define KEY_TAB   9

static struct {
    u8 back, title, now, box, button, letter, shadow;
} color = { 0x17, 0x30, 0x1F, 0x70, 0x1F, 0x74, 0x08 };

struct text {
    const char *title;
    const char *text;                   /* %s = what fix() was called with */
    const char *more;
    const char *log;
    const char *one, *many;             /* for the summary; many has a %lu */
};

static const struct text problems[P_COUNT] = {
    { "Media Descriptor",
      "The media descriptor in the boot sector or the file allocation table is not the one of this kind of drive.",
      "Both begin with facts about the drive, and one byte names its kind. Only this byte is replaced; no file changes.",
      "The media descriptor of the drive was wrong.",
      "the media descriptor was replaced", 0 },
    { "Boot Sector",
      "The %sboot sector is damaged.",
      "A FAT32 drive keeps a copy of its boot sector. ScanDisk replaces the damaged one of the two with the other.",
      "The %sboot sector was damaged.",
      "the damaged boot sector was replaced", 0 },
    { "File Allocation Tables",
      "The copies of the file allocation table are not equal.",
      "The table tells which parts of the drive belong to each file. ScanDisk makes the copies equal to the one that MS-DOS uses, or to the next one if that one does not begin like a table.",
      "The copies of the file allocation table were not equal.",
      "the copies of the file allocation table were made equal", 0 },
    { "Invalid Directory Entry",
      "This directory has entries that no file or directory can have:\n%s\n\nScanDisk can remove them.",
      "The name, the attributes or the starting cluster of the entry is impossible, or it is a second entry of a directory. Data that it stood for is found later as lost clusters.",
      "%s\nwas an invalid entry. Others in its directory were treated alike.",
      "directory with invalid entries was corrected", "%lu directories with invalid entries were corrected" },
    { "Wrong Size",
      "The size of this file or directory does not fit its clusters:\n%s\n\nScanDisk can correct the size.",
      "The new size is that of all the clusters that belong to the file, so the end of the file may hold data that is not part of it.",
      "%s\nhad an incorrect size.",
      "incorrect size was corrected", "%lu incorrect sizes were corrected" },
    { "Damaged Cluster Chain",
      "The clusters of this file or directory do not come to a proper end:\n%s\n\nScanDisk can end the chain where the damage is.",
      "The chain leads to a free, bad or impossible cluster or back into itself. What comes before that place is kept.",
      "%s\nhad a damaged chain of clusters.",
      "damaged cluster chain was ended", "%lu damaged cluster chains were ended" },
    { "Damaged Directory",
      "The . or .. entry of this directory is missing or wrong:\n%s\n\nScanDisk can correct it.",
      "Each directory begins with an entry for itself and one for the directory above. If there is the entry of a file in their place, it moves to another one.",
      "%s\nhad a wrong or missing . or .. entry.",
      ". or .. entry was corrected", "%lu . or .. entries were corrected" },
    { "Long Filenames",
      "This directory has parts of long filenames that belong to no file:\n%s\n\nScanDisk can remove them.",
      "Programs that do not know long filenames leave such parts behind. No file changes.",
      "%s\nhad parts of long filenames without a file.",
      "directory with stray long filenames was corrected", "%lu directories with stray long filenames were corrected" },
    { "Crosslinked Files",
      "These files or directories use the same clusters:\n%s\nScanDisk can give each of them its own copy.",
      "Only one of them is likely to be right in the shared part. Look at the files after the repair and delete those that are damaged.",
      "These files or directories used the same clusters:\n%s",
      "the crosslinked files were separated", 0 },
    { "Lost Clusters",
      "ScanDisk found %s lost clusters: used parts of the drive that belong to no file.\n\nThey can be saved as files and directories in the root directory, or deleted to free the space.",
      "Lost clusters are often what is left of a file that was not closed. Save them if you miss data: files are named FILE0001.CHK and so on, directories DIR00001.",
      "%s lost clusters were found.",
      0, 0 },
    { "Free Space",
      "The number of free clusters that the drive has on record is wrong.",
      "FAT32 drives keep this number in a sector of its own, so that MS-DOS need not count.",
      "The number of free clusters on record was wrong.",
      "the number of free clusters was corrected", 0 },
    { "Damaged Sector",
      "Cluster %s cannot be read without errors.\n\nScanDisk can move its data to another place and mark the cluster as bad.",
      "What can still be read is copied; the rest is filled with zeros.",
      "Cluster %s could not be read.",
      "damaged cluster was replaced", "%lu damaged clusters were replaced" }
};

static const char *const phase_names[PH_COUNT] = {
    "Media descriptor", "File allocation tables", "Directory structure", "File system", "Surface scan"
};

/* The letter after & chooses the button; D is always Don't Fix It. */
static const char *const exit_button[] = { " &OK " };
static const char *const pause_buttons[] = { " &Continue ", " &Exit " };
static const char *const yes_buttons[] = { " &Yes ", " &No " };
static const char *const fix_buttons[] = { " &Fix It ", " &Don't Fix It ", " &More Info " };
static const char *const lost_buttons[] = { " &Save ", " De&lete ", " &Don't Fix It ", " &More Info " };
static const char *const log_buttons[] = { " &Save Log ", " &Close " };
static const char *const next_buttons[] = { " &Next Drive ", " &View Log ", " &Exit " };

enum { ST_OPEN, ST_NOW, ST_DONE, ST_SKIP };

static u8 state[PH_COUNT];
static u16 found_at[PH_COUNT + 1];      /* problems when the phase began */
static int current;
static char where[TEXT_WIDTH + 1];
static u16 percent;                     /* > 100 = no bar */
static u8 is_open;
static u8 leaving;                      /* Esc at a question */
static char text[1200];
static const char *rows[200];
static char log_text[6000];
static u16 log_length;

static int box(const char *title, const char *body, const char *const *buttons, int count, int choice);

/* ---- The main screen ---- */

static u16 problem_count(void)
{
    u16 i, n = 0;

    for (i = 0; i < P_COUNT; ++i) n += res.fixed[i] + res.left[i];
    return n;
}

static void draw_where(void)
{
    static char bar[BAR_WIDTH + 8];
    u16 full;

    dsh_ui_fill(WHERE_ROW, 6, ' ', color.back, 70);
    if (percent <= 100) {
        full = percent * BAR_WIDTH / 100;
        dsh_ui_fill(WHERE_ROW, 6, 0xDB, color.now, full);
        dsh_ui_fill(WHERE_ROW, 6 + full, 0xB0, color.back, BAR_WIDTH - full);
        sprintf(bar, "%3u%%", percent);
        dsh_ui_write(WHERE_ROW, 7 + BAR_WIDTH, color.now, bar);
    } else {
        dsh_ui_write(WHERE_ROW, 6, color.back, where);
    }
}

static void draw(void)
{
    static const char mark[] = { ' ', 0x10, (char)0xFB, '-' };
    static char head[] = "Checking drive  :";
    u16 i;

    for (i = 0; i < ROWS; ++i) dsh_ui_fill(i, 0, ' ', color.back, 80);
    dsh_ui_fill(0, 0, ' ', color.title, 80);
    dsh_ui_write(0, 2, color.title, "CK-DOS ScanDisk");
    dsh_ui_fill(ROWS - 1, 0, ' ', color.title, 80);
    dsh_ui_write(ROWS - 1, 2, color.title, "Esc=Exit   P=Pause");
    head[15] = (char)(dv.drive + 'A' - 1);
    dsh_ui_write(3, 6, color.now, head);
    for (i = 0; i < PH_COUNT; ++i) {
        dsh_ui_fill(PHASE_ROW + i, 8, mark[state[i]], color.now, 1);
        dsh_ui_write(PHASE_ROW + i, 11, state[i] == ST_NOW ? color.now : color.back, phase_names[i]);
        if (state[i] == ST_DONE && found_at[i + 1] != found_at[i])
            dsh_ui_write(PHASE_ROW + i, 40, color.now, "problems found");
    }
    draw_where();
    dsh_ui_cursor(0xFFFFU, 0);
}

static void redraw(void)
{
    if (!is_open) return;
    dsh_ui_begin_frame();
    draw();
    dsh_ui_end_frame();
}

void ui_open(void)
{
    union REGS r;

    if (opt.mono) {
        color.back = color.box = color.shadow = 0x07;
        color.now = color.letter = 0x0F;
        color.title = color.button = 0x70;
    }
    r.h.ah = 0x48;
    r.x.bx = SAVE_PARAS;
    intdos(&r, &r);
    dsh_ui_init(r.x.cflag ? 0 : r.x.ax, opt.mono, ROWS);
    is_open = 1;
}

void ui_close(void)
{
    if (is_open) dsh_ui_done();
    is_open = 0;
}

void ui_drive(void)
{
    sprintf(text, "ScanDisk checked drive %c.\n", dv.drive + 'A' - 1);
    ui_log(text);
    memset(state, 0, sizeof state);
    memset(found_at, 0, sizeof found_at);
    where[0] = '\0';
    percent = 101;
    current = -1;
    leaving = 0;
    redraw();
}

/* PHASE begins, PH_COUNT ends the last one.  The files may be walked again. */
void ui_phase(int phase)
{
    if (current >= 0 && state[current] == ST_NOW) {
        state[current] = ST_DONE;
        found_at[current + 1] = problem_count();
    }
    current = phase;
    where[0] = '\0';
    percent = 101;
    if (phase < PH_COUNT) {
        state[phase] = ST_NOW;
        if (found_at[phase] == 0) found_at[phase] = problem_count();
    }
    redraw();
}

void ui_phase_skip(int phase)
{
    ui_phase(phase);
    state[phase] = ST_SKIP;
    redraw();
}

void ui_where(const char *path)
{
    u16 len = (u16)strlen(path);

    if (len > TEXT_WIDTH) path += len - TEXT_WIDTH;
    strcpy(where, path);
    percent = 101;
    if (is_open) draw_where();
}

void ui_percent(u32 done, u32 total)
{
    u16 now = (u16)(total > 10000000UL ? done / (total / 100) : done * 100 / total);

    if (now == percent) return;
    percent = now;
    if (is_open) draw_where();
}

/* 1 if the user ends the check. */
int ui_stopped(void)
{
    u16 key;

    if (leaving) return 1;
    key = dsh_ui_poll_key();
    if (key == 0xFFFFU) return 0;
    if ((key & 0xFFU) == KEY_ESC) return 1;
    if (toupper(key & 0xFFU) != 'P') return 0;
    return box("Pause", "ScanDisk waits.", pause_buttons, 2, 0) != 0;
}

/* ---- Boxes ---- */

/* Cuts STR into lines; returns their number.  Each ends with a zero. */
static u16 wrap(char *str)
{
    u16 n = 0, len;
    char *blank;

    while (*str != '\0' && n < sizeof rows / sizeof rows[0]) {
        rows[n++] = str;
        blank = 0;
        for (len = 0; str[len] != '\0' && str[len] != '\n' && len < TEXT_WIDTH; ++len)
            if (str[len] == ' ') blank = str + len;
        if (str[len] == '\0') break;
        if (str[len] != '\n' && str[len] != ' ') {
            if (blank != 0) len = (u16)(blank - str);
            else memmove(str + len + 1, str + len, strlen(str + len) + 1);
        }
        str += len;
        *str++ = '\0';
    }
    return n;
}

static int letter_of(const char *button)
{
    return toupper(strchr(button, '&')[1]);
}

/* Shows a button; returns its width. */
static u16 draw_button(u16 row, u16 col, const char *button, int chosen)
{
    char face[20];
    u16 at = (u16)(strchr(button, '&') - button);

    strcpy(face, button);
    strcpy(face + at, button + at + 1);
    dsh_ui_write(row, col, chosen ? color.button : color.box, face);
    if (chosen) dsh_ui_cursor(row, col + 1);
    else dsh_ui_fill(row, col + at, (u8)face[at], color.letter, 1);
    return (u16)strlen(face);
}

/* Shows TITLE, BODY and the buttons; returns the chosen one, -1 for Esc. */
static int box(const char *title, const char *body, const char *const *buttons, int count, int choice)
{
    static char copy[sizeof log_text + 100];
    u16 lines, shown, top, first = 0, i, col, start[4], width[4];
    u32 event;
    u16 key, row;

    strcpy(copy, body);
    lines = wrap(copy);
    shown = lines < TEXT_LINES ? lines : TEXT_LINES;
    top = ROWS - 2 - shown - 6;         /* the list above stays in sight */
    for (;;) {
        dsh_ui_begin_frame();
        draw();
        dsh_ui_shadow_rect(top + 1, 8, top + shown + 6, 75, color.shadow);
        for (i = 0; i < shown + 6; ++i) {
            dsh_ui_fill(top + i, 6, ' ', color.box, 68);
            dsh_ui_fill(top + i, 6, i == 0 ? 0xDA : i == shown + 5 ? 0xC0 : 0xB3, color.box, 1);
            dsh_ui_fill(top + i, 73, i == 0 ? 0xBF : i == shown + 5 ? 0xD9 : 0xB3, color.box, 1);
        }
        dsh_ui_fill(top, 7, 0xC4, color.box, 66);
        dsh_ui_fill(top + shown + 5, 7, 0xC4, color.box, 66);
        dsh_ui_fill(top, 8, ' ', color.box, strlen(title) + 2);
        dsh_ui_write(top, 9, color.box, title);
        for (i = 0; i < shown; ++i) dsh_ui_write(top + 2 + i, 9, color.box, rows[first + i]);
        row = top + shown + 3;
        for (i = 0, col = 9; i < count; ++i) {
            start[i] = col;
            width[i] = draw_button(row, col, buttons[i], i == choice);
            col += width[i] + 3;
        }
        dsh_ui_end_frame();

        event = dsh_ui_event();
        key = (u16)event;
        if ((event >> 16) == 1) {
            for (i = 0; i < count; ++i)
                if (key >> 8 == row && (key & 0xFFU) >= start[i]
                    && (key & 0xFFU) < start[i] + width[i]) return i;
            continue;
        }
        switch (key & 0xFFU) {
        case KEY_ESC:
            return -1;
        case KEY_ENTER:
            return choice;
        case KEY_TAB:
            choice = (choice + 1) % count;
            continue;
        case 0:
        case 0xE0:
            switch (key >> 8) {
            case 0x4D: choice = (choice + 1) % count; break;
            case 0x4B:
            case 0x0F: choice = (choice + count - 1) % count; break;
            case 0x48: if (first != 0) --first; break;
            case 0x50: if (first + shown < lines) ++first; break;
            case 0x49: first = first > shown ? first - shown : 0; break;
            case 0x51: first = first + 2 * shown < lines ? first + shown : lines - shown; break;
            }
            continue;
        }
        for (i = 0; i < count; ++i)
            if (toupper(key & 0xFFU) == letter_of(buttons[i])) return i;
    }
}

void ui_note(const char *body)
{
    ui_log(body);
    if (!opt.autofix && !opt.checkonly) box("ScanDisk", body, exit_button, 1, 0);
}

int ui_yes(const char *title, const char *body)
{
    return box(title, body, yes_buttons, 2, 0) == 0;
}

/* ---- The log ---- */

void ui_log(const char *body)
{
    u16 len = (u16)strlen(body);

    if (log_length + len + 2 > sizeof log_text) return;
    strcpy(log_text + log_length, body);
    strcpy(log_text + log_length + len, "\n");
    log_length += len + 1;
}

static void save_log(void)
{
    static char name[] = "C:\\SCANDISK.LOG";
    union REGS r;
    const char *line, *end;
    int file, good = 1;

    r.x.ax = 0x3305U;                   /* the drive DOS was started from */
    intdos(&r, &r);
    name[0] = (char)(r.h.dl + 'A' - 1);
    file = creat(name, 0);
    if (file >= 0) {
        for (line = log_text; *line != '\0'; line = end + 1) {
            for (end = line; *end != '\n'; ++end) {}
            if (end != line) good &= write(file, line, (u16)(end - line)) > 0;
            good &= write(file, "\r\n", 2) == 2;
        }
        close(file);
    }
    strcpy(text, file >= 0 && good ? "The log was saved as " : "The log could not be saved as ");
    strcat(text, name);
    strcat(text, ".");
    box("ScanDisk Log", text, exit_button, 1, 0);
}

/* ---- Questions and results ---- */

int ui_ask(int problem, const char *what)
{
    const struct text *p = &problems[problem];
    int lost = problem == P_LOST;
    int count = lost ? 4 : 3, first = lost && opt.nosave, choice, answer;

    sprintf(text, p->log, what);
    ui_log(text);
    if (opt.checkonly) {
        answer = A_NO;
    } else if (opt.autofix) {
        answer = lost && opt.nosave ? A_DELETE : A_FIX;
    } else {
        do {
            sprintf(text, p->text, what);
            choice = box(p->title, text, lost ? lost_buttons : fix_buttons, count, first);
            if (choice == count - 1) box(p->title, p->more, exit_button, 1, 0);
        } while (choice == count - 1);
        leaving = choice < 0;
        answer = choice < 0 || choice == count - 2 ? A_NO : choice == 1 ? A_DELETE : A_FIX;
    }
    ui_log(answer == A_NO ? "ScanDisk did not change it.\n" : answer == A_DELETE
           ? "ScanDisk freed them.\n" : "ScanDisk corrected it.\n");
    return answer;
}

static void add_count(const char *many, u32 n)
{
    strcat(text, "  ");
    sprintf(text + strlen(text), many, n);
    strcat(text, "\n");
}

/* The result as text: a sentence, then what was repaired. */
const char *ui_result(void)
{
    const struct text *p;
    u16 i, left = 0, fixed = 0;
    char drive = (char)(dv.drive + 'A' - 1);

    for (i = 0; i < P_COUNT; ++i) {
        left += res.left[i];
        fixed += res.fixed[i];
    }
    text[0] = '\0';
    if (res.no_memory) {
        sprintf(text, "There is not enough memory to check drive %c.\n", drive);
        return text;
    }
    if (res.unknown) {
        sprintf(text, "ScanDisk cannot examine drive %c.\n", drive);
        return text;
    }
    if (fixed != 0) {
        sprintf(text, "ScanDisk found and fixed the following problems on drive %c:\n", drive);
        for (i = 0; i < P_COUNT; ++i) {
            p = &problems[i];
            if (i == P_LOST) {
                if (res.lost_dirs == 1) strcat(text, "  1 lost directory was saved in the root directory\n");
                else if (res.lost_dirs != 0)
                    add_count("%lu lost directories were saved in the root directory", res.lost_dirs);
                if (res.saved != 0) add_count("%lu lost clusters were saved as files", res.saved);
                if (res.freed != 0) add_count("%lu lost clusters were freed", res.freed);
            } else if (res.fixed[i] > 1 && p->many != 0) {
                add_count(p->many, res.fixed[i]);
            } else if (res.fixed[i] != 0) {
                strcat(text, p->many != 0 ? "  1 " : "  ");
                strcat(text, p->one);
                strcat(text, "\n");
            }
        }
    }
    if (res.restart) sprintf(text + strlen(text), "Restart the computer, then check drive %c again.\n", drive);
    if (res.failed)
        sprintf(text + strlen(text), "ScanDisk stopped: sector %lu of drive %c cannot be read or written.\n",
                dv_error_sec, drive);
    if (res.deep)
        sprintf(text + strlen(text), "ScanDisk stopped: drive %c has more directories in one another than it can check.\n", drive);
    if (res.stopped) sprintf(text + strlen(text), "The check of drive %c was ended before it was complete.\n", drive);
    if (left != 0 && opt.checkonly)
        sprintf(text + strlen(text), "ScanDisk found errors on drive %c.\nTo correct them, run ScanDisk without the /CHECKONLY switch.\n", drive);
    else if (left != 0)
        sprintf(text + strlen(text), "There are still errors on drive %c.\n", drive);
    if (text[0] == '\0') sprintf(text, "ScanDisk did not find any problems on drive %c.\n", drive);
    return text;
}

/* The end of a drive.  1 to go on with the next one. */
int ui_summary(int more)
{
    int choice, count = more ? 3 : 2;
    const char *const *buttons = more ? next_buttons : next_buttons + 1;

    for (;;) {
        choice = box("Result", ui_result(), buttons, count, more ? 0 : count - 1);
        if (choice != count - 2) return more && choice == 0;
        while (box("ScanDisk Log", log_text, log_buttons, 2, 1) == 0) save_log();
    }
}
