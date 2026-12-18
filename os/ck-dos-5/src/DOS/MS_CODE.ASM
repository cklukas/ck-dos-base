;	SCCSID = @(#)mscode.asm 1.2 85/07/23
;
; MSCODE.ASM -- MSDOS code
;

.xlist
.xcref
include dossym.inc
include devsym.inc
include dosseg.asm
include ifssym.inc
include fastopen.inc
include fastxxxx.inc
.cref
.list

AsmVars <Kanji, Debug>

CODE	SEGMENT BYTE PUBLIC 'CODE'

ASSUME	CS:DOSGROUP,DS:NOTHING,ES:NOTHING,SS:NOTHING

    I_need  InDos,BYTE			; TRUE => we are in dos, no interrupt
    I_need  OpenBuf,128 		; temp name buffer
    I_need  ExtErr,WORD 		; extended error code
    I_need  User_SS,WORD		; stack segment from user
    I_need  User_SP,WORD		; stack pointer from user
    I_need  DskStack,BYTE		; stack segment inside DOS
    I_need  ThisCDS,DWORD		; Currently referenced CDS pointer
    I_need  ThisDPB,DWORD		; Currently referenced DPB pointer
    I_need  Err_Table_21		; allowed return map table for errors
    I_need  FailErr,BYTE		; TRUE => system call is being failed
    I_need  ExtErr_Action,BYTE		; recommended action
    I_need  ExtErr_Class,BYTE		; error classification
    I_need  ExtErr_Locus,BYTE		; error location
    I_need  I21_Map_E_Tab,BYTE		; mapping extended error table
    I_need  User_In_AX,WORD		; initial input user AX
    I_need  FOO,WORD			; return address for dos 2f dispatch
    I_need  DTAB,WORD			; dos 2f dispatch table
    I_need  HIGH_SECTOR,WORD		; >32mb
    I_need  IFS_DRIVER_ERR,WORD 	; >32mb
    I_need  FastOpenFlg,BYTE		;
    I_need  FastSeekFlg,BYTE		;
    I_need  CURSC_DRIVE,BYTE		;
    I_need  CritPatch,WORD		; critical section patch list
    I_need  WIN386_FLAGS,BYTE		; Windows enhanced mode state
    I_need  WIN386_CRIT_SAVE,BYTE	; critical section opcode before Windows
    I_need  WIN386_DOSVARS,BYTE 	; DOSMGR patch table
    I_need  WIN386_INFO,BYTE		; Windows startup information structure
    I_need  WIN386_INSTANCE,BYTE	; instance data list
	I_need	WIN386_UMB_HEAD,WORD
	I_need	UMB_HEAD,WORD
	I_need	CONV_END_ARENA,WORD
	I_need	ENDMEM,WORD
	I_need	MSVERS,WORD
	I_need	CurrentPDB,WORD
	I_need	CKLFN_ACTIVE,BYTE
	I_need	CKLFN_SAVE_SS,WORD
	I_need	CKLFN_SAVE_SP,WORD
	I_need	CKLFN_PKT_OFF,WORD
	I_need	CKLFN_PKT_SEG,WORD
	I_need	CKLFN_RET_AX,WORD
	I_need	CKLFN_RET_CF,BYTE

BREAK <NullDev -- Driver for null device>

;
; The NUL device header is DOS data, and a device's strategy and interrupt
; entries are offsets in the segment of its header.  With the DOS code in the
; HMA they have to stay with the data, so the few bytes of the driver are
; assembled into the data.
;
CODE	ENDS
DATA	SEGMENT
procedure   SNULDEV,FAR
ASSUME DS:NOTHING,ES:NOTHING,SS:NOTHING
	OR	ES:[BX.REQSTAT],STDON	; Set done bit
entry INULDEV
	RET				; MUST NOT BE A RETURN!
EndProc SNULDEV
DATA	ENDS
CODE	SEGMENT
ASSUME	CS:DOSGROUP,DS:NOTHING,ES:NOTHING,SS:NOTHING

BREAK <AbsDRD, AbsDWRT -- INT int_disk_read, int_disk_write handlers>


TABLE	SEGMENT
Public MSC001S,MSC001E
MSC001S label byte
	IF	IBM
; Codes returned by BIOS
ERRIN:
	DB	2			; NO RESPONSE
	DB	6			; SEEK FAILURE
	DB	12			; GENERAL ERROR
	DB	4			; BAD CRC
	DB	8			; SECTOR NOT FOUND
	DB	0			; WRITE ATTEMPT ON WRITE-PROTECT DISK
ERROUT:
; DISK ERRORS RETURNED FROM INT 25 and 26
	DB	80H			; NO RESPONSE
	DB	40H			; Seek failure
	DB	2			; Address Mark not found
	DB	10H			; BAD CRC
	DB	4			; SECTOR NOT FOUND
	DB	3			; WRITE ATTEMPT TO WRITE-PROTECT DISK

NUMERR	EQU	$-ERROUT
	ENDIF
MSC001E label byte

TABLE	ENDS

;   AbsSetup - setup for abs disk functions

Procedure   AbsSetup,NEAR
	ASSUME	CS:DOSGroup,DS:NOTHING,ES:NOTHING,SS:DOSGroup
	INC	INDOS
	STI
	CLD
	PUSH	DS
	Context DS
	CALL	GETBP
	JC	errdriv 		;PM. error drive			;AN000;
	CMP	ES:[BP.dpb_FAT_size],0	; CK-DOS 5: INT 25h/26h disallowed on FAT32
	JNZ	abs_not_fat32
	MOV	[IFS_DRIVER_ERR],0207h	; DOS 7.1 error code: use INT 21h AX=7305h
	STC
	JMP	SHORT errdriv
abs_not_fat32:
	MOV	ES:[BP.dpb_free_cnt],-1 ; do not trust user at all.
	MOV	ES:[BP.dpb_x_free_cnt_hi],-1
errdriv:
	POP	DS
ASSUME	DS:NOTHING
	retc

	MOV	[HIGH_SECTOR],0 	;>32mb	from API			;AN000;
	CALL	RW32_CONVERT		;>32mb convert 32bit format to 16bit	;AN000;
	retc

	invoke	SET_RQ_SC_PARMS 	;LB. set up SC parms			;AN000;
	PUSH	DS
	PUSH	SI
	PUSH	AX
	Context DS
	MOV	SI,OFFSET DOSGROUP:OPENBUF
	MOV	[SI],AL
	ADD	BYTE PTR [SI],"A"
	MOV	WORD PTR [SI+1],003AH	; ":",0
	MOV	AX,0300H
	CLC
	INT	int_IBM 		; Will set carry if shared
	POP	AX
	POP	SI
	POP	DS
ASSUME	DS:NOTHING
	retnc
	MOV	ExtErr,error_not_supported
	return
EndProc AbsSetup

; Interrupt 25 handler.  Performs absolute disk read.
; Inputs:	AL - 0-based drive number
;		DS:BX point to destination buffer
;		CX number of logical sectors to read
;		DX starting  logical sector number (0-based)
; Outputs:	Original flags still on stack
;		Carry set
;		    AH error from BIOS
;		    AL same as low byte of DI from INT 24

	procedure   ABSDRD,FAR
	ASSUME	CS:DOSGroup,DS:NOTHING,ES:NOTHING,SS:NOTHING

	CLI
	PUSH	DS
	getdseg <DS>
ASSUME	DS:DOSGROUP
	MOV	DS:[user_SS],SS
	MOV	DS:[user_SP],SP
	ADD	DS:[user_SP],2		; the caller's SP, without the DS pushed here
	POP	DS
ASSUME	DS:NOTHING
	getdseg <SS>
ASSUME	SS:DOSGROUP
	MOV	SP,OFFSET DOSGROUP:DSKSTACK
	invoke	Save_World		      ;>32mb save all regs		;AN000;
	PUSH	ES
	CALL	AbsSetup
	JC	ILEAVE
if not ibmcopyright
; Here is a gross temporary fix to get around a serious design flaw in
;  the secondary cache.  The secondary cache does not check for media
;  changed (it should).  Hence, you can change disks, do an absolute
;  read, and get data from the previous disk.  To get around this,
;  we just won't use the secondary cache for absolute disk reads.
;                                                      -mw 8/5/88
	EnterCrit   critDisk
	MOV	[CURSC_DRIVE],-1	      ; invalidate SC			;AN000;
	LeaveCrit   critDisk
endif
	invoke	DSKREAD
TLEAVE:
	JZ	ILEAVE

	IF	IBM
; Translate the error code to ancient 1.1 codes
	PUSH	ES
	PUSH	SS			; ERRIN and ERROUT are DOS data
	POP	ES
	XOR	AH,AH			; Nul error code
	MOV	CX,NUMERR		; Number of possible error conditions
	MOV	DI,OFFSET DOSGROUP:ERRIN    ; Point to error conditions
	REPNE	SCASB
	JNZ	LEAVECODE		; Not found
	MOV	AH,ES:[DI+NUMERR-1]	; Get translation
LEAVECODE:
	POP	ES
	ENDIF
	MOV	[IFS_DRIVER_ERR],AX	;>32mb save error
	STC
ILEAVE:
	POP	ES
	invoke	Restore_World		     ;>32mb				;AN000;
	CLI
	DEC	INDOS
	MOV	AX,[IFS_DRIVER_ERR]	;>32mb restore error		;AN000;
	MOV	SP,[user_SP]		; both through SS; interrupts are off
	MOV	SS,[user_SS]
ASSUME	SS:NOTHING
	STI
	RET				; This must not be a RETURN!
EndProc ABSDRD

; Interrupt 26 handler.  Performs absolute disk write.
; Inputs:	AL - 0-based drive number
;		DS:BX point to source buffer
;		CX number of logical sectors to write
;		DX starting  logical sector number (0-based)
; Outputs:	Original flags still on stack
;		Carry set
;		    AH error from BIOS
;		    AL same as low byte of DI from INT 24

	procedure   ABSDWRT,FAR
ASSUME	DS:NOTHING,ES:NOTHING,SS:NOTHING

	CLI
	PUSH	DS
	getdseg <DS>
ASSUME	DS:DOSGROUP
	MOV	DS:[user_SS],SS
	MOV	DS:[user_SP],SP
	ADD	DS:[user_SP],2		; the caller's SP, without the DS pushed here
	POP	DS
ASSUME	DS:NOTHING
	getdseg <SS>
ASSUME	SS:DOSGROUP
	MOV	SP,OFFSET DOSGROUP:DSKSTACK
	invoke	Save_World		      ;>32mb save all regs		;AN000;

	PUSH	ES
	CALL	AbsSetup
	JC	ILEAVE

	EnterCrit   critDisk
	MOV	[CURSC_DRIVE],-1	      ; invalidate SC			;AN000;
	CALL	Fastxxx_Purge		      ; purge fatopen			;AN000;
	LeaveCrit   critDisk

	invoke	DSKWRITE
	JMP	TLEAVE
EndProc ABSDWRT

; Inputs:
;	AL = Logical unit number (A = 0)
; Function:
;	Find Drive Parameter Block
; Outputs:
;	ES:BP points to DPB
;	[THISDPB] = ES:BP
;	Carry set if unit number bad or unit is a NET device.
;		Later case sets extended error error_I24_not_supported
; No other registers altered

Procedure GETBP,NEAR
	DOSAssume   CS,<DS>,"GetBP"
	ASSUME	ES:NOTHING

	PUSH	AX
	ADD	AL,1			; No increment; need carry flag
	JC	SkipGet
	invoke	GetThisDrv
	JNC	SkipGet 		   ;PM. good drive			;AN000;
	XOR	AH,AH			   ;DCR. ax= error code 		;AN000;
	CMP	AX,error_not_dos_disk	   ;DCR. is unknown media ?		;AN000;
	JZ	SkipGet 		   ;DCR. yes, let it go 		;AN000;
	STC				   ;DCR.				;AN000;
	MOV	ExtErr,AX		   ;PM. invalid drive or Non DOS drive	;AN000;
	MOV	[IFS_DRIVER_ERR],0201H	   ;PM. other errors/unknown unit	;AN000;
SkipGet:
	POP	AX
	retc
	LES	BP,[THISCDS]
	TEST	ES:[BP.curdir_flags],curdir_isnet   ; Clears carry
	JZ	GETBP_CDS
	LES	BP,ES:[BP.curdir_ifs_hdr]	    ;IFS. if remote file	;AN000;
	TEST	ES:[BP.ifs_attribute],IFSREMOTE     ;IFS.			;AN000;
	LES	BP,[THISCDS]
	JZ	GETBP_CDS			    ;IFS. then error		;AN000;
	MOV	ExtErr,error_not_supported
	STC
	return

GETBP_CDS:
	LES	BP,ES:[BP.curdir_devptr]

	entry	GOTDPB
	DOSAssume   CS,<DS>,"GotDPB"
; Load THISDPB from ES:BP

	MOV	WORD PTR [THISDPB],BP
	MOV	WORD PTR [THISDPB+2],ES
	return
EndProc GetBP

BREAK <SYS_RET_OK SYS_RET_ERR CAL_LK ETAB_LK set system call returns>

ASSUME	SS:DOSGROUP

;
; These are the general system call exit mechanisms.  All internal system
; calls will transfer (jump) to one of these at the end.  Their sole purpose
; is to set the user's flags and set his AX register for return.
;

procedure   SYS_RETURN,NEAR
	ASSUME	DS:NOTHING,ES:NOTHING
entry	SYS_RET_OK
	invoke	FETCHI_CHECK		; TAG checking for FETCHI
	invoke	get_user_stack
	AND	[SI.user_F],NOT f_Carry ; turn off user's carry flag
	JMP	SHORT DO_RET		; carry is now clear

entry	SYS_RET_ERR
	XOR	AH,AH			; hack to allow for smaller error rets
	invoke	ETAB_LK 		; Make sure code is OK, EXTERR gets set
	CALL	ErrorMap
entry	From_GetSet
	invoke	get_user_stack
	OR	[SI.user_F],f_Carry	; signal carry to user
	STC				; also, signal internal error
DO_RET:
	MOV	[SI.user_AX],AX 	; Really only sets AH
	return

	entry	FCB_RET_OK
	entry	CPMFunc
	XOR	AL,AL
	return

	entry	FCB_RET_ERR
	XOR	AH,AH
	mov	exterr,AX
	CALL	ErrorMap
	MOV	AL,-1
	return

	entry	errorMap
	PUSH	SI
	MOV	SI,OFFSET DOSGROUP:ERR_TABLE_21
	CMP	[FAILERR],0		; Check for SPECIAL case.
	JZ	EXTENDED_NORMAL 	; All is OK.
	MOV	[EXTERR],error_FAIL_I24 ; Ooops, this is the REAL reason
	MOV	SI,OFFSET DOSGROUP:ERR_TABLE_21
EXTENDED_NORMAL:
	invoke	CAL_LK			; Set CLASS,ACTION,LOCUS for EXTERR
	POP	SI
	return

EndProc SYS_RETURN

; Inputs:
;	SI is OFFSET in DOSGROUP of CLASS,ACTION,LOCUS Table to use
;		(DS NEED not be DOSGROUP)
;	[EXTERR] is set with error
; Function:
;	Look up and set CLASS ACTION and LOCUS values for GetExtendedError
; Outputs:
;	[EXTERR_CLASS] set
;	[EXTERR_ACTION] set
;	[EXTERR_LOCUS] set  (EXCEPT on certain errors as determined by table)
; Destroys SI, FLAGS

	procedure   CAL_LK,NEAR
ASSUME	DS:NOTHING,ES:NOTHING

	PUSH	DS
	PUSH	AX
	PUSH	BX
	Context DS		; DS:SI -> Table
	MOV	BX,[EXTERR]	; Get error in BL
TABLK1:
	LODSB
	CMP	AL,0FFH
	JZ	GOT_VALS	; End of table
	CMP	AL,BL
	JZ	GOT_VALS	; Got entry
	ADD	SI,3		; Next table entry
	JMP	TABLK1

GOT_VALS:
	LODSW			; AL is CLASS, AH is ACTION
	CMP	AH,0FFH
	JZ	NO_SET_ACT
	MOV	[EXTERR_ACTION],AH     ; Set ACTION
NO_SET_ACT:
	CMP	AL,0FFH
	JZ	NO_SET_CLS
	MOV	[EXTERR_CLASS],AL      ; Set CLASS
NO_SET_CLS:
	LODSB			; Get LOCUS
	CMP	AL,0FFH
	JZ	NO_SET_LOC
	MOV	[EXTERR_LOCUS],AL
NO_SET_LOC:
	POP	BX
	POP	AX
	POP	DS
	return
EndProc CAL_LK

; Inputs:
;	AX is error code
;	[USER_IN_AX] has AH value of system call involved
; Function:
;	Make sure error code is appropriate to this call.
; Outputs:
;	AX MAY be mapped error code
;	[EXTERR] = Input AX
; Destroys ONLY AX and FLAGS

	procedure   ETAB_LK,NEAR
ASSUME	DS:NOTHING,ES:NOTHING

	PUSH	DS
	PUSH	SI
	PUSH	CX
	PUSH	BX
	Context DS
	MOV	[EXTERR],AX		; Set EXTERR with "real" error
	MOV	SI,OFFSET DOSGROUP:I21_MAP_E_TAB
	MOV	BH,AL			; Real code to BH
	MOV	BL,BYTE PTR [USER_IN_AX + 1]	; Sys call to BL
TABLK2:
	LODS	WORD PTR CS:[SI]	; the table is in the code
	CMP	AL,0FFH 		; End of table?
	JZ	NOT_IN_TABLE		; Yes
	CMP	AL,BL			; Found call?
	JZ	GOT_CALL		; Yes
	XCHG	AH,AL			; Count to AL
	XOR	AH,AH			; Make word for add
	ADD	SI,AX			; Next table entry
	JMP	TABLK2

NOT_IN_TABLE:
	MOV	AL,BH			; Restore original code
	JMP	SHORT NO_MAP

GOT_CALL:
	MOV	CL,AH
	XOR	CH,CH			; Count of valid err codes to CX
CHECK_CODE:
	LODS	BYTE PTR CS:[SI]
	CMP	AL,BH			; Code OK?
	JZ	NO_MAP			; Yes
	LOOP	CHECK_CODE
NO_MAP:
	XOR	AH,AH			; AX is now valid code
	POP	BX
	POP	CX
	POP	SI
	POP	DS
	return

EndProc ETAB_LK

BREAK <DOS 2F Handler and default NET 2F handler>

IF installed

;
; SetBad sets up info for bad functions
;
Procedure   SetBad,NEAR
	ASSUME	CS:DOSGROUP,DS:NOTHING,ES:NOTHING,SS:NOTHING
	MOV	AX,error_invalid_function	; ALL NET REQUESTS get inv func
	DosData <MOV	DS:ExtErr_LOCUS,errLoc_UNK>
	STC
	ret
EndProc SetBad
;
; BadCall is the initial routine for bad function calls
;
procedure   BadCall,FAR
	call	SetBad
	ret
EndProc BadCall
;
; OKCall always sets carry to off.
;
Procedure   OKCall,FAR
	ASSUME	CS:DOSGROUP,DS:NOTHING,ES:NOTHING,SS:NOTHING
	CLC
	ret
EndProc OKCall

; INT 2F handler works as follows:
;   PUSH    AX
;   MOV     AX,multiplex:function
;   INT     2F
;   POP     ...
; The handler itself needs to make the AX available for the various routines.

PUBLIC	Int2F
INT2F	PROC	FAR

INT2FNT:
	ASSUME	CS:DOSGROUP,DS:NOTHING,ES:NOTHING,SS:NOTHING
	STI
	CMP	AH,multNET
	JNZ	INT2FSHR
TestInstall:
	OR	AL,AL
	JZ	Leave2F
BadFunc:
	CALL	SetBad
	entry	Leave2F
	RET	2			; long return + clear flags off stack

INT2FSHR:
	CMP	AH,multSHARE		; is this a share request
	JZ	TestInstall		; yes, check for installation

INT2FNLS:
	CMP	AH,NLSFUNC		; is this a DOS 3.3 NLSFUNC request
	JZ	TestInstall		; yes check for installation

INT2FDOS:
	ASSUME	CS:DOSGROUP,DS:NOTHING,ES:NOTHING,SS:NOTHING
	CMP	AH,multDOS
	JNZ	INT2FWIN
	JMP	DispatchDOS
INT2FWIN:
	CMP	AH,multWIN386		; Windows startup/exit broadcasts and
	JNZ	INT2FCKDOS		; the DOSMGR callouts
	JMP	Win386_2F
INT2FCKDOS:
	CMP	AH,0CEh			; CK-DOS 5 internal multiplex (signature BX='CK')
	JNZ	INT2FEND_J
	CMP	BX,434Bh		; 'CK'
	JNZ	INT2FEND_J
	CMP	AL,00h			; CE00h: probe LFN kernel cache hook
	JZ	INT2FCK_PROBE
	CMP	AL,04h			; CE04h: set/clear CKLFN_ACTIVE (DL=0/1)
	JZ	INT2FCK_SETACT
	CMP	AL,06h			; CE01h..CE03h, CE05h..CE06h: cached dir/FAT/alloc
	JBE	INT2FCK_DISK
	CMP	AL,10h			; CE10h: publish late-claimed UMB_HEAD (CX) / CONV_END_ARENA (DX)
	JZ	INT2FCK_UMB_J
	CMP	AL,11h			; CE11h: CONFIG.SYS VERSION=x.yy -> set MSVERS (CL=maj, CH=min)
	JZ	INT2FCK_VER_J
INT2FEND_J:
	JMP	INT2FEND
INT2FCK_UMB_J:
	JMP	INT2FCK_UMB
INT2FCK_VER_J:
	JMP	INT2FCK_VER

INT2FCK_PROBE:
	PUSH	BP
	MOV	BP,SP
	AND	WORD PTR [BP+6],NOT 1	; CF = 0
	POP	BP
	MOV	AX,4F4Bh		; 'OK'
	MOV	CX,0100h		; v1.00
	MOV	DX,000Fh		; cached dir R/W + FAT32 + alloc + nextclus + geom
	IRET

INT2FCK_SETACT:
	PUSH	DS
	getdseg <DS>
ASSUME	DS:DOSGROUP
	MOV	DS:[CKLFN_ACTIVE],DL
	POP	DS
ASSUME	DS:NOTHING
	PUSH	BP
	MOV	BP,SP
	AND	WORD PTR [BP+6],NOT 1	; CF = 0
	POP	BP
	XOR	AX,AX
	IRET

INT2FCK_DISK:
	CLI
	PUSH	DS
	getdseg <DS>
ASSUME	DS:DOSGROUP
	CMP	DS:[INDOS],0
	JZ	INT2FCK_DSK_OK
	POP	DS
ASSUME	DS:NOTHING
	STI
	PUSH	BP
	MOV	BP,SP
	OR	WORD PTR [BP+6],1	; CF = 1 (busy)
	POP	BP
	MOV	AX,5
	IRET

INT2FCK_DSK_OK:
ASSUME	DS:DOSGROUP
	POP	DS:[CKLFN_PKT_SEG]	; caller's original DS
	MOV	DS:[CKLFN_PKT_OFF],SI
	MOV	DS:[CKLFN_SAVE_SS],SS
	MOV	DS:[CKLFN_SAVE_SP],SP
	INC	DS:[INDOS]
	MOV	SI,DS
	MOV	SS,SI
ASSUME	SS:DOSGROUP
	MOV	SP,OFFSET DOSGROUP:DSKSTACK
	PUSH	BX
	PUSH	CX
	PUSH	DX
	PUSH	WORD PTR DS:[CKLFN_PKT_OFF]
	PUSH	DI
	PUSH	BP
	PUSH	ES
	STI
	invoke	CKLFN_KERNEL_DISPATCH
	CLI
	MOV	DS:[CKLFN_RET_AX],AX
	MOV	AL,0
	ADC	AL,0
	MOV	DS:[CKLFN_RET_CF],AL
	DEC	DS:[INDOS]
	POP	ES
	POP	BP
	POP	DI
	POP	SI
	POP	DX
	POP	CX
	POP	BX
	MOV	SP,DS:[CKLFN_SAVE_SP]
	MOV	SS,DS:[CKLFN_SAVE_SS]
ASSUME	SS:NOTHING
	PUSH	BP
	MOV	BP,SP
	AND	WORD PTR [BP+6],NOT 1
	CMP	DS:[CKLFN_RET_CF],0
	JZ	INT2FCK_CF_OK
	OR	WORD PTR [BP+6],1
INT2FCK_CF_OK:
	POP	BP
	MOV	AX,DS:[CKLFN_RET_AX]
	MOV	DS,DS:[CKLFN_PKT_SEG]
ASSUME	DS:NOTHING
	IRET

INT2FCK_VER:
	CMP	CL,1
	JB	INT2FEND
	CMP	CL,99
	JA	INT2FEND
	CMP	CH,99
	JA	INT2FEND
	PUSH	DS
	PUSH	ES
	getdseg <DS>
ASSUME	DS:DOSGROUP
	MOV	DS:[MSVERS],CX
	MOV	AX,DS:[CurrentPDB]
	OR	AX,AX
	JZ	INT2FCK_VER_OK
	MOV	ES,AX
	MOV	ES:[PDB_Version],CX
INT2FCK_VER_OK:
	MOV	AX,4F4Bh		; 'OK'
	POP	ES
	POP	DS
ASSUME	DS:NOTHING
	IRET
INT2FCK_UMB:
	PUSH	DS
	getdseg <DS>
ASSUME	DS:DOSGROUP
	CMP	DS:[UMB_HEAD],0
	JNE	INT2FCK_DONE
	OR	CX,CX
	JZ	INT2FCK_DONE
	MOV	DS:[UMB_HEAD],CX
	MOV	DS:[CONV_END_ARENA],DX
	MOV	DS:[ENDMEM],DX
	MOV	AX,4F4Bh		; 'OK'
INT2FCK_DONE:
	POP	DS
ASSUME	DS:NOTHING
	IRET
INT2FEND:
	IRET				; This assume that we are at the head
					; of the list
INT2F	ENDP

BREAK <Windows 386 enhanced mode: INT 2Fh AX=1605h, 1606h, 1607h>

;
; WIN386's DOSMGR virtual device patches an MS-DOS 3.x/4.x kernel by byte
; pattern.  A kernel that reports version 5 is instead asked to cooperate:
;
;   AX=1605h	Windows startup broadcast.  DX bit 0 clear announces 386
;		enhanced mode.	Every handler links the ES:BX it was handed into
;		its own startup-information structure and answers with that, so
;		DOS, the last handler, ends up at the head of the chain.  The
;		structure names the kernel data that belongs to one virtual
;		machine rather than to the system (WIN386_INSTANCE).
;   AX=1606h	Windows exit broadcast.  Undoes what AX=1607h CX=1 changed.
;   AX=1607h	BX=0015h (the DOSMGR device identifier):
;		CX=0  query instance processing: CX=1, DX=0, ES:BX = patch
;		      table (WIN386_DOSVARS)
;		CX=1  set the patches DX asks for: BX = patches applied,
;		      DX:AX = A2AB:B97C
;		CX=2  remove patches: CX=0, nothing else
;		CX=3  size of a DOS structure; DX bit 0 asks for one CDS entry
;		CX=4  instanced structures: not answered, CX=DX=0, which leaves
;		      DOSMGR to instance the CDS, SFT links and the SDA itself
;		CX=5  size of the device driver at ES:DI: not known, AX=CX=DX=0
;
; Everything else on this multiplex number returns unchanged.  DS is not
; DOSGROUP here; the DOS data is addressed through DosDSeg.
;
WIN386_SIG_AX	EQU	0B97Ch
WIN386_SIG_DX	EQU	0A2ABh

Win386_2F:
	ASSUME	CS:DOSGROUP,DS:NOTHING,ES:NOTHING,SS:NOTHING
	CMP	AL,05h
	JE	Win386_Startup
	CMP	AL,06h
	JE	Win386_Exit
	CMP	AL,07h
	JNE	Win386_Done
	CMP	BX,0015h
	JE	Win386_DOSMGR
Win386_Done:
	IRET

Win386_Startup:
	TEST	DL,1			; standard mode has no virtual machines
	JNZ	Win386_Done
	PUSH	DS
	getdseg <DS>
ASSUME	DS:DOSGROUP
	OR	DS:[WIN386_FLAGS],WIN386_RUNNING
	MOV	WORD PTR DS:[WIN386_INFO+2],BX	; SIS_Next_Dev_Ptr
	MOV	WORD PTR DS:[WIN386_INFO+4],ES
	MOV	WORD PTR DS:[WIN386_INFO+16],DS	; SIS_Instance_Data_Ptr segment
	PUSH	SI
	PUSH	CX
	MOV	SI,OFFSET DOSGROUP:WIN386_INSTANCE
	MOV	CX,WIN386_INSTANCE_COUNT
Win386_SegLoop:
	MOV	DS:[SI+2],DS		; items live in the DOS data segment
	ADD	SI,6
	LOOP	Win386_SegLoop
	POP	CX
	POP	SI
	PUSH	DS
	POP	ES
	MOV	BX,OFFSET DOSGROUP:WIN386_INFO
	POP	DS
ASSUME	DS:NOTHING
	IRET

Win386_Exit:
	TEST	DL,1
	JNZ	Win386_Done
	DosData <TEST	DS:[WIN386_FLAGS],WIN386_CRIT>
	JZ	Win386_ExitFlags
	PUSH	AX
	DosData <MOV	AL,DS:[WIN386_CRIT_SAVE]>
	CALL	Win386_SetCrit
	POP	AX
Win386_ExitFlags:
	DosData <MOV	DS:[WIN386_FLAGS],0>
	IRET

Win386_DOSMGR:
	OR	CX,CX
	JNZ	Win386_Not0
	INC	CX			; DOS supplies instance data and offsets
	XOR	DX,DX
	DosData <MOV	BX,DS:[UMB_HEAD]>
	OR	BX,BX
	JNZ	Win386_HaveUMB
	DEC	BX			; no upper memory arenas: FFFFh
Win386_HaveUMB:
	DosData <MOV	DS:[WIN386_UMB_HEAD],BX>
	getdseg <ES>
	MOV	BX,OFFSET DOSGROUP:WIN386_DOSVARS
	IRET
Win386_Not0:
	CMP	CX,1
	JNE	Win386_Not1
;
; Set patches.	Bit 0: signal the critical sections (INT 2Ah AH=80h/81h), by
; the same patch the sharer and the redirector apply.  Bit 1: leave USER_ID
; alone on INT 21h entry, so every virtual machine keeps the identity DOSMGR
; gave it.  Bits 2-4 (polling console read, stack-fault trap, disk change
; notification) need no change here: console input already polls through
; STATCHK with INT 28h, and there is no code to patch for the other two.
;
	TEST	DL,1
	JZ	Win386_NoCrit
	DosData <TEST	DS:[WIN386_FLAGS],WIN386_CRIT>
	JNZ	Win386_NoCrit
	PUSH	BX
	DosData <MOV	BX,WORD PTR DS:[CritPatch]>
	MOV	AL,CS:[BX]		; the patch points are code
	POP	BX
	DosData <MOV	DS:[WIN386_CRIT_SAVE],AL>
	MOV	AL,50h			; PUSH AX
	CALL	Win386_SetCrit
	DosData <OR	DS:[WIN386_FLAGS],WIN386_CRIT>
Win386_NoCrit:
	TEST	DL,2
	JZ	Win386_NoUID
	DosData <OR	DS:[WIN386_FLAGS],WIN386_KEEP_UID>
Win386_NoUID:
	MOV	BX,DX
	AND	BX,001Fh
	XOR	CX,CX
Win386_Signed:
	MOV	AX,WIN386_SIG_AX
	MOV	DX,WIN386_SIG_DX
	IRET
Win386_Not1:
	CMP	CX,3
	JNE	Win386_Not3
	TEST	DL,1
	JZ	Win386_Zero
	MOV	CX,SIZE curdir_list
	JMP	Win386_Signed
Win386_Not3:
	CMP	CX,2
	JE	Win386_Zero
	CMP	CX,4
	JE	Win386_ZeroDX
	CMP	CX,5
	JNE	Win386_Ret
	XOR	AX,AX
Win386_ZeroDX:
	XOR	DX,DX
Win386_Zero:
	XOR	CX,CX
Win386_Ret:
	IRET

;
; Store AL at every address CritPatch lists.
;
Win386_SetCrit:
	PUSH	BX
	PUSH	SI
	MOV	SI,OFFSET DOSGROUP:CritPatch
Win386_CritLoop:
	DosData <MOV	BX,DS:[SI]>
	OR	BX,BX
	JZ	Win386_CritEnd
	MOV	CS:[BX],AL		; code, where it runs
	INC	SI
	INC	SI
	JMP	Win386_CritLoop
Win386_CritEnd:
	POP	SI
	POP	BX
	RET

DispatchDOS:
	PUSH	CS:FOO			; push return address
	PUSH	CS:DTab 		; push table address
	PUSH	AX			; push index
	PUSH	BP
	MOV	BP,SP
; stack looks like:
;   0	BP
;   2	DISPATCH
;   4	TABLE
;   6	RETURN
;   8	LONG-RETURN
;   c	FLAGS
;   e	AX

	MOV	AX,[BP+0Eh]		; get AX value
	POP	BP
	Invoke	TableDispatch
	JMP	BadFunc 		; return indicates invalid function

Procedure   INT2F_etcetera,NEAR
	entry	DosGetGroup
	getdseg <DS>
	return

	entry	DOSInstall
	MOV	AL,0FFh
	return
EndProc INT2F_etcetera

ENDIF
;Input: same as ABSDRD and ABSDWRT
;	 ES:BP -> DPB
;Functions: convert 32bit absolute RW input parms to 16bit input parms
;Output: carry set when CX=-1 and drive is less then 32mb
;	 carry clear, parms ok
;
Procedure   RW32_CONVERT,NEAR
	ASSUME	CS:DOSGROUP,DS:NOTHING,ES:NOTHING,SS:NOTHING
	CMP	CX,-1			     ;>32mb  new format ?		;AN000;
	JZ	new32format		     ;>32mb  yes			;AN000;
	PUSH	AX			     ;>32mb  save ax			;AN000;
	PUSH	DX			     ;>32mb  save dx			;AN000;
	MOV	AX,ES:[BP.dpb_max_cluster]   ;>32mb  get max cluster #		;AN000;
	MOV	DL,ES:[BP.dpb_cluster_mask]  ;>32mb				;AN000;
	CMP	DL,0FEH 		     ;>32mb  removable ?		;AN000;
	JZ	letold			     ;>32mb  yes			;AN000;
	INC	DL			     ;>32mb				;AN000;
	XOR	DH,DH			     ;>32mb  dx = sector/cluster	;AN000;
	MUL	DX			     ;>32mb  dx:ax= max sector #	;AN000;
	OR	DX,DX			     ;>32mb  > 32mb ?			;AN000;
letold:
	POP	DX			     ;>32mb  retore dx			;AN000;
	POP	AX			     ;>32mb  restore ax 		;AN000;
	JZ	old_style		     ;>32mb  no 			;AN000;
	DosData <MOV	DS:[IFS_DRIVER_ERR],0207H>	;>32mb  error			;AN000;
	STC				     ;>32mb				;AN000;
	return				     ;>32mb				;AN000;
new32format:
	MOV	DX,WORD PTR [BX.SECTOR_RBA+2];>32mb				;AN000;
	DosData <MOV	DS:[HIGH_SECTOR],DX>	;>32mb				;AN000;
	MOV	DX,WORD PTR [BX.SECTOR_RBA]  ;>32mb				;AN000;
	MOV	CX,[BX.ABS_RW_COUNT]	     ;>32mb				;AN000;
	LDS	BX,[BX.BUFFER_ADDR]	     ;>32mb				;AN000;
old_style:				     ;>32mb				;AN000;
	CLC				     ;>32mb				;AN000;
	return				     ;>32mb				;AN000;
EndProc RW32_CONVERT


;Input: None
;Functions: Purge Fastopen/seek Cache Buffers
;Output: None
;
;
Procedure   Fastxxx_Purge,NEAR
	ASSUME	CS:DOSGROUP,DS:NOTHING,ES:NOTHING,SS:NOTHING
	PUSH	AX			      ; save regs.			;AN000;
	PUSH	SI								;AN000;
	PUSH	DX								;AN000;
	DosData <TEST	DS:FastSeekflg,Fast_yes>	; fastseek installed ?		;AN000;
	JZ	topen			      ; no				;AN000;
	MOV	AH,FastSeek_ID		      ; set fastseek id 		;AN000;
	JMP	SHORT dofast		      ; 				;AN000;
topen:
	DosData <TEST	DS:FastOpenflg,Fast_yes>	; fastopen installed ?		;AN000;
	JZ	nofast			      ; no				;AN000;
	MOV	AH,FastOpen_ID		      ; set fastseek installed		;AN000;
dofast:
	MOV	AL,FONC_purge		      ; purge				;AN000;
	MOV	DL,ES:[BP.dpb_drive]	      ; set up drive number		;AN000;
	invoke	Fast_Dispatch		      ; call fastopen/seek		;AN000;
nofast:
	POP	DX								;AN000;
	POP	SI			      ; restore regs			;AN000;
	POP	AX			      ; 				;AN000;

	return				      ; exit				;AN000;
EndProc Fastxxx_Purge

CODE	ENDS
