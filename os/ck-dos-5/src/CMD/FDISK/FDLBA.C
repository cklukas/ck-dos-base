/*
 * Copyright (c) 2026 C. Klukas
 * SPDX-License-Identifier: MIT
 *
 * FDLBA.C -- Clean-room BIOS EDD LBA, FAT32/LBA partition helpers,
 *            FDISK /STATUS, and FDISK /MBR for CK-DOS 5.0 FDISK.EXE.
 */

#include <dos.h>
#include <stdio.h>
#include <string.h>
#include <fdisk.h>
#include <subtype.h>
#include <extern.h>

struct edd_dap {
    unsigned char  size;
    unsigned char  reserved;
    unsigned short count;
    unsigned short buf_off;
    unsigned short buf_seg;
    unsigned long  lba_lo;
    unsigned long  lba_hi;
};

struct edd_params {
    unsigned short size;
    unsigned short flags;
    unsigned long  cyls;
    unsigned long  heads;
    unsigned long  spt;
    unsigned long  tot_sec_lo;
    unsigned long  tot_sec_hi;
    unsigned short bytes_per_sec;
};

static struct edd_dap    g_dap;
static struct edd_params g_eddp;
static unsigned char     g_secbuf[512];
static unsigned char     g_ebrbuf[512];

static unsigned long read_le32(p)
unsigned char *p;
{
    return ((unsigned long)p[0]) |
           (((unsigned long)p[1]) << 8) |
           (((unsigned long)p[2]) << 16) |
           (((unsigned long)p[3]) << 24);
}

int fdisk_is_dos_id(id)
unsigned char id;
{
    return (id == DOS12 || id == DOS16 || id == DOSNEW ||
            id == DOS16_LBA || id == FAT32_CHS || id == FAT32_LBA);
}

int fdisk_is_ext_id(id)
unsigned char id;
{
    return (id == EXTENDED || id == EXTENDED_LBA);
}

int fdisk_edd_present(drive)
unsigned char drive;
{
    union REGS r;
    struct SREGS sr;
    segread(&sr);
    r.h.ah = 0x41;
    r.x.bx = 0x55AA;
    r.h.dl = (unsigned char)(0x80 + drive);
    int86x(0x13, &r, &r, &sr);
    if ((r.x.cflag & 1) == 0 && r.x.bx == 0xAA55 && (r.x.cx & 1) != 0)
        return 1;
    return 0;
}

int fdisk_edd_get_sectors(drive, tot_sec_out)
unsigned char drive;
unsigned long *tot_sec_out;
{
    union REGS r;
    struct SREGS sr;
    char far *fp;
    if (!fdisk_edd_present(drive))
        return 0;
    memset(&g_eddp, 0, sizeof(g_eddp));
    g_eddp.size = 26;
    fp = (char far *)&g_eddp;
    segread(&sr);
    r.h.ah = 0x48;
    r.h.dl = (unsigned char)(0x80 + drive);
    r.x.si = FP_OFF(fp);
    sr.ds  = FP_SEG(fp);
    int86x(0x13, &r, &r, &sr);
    if ((r.x.cflag & 1) != 0)
        return 0;
    if (g_eddp.tot_sec_hi != 0UL) {
        *tot_sec_out = 0xFFFFFFFFUL;
        return 1;
    }
    if (g_eddp.tot_sec_lo == 0UL)
        return 0;
    *tot_sec_out = g_eddp.tot_sec_lo;
    return 1;
}

int fdisk_lba_rw(drive, lba, func, buf)
unsigned char drive;
unsigned long lba;
unsigned char func;
unsigned char far *buf;
{
    union REGS r;
    struct SREGS sr;
    char far *dp;
    int tries;

    if (!fdisk_edd_present(drive))
        return 0;

    for (tries = 0; tries < 3; tries++) {
        g_dap.size     = 16;
        g_dap.reserved = 0;
        g_dap.count    = 1;
        g_dap.buf_off  = FP_OFF(buf);
        g_dap.buf_seg  = FP_SEG(buf);
        g_dap.lba_lo   = lba;
        g_dap.lba_hi   = 0UL;

        dp = (char far *)&g_dap;
        segread(&sr);
        r.h.ah = func;
        r.h.al = 0;
        r.h.dl = (unsigned char)(0x80 + drive);
        r.x.si = FP_OFF(dp);
        sr.ds  = FP_SEG(dp);
        int86x(0x13, &r, &r, &sr);
        if ((r.x.cflag & 1) == 0)
            return 1;
        /* Reset controller before retry */
        r.h.ah = 0;
        r.h.dl = (unsigned char)(0x80 + drive);
        int86x(0x13, &r, &r, &sr);
    }
    return 0;
}

