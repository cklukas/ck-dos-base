/* Copyright (c) 2026 C. Klukas. All rights reserved.
 * SPDX-License-Identifier: MIT
 *
 * UNDELETE.EXE -- brings back deleted files from what the directory still
 * says about them: the name but for its first letter, the first cluster and
 * the size.  DOS clears the FAT chain, so the file is taken to have used the
 * free clusters that follow its first one.
 */
#include "../DISKVOL/DISKVOL.H"

#include <conio.h>
#include <ctype.h>
#include <stdio.h>
#include <string.h>

#define LFN_PARTS 20
#define LFN_CHARS 13
#define NAME_AT   6                     /* the column of the file name */

struct found {
    struct dv_pos pos;
    u16 parts;                          /* long-name entries before it, 0 = none */
    char first;                         /* the first character they prove */
};

static struct dv_pos lfn_pos[LFN_PARTS];  /* deleted long-name entries just passed */
static u16 lfn_count;
static u16 long_name[LFN_PARTS * LFN_CHARS + 1];
static u16 other_name[LFN_PARTS * LFN_CHARS + 1];
static u32 directory;
static char line[360];

static const char usage[] =
    "Restores files that were deleted with the DEL command.\n\n"
    "UNDELETE [[drive:][path]filename] [/DOS]\n"
    "UNDELETE [/LIST | /ALL] [[drive:][path]filename] [/DOS]\n\n"
    "  /LIST    Lists the deleted files that can be recovered; changes nothing.\n"
    "  /ALL     Recovers the files without asking. The missing first character\n"
    "           becomes # or the next character that makes the name unique.\n"
    "  /DOS     Uses the MS-DOS directory, the only method of this UNDELETE.\n\n"
    "Delete Sentry and deletion-tracking (/DS, /DT, /LOAD, /UNLOAD, /S, /T, /PURGE,\n"
    "/STATUS) need a resident part that CK-DOS 5 does not have.\n";

/* The thirteen characters of a long-name entry. */
static u16 *lfn_char(struct dv_entry *e, u16 i)
{
    return (u16 *)((u8 *)e + (i < 5 ? 1 + 2 * i : i < 11 ? 4 + 2 * i : 6 + 2 * i));
}

static int allowed(u8 c)
{
    return c > ' ' && c != 0x7F && strchr("\"*+,./:;<=>?[\\]|", c) == 0;
}

static u16 fold(u16 c)
{
    return c < 128 ? toupper(c) : c;
}

/* The characters of long_name from AT to END must be the COUNT ones of a short
 * name, up to a numeric tail such as ~1. */
static int alias_part(u16 at, u16 end, const char *name, int count)
{
    u16 c;

    for (; count != 0 && *name != '~'; --count, ++name) {
        while (at < end && (long_name[at] == ' ' || long_name[at] == '.')) ++at;
        c = at < end ? fold(long_name[at++]) : ' ';
        if (c < 128 ? (u8)*name != (c == ' ' || allowed((u8)c) ? c : '_')
                    : (u8)*name < 128 && *name != '_')
            return 0;
    }
    return 1;
}

/* NAME is a short name that DOS makes from long_name. */
static int is_alias(const char *name)
{
    u16 first, end, dot = 0, i;

    for (first = 0; long_name[first] == ' ' || long_name[first] == '.'; ++first) {}
    for (end = first; long_name[end] != 0; ++end)
        if (long_name[end] == '.') dot = end;
    i = dot ? dot : end;
    return alias_part(first, i, name, 8) && alias_part(i, end, name + 8, 3);
}

/* The Nth of the deleted long-name entries before the file, 0 = nearest. */
static struct dv_pos *lfn_at(u16 n)
{
    return &lfn_pos[(lfn_count - 1 - n) % LFN_PARTS];
}

/* The long name in the deleted entries just before E, whose checksum tells
 * the first character of the short name.  0 unless they are a whole name
 * that the short name in E belongs to. */
static u16 find_long_name(const struct dv_entry *e, char *first)
{
    char name[11];
    u16 parts, n = 0, i, c = 1;
    struct dv_entry *l;
    u8 sum;

    memcpy(name, e->name, 11);
    for (parts = 0; c != 0 && parts < lfn_count && parts < LFN_PARTS; ++parts) {
        l = dv_dir_entry(lfn_at(parts));
        if (parts == 0) sum = l->lfn_sum;
        else if (l->lfn_sum != sum) break;
        for (i = 0; i < LFN_CHARS && (c = *lfn_char(l, i)) != 0; ++i)
            long_name[n++] = c;
    }
    long_name[n] = 0;
    if (n == 0) return 0;
    for (i = 0; name[0] = (char)i, dv_lfn_sum(name) != sum; ++i) {}
    if (name[0] == 5) name[0] = (char)DV_DELETED;
    if (!is_alias(name)) return 0;
    *first = name[0];
    return parts;
}

