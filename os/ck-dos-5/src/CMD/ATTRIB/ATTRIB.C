/* attrib.c - show or change the attributes of files
 *
 *  ATTRIB [+R|-R] [+A|-A] [+S|-S] [+H|-H] [file] [/S]
 *
 *  The attributes may stand before or after the file name.  Without a name
 *  ATTRIB takes all files of the current directory.  A directory is shown or
 *  changed when it is named without wildcards and without /S.
 */

#include <ctype.h>
#include <stdlib.h>
#include "files.h"

#define CHANGEABLE (_A_RDONLY | _A_HIDDEN | _A_SYSTEM | _A_ARCH)
#define DEVICE	0x40			/* attribute DOS reports for a device */

char full[320];				/* full path of the current file     */
char *pattern;				/* last part of the file name given  */
int  set, clear;			/* attributes to set and to clear    */
char recurse;				/* /S given			     */
char found;				/* a file was found		     */
int  status = 0;			/* errorlevel			     */


complain (msg, name)
char *msg, *name;
{
    fprintf (stderr, "%s - %s\n", msg, name);
    status = 1;
}


/* fail prints a message and ends ATTRIB */
fail (msg, name)
char *msg, *name;
{
    complain (msg, name);
    exit (1);
}


/* bit returns the attribute for its letter, or 0 */
int bit (letter)
char letter;
{
    switch (letter) {
	case 'R':
	    return _A_RDONLY;
	case 'A':
	    return _A_ARCH;
	case 'S':
	    return _A_SYSTEM;
	case 'H':
	    return _A_HIDDEN;
	}
    return 0;
}


/* one shows or changes the attributes of the file in full.  A hidden or system
 * file is only changed when that attribute is named too.
 */
one (attr)
int attr;
{
    union REGS r;
    int guard;

    guard = attr & ~(set | clear);
    if (!(set | clear))
	printf ("  %c  %c%c%c     %s\n", attr & _A_ARCH ? 'A' : ' ',
		attr & _A_SYSTEM ? 'S' : ' ', attr & _A_HIDDEN ? 'H' : ' ',
		attr & _A_RDONLY ? 'R' : ' ', full);
    else if (guard & _A_HIDDEN)
	printf ("Not resetting hidden file %s\n", full);
    else if (guard & _A_SYSTEM)
	printf ("Not resetting system file %s\n", full);
    else {
	r.x.ax = 0x4301;
	r.x.cx = (attr | set) & ~clear & CHANGEABLE;
	r.x.dx = (unsigned) full;
	intdos (&r, &r);
	if (r.x.cflag)
	    complain ("Access denied", full);
	}
}


/* search handles the files of one directory, with /S after those of its
 * subdirectories.  Its path ends at end.  Returns the DOS error code of the
 * search for the pattern.
 */
unsigned search (end)
char *end;
{
    struct find_t f;
    unsigned err;
    int dirs;

    if (recurse) {
	strcpy (end, "*.*");
	for (err = _dos_findfirst (full, _A_SUBDIR | _A_HIDDEN | _A_SYSTEM, &f);
	     !err; err = _dos_findnext (&f))
	    if ((f.attrib & _A_SUBDIR) && f.name[0] != '.') {
		strcpy (end, f.name);
		strcat (end, "\\");
		search (end + strlen (end));
		}
	}
    dirs = !recurse && strpbrk (pattern, "*?") == NULL;
    strcpy (end, pattern);
    err = _dos_findfirst (full, _A_SUBDIR | _A_HIDDEN | _A_SYSTEM, &f);
    if (err)
	return err;
    do
	if (f.attrib != DEVICE && (dirs || !(f.attrib & _A_SUBDIR))) {
	    found = TRUE;
	    strcpy (end, f.name);
	    one (f.attrib);
	    }
    while (!_dos_findnext (&f));
    return 0;
}


/* expand puts the full path of name into full, up to the last part */
expand (name)
char *name;
{
    union REGS r;
    char *path;

    path = name[1] == ':' ? name + 2 : name;
    if (path != name)
	full[0] = name[0];
    else {
	r.h.ah = 0x19;			/* current drive		     */
	intdos (&r, &r);
	full[0] = r.h.al + 'A';
	}
    strcpy (full + 1, ":\\");
    r.h.ah = 0x47;			/* its current directory	     */
    r.h.dl = full[0] - 'A' + 1;
    r.x.si = (unsigned) (full + 3);
    intdos (&r, &r);
    if (r.x.cflag)
	fail ("Invalid drive specification", name);
    if (*path == '\\')
	full[2] = 0;
    else if (full[3])
	strcat (full, "\\");
    strcat (full, path);
    pattern = base_name (name);
}


main (c, v)
int c;
char **v;
{
    static char name[140];
    char *p, *last;
    int b;
    unsigned err;

    while ((p = next_arg (&v, ',')) != NULL)
	if (*p == '/')
	    switch (toupper (p[1])) {
		case 'S':
		    recurse = TRUE;
		    break;
		case '?':
		    printf ("Shows or changes the attributes of files.\n\n");
		    printf ("ATTRIB [+R|-R] [+A|-A] [+S|-S] [+H|-H] [[drive:][path]filename] [/S]\n\n");
		    printf ("  +, -  Sets or clears an attribute.\n");
		    printf ("  R     Read-only      A  Archive      S  System      H  Hidden\n");
		    printf ("  /S    Includes the files in all subdirectories.\n");
		    exit (0);
		default:
		    fail ("Invalid switch", p);
		}
	else if (*p == '+' || *p == '-') {
	    b = bit (toupper (p[1]));
	    if (b == 0 || p[2] || ((set | clear) & b))
		fail ("Parameter format not correct", p);
	    if (*p == '+')
		set |= b;
	    else
		clear |= b;
	    }
	else if (name[0] == 0)
	    strcpy (name, strupr (p));

    last = base_name (name);
    if (!strcmp (last, ".."))
	strcat (last, "\\*.*");
    else if (*last ? !strcmp (last, ".") : last == name || last[-1] == ':')
	strcpy (last, "*.*");
    expand (name);
    err = search (base_name (full));
    if (!found)
	fail (err == ERR_PATH ? "Path not found" : "File not found", name);
    return status;
}
