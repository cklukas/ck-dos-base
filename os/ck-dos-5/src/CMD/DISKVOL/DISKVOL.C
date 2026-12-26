/* Copyright (c) 2026 C. Klukas. All rights reserved.
 * SPDX-License-Identifier: MIT
 *
 * DISKVOL.C -- sectors, FAT entries and directories of one volume.
 */
#include "DISKVOL.H"

#include <conio.h>
#include <ctype.h>
#include <dos.h>
#include <io.h>
#include <string.h>

/* A multiple of three sectors, so that no FAT12 entry crosses its end. */
#define FAT_WINDOW 3072U

struct dv_volume dv;
u16 dv_error;
u32 dv_error_sec;

static u8 fat_buf[FAT_WINDOW];
static u32 fat_at;                      /* the window's first byte in the FAT ... */
static u32 fat_sec;                     /* ... and sector */
static u16 fat_count;                   /* its sectors, 0 = nothing read */
static u8 fat_dirty;
static u8 dir_buf[DV_MAX_SECTOR];
static u32 dir_sec;                     /* 0 = nothing read */
static u8 dir_dirty;

struct disk_io {
    u32 sec;
    u16 count;
    void __far *buf;
};

static int disk_io(u16 write, u32 sec, u16 count, void __far *buf)
{
    struct disk_io packet;
    union REGS r;

    packet.sec = sec;
    packet.count = count;
    packet.buf = buf;
    r.x.ax = 0x7305U;
    r.x.cx = 0xFFFFU;
    r.x.dx = dv.drive;
    r.x.bx = (u16)&packet;
    r.x.si = write;
    intdos(&r, &r);
    if (r.x.cflag == 0) return 0;
    ++dv_error;
    dv_error_sec = sec;
    return 1;
}

int dv_read(u32 sec, u16 count, void __far *buf)
{
    return disk_io(0, sec, count, buf);
}

static void set_vector(u8 number, const u8 *handler)
{
    union REGS r;

    r.h.ah = 0x25;
    r.h.al = number;
    r.x.dx = (u16)handler;
    intdos(&r, &r);
}

/* Ctrl-C ends the program up to its first write; what is begun is completed. */
int dv_write(u32 sec, u16 count, const void __far *buf)
{
    static const u8 ignore_int23[] = { 0xCF };          /* IRET */

    set_vector(0x23, ignore_int23);
    return disk_io(1, sec, count, (void __far *)buf);
}

/* A critical error ends the call with an error code, without a question. */
static const u8 fail_int24[] = { 0xB0, 0x03, 0xCF };  /* MOV AL,3 / IRET */

/* A drive with a FAT of its own: no network, no SUBST (INT 21h AX=4409h). */
int dv_is_local(u16 drive)
{
    union REGS r;

    r.x.ax = 0x4409U;
    r.x.bx = drive;
    r.x.dx = 0;
    intdos(&r, &r);
    return r.x.cflag == 0 && (r.x.dx & 0x9000U) == 0;
}

/* INT 21h AX=4408h: 1 if the medium stays in the drive, 0 if it can be changed,
 * -1 if the driver does not tell. */
int dv_is_fixed(u16 drive)
{
    union REGS r;

    r.x.ax = 0x4408U;
    r.x.bx = drive;
    intdos(&r, &r);
    return r.x.cflag != 0 ? -1 : r.x.ax;
}

