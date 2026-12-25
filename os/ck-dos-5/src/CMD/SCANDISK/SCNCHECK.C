/* Copyright (c) 2026 C. Klukas. All rights reserved.
 * SPDX-License-Identifier: MIT
 *
 * SCNCHECK.C -- the check of one volume.  Every cluster has two bits in a
 * map.  The walk through the directories marks what files and directories
 * use, and repairs entries and chains on its way; then come the clusters
 * that two of them claim and those that nobody does.
 */
#include "SCANDISK.H"

#include <dos.h>
#include <stdio.h>
#include <string.h>

/* The map while the directories are walked ... */
#define M_NONE  0
#define M_FILE  1
#define M_DIR   2
#define M_CROSS 3
/* ... while crosslinks are repaired: M_CROSS, or one user has it ... */
#define M_OWN   1
#define M_TAKEN 2
/* ... and for the clusters without a user. */
#define M_HEAD  1
#define M_NEXT  2
#define M_USED  3

#define LFN_NONE 0xFFU                  /* no long-name entry is expected */

struct result res;

#define DEPTH_MAX 200                   /* directories in one another: the stack */

static u16 map_seg;
static u8 buf[DV_MAX_SECTOR], buf2[DV_MAX_SECTOR];
static char path[DV_PATH + 8];
static u16 depth;
static u32 next_free;                   /* where the last free cluster was found */
static u8 again;                        /* a repair needs another walk */
static int lost_answer;                 /* -1 = not asked yet */

/* INT 21h AH=48h and 49h.  Returns 0 if there is not so much. */
static u16 get_memory(u32 paras)
{
    union REGS r;

    r.h.ah = 0x48;
    r.x.bx = paras > 0xFFFFUL ? 0xFFFFU : (u16)paras;
    intdos(&r, &r);
    return r.x.cflag != 0 ? 0 : r.x.ax;
}

static void free_memory(u16 seg)
{
    union REGS r;
    struct SREGS s;

    if (seg == 0) return;
    segread(&s);
    s.es = seg;
    r.h.ah = 0x49;
    intdosx(&r, &r, &s);
}

static u8 __far *map_at(u32 clus)
{
    return (u8 __far *)MK_FP(map_seg + (u16)(clus >> 6), (u16)(clus >> 2) & 15);
}

static u16 map_get(u32 clus)
{
    return *map_at(clus) >> ((u16)clus & 3) * 2 & 3;
}

static void map_set(u32 clus, u16 value)
{
    u8 __far *p = map_at(clus);
    u16 shift = ((u16)clus & 3) * 2;

    *p = (u8)((*p & ~(3 << shift)) | value << shift);
}

static u32 map_paras(void)
{
    return (dv.max_clus >> 6) + 1;
}

static void map_clear(void)
{
    u16 seg, i;

    for (seg = map_seg + (u16)map_paras(); seg-- != map_seg;)
        for (i = 0; i < 16; i += 4) *(u32 __far *)MK_FP(seg, i) = 0;
}

/* Asks whether to repair, and counts what becomes of the problem.  What a
 * sector seems to say that cannot be read is none. */
static int fix(int problem, const char *what)
{
    int answer;

    if (dv_error != 0) return A_NO;
    answer = res.stopped ? A_NO : ui_ask(problem, what);
    if (answer == A_NO) ++res.left[problem];
    else ++res.fixed[problem];
    return answer;
}

/* 1 when the check must end: the user wants it, or the disk cannot be read. */
static int ended(void)
{
    if (dv_error != 0) res.failed = 1;
    if (ui_stopped()) res.stopped = 1;
    return res.failed || res.stopped || res.deep;
}

/* A free cluster that no lost or damaged chain uses either, 0 if there is none. */
static u32 find_free(void)
{
    u32 n;

    for (n = dv.max_clus - 1; n != 0; --n) {
        if (!dv_valid(++next_free)) next_free = 2;
        if (map_get(next_free) == M_NONE && dv_fat(next_free) == 0) return next_free;
    }
    return 0;
}

static int have_free(u32 need)
{
    u32 c;

    for (c = 2; c <= dv.max_clus && need != 0; ++c)
        if (map_get(c) == M_NONE && dv_fat(c) == 0) --need;
    return need == 0;
}

static void copy_cluster(u32 from, u32 to)
{
    u16 i;

    for (i = 0; i < dv.cluster_secs; ++i) {
        dv_read(dv_sector(from) + i, 1, (void __far *)buf);
        dv_write(dv_sector(to) + i, 1, (void __far *)buf);
    }
}

/* ---- Boot sector, FAT copies, FSInfo ---- */

