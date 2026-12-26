/* Copyright (c) 2026 C. Klukas. All rights reserved.
 * SPDX-License-Identifier: MIT
 *
 * UNFORMAT.EXE -- brings back a disk after FORMAT.  Either from the copy of the
 * system area that FORMAT (CMD/FORMAT/FORSAVE.ASM), or FORMAT and MIRROR of
 * MS-DOS 5 and 6, left on the disk; or, without one, from the directories that
 * are still there.
 */
#include "../DISKVOL/DISKVOL.H"

#include <conio.h>
#include <ctype.h>
#include <dos.h>
#include <fcntl.h>
#include <io.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* The copy: a trailer in the last quarter of the disk tells where the header
 * is, and that lists each saved sector with the sector that has its copy. */
enum { AT_YEAR, AT_DAY = 2, AT_MONTH, AT_MINUTE, AT_HOUR, AT_SIZE };

struct trailer {
    u32 header;
    char sign[21];
    u8 at[AT_SIZE];                     /* when it was saved */
    u8 prior[4];                        /* an older header, 0 = none */
    u8 prior_at[AT_SIZE];
};

struct header {
    char name[26];                      /* X:\MIRROR.FIL */
    u32 self;
    u8 other[38];
    char ckdos[4];                      /* "CKDV": sum and count32 are valid */
    u16 sum[2];
    u32 count32;
    u8 more[2];
    u16 count;
};                                      /* then the pairs: a sector and its copy */

#define SECTOR 512U
#define LIST   (sizeof(struct header) / sizeof(u32))   /* the first pair, in dwords */

static const char sign[] = "AMSESLIFVASRORIMESAEP";

enum { HD_NONE, HD_DAMAGED, HD_GOOD };

static struct header head;
static u32 count;                       /* saved sectors */
static u32 list_buf[SECTOR / sizeof(u32)];      /* a sector of the header, */
static u32 list_sec;                    /* where it is, */
static u16 list_at;                     /* its next dword, */
static u32 list_n;                      /* and the pair which that belongs to */
static u32 first_copy;                  /* the header ends before it */
static u32 old_root;                    /* FAT32: the cluster that became the root */
static u32 pair_sec, pair_copy;
static u16 summing;
static u32 copy_buf[SECTOR / sizeof(u32)];
static u32 disk_buf[SECTOR / sizeof(u32)];
static u16 sum[2];

/* The directories that are found, for want of a copy */
#define ROOTS_MAX  512U
#define MORE_MAX   1000U
#define SHARED_MAX 500U
#define DEPTH_MAX  64U
#define NUMBER_MAX 999U                 /* of SUBDIR.n */

static u32 roots[ROOTS_MAX];            /* directories of the root */
static u16 root_count;
static struct {
    u32 clus;                           /* a later cluster of a directory */
    u32 after;                          /* and the one before it, 0 = not known */
} more[MORE_MAX];
static u16 more_count;
static struct {
    u32 clus;                           /* where several files begin */
    u16 given;
} shared[SHARED_MAX];
static u16 shared_count;
static u16 too_many;
static u16 map_seg;                     /* a bit for each cluster that is in use */
static struct dv_pos stack[DEPTH_MAX];  /* where the walk is in each directory */
static u32 dirs[DEPTH_MAX];             /* and their first clusters */
static u16 depth;
static struct dv_pos lfn_pos;           /* the long name before the entry */
static u16 has_lfn;
static char path[DV_PATH];
static u16 opt_list, opt_test, printer;
static u32 last_used;
static u16 root_files, root_dirs;       /* what the root directory has now, */
static u16 root_entries;                /* how many entries that takes, */
static u16 last_number;                 /* and the highest of its SUBDIR.n */
static char line[200];

static const char usage[] =
    "Restores a disk that was erased with the FORMAT command.\n\n"
    "UNFORMAT drive: [/J]\n"
    "UNFORMAT drive: [/U] [/L] [/TEST] [/P]\n\n"
    "  drive:   The drive of the disk to restore.\n"
    "  /J       Checks whether the saved data agrees with the disk; writes nothing.\n"
    "  /U       Rebuilds the disk without the data that FORMAT saved.\n"
    "  /L       As /U, and lists every file that is found.\n"
    "  /TEST    As /U, but shows what would be done; writes nothing.\n"
    "  /P       As /U, and sends the list to the printer on LPT1.\n";

static char key(void)
{
    int c = getch();

    if (c == 0 && getch() == 0) return 27;      /* NUL is the input: no answer will come */
    return (char)toupper(c);
}

/* A key out of KEYS, of which the last one means that there is no input. */
static char choose(const char *question, const char *keys)
{
    char c, echo[2];

    for (;;) {
        dv_print(question);
        c = key();
        if (c == 27) c = keys[strlen(keys) - 1];
        echo[0] = c >= ' ' ? c : ' ';
        echo[1] = '\0';
        dv_print(echo);
        dv_print("\n");
        if (strchr(keys, c) != 0) return c;
    }
}

