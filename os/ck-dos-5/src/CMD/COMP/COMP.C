/* comp.c - compare the contents of files byte by byte
 *
 *  COMP [file1 [file2]] [/D] [/A] [/L] [/N=n] [/C]
 *
 *    /D      show the differing bytes as decimal numbers, not hexadecimal
 *    /A      show them as characters
 *    /L      show the line of a difference, not its offset
 *    /N=n    compare only the first n lines; the sizes may differ
 *    /C      ignore the case of letters
 *
 *  Names with blanks are given in quotation marks on the command line.
 *  COMP asks for the names, and then also for switches, when they are missing.
 *  After each comparison it asks for more files.  Questions go to the standard
 *  error output, so they can be seen when the result is redirected.
 */

#include <ctype.h>
#include <dos.h>
#include <io.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "longname.h"

#define TRUE	1
#define FALSE	0
#define MAXLINE 128			/* answer to a question		     */
#define MAXDIFF 10			/* differences shown per file	     */

#define SYNTAX	4			/* errorlevel for a bad command line */

char *fValue = "%X";			/* format of a byte: /A, /D	     */
char fLine, fNoCase;			/* /L, /C			     */
char fSwitch;				/* there was a switch		     */
unsigned lines;				/* /N, or 0			     */


/* error rings the bell and prints a message */
error (format, arg1, arg2)
char *format;
int arg1, arg2;
{
    fputc ('\007', stderr);
    printf (format, arg1, arg2);
}

stop (format, arg)
char *format, *arg;
{
    error (format, arg);
    exit (SYNTAX);
}


/* setswitch handles one switch */
setswitch (p)
char *p;
{
    fSwitch = TRUE;
    switch (toupper (p[1])) {
	case '?':
	    printf ("Compares the contents of two files or sets of files.\n\n");
	    printf ("COMP [file1] [file2] [/D] [/A] [/L] [/N=number] [/C]\n\n");
	    printf ("  /D   Shows differences as decimal numbers.\n");
	    printf ("  /A   Shows differences as characters.\n");
	    printf ("  /L   Shows line numbers instead of offsets.\n");
	    printf ("  /N=  Compares only this number of lines of each file.\n");
	    printf ("  /C   Ignores the case of letters.\n");
	    exit (0);
	case 'A':
	    fValue = "%c";
	    break;
	case 'C':
	    fNoCase = TRUE;
	    break;
	case 'D':
	    fValue = "%d";
	    break;
	case 'L':
	    fLine = TRUE;
	    break;
	case 'N':
	    if (p[2] != '=')
		error ("Format for /n switch is /n=XXXX\n");
	    else if (p[3] && !digits (p + 3))
		stop ("Bad numeric argument : \n%s\n", p);
	    else
		lines = atoi (p + 3);
	    break;
	default:
	    stop ("Invalid switch -  %s\n", p);
	}
}


/* prompt prints a question and reads a line, the answer, into buf */
prompt (question, buf)
char *question, *buf;
{
    char *p, c;

    fprintf (stderr, "%s", question);
    for (p = buf; ; ) {
	if (read (0, &c, 1) != 1 || c == 26) {
	    fprintf (stderr, "\nUnexpected End of File\n");
	    exit (SYNTAX);
	    }
	if (c == '\n')
	    break;
	if (c != '\r' && p < buf + MAXLINE - 1)
	    *p++ = c;
	}
    *p = 0;
}


/* more asks for more files; at the keyboard a single key is the answer */
int more ()
{
    char buf[MAXLINE];

    for (;;) {
	dos_call (0x4400, 0, 0, 0, 0, 0);	/* is standard input a device? */
	if (dos.h.dl & 0x80) {
	    fprintf (stderr, "Compare more files (Y/N) ? ");
	    dos_call (0x0C01, 0, 0, 0, 0, 0);	/* a key typed from now on   */
	    buf[0] = dos.h.al;
	    fprintf (stderr, "\n");
	    }
	else
	    prompt ("Compare more files (Y/N) ? ", buf);
	switch (toupper (buf[0])) {
	    case 'Y':
		return TRUE;
	    case 'N':
		return FALSE;
	    }
	}
}


