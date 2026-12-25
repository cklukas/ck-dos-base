/* files.h - file search and command line helpers of files.c */

#include <stdio.h>
#include <string.h>
#include <dos.h>

#define TRUE	1
#define FALSE	0

/* DOS error codes */
#define ERR_FILE	2		/* file not found		     */
#define ERR_PATH	3		/* path not found		     */

char *next_arg (char ***, char);
char *base_name (char *);
void match_name (char *, char *, char *);
int digits (char *);