/* The next deleted file at or after F that PATTERN matches. */
static int next_deleted(struct found *f, const char *pattern, int start)
{
    struct dv_entry *e;

    lfn_count = 0;
    if (start) {
        if (!dv_dir_first(&f->pos, directory)) return 0;
    } else if (!dv_dir_next(&f->pos)) {
        return 0;
    }
    do {
        e = dv_dir_entry(&f->pos);
        if (e->name[0] == '\0') return 0;
        if ((u8)e->name[0] != DV_DELETED) {
            lfn_count = 0;
            continue;
        }
        if (dv_is_lfn(e)) {
            if (lfn_count == 2 * LFN_PARTS) lfn_count = LFN_PARTS;
            lfn_pos[lfn_count++ % LFN_PARTS] = f->pos;
            continue;
        }
        if (!(e->attr & (DA_LABEL | DA_DIR)) && dv_match(pattern, e->name)) {
            f->parts = lfn_count == 0 ? 0 : find_long_name(e, &f->first);
            return 1;
        }
        lfn_count = 0;
    } while (dv_dir_next(&f->pos));
    return 0;
}

static u32 clusters_of(const struct dv_entry *e)
{
    return e->size == 0 ? 0UL : (e->size - 1) / dv.cluster_size + 1;
}

static int recoverable(const struct dv_entry *e)
{
    return e->size == 0 || (dv_valid(dv_first(e)) && dv_fat(dv_first(e)) == 0);
}

static int name_exists(const char *name)
{
    struct dv_pos pos;
    struct dv_entry *e;

    if (!dv_dir_first(&pos, directory)) return 0;
    do {
        e = dv_dir_entry(&pos);
        if (e->name[0] == '\0') return 0;
        if (!(e->attr & DA_LABEL) && memcmp(e->name, name, 11) == 0) return 1;
    } while (dv_dir_next(&pos));
    return 0;
}

/* 1 if a file in the directory has the long name in long_name. */
static int long_name_exists(void)
{
    struct dv_pos pos;
    struct dv_entry *e;
    u16 i, at;

    if (!dv_dir_first(&pos, directory)) return 0;
    do {
        e = dv_dir_entry(&pos);
        if (e->name[0] == '\0') return 0;
        if ((u8)e->name[0] == DV_DELETED || !dv_is_lfn(e)) continue;
        i = (u8)e->name[0];
        if ((i & 0x3FU) == 0 || (i & 0x3FU) > LFN_PARTS) continue;
        if (i & 0x40U) memset(other_name, 0, sizeof other_name);
        at = ((i & 0x3FU) - 1) * LFN_CHARS;
        for (i = 0; i < LFN_CHARS && *lfn_char(e, i) != 0; ++i)
            other_name[at + i] = *lfn_char(e, i);
        if (at != 0) continue;
        for (i = 0; fold(other_name[i]) == fold(long_name[i]); ++i)
            if (long_name[i] == 0) return 1;
    } while (dv_dir_next(&pos));
    return 0;
}

static void show(const struct found *f)
{
    const struct dv_entry *e = dv_dir_entry(&f->pos);
    u16 hour = e->time >> 11;
    u16 i, n;

    memset(line, ' ', NAME_AT);
    if (!recoverable(e)) line[3] = line[4] = '*';
    line[NAME_AT] = f->parts != 0 ? f->first : '?';
    memcpy(line + NAME_AT + 1, e->name + 1, 7);
    line[NAME_AT + 8] = ' ';
    memcpy(line + NAME_AT + 9, e->name + 8, 3);
    sprintf(line + NAME_AT + 12, "%9lu %2u-%02u-%02u %2u:%02u%c  %c%c%c%c", e->size,
            e->date >> 5 & 15, e->date & 31, ((e->date >> 9) + 80) % 100,
            hour % 12 ? hour % 12 : 12, e->time >> 5 & 63, hour < 12 ? 'a' : 'p',
            e->attr & DA_HIDDEN ? 'H' : '.', e->attr & DA_SYSTEM ? 'S' : '.',
            e->attr & DA_RDONLY ? 'R' : '.', e->attr & DA_ARCHIVE ? 'A' : '.');
    if (f->parts != 0) {
        strcat(line, "\n      ");
        n = (u16)strlen(line);
        for (i = 0; long_name[i] != 0; ++i)
            line[n++] = long_name[i] < 128 ? (char)long_name[i] : '?';
        line[n] = '\0';
    }
    dv_print(line);
}

