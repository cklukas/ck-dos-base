/* Copyright (c) 2026 C. Klukas. All rights reserved.
 * SPDX-License-Identifier: MIT
 *
 * Names on the command line and on disk for ATTRIB, COMP, DELTREE, FC and
 * MOVE.  Calls that take a name try the long file name API (INT 21h AH=71h, CKLFN) first and
 * are those of MS-DOS 5 where there is none for the drive.
 */

#include <dos.h>
#include <io.h>
#include <string.h>
#include "longname.h"

#define NO_LFN  0x7100          /* AX from a system without the API */

extern unsigned _psp;
extern int tolower(int c);
extern int toupper(int c);

union REGS dos;
static int have_lfn;            /* the last name was one for the API */

/* INT 21h; 0 or the DOS error */
int dos_call(unsigned ax, unsigned bx, unsigned cx, unsigned dx, char *si, char *di)
{
    struct SREGS seg;

    segread(&seg);
    seg.es = seg.ds;
    dos.x.ax = ax;
    dos.x.bx = bx;
    dos.x.cx = cx;
    dos.x.dx = dx;
    dos.x.si = (unsigned)si;
    dos.x.di = (unsigned)di;
    intdosx(&dos, &dos, &seg);
    return dos.x.cflag ? dos.x.ax : 0;
}

/* The INT 21h function AX, which AX=71xxh does for long names with the same
 * registers */
int dos_name(unsigned ax, unsigned bx, unsigned cx, unsigned dx, char *si, char *di)
{
    int error = dos_call(NO_LFN | ax >> 8, bx, cx, dx, si, di);

    have_lfn = dos.x.ax != NO_LFN;
    return have_lfn ? error : dos_call(ax, bx, cx, dx, si, di);
}

/* AX = 3900h: make, 3A00h: remove, 3B00h: change to a directory, 4100h:
 * delete a file */
int dos_path(unsigned ax, char *path)
{
    return dos_name(ax, 0, 0, (unsigned)path, 0, 0);
}

int get_attr(char *path)        /* -1: there is no such file */
{
    return dos_path(0x4300, path) ? -1 : dos.x.cx & 0xFF;
}

int set_attr(char *path, int attr)
{
    return dos_name(0x4301, 1, attr, (unsigned)path, 0, 0);
}

int rename_file(char *from, char *to)
{
    return dos_name(0x5600, 0, 0, (unsigned)from, 0, to);
}

/* PATH from the root of its drive, without "." and ".."; 0 or, for a drive
 * that is not there, the DOS error */
int full_path(char *out, char *path)
{
    int drive, error, length;
    char *end;

    if (path[0] != '\0' && path[1] == ':') {
        drive = toupper(path[0]) - '@';
        path += 2;
    } else {
        dos_call(0x1900, 0, 0, 0, 0, 0);
        drive = dos.h.al + 1;
    }
    out[0] = (char)(drive + '@');
    out[1] = ':';
    out[2] = '\\';
    out[3] = '\0';
    error = dos_name(0x4700, 0, 0, drive, out + 3, 0);
    if (error)
        return error;
    end = out + 2;
    if (*path != '\\' && *path != '/' && out[3] != '\0')
        end = out + strlen(out);
    for (;;) {
        while (*path == '\\' || *path == '/')
            ++path;
        for (length = 0; path[length] != '\0' && path[length] != '\\' && path[length] != '/';)
            ++length;
        if (length == 0)
            break;
        if (length == 2 && path[0] == '.' && path[1] == '.') {
            while (end > out + 2 && *--end != '\\')
                ;
        } else if (length != 1 || path[0] != '.') {
            *end++ = '\\';
            memcpy(end, path, length);
            end += length;
        }
        path += length;
    }
    if (end == out + 2)
        *end++ = '\\';
    *end = '\0';
    return 0;
}

/* Make PATH, which exists, that of the names on disk: SHORT_NAME or LONG_NAME */
void name_on_disk(char *path, int kind)
{
    static char found[261];             /* all that the API returns */

    if (dos_call(0x7160, 0, kind, 0, path, found) == 0 && dos.x.ax != NO_LFN)
        strcpy(path, found);
}

