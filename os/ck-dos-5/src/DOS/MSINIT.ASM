;	SCCSID = @(#)msinit.asm 1.2 85/07/23
; TITLE MSINIT.ASM -- MS-DOS INITIALIZATION CODE
; AN000 version 4.0 Jan. 1988
; AN007 PTM 3957 - fake version for IBMCACHE.COM
; AN008 PTM 4070 - fake version for MS WINDOWS
include sysvar.inc
include doscntry.inc
include fastopen.inc

	I_need	DMAAdd,DWORD		; current dma address
	I_need	DPBHead,DWORD		; long pointer to DPB chain
	I_need	SFT_Addr,DWORD		; pointer to open file list
	I_need	NumIO,BYTE		; number of physical drives
	I_need	BuffHead,DWORD		; pointer to buffer chain
	I_need	EndMem,WORD		; first unavailable address in memory
	I_need	CurrentPDB,WORD 	; current process ID
	I_need	CreatePDB,BYTE		; TRUE => create a new PDB
	I_need	Arena_Head,WORD 	; paragraph address of head of arena
	I_need	sfTabl,BYTE		; internal file table
	I_need	SysInitVar,BYTE 	; label for internal structures
	I_need	NulDev,DWORD		; long pointer to device chain
	I_need	BCon,DWORD		; pointer to console device
	I_need	BClock,DWORD		; pointer to clock device
	I_need	CallUnit,BYTE		; unit field in dd packet
	I_need	CallBPB,DWORD		; returned BPB from DD
	I_need	Maxsec,WORD
	I_need	Dskchret,BYTE
	I_need	Devcall,BYTE
	i_need	Header,BYTE
	I_need	JShare,DWORD
	I_need	COUNTRY_CDPG,BYTE	 ; country info table, DOS 3.3
	I_need	SysInitTable,BYTE	 ; sys init table for SYSINIT
	I_need	FastOpenTable,BYTE	 ; table for FASTOPEN
	I_need	FETCHI_TAG,WORD 	 ; TAG CHECK
	I_need	SETVER_TAB,DWORD	 ; pointer to SETVER table
	EXTRN	DEFAULT_SETVER_TABLE:BYTE
	EXTRN	CALL5_HMA_JMP:BYTE
	I_need	DOS_FLAG,BYTE
	I_need	A20_FIXUP_OFF,WORD
	I_need	UMB_HEAD,WORD
	I_need	CONV_END_ARENA,WORD
	I_need	DOS_TEMP_SIZE_BYTES,WORD
	I_need	LOW_STUB_SEG,WORD
	I_need	INDOS,BYTE
	I_need	THISDPB,DWORD
	I_need	THISSFT,DWORD
	I_need	CURBUF,DWORD
	I_need	LastBuffer,DWORD
	I_need	DEVPT,DWORD
	I_need	PJFN,DWORD
	I_need	CONSft,DWORD
	I_need	CDSADDR,DWORD
	I_need	CDSCOUNT,BYTE
	I_need	HASHINITVAR,WORD	 ; hash table variables       ;AN000;
	I_need	Packet_Temp,WORD	 ; used for initial Hash table;AN000;
	I_need	BUF_HASH_PTR,DWORD	 ; used for initial Hash table;AN000;
	I_need	SWAP_ALWAYS_AREA,DWORD	 ; swap always area addr    ;AN000;
	I_need	SWAP_ALWAYS_AREA_LEN,WORD; swap always area length  ;AN000;
	I_need	SWAP_IN_DOS,DWORD	 ; swap in dos area	    ;AN000;
	I_need	SWAP_IN_DOS_LEN,WORD	 ; swap in dos area length  ;AN000;
	I_need	SWAP_AREA_LEN,WORD	 ; swap area length	    ;AN000;
	I_need	SWAP_START,BYTE 	 ; swap start addr	    ;AN000;
	I_need	SWAP_ALWAYS,BYTE	 ; swap always addr	    ;AN000;
	I_need	Hash_Temp,WORD		 ; temporary Hash table     ;AN000;

CODE		SEGMENT BYTE PUBLIC 'CODE'
	Extrn	IRETT:NEAR,INT2F:NEAR,CALL_ENTRY:NEAR,QUIT:NEAR
	Extrn	COMMAND:NEAR,ABSDRD:NEAR,ABSDWRT:NEAR
	Extrn	DIVOV:NEAR,Stay_resident:NEAR
	Extrn	CtrlCBack:NEAR,Int24Back:NEAR
	PUBLIC	DOS_RELOC_ENTRY

;
; First bytes of the DOS code.  Everything below DosDataEnd is DOS data
; (START, CONSTANTS, DATA, TABLE); with DOS=HIGH that part stays in
; conventional memory and only the code runs in the HMA.  DosDSeg holds the
; segment of the DOS data; the code reaches its data through it (getdseg,
; DosData in DOSMAC.INC) and never through CS.
;
; In the HMA the resident code of IO.SYS (Bios_Code, FFFF:00E0h on) takes
; the place of the DOS data, which is not copied there, and of the gap up
; to DosCodeStart.  SYSINIT puts it there only when it ends below
; DosCodeStart; in conventional memory the gap is left out.
;
BIOS_HMA_GAP	EQU	0B00h		; CK-DOS 5: room for LBA+FAT32 Bios_Code in HMA
	PUBLIC	DosDataEnd, DosCodeStart, DosDSeg, LowExecGo, LowA20Iret
	PUBLIC	LowInt23, LowInt24, LowInt28
DosDataEnd	LABEL	BYTE
	DB	BIOS_HMA_GAP DUP (0)
DosCodeStart	LABEL	BYTE
DosDSeg 	DW	0
LowExecGo	DW	LS_OFF_EXEC_REL,0	; the ways out with A20 off
LowA20Iret	DW	LS_OFF_A20IRET_REL,0
LowInt23	DW	LS_OFF_INT23_REL,0	; the interrupts a program answers;
LowInt24	DW	LS_OFF_INT24_REL,0	; DOSINIT sets all the segments
LowInt28	DW	LS_OFF_INT28_REL,0

; ---------------------------------------------------------------------------
; Permanent Low-Memory Interrupt & HMA Entry Stub (copied to 028Ch:0)
; ---------------------------------------------------------------------------
LOW_STUB_TEMPLATE LABEL BYTE
	DB	0			; +00h LS_A20_ACTIVE (1 when DOS in HMA)
	DB	0			; +01h pad
	DW	0			; +02h segment of the DOS data
	DD	0			; +04h LS_XMS_ENTRY
	DW	0FFFFh,0FFFFh		; +08h LS_HMA_NEXT, FFFFh: a pointer

; A program or a TSR answers INT 23h, 24h and 28h, and may have turned A20
; off when it returns: the kernel has them issued here, in low memory.
; INT 23h and 24h come and go by a jump, for the stack below the interrupt
; belongs to their interface.
LS_INT28:				; +0Ch, called
	INT	28h
	CALL	LS_ENSURE_A20		; +0Eh, called by EnsureA20 of IO.SYS
	RETF

LS_INT23:
	INT	23h
	CALL	LS_ENSURE_A20
	DB	0EAh
	DW	OFFSET DOSGROUP:CtrlCBack
LS_SEG_INT23 LABEL BYTE
	DW	0

LS_INT24:
	INT	24h
	CALL	LS_ENSURE_A20
	DB	0EAh
	DW	OFFSET DOSGROUP:Int24Back
LS_SEG_INT24 LABEL BYTE
	DW	0

; Turns A20 on.  Preserves all registers and flags.
LS_ENSURE_A20:
	PUSHF
	CLI				; an interrupt that uses DOS between the
	CMP	BYTE PTR CS:[0000h],0	; test and the enable would enable twice
	JE	LS_A20_POPF
;
; A20 state by wrap test, as MS-DOS 5 does: with A20 off FFFF:0090 is
; 0000:0080.  A port 92h read is no evidence here: Windows 386 enhanced
; mode wraps the HMA of a virtual machine by paging and expects DOS to ask
; the XMS driver (which Windows hooks) for a local enable.
;
	PUSH	AX
	PUSH	SI
	PUSH	DS
	PUSH	ES
	XOR	SI,SI
	MOV	DS,SI
	DEC	SI
	MOV	ES,SI
	MOV	SI,6			; four words
LS_A20_CMP:
	MOV	AX,DS:[SI+0080h]
	CMP	AX,ES:[SI+0090h]
	JNE	LS_A20_POP
	DEC	SI
	DEC	SI
	JNS	LS_A20_CMP
	MOV	AH,05h			; XMS local enable A20
	CALL	LS_XMS
LS_A20_POP:
	POP	ES
	POP	DS
	POP	SI
	POP	AX
LS_A20_POPF:
	POPF
LS_A20_RET:
	RET

; Takes the kernel's local enable of A20 back.
LS_A20_OFF:
	CMP	BYTE PTR CS:[0000h],0
	JE	LS_A20_RET
	PUSH	AX
	MOV	AH,06h			; XMS local disable A20
	CALL	LS_XMS
	POP	AX
	RET

; The driver may enable interrupts, and this can be the DOS stack: while it
; switches, DOS is in use.  Returns with interrupts off.
LS_XMS:
	PUSH	BX
	PUSH	DS
	MOV	DS,CS:[0002h]
	ASSUME	DS:DOSGROUP
	INC	[INDOS]
	CALL	DWORD PTR CS:[0004h]
	CLI
	DEC	[INDOS]
	POP	DS
	ASSUME	DS:NOTHING
	POP	BX
	RET

; The start of a program, from exec_go with its registers, on the DOS stack,
; interrupts off.
; MS-DOS 5 starts every program with A20 off: the unpacker that EXEPACK and
; others put in front of a program counts on addresses that wrap at 1 MB.
LS_EXEC_GO:
	CALL	LS_A20_OFF
	MOV	SS,AX			; set up user's stack
	MOV	SP,DI			; and SP
	STI
	PUSH	DS			; fake long call to entry
	PUSH	SI
	MOV	ES,DX			; set up proper seg registers
	MOV	DS,DX
	MOV	AX,BX			; set up proper AX
	RETF

LS_A20IRET:
	CALL	LS_A20_OFF
LS_IRET:
	IRET

LS_DIVOV:
	CALL	LS_ENSURE_A20
	DB	0EAh
	DW	OFFSET DOSGROUP:DIVOV
LS_SEG_DIVOV LABEL BYTE
	DW	0

LS_QUIT:
	CALL	LS_ENSURE_A20
	DB	0EAh
	DW	OFFSET DOSGROUP:QUIT
LS_SEG_QUIT LABEL BYTE
	DW	0

LS_COMMAND:
	CALL	LS_ENSURE_A20
	DB	0EAh
	DW	OFFSET DOSGROUP:COMMAND
LS_SEG_COMMAND LABEL BYTE
	DW	0

LS_ABSDRD:
	CALL	LS_ENSURE_A20
	DB	0EAh
	DW	OFFSET DOSGROUP:ABSDRD
LS_SEG_ABSDRD LABEL BYTE
	DW	0

LS_ABSDWRT:
	CALL	LS_ENSURE_A20
	DB	0EAh
	DW	OFFSET DOSGROUP:ABSDWRT
LS_SEG_ABSDWRT LABEL BYTE
	DW	0

LS_STAY:
	CALL	LS_ENSURE_A20
	DB	0EAh
	DW	OFFSET DOSGROUP:Stay_resident
LS_SEG_STAY LABEL BYTE
	DW	0

LS_CALL5:
	CALL	LS_ENSURE_A20
	DB	0EAh
	DW	OFFSET DOSGROUP:CALL_ENTRY
LS_SEG_CALL5 LABEL BYTE
	DW	0

LS_INT2F:
	CALL	LS_ENSURE_A20
	CMP	AX,4A01h
	JE	LS_HMA_QUERY
	CMP	AX,4A02h
	JE	LS_HMA_ALLOC
	DB	0EAh
	DW	OFFSET DOSGROUP:INT2F
LS_SEG_INT2F LABEL BYTE
	DW	0

; INT 2Fh AX=4A01h/4A02h, as MS-DOS 5 answers them.  ES:DI is the first free
; byte of the HMA, FFFFh:FFFFh when DOS is not in the HMA or it is used up.
; 4A01h returns in BX the bytes from there to the end of the HMA (0 if
; none); 4A02h rounds BX up to a paragraph, allocates that much and returns
; the block in ES:DI, or FFFFh:FFFFh with BX unchanged if it does not fit.
LS_HMA_QUERY:
	LES	DI,DWORD PTR CS:[0008h]
	MOV	BX,DI
	INC	BX
	JZ	LS_HMA_RET		; none: BX = 0
	NEG	BX
	INC	BX			; 10000h - DI
LS_HMA_RET:
	IRET

LS_HMA_ALLOC:
	LES	DI,DWORD PTR CS:[0008h]
	CMP	DI,0FFFFh
	JE	LS_HMA_RET
	PUSH	AX
	MOV	AX,DI
	NEG	AX			; bytes free
	CMP	BX,AX
	POP	AX
	JA	LS_HMA_FULL
	ADD	BX,0Fh
	AND	BX,0FFF0h
	ADD	CS:[0008h],BX
	JNZ	LS_HMA_RET
	MOV	WORD PTR CS:[0008h],0FFFFh
	IRET
LS_HMA_FULL:
	MOV	DI,0FFFFh
	IRET

LOW_STUB_END LABEL BYTE

LS_OFF_IRET_REL    EQU (LS_IRET - LOW_STUB_TEMPLATE)
LS_OFF_EXEC_REL    EQU (LS_EXEC_GO - LOW_STUB_TEMPLATE)
LS_OFF_A20IRET_REL EQU (LS_A20IRET - LOW_STUB_TEMPLATE)
LS_OFF_INT23_REL   EQU (LS_INT23 - LOW_STUB_TEMPLATE)
LS_OFF_INT24_REL   EQU (LS_INT24 - LOW_STUB_TEMPLATE)
LS_OFF_INT28_REL   EQU (LS_INT28 - LOW_STUB_TEMPLATE)
LS_OFF_DIVOV_REL   EQU (LS_DIVOV - LOW_STUB_TEMPLATE)
LS_OFF_QUIT_REL    EQU (LS_QUIT - LOW_STUB_TEMPLATE)
LS_OFF_CMD_REL     EQU (LS_COMMAND - LOW_STUB_TEMPLATE)
LS_OFF_ABSDRD_REL  EQU (LS_ABSDRD - LOW_STUB_TEMPLATE)
LS_OFF_ABSDWRT_REL EQU (LS_ABSDWRT - LOW_STUB_TEMPLATE)
LS_OFF_STAY_REL    EQU (LS_STAY - LOW_STUB_TEMPLATE)
LS_OFF_CALL5_REL   EQU (LS_CALL5 - LOW_STUB_TEMPLATE)
LS_OFF_INT2F_REL   EQU (LS_INT2F - LOW_STUB_TEMPLATE)

LS_SEG_INT23_REL   EQU (LS_SEG_INT23 - LOW_STUB_TEMPLATE)
LS_SEG_INT24_REL   EQU (LS_SEG_INT24 - LOW_STUB_TEMPLATE)
LS_SEG_DIVOV_REL   EQU (LS_SEG_DIVOV - LOW_STUB_TEMPLATE)
LS_SEG_QUIT_REL    EQU (LS_SEG_QUIT - LOW_STUB_TEMPLATE)
LS_SEG_CMD_REL     EQU (LS_SEG_COMMAND - LOW_STUB_TEMPLATE)
LS_SEG_ABSDRD_REL  EQU (LS_SEG_ABSDRD - LOW_STUB_TEMPLATE)
LS_SEG_ABSDWRT_REL EQU (LS_SEG_ABSDWRT - LOW_STUB_TEMPLATE)
LS_SEG_STAY_REL    EQU (LS_SEG_STAY - LOW_STUB_TEMPLATE)
LS_SEG_CALL5_REL   EQU (LS_SEG_CALL5 - LOW_STUB_TEMPLATE)
LS_SEG_INT2F_REL   EQU (LS_SEG_INT2F - LOW_STUB_TEMPLATE)
LOW_STUB_LEN       EQU (LOW_STUB_END - LOW_STUB_TEMPLATE)
LOW_STUB_PARAS     EQU 12h		; DOSINIT reserves them
	IF	LOW_STUB_LEN GT LOW_STUB_PARAS*16
	DW	LOW_STUB_TOO_LONG	; (undefined: stops the build)
	ENDIF

; ---------------------------------------------------------------------------
; DOS_RELOC_ENTRY -- Far-called via TEMP_DOS_SEG:0003h from SYSINIT
;   In:  AX    = target DOSGROUP segment (0FFFFh for HMA, else low MEMHI)
;        BX    = final ENDMEM paragraph
;        CX:DX = XMS entry point (seg:off, 0:0 if none)
;        SI    = UMB_HEAD (0 if none)
;        DI    = CONV_END_ARENA (0 if none)
;        ES    = with AX = 0FFFFh: conventional segment for the DOS data
;   Out: CX    = bytes used at the conventional segment: the DOS data and,
;                unless AX = 0FFFFh, the code and the boot DPBs behind it
;        DX    = OFFSET DosCodeStart
;
; The DOS data (everything below DosDataEnd) goes to the conventional
; segment, at AX or ES; the code follows it there without the gap in front
; of DosCodeStart, its segment chosen to match.  With AX = 0FFFFh the code
; (and the CALL 5 entry at FFFF:00D0h) is copied to the HMA and runs there,
; and the DOS data is used from the copy at ES:0000.  A program that
; follows INT 21h AH=52h, the NUL device header or the swappable data area
; then stays below 1 MB, and Windows 386 enhanced mode finds the DOS data
; where it can instance it.
; The boot DPBs behind the kernel are used in the HMA.
;
; Every far pointer of the kernel into itself is corrected here by its
; offset: below DosCodeStart it gets the data segment, else the code segment.
; ---------------------------------------------------------------------------
DOS_RELOC_ENTRY PROC FAR
	ASSUME	CS:DOSGROUP,DS:NOTHING,ES:NOTHING,SS:NOTHING
	PUSH	BP
	PUSH	DS
	PUSH	ES			; [BP+12] segment for the DOS data (HMA)
	PUSH	SI			; [BP+10] UMB_HEAD
	PUSH	DI			; [BP+8]  CONV_END_ARENA
	PUSH	CX			; [BP+6]  XMS seg
	PUSH	DX			; [BP+4]  XMS off
	PUSH	BX			; [BP+2]  ENDMEM
	PUSH	AX			; [BP+0]  NEW_DOS_SEG
	MOV	BP,SP

	PUSH	CS
	POP	DS
	MOV	ES,AX
	ASSUME	DS:DOSGROUP,ES:DOSGROUP
	CLD

	; BX = segment of the DOS data, AX = segment of the DOS code
	MOV	CX,[DOS_TEMP_SIZE_BYTES]
	MOV	BX,AX
	CMP	AX,0FFFFh
	JNE	DRE_LOW
	MOV	SI,OFFSET DOSGROUP:CALL5_HMA_JMP ; the CALL 5 entry, FFFF:00D0h,
	MOV	DI,SI
	MOVSW
	MOVSW
	MOVSB
	MOV	SI,OFFSET DOSGROUP:DosCodeStart	; and the code to the HMA; the
	MOV	DI,SI			; data is used low, and the BIOS
	SUB	CX,SI			; code goes in front of the code
	REP	MOVSB
	MOV	BX,[BP+12]
	JMP	SHORT DRE_DATA
DRE_LOW:
	MOV	SI,OFFSET DOSGROUP:DosCodeStart
	MOV	AX,SI			; AX = BX + (DosDataEnd rounded up
	AND	AL,0F0h			;	- DosCodeStart rounded down) / 16
	NEG	AX
	ADD	AX,OFFSET DOSGROUP:DosDataEnd + 15
	AND	AL,0F0h
	SAR	AX,1
	SAR	AX,1
	SAR	AX,1
	SAR	AX,1
	ADD	AX,BX
	MOV	ES,AX
	MOV	DI,SI
	SUB	CX,SI
	REP	MOVSB			; the code, right behind the data
DRE_DATA:
	MOV	ES,BX			; the DOS data, to conventional memory
	XOR	SI,SI
	XOR	DI,DI
	MOV	CX,OFFSET DOSGROUP:DosDataEnd
	REP	MOVSB
	MOV	ES,AX
	MOV	ES:[DosDSeg],BX 	; the code finds its data through this

	; Relocate internal DOSGROUP segment words from DX=CS.  ES = DOS data
	; from here on; DS = the new code segment while the DPBs are walked.
	MOV	DX,CS
	MOV	ES,BX

	MOV	SI,OFFSET DOSGROUP:DPBHEAD
	CALL	DRE_SETPTR
	PUSH	DS
	MOV	DS,AX
	ASSUME	DS:NOTHING
	MOV	SI,WORD PTR ES:[DPBHEAD]
DRE_DPB_LP:
	CMP	SI,0FFFFh
	JE	DRE_DPB_DONE
	CMP	WORD PTR DS:[SI+dpb_next_dpb+2],DX
	JNE	DRE_DPB_DONE
	MOV	WORD PTR DS:[SI+dpb_next_dpb+2],AX
	MOV	SI,WORD PTR DS:[SI+dpb_next_dpb]
	JMP	SHORT DRE_DPB_LP
DRE_DPB_DONE:
	POP	DS
	ASSUME	DS:DOSGROUP
	MOV	SI,OFFSET DOSGROUP:sft_addr
	CALL	DRE_SETPTR
	MOV	SI,OFFSET DOSGROUP:BUFFHEAD
	CALL	DRE_SETPTR
	MOV	SI,OFFSET DOSGROUP:BUF_HASH_PTR
	CALL	DRE_FIXPTR
	MOV	SI,OFFSET DOSGROUP:SETVER_TAB
	CALL	DRE_FIXPTR
	MOV	SI,OFFSET DOSGROUP:THISDPB
	CALL	DRE_FIXPTR
	MOV	SI,OFFSET DOSGROUP:THISSFT
	CALL	DRE_FIXPTR
	MOV	SI,OFFSET DOSGROUP:CURBUF
	CALL	DRE_FIXPTR
	MOV	SI,OFFSET DOSGROUP:LastBuffer
	CALL	DRE_FIXPTR
	MOV	SI,OFFSET DOSGROUP:DEVPT
	CALL	DRE_FIXPTR
	MOV	SI,OFFSET DOSGROUP:PJFN
	CALL	DRE_FIXPTR
	MOV	SI,OFFSET DOSGROUP:CONSft
	CALL	DRE_FIXPTR
	MOV	SI,OFFSET DOSGROUP:DSKCHRET+1
	CALL	DRE_SETPTR

	MOV	SI,OFFSET DOSGROUP:JShare
	MOV	CX,15
DRE_JSH_LP:
	CALL	DRE_FIXPTR
	ADD	SI,4
	LOOP	DRE_JSH_LP

	MOV	SI,OFFSET DOSGROUP:COUNTRY_CDPG+ccUcase_ptr
	CALL	DRE_SETPTR
	MOV	SI,OFFSET DOSGROUP:COUNTRY_CDPG+ccFileUcase_ptr
	CALL	DRE_SETPTR
	MOV	SI,OFFSET DOSGROUP:COUNTRY_CDPG+ccFileChar_ptr
	CALL	DRE_SETPTR
	MOV	SI,OFFSET DOSGROUP:COUNTRY_CDPG+ccCollate_ptr
	CALL	DRE_SETPTR
	MOV	SI,OFFSET DOSGROUP:COUNTRY_CDPG+ccMono_ptr
	CALL	DRE_SETPTR
	MOV	SI,OFFSET DOSGROUP:COUNTRY_CDPG+ccDBCS_ptr
	CALL	DRE_SETPTR

	MOV	SI,OFFSET DOSGROUP:SysInitTable+SYSI_Country_Tab
	CALL	DRE_SETPTR
	MOV	SI,OFFSET DOSGROUP:SysInitTable+SYSI_InitVars
	CALL	DRE_SETPTR

	MOV	SI,OFFSET DOSGROUP:FastOpenTable+FASTOPEN_NAME_CACHING
	CALL	DRE_SETPTR

	MOV	SI,OFFSET DOSGROUP:SWAP_ALWAYS_AREA
	CALL	DRE_SETPTR
	MOV	SI,OFFSET DOSGROUP:SWAP_IN_DOS
	CALL	DRE_SETPTR

	CMP	WORD PTR ES:[CDSADDR+2],0
	JE	DRE_CDS_DONE
	XOR	CH,CH
	MOV	CL,ES:[CDSCOUNT]
	JCXZ	DRE_CDS_DONE
	PUSH	DS
	LDS	SI,ES:[CDSADDR]
	ASSUME	DS:NOTHING
DRE_CDS_LP:
	CMP	WORD PTR DS:[SI+curdir_devptr+2],DX
	JNE	DRE_CDS_NX
	MOV	WORD PTR DS:[SI+curdir_devptr+2],AX	; a DPB: behind the code
DRE_CDS_NX:
	ADD	SI,SIZE curdir_list
	LOOP	DRE_CDS_LP
	POP	DS
	ASSUME	DS:DOSGROUP
DRE_CDS_DONE:

	MOV	CX,[BP+2]
	MOV	ES:[ENDMEM],CX
	MOV	SI,[BP+10]
	MOV	ES:[UMB_HEAD],SI
	MOV	DI,[BP+8]
	MOV	ES:[CONV_END_ARENA],DI

	CMP	AX,0FFFFh
	JNE	DRE_PATCH_STUB
	MOV	BYTE PTR ES:[DOS_FLAG],10h
	MOV	WORD PTR ES:[A20_FIXUP_OFF],OFFSET DOSGROUP:IRETT

DRE_PATCH_STUB:
	MOV	CX,ES:[DOS_TEMP_SIZE_BYTES]	; the end of the kernel
	MOV	DI,CX				; for the HMA mark
	MOV	ES,ES:[LOW_STUB_SEG]
	ASSUME	ES:NOTHING
	MOV	ES:[0002h],BX
	MOV	SI,[BP+4]
	MOV	ES:[0004h],SI
	MOV	SI,[BP+6]
	MOV	ES:[0006h],SI
	MOV	WORD PTR ES:[LS_SEG_INT23_REL],AX
	MOV	WORD PTR ES:[LS_SEG_INT24_REL],AX
	MOV	WORD PTR ES:[LS_SEG_DIVOV_REL],AX
	MOV	WORD PTR ES:[LS_SEG_QUIT_REL],AX
	MOV	WORD PTR ES:[LS_SEG_CMD_REL],AX
	MOV	WORD PTR ES:[LS_SEG_ABSDRD_REL],AX
	MOV	WORD PTR ES:[LS_SEG_ABSDWRT_REL],AX
	MOV	WORD PTR ES:[LS_SEG_STAY_REL],AX
	MOV	WORD PTR ES:[LS_SEG_CALL5_REL],AX
	MOV	WORD PTR ES:[LS_SEG_INT2F_REL],AX
	CMP	AX,0FFFFh
	JNE	DRE_LOW_SIZE
	MOV	BYTE PTR ES:[0000h],1
	ADD	DI,15
	AND	DI,0FFF0h
	MOV	ES:[0008h],DI
	MOV	CX,OFFSET DOSGROUP:DosDataEnd ; only the DOS data stays low
	JMP	SHORT DRE_FINISH
DRE_LOW_SIZE:
	SUB	AX,BX			; CX = the end of the code, from BX:0
	SHL	AX,1
	SHL	AX,1
	SHL	AX,1
	SHL	AX,1
	ADD	CX,AX
	MOV	AX,BX
DRE_FINISH:
	MOV	DX,OFFSET DOSGROUP:DosCodeStart
	ADD	SP,12
	POP	ES
	POP	DS
	POP	BP
	RET
DOS_RELOC_ENTRY ENDP

;
; DRE_FIXPTR: correct the far pointer at ES:SI if it points into the old
; DOSGROUP (segment DX).  DRE_SETPTR: correct it in any case.
; BX = new DOS data segment, AX = new DOS code segment.
;
DRE_FIXPTR PROC NEAR
	CMP	WORD PTR ES:[SI+2],DX
	JNE	DRE_PTR_RET
DRE_SETPTR:
	CMP	WORD PTR ES:[SI],OFFSET DOSGROUP:DosCodeStart
	JAE	DRE_PTR_CODE
	MOV	WORD PTR ES:[SI+2],BX
	RET
DRE_PTR_CODE:
	MOV	WORD PTR ES:[SI+2],AX
DRE_PTR_RET:
	RET
DRE_FIXPTR ENDP
CODE		ENDS

DATA	SEGMENT WORD PUBLIC 'DATA'
	ORG	0			; reset to beginning of data segment

Public MSINI001S,MSINI001E
MSINI001S label byte
INITBLOCK DB	110H DUP(0)	; Allow for segment round up

INITSP	DW	?
INITSS	DW	?
MSINI001E label byte

ASSUME	CS:DOSGROUP,SS:NOTHING

MOVDPB:
	DOSAssume   CS,<DS,ES>,"MovDPB"
; This section of code is safe from being overwritten by block move
	MOV	SS,CS:[INITSS]
	MOV	SP,CS:[INITSP]
	REP	MOVS	BYTE PTR [DI],[SI]
	CLD
	MOV	WORD PTR ES:[DMAADD+2],DX
	MOV	SI,WORD PTR [DPBHEAD]	; Address of first DPB
	MOV	WORD PTR ES:[DPBHEAD+2],ES
	MOV	WORD PTR ES:[sft_addr+2],ES
	MOV	CL,[NUMIO]	; Number of DPBs
	XOR	CH,CH
SETFINDPB:
	MOV	WORD PTR ES:[SI.dpb_next_dpb+2],ES
	MOV	ES:[SI.dpb_first_access],-1	 ; Never accessed before
	ADD	SI,DPBSIZ	; Point to next DPB
	LOOP	SETFINDPB
	SUB	SI,DPBSIZ
	MOV	WORD PTR ES:[SI.dpb_next_dpb+2],-1

;;	PUSH	ES
;;	MOV	DI,OFFSET DOSGroup:SYSBUF + 0Fh
;;	RCR	DI,1
;;	SHR	DI,1
;;	SHR	DI,1
;;	SHR	DI,1
;;	MOV	AX,ES
;;	ADD	AX,DI
;;	MOV	ES,AX
;;	ASSUME	ES:NOTHING
;;	XOR	DI,DI

;	MOV	DI,OFFSET DOSGroup:SYSBUF	; Set up one default buffer
;	MOV	WORD PTR [BUFFHEAD+2],ES
;	MOV	WORD PTR [BUFFHEAD],DI
;;	MOV	WORD PTR [Hash_Temp+4],ES   ;LB. intitialize one Hash entry   ;AN000;
;;	MOV	WORD PTR [Hash_Temp+2],DI   ;LB.			      ;AN000;
;;	MOV	WORD PTR [Hash_Temp+6],0    ;LB. dirty count =0 	      ;AN000;
;;	MOV	WORD PTR ES:[DI.buf_ID],00FFH
;;	MOV	WORD PTR ES:[DI.buf_next],DI  ;;;1/19/88
;;	MOV	WORD PTR ES:[DI.buf_prev],DI  ;;;1/19/88

;;	POP	ES
	ASSUME	ES:DOSGroup

	PUSH	ES
	INC	DX			    ; Leave enough room for the ARENA
	MOV	SI,EndMem
	invoke	$Dup_PDB
;	MOV	BYTE PTR [CreatePDB],0FFh   ; create jfns and set CurrentPDB
;	invoke	$CREATE_PROCESS_DATA_BLOCK     ; Set up segment
ASSUME	DS:NOTHING,ES:NOTHING
	POP	ES
	DOSAssume   CS,<ES>,"INIT/CreateProcess"
;
; set up memory arena
;SPECIAL NOTE FOR HIGHMEM VERSION
; At this point a process header has been built where the start of the CONSTANTS
; segment as refed by CS is. From this point until the return below be careful
; about references off of CS.
;
	MOV	AX,[CurrentPDB]
	MOV	ES:[CurrentPDB],AX	   ; Put it in the REAL location
	MOV	BYTE PTR ES:[CreatePDB],0h ; reset flag in REAL location
	DEC	AX
	MOV	ES:[arena_head],AX
	PUSH	DS
	MOV	DS,AX
	MOV	DS:[arena_signature],arena_signature_end
	MOV	DS:[arena_owner],arena_owner_system
	SUB	AX,ES:[ENDMEM]
	NEG	AX
	DEC	AX
	MOV	DS:[arena_size],AX
	POP	DS

	MOV	DI,OFFSET DOSGROUP:sftabl + SFTable   ; Point to sft 0
	MOV	AX,3
	STOSW		; Adjust Refcount
	MOV	DI,OFFSET DOSGROUP:SySInitTable

	IF	NOT Installed
	invoke	NETWINIT
	ENDIF

	; Install LOW_STUB_TEMPLATE into CS:0000h (028Ch:0000h) and patch BP into its JMP FARs
	PUSH	ES
	PUSH	DS
	PUSH	DI
	MOV	AX,ES			; AX = BP (TEMP_DOS_SEG)
	MOV	DS,AX			; copy clean template from BP:LOW_STUB_TEMPLATE
	PUSH	CS
	POP	ES			; ES = 028Ch (LOW_STUB_SEG)
	MOV	SI,OFFSET DOSGROUP:LOW_STUB_TEMPLATE
	XOR	DI,DI
	MOV	CX,LOW_STUB_LEN
	CLD
	REP	MOVSB
	MOV	ES:[0002h],AX
	MOV	WORD PTR ES:[LS_SEG_INT23_REL],AX
	MOV	WORD PTR ES:[LS_SEG_INT24_REL],AX
	MOV	WORD PTR ES:[LS_SEG_DIVOV_REL],AX
	MOV	WORD PTR ES:[LS_SEG_QUIT_REL],AX
	MOV	WORD PTR ES:[LS_SEG_CMD_REL],AX
	MOV	WORD PTR ES:[LS_SEG_ABSDRD_REL],AX
	MOV	WORD PTR ES:[LS_SEG_ABSDWRT_REL],AX
	MOV	WORD PTR ES:[LS_SEG_STAY_REL],AX
	MOV	WORD PTR ES:[LS_SEG_CALL5_REL],AX
	MOV	WORD PTR ES:[LS_SEG_INT2F_REL],AX
	POP	DI
	POP	DS
	POP	ES

procedure XXX,FAR
	RET
EndProc XXX
DATA	ENDS

; the next segment defines a new class that MUST appear last in the link map.
; This defines several important locations for the initialization process that
; must be the first available locations of free memory.

LAST	SEGMENT PARA PUBLIC 'LAST'
	PUBLIC	SYSBUF
	PUBLIC	MEMSTRT

SYSBUF	LABEL	WORD
ASSUME	CS:DOSGROUP,DS:NOTHING,ES:NOTHING,SS:NOTHING

INITIRET:			; Temp IRET instruction
	IRET

	entry	DOSINIT
	CLI
	CLD
	MOV	CS:[DosDSeg],CS 	; data and code are one segment for now
	DosData <MOV	DS:[ENDMEM],DX>
	MOV	[INITSP],SP
	MOV	[INITSS],SS
	MOV	AX,CS
	MOV	SS,AX
ASSUME	SS:DOSGROUP
	MOV	SP,OFFSET DOSGROUP:INITSTACK
	MOV	WORD PTR [NULDEV+2],DS
	MOV	WORD PTR [NULDEV],SI   ; DS:SI Points to CONSOLE Device

	PUSH	DS		; Need Crit vector inited to use DEVIOCALL
	XOR	AX,AX
	MOV	DS,AX
	MOV	AX,OFFSET DOSGROUP:INITIRET
	MOV	DS:[addr_int_IBM],AX
	MOV	AX,CS
	MOV	DS:[addr_int_IBM+2],AX
	POP	DS

	CALL	CHARINIT
	PUSH	SI			; Save pointer to header
	PUSH	CS
	POP	ES
	ASSUME	ES:DOSGROUP
	MOV	DI,OFFSET DOSGROUP:sftabl + SFTable   ; Point to sft 0
	MOV	AX,3
	STOSW		; Refcount
	DEC	AL
	errnz	sf_mode-(sf_ref_count+2)
	STOSW		; Access rd/wr, compatibility
	XOR	AL,AL
	errnz	sf_attr-(sf_mode+2)
	STOSB		; attribute
	MOV	AL,devid_device_EOF OR devid_device OR ISCIN OR ISCOUT
	errnz	sf_flags-(sf_attr+1)
	STOSW		; Flags
	MOV	AX,SI
	errnz	sf_devptr-(sf_flags+2)
	STOSW			; Device pointer in devptr
	MOV	AX,DS
	STOSW
	XOR	AX,AX
	errnz	sf_firclus-(sf_devptr+4)
	STOSW			; firclus
	errnz	sf_time-(sf_firclus+2)
	STOSW			; time
	errnz	sf_date-(sf_time+2)
	STOSW			; date
	DEC	AX
	errnz	sf_size-(sf_date+2)
	STOSW			; size
	STOSW
	INC	AX
	errnz	sf_position-(sf_size+4)
	STOSW			; position
	STOSW
	ADD	DI,sf_name - sf_cluspos ;Point at name
	ADD	SI,SDEVNAME		; Point to name
	MOV	CX,4
	REP	MOVSW	; Name
	MOV	CL,3
	MOV	AL," "
	REP	STOSB	; Extension
	POP	SI	; Get back pointer to header
	OR	BYTE PTR [SI.SDEVATT],ISCIN OR ISCOUT
	MOV	WORD PTR [BCON],SI
	MOV	WORD PTR [BCON+2],DS
CHAR_INIT_LOOP:
	LDS	SI,DWORD PTR [SI]		; AUX device
	CALL	CHARINIT
	TEST	BYTE PTR [SI.SDEVATT],ISCLOCK
	JZ	CHAR_INIT_LOOP
	MOV	WORD PTR [BCLOCK],SI
	MOV	WORD PTR [BCLOCK+2],DS
	MOV	BP,OFFSET DOSGROUP:MEMSTRT	; ES:BP points to DPB
PERDRV:
	LDS	SI,DWORD PTR [SI]		; Next device
	CMP	SI,-1
	JZ	CONTINIT
	CALL	CHARINIT
	TEST	[SI.SDEVATT],DEVTYP
	JNZ	PERDRV				; Skip any other character devs
	MOV	CL,[CALLUNIT]
	XOR	CH,CH
	MOV	[SI.SDEVNAME],CL		; Number of units in name field
	MOV	DL,[NUMIO]
	XOR	DH,DH
	ADD	[NUMIO],CL
	PUSH	DS
	PUSH	SI
	LDS	BX,[CALLBPB]
PERUNIT:
	MOV	SI,[BX] 		; DS:SI Points to BPB
	INC	BX
	INC	BX			; On to next BPB
	MOV	ES:[BP.dpb_drive],DL
	MOV	ES:[BP.dpb_UNIT],DH
	PUSH	BX
	PUSH	CX
	PUSH	DX
	invoke	$SETDPB
	MOV	AX,ES:[BP.dpb_sector_size]
	CMP	AX,[MAXSEC]
	JBE	NOTMAX
	MOV	[MAXSEC],AX
NOTMAX:

	POP	DX
	POP	CX
	POP	BX
	MOV	AX,DS			; Save DS
	POP	SI
	POP	DS
	MOV	WORD PTR ES:[BP.dpb_driver_addr],SI
	MOV	WORD PTR ES:[BP.dpb_driver_addr+2],DS
	PUSH	DS
	PUSH	SI
	INC	DH
	INC	DL
	MOV	DS,AX
	ADD	BP,DPBSIZ
	LOOP	PERUNIT
	POP	SI
	POP	DS
	JMP	PERDRV

CONTINIT:
	PUSH	CS
	POP	DS
ASSUME	DS:DOSGROUP
;
; BP has the current offset to the allocated DPBs.  Calculate true address of
; buffers, FATs, free space
;
	MOV	DI,BP			; First byte after current DPBs
;
; Compute location of first buffer.  If we are to make buffers paragraph
; aligned, change this code to make sure that AX = 0 mod 16 and change the
; setting of the segment address part of BuffHead to make sure that the offset
; is zero.  Alternatively, this may be done by making segment LAST paragraph
; aligned.
;
;;;	MOV	BP,[MAXSEC]		; get size of buffer
	MOV	AX,OFFSET DOSGROUP:SYSBUF
;
; Compute location of DPBs
;
;;;	ADD	AX,BP			; One I/O buffer
;;;	ADD	AX,BUFINSIZ
	MOV	WORD PTR [DPBHEAD],AX	; True start of DPBs
	MOV	DX,AX
	SUB	DX,OFFSET DOSGROUP:SYSBUF
	MOV	BP,DX
	ADD	BP,DI			; Allocate buffer space
	SUB	BP,ADJFAC		; True address of free memory
	PUSH	BP
	MOV	DI,OFFSET DOSGROUP:MEMSTRT    ; Current start of DPBs
	ADD	DI,dpb_next_dpb 	; Point at dpb_next_dpb field
	MOV	CL,[NUMIO]
	XOR	CH,CH
TRUEDPBAD:
	ADD	AX,DPBSIZ	; Compute address of next DPB
	STOSW			; Set the link to next DPB
	ADD	DI,DPBSIZ-2	; Point at next address
	LOOP	TRUEDPBAD
	SUB	DI,DPBSIZ	; Point at last dpb_next_dpb field
	MOV	AX,-1
	STOSW			; End of list

	ADD	BP,15		; True start of free space (round up to segment)
	RCR	BP,1
	MOV	CL,3
	SHR	BP,CL		; Number of segments for DOS resources
;;;;;;	MOV	[IBMDOS_SIZE],BP ;MS. save it for information
	MOV	DX,CS
	ADD	DX,BP		; First free segment
	MOV	BX,0FH
	MOV	CX,[ENDMEM]

	IF	HIGHMEM
	SUB	CX,BP
	MOV	BP,CX		; Segment of DOS (temporary top of low RAM)
	MOV	DX,CS
	ADD	DX,LOW_STUB_PARAS	; the low stub at CS:0
	ENDIF

	IF	NOT HIGHMEM
	MOV	BP,CS
	ENDIF

; BP has segment of DOS (whether to load high or run in place)
; DX has program segment (whether after DOS or overlaying DOS)
; CX has size of memory in paragraphs (reduced by DOS size if HIGHMEM)
	MOV	[ENDMEM],CX
	MOV	ES,BP
ASSUME	ES:DOSGROUP

	IF	HIGHMEM
	XOR	SI,SI
	MOV	DI,SI
	MOV	CX,OFFSET DOSGROUP:SYSBUF  ;# bytes to move
	SHR	CX,1		;# words to move (carry set if odd)
	REP MOVSW		; Move DOS to high memory
	JNC	NOTODD
	MOVSB
NOTODD:
	ENDIF

	MOV	ES:[DosDSeg],ES 	; the moved DOS: data and code in one segment
	MOV	WORD PTR ES:[DSKCHRET+3],ES
	MOV	AX,CS
	MOV	WORD PTR ES:[LOW_STUB_SEG],AX
	MOV	ES:[LowExecGo+2],AX
	MOV	ES:[LowA20Iret+2],AX
	MOV	ES:[LowInt23+2],AX
	MOV	ES:[LowInt24+2],AX
	MOV	ES:[LowInt28+2],AX
	MOV	BYTE PTR ES:[CALL5_HMA_JMP],0EAh
	MOV	WORD PTR ES:[CALL5_HMA_JMP+1],LS_OFF_CALL5_REL
	MOV	WORD PTR ES:[CALL5_HMA_JMP+3],AX

	XOR	AX,AX
	MOV	DS,AX
	MOV	ES,AX
ASSUME	DS:NOTHING,ES:NOTHING
	MOV	DI,INTBASE+2
	MOV	AX,CS		; Point all DOS IVT vectors to permanent LOW_STUB_SEG (028Ch)!

	MOV	WORD PTR DS:[0],LS_OFF_DIVOV_REL
	MOV	DS:[2],AX

; Set vectors 20-28 and 2A-3F to point to LOW_STUB_SEG:LS_IRET.

	MOV	CX,17
	REP	STOSW
	ADD	DI,6		; Skip INT 29H vector (FAST CON)
	MOV	CX,43
	REP	STOSW

	MOV	DI,INTBASE
	MOV	AX,LS_OFF_IRET_REL
	MOV	CX,9

ISET1:
	STOSW
	ADD	DI,2
	LOOP	ISET1

	ADD	DI,4		; Skip vector 29H
	MOV	CX,22

ISET2:
	STOSW
	ADD	DI,2
	LOOP	ISET2

	MOV	AX,CS		; LOW_STUB_SEG

IF installed
	MOV	WORD PTR DS:[02FH * 4],LS_OFF_INT2F_REL
ENDIF

; Set up entry point call at vectors 30-31H (0000:00C0h)
	MOV	BYTE PTR DS:[ENTRYPOINT],mi_Long_JMP
	MOV	WORD PTR DS:[ENTRYPOINT+1],LS_OFF_CALL5_REL
	MOV	WORD PTR DS:[ENTRYPOINT+3],AX

	MOV	WORD PTR DS:[addr_int_abort],LS_OFF_QUIT_REL
	MOV	WORD PTR DS:[addr_int_command],LS_OFF_CMD_REL
	MOV	WORD PTR DS:[addr_int_terminate],100H
	MOV	WORD PTR DS:[addr_int_terminate+2],DX
	MOV	WORD PTR DS:[addr_int_disk_read],LS_OFF_ABSDRD_REL
	MOV	WORD PTR DS:[addr_int_disk_write],LS_OFF_ABSDWRT_REL
	MOV	WORD PTR DS:[addr_int_keep_process],LS_OFF_STAY_REL

	PUSH	CS
	POP	DS
	MOV	ES,BP
ASSUME	DS:DOSGROUP,ES:DOSGROUP
;
; Initialize the jump table for the sharer in ES (BP = TEMP_DOS_SEG)
;
	MOV	DI,OFFSET DOSGroup:JShare
	MOV	AX,BP
	MOV	CX,15
JumpTabLoop:
	ADD	DI,2			; skip offset
	STOSW				; drop in segment
	LOOP	JumpTabLoop

	MOV	DI,DX
	INC	DI			; arena at DX, PSP behind it: $Dup_PDB below
					;   builds the process in this same place
	MOV	[CurrentPDB],DI
	MOV	ES:[CurrentPDB],DI
	PUSH	BP
	PUSH	DX		; Save program base address (029Ch)
	MOV	AX,[ENDMEM]
	MOV	DX,DI

	invoke	SETMEM		; Basic Header (returns ES = DI = CurrentPDB)
ASSUME	DS:NOTHING,ES:NOTHING
	PUSH	CS
	POP	DS
ASSUME	DS:DOSGROUP
	MOV	DI,PDB_JFN_Table
	XOR	AX,AX
	STOSW
	STOSB			; 0,1 and 2 are CON device
	MOV	AL,0FFH
	MOV	CX,FilPerProc - 3
	REP	STOSB		; Rest are unused
	MOV	ES,BP
ASSUME	ES:DOSGROUP
	MOV	WORD PTR [sft_addr+2],BP
	MOV	WORD PTR ES:[sft_addr+2],BP

; After this points the char device functions for CON will work for
; printing messages

	IF	(NOT IBM) OR (DEBUG)
	IF	NOT ALTVECT
	MOV	SI,OFFSET DOSGROUP:HEADER
OUTMES:
	LODS	CS:BYTE PTR [SI]
	CMP	AL,"$"
	JZ	OUTDONE
	invoke	OUT
	JMP	SHORT OUTMES
OUTDONE:
	PUSH	CS			; OUT stomps on segments
	POP	DS
	PUSH	CS
	POP	ES
	ENDIF
	ENDIF

;F.C Modification start  DOS 3.3
	MOV	SI,OFFSET DOSGROUP:COUNTRY_CDPG  ;F.C. for DOS 3.3 country info
						 ; table address
	MOV	WORD PTR ES:[SI.ccUcase_ptr + 2],ES    ; initialize double word
	MOV	WORD PTR ES:[SI.ccFileUcase_ptr + 2],ES ; pointers with DOSGROUP
	MOV	WORD PTR ES:[SI.ccFileChar_ptr + 2],ES
	MOV	WORD PTR ES:[SI.ccCollate_ptr + 2],ES
	MOV	WORD PTR ES:[SI.ccMono_ptr + 2],ES
	MOV	WORD PTR ES:[SI.ccDBCS_ptr + 2],ES	; 2/16/KK

	MOV	SI,OFFSET DOSGROUP:SysInitTable
	MOV	WORD PTR ES:[SI.SYSI_Country_Tab + 2],ES
	MOV	WORD PTR ES:[SI.SYSI_InitVars + 2],ES

	MOV	WORD PTR ES:[BUFFHEAD+2],ES	  ;LB. DOS 4.00 buffer head pointer ;AN000;
	MOV	SI,OFFSET DOSGROUP:HASHINITVAR	  ;LB. points to Hashinitvar	   ;AN000;
	MOV	WORD PTR ES:[BUFFHEAD],SI	  ;LB.				   ;AN000;
	MOV	WORD PTR ES:[BUF_HASH_PTR+2],ES   ;LB.				   ;AN000;
	MOV	SI,OFFSET DOSGROUP:Hash_Temp	  ;LB.				   ;AN000;
	MOV	WORD PTR ES:[BUF_HASH_PTR],SI	  ;LB.				   ;AN000;

	MOV	SI,OFFSET DOSGROUP:FastOpenTable
	MOV	WORD PTR ES:[SI.FASTOPEN_NAME_CACHING + 2],ES
	MOV	ES:[FETCHI_TAG],22642	  ; TAG for IBM,
					  ; Fetchi's serial # = 822642
	MOV	WORD PTR ES:[SETVER_TAB+2],ES
	MOV	SI,OFFSET DOSGROUP:DEFAULT_SETVER_TABLE
	MOV	WORD PTR ES:[SETVER_TAB],SI

	MOV	DI,OFFSET DOSGROUP:SWAP_START	  ;IFS. 			;AN000;
	MOV	CX,OFFSET DOSGROUP:SWAP_END	  ;IFS. 			;AN000;
	MOV	DX,OFFSET DOSGroup:Swap_Always	  ;IFS. 			;AN000;
	MOV	BP,CX			;IFS.					;AN000;
	SUB	BP,DI			;IFS.					;AN000;
	SHR	BP,1			;IFS. div by 2, remainder in carry	;AN000;
	ADC	BP,0			;IFS. div by 2 + round up		;AN000;
	SHL	BP,1			;IFS. round up to 2 boundary.		;AN000;
	MOV	ES:[SWAP_AREA_LEN],BP	;IFS.					;AN000;

	SUB	CX,DX			;IFS.					;AN000;
	SUB	DX,DI			;IFS.					;AN000;
	SHR	CX,1			;IFS. div by 2, remainder in carry	;AN000;
	ADC	CX,0			;IFS. div by 2 + round up		;AN000;
	SHL	CX,1			;IFS. round up to 2 boundary.		;AN000;
	MOV	ES:[SWAP_IN_DOS_LEN],CX 	    ;IFS.			;AN000;
	MOV	WORD PTR ES:[SWAP_ALWAYS_AREA],DI   ;IFS.			;AN000;
	MOV	WORD PTR ES:[SWAP_ALWAYS_AREA+2],ES ;IFS.			;AN000;
	OR	DX,8000H			    ;IFS.			;AN000;
	MOV	ES:[SWAP_ALWAYS_AREA_LEN],DX	    ;IFS.			;AN000;
	MOV	DI,OFFSET DOSGroup:Swap_Always	    ;IFS.			;AN000;
	MOV	WORD PTR ES:[SWAP_IN_DOS],DI	    ;IFS.			;AN000;
	MOV	WORD PTR ES:[SWAP_IN_DOS+2],ES	    ;IFS.			;AN000;



;F.C Modification end	 DOS 3.3

; Move the FATs into position
	POP	DX			; Restore COMMAND address
	POP	BP
	POP	CX			; True address of free memory (end of DPBs in DOSGROUP)
	MOV	ES,BP
	MOV	ES:[DOS_TEMP_SIZE_BYTES],CX
	MOV	SI,OFFSET DOSGROUP:MEMSTRT	; Place to move DPBs from
	MOV	DI,WORD PTR [DPBHEAD]	; Place to move DPBs to
	SUB	CX,DI			; Total length of DPBs
	CMP	DI,SI
	JBE	MOVJMP			; Are we moving to higher or lower memory?
	DEC	CX			; Move backwards to higher memory
	ADD	DI,CX
	ADD	SI,CX
	INC	CX
	STD
MOVJMP:
	MOV	ES,BP
ASSUME	ES:DOSGROUP
	JMP	MOVDPB

CHARINIT:
ASSUME	DS:NOTHING,ES:NOTHING
; DS:SI Points to device header
	MOV	[DEVCALL.REQLEN],DINITHL
	MOV	[DEVCALL.REQUNIT],0
	MOV	[DEVCALL.REQFUNC],DEVINIT
	MOV	[DEVCALL.REQSTAT],0
	PUSH	ES
	PUSH	BX
	PUSH	AX
	MOV	BX,OFFSET DOSGROUP:DEVCALL
	PUSH	CS
	POP	ES
	invoke	DEVIOCALL2
	POP	AX
	POP	BX
	POP	ES
	RET

Public MSINI002S,MSINI002E
MSINI002S label byte

	DB	100H DUP(?)
INITSTACK LABEL BYTE
	DW	?
	DB	"ADD SPECIAL ENTRIES",0     ;AN007  tiltle
;The following entries don't expect version 4.0
;The entry format: name_length, name, expected version, fake count
;fake_count: ff means the version will be reset when Abort or Exec is encountered
;	     n means the version will be reset after n DOS version calls are issued
;
MEMSTRT LABEL	WORD
MSINI002E label byte
ADJFAC	EQU	MEMSTRT-SYSBUF

LAST	ENDS
