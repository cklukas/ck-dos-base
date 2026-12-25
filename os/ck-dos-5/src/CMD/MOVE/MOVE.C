/* Copyright (c) 2026 C. Klukas. All rights reserved.
 * SPDX-License-Identifier: MIT
 *
 * MOVE -- move files and rename files and directories, as in MS-DOS 6.22.
 *
 * A file on the same drive is renamed; to another drive it is copied, and
 * deleted only once the copy is complete.  A file to be overwritten is put
 * aside until the new one has its name, or, on another drive, is left alone
 * if there is no room for the new one.
 */

#include <dos.h>
#include <io.h>
#include <string.h>
#include "longname.h"

#define ACCESS_DENIED   5       /* rename_file: RESULT exists */
#define NOT_SAME_DRIVE  17
#define MAX_DIR         66      /* the longest path MKDIR makes, "C:" included */
#define BUFFER_SIZE     16384

extern unsigned _psp;
extern int tolower(int c);

static char buffer[BUFFER_SIZE];
static char target[PATH_SIZE];          /* the destination, from the root */
static char source[PATH_SIZE];          /* the file moved, from the root */
static char result[PATH_SIZE];          /* what it becomes */
static int target_is_dir;
static int ask_first;                   /* before a file is overwritten */
static int errorlevel;

static char usage[] =
    "Moves files to another directory or drive, and renames files and directories.\r\n"
    "\r\n"
    "MOVE [/Y | /-Y] [drive:][path]filename[,...] destination\r\n"
    "MOVE [/Y | /-Y] [drive:][path]directory newname\r\n"
    "\r\n"
    "  filename     The files to move: names separated by commas, or wildcards.\r\n"
    "  destination  The drive or directory to move them to.  A single file can\r\n"
    "               get a new name on the way.\r\n"
    "  directory    The directory to rename; it stays where it is.\r\n"
    "  newname      Its new name.\r\n"
    "  /Y           Overwrites files and makes the destination directory without\r\n"
    "               asking.\r\n"
    "  /-Y          Asks first, in batch files too.\r\n"
    "\r\n"
    "Without a switch, SET COPYCMD=/Y or /-Y decides; without that, MOVE asks when\r\n"
    "it is typed at the prompt, but not in a batch file.\r\n";

/* Complain about NAME, as typed, but for the letter of its drive */
static void cannot_move(char *name, char *reason)
{
    if (name[0] != '\0' && name[1] == ':')
        name[0] |= 0x20;
    say(1, "Cannot move ");
    say(1, name);
    say(1, " - ");
    say(1, reason);
    say(1, "\r\n");
    errorlevel = 1;
}

static int is_dir(char *path)
{
    int attr = get_attr(path);

    return path[3] == '\0' || (attr != -1 && (attr & A_SUBDIR));
}

/* Is PATH below the directory DIR? */
static int is_below(char *dir, char *path)
{
    while (*dir != '\0' && tolower(*dir) == tolower(*path)) {
        ++dir;
        ++path;
    }
    return *dir == '\0' && *path == '\\';
}

/* The length of the longest path of a directory from PATH down */
static int deepest(char *path)
{
    char dta[43];
    int length = strlen(path), longest = length, below, error;

    strcpy(path + length, "\\*.*");
    for (error = find_short(dta, 0x4E00, path, A_ANY); !error;
         error = find_short(dta, 0x4F00, 0, 0))
        if ((dta[0x15] & A_SUBDIR) && dta[0x1E] != '.') {
            strcpy(path + length + 1, dta + 0x1E);
            below = deepest(path);
            if (below > longest)
                longest = below;
        }
    path[length] = '\0';
    return longest;
}

/* Would the directory at PATH, or one below it, get too long a path for DOS
 * with the name NAME? */
static int is_too_deep(char *path, char *name)
{
    static char short_name[PATH_SIZE];
    int longer;

    strcpy(short_name, name);
    dos_call(0x71A8, 0, 0, 0x0100, name, short_name);
    longer = strlen(short_name) - strlen(base_name(path));
    return longer > 0 && deepest(path) + longer > MAX_DIR;
}

/* Without /Y and /-Y: COPYCMD says whether to ask (/Y: no), else it is asked
 * except in a batch file, FOR or COMMAND /C, as by COPY and XCOPY. */
static int ask_by_default(void)
{
    unsigned far *psp = (unsigned far *)((unsigned long)_psp << 16);
    char far *env = (char far *)((unsigned long)psp[0x2C / 2] << 16);
    char far *shell = (char far *)((unsigned long)psp[0x16 / 2] << 16);
    char *name;
    int i;

    while (*env != '\0') {
        for (name = "COPYCMD="; *name != '\0' && *env == *name; ++name)
            ++env;
        if (*name == '\0') {
            while (*env != '\0' && *env != '/')
                ++env;
            return *env == '\0' || (env[1] & 0xDF) != 'Y';
        }
        while (*env++ != '\0')
            ;
    }
    /* COMMAND keeps "cox" in front of BATCH, SINGLECOM and FORFLAG */
    for (i = 0; i < 0x1000; ++i)
        if (shell[i] == 'c' && shell[i + 1] == 'o' && shell[i + 2] == 'x')
            return !(shell[i + 3] | shell[i + 4] | shell[i + 5] | shell[i + 6] | shell[i + 7]);
    return 1;
}

