/* fc.c - file compare
 *
 *  FC compares two files, or sets of files, line by line or byte by byte.
 *
 *  The byte mode is simple: read both files and print the offsets where they
 *  differ, and the contents.
 *
 *  The line mode keeps a buffer of lines of each file.  Equal lines at the top
 *  of the buffers are dropped.  When a difference comes to the top, FC looks
 *  for the nearest place where cSync lines of both buffers agree again, prints
 *  the lines before it, drops them and goes on.  When there is no such place
 *  in the buffers, it prints what they hold and gives up.
 *
 *    /A      abbreviated output: only the first and the last line of a range
 *    /B      byte mode; the default for .EXE, .COM, .SYS, .OBJ, .LIB, .BIN
 *    /C      ignore the case of letters
 *    /L      line mode
 *    /LBn    number of lines in the buffers (100)
 *    /N      print line numbers
 *    /T      do not expand tabs to blanks
 *    /W      ignore blank lines; white space counts as one blank, and as
 *            nothing at both ends of a line
 *    /nnnn   number of lines that must agree after a difference (2)
 *
 *  The errorlevel is 1 for a command line error, else 0.
 */

#include <ctype.h>
#include <errno.h>
#include <stdlib.h>
#include <string.h>
#include "files.h"

#define MAXLINE 128

struct lineType {
    int  line;				/* line number			     */
    char text[MAXLINE];
};

struct side {				/* one of the two files		     */
    char *name;
    FILE *fh;
    struct lineType *buf;		/* lines read ahead		     */
    int count;				/* number of lines in buf	     */
    int line;				/* number of the last line read	     */
} one, two;

int cSync = 2;				/* lines required to synchronize     */
int cLine = 100;			/* number of lines in the buffers    */

char fAbbrev, fBinary, fNoCase, fLine, fNumb, fTabs, fIgnore;	/* switches  */

char *extBin[] = { ".EXE", ".OBJ", ".LIB", ".COM", ".BIN", ".SYS", NULL };

char NoDif[] = "FC: no differences encountered\n";


/* white space that /W ignores */
char *skip (p)
char *p;
{
    while (fIgnore && isspace (*p & 0xFF))
	p++;
    return p;
}


/* next returns the character at *pp and steps over it.  For /C it is in upper
 * case; for /W white space is one blank, or nothing at the end of the line.
 */
int next (pp)
char **pp;
{
    char *p;

    p = skip (*pp);
    if (p != *pp) {
	*pp = p;
	return *p ? ' ' : 0;
	}
    (*pp)++;
    return fNoCase ? toupper (*p & 0xFF) : *p;
}


/* differ compares two lines */
int differ (p1, p2)
char *p1, *p2;
{
    int c;

    p1 = skip (p1);
    p2 = skip (p2);
    do
	if ((c = next (&p1)) != next (&p2))
	    return TRUE;
    while (c);
    return FALSE;
}


/* getline reads a line without its CR and LF; returns FALSE at the end */
int getline (buf, fh)
char *buf;
FILE *fh;
{
    register int c;
    register char *p;

    p = buf;
    while (p < buf + MAXLINE - 1 && (c = getc (fh)) != '\n') {
	if (c == EOF) {
	    if (p == buf)
		return FALSE;
	    break;
	    }
	if (c == '\t' && !fTabs)
	    do
		*p++ = ' ';
	    while ((p - buf) % 8 && p < buf + MAXLINE - 1);
	else if (c != '\r')
	    *p++ = c;
	}
    *p = 0;
    return TRUE;
}


/* fill reads lines until the buffer is full or the file ends */
fill (s)
struct side *s;
{
    struct lineType *p;

    while (s->count < cLine && getline ((p = s->buf + s->count)->text, s->fh)) {
	p->line = ++s->line;
	if (!fIgnore || *skip (p->text))
	    s->count++;
	}
}


/* drop removes n lines from the top of the buffer */
drop (s, n)
struct side *s;
int n;
{
    s->count -= n;
    memmove (s->buf, s->buf + n, s->count * sizeof (struct lineType));
}


pline (p)
struct lineType *p;
{
    if (fNumb)
	printf ("%5d:  ", p->line);
    printf ("%s\n", p->text);
}


/* dump prints the first n lines of a file's buffer */
dump (s, n)
struct side *s;
int n;
{
    int i;

    printf ("***** %s\n", s->name);
    for (i = 0; i < n; i++)
	if (!fAbbrev || n <= 3 || i == 0 || i == n - 1)
	    pline (s->buf + i);
	else if (i == 1)
	    printf ("...\n");
}


/* report prints a difference: the first n1 and n2 lines */
report (n1, n2)
int n1, n2;
{
    dump (&one, n1);
    dump (&two, n2);
    printf ("*****\n\n");
}


/* insync tests if the files agree from line i1 and line i2 on */
int insync (i1, i2)
int i1, i2;
{
    int ct;

    ct = min (cSync, min (one.count - i1, two.count - i2));
    if (ct <= 0)
	return FALSE;
    while (ct--)
	if (differ (one.buf[i1++].text, two.buf[i2++].text))
	    return FALSE;
    return TRUE;
}