/* PATH, with 8.3 names if it exists, for a call without long names */
char *short_path(char *path)
{
    static char name[PATH_SIZE];

    strcpy(name, path);
    name_on_disk(name, SHORT_NAME);
    return name;
}

/* The 8.3 path of PATH, which exists, on the drive it is really on (SUBST) */
void physical_path(char *out, char *path)
{
    path = short_path(path);
    if (dos_call(0x6000, 0, 0, 0, path, out))
        strcpy(out, path);
}

/* The last name in PATH */
char *base_name(char *path)
{
    char *name = path;

    for (; *path != '\0'; ++path)
        if (*path == '\\' || *path == '/' || *path == ':')
            name = path + 1;
    return name;
}

int is_dots(char *name)
{
    return strcmp(name, ".") == 0 || strcmp(name, "..") == 0;
}

int has_wildcard(char *name)
{
    return strchr(name, '*') != 0 || strchr(name, '?') != 0;
}

/* Make TO of PATTERN, a path whose last name may have wildcards that stand for
 * the characters of NAME, as in COPY: * for the rest of the name or of the
 * extension, or of both if the pattern has no extension.  0, and it says so,
 * if there is no character for a ?.  FROM is the path of NAME. */
int match_name(char *to, char *pattern, char *name, char *from)
{
    char *p = base_name(pattern), *dot = strrchr(p, '.');
    char *end = strrchr(name, '.');     /* of the part of NAME in use */

    strcpy(to, pattern);
    if (!has_wildcard(p))
        return 1;
    if (end == 0)
        end = name + strlen(name);
    for (to += p - pattern; *p != '\0'; ++p) {
        if (p == dot) {
            name = *end ? end + 1 : end;
            end = name + strlen(name);
            *to++ = '.';
        } else if (*p == '*') {
            if (dot == 0)
                end = name + strlen(name);
            while (name < end)
                *to++ = *name++;
            while (p[1] != '\0' && p + 1 != dot)
                ++p;
        } else if (*p != '?') {
            *to++ = *p;
            if (name < end)
                ++name;
        } else if (name < end) {
            *to++ = *name++;
        } else {
            say(1, from);
            say(1, "     ");
            say(1, pattern);
            say(1, "\r\nCould not expand second filename so as to match first\r\n\r\n\r\n");
            return 0;
        }
    }
    if (to[-1] == '.')                  /* there is no extension */
        --to;
    *to = '\0';
    return 1;
}

/* Take the entry in DATA; does the pattern stand for it?  "A*" does for a
 * name without an extension only, as in DEL. */
static int entry_fits(struct search *s)
{
    if (s->handle) {
        s->attr = s->data[0];
        s->name = s->data + 0x2C;
        s->short_name = s->data[0x130] ? s->data + 0x130 : s->name;
    } else {
        s->attr = s->data[0x15];
        s->name = s->short_name = s->data + 0x1E;
    }
    return !s->no_dot || is_dots(s->name) || strchr(s->name, '.') == 0;
}

/* AX = 4E00h, 4F00h: the first, the next entry for the 8.3 PATTERN; ATTR as
 * in find_first */
int find_short(char *dta, unsigned ax, char *pattern, int attr)
{
    dos_call(0x1A00, 0, 0, (unsigned)dta, 0, 0);
    return dos_call(ax, 0, attr, (unsigned)pattern, 0, 0);
}

/* The first entry for PATTERN, among them those with the attributes ATTR; 0
 * or the DOS error.  End a search that does not run to its end with
 * find_close. */
int find_first(struct search *s, char *pattern, int attr)
{
    char *name = base_name(pattern);
    int error = dos_call(0x714E, 0, attr, (unsigned)pattern, 0, s->data), short_error;

    s->no_dot = has_wildcard(name) && strchr(name, '.') == 0;
    s->handle = dos.x.ax;
    have_lfn = s->handle != NO_LFN;
    if (error || !have_lfn) {
        s->handle = 0;
        short_error = find_short(s->data, 0x4E00, pattern, attr);
        if (!have_lfn || (!short_error && s->data[0x15] == A_DEVICE))
            error = short_error;        /* the API finds no devices */
    }
    if (error)
        return error;
    return entry_fits(s) ? 0 : find_next(s);
}