static int read_sector_any(drive, lba, buf)
unsigned char drive;
unsigned long lba;
unsigned char *buf;
{
    union REGS r;
    struct SREGS sr;
    unsigned long spt, heads, tmp, cyl;
    unsigned char hd, sec;
    unsigned char far *fp = (unsigned char far *)buf;

    if (fdisk_lba_rw(drive, lba, 0x42, fp))
        return 1;

    /* CHS fallback via INT 13h AH=08h + AH=02h */
    segread(&sr);
    r.h.ah = 0x08;
    r.h.dl = (unsigned char)(0x80 + drive);
    int86x(0x13, &r, &r, &sr);
    if ((r.x.cflag & 1) != 0)
        return 0;
    spt   = (unsigned long)(r.h.cl & 0x3F);
    heads = (unsigned long)r.h.dh + 1UL;
    if (spt == 0UL || heads == 0UL)
        return 0;
    sec = (unsigned char)((lba % spt) + 1UL);
    tmp = lba / spt;
    hd  = (unsigned char)(tmp % heads);
    cyl = tmp / heads;
    if (cyl > 1023UL)
        return 0;

    r.h.ah = 0x02;
    r.h.al = 1;
    r.h.ch = (unsigned char)(cyl & 0xFF);
    r.h.cl = (unsigned char)((sec & 0x3F) | (((cyl >> 8) & 0x03) << 6));
    r.h.dh = hd;
    r.h.dl = (unsigned char)(0x80 + drive);
    r.x.bx = FP_OFF(fp);
    sr.es  = FP_SEG(fp);
    int86x(0x13, &r, &r, &sr);
    return ((r.x.cflag & 1) == 0) ? 1 : 0;
}

static char *fs_label_for_id(id)
unsigned char id;
{
    if (id == DOS12) return "FAT12";
    if (id == DOS16 || id == DOSNEW || id == DOS16_LBA) return "FAT16";
    if (id == FAT32_CHS || id == FAT32_LBA) return "FAT32";
    if (id == EXTENDED || id == EXTENDED_LBA) return "EXT DOS";
    return "NON-DOS";
}

/* The number of hard disks that the BIOS knows */
unsigned char fdisk_disk_count()
{
    union REGS r;
    struct SREGS sr;

    segread(&sr);
    r.h.ah = 0x08;
    r.h.dl = 0x80;
    int86x(0x13, &r, &r, &sr);
    return (r.x.cflag & 1) ? 0 : r.h.dl;
}