#define B16(b, at) (*(u16 *)&(b)[at])
#define B32(b, at) (*(u32 *)&(b)[at])
#define COPY_SECTOR 6                   /* where FAT32 keeps the boot sector's copy */

/* Boot sector B tells of the drive what DOS knows about it. */
static int boot_fits(const u8 *b)
{
    return B16(b, 11) == dv.sector_size && b[13] == dv.cluster_secs && B16(b, 14) == dv.fat_start
        && b[16] == dv.fats && (B16(b, 22) != 0 ? B16(b, 22) : B32(b, 36)) == dv.fat_secs;
}

static int is_boot32(const u8 *b)
{
    return B16(b, 510) == 0xAA55U && B16(b, 11) == 512 && b[13] != 0 && B16(b, 22) == 0
        && B32(b, 36) != 0 && B16(b, 50) == COPY_SECTOR;
}

/* The copy C tells the same of the drive as boot sector B, but for the flags of
 * the FAT in use.  Label and serial number are only changed in the first. */
static int same_boot(const u8 *b, const u8 *c)
{
    return B16(c, 510) == 0xAA55U && memcmp(b + 11, c + 11, 29) == 0 && memcmp(b + 42, c + 42, 22) == 0;
}

/* The boot sector must fit, or nothing found through DOS is worth anything.
 * A FAT32 drive that DOS does not know because of it gets it back from its
 * copy.  Floppy disks of MS-DOS 1 have none that tells anything. */
static int check_boot(void)
{
    int good = dv_read(0, 1, (void __far *)buf) == 0;

    if (good && boot_fits(buf) && (dv.fat_type != 32 || B16(buf, 510) == 0xAA55U)) {
        if (dv.media != 0xF0 && dv.media < 0xF8U)       /* what DOS found here */
            dv.media = dv.drive <= 2 ? 0xF0 : 0xF8;
        if (buf[21] != dv.media && fix(P_MEDIA, "") != A_NO) {
            buf[21] = dv.media;
            dv_write(0, 1, (void __far *)buf);
        }
        if (dv.boot_copy == 0 || (dv_read(dv.boot_copy, 1, (void __far *)buf2) == 0
                                  && same_boot(buf, buf2))) return 1;
        dv_error = 0;
        if (fix(P_BOOT, "copy of the ") != A_NO) dv_write(dv.boot_copy, 1, (void __far *)buf);
        return 1;
    }
    if (good && is_boot32(buf)) {       /* repaired, but DOS does not know it yet */
        res.restart = 1;
        return 0;
    }
    if (dv.sector_size == 512 && dv_read(COPY_SECTOR, 1, (void __far *)buf2) == 0 && is_boot32(buf2)) {
        dv_error = 0;
        if (fix(P_BOOT, "") == A_NO) return 0;
        dv_write(0, 1, (void __far *)buf2);
        dv_sync(DV_UNKNOWN, DV_UNKNOWN);
        if (dv_open(dv.drive) == 0 && boot_fits(buf2)) return 1;
        res.restart = 1;
        return 0;
    }
    dv_error = 0;
    return dv.fat_type == 12 && dv.drive <= 2 && B16(buf, 11) != dv.sector_size;
}

static u32 media_entry(void)
{
    return (dv.fat_type == 12 ? 0xF00UL : dv.fat_type == 16 ? 0xFF00UL : 0x0FFFFF00UL) | dv.media;
}

/* The media byte in FAT copy COPY is right. */
static int media_right(u16 copy)
{
    u32 at = dv.fat_start + copy * dv.fat_secs;
    u32 v;

    if (dv_read(at, 1, (void __far *)buf) != 0) return 0;
    v = *(u32 *)buf & (dv.fat_type == 12 ? 0xFFFUL : dv.fat_type == 16 ? 0xFFFFUL : 0x0FFFFFFFUL);
    return v == media_entry();
}

static void check_media(void)
{
    /* The second entry ends a chain; two of its bits tell how the drive was left. */
    u32 end = dv.fat_type == 12 ? 0xFF8UL : dv.fat_type == 16 ? 0xFFF8UL : 0x0FFFFFF8UL;
    u32 shut = dv.fat_type == 12 ? 0UL : dv.fat_type == 16 ? 0xC000UL : 0x0C000000UL;
    u16 i;

    if (dv.fat_mirrored)                /* a FAT that starts right is the one to read */
        for (i = 0; i < dv.fats; ++i)
            if (media_right(i)) {
                dv.fat_used = i;
                break;
            }
    dv_error = 0;
    if ((!media_right(dv.fat_used) || (dv_fat_raw(1) | shut) < end) && dv_error == 0
        && fix(P_MEDIA, "") != A_NO) {
        dv_fat_set(0, media_entry());
        dv_fat_set(1, DV_EOC);
    }
}

