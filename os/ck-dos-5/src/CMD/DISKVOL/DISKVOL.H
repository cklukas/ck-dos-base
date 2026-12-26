/* Copyright (c) 2026 C. Klukas. All rights reserved.
 * SPDX-License-Identifier: MIT
 *
 * DISKVOL.H -- one FAT12, FAT16 or FAT32 volume below the file system, for
 * the programs that repair it (UNDELETE, UNFORMAT, SCANDISK).  Sectors go
 * through INT 21h AX=7305h; FAT and directory sectors are written when the
 * window that holds them moves or at dv_flush.
 */
#ifndef DISKVOL_H
#define DISKVOL_H

typedef unsigned char u8;
typedef unsigned int u16;
typedef unsigned long u32;

#define DV_MAX_SECTOR 1024U
#define DV_EOC        0x0FFFFFFFUL      /* any end-of-chain mark */
#define DV_BAD        0x0FFFFFF7UL
#define DV_UNKNOWN    0xFFFFFFFFUL      /* dv_sync: a count that DOS must make */
#define DV_PATH       260U

#define DA_RDONLY  0x01U
#define DA_HIDDEN  0x02U
#define DA_SYSTEM  0x04U
#define DA_LABEL   0x08U
#define DA_DIR     0x10U
#define DA_ARCHIVE 0x20U
#define DA_LFN     0x0FU
#define DV_DELETED 0xE5U

struct dv_entry {
    char name[11];
    u8 attr;
    u8 lfn_type;
    u8 lfn_sum;
    u8 reserved[6];
    u16 clus_hi;
    u16 time;
    u16 date;
    u16 clus_lo;
    u32 size;
};

struct dv_volume {
    u16 drive;                          /* 1 = A: */
    u16 fat_type;                       /* 12, 16 or 32 */
    u16 sector_size;
    u16 cluster_secs;
    u32 cluster_size;
    u16 fats;
    u16 fat_used;                       /* the copy that is read */
    u16 fat_mirrored;                   /* the other copies are kept equal */
    u16 fat_start;
    u32 fat_secs;
    u16 root_start;                     /* FAT12/16: the fixed root directory */
    u16 root_secs;
    u32 root_clus;                      /* FAT32: its first cluster, else 0 */
    u32 data_start;
    u32 max_clus;
    u16 fsinfo;                         /* FAT32 sectors, 0 = none */
    u16 boot_copy;
    u8 media;
};

/* A position in a directory; dir is its first cluster, 0 = the root. */
struct dv_pos {
    u32 clus;                           /* 0 in a fixed root */
    u32 sec;
    u16 left;                           /* sectors after this one, in it */
    u16 off;
    u32 steps;                          /* clusters passed, ends a loop */
};

extern struct dv_volume dv;
extern u16 dv_error;                    /* sectors that could not be read or written */
extern u32 dv_error_sec;

int dv_is_local(u16 drive);
int dv_is_fixed(u16 drive);
int dv_open(u16 drive);                 /* 0, or a DOS error */
void dv_reload(void);                   /* DOS may have written: read everything again */
void dv_flush(void);
void dv_sync(u32 free, u32 next);       /* flush, and DOS does not go on with old sectors */
void dv_set_dpb(u16 func, u32 a, u32 b);        /* FAT32: INT 21h AX=7304h */
int dv_windows(void);
int dv_read(u32 sec, u16 count, void __far *buf);
int dv_write(u32 sec, u16 count, const void __far *buf);

u32 dv_fat_raw(u32 clus);
u32 dv_fat(u32 clus);                   /* DV_EOC and DV_BAD for every FAT type */
void dv_fat_set(u32 clus, u32 value);
int dv_valid(u32 clus);
u32 dv_sector(u32 clus);

int dv_dir_first(struct dv_pos *pos, u32 dir);
int dv_dir_next(struct dv_pos *pos);
struct dv_entry *dv_dir_entry(const struct dv_pos *pos);
void dv_dir_changed(void);

u32 dv_first(const struct dv_entry *e);
void dv_set_first(struct dv_entry *e, u32 clus);
int dv_is_lfn(const struct dv_entry *e);
u8 dv_lfn_sum(const char *name);
int dv_is_free(const struct dv_entry *e);
int dv_name_char(u8 c);
void dv_name(const struct dv_entry *e, char *out);
void dv_now(u16 *date, u16 *time);
int dv_find(const char *path, struct dv_pos *pos);
int dv_find_dir(const char *path, u32 *dir);
int dv_match(const char *pattern, const char *name);
void dv_pattern(const char *spec, char *pattern);
int dv_canonical(const char *arg, char *out);
void help_switch(void);                 /* INC/HELPSW.ASM */
int dv_next_arg(char *arg);
char dv_key(void);
void dv_print(const char *text);
int dv_fail(const char *text);           /* 0 */

#endif