/* The drive's parameters as DOS has them (INT 21h AX=7302h). */
int dv_open(u16 drive)
{
    u8 dpb[64];
    union REGS r;
    struct SREGS s;

    memset(&dv, 0, sizeof dv);
    if (!dv_is_local(drive)) return 15;
    set_vector(0x24, fail_int24);
    segread(&s);
    s.es = s.ds;
    r.x.ax = 0x7302U;
    r.x.cx = 63;
    r.x.dx = drive;
    r.x.di = (u16)dpb;
    r.x.si = 0;
    intdosx(&r, &r, &s);
    if (r.x.cflag != 0) return r.x.ax ? r.x.ax : 15;
#define P8(at)  dpb[2 + (at)]
#define P16(at) (*(u16 *)&dpb[2 + (at)])
#define P32(at) (*(u32 *)&dpb[2 + (at)])
    dv.drive = drive;
    dv.sector_size = P16(2);
    dv.cluster_secs = (u16)P8(4) + 1U;
    dv.cluster_size = (u32)dv.cluster_secs * dv.sector_size;
    dv.fat_start = P16(6);
    dv.fats = P8(8);
    dv.fat_mirrored = 1;
    dv.media = P8(23);
    if (dv.sector_size > DV_MAX_SECTOR || dv.fats == 0) return 15;
    if (P16(15) == 0) {
        dv.fat_type = 32;
        if (P16(35) & 0x80U) {
            dv.fat_mirrored = 0;
            dv.fat_used = P16(35) & 0x0FU;
        }
        if (P16(37) != 0xFFFFU) dv.fsinfo = P16(37);
        if (P16(39) != 0xFFFFU) dv.boot_copy = P16(39);
        dv.data_start = P32(41);
        dv.max_clus = P32(45);
        dv.fat_secs = P32(49);
        dv.root_clus = P32(53);
    } else {
        dv.data_start = P16(11);
        dv.max_clus = P16(13);
        dv.fat_type = dv.max_clus < 4086UL ? 12 : 16;
        dv.fat_secs = P16(15);
        dv.root_start = P16(17);
        dv.root_secs = (u16)(dv.data_start - dv.root_start);
    }
    dv_reload();
    return 0;
}

/* DOS writes what it holds, with the directory entries of open files (INT 21h
 * AX=5D01h), and forgets it (AH=0Dh). */
static void dos_flush(void)
{
    static u16 params[11];              /* of this machine and process */
    union REGS r;

    r.x.ax = 0x5D01U;
    r.x.dx = (u16)params;
    intdos(&r, &r);
    r.h.ah = 0x0D;
    intdos(&r, &r);
}

void dv_reload(void)
{
    dos_flush();
    dv_error = 0;
    fat_count = 0;
    dir_sec = 0;
    fat_dirty = dir_dirty = 0;
}

static void fat_flush(void)
{
    u16 copy;

    if (!fat_dirty || fat_count == 0) return;
    fat_dirty = 0;
    for (copy = 0; copy < dv.fats; ++copy)
        if (dv.fat_mirrored || copy == dv.fat_used)
            dv_write(dv.fat_start + copy * dv.fat_secs + fat_sec, fat_count, (void __far *)fat_buf);
}

/* The entry of CLUS in the window; if that cannot be read, dv_error tells and
 * the entry is an end-of-chain mark. */
static u8 *fat_entry(u32 clus)
{
    u32 at = dv.fat_type == 12 ? clus + (clus >> 1) : dv.fat_type == 16 ? clus << 1 : clus << 2;

    if (fat_count == 0 || at < fat_at || at - fat_at >= FAT_WINDOW) {
        fat_flush();
        fat_at = at / FAT_WINDOW * FAT_WINDOW;
        fat_sec = fat_at / dv.sector_size;
        fat_count = FAT_WINDOW / dv.sector_size;
        if (dv.fat_secs - fat_sec < fat_count) fat_count = (u16)(dv.fat_secs - fat_sec);
        if (dv_read(dv.fat_start + dv.fat_used * dv.fat_secs + fat_sec, fat_count, (void __far *)fat_buf) != 0) {
            memset(fat_buf, 0xFF, sizeof fat_buf);
            fat_count = 0;              /* never written */
        }
    }
    return fat_buf + (u16)(at - fat_at);
}

u32 dv_fat_raw(u32 clus)
{
    u8 *p = fat_entry(clus);

    if (dv.fat_type == 32) return *(u32 *)p & 0x0FFFFFFFUL;
    if (dv.fat_type == 16) return *(u16 *)p;
    return clus & 1 ? *(u16 *)p >> 4 : *(u16 *)p & 0x0FFFU;
}