static void check_fats(void)
{
    u32 sec;
    u16 copy, tries = 1;
    int answer = A_NO, asked = 0;

    ui_phase(PH_FAT);
    dv_flush();
    if (!dv.fat_mirrored) return;
    for (sec = 0; sec < dv.fat_secs; ++sec) {
        ui_percent(sec, dv.fat_secs);
        if (ended()) return;
        if (dv_read(dv.fat_start + dv.fat_used * dv.fat_secs + sec, 1, (void __far *)buf) != 0) {
            if (tries++ == dv.fats) return;
            dv_error = 0;               /* then the next copy is the one to read */
            dv.fat_used = (dv.fat_used + 1) % dv.fats;
            sec = 0xFFFFFFFFUL;
            continue;
        }
        for (copy = 0; copy < dv.fats; ++copy) {
            if (copy == dv.fat_used) continue;
            if (dv_read(dv.fat_start + copy * dv.fat_secs + sec, 1, (void __far *)buf2) == 0
                && memcmp(buf, buf2, dv.sector_size) == 0) continue;
            dv_error = 0;
            if (!asked) answer = fix(P_FATS, "");
            asked = 1;
            if (answer == A_NO) return;
            dv_write(dv.fat_start + copy * dv.fat_secs + sec, 1, (void __far *)buf);
        }
    }
}

/* FAT32's FSInfo sector: its marks and the count of free clusters. */
static void check_fsinfo(u32 free, u32 next)
{
    u32 *mark = (u32 *)buf;

    if (dv.fsinfo == 0 || dv_read(dv.fsinfo, 1, (void __far *)buf) != 0) return;
    if (mark[0] == 0x41615252UL && mark[121] == 0x61417272UL && mark[127] == 0xAA550000UL
        && (mark[122] == free || mark[122] == DV_UNKNOWN)) return;
    if (fix(P_FSINFO, "") == A_NO) return;
    memset(buf, 0, dv.sector_size);
    mark[0] = 0x41615252UL;
    mark[121] = 0x61417272UL;
    mark[122] = free;
    mark[123] = next;
    mark[127] = 0xAA550000UL;
    dv_write(dv.fsinfo, 1, (void __far *)buf);
}

/* ---- Directories ---- */

/* One chain, marked in the map.  Returns its clusters; a chain that ends in
 * nothing or runs into itself is cut if the user agrees. */
static u32 mark_chain(u32 first, u16 kind)
{
    struct dv_entry *e;
    struct dv_pos pos;
    u32 c = first, prev = 0, n = 0, i, s;
    int crossed = 0;

    for (;;) {
        s = 0;
        if (n != 0 && kind == M_DIR && dv_dir_first(&pos, c)) {
            /* A directory begins here: it is no part of another one. */
            e = dv_dir_entry(&pos);
            if (memcmp(e->name, ".          ", 11) == 0 && (e->attr & DA_DIR) && dv_first(e) == c) s = prev;
        }
        if (s == 0 && map_get(c) != M_NONE) {
            if (!crossed) {
                /* Shared with another chain, unless this one never ends: then it
                 * is back at C, or the other one was left with a ring in it. */
                for (s = dv_fat(c), i = 0; dv_valid(s) && s != c && i < dv.max_clus; ++i) s = dv_fat(s);
                crossed = !dv_valid(s);
                s = crossed ? 0UL : n != 0 ? prev : c;
            }
            if (s == 0) map_set(c, M_CROSS);
        } else if (s == 0) {
            map_set(c, kind);
        }
        if (s == 0) {
            ++n;
            i = dv_fat(c);
            if (i == DV_EOC || n > dv.max_clus) return n;
            if (dv_valid(i)) {
                prev = c;
                c = i;
                continue;
            }
            s = c;                      /* free, bad or no cluster follows */
        }
        if (fix(P_CHAIN, path) != A_NO) dv_fat_set(s, DV_EOC);
        return n;
    }
}

static int valid_name(const struct dv_entry *e)
{
    int i = e->name[0] == 5;            /* stands for E5h */

    while (i < 11 && dv_name_char((u8)e->name[i])) ++i;
    return i == 11;
}

/* An entry that no file or directory can have.  A label may be any text. */
static int invalid_entry(const struct dv_entry *e)
{
    u32 first = dv_first(e);

    if (e->attr & 0xC0U) return 1;
    if (e->attr & DA_LABEL) return (e->attr & DA_DIR) || (first != 0 && !dv_valid(first));
    if (!valid_name(e)) return 1;
    if (first == 0) return (e->attr & DA_DIR) != 0;
    return !dv_valid(first) || ((e->attr & DA_DIR) && map_get(first) == M_DIR);
}