/* Finds the data, then marks it and the directory entries as used. */
static int undelete(const struct found *f, char first)
{
    struct dv_entry *e = dv_dir_entry(&f->pos);
    u32 need = clusters_of(e), start = dv_first(e), clus, prev, left;
    char name[11];
    u16 i;
    u8 sum;

    if (need != 0) {
        for (clus = start, left = need; dv_valid(clus) && left != 0; ++clus)
            if (dv_fat(clus) == 0) --left;
        if (left != 0) return 0;
        for (prev = start, clus = start + 1, left = need - 1; left != 0; ++clus) {
            if (dv_fat(clus) != 0) continue;
            dv_fat_set(prev, clus);
            prev = clus;
            --left;
        }
        dv_fat_set(prev, DV_EOC);
    }
    e = dv_dir_entry(&f->pos);
    e->name[0] = (u8)first == DV_DELETED ? 5 : first;
    if (need == 0) dv_set_first(e, 0);
    memcpy(name, e->name, 11);
    dv_dir_changed();
    if (f->parts != 0 && !long_name_exists()) {
        sum = dv_lfn_sum(name);
        for (i = 0; i < f->parts; ++i) {
            e = dv_dir_entry(lfn_at(i));
            e->name[0] = (char)((i + 1) | (i + 1 == f->parts ? 0x40 : 0));
            e->lfn_sum = sum;
            dv_dir_changed();
        }
    }
    dv_flush();
    return dv_error == 0;
}

static char key(void)
{
    int c = getch();

    if (c == 0 && getch() == 0) return 27;      /* NUL is the input: no answer will come */
    return (char)toupper(c);
}

static char ask(const char *question)
{
    char c, echo[2];

    dv_print(question);
    c = key();
    echo[0] = c >= ' ' ? c : ' ';
    echo[1] = '\0';
    dv_print(echo);
    return c;
}

/* The first character for the file: known, chosen by the user, or for /ALL
 * the first that makes the name unique.  0 if there is none. */
static char first_char(const struct found *f, int all)
{
    static const char tries[] = "#%&-0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ";
    static char question[] = "\n      Please type the first character for ?       .   ";
    char name[11];
    const char *t;

    memcpy(name, dv_dir_entry(&f->pos)->name, 11);
    if (f->parts != 0) {
        name[0] = (u8)f->first == DV_DELETED ? 5 : f->first;
        if (!name_exists(name)) return f->first;
    }
    if (all) {
        for (t = tries; *t != '\0'; ++t) {
            name[0] = *t;
            if (!name_exists(name)) return *t;
        }
        return 0;
    }
    memcpy(question + sizeof question - 12, name + 1, 7);
    memcpy(question + sizeof question - 4, name + 8, 3);
    for (;;) {
        dv_print(question);
        name[0] = ask(": ");
        if (name[0] == 27) return 0;
        if (!allowed((u8)name[0])) {
            dv_print("\nInvalid filename character.");
            continue;
        }
        if ((u8)name[0] == DV_DELETED) name[0] = 5;
        if (!name_exists(name)) return name[0] == 5 ? (char)DV_DELETED : name[0];
        dv_print("\nA filename with that first character already exists.\n"
                 "Press any key and then re-type the first character.");
        key();
    }
}

enum { SW_LIST, SW_ALL, SW_DOS, SW_DT, SW_DS, SW_LOAD, SW_UNLOAD, SW_STATUS, SW_HELP, SW_COUNT };

static const char *const switches[SW_COUNT] = {
    "/LIST", "/ALL", "/DOS", "/DT", "/DS", "/LOAD", "/UNLOAD", "/STATUS", "/?"
};

/* As in MS-DOS 6.22 the errorlevel is 0 even then. */
static int fail(const char *text)
{
    dv_print(text);
    dv_print("\n");
    return 0;
}

/* /S, /T and /PURGE take a drive and /T a number of entries as well. */
static int is_resident(const char *arg)
{
    if (strncmp(arg, "/PURGE", 6) == 0) arg += 6;
    else if (arg[1] == 'S' || arg[1] == 'T') arg += 2;
    else return 0;
    if (isalpha(*arg)) ++arg;
    if (*arg == ':') ++arg;
    if (*arg == '-')
        while (isdigit(*++arg)) {}
    return *arg == '\0';
}