void fdisk_do_status()
{
    union REGS r;
    struct SREGS sr;
    unsigned char ndisks, d, p, id, pri_drv[4][4], log_next;
    unsigned long tot_sec, tot_mb, used_sec, free_mb, p_mb, p_rel, p_num;
    unsigned long ext_base, ebr_lba, log_num, pct;
    int hops;

    ndisks = fdisk_disk_count();
    if (ndisks == 0) {
        printf("No fixed disks present.\n");
        return;
    }
    if (ndisks > 4) ndisks = 4;

    /* Pass 1: Assign primary DOS partition drive letters across all disks first
       (matching MSINIT.ASM / DOS drive assignment order) */
    memset(pri_drv, 0, sizeof(pri_drv));
    log_next = 'C';
    for (d = 0; d < ndisks; d++) {
        if (!read_sector_any(d, 0UL, g_secbuf) ||
            g_secbuf[510] != 0x55 || g_secbuf[511] != 0xAA)
            continue;
        for (p = 0; p < 4; p++) {
            id = g_secbuf[0x1BE + p * 16 + 4];
            if (fdisk_is_dos_id(id)) {
                pri_drv[d][p] = log_next;
                if (log_next < 'Z') log_next++;
                break; /* DOS assigns primary letter to first DOS primary per disk */
            }
        }
    }

    printf("                             Fixed Disk Drive Status\n");
    printf("  Disk   Drv   Mbytes   Free   Usage   System\n");

    for (d = 0; d < ndisks; d++) {
        tot_sec = 0UL;
        if (!fdisk_edd_get_sectors(d, &tot_sec)) {
            segread(&sr);
            r.h.ah = 0x08;
            r.h.dl = (unsigned char)(0x80 + d);
            int86x(0x13, &r, &r, &sr);
            if ((r.x.cflag & 1) == 0) {
                unsigned long c = (unsigned long)((((unsigned)(r.h.cl & 0xC0)) << 2) | r.h.ch) + 1UL;
                unsigned long h = (unsigned long)r.h.dh + 1UL;
                unsigned long s = (unsigned long)(r.h.cl & 0x3F);
                tot_sec = c * h * s;
            }
        }
        tot_mb = (tot_sec + 1024UL) / 2048UL;

        used_sec = 0UL;
        if (!read_sector_any(d, 0UL, g_secbuf) ||
            g_secbuf[510] != 0x55 || g_secbuf[511] != 0xAA) {
            printf("%5u%15lu%8lu      0%%\n", (unsigned)(d + 1), tot_mb, tot_mb);
            continue;
        }

        for (p = 0; p < 4; p++) {
            id = g_secbuf[0x1BE + p * 16 + 4];
            if (id != 0)
                used_sec += read_le32(&g_secbuf[0x1BE + p * 16 + 12]);
        }
        if (used_sec > tot_sec) used_sec = tot_sec;
        free_mb = ((tot_sec - used_sec) + 1024UL) / 2048UL;
        pct = (tot_sec >= 100UL) ? (used_sec + tot_sec / 200UL) / (tot_sec / 100UL) : 0UL;
        if (pct > 100UL) pct = 100UL;

        printf("%5u%15lu%8lu%7lu%%\n",
               (unsigned)(d + 1), tot_mb, free_mb, pct);

        /* Print primary partitions */
        for (p = 0; p < 4; p++) {
            unsigned char *ent = &g_secbuf[0x1BE + p * 16];
            id = ent[4];
            if (id == 0) continue;
            p_num = read_le32(ent + 12);
            p_mb  = (p_num + 1024UL) / 2048UL;
            if (fdisk_is_dos_id(id)) {
                if (pri_drv[d][p] != 0) {
                    printf("          %c:%8lu                   %s (PRI%s)\n",
                           pri_drv[d][p], p_mb, fs_label_for_id(id),
                           (ent[0] == 0x80) ? ", Active" : "");
                } else {
                    printf("            %8lu                   %s (PRI%s)\n",
                           p_mb, fs_label_for_id(id),
                           (ent[0] == 0x80) ? ", Active" : "");
                }
            } else if (fdisk_is_ext_id(id)) {
                printf("            %8lu                   EXT DOS (0x%02X)\n",
                       p_mb, (unsigned)id);
            } else {
                printf("            %8lu                   NON-DOS (0x%02X)\n",
                       p_mb, (unsigned)id);
            }
        }

        /* Walk Extended partition EBR chain (05h / 0Fh) at full 32-bit LBA */
        for (p = 0; p < 4; p++) {
            unsigned char *ent = &g_secbuf[0x1BE + p * 16];
            id = ent[4];
            if (!fdisk_is_ext_id(id)) continue;
            ext_base = read_le32(ent + 8);
            ebr_lba  = ext_base;
            for (hops = 0; hops < 24 && ebr_lba != 0UL; hops++) {
                unsigned char *e0, *e1;
                if (!read_sector_any(d, ebr_lba, g_ebrbuf) ||
                    g_ebrbuf[510] != 0x55 || g_ebrbuf[511] != 0xAA)
                    break;
                e0 = &g_ebrbuf[0x1BE];
                e1 = &g_ebrbuf[0x1CE];
                if (e0[4] != 0) {
                    log_num = read_le32(e0 + 12);
                    p_mb = (log_num + 1024UL) / 2048UL;
                    if (fdisk_is_dos_id(e0[4])) {
                        printf("          %c:%8lu                   %s (LOG)\n",
                               log_next, p_mb, fs_label_for_id(e0[4]));
                        if (log_next < 'Z') log_next++;
                    } else {
                        printf("            %8lu                   NON-DOS (LOG 0x%02X)\n",
                               p_mb, (unsigned)e0[4]);
                    }
                }
                if (e1[4] != 0 && fdisk_is_ext_id(e1[4])) {
                    p_rel = read_le32(e1 + 8);
                    if (p_rel == 0UL) break;
                    ebr_lba = ext_base + p_rel;
                } else {
                    break;
                }
            }
        }
    }
    printf("\n    (1 MByte = 1048576 bytes)\n");
}

int fdisk_do_mbr(drive)
unsigned char drive;
{
    int i;
    union REGS r;
    struct SREGS sr;
    unsigned char far *fp = (unsigned char far *)g_secbuf;

    if (!read_sector_any(drive, 0UL, g_secbuf)) {
        printf("Error reading Master Boot Record.\n");
        return 1;
    }

    /* Replace MBR bootstrap code (000h..1BDh) preserving partition table */
    for (i = 0; i < 0x1BE; i++)
        g_secbuf[i] = master_boot_record[0][i];
    g_secbuf[510] = 0x55;
    g_secbuf[511] = 0xAA;

    if (fdisk_lba_rw(drive, 0UL, 0x43, fp)) {
        printf("Master Boot Record updated.\n");
        return 0;
    }

    /* CHS fallback write to C=0, H=0, S=1 */
    segread(&sr);
    r.h.ah = 0x03;
    r.h.al = 1;
    r.h.ch = 0;
    r.h.cl = 1;
    r.h.dh = 0;
    r.h.dl = (unsigned char)(0x80 + drive);
    r.x.bx = FP_OFF(fp);
    sr.es  = FP_SEG(fp);
    int86x(0x13, &r, &r, &sr);
    if ((r.x.cflag & 1) == 0) {
        printf("Master Boot Record updated.\n");
        return 0;
    }
    printf("Error writing Master Boot Record.\n");
    return 1;
}
