; Copyright (c) 2026 C. Klukas. All rights reserved.
; SPDX-License-Identifier: MIT
;
; HELPSW.ASM - HELPSW.INC for C programs.
;	void help_switch(void);	/* small model: if /? is on the command line,
;				   print the help and end the program */
;	void far help_show(void); /* medium model (/DHELP_FAR): always */

IFDEF HELP_FAR
HELPSW_TEXT SEGMENT WORD PUBLIC 'CODE'
	ASSUME	CS:HELPSW_TEXT
	PUBLIC	_help_show
_help_show PROC FAR
	jmp	HELP_SHOW
_help_show ENDP
INCLUDE HELPSW.INC
HELPSW_TEXT ENDS
ELSE
_TEXT	SEGMENT WORD PUBLIC 'CODE'
	ASSUME	CS:_TEXT
	PUBLIC	_help_switch
_help_switch LABEL NEAR
INCLUDE HELPSW.INC
_TEXT	ENDS
ENDIF
	END
