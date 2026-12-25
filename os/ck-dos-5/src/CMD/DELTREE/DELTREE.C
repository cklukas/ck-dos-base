/* Copyright (c) 2026 C. Klukas. All rights reserved.
 * SPDX-License-Identifier: MIT
 *
 * DELTREE -- delete directories with all that is in them, and files, whatever
 * their attributes, as in MS-DOS 6.22.
 */

#include <dos.h>
#include <string.h>
#include "longname.h"

static char path[PATH_SIZE];            /* what is deleted, with 8.3 names */

static char usage[] =
    "Deletes directories with all the files and directories in them, and files.\r\n"
    "\r\n"
    "DELTREE [/Y] [drive:]path [[drive:]path ...]\r\n"
    "\r\n"
    "  path  What to delete: a directory, a file, or several with wildcards.\r\n"
    "        Hidden, system and read-only files are deleted too.\r\n"
    "  /Y    Deletes without asking.\r\n"
    "\r\n"
    "Use DELTREE with care: a directory goes with everything below it.\r\n";

/* Delete the entry at PATH */
static void delete_tree(int attr)
{
    char dta[43];
    int length = strlen(path), error;

    if (attr & (A_RDONLY | A_HIDDEN | A_SYSTEM))
        dos_call(0x4301, 0, attr & A_SUBDIR ? 0 : 0x20, (unsigned)path, 0, 0);
    if (!(attr & A_SUBDIR)) {
        dos_call(0x4100, 0, 0, (unsigned)path, 0, 0);
        return;
    }
    strcpy(path + length, "\\*.*");
    dos_call(0x1A00, 0, 0, (unsigned)dta, 0, 0);
    error = dos_call(0x4E00, 0, A_ANY, (unsigned)path, 0, 0);
    while (!error) {
        if (dta[0x1E] != '.') {
            strcpy(path + length + 1, dta + 0x1E);
            delete_tree(dta[0x15]);
        }
        dos_call(0x1A00, 0, 0, (unsigned)dta, 0, 0);
        error = dos_call(0x4F00, 0, 0, 0, 0, 0);
    }
    path[length] = '\0';
    dos_call(0x3A00, 0, 0, (unsigned)path, 0, 0);
}

/* Delete what NAME stands for, asking first if ASK_FIRST */
static void delete_all(char *name, int ask_first)
{
    static struct search s;
    static char text[PATH_SIZE];        /* the names as they are shown */
    char *end;
    int error, length;

    if (name[0] != '\0' && name[1] == ':')
        name[0] |= 0x20;
    end = base_name(name);
    if (is_dots(end)) {
        strcat(name, "\\");
        end = name + strlen(name);
    }
    if (*end == '\0')                   /* all that is in it */
        strcpy(end, "*.*");
    length = end - name;
    memcpy(text, name, length);
    for (error = find_first(&s, name); !error; error = find_next(&s)) {
        if (is_dots(s.name) || (s.attr & 0x40))        /* itself, a device */
            continue;
        strcpy(text + length, shown(s.name));
        if (ask_first) {
            say(2, s.attr & A_SUBDIR ? "Delete directory \"" : "Delete file \"");
            say(2, text);
            say(2, s.attr & A_SUBDIR ? "\" and all its subdirectories? [yn] " : "\"? [yn] ");
            if (ask("yn") == 'n')
                continue;
        }
        say(1, "Deleting ");
        say(1, text);
        say(1, "...\r\n");
        memcpy(path, name, length);
        path[length] = '\0';
        strcat(path, s.name);
        short_name(path);
        delete_tree(s.attr);
    }
}

int main(void)
{
    static char name[132];
    char *text = command_tail();
    int ask_first = 1;

    while (next_switch(&text, name)) {
        if (strcmp(name + 1, "?") == 0) {
            say(1, usage);
            return 1;
        }
        if (strcmpi(name + 1, "Y") != 0) {
            say(1, "Invalid switch - ");
            say(1, name + 1);
            say(1, "\r\n");
            return 1;
        }
        ask_first = 0;
    }
    if (!next_word(&text, 0, name)) {
        say(1, "Required parameter missing\r\n");
        return 1;
    }
    do
        delete_all(name, ask_first);
    while (next_word(&text, 0, name));
    return 0;
}