/* resync finds the end of a difference, prints and drops it */
int resync ()
{
    int lo, hi, end1, end2;

    /* try the lines with the smallest distance from the top first */
    for (hi = 1; hi < one.count || hi < two.count; hi++)
	for (lo = 1; lo <= hi; lo++) {
	    if (insync (end1 = hi, end2 = lo) ||
		insync (end1 = lo, end2 = hi)) {
		report (end1 + 1, end2 + 1);
		drop (&one, end1);
		drop (&two, end2);
		return TRUE;
		}
	    }
    return FALSE;
}


LineCompare ()
{
    int i, most, fSame;

    if (!one.buf) {
	i = cLine * sizeof (struct lineType);
	if (cLine > 0xFFF0 / sizeof (struct lineType) ||
	    (one.buf = (struct lineType *) malloc (i)) == NULL ||
	    (two.buf = (struct lineType *) malloc (i)) == NULL) {
	    printf ("FC: out of memory\n");
	    return;
	    }
	}
    one.count = one.line = two.count = two.line = 0;

    for (fSame = TRUE; ; fSame = FALSE) {
	/* drop equal lines, but keep one of them above a difference */
	do {
	    fill (&one);
	    fill (&two);
	    most = min (one.count, two.count);
	    for (i = 0; i < most && !differ (one.buf[i].text, two.buf[i].text); i++)
		;
	    if (i && i < most)
		i--;
	    drop (&one, i);
	    drop (&two, i);
	    fill (&one);
	    fill (&two);
	} while (i && i == most);
	if (!one.count && !two.count)
	    break;
	if (!resync ()) {
	    if (one.count >= cLine || two.count >= cLine)
		printf ("Resync failed.  Files are too different\n");
	    report (one.count, two.count);
	    return;
	    }
	}
    if (fSame)
	printf (NoDif);
}


BinaryCompare ()
{
    register int c1, c2;
    long pos;
    int fSame;

    fSame = TRUE;
    for (pos = 0; ; pos++) {
	c1 = getc (one.fh);
	c2 = getc (two.fh);
	if (c1 == EOF || c2 == EOF)
	    break;
	if (c1 != c2) {
	    fSame = FALSE;
	    printf ("%08lX: %02X %02X\n", pos, c1, c2);
	    }
	}
    if (c1 != c2)
	printf ("FC: %s longer than %s\n", c2 == EOF ? one.name : two.name,
		c2 == EOF ? two.name : one.name);
    else if (fSame)
	printf (NoDif);
}


/* binary tests if a file is compared in byte mode by its extension */
int binary (name)
char *name;
{
    char **ext;

    if ((name = strchr (base_name (name), '.')) != NULL)
	for (ext = extBin; *ext; ext++)
	    if (!strcmp (*ext, name))
		return TRUE;
    return FALSE;
}


int openfile (s)
struct side *s;
{
    if ((s->fh = fopen (s->name, "rb")) != NULL)
	return TRUE;
    printf ("FC: cannot open %s - %s\n", s->name, errno == EACCES ?
	    "Permission denied" : "No such file or directory");
    return FALSE;
}


fail (msg)
char *msg;
{
    printf ("FC: %s\n", msg);
    exit (1);
}


main (c, v)
int c;
char **v;
{
    static char n[2][MAXLINE], name2[MAXLINE + 13];
    struct find_t f;
    int files;
    char *p;

    files = 0;
    while ((p = next_arg (&v, 0)) != NULL) {
	strupr (p);
	if (*p != '/') {
	    if (files == 2)
		fail ("Too many filenames\n");
	    strcpy (n[files++], p);
	    continue;
	    }
	switch (*++p) {
	    case '?':
		printf ("Compares two files or sets of files and displays the differences.\n\n");
		printf ("FC [/A] [/C] [/L] [/LBn] [/N] [/T] [/W] [/nnnn] file1 file2\n");
		printf ("FC /B file1 file2\n");
		exit (0);
	    case 'A':
		fAbbrev = TRUE;
		break;
	    case 'B':
		fBinary = TRUE;
		break;
	    case 'C':
		fNoCase = TRUE;
		break;
	    case 'L':
		if (p[1] != 'B')
		    fLine = TRUE;
		else if (isdigit (p[2]))
		    cLine = atoi (p + 2);
		break;
	    case 'N':
		fNumb = TRUE;
		break;
	    case 'T':
		fTabs = TRUE;
		break;
	    case 'W':
		fIgnore = TRUE;
	    case 0:
		break;
	    default:
		if (digits (p)) {
		    cSync = atoi (p);
		    fLine = TRUE;
		    }
		else
		    printf ("FC: Invalid switch\n\n");
	    }
	}
    if (files < 2)
	fail ("Insufficient number of filespecs");
    if (fBinary && (fLine || fNumb))
	fail ("Incompatible switches");

    if (_dos_findfirst (n[0], 0, &f)) {
	printf ("File(s) not found : %s\n", n[0]);
	exit (0);
	}
    one.name = n[0];
    two.name = name2;
    do {
	strcpy (base_name (n[0]), f.name);
	match_name (name2, n[1], f.name);
	printf ("Comparing files %s and %s\n", one.name, two.name);
	if (openfile (&one)) {
	    if (openfile (&two)) {
		if (fBinary || !fLine && binary (n[0]))
		    BinaryCompare ();
		else
		    LineCompare ();
		fclose (two.fh);
		}
	    fclose (one.fh);
	    }
	printf ("\n");
    } while (!_dos_findnext (&f));
    return 0;
}
