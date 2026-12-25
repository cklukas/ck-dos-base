/* Copyright (c) 2026 C. Klukas. All rights reserved.
 * SPDX-License-Identifier: MIT
 *
 * SCANDISK.EXE -- finds and repairs errors on FAT12, FAT16 and FAT32 drives.
 */
#include "SCANDISK.H"

#include <ctype.h>
#include <dos.h>
#include <stdio.h>
#include <string.h>

enum { EL_OK = 0, EL_USAGE = 1, EL_MEMORY = 2, EL_EXIT = 3, EL_SURFACE = 4, EL_FIXED = 254, EL_LEFT = 255 };

struct options opt;

static const char usage[] =
    "Checks a drive for errors and repairs them.\n\n"
    "SCANDISK [drive: [drive: ...] | /ALL] [/CHECKONLY | /AUTOFIX [/NOSAVE]]\n"
    "         [/SURFACE] [/NOSUMMARY] [/MONO]\n"
    "SCANDISK /FRAGMENT [drive:][path]filename\n\n"
    "  /ALL         Checks all local hard disks.\n"
    "  /CHECKONLY   Reports errors and changes nothing.\n"
    "  /AUTOFIX     Repairs errors without asking. Lost clusters become files.\n"
    "  /NOSAVE      With /AUTOFIX, frees lost clusters.\n"
    "  /SURFACE     Reads the whole drive after the other checks.\n"
    "  /NOSUMMARY   Ends without a summary after each drive.\n"
    "  /MONO        For a monochrome screen.\n"
    "  /FRAGMENT    Tells whether files are stored in one piece.\n\n"
    "Without a drive ScanDisk checks the current one.\n"
    "Errorlevel: 0 no errors, 1 command line, 2 memory, 3 ended by the user,\n"
    "4 surface scan ended by the user, 254 errors repaired, 255 errors left.\n";

enum { SW_ALL, SW_AUTOFIX, SW_CHECKONLY, SW_CUSTOM, SW_FRAGMENT, SW_MONO, SW_NOSAVE,
       SW_NOSUMMARY, SW_SURFACE, SW_UNDO, SW_HELP, SW_COUNT };

static const char *const switches[SW_COUNT] = {
    "/ALL", "/AUTOFIX", "/CHECKONLY", "/CUSTOM", "/FRAGMENT", "/MONO", "/NOSAVE",
    "/NOSUMMARY", "/SURFACE", "/UNDO", "/?"
};

static u8 given[SW_COUNT];
static u8 drives[27];                   /* in the order of the check, 1 = A:, then 0 */
static char line[1200];

/* The switch that ARG begins, if it is only one. */
static int find_switch(const char *arg)
{
    int i, found = -1;
    u16 len = (u16)strlen(arg);

    if (len < 2) return -1;
    for (i = 0; i < SW_COUNT; ++i) {
        if (strncmp(arg, switches[i], len) != 0) continue;
        if (found >= 0) return -1;
        found = i;
    }
    return found;
}

/* INT 21h AX=44FUNC: 0 if the drive is not there. */
static int drive_info(u16 func, u16 drive, u16 *value)
{
    union REGS r;

    r.x.ax = 0x4400U | func;
    r.x.bx = drive;
    r.x.dx = 0;
    intdos(&r, &r);
    *value = func == 8 ? r.x.ax : r.x.dx;
    return r.x.cflag == 0;
}

/* A drive with a FAT of its own: no network, no SUBST. */
static int is_local(u16 drive)
{
    u16 attr;

    return drive_info(9, drive, &attr) && (attr & 0x9000U) == 0;
}

static int report(const char *format, const char *what, int level)
{
    sprintf(line, format, what);
    dv_print(line);
    return level;
}

/* ---- /FRAGMENT ---- */

static u16 count_blocks(u32 c)
{
    u32 next, n;
    u16 blocks = 1;

    for (n = 0; dv_valid(c) && n < dv.max_clus; ++n, c = next) {
        next = dv_fat(c);
        if (dv_valid(next) && next != c + 1) ++blocks;
    }
    return blocks;
}

static int fragment(char *spec)
{
    char path[DV_PATH], pattern[11], name[14];
    struct dv_pos pos;
    struct dv_entry *e;
    u32 dir;
    u16 i, blocks, files = 0, split = 0;

    for (i = (u16)strlen(spec); i != 0 && strchr("\\:", spec[i - 1]) == 0; --i) {}
    dv_pattern(spec + i, pattern);
    strcpy(line, spec);
    strcpy(line + i, ".");
    if (!dv_canonical(line, path) || !is_local(path[0] - 'A' + 1) || dv_open(path[0] - 'A' + 1) != 0)
        return report("ScanDisk cannot examine the drive of %s.\n", spec, EL_USAGE);
    if (dv_find_dir(path, &dir) && dv_dir_first(&pos, dir)) {
        if (path[3] != '\0') strcat(path, "\\");
        do {
            e = dv_dir_entry(&pos);
            if (e->name[0] == '\0') break;
            if (dv_is_free(e) || (e->attr & (DA_LABEL | DA_DIR)) || !dv_match(pattern, e->name)) continue;
            ++files;
            dv_name(e, name);
            blocks = count_blocks(dv_first(e));
            if (blocks == 1) continue;
            ++split;
            sprintf(line, "%s%s contains %u noncontiguous blocks.\n", path, name, blocks);
            dv_print(line);
        } while (dv_dir_next(&pos));
    }
    if (files == 0) return report("ScanDisk could not find the %s file.\n", strupr(spec), EL_OK);
    if (split == 0) dv_print("All specified file(s) are contiguous.\n");
    return EL_OK;
}