u32 dv_fat(u32 clus)
{
    u32 v = dv_fat_raw(clus);
    u32 eoc = dv.fat_type == 32 ? 0x0FFFFFF8UL : dv.fat_type == 16 ? 0xFFF8UL : 0xFF8UL;

    return v >= eoc ? DV_EOC : v == eoc - 1 ? DV_BAD : v;
}

void dv_fat_set(u32 clus, u32 value)
{
    u8 *p = fat_entry(clus);

    if (value == DV_EOC) value = 0x0FFFFFF8UL;
    if (dv.fat_type == 32)
        *(u32 *)p = (*(u32 *)p & 0xF0000000UL) | value;
    else if (dv.fat_type == 16)
        *(u16 *)p = (u16)value;
    else if (clus & 1)
        *(u16 *)p = (*(u16 *)p & 0x000FU) | (u16)value << 4;
    else
        *(u16 *)p = (*(u16 *)p & 0xF000U) | ((u16)value & 0x0FFFU);
    fat_dirty = 1;
}

int dv_valid(u32 clus)
{
    return clus >= 2 && clus <= dv.max_clus;
}

u32 dv_sector(u32 clus)
{
    return dv.data_start + (clus - 2) * dv.cluster_secs;
}

/* An entry never refers to clusters that the FAT on the disk has as free. */
static void dir_flush(void)
{
    if (dir_dirty && dir_sec != 0) {
        fat_flush();
        dv_write(dir_sec, 1, (void __far *)dir_buf);
    }
    dir_dirty = 0;
}

void dv_flush(void)
{
    fat_flush();
    dir_flush();
}

/* What DOS knows of a FAT32 drive: INT 21h AX=7304h. */
void dv_set_dpb(u16 func, u32 a, u32 b)
{
    struct {
        u16 size, level;
        u32 func, a, b, more[2];
    } set;
    union REGS r;
    struct SREGS s;

    segread(&s);
    s.es = s.ds;
    set.size = sizeof set;
    set.level = 0;
    set.func = func;
    set.a = a;
    set.b = b;
    r.x.ax = 0x7304U;
    r.x.cx = sizeof set;
    r.x.dx = dv.drive;
    r.x.di = (u16)&set;
    intdosx(&r, &r, &s);
    dos_flush();
}

/* Function 0 takes the free count and the next free cluster.  Function 2, a
 * changed medium, would cost the files that are open there. */
void dv_sync(u32 free, u32 next)
{
    dv_flush();
    dos_flush();
    if (dv.fat_type == 32) dv_set_dpb(0, free, next);
}

/* Windows keeps its own idea of the disk: nothing may write below it. */
int dv_windows(void)
{
    union REGS r;

    r.x.ax = 0x1600U;
    int86(0x2F, &r, &r);
    return (r.h.al & 0x7FU) != 0;
}

static void dir_cluster(struct dv_pos *pos, u32 clus)
{
    pos->clus = clus;
    pos->sec = dv_sector(clus);
    pos->left = dv.cluster_secs - 1;
    pos->off = 0;
}

int dv_dir_first(struct dv_pos *pos, u32 dir)
{
    pos->steps = 0;
    if (dir == 0) dir = dv.root_clus;
    if (dir == 0) {
        pos->clus = 0;
        pos->sec = dv.root_start;
        pos->left = dv.root_secs - 1;
        pos->off = 0;
        return 1;
    }
    if (!dv_valid(dir)) return 0;
    dir_cluster(pos, dir);
    return 1;
}

int dv_dir_next(struct dv_pos *pos)
{
    u32 next;

    pos->off += sizeof(struct dv_entry);
    if (pos->off < dv.sector_size) return 1;
    if (pos->left != 0) {
        --pos->left;
        ++pos->sec;
        pos->off = 0;
        return 1;
    }
    pos->off -= sizeof(struct dv_entry);        /* stays on the last entry */
    if (pos->clus == 0) return 0;
    next = dv_fat(pos->clus);
    if (!dv_valid(next) || ++pos->steps > dv.max_clus) return 0;
    dir_cluster(pos, next);
    return 1;
}

