 page 80,132
;	SCCSID = @(#)rucode.asm 4.5 85/07/22
;	SCCSID = @(#)rucode.asm 4.5 85/07/22
TITLE	COMMAND Language modifiable Code Resident


.xlist
.xcref
INCLUDE DOSSYM.INC			;AC000;
include doscntry.inc			;AC000;
DEBUG = 0				; NEED TO SET IT TO WHAT IT IS IN DOSSYM.INC


	INCLUDE DEVSYM.INC
	INCLUDE comsw.asm
	INCLUDE comseg.asm
	INCLUDE comequ.asm
	include resmsg.equ		;AN000;
	INCLUDE SYSMSG.INC
.list
.cref



DATARES 	SEGMENT PUBLIC BYTE	;AC000;
	EXTRN	abort_char:byte
	EXTRN	badfat_subst:byte	;AC000;
	EXTRN	Batch_Abort:byte
	EXTRN	CDEVAT:BYTE
	EXTRN	COMSPEC:BYTE		;AN060;
	EXTRN	com_xlat_addr:word
	EXTRN	crit_err_info:byte
	EXTRN	crit_msg_off:word	;AC000;
	EXTRN	crit_msg_seg:word	;AC000;
	EXTRN	dbcs_vector_addr:dword	;AN000;
	EXTRN	devemes_subst:byte	;AC000;
	EXTRN	DEVENAM:BYTE
	EXTRN	DRVLET:BYTE
	EXTRN	drvnum_subst:byte	;AC000;
	EXTRN	drvnum_op_off:word	;AC000;
	EXTRN	deve_op_off:word	;AC000;
	EXTRN	critical_msg_start:byte
	EXTRN	resmsg_class:byte
	EXTRN	msg_buf:byte
	EXTRN	err15mes_subst:byte	;AC000;
	EXTRN	ERRCD_24:WORD
	EXTRN	ErrType:BYTE
	EXTRN	fail_char:byte
	EXTRN	fFail:BYTE
	EXTRN	FORFLAG:BYTE
	EXTRN	ignore_char:byte
	EXTRN	InitFlag:BYTE
	EXTRN	In_Batch:byte
	EXTRN	LOADING:BYTE
;AD054; EXTRN	MESBAS:BYTE
	EXTRN	no_char:byte
	EXTRN	olderrno:word
	EXTRN	PARENT:WORD
;AD060; EXTRN	pars_msg_off:word	;AC000;
;AD060; EXTRN	pars_msg_seg:word	;AC000;
	EXTRN	PERMCOM:BYTE
	EXTRN	RemMsg:DWORD
	EXTRN	retry_char:byte
	EXTRN	PIPEFLAG:BYTE
	EXTRN	SINGLECOM:WORD
	EXTRN	VolName:BYTE
	EXTRN	yes_char:byte


DATARES ENDS


CODERES SEGMENT PUBLIC BYTE

	EXTRN	GETCOMDSK2:NEAR

	PUBLIC	ASKEND
	PUBLIC	CRLF
	PUBLIC	DSKERR
	PUBLIC	ITESTKANJ		;AN000;
	PUBLIC	RESET_MSG_POINTERS	;AC000;
	PUBLIC	RPRINT
	PUBLIC	READ_DISK_PROC

ASSUME	CS:RESGROUP,DS:NOTHING,ES:NOTHING,SS:NOTHING

;
; AskEnd - prompt the user to see if he should terminate the batch file.  If
; any system call returns with carry set or if RPRINT returns with carry set,
; we jump to the top and start over.
;
;    Returns:	carry set if response indicates that the batch file should
;		    be terminated.
;		carry clear otherwise.
;

ASSUME	DS:RESGROUP
ASKEND:
	MOV	DX,ENDBATMES			;AC000; get batch terminate question
	CALL	RPRINT
	MOV	AX,(STD_CON_INPUT_FLUSH SHL 8)+STD_CON_INPUT
	INT	21H
	call	in_char_xlat			;g change to upper case
	CMP	AL,no_char
	retz					; carry is clear => no free
	CMP	AL,yes_char
	JNZ	ASKEND
	stc					; carry set => free batch
	return

DSKERR:
ASSUME	DS:NOTHING,ES:NOTHING,SS:NOTHING
	; ******************************************************
	;	THIS IS THE DEFAULT DISK ERROR HANDLING CODE
	;	AVAILABLE TO ALL USERS IF THEY DO NOT TRY TO
	;	INTERCEPT INTERRUPT 24H.
	; ******************************************************
	STI
	POP	DS				; resident segment; the user's DS
						;  stays on the stack
	PUSH	ES
	PUSH	SI				;AN000; save si
	PUSH	CX
	PUSH	DI
	PUSH	CX
	PUSH	AX
	PUSH	DS
	POP	ES
ASSUME	ES:RESGROUP
	MOV	DS,BP
	MOV	AX,[SI.SDEVATT]
	MOV	ES:[CDEVAT],AH
	MOV	DI,OFFSET RESGROUP:DEVENAM
	MOV	CX,8
	ADD	SI,SDEVNAME			; Suck up device name (even on Block)
	REP	MOVSB
	PUSH	ES
	POP	DS				; Set up local data segment
ASSUME	DS:RESGROUP,ES:NOTHING
	POP	AX
	POP	CX
	POP	DI				; Stack just contains DS and ES
						;     at this point
	INVOKE	SAVHAND

	PUSH	DX
	CALL	CRLF
	POP	DX
	MOV	CRIT_ERR_INFO,AH		;G save so we know if R,I,F are valid

	ADD	AL,'A'                          ; Compute drive letter (even on character)
	MOV	[DRVLET],AL
	TEST	AH,80H				; Check if hard disk error
	JZ	NOHARDE
	TEST	[CDEVAT],DEVTYP SHR 8
	JNZ	NOHARDE
	JMP	FATERR

NOHARDE:
	MOV	SI,MREAD			;AC000;
	TEST	AH,1
	JZ	SAVMES
	MOV	SI,MWRITE			;AC000;

SAVMES:

	mov	olderrno,di			; keep code in a safe place
	PUSH	ES				;AN000;
	PUSH	DS				; GetExtendedError likes to STOMP
	PUSH	BP
	PUSH	SI
	PUSH	DX
	PUSH	CX
	PUSH	BX
	mov	ah,GetExtendedError		; get extended error code
	INT	21H
	POP	BX
	POP	CX
	POP	DX
	POP	SI
	POP	BP
	POP	DS
	mov	word ptr [RemMsg],di		;AC000; save pointer to remote message
	mov	word ptr [RemMsg+2],es		;AC000;    (only used on code 15)
	pop	ES				;AN000;
	XOR	AH,AH
	mov	di,ax				; REAL error code to DI
;
; DI is now the correct error code.  Classify things to see what we are
; allowed to report.  We convert DI into a 0-based index into a message table.
; This presumes that the int 24 errors (oldstyle) and new errors (sharing and
; the like) are contiguous.
;
	SUB	DI,error_write_protect
	JAE	HavCod
	MOV	DI,error_Gen_failure-error_write_protect
;
; DI now has the mapped error code.  Old style errors are:
;   FOOBAR <read|writ>ing drive ZZ.
; New style errors are:
;   FOOBAR
; We need to figure out which the particular error belongs to.
;

HAVCOD:
	mov	ErrType,0			; assume Old style
	cmp	di,error_FCB_Unavailable-error_write_protect
	jz	SetStyle
	cmp	di,error_sharing_buffer_exceeded-error_write_protect
	jnz	GotStyle

SetStyle:
	mov	ErrType,1			; must be new type

GotStyle:
	MOV	[ERRCD_24],DI
	cmp	di,error_handle_disk_full-error_write_protect  ;AC026;
						; If the error message is unknown
	jbe	NormalError			;  redirector, continue.  Otherwise,
;
; We do not know how to handle this error.  Ask IFSFUNC if she knows
; how to handle things
;

;input to IFSFUNC:    AL=1
;		      BX=extended error number

;output from IFSFUNC: AL=error type (0 or 1)
;			 0=<message> error (read/writ)ing (drive/device) xxx
;			   Abort, Retry, Ignore
;			 1=<message>
;			   Abort, Retry, Ignore
;		      ES:DI=pointer to message text
;		      carry set=>no message

	MOV	DI,AX				; retrieve correct extended error...
	mov	ax,0500h			; Is the redir there?
	int	2fh
	cmp	al,0ffh
	jnz	NoHandler			; No, go to NoHandler
	push	bx								   ;AN063;
	mov	bx,di				; Get ErrType and ptr to error msg ;AC063;
	mov	ax,0501h							   ;AC063;
	int	2fh
	pop	bx								   ;AC063;
	jc	NoHandler

	mov	ErrType,al
	push	ds
	push	es
	pop	ds
	mov	dx,di
	mov	cx,-1				; Find the end of the error msg and turn
	xor	al,al				;  the high byte on for rprint
	repnz	scasb

	mov	byte ptr [di-1],'$'
	MOV	AH,Std_con_string_output	;AC000; Print the message
	INT	21h				;AN000;
	mov	byte ptr [di-1],0		; Restore msg to original condition

	pop	ds				; Clean up and continue processing
	jmp	short CheckErrType

NoHandler:					; Redir isn't available or doesn't
	mov	ErrType,0			;  recognize the error.  Reset vars and
	mov	di,olderrno			;  regs to unextended err and continue
	mov	ERRCD_24,di			;  normally.

NormalError:
;AD054; SHL	DI,1
;AD054; MOV	DI,WORD PTR [DI+MESBAS] 	; Get pointer to error message
	add	DI,error_write_protect		;AN054;
	XCHG	DI,DX				; May need DX later
	CALL	RPRINT_CRIT			; Print error type

CheckErrType:
	cmp	ErrType,0			; Check error style...
	je	ContOld
	call	CRLF				; if new style then done printing
	jmp	short ASK

ContOld:
	PUSH	DI
	MOV	AX,SI				;AN000; get reading/writing for message
	MOV	DI,OFFSET RESGROUP:RESMSG_CLASS
	CALL	FIND_MSG			;AN000; get the message
	MOV	SI,DI
	POP	DI

	TEST	[CDEVAT],DEVTYP SHR 8
	JZ	BLKERR
	MOV	DX,DEVEMES			;AC000; get message number for device message
	MOV	DEVE_OP_OFF,SI			;AN000; put address of read/write in subst block
	MOV	SI,OFFSET RESGROUP:DEVEMES_SUBST;AN000; get address of subst block

	CALL	RPRINT				;AC000; print the message
	JMP	SHORT ASK			; Don't ralph on COMMAND

BLKERR:
	MOV	DX,DRVNUM			;AN000; get drive message number
	MOV	DRVNUM_OP_OFF,SI		;AN000; put address of read/write in subst block
	MOV	SI,OFFSET RESGROUP:DRVNUM_SUBST ;AN000; get address of subst block
	CALL	RPRINT
	CMP	[LOADING],0
	JZ	ASK
	INVOKE	RESTHAND
	JMP	GETCOMDSK2			; If error loading COMMAND, re-prompt

ASK:
	cmp	[ERRCD_24],15			; Wait! Error 15 has an extra message
	jne	Not15
	PUSH	CX
	push	ds
	pop	es
	lds	si,[RemMsg]
assume	ds:nothing
	push	di
	mov	di,offset resgroup:VolName
	mov	cx,16				;AC000; extra message volume name & serial number
	cld					; just in case!
	rep	movsb
	pop	di
	push	es
	pop	ds
	POP	CX
assume	ds:resgroup
	mov	dx,Err15Mes			;AC000; get message number
	MOV	SI,OFFSET RESGROUP:ERR15MES_SUBST ;AN000; get address of subst block
	CALL	RPRINT

; PRINT OUT ABORT, RETRY, IGNORE, FAIL MESSAGE.  ONLY PRINT OUT OPTIONS
; THAT ARE VALID

Not15:
	MOV	DX,REQ_ABORT			;AC000;G print out abort message
	CALL	RPRINT				;G
	TEST	CRIT_ERR_INFO,RETRY_ALLOWED	;G is retry allowed?
	JZ	TRY_IGNORE			;G
	MOV	DX,REQ_RETRY			;AC000;G yes,print out retry message
	CALL	RPRINT				;G

try_ignore:
	TEST	CRIT_ERR_INFO,IGNORE_ALLOWED	;G is ignore allowed?
	JZ	TRY_FAIL			;G
	MOV	DX,REQ_IGNORE			;AC000;G yes,print out ignore message
	CALL	RPRINT				;G

try_fail:
	TEST	CRIT_ERR_INFO,FAIL_ALLOWED	;G is FAIL allowed?
	JZ	TERM_QUESTION			;G
	MOV	DX,REQ_FAIL			;AC000;G yes,print out FAIL message
	CALL	RPRINT				;G

Term_Question:
	MOV	DX,REQ_END			;AC000;G terminate the string
	CALL	RPRINT				;G
;
; If the /f switch was given, we fail all requests...
;
	TEST	fFail,-1
	JZ	DoPrompt
	MOV	AH,3				; signal fail
	JMP	EExit

DoPrompt:
	MOV	AX,(STD_CON_INPUT_FLUSH SHL 8)+STD_CON_INPUT
	INT	21H				; Get response

	invoke	TestKanjR			;AN000;  3/3/KK
	jz	notkanj 			;AN000;  3/3/KK
	MOV	AX,(STD_CON_INPUT SHL 8)	;AN000;  eat the 2nd byte of ECS code  3/3/KK
	INT	21H				;AN000;  3/3/KK
	CALL	CRLF				;AN000;  3/3/KK
	JMP	ASK				;AN000;  3/3/KK

notkanj:					;AN000;  3/3/KK
	CALL	CRLF
	CALL	IN_CHAR_XLAT			;G Convert to upper case
	MOV	AH,0				; Return code for ignore
	TEST	CRIT_ERR_INFO,IGNORE_ALLOWED	;G is IGNORE allowed?
	JZ	USER_RETRY			;G
	CMP	AL,ignore_char			; Ignore?
	JZ	EEXITJ

USER_RETRY:
	INC	AH				; return code for retry
	TEST	CRIT_ERR_INFO,RETRY_ALLOWED	;G is RETRY allowed?
	JZ	USER_ABORT			;G
	CMP	AL,retry_char			; Retry?
	JZ	EEXITJ

USER_ABORT:
	INC	AH				; return code for abort - always allowed
	CMP	AL,abort_char			; Abort?
	JZ	abort_process			;G  exit user program
	INC	AH				;G  return code for fail
	TEST	CRIT_ERR_INFO,FAIL_ALLOWED	;G is FAIL allowed?
	JZ	ASKJ				;G
	CMP	AL,fail_char			;G fail?
	JZ	EEXITJ				;G

ASKJ:
	JMP	ASK				;G

EEXITJ:
	JMP SHORT EEXIT 			;G

abort_process:
	test	InitFlag,initINIT		; Was command initialization interrupted
	jz	AbortCont			; No, handle it normally
	cmp	PERMCOM,0			; Is this the top level process?
	jz	JustExit			; Yes, just exit
	mov	dx,Patricide			;AC000; No, load ptr to error msg
	call	RPRINT				; Print it

DeadInTheWater:
	jmp	DeadInTheWater			; Loop until the user reboots

JustExit:
ASSUME	DS:RESGROUP
	call	reset_msg_pointers		;AN000; reset critical & parse message addresses
	mov	ax,[PARENT]			; Load real parent PID
	mov	word ptr ds:[PDB_Parent_PID],ax ; Put it back where it belongs
	mov	ax,(Exit SHL 8) OR 255
	int	21H

AbortCont:
	test	byte ptr [In_Batch],-1		; Are we accessing a batch file?
	jz	Not_Batch_Abort
	mov	byte ptr [Batch_Abort],1	; set flag for abort

Not_Batch_Abort:
	mov	dl,PipeFlag
	invoke	ResPipeOff
	OR	DL,DL
	JZ	CHECKFORA
	CMP	[SINGLECOM],0
	JZ	CHECKFORA
	MOV	[SINGLECOM],-1			; Make sure SINGLECOM exits

CHECKFORA:
	CMP	[ERRCD_24],0			; Write protect
	JZ	ABORTFOR
	CMP	[ERRCD_24],2			; Drive not ready
	JNZ	EEXIT				; Don't abort the FOR

ABORTFOR:
	MOV	[FORFLAG],0			; Abort a FOR in progress
	CMP	[SINGLECOM],0
	JZ	EEXIT
	MOV	[SINGLECOM],-1			; Make sure SINGLECOM exits

EEXIT:
	MOV	AL,AH
	MOV	DX,DI

RESTHD:
	INVOKE	RESTHAND
	POP	CX
	POP	SI				;AN000; restore registers
	POP	ES
	POP	DS
	IRET

FATERR:
	MOV	DX,BADFAT			;AC000;
	MOV	SI,OFFSET RESGROUP:BADFAT_SUBST ;AN000; get address of subst block
	CALL	RPRINT


	MOV	AL,2				; Abort
	JMP	RESTHD

ASSUME DS:RESGROUP,SS:RESGROUP

;
; Resident message output.  The messages are the class tables of the
; message services (SYSMSG.INC); INIT uses the full services, the resident
; only needs to find a message by number and print it with DOS function 2,
; substituting %1..%9 from a list of SUBST entries (RDATA.ASM).
;
; CRLF		print a CR LF
; RPRINT	print utility message DX, substitutions at DS:SI
; RPRINT_CRIT	print critical error message DX (19-39)
; All registers are preserved.
;
MSG_CLASS	STRUC			; the class header ($M_CLASS_ID)
		DB	?
MSG_CLASS_VER	DW	?		; EXPECTED_VERSION
MSG_CLASS_COUNT DB	?		; messages in the class
MSG_CLASS	ENDS
MSG_CLASS_SZ	EQU	SIZE MSG_CLASS

MSG_ID		STRUC			; one message header ($M_ID)
MSG_ID_NUM	DW	?
MSG_ID_TXT	DW	?		; length and text, relative to the header
MSG_ID		ENDS
MSG_ID_SZ	EQU	SIZE MSG_ID

CRLF:
	MOV	DX,NEWLIN			;AC000;
RPRINT:
	PUSH	DI
	MOV	DI,OFFSET RESGROUP:RESMSG_CLASS
	JMP	SHORT PRINT_MSG
RPRINT_CRIT:
	PUSH	DI
	MOV	DI,OFFSET RESGROUP:CRITICAL_MSG_START
PRINT_MSG:
	PUSH	AX
	PUSH	BX
	PUSH	CX
	PUSH	DX
	MOV	AX,DX
	CALL	FIND_MSG
	JC	PRINT_DONE
	JCXZ	PRINT_DONE
PRINT_NEXT:
	MOV	AL,[DI]
	INC	DI
	CMP	AL,'%'
	JNZ	PRINT_CHAR
	CMP	CX,1				; %n?
	JZ	PRINT_CHAR
	MOV	BL,[DI]
	SUB	BL,'1'
	CMP	BL,9
	JAE	PRINT_CHAR
	INC	DI
	DEC	CX
	CALL	PUT_SUBST
	JMP	SHORT PRINT_LOOP
PRINT_CHAR:
	CALL	PUT_CHAR
PRINT_LOOP:
	LOOP	PRINT_NEXT
PRINT_DONE:
	POP	DX
	POP	CX
	POP	BX
	POP	AX
	POP	DI
	return

;
; Find message AX in the class table at DS:DI.  Returns DS:DI pointing at
; its text, CX its length, or carry set if the class does not have it.
;
FIND_MSG:
	MOV	CL,[DI].MSG_CLASS_COUNT
	XOR	CH,CH
	ADD	DI,MSG_CLASS_SZ
	JCXZ	FIND_NONE
FIND_NEXT:
	CMP	AX,[DI].MSG_ID_NUM
	JZ	FIND_FOUND
	ADD	DI,MSG_ID_SZ
	LOOP	FIND_NEXT
FIND_NONE:
	STC
	return
FIND_FOUND:
	ADD	DI,[DI].MSG_ID_TXT
	MOV	CL,[DI]
	INC	DI
	CLC
	return

;
; Print substitution BL (0 = %1) of the list at DS:SI.
;
PUT_SUBST:
	PUSH	CX
	PUSH	BX
	PUSH	DS
	XOR	BH,BH
	SHL	BX,1
	SHL	BX,1
	MOV	CX,WORD PTR [BX+SI].SUBST_KIND	; CL kind, CH width
	MOV	BX,[BX+SI].SUBST_ARG
	DEC	CL
	JS	PS_CHAR 			; SUBST_CHAR
	JZ	PS_HEX				; SUBST_HEX
	DEC	CL
	JZ	PS_STR				; SUBST_STR
	LDS	BX,[BX] 			; SUBST_FAR
PS_STR:
	MOV	CL,CH
	AND	CL,NOT SUBST_PAD		; at most this many characters
PS_STR_NEXT:
	MOV	AL,[BX]
	OR	AL,AL
	JZ	PS_STR_END
	CALL	PUT_CHAR
	INC	BX
	DEC	CL
	JNZ	PS_STR_NEXT
	JMP	SHORT PS_DONE
PS_STR_END:
	OR	CH,CH				; padded to the full width?
	JNS	PS_DONE
	MOV	AL,' '
PS_PAD_NEXT:
	CALL	PUT_CHAR
	DEC	CL
	JNZ	PS_PAD_NEXT
	JMP	SHORT PS_DONE
PS_HEX:					; a word as four hex digits
	MOV	BX,[BX]
	MOV	CH,4
PS_HEX_NEXT:
	MOV	CL,4
	ROL	BX,CL
	MOV	AL,BL
	AND	AL,0Fh
	ADD	AL,90h
	DAA
	ADC	AL,40h
	DAA
	CALL	PUT_CHAR
	DEC	CH
	JNZ	PS_HEX_NEXT
	JMP	SHORT PS_DONE
PS_CHAR:
	MOV	AL,[BX]
	CALL	PUT_CHAR
PS_DONE:
	POP	DS
	POP	BX
	POP	CX
	return

PUT_CHAR:					; AL to the console; AX, DX lost
	MOV	DL,AL
	MOV	AH,STD_CON_OUTPUT
	INT	int_command
	return

;
; Message retriever entry for the message services of other programs, when
; COMMAND /P keeps the parse and extended error messages on disk (INT 2Fh
; AX=122Eh DL=09h).  AX is the message number, DI the position of its class
; in COMMAND.COM.  Returns ES:DI pointing at the length and text of the
; message in MSG_BUF, or carry set and, once COMMAND.COM was opened, CX=0
; (as DISK_PROC of the message services).  CX is lost.
;
READ_DISK_PROC PROC FAR
	POP	DS				; resident; the caller's DS below
	PUSH	AX
	PUSH	BX
	PUSH	DX
	PUSH	SI
	PUSH	BP
	PUSH	DI
	MOV	BP,AX				; message number
	MOV	AX,DOS_EXTENDED_OPEN
	MOV	SI,OFFSET RESGROUP:COMSPEC
	MOV	BX,NO_CRIT_OPEN
	MOV	DX,NOT_EX_FAIL_EX_OPEN
	MOV	DI,-1				; no extended attribute list
	INT	int_command
	POP	DI
	JC	READ_DISK_RET
	MOV	BX,AX				; handle
	MOV	DX,DI				; the class header
	MOV	SI,OFFSET RESGROUP:MSG_BUF
	MOV	CX,MSG_CLASS_SZ
	CALL	READ_AT
	JC	READ_DISK_CLOSE
	CMP	[SI].MSG_CLASS_VER,EXPECTED_VERSION
	STC
	JNZ	READ_DISK_CLOSE
	MOV	AL,[SI].MSG_CLASS_COUNT
	XOR	AH,AH
	XCHG	DI,AX				; messages left
	IF	MSG_CLASS_SZ NE MSG_ID_SZ	; DX + MSG_ID_SZ: the first header
	ADD	DX,MSG_CLASS_SZ-MSG_ID_SZ
	ENDIF
READ_DISK_NEXT:
	SUB	DI,1
	JC	READ_DISK_CLOSE 		; not in the class
	ADD	DX,MSG_ID_SZ			; the next header
	MOV	CX,MSG_ID_SZ
	CALL	READ_AT
	JC	READ_DISK_CLOSE
	CMP	BP,[SI].MSG_ID_NUM
	JNZ	READ_DISK_NEXT
	ADD	DX,[SI].MSG_ID_TXT
	MOV	CX,$M_TEMP_BUF_SZ
	CALL	READ_AT 			; length and text
	MOV	DI,SI
	PUSH	DS
	POP	ES
READ_DISK_CLOSE:
	JNC	READ_DISK_FOUND
	XOR	CX,CX				; no message
	STC
READ_DISK_FOUND:
	PUSHF
	MOV	AH,DOS_CLOSE_FILE
	INT	int_command
	POPF
READ_DISK_RET:
	POP	BP
	POP	SI
	POP	DX
	POP	BX
	POP	AX
	POP	DS				; the caller's
	RET
READ_DISK_PROC ENDP

READ_AT:					; CX bytes at file position DX to DS:SI
	PUSH	DX
	PUSH	CX
	XOR	CX,CX
	MOV	AX,DOS_LSEEK_FILE
	INT	int_command
	POP	CX
	JC	READ_AT_RET
	MOV	DX,SI
	MOV	AH,DOS_READ_BYTE
	INT	int_command
READ_AT_RET:
	POP	DX
	return
assume	ds:resgroup

in_char_xlat	proc	near

	cmp	al,80h				;g see if char is above ascii 128
	jb	other_xlat			;g no - upper case math
	sub	al,80h				;g only upper 128 characters in table
	push	ds
	push	bx
	lds	bx,dword ptr com_xlat_addr+1 ;g get table address
	add	bx,2				;g skip over first word, of table
	xlat	ds:byte ptr [bx]		;g convert to upper case
	pop	bx
	pop	ds
	jmp	short in_char_xlat_end		;g we finished - exit

other_xlat:
	cmp	al,'a'                          ;g if between "a" and "z", subtract
	jb	in_char_xlat_end		;g    20h to get upper case
	cmp	al,'z'                          ;g    equivalent.
	ja	in_char_xlat_end		;g
	sub	al,20h				;g Lower-case changed to upper-case

in_char_xlat_end:

	ret

in_char_xlat	endp
;---------------------- DBCS lead byte check. this is resident code ; 3/3/KK

ITESTKANJ:					;AN000;
TestKanjR:					;AN000;  3/3/KK
	push	ds				;AN000;  3/3/KK
	push	si				;AN000;  3/3/KK
	push	ax				;AN000;  3/3/KK
	lds	si,dbcs_vector_addr		;AN000;  GET DBCS VECTOR

ktlop:						;AN000;  3/3/KK
	cmp	word ptr ds:[si],0		;AN000;  3/3/KK end of Lead Byte Table
	je	notlead 			;AN000;  3/3/KK
	pop	ax				;AN000;  3/3/KK
	push	ax				;AN000;  3/3/KK
	cmp	al, byte ptr ds:[si]		;AN000;  3/3/KK
	jb	notlead 			;AN000;  3/3/KK
	inc	si				;AN000;  3/3/KK
	cmp	al, byte ptr ds:[si]		;AN000;  3/3/KK
	jbe	islead				;AN000;  3/3/KK
	inc	si				;AN000;  3/3/KK
	jmp	short ktlop			;AN000;  3/3/KK try another range

Notlead:					;AN000;  3/3/KK
	xor	ax,ax				;AN000;  3/3/KK set zero
	jmp	short ktret			;AN000;  3/3/KK

Islead: 					;AN000;  3/3/KK
	xor	ax,ax				;AN000;  3/3/KK reset zero
	inc	ax				;AN000;  3/3/KK

ktret:						;AN000;  3/3/KK
	pop	ax				;AN000;  3/3/KK
	pop	si				;AN000;  3/3/KK
	pop	ds				;AN000;  3/3/KK
	return					;AN000;  3/3/KK


; ****************************************************************
; *
; * ROUTINE:	 RESET_MSG_POINTERS
; *
; * FUNCTION:	 Resets addresses for parse and critical error
; *		 messages in DOS via INT 2fh.  This routine
; *		 is invoked before command exits.
; *
; * INPUT:	 none
; *
; * OUTPUT:	 none
; *
; ****************************************************************

reset_msg_pointers	proc	near

assume	ds:resgroup, es:nothing

	push	es				;AN000; save used registers
	push	ax				;AN000;
	push	dx				;AN000;
	push	di				;AN000;
;AD060; mov	ah,multdos			;AN000; reset parse message pointers
;AD060; mov	al,message_2f			;AN000; call for message retriever
;AD060; mov	dl,set_parse_msg		;AN000; set up parse message address
;AD060; mov	di,pars_msg_off 		;AN000; old offset of parse messages
;AD060; mov	es,pars_msg_seg 		;AN000; old segment of parse messages
;AD060; int	2fh				;AN000; go set it

;AD060; mov	ah,multdos			;AN000; set up to call DOS through int 2fh
;AD060; mov	al,message_2f			;AN000; call for message retriever
	mov	ax,(multdos shl 8 or message_2f);AN060; reset critical message pointers
	mov	dl,set_critical_msg		;AN000; set up critical error message address
	mov	di,crit_msg_off 		;AN000; old offset of critical messages
	mov	es,crit_msg_seg 		;AN000; old segment of critical messages
	int	2fh				;AN000; go set it
	pop	di				;AN000; restore used registers
	pop	dx				;AN000;
	pop	ax				;AN000;
	pop	es				;AN000;

	ret


reset_msg_pointers	endp



CODERES ENDS
	END