/* The first letter of a line, PRESET if there is none. */
static char ask_line(const char *question, char preset)
{
    char c, text[3], answer = preset;
    u16 n = 0;

    dv_print(question);
    text[0] = preset;
    text[1] = '\b';
    text[2] = '\0';
    dv_print(text);
    while ((c = key()) != '\r') {
        if (c == 27) {
            answer = 'N';
            break;
        }
        if (c == '\b' && n != 0) dv_print("\b \b"), --n;
        if (c < ' ' || n == 1) continue;
        answer = text[0] = c;
        text[1] = '\0';
        dv_print(text);
        ++n;
    }
    dv_print("\n");
    return answer;
}

static int sure(void)
{
    if (ask_line("Are you sure you want to do this?\n"
                 "If so, press Y; anything else cancels.\n? ", 'N') == 'Y') return 1;
    dv_print("\nNo action taken.\n");
    return 0;
}

/* Text of the list of files, also for the printer. */
static void list(const char *text)
{
    dv_print(text);
    if (printer != 0) {
        write(printer, text, (u16)strlen(text) - 1);
        write(printer, "\r\n", 2);
    }
}

/* FORSAVE.ASM has the same */
static void add_sum(const u32 *sector)
{
    const u16 *w = (const u16 *)sector;
    u16 a = sum[0], b = sum[1], i;

    for (i = 0; i < SECTOR / 2; ++i) {
        a += w[i];
        b = (b << 1 | b >> 15) + a;
    }
    sum[0] = a;
    sum[1] = b;
}

static int load(u32 sec, u32 *buf)
{
    return dv_read(sec, 1, (void __far *)buf) == 0;
}

/* Is SEC what FORMAT saves as the Nth sector of this volume?  On FAT32 the last
 * ones are the cluster that became the root directory. */
static int is_saved(u32 n, u32 sec)
{
    if (dv.fat_type != 32)
        return sec == (n == 0 ? 0 : n <= dv.fat_secs ? dv.fat_start + n - 1
                                                     : dv.root_start + n - 1 - dv.fat_secs);
    if (n < dv.fat_start + dv.fat_secs) return sec == n;
    n -= dv.fat_start + dv.fat_secs;
    if (n == 0) old_root = sec;
    return sec == old_root + n && old_root >= dv.data_start && (old_root - dv.data_start) % dv.cluster_secs == 0;
}

static u32 cluster_of(u32 sec)
{
    return (sec - dv.data_start) / dv.cluster_secs + 2;
}

/* The next sector of the header.  The file goes on in a later cluster, whose
 * sector is known by the pair that has to follow. */
static int next_list(void)
{
    u32 last = pair_copy;

    for (;;) {
        ++list_sec;
        if (list_sec >= first_copy || !load(list_sec, list_buf)) return 0;
        if (list_buf[0] > last && dv_valid(cluster_of(list_buf[0])) &&
            (list_n + 1 >= count || is_saved(list_n + 1, list_buf[1]))) break;
        /* only the first sector of a cluster can be it now */
        list_sec = dv_sector(cluster_of(list_sec) + 1) - 1;
    }
    if (summing) add_sum(list_buf);
    return 1;
}

static int next_dword(u32 *value)
{
    if (list_at == SECTOR / sizeof(u32)) {
        if (!next_list()) return 0;
        list_at = 0;
    }
    *value = list_buf[list_at++];
    return 1;
}

/* The next pair; 0 after the last one, or if it cannot be right. */
static int next_pair(void)
{
    u32 last = pair_copy;

    if (list_n == count || !next_dword(&pair_sec) || !is_saved(list_n, pair_sec)
        || !next_dword(&pair_copy) || pair_copy <= last || !dv_valid(cluster_of(pair_copy))) return 0;
    ++list_n;
    return 1;
}

static int first_pair(u32 header)
{
    list_sec = header;
    list_at = LIST;
    list_n = 0;
    pair_copy = header;
    if (!load(header, list_buf)) return 0;
    first_copy = list_buf[LIST + 1];
    return 1;
}

static u32 volume_sectors(const u8 *boot)
{
    return *(u16 *)(boot + 19) != 0 ? (u32)*(u16 *)(boot + 19) : *(u32 *)(boot + 32);
}

/* Does the saved boot sector describe this volume?  It may have been smaller:
 * FORMAT makes one that fills the partition.  One without a BPB, as DOS 1
 * made them, says nothing: then only a checksum proves that it is the right one. */
static int boot_fits(const u8 *boot, int with_sum)
{
    if (*(u16 *)(boot + 11) != SECTOR || boot[13] != (u8)dv.cluster_secs
        || *(u16 *)(boot + 14) != dv.fat_start || boot[16] != (u8)dv.fats
        || *(u16 *)(boot + 17) != dv.root_secs * (SECTOR / sizeof(struct dv_entry))
        || (*(u16 *)(boot + 22) != 0 ? *(u16 *)(boot + 22) : *(u32 *)(boot + 36)) != dv.fat_secs) return with_sum;
    return volume_sectors(boot) <= volume_sectors((u8 *)disk_buf);
}

/* Is there a header of this volume at SEC, and is what it saved still whole?
 * That is certain with a checksum, which only the FORMAT of CK-DOS makes. */