static void remove_entry(const struct dv_pos *pos)
{
    dv_dir_entry(pos)->name[0] = (char)DV_DELETED;
    dv_dir_changed();
}

/* Appends the entry's name to the path, which is only shown, or once ... when
 * it is too long.  Returns where the path ended, 0 if nothing was appended. */
static u16 enter(const struct dv_entry *e)
{
    u16 len = (u16)strlen(path), n;

    if (len > 3 && strcmp(path + len - 4, "\\...") == 0) return 0;
    if (path[len - 1] != '\\') path[len++] = '\\';
    if (len + 13 > DV_PATH) strcpy(path + len, "...");
    else dv_name(e, path + len);
    for (n = len; path[n] != '\0'; ++n)
        if ((u8)path[n] < ' ') path[n] = '?';
    return len;
}

static void leave(u16 len)
{
    if (len != 0) path[len > 3 ? len - 1 : 3] = '\0';
}

/* A free entry after the first SKIP ones of directory DIR, which grows if it must. */
static int find_slot(u32 dir, u16 skip, struct dv_pos *pos)
{
    struct dv_pos end;
    u32 c;
    u16 i = 0;

    if (!dv_dir_first(pos, dir)) return 0;
    do {
        if (i++ < skip || !dv_is_free(dv_dir_entry(pos))) continue;
        end = *pos;
        if (dv_dir_entry(pos)->name[0] == '\0' && dv_dir_next(&end)) {
            dv_dir_entry(&end)->name[0] = '\0';
            dv_dir_changed();
        }
        return 1;
    } while (dv_dir_next(pos));
    if (pos->clus == 0 || (c = find_free()) == 0) return 0;
    memset(buf, 0, dv.sector_size);
    for (i = 0; i < dv.cluster_secs; ++i) dv_write(dv_sector(c) + i, 1, (void __far *)buf);
    map_set(c, M_DIR);
    dv_fat_set(pos->clus, c);
    dv_fat_set(c, DV_EOC);
    return dv_dir_first(pos, c);
}

/* Entry WHICH of a directory must be . or .. and hold TARGET.  A file's entry
 * in its place moves to a free one.  0 if such an entry is left there. */
static int check_dot(const struct dv_pos *pos, u32 dir, int which, u32 target)
{
    struct dv_entry *e = dv_dir_entry(pos), old = *e;
    struct dv_pos next = *pos;
    const char *name = which ? "..         " : ".          ";
    int named = memcmp(e->name, name, 11) == 0;
    int keep = !named && !dv_is_free(e) && !dv_is_lfn(e) && !invalid_entry(e)
               && !((e->attr & DA_DIR) && dv_first(e) == target);

    if (named && (e->attr & (DA_DIR | DA_LABEL)) == DA_DIR && dv_first(e) == target && e->size == 0)
        return 1;
    if (fix(P_DOTS, path) == A_NO) return !keep;
    if (keep) {
        if (!find_slot(dir, 2, &next)) {
            --res.fixed[P_DOTS];
            ++res.left[P_DOTS];
            ui_note("The disk has no room for the entry that is in the place of a . or .. entry.");
            return 0;
        }
        *dv_dir_entry(&next) = old;
        dv_dir_changed();
        e = dv_dir_entry(pos);
    }
    if (!named) {
        memset(e, 0, sizeof *e);
        dv_now(&e->date, &e->time);
    }
    memcpy(e->name, name, 11);
    e->attr = DA_DIR;
    e->size = 0;
    dv_set_first(e, target);
    dv_dir_changed();
    if (old.name[0] == '\0' && dv_dir_next(&next)) {    /* the end moves on */
        dv_dir_entry(&next)->name[0] = '\0';
        dv_dir_changed();
    }
    return 1;
}

static void remove_entries(struct dv_pos pos, u16 count)
{
    while (count-- != 0) {
        dv_dir_entry(&pos)->name[0] = (char)DV_DELETED;
        dv_dir_changed();
        dv_dir_next(&pos);
    }
}

static void check_dir(u32 dir, u32 parent, int root);