/* wild adds "*.*" to the name of a directory or a drive */
wild (name)
char *name;
{
    int attr;
    char last;

    last = *name ? name[strlen (name) - 1] : 0;
    if (last != ':' && last != '\\') {
	attr = get_attr (name);
	if (attr == -1 || !(attr & A_SUBDIR))
	    return;
	strcat (name, "\\");
	}
    strcat (name, "*.*");
}


FILE *openfile (name)
char *name;
{
    FILE *fh;

    if ((fh = fopen (name_on_disk (name, SHORT_NAME), "rb")) == NULL)
	error ("Can't find/open file:  %s\n", name);
    return fh;
}


/* size returns the length of a file and goes to its beginning */
long size (fh)
FILE *fh;
{
    long len;

    fseek (fh, 0L, SEEK_END);
    len = ftell (fh);
    fseek (fh, 0L, SEEK_SET);
    return len;
}


compare (fh1, fh2)
FILE *fh1, *fh2;
{
    register int c1, c2;
    long pos;
    unsigned line;
    int diffs;

    if (!lines && size (fh1) != size (fh2)) {
	error ("Files are different sizes\n\n");
	return;
	}
    diffs = 0;
    line = 1;
    for (pos = 0; !lines || line <= lines; pos++) {
	c1 = getc (fh1);
	c2 = getc (fh2);
	if (ferror (fh1) || ferror (fh2)) {
	    error ("Can't read file %c\n\n", ferror (fh1) ? '1' : '2');
	    return;
	    }
	if (c1 == EOF || c2 == EOF) {
	    if (c1 != c2) {
		error ("\nFile%c Only Has %u Lines\n\n", c1 == EOF ? '1' : '2', line - 1);
		return;
		}
	    break;
	    }
	if (c1 != c2 && !(fNoCase && toupper (c1) == toupper (c2))) {
	    if (fLine || lines)
		printf ("Compare error at LINE %u\nfile1 = ", line);
	    else
		printf ("Compare error at OFFSET %lX\nfile1 = ", pos);
	    printf (fValue, c1);
	    printf ("\nfile2 = ");
	    printf (fValue, c2);
	    printf ("\n");
	    if (++diffs == MAXDIFF) {
		printf ("\n10 Mismatches - ending compare\n\n");
		return;
		}
	    }
	if (c1 == '\n')
	    line++;
	}
    printf (diffs ? "\n" : "Files compare OK\n\n");
}


/* sets compares the files of name1 with those of name2 */
sets (name1, name2)
char *name1, *name2;
{
    static char second[PATH_SIZE];
    static struct search s;
    FILE *fh1, *fh2;

    wild (strupr (name1));
    wild (strupr (name2));
    if (find_first (&s, name1, 0)) {
	error ("Can't find/open file:  %s\n", name1);
	return;
	}
    do {
	strcpy (base_name (name1), s.name);
	if (!match_name (second, name2, s.name, name1))
	    continue;
	printf ("Comparing %s and ", name1);
	printf ("%s...\n", second);
	if ((fh1 = openfile (name1)) != NULL) {
	    if ((fh2 = openfile (second)) != NULL) {
		compare (fh1, fh2);
		fclose (fh2);
		}
	    fclose (fh1);
	    }
    } while (!find_next (&s));
}


main ()
{
    static char names[2][PATH_SIZE], buf[MAXLINE], word[MAXLINE];
    char *text;
    int files;

    files = 0;
    text = command_tail ();
    while (next_word (&text, "/", word))
	if (*word == '/')
	    setswitch (word);
	else if (files == 2)
	    stop ("Bad command line syntax\n\n");
	else
	    strcpy (names[files++], word);

    do {
	if (files < 2) {
	    if (files == 0)
		prompt ("Name of first file to compare: ", names[0]);
	    prompt ("Name of second file to compare: ", names[1]);
	    if (!fSwitch)
		do {
		    prompt ("Option : ", text = buf);
		    while (next_word (&text, "/", word))
			setswitch (word);
		    } while (buf[0]);
	    }
	sets (names[0], names[1]);
	files = fSwitch = 0;
    } while (more ());
    return 0;
}
