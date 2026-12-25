/* files.c - file search and command line helpers for ATTRIB, COMP and FC */

#include "files.h"

/* find: DOS call fn (4Eh find first, 4Fh find next) with *f as the DTA;
 * returns 0 or the DOS error code
 */
static unsigned find (fn, path, attr, f)
int fn;
char *path;
unsigned attr;
struct find_t *f;
{
    union REGS r;

    r.h.ah = 0x1A;			/* set the disk transfer address     */
    r.x.dx = (unsigned) f;
    intdos (&r, &r);
    r.h.ah = fn;
    r.x.cx = attr;
    r.x.dx = (unsigned) path;
    intdos (&r, &r);
    return r.x.cflag ? r.x.ax : 0;
}

unsigned _dos_findfirst (path, attr, f)
char *path;
unsigned attr;
struct find_t *f;
{
    return find (0x4E, path, attr, f);
}

unsigned _dos_findnext (f)
struct find_t *f;
{
    return find (0x4F, "", 0, f);
}

/* next_arg returns the next argument of the vector *av, or NULL at the end.
 * A switch starts a new argument also without a blank before it (T1.TXT/L),
 * and so does the character sep.  Quotation marks are left out.  The text is
 * valid until the next call.
 */
char *next_arg (av, sep)
char ***av;
char sep;
{
    static char arg[128];
    static char *rest = "";
    char *p;

    while (*rest == 0)
	if ((rest = *++*av) == NULL)
	    return NULL;
    p = arg;
    do {
	if (*rest != '"' && *rest != sep)
	    *p++ = *rest;
	rest++;
    } while (*rest && *rest != '/' && *rest != sep);
    *p = 0;
    return arg;
}

/* base_name returns the part of a path after the drive and the directories */
char *base_name (path)
char *path;
{
    char *p;

    for (p = path; *p; p++)
	if (*p == '\\' || *p == ':')
	    path = p + 1;
    return path;
}

/* match_name copies the path pattern to dst; wildcards in its last part take
 * the characters of the file name
 */
void match_name (dst, pattern, name)
char *dst, *pattern, *name;
{
    char *p;

    strcpy (dst, pattern);
    if (strpbrk (pattern, "*?") == NULL)
	return;
    dst += (p = base_name (pattern)) - pattern;
    for (; *p; p++)
	if (*p == '*')			/* a last * takes the extension too  */
	    while (*name && (*name != '.' || p[1] == 0))
		*dst++ = *name++;
	else if (*p == '.') {
	    while (*name && *name++ != '.')
		;
	    *dst++ = '.';
	    }
	else {
	    if (*p != '?')
		*dst++ = *p;
	    else if (*name && *name != '.')
		*dst++ = *name;
	    if (*name && *name != '.')
		name++;
	    }
    if (dst[-1] == '.')			/* no extension: no dot		     */
	dst--;
    *dst = 0;
}

/* digits returns TRUE if s is a number */
int digits (s)
char *s;
{
    do
	if (*s < '0' || *s > '9')
	    return FALSE;
    while (*++s);
    return TRUE;
}