static int check_header(u32 sec)
{
    u8 *boot = (u8 *)copy_buf;
    u16 with_sum;

    if (sec < dv.data_start || !dv_valid(cluster_of(sec)) || !load(sec, copy_buf)) return HD_NONE;
    memcpy(&head, copy_buf, sizeof head);
    if (memcmp(head.name + 1, ":\\MIRROR.FIL", 13) != 0 || head.self != sec) return HD_NONE;
    with_sum = memcmp(head.ckdos, "CKDV", 4) == 0;
    count = with_sum ? head.count32 : (u32)head.count;
    if (count != (dv.fat_type == 32 ? dv.fat_start + dv.fat_secs + dv.cluster_secs
                                    : 1 + dv.fat_secs + dv.root_secs)) return HD_NONE;
    sum[0] = sum[1] = 0;
    first_pair(sec);
    while (next_pair())
        if (with_sum || list_n <= 2) {
            if (!load(pair_copy, copy_buf)) return HD_DAMAGED;
            add_sum(copy_buf);
            if (list_n == 1 && !boot_fits(boot, with_sum)) return HD_DAMAGED;     /* the FAT follows */
            if (list_n == 2 && dv.fat_type != 32 && (boot[0] != dv.media || boot[1] != 0xFF)) return HD_DAMAGED;
        }
    if (list_n != count) return HD_DAMAGED;
    if (!with_sum) return HD_GOOD;
    summing = 1;
    first_pair(sec);
    while (next_pair()) {}
    summing = 0;
    if (!load(sec, copy_buf)) return HD_DAMAGED;
    memset(((struct header *)copy_buf)->sum, 0, sizeof head.sum);
    add_sum(copy_buf);
    return memcmp(sum, head.sum, sizeof sum) == 0 ? HD_GOOD : HD_DAMAGED;
}

/* What DOS counts in FAT32's FSInfo sectors is not part of the system. */
static int agrees(void)
{
    first_pair(head.self);
    while (next_pair()) {
        if (dv.fsinfo != 0 && (pair_sec == dv.fsinfo || pair_sec == dv.boot_copy + dv.fsinfo)) continue;
        if (!load(pair_copy, copy_buf) || !load(pair_sec, disk_buf) || memcmp(copy_buf, disk_buf, SECTOR) != 0) return 0;
    }
    return 1;
}

/* The parameters of the drive, INT 21h AX=440Dh. */
static int device_params(u16 function, u8 *params)
{
    union REGS r;

    r.x.ax = 0x440DU;
    r.x.bx = dv.drive;
    r.x.cx = function;
    r.x.dx = (u16)params;
    intdos(&r, &r);
    return r.x.cflag == 0;
}

/* The driver and DOS must learn from FAT32's new boot sector where the root
 * directory is.  All that comes before in the BPB is still the same. */
static void tell_dos(void)
{
    static u8 params[320];              /* the BPB is at 7 */
    u8 *bpb = params + 7;

    if (!device_params(0x4860, params) || !load(0, copy_buf)) return;
    memcpy(bpb + 0x1D, (u8 *)copy_buf + 0x28, 12);
    *(u16 *)(bpb + 53) = 0;             /* no table of a track's sectors */
    params[0] = 5;                      /* this BPB from now on, */
    device_params(0x4840, params);
    params[0] = 4;                      /* and no formatting */
    device_params(0x4840, params);
    dv_set_dpb(1, 0, (u32)(void __far *)bpb);
    dv_set_dpb(2, 0, 0);
}

/* The copy stays where it is: after an interruption this can be done again. */
static int restore(void)
{
    u16 i;

    dv_error = 0;
    first_pair(head.self);
    while (next_pair()) {
        if (!load(pair_copy, copy_buf)) return 0;
        dv_write(pair_sec, 1, (void __far *)copy_buf);
        if (pair_sec >= dv.fat_start && pair_sec < dv.fat_start + dv.fat_secs)
            for (i = 1; i < dv.fats; ++i) dv_write(pair_sec + i * dv.fat_secs, 1, (void __far *)copy_buf);
    }
    dv_sync(DV_UNKNOWN, DV_UNKNOWN);
    if (dv.fat_type == 32) tell_dos();
    return dv_error == 0;
}

static u32 find_trailer(struct trailer *t)
{
    u32 clus;

    for (clus = dv.max_clus; clus > dv.max_clus - dv.max_clus / 4; --clus) {
        if (dv_fat(clus) == DV_BAD || !load(dv_sector(clus), copy_buf)) continue;
        memcpy(t, copy_buf, sizeof *t);
        if (memcmp(t->sign, sign, sizeof t->sign) == 0) return clus;
    }
    return 0;
}

static void show_time(const char *which, const u8 *at)
{
    sprintf(line, "The %s time the MIRROR or FORMAT command was used was at %02u:%02u on %02u-%02u-%02u.\n",
            which, at[AT_HOUR], at[AT_MINUTE], at[AT_MONTH], at[AT_DAY], *(u16 *)&at[AT_YEAR] % 100);
    dv_print(line);
}