int find_next(struct search *s)
{
    int error;

    do {
        error = s->handle ? dos_call(0x714F, s->handle, 0, 0, 0, s->data)
                          : find_short(s->data, 0x4F00, 0, 0);
        if (error) {
            find_close(s);
            return error;
        }
    } while (!entry_fits(s));
    return 0;
}

void find_close(struct search *s)
{
    if (s->handle)
        dos_call(0x71A1, s->handle, 0, 0, 0, 0);
}

/* PATH as MS-DOS shows it, in lower case; a long name keeps its own */
char *shown(char *path)
{
    static char text[PATH_SIZE];
    char *from, *to;
    int keep;

    strcpy(text, path);
    for (from = text; *from != '\0'; from = to) {
        keep = 0;
        for (to = from; *to != '\0' && (to == from || (to[-1] != '\\' && to[-1] != ':')); ++to)
            if (*to >= 'a' && *to <= 'z')
                keep = have_lfn;
        for (; !keep && from < to; ++from)
            *from = (char)tolower(*from);
    }
    return text;
}

/* What follows the name of the program on the command line */
char *command_tail(void)
{
    static char tail[128];
    char far *psp = (char far *)((unsigned long)_psp << 16);
    int i;

    for (i = 0; i < (psp[0x80] & 0x7F) && psp[i + 0x81] != '\r'; ++i)
        tail[i] = psp[i + 0x81];
    tail[i] = '\0';
    return tail;
}

/* Copy the next word of *TEXT to WORD, without its quotes: it ends at a blank
 * or one of the characters ENDS that is not in quotes.  A / there begins the
 * next word.  0 if there is none. */
int next_word(char **text, char *ends, char *word)
{
    char *p = *text;
    int quoted = 0;

    while (*p == ' ' || *p == '\t')
        ++p;
    *text = p;
    for (; *p != '\0'; ++p) {
        if (*p == '"')
            quoted = !quoted;
        else if (!quoted && (*p == ' ' || *p == '\t' || (strchr(ends, *p) != 0
                                && (p > *text || *p != '/'))))
            break;
        else
            *word++ = *p;
    }
    *word = '\0';
    if (p == *text)
        return 0;
    *text = p;
    return 1;
}

/* The same for a switch, which begins with / or -; 0, and *TEXT stays, if
 * something else comes next */
int next_switch(char **text, char *word)
{
    char *p = *text;

    if (!next_word(&p, "", word) || (word[0] != '/' && word[0] != '-'))
        return 0;
    *text = p;
    return 1;
}

/* Is TEXT a number? */
int digits(char *text)
{
    do
        if (*text < '0' || *text > '9')
            return 0;
    while (*++text != '\0');
    return 1;
}

void say(int handle, char *text)
{
    write(handle, text, strlen(text));
}

/* Complain about NAME; the errorlevel for it */
int fail(char *message, char *name)
{
    say(1, message);
    say(1, name);
    say(1, "\r\n");
    return 1;
}

/* The answer to a question, one of the letters CHOICES: the last one typed
 * before Enter.  Input that ends without one (a file, NUL) means no. */
int ask(char *choices)
{
    static char echo[2];
    char answer = '\0';

    for (;;) {
        dos_call(0x4400, 0, 0, 0, 0, 0);
        if ((dos.x.dx & 0x81) == 0x81) {        /* the keyboard */
            dos_call(0x0800, 0, 0, 0, 0, 0);
            echo[0] = (char)tolower(dos.h.al);
            if (echo[0] == '\0')                /* F7 and such: not a letter */
                dos_call(0x0800, 0, 0, 0, 0, 0);
        } else if (read(0, echo, 1) == 1) {
            echo[0] = (char)tolower(echo[0]);
        } else {
            echo[0] = answer ? '\r' : 'n';
        }
        if (echo[0] == '\r' && answer != '\0')
            break;
        if (echo[0] != '\0' && strchr(choices, echo[0]) != 0) {
            if (answer != '\0')
                say(2, "\b");
            say(2, echo);
            answer = echo[0];
        }
    }
    say(2, "\r\n");
    return answer;
}
