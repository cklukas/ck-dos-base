/* Copyright (c) 2026 C. Klukas. All rights reserved.
 * SPDX-License-Identifier: MIT
 *
 * SCANDISK.H -- the parts of SCANDISK.EXE: SCNCHECK.C finds and repairs,
 * SCNUI.C asks and reports, SCANDISK.C runs one drive after the other.
 */
#ifndef SCANDISK_H
#define SCANDISK_H

#include "../DISKVOL/DISKVOL.H"

enum problem {
    P_MEDIA, P_BOOT, P_FATS, P_REMOVE, P_SIZE, P_CHAIN, P_DOTS, P_LFN,
    P_CROSS, P_LOST, P_FSINFO, P_SECTOR, P_COUNT
};

enum phase { PH_MEDIA, PH_FAT, PH_DIR, PH_FILES, PH_SURFACE, PH_COUNT };

enum answer { A_NO, A_FIX, A_DELETE };

/* What the command line asked for. */
struct options {
    u8 checkonly, autofix, nosave, nosummary, surface, mono;
};
extern struct options opt;

/* What was found on the drive; saved and freed are lost clusters. */
struct result {
    u16 fixed[P_COUNT];
    u16 left[P_COUNT];
    u32 lost, saved, freed;
    u16 lost_dirs;
    u8 stopped;                         /* the user ended the check */
    u8 failed;                          /* a sector that it needs is unreadable */
    u8 deep;                            /* too many directories in one another */
    u8 no_memory;
    u8 restart;                         /* DOS must see the new boot sector */
    u8 unknown;                         /* its boot sector does not fit */
};
extern struct result res;

/* SCNCHECK.C */
void check_drive(void);
void check_surface(void);

/* SCNUI.C */
void ui_open(void);
void ui_close(void);
void ui_drive(void);
void ui_phase(int phase);
void ui_phase_skip(int phase);
void ui_where(const char *path);
void ui_percent(u32 done, u32 total);
int ui_stopped(void);
int ui_ask(int problem, const char *what);
void ui_note(const char *body);
void ui_log(const char *body);
int ui_yes(const char *title, const char *text);
int ui_summary(int more);
const char *ui_result(void);

#endif