/* The entry at POS, good until another directory sector is asked for.
 * A sector that cannot be read ends the directory. */
struct dv_entry *dv_dir_entry(const struct dv_pos *pos)
{
    if (pos->sec != dir_sec) {
        dir_flush();
        dir_sec = pos->sec;
        if (dv_read(dir_sec, 1, (void __far *)dir_buf) != 0) {
            memset(dir_buf, 0, sizeof dir_buf);
            dir_sec = 0;
        }
    }
    return (struct dv_entry *)(dir_buf + pos->off);
}

void dv_dir_changed(void)
{
    dir_dirty = 1;
}

u32 dv_first(const struct dv_entry *e)
{
    return dv.fat_type == 32 ? (u32)e->clus_hi << 16 | e->clus_lo : (u32)e->clus_lo;
}

void dv_set_first(struct dv_entry *e, u32 clus)
{
    e->clus_lo = (u16)clus;
    if (dv.fat_type == 32) e->clus_hi = (u16)(clus >> 16);
}

int dv_is_lfn(const struct dv_entry *e)
{
    return (e->attr & 0x3FU) == DA_LFN;
}

/* The checksum of the 8.3 name that its long-name entries carry. */
u8 dv_lfn_sum(const char *name)
{
    u8 sum = 0;
    int i;

    for (i = 0; i < 11; ++i)
        sum = (u8)((sum >> 1 | sum << 7) + (u8)name[i]);
    return sum;
}

int dv_is_free(const struct dv_entry *e)
{
    return e->name[0] == '\0' || (u8)e->name[0] == DV_DELETED;
}

/* C may be in an 8.3 name; a blank fills its end. */
int dv_name_char(u8 c)
{
    return c >= ' ' && c != 0x7F && strchr("\"*+,./:;<=>?[\\]|", c) == 0;
}

/* The COUNT characters at SRC as text; returns its end. */
static char *copy_text(char *out, const char *src, int count)
{
    while (count > 0 && src[count - 1] == ' ') --count;
    memcpy(out, src, count);
    out[count] = '\0';
    return out + count;
}

/* NAME.EXT */
void dv_name(const struct dv_entry *e, char *out)
{
    char *end = copy_text(out, e->name, 8);

    if (out[0] == 5) out[0] = (char)DV_DELETED;
    *end = '.';
    if (copy_text(end + 1, e->name + 8, 3) == end + 1) *end = '\0';
}

void dv_now(u16 *date, u16 *time)
{
    union REGS r;

    r.h.ah = 0x2A;
    intdos(&r, &r);
    *date = (r.x.cx - 1980U) << 9 | (u16)r.h.dh << 5 | r.h.dl;
    r.h.ah = 0x2C;
    intdos(&r, &r);
    *time = (u16)r.h.ch << 11 | (u16)r.h.cl << 5 | r.h.dh >> 1;
}

/* The entry of D:\DIR\NAME; there is none for the root. */
int dv_find(const char *path, struct dv_pos *pos)
{
    char part[14], name[14];
    struct dv_entry *e;
    u32 dir = 0;
    u16 n;

    path += 3;
    for (;;) {
        for (n = 0; *path != '\0' && *path != '\\'; ++path)
            if (n < sizeof part - 1) part[n++] = (char)toupper((u8)*path);
        part[n] = '\0';
        if (n == 0 || !dv_dir_first(pos, dir)) return 0;
        do {
            e = dv_dir_entry(pos);
            if (e->name[0] == '\0') return 0;
            if ((u8)e->name[0] == DV_DELETED || (e->attr & DA_LABEL)) continue;
            dv_name(e, name);
            if (strcmp(name, part) == 0) break;
            e = 0;
        } while (dv_dir_next(pos));
        if (e == 0 || (u8)e->name[0] == DV_DELETED || (e->attr & DA_LABEL)) return 0;
        if (*path++ == '\0') return 1;
        if (!(e->attr & DA_DIR)) return 0;
        dir = dv_first(e);
    }
}