/* ---- The drives ---- */

static int level_of_drive(void)
{
    u16 i;
    int level = EL_OK;

    if (res.no_memory) return EL_MEMORY;
    if (res.unknown) return EL_USAGE;
    if (res.restart) return EL_LEFT;
    for (i = 0; i < P_COUNT; ++i) {
        if (res.left[i] != 0) return EL_LEFT;
        if (res.fixed[i] != 0) level = EL_FIXED;
    }
    return res.failed ? EL_LEFT : res.stopped ? EL_EXIT : level;
}

static int scan_drive(void)
{
    int level;

    ui_drive();
    check_drive();
    if (!res.stopped && !res.failed && !res.no_memory && !res.unknown && !res.restart && res.left[P_BOOT] == 0
        && (opt.surface || (!opt.checkonly && !opt.autofix
            && ui_yes("Surface Scan", "The files and directories are checked.\n\n"
                      "Do you want ScanDisk to read the whole drive as well, to find damaged places? "
                      "This may take a long time.")))) {
        check_surface();
        if (res.stopped) {
            check_end();
            level = level_of_drive();
            return level == EL_EXIT ? EL_SURFACE : level;
        }
    }
    if (!res.no_memory) check_end();
    ui_phase(PH_COUNT);
    return level_of_drive();
}

static void add_drive(u16 drive)
{
    if (strchr((char *)drives, drive) == 0) drives[strlen((char *)drives)] = (u8)drive;
}

static int scan(void)
{
    static char results[2000];
    u8 *d;
    int level = EL_OK, l;

    ui_open();
    for (d = drives; *d != 0; ++d) {
        if (dv_open(*d) != 0) {
            sprintf(line, "ScanDisk cannot examine drive %c.\n", *d + 'A' - 1);
            l = EL_USAGE;
        } else {
            l = scan_drive();
            strcpy(line, ui_result());
            if (!opt.nosummary && !ui_summary(d[1] != 0) && d[1] != 0) {
                l = EL_EXIT;
                d[1] = 0;
            }
        }
        if (strlen(results) + strlen(line) < sizeof results) strcat(results, line);
        if (l > level) level = l;
    }
    ui_close();
    dv_print(results);
    return level;
}

int main(void)
{
    static char arg[130], file[130];
    u16 d, value;
    int i;

    while (dv_next_arg(arg)) {
        if (arg[0] == '/') {
            i = find_switch(arg);
            if (i < 0) return report("Invalid switch: %s\n", arg, EL_USAGE);
            given[i] = 1;
        } else if (arg[1] == ':' && arg[2] == '\0' && isalpha(arg[0])) {
            d = toupper(arg[0]) - 'A' + 1;
            arg[0] = (char)toupper(arg[0]);
            arg[1] = '\0';
            if (!is_local(d)) return report("ScanDisk cannot examine drive %s.\n", arg, EL_USAGE);
            if (strchr((char *)drives, d) != 0) return report("Repeated parameter: drive %s.\n", arg, EL_USAGE);
            add_drive(d);
        } else if (file[0] != '\0') {
            return report("You specified too many parameters: %s\n", arg, EL_USAGE);
        } else {
            strcpy(file, arg);
        }
    }
    if (given[SW_HELP]) {
        dv_print(usage);
        return EL_OK;
    }
    if (given[SW_UNDO])
        return report("This ScanDisk keeps no undo disk: a repair cannot be taken back.\n%s",
                      "Use /CHECKONLY to see the errors before you repair them.\n", EL_USAGE);
    if (given[SW_FRAGMENT]) {
        if (file[0] == '\0' || drives[0] != 0)
            return report("%s", "/FRAGMENT needs the name of a file.\n", EL_USAGE);
        return fragment(file);
    }
    if (file[0] != '\0')
        return report("%s is not a drive.\nScanDisk checks FAT drives; it does not know compressed ones.\n",
                      strupr(file), EL_USAGE);
    if (given[SW_CHECKONLY] && given[SW_AUTOFIX])
        return report("%s", "The /CHECKONLY switch and the /AUTOFIX switch are mutually exclusive.\n"
                            "Specify one or the other, but not both.\n", EL_USAGE);
    opt.checkonly = given[SW_CHECKONLY];
    opt.autofix = given[SW_AUTOFIX];
    opt.nosave = given[SW_NOSAVE];
    opt.nosummary = given[SW_NOSUMMARY];
    opt.surface = given[SW_SURFACE];
    opt.mono = given[SW_MONO];
    if (!opt.checkonly && dv_windows())
        return report("%s", "ScanDisk cannot repair drives while Windows is running; use /CHECKONLY.\n", EL_USAGE);
    if (given[SW_ALL]) {
        for (d = 3; d <= 26; ++d)
            if (is_local(d) && drive_info(8, d, &value) && value == 1) add_drive(d);
    } else if (drives[0] == 0) {
        union REGS r;
        r.h.ah = 0x19;
        intdos(&r, &r);
        add_drive(r.h.al + 1);
        if (!is_local(r.h.al + 1)) return report("%s", "ScanDisk cannot examine the current drive.\n", EL_USAGE);
    }
    return scan();
}
