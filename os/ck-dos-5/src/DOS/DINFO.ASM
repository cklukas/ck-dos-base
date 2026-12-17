;	SCCSID = @(#)dinfo.asm	1.1 85/04/10
;	SCCSID = @(#)dinfo.asm	1.1 85/04/10
TITLE	DISK_INFO - Internal Get Disk Info
NAME	DISK_INFO
; Low level routine for returning disk drive information from a local
;   or NET device
;
; DISK_INFO
;
;   Modification history:
;
;	Created: ARR 30 March 1983
;

;
; get the appropriate segment definitions
;
.xlist
include dosseg.asm

CODE	SEGMENT BYTE PUBLIC  'CODE'
	ASSUME	SS:DOSGROUP,CS:DOSGROUP

.xcref
INCLUDE DOSSYM.INC
INCLUDE DEVSYM.INC
.cref
.list

Installed = TRUE

	i_need	THISCDS,DWORD
	i_need	CURBUF,DWORD
	i_need	EXTERR_LOCUS,BYTE
	i_need	FAT32_CLUS_HI,WORD	; CK-DOS 5 FAT32
if debug
	I_need	BugLev,WORD
	I_need	BugTyp,WORD
include bugtyp.asm
endif

Break	<DISK_INFO -- Get Disk Drive Information>

; Inputs:
;	[THISCDS] Points to the Macro List Structure of interest
;		(It MAY NOT be NUL, error not detected)
; Function:
;	Get Interesting Drive Information
; Returns:
;	DX = Number of free allocation units
;	BX = Total Number of allocation units on disk
;	CX = Sector size
;	AL = Sectors per allocation unit
;	AH = FAT ID BYTE
;	Carry set if error (currently user FAILed to I 24)
; Segs except ES preserved, others destroyed

	procedure   DISK_INFO,NEAR
	DOSAssume   CS,<DS>,"Disk_Info"
	ASSUME	ES:NOTHING

	Invoke	TestNet
	JNC	LOCAL_INFO
IF NOT Installed
	transfer NET_DISK_INFO
ELSE
	MOV	AX,(multNET SHL 8) OR 12
	INT	2FH
	return
ENDIF

LOCAL_INFO:
	MOV	[EXTERR_LOCUS],errLOC_Disk
	EnterCrit   critDisk
	invoke	FATREAD_CDS		; perform media check.
	JC	CRIT_LEAVE
	CMP	ES:[BP.dpb_FAT_size],0	; CK-DOS 5: FAT32?
	JZ	DISK_INFO_FAT32
	MOV	[FAT32_CLUS_HI],0
	MOV	BX,2
	invoke	UNPACK			; Get first FAT sector into CURBUF
	JC	CRIT_LEAVE
	LDS	SI,[CURBUF]
ASSUME	DS:NOTHING
	MOV	AH,[SI].bufinsiz	; get FAT ID BYTE
	context DS
	MOV	CX,ES:[BP.dpb_max_cluster]
;
; Examine the current free count.  If it indicates that we have an invalid
; count, do the expensive calculation.
;
	MOV	DX,ES:[BP.dpb_free_cnt] ; get free count
	CMP	DX,-1			; is it valid?
	JZ	DoScan
;
; Check to see if it is in a reasonalbe range.	If so, trust it and return.
; Otherwise, we need to blast out an internal error message and then recompute
; the count.
;
	CMP	DX,CX			; is it in a reasonable range?
	JB	GotVal			; yes, trust it.
	fmt	TypInt,LevLog,<"Internal error: MaxClus <= FreeClus\n">
DoScan:
	XOR	DX,DX
	DEC	CX
SCANFREE:
	invoke	UNPACK
	JC	Crit_Leave
	JNZ	NOTFREECLUS
	INC	DX			; A free one
NOTFREECLUS:
	INC	BX			; Next cluster
	LOOP	SCANFREE
	DEC	BX			; BX was next cluster.	Convert to
ReturnVals:
	DEC	BX			; count
	MOV	AL,ES:[BP.dpb_cluster_mask]
	INC	AL			; Sectors/cluster
	MOV	CX,ES:[BP.dpb_sector_size]  ; Bytes/sector
	MOV	ES:[BP.dpb_free_cnt],DX
	CLC
CRIT_LEAVE:
	LeaveCrit   critDisk
	return
;
; We have correctly computed everything previously.  Load up registers for
; return.
;
GotVal: MOV	BX,CX			; get cluster count
	JMP	ReturnVals

; CK-DOS 5 clean-room pure-8086 FAT32 AH=36h (clamps <= ~2 GiB for legacy apps)
DISK_INFO_FAT32:
	invoke	FAT32_CALC_FREE		; DX:AX = 32-bit free clusters
	JC	CRIT_LEAVE
	PUSH	DX			; free_hi
	PUSH	AX			; free_lo
	MOV	BX,WORD PTR ES:[BP.dpb_x_max_clus]
	MOV	SI,WORD PTR ES:[BP.dpb_x_max_clus+2]
	SUB	BX,1
	SBB	SI,0			; SI:BX = 32-bit total clusters
	POP	AX			; free_lo
	POP	DX			; free_hi
	MOV	CL,ES:[BP.dpb_cluster_mask]
	INC	CL			; CL = sectors/cluster (1..64)
di32_scale:
	OR	SI,SI
	JNZ	di32_shift_try
	CMP	BX,0FFF6h
	JBE	di32_scaled
di32_shift_try:
	CMP	CL,64
	JAE	di32_clamp
	SHL	CL,1
	SHR	SI,1
	RCR	BX,1
	SHR	DX,1
	RCR	AX,1
	JMP	SHORT di32_scale
di32_clamp:
	MOV	BX,0FFF6h
	XOR	SI,SI
di32_scaled:
	OR	DX,DX
	JNZ	di32_clamp_free
	CMP	AX,BX
	JBE	di32_free_ok
di32_clamp_free:
	MOV	AX,BX
di32_free_ok:
	MOV	DX,AX			; DX = free clusters (clamped)
	; BX = total clusters (clamped)
	MOV	AL,CL			; AL = scaled sectors/cluster
	MOV	AH,ES:[BP.dpb_media]	; AH = FAT ID byte
	MOV	CX,ES:[BP.dpb_sector_size] ; CX = bytes/sector
	CLC
	JMP	SHORT CRIT_LEAVE

EndProc DISK_INFO

CODE	ENDS
    END