int dv_find_dir(const char *path, u32 *dir)
{
    struct dv_pos pos;
    struct dv_entry *e;

    *dir = 0;
    if (path[3] == '\0') return 1;
    if (!dv_find(path, &pos)) return 0;
    e = dv_dir_entry(&pos);
    *dir = dv_first(e);
    return (e->attr & DA_DIR) != 0;
}

/* NAME.EXT with * and ? as the eleven characters of a directory entry. */
void dv_pattern(const char *spec, char *pattern)
{
    int i = 0, end = 8;

    memset(pattern, ' ', 11);
    for (; *spec != '\0'; ++spec) {
        if (*spec == '.') {
            i = 8;
            end = 11;
        } else if (*spec == '*') {
            while (i < end) pattern[i++] = '?';
        } else if (i < end) {
            pattern[i++] = (char)toupper((u8)*spec);
        }
    }
}

int dv_match(const char *pattern, const char *name)
{
    int i;

    for (i = 0; i < 11; ++i)
        if (pattern[i] != '?' && pattern[i] != name[i]) return 0;
    return 1;
}

/* ARG as D:\DIR\NAME in 8.3 names.  A long name needs the CKLFN driver, which
 * leaves the letter of a SUBST drive: INT 21h AH=60h resolves that.  It gets a
 * buffer of its own for the result: ASSIGN puts the drive letter back into the
 * name it was given. */
int dv_canonical(const char *arg, char *out)
{
    char name[128];
    union REGS r;
    struct SREGS s;

    segread(&s);
    s.es = s.ds;
    r.x.ax = 0x7160U;
    r.x.cx = 1;                         /* short names */
    r.x.si = (u16)arg;
    r.x.di = (u16)name;
    intdosx(&r, &r, &s);
    if (r.x.cflag == 0 && r.x.ax != 0x7100U) arg = name;
    r.h.ah = 0x60;
    r.x.si = (u16)arg;
    r.x.di = (u16)out;
    intdosx(&r, &r, &s);
    return r.x.cflag == 0 && out[1] == ':' && out[2] == '\\';
}

/* The next argument of the command line, a switch in capitals.  It ends at a
 * blank or switch outside quotes, which are dropped. */
int dv_next_arg(char *arg)
{
    static const u8 __far *tail;
    u16 n = 0, quoted = 0;

    if (tail == 0) {
        help_switch();
        tail = (const u8 __far *)MK_FP(_psp, 0x81);
    }
    while (*tail == ' ' || *tail == '\t' || *tail == ',') ++tail;
    while (*tail >= ' ' && (quoted || (*tail != ' ' && *tail != ',' && (*tail != '/' || n == 0)))) {
        if (*tail == '"') quoted = !quoted;
        else arg[n++] = (char)*tail;
        ++tail;
    }
    arg[n] = '\0';
    if (*arg == '/') strupr(arg);
    return n != 0;
}

/* A key in capitals; Esc for Ctrl-C and when NUL is the input, where no answer
 * will come. */
char dv_key(void)
{
    int c = getch();

    if (c == 3 || (c == 0 && getch() == 0)) return 27;
    return (char)toupper(c);
}

/* Text for standard output, each \n as a new line. */
void dv_print(const char *text)
{
    const char *end;

    for (;; text = end + 1) {
        for (end = text; *end != '\0' && *end != '\n'; ++end) {}
        if (end != text) write(1, text, (u16)(end - text));
        if (*end == '\0') return;
        write(1, "\r\n", 2);
    }
}

/* TEXT ends a program whose errorlevel is always 0, as in MS-DOS 6.22. */
int dv_fail(const char *text)
{
    dv_print(text);
    dv_print("\n");
    return 0;
}