/* Without the trailer: look for a header in every cluster. */
static int search_header(void)
{
    u32 clus;

    dv_print("\n");
    for (clus = dv.max_clus; clus >= 2; --clus) {
        if (dv_fat(clus) == DV_BAD || check_header(dv_sector(clus)) != HD_GOOD) continue;
        sprintf(line, "A suspected MIRROR file starting at sector %7lu has been found.\n\n", head.self);
        dv_print(line);
        if (choose("Do you want to use this file for unformatting or continue searching?\n"
                   "Press Y to use this file, or N to keep searching.\n", "YN") == 'Y') return 1;
    }
    return 0;
}

enum { USE_CANCEL, USE_COPY, USE_DIRECTORIES };

/* Lets the user choose what to restore the disk from. */
static int find_copy(int check_only)
{
    struct trailer t;
    u32 prior;
    char c = 'L';

    dv_print("\nSearching disk for MIRROR image.\n");
    if (check_only) dv_print("\nJust checking this time.  No changes written to disk.\n");
    if (find_trailer(&t) != 0) {
        dv_print("\n");
        show_time("last", t.at);
        prior = *(u32 *)t.prior;
        if (prior != 0) {
            show_time("prior", t.prior_at);
            c = choose("\nPress L to use the last file, P to use the prior file,\n"
                       "or ESC to cancel UNFORMAT.\n", "LP\x1b");
            if (c == 27) return USE_CANCEL;
        }
        switch (check_header(c == 'L' ? t.header : prior)) {
        case HD_GOOD: return USE_COPY;
        case HD_DAMAGED: dv_print("\nThe MIRROR image file does not fit: after it was saved the disk was used, or\n"
                                  "its size was changed.\n");
        }
    }
    if (choose("\nUnable to find the MIRROR control file. If you want to search for the\n"
               "MIRROR image file through the entire hard drive,\n"
               "press Y, or press N to cancel the UNFORMAT command.\n", "YN") == 'N') return USE_CANCEL;
    if (search_header()) return USE_COPY;
    if (!check_only) return USE_DIRECTORIES;
    dv_print("MIRROR image file not found.\n");
    return USE_CANCEL;
}

static void copy_mode(int check_only)
{
    dv_print("\nThe MIRROR image file has been validated.\n");
    if (check_only) {
        if (agrees()) {
            sprintf(line, "\nThe system area of drive %c has been verified to agree with the\nMIRROR image file.\n", path[0]);
            dv_print(line);
        } else {
            dv_print("\nThe system area does not agree with the\nMIRROR image file.\n");
        }
        return;
    }
    sprintf(line, "\nAre you sure you want to update the system area of your drive %c (Y/N)? ", path[0]);
    if (choose(line, "YN") == 'N') {
        dv_print("\nCancelled by user.\nUNFORMAT aborted.\n");
        return;
    }
    if (!restore()) {
        dv_print("\nThe disk could not be written completely. Try UNFORMAT again.\n");
        return;
    }
    sprintf(line, "\nThe system area of drive %c has been rebuilt.\n\nYou may need to restart the system.\n", path[0]);
    dv_print(line);
}

/* 1 if CLUS is marked as used already; ADD marks it. */
static int marked(u32 clus, int add)
{
    u8 __far *p = (u8 __far *)MK_FP(map_seg + (u16)(clus >> 7), (u16)(clus >> 3) & 15);
    u8 bit = (u8)(1 << ((u16)clus & 7));
    int was = (*p & bit) != 0;

    if (add) *p |= bit;
    return was;
}

static int alloc_map(void)
{
    u32 paras = (dv.max_clus >> 7) + 1;
    union REGS r;
    u16 i, at;

    if (paras > 0xFFFFUL) return 0;
    r.h.ah = 0x48;
    r.x.bx = (u16)paras;
    intdos(&r, &r);
    if (r.x.cflag != 0) return 0;
    map_seg = r.x.ax;
    for (i = 0; i < (u16)paras; ++i)
        for (at = 0; at < 16; at += 4) *(u32 __far *)MK_FP(map_seg + i, at) = 0;
    return 1;
}

/* The directory whose first cluster is CLUS: its parent, or DV_UNKNOWN. */
static u32 parent_of(u32 clus)
{
    struct dv_pos pos;
    const struct dv_entry *e;

    if (!dv_valid(clus) || dv_fat(clus) == DV_BAD || !dv_dir_first(&pos, clus)) return DV_UNKNOWN;
    e = dv_dir_entry(&pos);
    if (memcmp(e->name, ".          ", 11) != 0 || !(e->attr & DA_DIR) || dv_first(e) != clus
        || memcmp(e[1].name, "..         ", 11) != 0 || !(e[1].attr & DA_DIR) || dv_first(e + 1) == clus
        || (dv_first(e + 1) != 0 && !dv_valid(dv_first(e + 1)))) return DV_UNKNOWN;
    return dv_first(e + 1);
}

/* The next entry of a directory within one cluster. */
static int next_in_cluster(struct dv_pos *pos)
{
    return (pos->left != 0 || pos->off + sizeof(struct dv_entry) < dv.sector_size) && dv_dir_next(pos);
}

static int is_date(u16 date)
{
    return date == 0 || ((date & 31) != 0 && (date >> 5 & 15) - 1U < 12);
}