/* Is there room for SIZE bytes in the place of the file at RESULT, which has
 * OLD bytes? */
static int has_room(unsigned long size, unsigned long old)
{
    unsigned long cluster;

    dos_call(0x3600, 0, 0, result[0] - '@', 0, 0);
    if (dos.x.ax == 0xFFFF || dos.x.bx == 0xFFFF)       /* unknown, or more */
        return 1;
    cluster = (unsigned long)dos.x.ax * dos.x.cx;
    return (size + cluster - 1) / cluster <= dos.x.bx + (old + cluster - 1) / cluster;
}

/* Copy the bytes and the time of FROM to TO; 0 or what went wrong */
static char *copy_data(int from, int to)
{
    int count;

    while ((count = read(from, buffer, BUFFER_SIZE)) > 0)
        if (write(to, buffer, count) != count)
            return "Unable to write destination";
    if (count < 0)
        return "Unable to read source";
    dos_call(0x5700, from, 0, 0, 0, 0);
    dos_call(0x5701, to, dos.x.cx, dos.x.dx, 0, 0);
    return 0;
}

/* Move SOURCE, a file, to RESULT on another drive, over a file with
 * the attributes OLD unless that is -1.  0 or what went wrong */
static char *move_by_copy(int attr, int old)
{
    int from, to, fits;
    char *error;

    if (dos_name(0x6C00, 0x0020, 0, 0x01, source, 0))
        return "Unable to open source";
    from = dos.x.ax;
    if (old != -1) {
        if (dos_name(0x6C00, 0x0010, 0, 0x01, result, 0)) {
            close(from);
            return "Unable to create destination";
        }
        to = dos.x.ax;
        fits = has_room(lseek(from, 0L, 2), lseek(to, 0L, 2));
        lseek(from, 0L, 0);
        close(to);
        if (!fits) {
            close(from);
            return "Unable to write destination";
        }
        set_attr(result, 0);            /* nobody can create a hidden file anew */
    }
    if (dos_name(0x6C00, 0x0011, 0, 0x12, result, 0)) {
        close(from);
        if (old != -1)
            set_attr(result, old);
        return "Unable to create destination";
    }
    to = dos.x.ax;
    dos_call(0x4400, to, 0, 0, 0, 0);
    if (dos.x.dx & 0x80) {              /* a device keeps nothing */
        close(to);
        close(from);
        return "Unable to set destination attributes";
    }
    error = copy_data(from, to);
    if (close(to) && !error)
        error = "Unable to write destination";
    close(from);
    if (!error && set_attr(result, attr))
        error = "Unable to set destination attributes";
    if (error) {
        dos_path(0x4100, result);
        return error;
    }
    if (attr & A_RDONLY)
        set_attr(source, attr & ~A_RDONLY);
    if (dos_path(0x4100, source)) {
        set_attr(source, attr);
        return "Unable to remove source";
    }
    return 0;
}

/* Give SOURCE the name RESULT, or copy it there, over a file with the
 * attributes OLD unless that is -1.  0 or what went wrong */
static char *move_entry(int attr, int old)
{
    static char aside[PATH_SIZE];
    char *digit;
    int is_aside, error = rename_file(source, result);

    if (error == NOT_SAME_DRIVE && !(attr & A_SUBDIR))
        return move_by_copy(attr, old);
    if (error == ACCESS_DENIED && old != -1) {
        strcpy(aside, result);
        strcpy(base_name(aside), "~MOVE~.0");
        digit = aside + strlen(aside) - 1;
        while (rename_file(result, aside) && *digit < '9')
            ++*digit;
        is_aside = get_attr(result) == -1;
        if (is_aside)
            error = rename_file(source, result);
        if (!error) {
            dos_path(0x4100, aside);
        } else if (!(attr & A_SUBDIR)) {        /* a full directory: use its entry */
            dos_path(0x4100, is_aside ? aside : result);
            error = rename_file(source, result);
        } else if (is_aside) {
            rename_file(aside, result);
        }
    }
    if (!error)
        return 0;
    return attr & A_SUBDIR ? "Unable to open source" : "Unable to create destination";
}

