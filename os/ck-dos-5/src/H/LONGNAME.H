/* Copyright (c) 2026 C. Klukas. All rights reserved.
 * SPDX-License-Identifier: MIT
 *
 * Names on the command line and on disk, long ones where CKLFN is loaded
 * (INC\LONGNAME.C).
 */

#define PATH_SIZE   660         /* a path and a long name behind it */

#define A_RDONLY    0x01
#define A_HIDDEN    0x02
#define A_SYSTEM    0x04
#define A_SUBDIR    0x10
#define A_DEVICE    0x40
#define A_ANY       (A_HIDDEN | A_SYSTEM | A_SUBDIR)

#define SHORT_NAME  1           /* name_on_disk */
#define LONG_NAME   2

struct search {
    unsigned char attr;         /* the entry found */
    char *name;                 /*   its long name, or its 8.3 name */
    char *short_name;           /*   its 8.3 name */
    unsigned handle;            /* of a search for long names, or 0 */
    int no_dot;                 /* wildcards without an extension */
    char data[318];             /* what INT 21h AX=714Eh returns, or a DTA */
};

extern union REGS dos;          /* the registers after the last call */

int dos_call(unsigned ax, unsigned bx, unsigned cx, unsigned dx, char *si, char *di);
int dos_name(unsigned ax, unsigned bx, unsigned cx, unsigned dx, char *si, char *di);
int dos_path(unsigned ax, char *path);
int get_attr(char *path);
int set_attr(char *path, int attr);
int rename_file(char *from, char *to);
int full_path(char *out, char *path);
void name_on_disk(char *path, int kind);
char *short_path(char *path);
void physical_path(char *out, char *path);
char *base_name(char *path);
int is_dots(char *name);
int has_wildcard(char *name);
int match_name(char *to, char *pattern, char *name, char *from);
int find_short(char *dta, unsigned ax, char *pattern, int attr);
int find_first(struct search *s, char *pattern, int attr);
int find_next(struct search *s);
void find_close(struct search *s);
char *shown(char *path);

char *command_tail(void);
int next_word(char **text, char *ends, char *word);
int next_switch(char **text, char *word);
int digits(char *text);
void say(int handle, char *text);
int fail(char *message, char *name);
int ask(char *choices);