/* Is NAME, or its extension, some characters and then blanks? */
static int is_name(const char *name, int count)
{
    int i, end = 0;

    for (i = 0; i < count; ++i) {
        if (name[i] == ' ') end = 1;
        else if (end || (!dv_name_char((u8)name[i]) && name[i] != 5)) return 0;
    }
    return 1;
}

/* Can E be an entry that DOS or Windows made? */
static int is_entry(const struct dv_entry *e)
{
    u32 first = dv_first(e);

    if (dv_is_lfn(e)) return e->lfn_type == 0 && e->clus_lo == 0;
    if ((e->attr & 0xC0) || (e->attr & (DA_DIR | DA_LABEL)) == (DA_DIR | DA_LABEL)) return 0;
    if (e->name[0] == ' ' || (!(e->attr & DA_LABEL) && (!is_name(e->name, 8) || !is_name(e->name + 8, 3)))) return 0;
    if (e->time >> 11 >= 24 || (e->time >> 5 & 63) >= 60 || !is_date(e->date)) return 0;
    /* case, hundredths and time of creation, its date, and date of access */
    if ((e->lfn_type & 0xE7) || e->lfn_sum > 199 || !is_date(*(u16 *)&e->reserved[2]) || !is_date(*(u16 *)&e->reserved[4]))
        return 0;
    if ((e->attr & DA_DIR) && e->size != 0) return 0;
    if (dv.fat_type != 32 && e->clus_hi != 0) return 0;
    return first == 0 ? e->size == 0 : dv_valid(first) && e->size <= dv.max_clus * dv.cluster_size;
}

/* Is CLUS a later cluster of a directory: entries, then zeros to its end? */
static int is_more(u32 clus)
{
    struct dv_pos pos;
    const struct dv_entry *e;
    const u8 *p;
    u16 found = 0, end = 0, i;

    dv_dir_first(&pos, clus);
    do {
        e = dv_dir_entry(&pos);
        if (e->name[0] == '\0') {
            end = 1;
            for (p = (const u8 *)e, i = 0; i < sizeof *e; ++i)
                if (p[i] != 0) return 0;
        } else if (end || !is_entry(e)) {
            return 0;
        } else if ((u8)e->name[0] != DV_DELETED) {
            found = 1;
        }
    } while (next_in_cluster(&pos));
    return found;
}

/* The directory that MORE belongs to, if a directory in it knows. */
static u32 owner_of(u32 clus)
{
    struct dv_pos pos;
    const struct dv_entry *e;
    u32 owner;

    dv_dir_first(&pos, clus);
    do {
        e = dv_dir_entry(&pos);
        if (dv_is_free(e) || dv_is_lfn(e) || !(e->attr & DA_DIR)) continue;
        owner = parent_of(dv_first(e));
        if (owner != DV_UNKNOWN) return owner;
    } while (next_in_cluster(&pos));
    return DV_UNKNOWN;
}

static u32 cluster_after(u32 clus)
{
    u16 i;

    for (i = 0; i < more_count; ++i)
        if (more[i].after == clus) return more[i].clus;
    return 0;
}

/* The clusters of the directory that starts at DIR: a full one goes on in one
 * that a directory in it assigns to DIR, or else in the next one that nobody
 * owns. */
static void link_directory(u32 dir)
{
    struct dv_pos pos;
    u32 clus = dir, owner;
    u16 i, best;

    for (;;) {
        dv_dir_first(&pos, clus);
        do {
            if (dv_dir_entry(&pos)->name[0] == '\0') return;
        } while (next_in_cluster(&pos));
        best = more_count;
        for (i = 0; i < more_count; ++i) {
            if (more[i].after != 0) continue;
            owner = owner_of(more[i].clus);
            if (owner == dir) break;
            if (owner == DV_UNKNOWN && (best == more_count || (more[best].clus < clus && more[i].clus > clus))) best = i;
        }
        if (i == more_count) i = best;
        if (i == more_count) return;
        more[i].after = clus;
        clus = more[i].clus;
    }
}

/* An entry of the root directory that stays there. */
static int stays(const struct dv_entry *e)
{
    return !dv_is_free(e) && is_entry(e);
}

/* What was written to the disk since it was formatted: files and directories of
 * the root directory. */
static void look_at_root(void)
{
    struct dv_pos pos;
    const struct dv_entry *e;
    char name[14];

    dv_dir_first(&pos, 0);
    do {
        e = dv_dir_entry(&pos);
        if (e->name[0] == '\0') return;
        if (!stays(e)) continue;
        ++root_entries;
        if (e->attr & DA_LABEL) continue;               /* or a long name */
        ++*(e->attr & DA_DIR ? &root_dirs : &root_files);
        dv_name(e, name);
        if (memcmp(name, "SUBDIR.", 7) == 0 && atoi(name + 7) > last_number) last_number = atoi(name + 7);
    } while (dv_dir_next(&pos));
}

/* What the FAT has in use belongs to them, and stays as it is.  Without any, it
 * belongs to nobody. */
static int in_use(u32 clus)
{
    u32 value;

    if (root_files + root_dirs == 0) return 0;
    value = dv_fat(clus);
    return value != 0 && value != DV_BAD;
}