/* Move SOURCE, which has the attributes ATTR */
static void move_one(int attr)
{
    static char from[PATH_SIZE], other[PATH_SIZE];      /* physical paths */
    static char current[] = "C:.";
    int old, inside;
    char *error;

    strcpy(result, target);
    if (target_is_dir) {
        if (result[3] != '\0')
            strcat(result, "\\");
        strcat(result, base_name(source));
    }
    physical_path(from, source);
    if (is_below(source, target) || (attr & (A_HIDDEN | A_SYSTEM))
        || ((attr & A_SUBDIR) && is_too_deep(from, base_name(result)))) {
        cannot_move(shown(base_name(source)), "Permission denied");
        return;
    }
    old = get_attr(result);
    if (old != -1) {
        physical_path(other, result);
        if (strcmpi(from, other) == 0) {
            errorlevel = fail("Source and destination are the same, ", shown(source));
            return;
        }
        strcpy(result, name_on_disk(result, LONG_NAME));
    }
    if (old != -1 && !(old & A_SUBDIR) && ask_first) {
        say(2, "Overwrite ");
        say(2, shown(result));
        say(2, " (Yes/No/All)?");
        switch (ask("yna")) {
        case 'n':
            return;
        case 'a':
            ask_first = 0;
        }
    }
    current[0] = source[0];
    current[2] = '.';
    physical_path(other, current);
    inside = is_below(from, other);
    say(1, shown(source));
    say(1, " => ");
    say(1, shown(result));
    say(1, " [");
    if (old != -1 && (old & (A_RDONLY | A_SUBDIR)))
        error = attr & A_SUBDIR ? "Unable to open source" : "Unable to create destination";
    else
        error = move_entry(attr, old);
    say(1, error ? error : "ok");
    say(1, "]\r\n");
    if (error) {
        errorlevel = 1;
    } else if (inside) {        /* the current directory is not there any more */
        current[2] = '\\';
        dos_path(0x3B00, current);
    }
}

/* Move everything NAME stands for */
static void move_all(char *name)
{
    static struct search s;
    static char dir[PATH_SIZE];
    char *end;
    int error, found = 0;

    end = base_name(name);
    memcpy(dir, name, end - name);
    dir[end - name] = '\0';
    if (*end == '\0' || is_dots(end)) {
        full_path(source, name);
        cannot_move(name, source[3] == '\0' ? "Permission denied"
                                            : "No such file or directory");
        return;
    }
    for (error = find_first(&s, name, A_ANY); !error; error = find_next(&s)) {
        found = 1;
        if (is_dots(s.name))
            continue;
        if (s.attr & A_DEVICE) {
            cannot_move(shown(s.name), "No such file or directory");    /* a device */
            continue;
        }
        full_path(source, dir);
        if (source[3] != '\0')
            strcat(source, "\\");
        strcat(source, s.name);
        move_one(s.attr);
    }
    if (!found)
        cannot_move(name, "No such file or directory");
}

/* The next of the names separated by commas (and blanks); FIRST: there need
 * be no comma in front of it */
static int next_source(char **text, int first, char *name)
{
    char *p;

    for (p = *text; *p == ' ' || *p == '\t' || *p == ','; ++p)
        if (*p == ',')
            first = 1;
    if (!first)
        return 0;
    *text = p;
    return next_word(text, ",", name);
}

/* Are there two entries at least for NAME? */
static int is_several(char *name)
{
    static struct search s;

    if (!has_wildcard(name) || find_first(&s, name, A_ANY))
        return 0;
    if (find_next(&s))
        return 0;
    find_close(&s);
    return 1;
}

/* Make TARGET and the directories above it, unless the user says no */
static void make_target(void)
{
    char *p;

    if (ask_first) {
        say(2, "Make directory \"");
        say(2, shown(target));
        say(2, "\"? [yn] ");
        if (ask("yn") == 'n')
            return;
    }
    for (p = target + 3; (p = strchr(p, '\\')) != 0; ++p) {
        *p = '\0';
        dos_path(0x3900, target);
        *p = '\\';
    }
    dos_path(0x3900, target);
    target_is_dir = is_dir(target);
}

int main(void)
{
    static char word[128], extra[128];
    char *text = command_tail(), *names;
    int count;

    ask_first = -1;
    while (next_switch(&text, word)) {
        if (strcmp(word + 1, "?") == 0) {
            say(1, usage);
            return 0;
        }
        if (strcmpi(word + 1, "Y") == 0)
            ask_first = 0;
        else if (strcmpi(word + 1, "-Y") == 0)
            ask_first = 1;
        else
            return fail("Invalid switch - ", word + 1);
    }
    if (ask_first < 0)
        ask_first = ask_by_default();

    names = text;
    for (count = 0; next_source(&text, count == 0, word); ++count)
        ;
    if (count == 0 || !next_word(&text, "", word))
        return fail("Required parameter missing", "");
    if (next_word(&text, "", extra))
        return fail("Too many parameters - ", word);
    if (full_path(target, word)) {
        cannot_move(word, "Invalid Drive");
        return 1;
    }
    target_is_dir = is_dir(target);
    if (!target_is_dir) {
        text = names;
        next_source(&text, 1, word);
        if (count > 1 || is_several(word)) {
            if (get_attr(target) == -1)
                make_target();
            if (!target_is_dir)
                return fail("Cannot move multiple files to a single file", "");
        }
    }
    text = names;
    for (count = 0; next_source(&text, count == 0, word); ++count)
        move_all(word);
    return errorlevel;
}