/* The chain and size of the entry at POS, whose name is in the path. */
static void check_entry(const struct dv_pos *pos, u32 dir, int root)
{
    struct dv_entry *e = dv_dir_entry(pos);
    u32 first = dv_first(e), size = e->size, right = 0, n;
    int is_dir = e->attr & DA_DIR;
    u16 declined = res.left[P_CHAIN];

    if (first != 0) {
        n = mark_chain(first, is_dir ? M_DIR : M_FILE);
        if (res.left[P_CHAIN] != declined) right = size;
        else if (!is_dir)
            right = size != 0 && (size - 1) / dv.cluster_size + 1 == n ? size
                  : n > 0xFFFFFFFFUL / dv.cluster_size ? 0xFFFFFFFFUL : n * dv.cluster_size;
    }
    if (right != size && fix(P_SIZE, path) != A_NO) {
        dv_dir_entry(pos)->size = right;
        dv_dir_changed();
    }
    if (is_dir) {
        ui_where(path);
        if (++depth > DEPTH_MAX) res.deep = 1;
        else check_dir(first, root ? 0UL : dir, 0);
        --depth;
    }
}

/* Every entry of a directory; what is wrong with entries as such is asked
 * once for each directory. */
static void check_dir(u32 dir, u32 parent, int root)
{
    struct dv_pos pos, start;           /* start: the first long-name entry */
    struct dv_entry *e;
    u32 target;
    int remove = -1, orphans = -1;
    u16 slot = 0, len, parts = 0, next = LFN_NONE;
    u8 sum = 0;

    if (!dv_dir_first(&pos, dir)) return;
    do {
        if (ended()) return;
        if (!root && slot < 2) {
            target = slot != 0 ? parent : dir;
            if (check_dot(&pos, dir, slot++, target)) continue;
        }
        e = dv_dir_entry(&pos);
        if (parts != 0 && e->name[0] != '\0' && dv_is_lfn(e) && next != 0
            && (u8)e->name[0] == next && e->lfn_sum == sum) {
            ++parts;
            --next;
            continue;
        }
        if (parts != 0 && (dv_is_free(e) || (e->attr & DA_LABEL) || next != 0
                           || dv_lfn_sum(e->name) != sum)) {
            if (orphans < 0) orphans = fix(P_LFN, path);
            if (orphans != A_NO) remove_entries(start, parts);
            parts = 0;
            e = dv_dir_entry(&pos);
        }
        if (e->name[0] == '\0') return;
        if ((u8)e->name[0] == DV_DELETED) continue;
        if (dv_is_lfn(e)) {
            start = pos;
            parts = 1;
            next = (e->name[0] & 0xC0U) == 0x40U ? (e->name[0] & 0x3FU) - 1 : LFN_NONE;
            sum = e->lfn_sum;
            continue;
        }
        len = enter(e);
        if (invalid_entry(e)) {
            if (remove < 0) remove = fix(P_REMOVE, path);
            if (remove != A_NO) {
                if (parts != 0) remove_entries(start, parts);
                remove_entries(pos, 1);
            }
        } else if (!(e->attr & DA_LABEL)) {
            check_entry(&pos, dir, root);
        }
        parts = 0;
        leave(len);
    } while (dv_dir_next(&pos));
    if (parts != 0 && (orphans > 0 || (orphans < 0 && fix(P_LFN, path) != A_NO)))
        remove_entries(start, parts);
}

static void check_dirs(void)
{
    ui_phase(PH_DIR);
    map_clear();
    ui_where(path);
    if (dv.root_clus != 0) mark_chain(dv.root_clus, M_DIR);
    check_dir(dv.root_clus, 0, 1);
}

/* Calls VISIT for every file and directory in DIR and below. */
static void walk(u32 dir, void (*visit)(const struct dv_pos *pos))
{
    struct dv_pos pos;
    struct dv_entry *e;
    u16 len;

    if (!dv_dir_first(&pos, dir)) return;
    do {
        e = dv_dir_entry(&pos);
        if (e->name[0] == '\0' || ended()) return;
        if ((u8)e->name[0] == DV_DELETED || (e->attr & DA_LABEL) || e->name[0] == '.') continue;
        len = enter(e);
        visit(&pos);
        e = dv_dir_entry(&pos);
        if (e->attr & DA_DIR) walk(dv_first(e), visit);
        leave(len);
    } while (dv_dir_next(&pos));
}

/* ---- Crosslinks ---- */

static char names[400];                 /* what the question shows */
static u16 visit_dirs;

static void add_name(const struct dv_pos *pos)
{
    u32 c;

    for (c = dv_first(dv_dir_entry(pos)); dv_valid(c); c = dv_fat(c))
        if (map_get(c) == M_CROSS) {
            if (strlen(names) + strlen(path) + 8 < sizeof names) {
                strcat(names, path);
                strcat(names, "\n");
            } else if (names[strlen(names) - 2] != '.') {
                strcat(names, "...\n");
            }
            return;
        }
}

/* The first that comes keeps the shared clusters, the others get copies:
 * directories come first, their clusters are what holds the disk together. */