/* Finds all directories that are not in use. */
static u16 search_disk(void)
{
    u32 clus, parent;
    u16 found = 0, percent, shown = 101, limit = ROOTS_MAX;

    if (dv.root_clus != 0) marked(dv.root_clus, 1);
    else if (dv.root_secs * (SECTOR / sizeof(struct dv_entry)) - root_entries < limit)
        limit = dv.root_secs * (SECTOR / sizeof(struct dv_entry)) - root_entries;
    if (last_number + limit > NUMBER_MAX) limit = NUMBER_MAX - last_number;
    dv_print("\nSearching disk...\n");
    for (clus = 2; clus <= dv.max_clus; ++clus) {
        percent = (u16)(clus / (dv.max_clus / 100 + 1));
        if (clus == dv.max_clus) percent = 100;
        if (in_use(clus)) {
            marked(clus, 1);
        } else if (dv_fat(clus) != DV_BAD && clus != dv.root_clus) {
            parent = parent_of(clus);
            if (parent != DV_UNKNOWN) {
                ++found;
                marked(clus, 1);
                if (parent == 0 && root_count < limit) roots[root_count++] = clus;
                else if (parent == 0) too_many = 1;
            } else if (is_more(clus)) {
                marked(clus, 1);
                if (more_count < MORE_MAX) more[more_count++].clus = clus;
                else too_many = 1;
            }
        }
        if (percent != shown) {
            shown = percent;
            sprintf(line, "%3u%% searched, %u subdirectories found.\r", percent, found);
            dv_print(line);
        }
    }
    dv_print("\n");
    return found;
}

/* May the file that begins at CLUS have it?  Both walks ask in the same order;
 * the first file gets it, but no file a cluster of a directory. */
static int owns_start(u32 clus, int second)
{
    u16 i;

    if (!second) {
        if (!marked(clus, 1)) return 1;
        if (shared_count < SHARED_MAX) shared[shared_count++].clus = clus;
        else too_many = 1;
        return 0;
    }
    if (in_use(clus)) return 0;
    for (i = 0; i < shared_count && shared[i].clus != clus; ++i) {}
    if (i == shared_count) return 1;
    return parent_of(clus) == DV_UNKNOWN && !is_more(clus) && !shared[i].given++;
}

static void take(u32 clus, u32 next)
{
    if (!opt_test) dv_fat_set(clus, next);
    last_used = clus;
}

/* Gives up to NEED clusters to the file that begins at START: those that follow
 * and belong to nobody else. */
static u32 give_clusters(u32 start, u32 need)
{
    u32 got = 1, prev = start, clus;

    if (!dv_valid(start) || !owns_start(start, 1)) return 0;
    for (clus = start + 1; got < need && clus <= dv.max_clus; ++clus) {
        if (dv_fat(clus) == DV_BAD) continue;
        if (marked(clus, 1)) break;
        take(prev, clus);
        prev = clus;
        ++got;
    }
    take(prev, DV_EOC);
    return got;
}

static void show_path(void)
{
    sprintf(line, "Path=%s\n", path);
    list(line);
}

/* The same as the directory entry says it, for the list. */
static void show_file(const struct dv_entry *e, const char *end)
{
    char name[14];
    u16 hour = e->time >> 11;

    memset(name, ' ', sizeof name);
    dv_name(e, name);
    name[strlen(name)] = ' ';
    name[12] = '\0';
    sprintf(line, "%s%10lu %2u-%02u-%02u %2u:%02u%cm%s", name, e->size,
            e->date >> 5 & 15, e->date & 31, ((e->date >> 9) + 80) % 100,
            hour % 12 ? hour % 12 : 12, e->time >> 5 & 63, hour < 12 ? 'a' : 'p', end);
    list(line);
}

/* The next entry of a directory whose clusters MORE has. */
static int next_entry(struct dv_pos *pos)
{
    u32 clus;

    if (next_in_cluster(pos)) return 1;
    clus = cluster_after(pos->clus);
    return clus != 0 && dv_dir_first(pos, clus);
}

static void remove_entry(void)
{
    const struct dv_pos *end = &stack[depth - 1];
    struct dv_pos pos;

    if (opt_test) return;
    pos = has_lfn ? lfn_pos : *end;
    for (;;) {
        dv_dir_entry(&pos)->name[0] = (char)DV_DELETED;
        dv_dir_changed();
        if (pos.sec == end->sec && pos.off == end->off) return;
        next_entry(&pos);
    }
}

/* Gives the file at E its clusters; 0 if the user deletes it. */
static int recover(struct dv_entry *e)
{
    u32 start = dv_first(e), size = e->size, need, got, clus;
    char c;

    need = size == 0 ? 0UL : (size - 1) / dv.cluster_size + 1;
    got = need == 0 ? 0UL : give_clusters(start, need);
    if (got < need) {
        size = got * dv.cluster_size;
        show_file(dv_dir_entry(&stack[depth - 1]), "");
        sprintf(line, "  Only%10lu bytes are recoverable\n", size);
        list(line);
        while ((c = ask_line("Truncate or Delete this file? ", 'T')) != 'T' && c != 'D' && c != 'N') {}
        if (c == 'D') {
            while (!opt_test && got-- != 0) {
                clus = dv_fat(start);
                dv_fat_set(start, 0);
                start = clus;
            }
            remove_entry();
            dv_print("File deleted.\n");
            return 0;
        }
        dv_print("File size truncated.\n");
    }
    if (!opt_test && (size == 0 || got < need)) {
        e = dv_dir_entry(&stack[depth - 1]);
        e->size = size;
        if (size == 0) dv_set_first(e, 0);
        dv_dir_changed();
    }
    return 1;
}

