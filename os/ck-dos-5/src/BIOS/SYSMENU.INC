; Step_Mode: what the startup keys and the answers so far ask for (SYSMENU)
STEP_OFF	equ	0			; only COMMAND?= lines ask
STEP_ASK	equ	1			; F8: each line asks
STEP_NO 	equ	2			; F5: no further line runs
STEP_YES	equ	3			; Esc, or a menu that nobody answered: all
						;  further lines run