static void separate(const struct dv_pos *pos)
{
    struct dv_entry *e = dv_dir_entry(pos);
    u32 c, prev = 0, need = 0, copy;

    if ((e->attr & DA_DIR) != visit_dirs) return;
    for (c = dv_first(e); dv_valid(c) && map_get(c) != M_TAKEN; c = dv_fat(c)) {
        if (map_get(c) == M_CROSS) map_set(c, M_TAKEN);
        prev = c;
    }
    if (!dv_valid(c)) return;
    for (copy = c; dv_valid(copy); copy = dv_fat(copy)) ++need;
    if (!have_free(need)) {
        ++res.left[P_CROSS];
        ui_note("There is not enough free space to give every file its own clusters.");
        return;
    }
    if (visit_dirs) again = 1;
    for (; dv_valid(c); c = dv_fat(c)) {
        copy = find_free();
        copy_cluster(c, copy);
        map_set(copy, M_OWN);
        dv_fat_set(copy, DV_EOC);
        if (prev != 0) {
            dv_fat_set(prev, copy);
        } else {
            dv_set_first(dv_dir_entry(pos), copy);
            dv_dir_changed();
        }
        prev = copy;
    }
}

static void check_cross(void)
{
    u32 c;
    u16 m, crossed = 0;

    for (c = 2; c <= dv.max_clus; ++c) {
        m = map_get(c);
        if (m == M_DIR) map_set(c, M_OWN);
        else if (m == M_CROSS) crossed = 1;
    }
    if (!crossed || res.left[P_CROSS] != 0) return;
    names[0] = '\0';
    walk(0, add_name);
    if (ended() || fix(P_CROSS, names) == A_NO) return;
    visit_dirs = DA_DIR;
    walk(0, separate);
    visit_dirs = 0;
    walk(0, separate);
}

/* ---- Lost clusters ---- */

/* The .. of the directory that begins at C, C itself if it is none. */
static u32 parent_of(u32 c)
{
    struct dv_pos pos;
    struct dv_entry *e;
    u16 errors = dv_error;

    if (!dv_dir_first(&pos, c)) return c;
    e = dv_dir_entry(&pos);
    dv_error = errors;                  /* what cannot be read is no directory */
    if (memcmp(e->name, ".          ", 11) != 0 || !(e->attr & DA_DIR) || dv_first(e) != c) return c;
    dv_dir_next(&pos);
    e = dv_dir_entry(&pos);
    if (memcmp(e->name, "..         ", 11) != 0 || !(e->attr & DA_DIR)) return c;
    return dv_first(e);
}

/* FILE0001.CHK or DIR00001 and so on as in a directory entry, 0 after the last. */
static int next_name(char *name, int is_dir)
{
    static u16 number[2];
    char text[13];

    if (number[is_dir] == 9999) return 0;
    sprintf(text, is_dir ? "DIR%05u" : "FILE%04u.CHK", ++number[is_dir]);
    dv_pattern(text, name);
    return 1;
}

/* A new root entry for the chain at HEAD. */
static int save_chain(u32 head, u32 count, int is_dir)
{
    struct dv_pos pos;
    struct dv_entry *e;
    char name[11];
    int more, taken;

    if (!next_name(name, is_dir)) return 0;
    do {                                /* names in their order take one pass */
        taken = 0;
        for (more = dv_dir_first(&pos, 0); more && dv_dir_entry(&pos)->name[0] != '\0'; more = dv_dir_next(&pos))
            if (memcmp(dv_dir_entry(&pos)->name, name, 11) == 0) {
                if (!next_name(name, is_dir)) return 0;
                taken = 1;
            }
    } while (taken);
    if (!find_slot(0, 0, &pos)) return 0;
    if (pos.clus != 0) map_set(pos.clus, M_USED);       /* the root may have grown */
    e = dv_dir_entry(&pos);
    memset(e, 0, sizeof *e);
    memcpy(e->name, name, 11);
    e->attr = is_dir ? DA_DIR : 0;
    dv_now(&e->date, &e->time);
    dv_set_first(e, head);
    if (!is_dir)
        e->size = count > 0xFFFFFFFFUL / dv.cluster_size ? 0xFFFFFFFFUL : count * dv.cluster_size;
    dv_dir_changed();
    return 1;
}