static void enter(u32 dir, int second)
{
    u32 clus, next;

    if (!second) link_directory(dir);
    else
        for (clus = dir; clus != 0; clus = next) {
            next = cluster_after(clus);
            take(clus, next != 0 ? next : DV_EOC);
        }
    dirs[depth] = dir;
    dv_dir_first(&stack[depth++], dir);
    has_lfn = 0;
    show_path();
}

/* One entry: counts files, and enters a directory (1).  The second walk also
 * writes the FAT. */
static int visit(int second, u16 *files)
{
    struct dv_entry *e = dv_dir_entry(&stack[depth - 1]);
    u16 len = (u16)strlen(path);
    u32 dir;

    if (dv_is_lfn(e) && !dv_is_free(e)) {
        if (!has_lfn) lfn_pos = stack[depth - 1];
        has_lfn = 1;
        return 0;
    }
    if (!dv_is_free(e) && e->name[0] != '.' && !(e->attr & DA_LABEL)) {
        if (!(e->attr & DA_DIR)) {
            if (second) {
                *files += recover(e);
            } else {
                ++*files;
                if (opt_list) show_file(e, "\n");
                if (e->size != 0 && dv_valid(dv_first(e))) owns_start(dv_first(e), 0);
            }
        } else {
            dv_name(e, path + len);
            dir = dv_first(e);
            if (depth < DEPTH_MAX && len < DV_PATH - 28 && parent_of(dir) == dirs[depth - 1]) {
                strcat(path, "\\");
                enter(dir, second);
                return 1;
            }
            if (second) {
                sprintf(line, "%s is lost.\n", path);
                list(line);
                remove_entry();
            }
            path[len] = '\0';
        }
    }
    has_lfn = 0;
    return 0;
}

static void leave(void)
{
    char *p = path + strlen(path) - 1;

    --depth;
    while (p[-1] != '\\') --p;
    *p = '\0';
    show_path();
}

/* Goes through all directories; returns the number of files. */
static u16 walk(int second)
{
    u16 files = 0, i;
    int end;

    show_path();
    for (i = 0; i < root_count; ++i) {
        sprintf(path + 3, "SUBDIR.%u\\", last_number + i + 1);
        enter(roots[i], second);
        while (depth != 0) {
            end = dv_dir_entry(&stack[depth - 1])->name[0] == '\0';
            if (!end && visit(second, &files)) continue;
            while (depth != 0 && (end || !next_entry(&stack[depth - 1]))) {
                leave();
                end = 0;
            }
        }
    }
    return files;
}

/* An empty FAT but for the bad clusters, if nothing is to stay. */
static void clear_fat(void)
{
    u32 clus, value;

    if (root_files + root_dirs != 0) return;
    for (clus = 2; clus <= dv.max_clus; ++clus) {
        value = dv_fat(clus);
        if (value != 0 && value != DV_BAD) dv_fat_set(clus, 0);
    }
    if (dv.root_clus != 0) take(dv.root_clus, DV_EOC);
}

/* Adds SUBDIR.1 and so on to the root directory.  On FAT32 it may need another
 * cluster. */
static void write_root(void)
{
    struct dv_pos pos;
    struct dv_entry *e;
    char number[6];
    u32 clus = dv.max_clus;
    u16 i = 0, end = 0, date, time;

    dv_now(&date, &time);
    dv_dir_first(&pos, 0);
    for (;;) {
        e = dv_dir_entry(&pos);
        if (e->name[0] == '\0') end = 1;                /* nothing counts from here on */
        if (end || !stays(e)) {
            memset(e, 0, sizeof *e);
            if (i < root_count) {
                sprintf(number, "%u", last_number + i + 1);
                memcpy(e->name, "SUBDIR     ", 11);
                memcpy(e->name + 8, number, strlen(number));
                e->attr = DA_DIR;
                e->date = date;
                dv_set_first(e, roots[i++]);
            } else if (!end) {
                e->name[0] = (char)DV_DELETED;
            }
            dv_dir_changed();
        }
        if (dv_dir_next(&pos)) continue;
        if (i == root_count) return;
        while (clus >= 2 && (dv_fat(clus) == DV_BAD || marked(clus, 1))) --clus;
        if (clus < 2) return;
        take(pos.clus, clus);
        take(clus, DV_EOC);
        dv_dir_next(&pos);
    }
}

