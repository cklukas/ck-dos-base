/* attrib.c - show or change the attributes of files
 *
 *  ATTRIB [+R|-R] [+A|-A] [+S|-S] [+H|-H] [file] [/S]
 *
 *  The attributes may stand before or after the file name.  Without a name
 *  ATTRIB takes all files of the current directory.  A directory is shown or
 *  changed when it is named without wildcards and without /S.  A name with
 *  blanks is given in quotation marks.  Files are found by their long names
 *  too, but the work is done with the 8.3 ones, which keeps paths short.
 *
 *  A comma may stand after an argument; one with nothing in front of it clears
 *  all attributes (ATTRIB ,FILE).  What follows a semicolon is ignored.
 */

#include <ctype.h>
#include <dos.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "longname.h"

#define TRUE	1
#define CHANGEABLE (_A_RDONLY | _A_HIDDEN | _A_SYSTEM | _A_ARCH)
#define ERR_PATH 3			/* DOS error: path not found	     */

char full[PATH_SIZE];			/* full path of the current file     */
char *pattern;				/* last part of the file name given  */
int  set, clear;			/* attributes to set and to clear    */
char recurse;				/* /S given			     */
char found;				/* a file was found		     */
int  status = 0;			/* errorlevel			     */

char NoFormat[] = "Parameter format not correct";


complain (msg, name)
char *msg, *name;
{
    fprintf (stderr, "%s - %s\n", msg, name);
    status = 1;
}


/* stop prints a message and ends ATTRIB */
stop (msg, name)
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
    static char path[PATH_SIZE];
    int guard;

    strcpy (path, full);
    name_on_disk (path, LONG_NAME);
    guard = attr & ~(set | clear);
    if (!(set | clear))
	printf ("  %c  %c%c%c     %s\n", attr & _A_ARCH ? 'A' : ' ',
		attr & _A_SYSTEM ? 'S' : ' ', attr & _A_HIDDEN ? 'H' : ' ',
		attr & _A_RDONLY ? 'R' : ' ', path);
    else if (guard & _A_HIDDEN)
	printf ("Not resetting hidden file %s\n", path);
    else if (guard & _A_SYSTEM)
	printf ("Not resetting system file %s\n", path);
    else if (dos_call (0x4301, 0, (attr | set) & ~clear & CHANGEABLE,
		       (unsigned) full, 0, 0))
	complain ("Access denied", path);
}


/* search handles the files of one directory, with /S after those of its
 * subdirectories.  Its path ends at end.  Returns the DOS error code of the
 * search for the pattern.
 */
unsigned search (end)
char *end;
{
    static struct search s;
    char dta[43];
    unsigned err;
    int dirs;

    if (recurse) {
	strcpy (end, "*.*");
	for (err = find_short (dta, 0x4E00, full, A_ANY); !err;
	     err = find_short (dta, 0x4F00, 0, 0))
	    if ((dta[0x15] & A_SUBDIR) && dta[0x1E] != '.') {
		strcpy (end, dta + 0x1E);
		strcat (end, "\\");
		search (end + strlen (end));
		}
	}
    dirs = !recurse && !has_wildcard (pattern);
    strcpy (end, pattern);
    if ((err = find_first (&s, full, A_ANY)) != 0)
	return err;
    do
	if (s.attr != A_DEVICE && (dirs || !(s.attr & A_SUBDIR))) {
	    found = TRUE;
	    strcpy (end, s.short_name);
	    one (s.attr);
	    }
    while (!find_next (&s));
    return 0;
}


/* expand puts the full path of name, with 8.3 names, into full up to the last
 * part; returns where that begins
 */
char *expand (name)
char *name;
{
    char *path, *end;

    path = name[1] == ':' ? name + 2 : name;
    if (path != name)
	full[0] = name[0];
    else {
	dos_call (0x1900, 0, 0, 0, 0, 0);	/* current drive	     */
	full[0] = dos.h.al + 'A';
	}
    strcpy (full + 1, ":\\");
    if (dos_call (0x4700, 0, 0, full[0] - 'A' + 1, full + 3, 0))
	stop ("Invalid drive specification", name);
    if (*path == '\\')
	full[2] = 0;
    else if (full[3])
	strcat (full, "\\");
    strcat (full, path);
    pattern = base_name (name);
    *base_name (full) = 0;
    name_on_disk (full, SHORT_NAME);
    end = full + strlen (full);
    if (end[-1] != '\\')
	strcpy (end++, "\\");
    return end;
}


/* attribute handles an argument like +R */
attribute (p)
char *p;
{
    int b;

    b = bit (toupper (p[1]));
    if (b == 0 || p[2] || ((set | clear) & b))
	stop (NoFormat, p);
    if (*p == '+')
	set |= b;
    else
	clear |= b;
}


main ()
{
    static char name[PATH_SIZE], word[128];
    char *text, *last;
    int names;
    unsigned err;

    names = 0;
    text = command_tail ();
    for (;;) {
	while (*text == ' ' || *text == '\t')
	    text++;
	if (*text == 0 || *text == ';')	/* the rest is a comment	     */
	    break;
	if (!next_word (&text, *text == '+' || *text == '-' ? "/," : "/,;", word)) {
	    /* nothing in front of a comma: clear all attributes */
	    if (set | clear)
		stop (NoFormat, "");
	    clear = CHANGEABLE;
	    }
	else if (*word == '/')
	    switch (toupper (word[1])) {
		case '?':
		    printf ("Shows or changes the attributes of files.\n\n");
		    printf ("ATTRIB [+R|-R] [+A|-A] [+S|-S] [+H|-H] [[drive:][path]filename] [/S]\n\n");
		    printf ("  +, -  Sets or clears an attribute.\n");
		    printf ("  R     Read-only      A  Archive      S  System      H  Hidden\n");
		    printf ("  /S    Includes the files in all subdirectories.\n");
		    exit (0);
		case 'S':
		    if (word[2] == 0) {
			recurse = TRUE;
			break;
			}
		default:
		    stop ("Invalid switch", word);
		}
	else if (names == 2)
	    stop ("Too many parameters", word);
	else if (*word == '+' || *word == '-')
	    attribute (word);
	else if (names++ == 0)		/* a second name is ignored	     */
	    strcpy (name, strupr (word));

	if (*text == ';')
	    text++;
	else {
	    while (*text == ' ' || *text == '\t')
		text++;
	    if (*text == ',')
		text++;
	    }
	}

    last = base_name (name);
    if (!strcmp (last, ".."))
	strcat (last, "\\*.*");
    else if (*last ? !strcmp (last, ".") : last == name || last[-1] == ':')
	strcpy (last, "*.*");
    err = search (expand (name));
    if (!found)
	stop (err == ERR_PATH ? "Path not found" : "File not found", name);
    return status;
}