/* Saves or frees the lost chain at HEAD, ended where it leaves the lost clusters. */
static void settle_chain(u32 head, int is_dir)
{
    u32 c = head, next, count = 0;

    do {
        ++count;
        next = dv_fat(c);
        map_set(c, M_USED);
        if (lost_answer == A_DELETE) {
            dv_fat_set(c, 0);
            map_set(c, M_NONE);
        } else if (!dv_valid(next) || map_get(next) != M_NEXT) {
            if (next != DV_EOC) dv_fat_set(c, DV_EOC);
            next = 0;
        }
        c = next;
    } while (dv_valid(c) && map_get(c) == M_NEXT);
    if (lost_answer == A_DELETE) {
        res.freed += count;
    } else if (save_chain(head, count, is_dir)) {
        if (is_dir) {
            ++res.lost_dirs;
            again = 1;
        } else {
            res.saved += count;
        }
    } else if (res.left[P_LOST]++ == 0) {
        ui_note("The root directory is full: move or delete files in it, then run ScanDisk again.");
    }
}

/* Directories come back first, those only that no other lost one holds: what
 * they bring back is not lost any more. */
static void settle_dirs(void)
{
    u32 c, up;
    int all = 0;

    do {
        for (c = 2; c <= dv.max_clus; ++c) {
            if (map_get(c) != M_HEAD || (up = parent_of(c)) == c) continue;
            if (!all && dv_valid(up) && (map_get(up) == M_HEAD || map_get(up) == M_NEXT)
                && parent_of(up) != up) continue;
            settle_chain(c, 1);
        }
    } while (!again && !all++);
}

static void check_lost(void)
{
    u32 c, next;
    u16 pass;

    res.lost = 0;
    for (c = 2; c <= dv.max_clus; ++c) {
        if (map_get(c) != M_NONE) {
            map_set(c, M_USED);
        } else if ((next = dv_fat(c)) != 0 && next != DV_BAD) {
            map_set(c, M_HEAD);
            ++res.lost;
        }
    }
    if (res.lost == 0 || res.left[P_LOST] != 0 || ended()) return;
    for (c = 2; c <= dv.max_clus; ++c) {
        if (map_get(c) == M_NONE || map_get(c) == M_USED) continue;
        next = dv_fat(c);
        if (dv_valid(next) && next != c && map_get(next) == M_HEAD) map_set(next, M_NEXT);
    }
    if (lost_answer < 0) {
        sprintf(names, "%lu", res.lost);
        lost_answer = fix(P_LOST, names);
    }
    if (lost_answer == A_NO) return;
    if (lost_answer == A_FIX) {
        settle_dirs();
        if (again) return;
    }
    for (pass = M_HEAD; pass <= M_NEXT; ++pass)         /* what is left is a ring */
        for (c = 2; c <= dv.max_clus; ++c)
            if (map_get(c) == pass) settle_chain(c, 0);
}

/* ---- Damaged clusters ---- */

static u32 moved_from, moved_to;
static u8 moved;                        /* 1 = a file, 2 = a directory began there */

/* The entry that begins with the bad cluster gets the new one. */
static void move_first(const struct dv_pos *pos)
{
    struct dv_entry *e = dv_dir_entry(pos);

    if (dv_first(e) != moved_from) return;
    dv_set_first(e, moved_to);
    dv_dir_changed();
    moved = e->attr & DA_DIR ? 2 : 1;
}

/* A directory that begins in another cluster: its own . entry and the ..
 * entries of the directories in it. */
static void move_dots(u32 dir)
{
    struct dv_pos pos, dot;
    struct dv_entry *e;
    u32 first;

    if (!dv_dir_first(&pos, dir)) return;
    do {
        e = dv_dir_entry(&pos);
        if (e->name[0] == '\0') return;
        if ((u8)e->name[0] == DV_DELETED || (e->attr & (DA_DIR | DA_LABEL)) != DA_DIR) continue;
        first = dv_first(e);
        if (e->name[0] == '.') {
            if (first != moved_from) continue;
            dv_set_first(e, dir);
        } else if (parent_of(first) == moved_from && dv_dir_first(&dot, first) && dv_dir_next(&dot)) {
            dv_set_first(dv_dir_entry(&dot), dir);
        } else {
            continue;
        }
        dv_dir_changed();
    } while (dv_dir_next(&pos));
}

/* The data of the bad cluster C goes to a free one, which takes its place.
 * FILL is for the sectors that cannot be read. */
static int replace_cluster(u32 c, u8 fill)
{
    u32 n, next = dv_fat(c);
    u16 i;

    moved_from = c;
    moved_to = find_free();
    if (next == 0) {
        dv_fat_set(c, DV_BAD);
        return 1;
    }
    if (moved_to == 0 || next == DV_BAD || c == dv.root_clus) return 0;
    for (i = 0; i < dv.cluster_secs; ++i) {
        if (dv_read(dv_sector(c) + i, 1, (void __far *)buf) != 0) memset(buf, fill, dv.sector_size);
        dv_error = 0;
        dv_write(dv_sector(moved_to) + i, 1, (void __far *)buf);
        if (dv_error != 0) return 0;
    }
    for (n = 2; n <= dv.max_clus && dv_fat(n) != c; ++n) {}
    if (n <= dv.max_clus) {
        dv_fat_set(n, moved_to);
    } else {
        moved = 0;
        walk(0, move_first);
        if (!moved) return 0;
        if (moved == 2) move_dots(moved_to);
    }
    dv_fat_set(moved_to, next);
    dv_fat_set(c, DV_BAD);
    map_set(moved_to, M_USED);
    return 1;
}