static void directory_mode(void)
{
    u32 clus, free = 0;
    u16 files;

    dv_print("\n  CAUTION !!\n"
             "This looks for directories on the whole disk and rebuilds the disk from them.\n"
             "Files that the root directory had before cannot be found this way, and a\n"
             "file that was not in one piece cannot be recovered completely. What the root\n"
             "directory has now stays there.\n\n"
             "The search does not change the disk. You will be asked again before\n"
             "anything is written.\n\n");
    if (printer != 0) dv_print("Printout will be sent to LPT1.\n");
    sprintf(line, "Using drive %c:\n\n", path[0]);
    dv_print(line);
    if (!sure()) return;
    if (opt_test) dv_print("\nSimulation only.\n");
    if (!alloc_map()) {
        dv_print("\nThere is not enough memory for a disk with that many clusters.\nNo action taken.\n");
        return;
    }
    look_at_root();
    search_disk();
    sprintf(line, "\nFiles found in the root: %u\nSubdirectories found in the root: %u\n\n",
            root_files, root_dirs + root_count);
    dv_print(line);
    if (root_count == 0) {
        dv_print("No lost subdirectories found.\n\nNo action taken.\n");
        return;
    }
    dv_print("Walking the directory tree to locate all files...\n");
    files = walk(0);
    sprintf(line, "\nFiles found: %u\n\n", files);
    dv_print(line);
    if (too_many) dv_print("There are more directories than UNFORMAT can handle; some will be missing.\n\n");
    dv_print(opt_test ? "Simulation only.\n" : "Warning!  The next step writes changes to disk.\n");
    if (!sure()) return;

    dv_print("\nChecking for file fragmentation...\n");
    dv_error = 0;
    if (!opt_test) clear_fat();
    files = walk(1);
    if (!opt_test) {
        write_root();
        for (clus = 2; clus <= dv.max_clus; ++clus)
            if (dv_fat(clus) == 0) ++free;
        dv_sync(free, last_used);
        if (dv_error != 0) dv_print("\nParts of the disk could not be read or written.\n");
    }
    sprintf(line, "\n%u files recovered.\n\nOperation completed.\n", files);
    dv_print(line);
}

static int is_removable(u16 drive)
{
    union REGS r;

    r.x.ax = 0x4408U;
    r.x.bx = drive;
    intdos(&r, &r);
    return r.x.cflag == 0 && r.x.ax == 0;
}

enum { SW_J, SW_U, SW_L, SW_TEST, SW_P, SW_PARTN, SW_HELP, SW_COUNT };

static const char *const switches[SW_COUNT] = { "/J", "/U", "/L", "/TEST", "/P", "/PARTN", "/?" };

/* As in MS-DOS the errorlevel is always 0. */
static int fail(const char *text)
{
    dv_print(text);
    dv_print("\n");
    return 0;
}

int main(void)
{
    static char arg[130];
    u16 given[SW_COUNT];
    u16 i, drive;
    char c;

    memset(given, 0, sizeof given);
    while (dv_next_arg(arg)) {
        if (arg[0] != '/') {
            if (path[0] != '\0' || !isalpha(arg[0]) || arg[1] != ':' || arg[2] != '\0')
                return fail("Invalid or unspecified drive.");
            path[0] = (char)toupper(arg[0]);
            continue;
        }
        for (i = 0; i < SW_COUNT && strcmp(arg, switches[i]) != 0; ++i) {}
        if (i == SW_COUNT) return fail("Invalid option(s).");
        given[i] = 1;
    }
    if (given[SW_HELP]) {
        dv_print(usage);
        return 0;
    }
    if (given[SW_PARTN]) return fail("This UNFORMAT does not restore partition tables.");
    opt_list = given[SW_L];
    opt_test = given[SW_TEST];
    i = given[SW_U] | opt_list | opt_test | given[SW_P];
    if (given[SW_J] && i) return fail("Invalid option(s).");
    drive = path[0] - 'A' + 1;
    if (path[0] == '\0' || !dv_is_local(drive)) return fail("Invalid or unspecified drive.");
    if (!given[SW_J] && !opt_test && dv_windows())
        return fail("UNFORMAT cannot restore a disk while Windows is running.");
    strcpy(path + 1, ":\\");
    if (is_removable(drive)) {
        sprintf(line, "\nInsert disk to rebuild in drive %c:\nand press ENTER when ready.", path[0]);
        dv_print(line);
        while ((c = key()) != '\r' && c != 27) {}
        dv_print("\n");
    }
    if (dv_open(drive) != 0 || dv.sector_size != SECTOR || !load(0, disk_buf)) {
        sprintf(line, "\nThe disk in drive %c cannot be read, or has no format.", path[0]);
        return fail(line);
    }
    if (given[SW_P]) printer = (u16)open("LPT1", O_WRONLY | O_BINARY);
    if (printer == 0xFFFFU) printer = 0;

    if (!i) {
        dv_print("\nBrings back the boot sector, the FAT and the root directory that FORMAT or\n"
                 "MIRROR saved on the disk.\n\n"
                 "    WARNING !!        WARNING !!\n\n"
                 "Use this command only after a disk was formatted by mistake. Files that were\n"
                 "written or changed since then will be lost.\n");
        switch (find_copy(given[SW_J])) {
        case USE_CANCEL:
            dv_print(given[SW_J] ? "UNFORMAT aborted.\n" : "\nCancelled by user.\nUNFORMAT aborted.\n");
            return 0;
        case USE_COPY:
            copy_mode(given[SW_J]);
            return 0;
        }
    }
    directory_mode();
    return 0;
}