int main(void)
{
    static char arg[130], spec[130], path[DV_PATH], pattern[12];
    static struct found f;
    u16 given[SW_COUNT];
    u16 i, count = 0, good = 0;
    int more, changed = 0;
    char *name, c;

    memset(given, 0, sizeof given);
    while (dv_next_arg(arg)) {
        if (arg[0] != '/') {
            if (spec[0] != '\0') return fail("Invalid parameter specifications.");
            strcpy(spec, arg);
            continue;
        }
        for (i = 0; i < SW_COUNT && strcmp(arg, switches[i]) != 0; ++i) {}
        if (i < SW_COUNT) given[i] = 1;
        else if (is_resident(arg)) given[SW_LOAD] = 1;
        else return fail("Invalid parameter specifications.");
    }
    if (given[SW_HELP]) {
        dv_print(usage);
        return 0;
    }
    if (given[SW_STATUS]) {
        dv_print("UNDELETE not loaded.\n");
        return 0;
    }
    if (given[SW_UNLOAD]) return fail("Cannot unload. UNDELETE\nnot already resident.");
    if (given[SW_LOAD]) {
        dv_print("This UNDELETE has no resident part: Delete Sentry and deletion-tracking\n"
                 "are not available. Deleted files are found through the MS-DOS directory.\n");
        return 1;
    }
    if ((given[SW_DT] || given[SW_DS]) && given[SW_DOS])
        return fail(given[SW_DT] ? "Cannot specify both /DT and /DOS."
                                 : "Cannot specify both /DS and /DOS.");
    if (given[SW_DT] || given[SW_DS]) {
        sprintf(line, "/D%c was specified. This UNDELETE has no %s;\nuse /DOS.",
                given[SW_DT] ? 'T' : 'S', given[SW_DT] ? "deletion-tracking" : "Delete Sentry");
        return fail(line);
    }

    /* A directory means all its files, a name without a dot any extension. */
    if (spec[0] == '\0' || (spec[1] == ':' && spec[2] == '\0')) strcat(spec, ".");
    name = strcpy(arg, "*.*");
    if (!dv_canonical(spec, path)) return fail("Invalid parameter specifications.");
    if (dv_open(path[0] - 'A' + 1) != 0) return fail("Invalid drive and/or path.");
    if (!dv_find_dir(path, &directory)) {
        strcpy(arg, spec);
        for (i = (u16)strlen(spec); i != 0 && strchr("\\:/", spec[i - 1]) == 0; --i) {}
        name = arg + i;
        if (strchr(name, '.') == 0) strcat(name, ".*");
        strcpy(spec + i, ".");
        if (!dv_canonical(spec, path) || !dv_find_dir(path, &directory))
            return fail("Invalid drive and/or path.");
    }
    dv_pattern(name, pattern);
    pattern[0] = '?';                   /* the letter that is gone */
    sprintf(line, "\nDirectory: %s\nFile Specifications: %s\n\n", path, strupr(name));
    dv_print(line);

    for (more = next_deleted(&f, pattern, 1); more; more = next_deleted(&f, pattern, 0)) {
        ++count;
        if (recoverable(dv_dir_entry(&f.pos))) ++good;
    }
    sprintf(line, "    MS-DOS directory contains %4u deleted files.\n"
                  "    Of those, %4u files may be recovered.\n\n"
                  "Using the MS-DOS directory method.\n\n", count, good);
    dv_print(line);
    if (count == 0) return fail("No entries found.\n");
    if (!given[SW_LIST] && dv_windows())
        return fail("UNDELETE cannot recover files while Windows is running.");

    for (more = next_deleted(&f, pattern, 1); more; more = next_deleted(&f, pattern, 0)) {
        show(&f);
        if (given[SW_LIST]) {
            dv_print("\n");
            continue;
        }
        if (!recoverable(dv_dir_entry(&f.pos))) {
            dv_print("\nStarting cluster is unavailable. This file cannot be recovered\n"
                     "with the UNDELETE command.");
            if (!given[SW_ALL]) {
                dv_print("  Press any key to continue.");
                if (key() == 27) break;
            }
            dv_print("\n\n");
            continue;
        }
        if (!given[SW_ALL]) {
            while ((c = ask("  Undelete (Y/N)?")) != 'Y' && c != 'N' && c != 27) dv_print("\n");
            if (c == 27) break;
            if (c == 'N') {
                dv_print("\n\n");
                continue;
            }
        }
        c = first_char(&f, given[SW_ALL]);
        if (c == 0 && !given[SW_ALL]) break;
        dv_print(c != 0 && undelete(&f, c) ? "\n\nFile successfully undeleted.\n\n"
                                           : "\n\nCould not successfully undelete the file.\n\n");
        changed = 1;
    }
    if (given[SW_LIST] && good != count)
        dv_print("\n\"**\" indicates the first cluster of the file is unavailable and\n"
                 "it cannot be recovered with the UNDELETE command.\n");
    if (changed) dv_sync(DV_UNKNOWN, DV_UNKNOWN);
    dv_print("\n");
    return 0;
}
