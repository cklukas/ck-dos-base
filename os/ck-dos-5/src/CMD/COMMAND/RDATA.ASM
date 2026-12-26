 page 80,132
;	SCCSID = @(#)rdata.asm	4.2 85/09/22
;	SCCSID = @(#)rdata.asm	4.2 85/09/22
TITLE	COMMAND Resident DATA

include comsw.asm
.xlist
.xcref
include comseg.asm
include resmsg.equ
.list
.cref

;
; Equates for initialization (from COMEQU)
;
initInit    equ     01h 		; initialization in progress
initSpecial equ     02h 		; in initialization time/date routine
initCtrlC   equ     04h 		; already in ^C handler

DATARES 	SEGMENT PUBLIC BYTE
	EXTRN	EXT_EXEC_STUB:NEAR
	EXTRN	THEADFIX_STUB:NEAR
	EXTRN	TREMCHECK_STUB:NEAR
DATARES ENDS

TRANCODE	SEGMENT PUBLIC BYTE	;AC000;
	EXTRN	COMMAND:NEAR
TRANCODE	ENDS

; Data for resident portion

DATARES SEGMENT PUBLIC BYTE
	PUBLIC	RSTACK

	DB	(80H - 3) DUP (?)

RSTACK	LABEL	WORD



	PUBLIC	abort_char
	PUBLIC	append_flag		;AN020;
	PUBLIC	append_state		;AN020;
	PUBLIC	BADFAT_SUBST		;AC000;
	PUBLIC	BATCH
	PUBLIC	Batch_Abort
	PUBLIC	call_batch_flag
	PUBLIC	call_flag
	PUBLIC	CDEVAT			;AC000;
	PUBLIC	COM_FCB1
	PUBLIC	COM_FCB2
	PUBLIC	COM_PTR
	PUBLIC	COM_XLAT_ADDR
	PUBLIC	COMDRV
	PUBLIC	COMPRMT1_SUBST		;AC000;
	PUBLIC	COMSPEC
	PUBLIC	crit_msg_off		;AC000;
	PUBLIC	crit_msg_seg		;AC000;
	PUBLIC	critical_msg_start	;AC000;
	PUBLIC	comspec_print
	PUBLIC	comspec_end
	PUBLIC	cpdrv
	PUBLIC	crit_err_INFO
	PUBLIC	DATARESEND
	PUBLIC	dbcs_vector_addr	;AN000;
	PUBLIC	DEVE_OP_OFF		;AC000;
	PUBLIC	DEVEMES_SUBST		;AC000;
	PUBLIC	DEVENAM 		;AC000;
	PUBLIC	DRVLET
	PUBLIC	DRVNUM_OP_OFF		;AC000;
	PUBLIC	DRVNUM_SUBST		;AC000;
	PUBLIC	ECHOFLAG
	PUBLIC	ENVIRSEG
	PUBLIC	ERR15MES_SUBST		;AC000;
	PUBLIC	ERRCD_24
	PUBLIC	ErrType
	PUBLIC	EXEC_BLOCK
	PUBLIC	EXECEMES_SUBST		;AC000;
	PUBLIC	EXECEMES_OFF		;AC000;
	PUBLIC	EXECEMES_SEG		;AC000;
	PUBLIC	EXTCOM
	PUBLIC	extended_msg_start	;AN000;
	PUBLIC	extmsgend		;AN000;
	PUBLIC	fail_char		;AC000;
	PUBLIC	fFail
	PUBLIC	FORFLAG
	PUBLIC	forptr
	PUBLIC	fucase_addr		;AN000;
	PUBLIC	HANDLE01
	PUBLIC	IFFlag
	PUBLIC	ignore_char
	PUBLIC	In_Batch
	PUBLIC	InitFlag
	PUBLIC	INPIPEPTR
	PUBLIC	INT_2E_RET
	PUBLIC	IO_SAVE
	PUBLIC	LOADING
	PUBLIC	LTPA
	PUBLIC	MEMSIZ
;AD054; PUBLIC	MESBAS			;AC000;
	PUBLIC	MYSEG
	PUBLIC	MYSEG1
	PUBLIC	MYSEG2
	PUBLIC	nest
	PUBLIC	next_batch
	PUBLIC	no_char
	PUBLIC	NULLFLAG
	PUBLIC	olderrno
	PUBLIC	OldTerm
	PUBLIC	OUTPIPEPTR
	PUBLIC	PARENT
;AD060; PUBLIC	pars_msg_off		;AN000;
;AD060; PUBLIC	pars_msg_seg		;AN000;
	PUBLIC	parse_msg_start 	;AN000;
	PUBLIC	PERMCOM
	PUBLIC	PIPE1
	PUBLIC	pipe1t
	PUBLIC	PIPE2
	PUBLIC	pipe2t
	PUBLIC	PIPEFILES
	PUBLIC	PIPEFLAG
	PUBLIC	PIPEPTR
	PUBLIC	RDIRCHAR
	PUBLIC	RE_OUT_APP
	PUBLIC	RE_OUTSTR
	PUBLIC	RemMsg
	PUBLIC	resmsgend		;AN000;
	PUBLIC	RES_TPA
	PUBLIC	RESTDIR
	PUBLIC	ResTest
	PUBLIC	RETCODE
	PUBLIC	retry_char
	PUBLIC	RSWITCHAR
	PUBLIC	SAVE_PDB
	PUBLIC	SINGLECOM
	PUBLIC	CMDFLAGS
	PUBLIC	SUM
	PUBLIC	SUPPRESS
	PUBLIC	TRANS
	PUBLIC	TranVarEnd
	PUBLIC	TRANVARS
	PUBLIC	TRNSEG
	PUBLIC	TrnMvFlg
	PUBLIC	VERVAL
	PUBLIC	LH_ACTIVE
	PUBLIC	LH_APPLIED
	PUBLIC	LH_OLD_STRAT
	PUBLIC	LH_OLD_UMB
	PUBLIC	MSG_BUF
	PUBLIC	RESMSG_CLASS
	PUBLIC	VolName
	PUBLIC	VOLSER			;AN000;
	PUBLIC	yes_char

;AD054;MESBAS  DW      19		       ;AC000;	 error_write_protect
;AD054;        DW      20		       ;AC000;	 error_bad_unit
;AD054;        DW      21		       ;AC000;	 error_not_ready
;AD054;        DW      22		       ;AC000;	 error_bad_command
;AD054;        DW      23		       ;AC000;	 error_CRC
;AD054;        DW      24		       ;AC000;	 error_bad_length
;AD054;        DW      25		       ;AC000;	 error_Seek
;AD054;        DW      26		       ;AC000;	 error_not_DOS_disk
;AD054;        DW      27		       ;AC000;	 error_sector_not_found
;AD054;        DW      28		       ;AC000;	 error_out_of_paper
;AD054;        DW      29		       ;AC000;	 error_write_fault
;AD054;        DW      30		       ;AC000;	 error_read_fault
;AD054;        DW      31		       ;AC000;	 error_gen_failure
;AD054;        DW      32		       ;AC000;	 error_sharing_violation
;AD054;        DW      33		       ;AC000;	 error_lock_violation
;AD054;        DW      34		       ;AC000;	 error_wrong_disk
;AD054;        DW      35		       ;AC000;	 error_FCB_unavailable
;AD054;        DW      36		       ;AC000;	 error_sharing_buffer_exceeded
;AD054;        DW      37		       ;AC000;	 error_code_page_mismatch
;AD054;        DW      38		       ;AC026;	 error_out_of_input
;AD054;        DW      39		       ;AN026;	 error_insufficient_disk_space




;
; Substitution lists of the resident messages (SUBST, RESMSG.EQU)
;
DRVNUM_SUBST	db	SUBST_STR,127		;AN000; %1 reading/writing
DRVNUM_OP_OFF	dw	0			;AN000;
		db	SUBST_CHAR,1		;AN000; %2 drive letter
		dw	OFFSET RESGROUP:DRVLET	;AN000;
DRVLET		DB	"A"

DEVEMES_SUBST	db	SUBST_STR,127		;AN000; %1 reading/writing
DEVE_OP_OFF	dw	0			;AN000;
		db	SUBST_STR,SUBST_PAD+8	;AN019; %2 device name
		dw	OFFSET RESGROUP:DEVENAM ;AN000;
DEVENAM 	DB	8 DUP (?)

ERR15MES_SUBST	db	SUBST_STR,SUBST_PAD+12	;AN000; %1 volume label
		dw	OFFSET RESGROUP:VOLNAME ;AN000;
		db	SUBST_HEX,4		;AN000; %2 serial number, high word
		dw	OFFSET RESGROUP:VOLSER+2;AN000;
		db	SUBST_HEX,4		;AN000; %3 serial number, low word
		dw	OFFSET RESGROUP:VOLSER	;AN000;
VolName 	DB	11 dup(?)		; DSKERR copies these 16 bytes
		DB	0			;  as one: DO NOT SEPARATE
VolSer		DD	0
CDEVAT		DB	?

BADFAT_SUBST	db	SUBST_CHAR,1		;AN000; %1 drive letter
		dw	OFFSET RESGROUP:DRVLET	;AN000;

COMPRMT1_SUBST	db	SUBST_STR,64		;AN000; %1 COMSPEC
COMSPEC_PRINT	dw	?			;AN000;
		db	SUBST_CHAR,1		;AN000; %2 its drive letter
		dw	OFFSET RESGROUP:CPDRV	;AN000;
cpdrv		DB	" "

EXECEMES_SUBST	db	SUBST_FAR,64		;AN000; %1 the program
		dw	OFFSET RESGROUP:EXECEMES_OFF ;AN000;
EXECEMES_OFF	dw	0			;AN000;
EXECEMES_SEG	dw	0			;AN000;

;
; These characters MUST remain in order
;
abort_char	db	"A"
retry_char	db	"R"
ignore_char	db	"I"
fail_char	db	"F"
yes_char	db	"Y"
no_char 	db	"N"
;
; End of characters that MUST remain in order
;

RemMsg		DD	?			;Pointer to message in error 15
ErrType 	DB	?			; Error message style, 0=old, 1=new

INT_2E_RET	DD	?			; Magic command executer return address
SAVE_PDB	DW	?
PARENT		DW	?
OldTerm 	DD	?
ERRCD_24	DW	?
HANDLE01	DW	?
LOADING 	DB	0
		DB	'cox'			; where XCOPY of MS-DOS 6.22 looks for
BATCH		DW	0			; Assume no batch mode initially
SINGLECOM	DW	0			; TRUE => single command version
FORFLAG 	DB	0			; TRUE => FOR statement in progress
						; (our XCOPY looks at all three)
COMSPEC 	DB	64 DUP(0)
comspec_end	dw	?
TRANS		DW	OFFSET TRANGROUP:COMMAND
TRNSEG		DW	?
; BAS DEBUG
TrnMvFlg	DB	0			; Indicate if transient portion has been moved

In_Batch	DB	0			; Indicate if we are in Batch processing mode.
Batch_Abort	DB	0			; Indicate if user wants to abort from batch mode.

COMDRV		DB	?			; DRIVE SPEC TO LOAD AUTOEXEC AND COMMAND
MEMSIZ		DW	?
SUM		DW	?
EXTCOM		DB	1			; For init, pretend just did an external
RETCODE 	DW	?
CRIT_ERR_INFO	DB	?			;G hold critical error flags for R,I,F

;
; The echo flag needs to be pushed and popped around pipes and batch files.
; We implement this as a bit queue that is shr/shl for push and pop.
;
ECHOFLAG	DB	00000001B		; low bit TRUE => echo commands
SUPPRESS	DB	1			; used for echo, 1=echo line
IO_SAVE 	DW	?
RESTDIR 	DB	0
PERMCOM 	DB	0			; TRUE => permanent command
VERVAL		DW	-1
LH_ACTIVE	DB	0
LH_APPLIED	DB	0
LH_OLD_STRAT	DB	0
LH_OLD_UMB	DB	0
fFail		DB	0			; TRUE => FAIL all INT 24s
IFFLAG		DB	0			; TRUE => If statement in progress

FORPTR		DW	0

NEST		DW	0			; NESTED BATCH FILE COUNTER
CALL_FLAG	DB	0			; NO CALL (BATCH COMMAND) IN PROGRESS
CALL_BATCH_FLAG DB	0
NEXT_BATCH	DW	0			; ADDRESS OF NEXT BATCH SEGMENT
NULLFLAG	DB	0			; FLAG IF NO COMMAND ON COMMAND LINE
CMDFLAGS	DB	0			; COMMAND /K and /Y
COM_XLAT_ADDR	DB	5 DUP (0)		;G BUFFER FOR TRANSLATE TABLE ADDRESS
FUCASE_ADDR	DB	5 DUP (0)		;AN000;  BUFFER FOR FILE UCASE ADDRESS
CRIT_MSG_OFF	DW	0			;AN000;  SAVED CRITICAL ERROR MESSAGE OFFSET
CRIT_MSG_SEG	DW	0			;AN000;  SAVED CRITICAL ERROR MESSAGE SEGMENT
;AD060; PARS_MSG_OFF	DW	0			;AN000;  SAVED PARSE ERROR MESSAGE OFFSET
;AD060; PARS_MSG_SEG	DW	0			;AN000;  SAVED PARSE ERROR MESSAGE SEGMENT
Dbcs_vector_addr DW	0			;AN000; DBCS vector offset
		DW	0			;AN000; DBCS vector segment
APPEND_STATE	DW	0			;AN020; current state of append (if flag = -1)
APPEND_FLAG	DB	0			;AN020; set if APPEND state valid

RE_OUT_APP	DB	0

;
; We flag the state of COMMAND in order to correctly handle the ^Cs at
; various times.  Here is the breakdown:
;
;   initINIT	We are in the init code.
;   initSpecial We are in the date/time prompt
;   initCtrlC	We are handling a ^C already.
;
; If we get a ^C in the initialization but not in the date/time prompt, we
; ignore the ^C.  This is so the system calls work on nested commands.
;
; If we are in the date/time prompt at initialization, we stuff the user's
; input buffer with a CR to pretend an empty response.
;
; If we are already handling a ^C, we set the carry bit and return to the user
; (ourselves).	We can then detect the carry set and properly retry the
; operation.
;

InitFlag	DB	initINIT

;These two bytes refed as a word
PIPEFLAG	DB	0
PIPEFILES	DB	0

;--- 2.x data for piping
;
;  All the "_" are substituted later, the one before the : is substituted
; by the current drive, and the others by the CreateTemp call with the
; unique file name. Note that the first 0 is the first char of the pipe
; name. -MU
;
;--- Order dependant, do not change

Pipe1		db	"_:/"
Pipe1T		db	0
		db	"_______.___",0
Pipe2		db	"_:/"
Pipe2T		db	0
		db	"_______.___",0

PIPEPTR 	DW	?
RE_OUTSTR	DB	1+129 DUP(?)		; name after > or >>, then the pipe: both
						;  are parts of one command line
INPIPEPTR	DW	OFFSET ResGroup:PIPE1
OUTPIPEPTR	DW	OFFSET ResGroup:PIPE2

EXEC_BLOCK	LABEL	BYTE			; The data block for EXEC calls
ENVIRSEG	DW	?
COM_PTR 	LABEL	DWORD
		DW	80H			; Point at unformatted parameters
		DW	?
COM_FCB1	LABEL	DWORD
		DW	5CH
		DW	?
COM_FCB2	LABEL	DWORD
		DW	6CH
		DW	?

TRANVARS	LABEL	BYTE			; Variables passed to transient
		DW	OFFSET ResGroup:THEADFIX_STUB
MYSEG		DW	0			; Put our own segment here
LTPA		DW	0			; WILL STORE TPA SEGMENT HERE
RSWITCHAR	DB	"-"
RDIRCHAR	DB	"/"
		DW	OFFSET ResGroup:EXT_EXEC_STUB
MYSEG1		DW	?
		DW	OFFSET ResGroup:TREMCHECK_STUB
MYSEG2		DW	0
ResTest 	DW	0
RES_TPA 	DW	0			; Original TPA (not rounded to 64K)
TranVarEnd	LABEL	BYTE

olderrno	dw	?

RESMSGEND	DW	0			;AN000;; holds offset of msg end (end of resident)

.xlist
.xcref

INCLUDE SYSMSG.INC				;AN000; include message services

.list
.cref

ASSUME DS:RESGROUP,ES:RESGROUP,CS:RESGROUP

MSG_UTILNAME <COMMAND>				;AN000; define utility name

MSG_BUF 	DB	$M_TEMP_BUF_SZ DUP (?)	; message read by READ_DISK_PROC

RESMSG_CLASS		LABEL	BYTE		; the resident messages for RPRINT
MSG_SERVICES <COMR,COMMAND.CLA>  ;AN054; get resident messages


CRITICAL_MSG_START	LABEL	BYTE		;AN000; start of critical error messages

MSG_SERVICES <COMR,COMMAND.CLD> 		;AN000; get critical error messages

DATARESEND		LABEL	BYTE		;AC060; end of resident portion if /msg not used

PARSE_MSG_START 	LABEL	BYTE		;AN000; start of parse error messages

MSG_SERVICES <COMR,COMMAND.CLC> 		;AN000; get parse error messages

;AD060; DATARESEND		LABEL	BYTE		; end of resident portion if /msg not used

EXTENDED_MSG_START	LABEL	BYTE		;AN000; start of extended error messages

MSG_SERVICES <COMR,COMMAND.CLE> 		;AN000; get extended error messages

EXTMSGEND		LABEL	BYTE		;AN000; end of extended error messages

include msgdcl.inc

DATARES ENDS

CODERES 	SEGMENT PUBLIC BYTE
	PUBLIC	CODEEND
CODEEND 	LABEL	BYTE			; RDATA follows the resident code
CODERES ENDS
	END