/* Asks for cluster C and replaces it. */
static int fix_cluster(u32 c, u8 fill)
{
    char number[12];

    dv_error = 0;
    sprintf(number, "%lu", c);
    if (fix(P_SECTOR, number) == A_NO) return 0;
    if (replace_cluster(c, fill)) return 1;
    --res.fixed[P_SECTOR];
    ++res.left[P_SECTOR];
    ui_note("The cluster could not be replaced.");
    return 0;
}

/* ---- The whole check ---- */

/* Everything goes to the disk.  The free clusters are counted anew for DOS and
 * to check FSInfo, if that is wanted. */
static void finish(int fsinfo)
{
    u32 c, free = 0, first = 0;
    u16 i, fixed = 0;

    for (c = dv.max_clus; c >= 2; --c)
        if (dv_fat(c) == 0) {
            ++free;
            first = c;
        }
    if (dv_error != 0) free = first = DV_UNKNOWN;
    else if (fsinfo) check_fsinfo(free, first ? first : 2UL);
    for (i = 0; i < P_COUNT; ++i) fixed |= res.fixed[i];
    if (fixed) dv_sync(free, first ? first : 2UL);
}

static int structure_left(void)
{
    return res.left[P_REMOVE] | res.left[P_SIZE] | res.left[P_CHAIN] | res.left[P_DOTS] | res.left[P_MEDIA];
}

void check_drive(void)
{
    memset(&res, 0, sizeof res);
    free_memory(map_seg);               /* of the drive before */
    map_seg = get_memory(map_paras());
    if (map_seg == 0) {
        res.no_memory = 1;
        return;
    }
    sprintf(path, "%c:\\", dv.drive + 'A' - 1);
    lost_answer = -1;
    next_free = 1;
    ui_phase(PH_MEDIA);
    if (!check_boot()) {
        res.unknown = res.left[P_BOOT] == 0 && !res.restart;
        return;
    }
    check_media();
    if (!ended()) check_fats();
    if (!ended())
        do {
            again = 0;
            check_dirs();
            /* A directory that cannot be read: what is left of it, as if the rest were deleted. */
            if (res.failed && dv_error_sec >= dv.data_start) {
                res.failed = 0;
                again = fix_cluster((dv_error_sec - dv.data_start) / dv.cluster_secs + 2, DV_DELETED);
                if (again) continue;
                res.failed = 1;
            }
            if (ended() || structure_left()) {
                ui_phase_skip(PH_FILES);
                break;
            }
            ui_phase(PH_FILES);
            check_cross();
            if (!ended() && !again) check_lost();
        } while (again && !ended());
    finish(res.left[P_BOOT] == 0);       /* else nobody knows where it is */
}

/* ---- Surface scan ---- */

/* Reads every sector of the drive, MAX at a time, one by one near a bad one. */
static void read_surface(void __far *big, u16 max)
{
    u32 sec = 0, end = dv_sector(dv.max_clus + 1), careful = 0, c;
    u16 n;

    while (sec < end && !ended()) {
        ui_percent(sec, end);
        n = sec < careful ? 1 : end - sec < max ? (u16)(end - sec) : max;
        if (dv_read(sec, n, big) == 0) {
            sec += n;
            continue;
        }
        if (n == 1 && sec < dv.data_start) {
            res.failed = 1;             /* the system area cannot move */
            return;
        }
        dv_error = 0;
        if (n > 1) {
            careful = sec + n;
            continue;
        }
        c = (sec - dv.data_start) / dv.cluster_secs + 2;
        if (dv_fat(c) != DV_BAD) fix_cluster(c, 0);
        dv_error = 0;
        sec = dv_sector(c + 1);
    }
}

void check_surface(void)
{
    u16 max, seg = 0;

    ui_phase(PH_SURFACE);
    for (max = 32768U / dv.sector_size; max > 1; max >>= 1)
        if ((seg = get_memory((u32)max * dv.sector_size >> 4)) != 0) break;
    read_surface(seg != 0 ? MK_FP(seg, 0) : (void __far *)buf, max);
    free_memory(seg);
    if (res.fixed[P_SECTOR] != 0) finish(0);
}
