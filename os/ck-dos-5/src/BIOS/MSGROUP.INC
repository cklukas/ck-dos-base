;
; The resident BIOS is two segments, as in MS-DOS 5.  Bios_Data stays at
; 70:0 and holds every piece of the BIOS that someone else can see: the
; device headers and their dispatch tables, the request pointer, the BDS
; tables and buffers, and the entry stubs that the interrupt vectors and
; device headers name, which must work with A20 off.  Bios_Code holds the
; rest of the resident code.  It is linked at offset BIOS_CODE_ORG so that
; it runs unchanged at FFFF:BIOS_CODE_ORG in the HMA, beside the DOS code,
; or anywhere in conventional memory with CS = paragraph - BIOS_CODE_ORG/16.
; Below BIOS_CODE_ORG the HMA holds the CP/M CALL 5 entry at FFFF:00D0.
; The stubs reach Bios_Code through the far pointers of BCODE_PTRS, whose
; segments are set whenever the code moves.  Bios_Code reaches Bios_Data
; through the segment in BiosDataSeg, never through CS; what only Bios_Code
; uses lives in Bios_Code and is reached through CS.
;
BIOS_CODE_ORG	EQU	0E0h

Bios_Data	SEGMENT WORD PUBLIC 'CODE'
Bios_Data	ENDS
Bios_Code	SEGMENT PARA PUBLIC 'CODE'
Bios_Code	ENDS

EVENB	MACRO
	EVEN
	ENDM

ODD	MACRO
;;GENERATE BOUNDARY PADDING TO FORCE ODD OFFSET
	IF (($-Bios_Data) MOD 2) EQ 0
	  DB	?
	ENDIF
	ENDM

;; BDATA <instruction>: one instruction on a Bios_Data variable, from code
;; whose DS is not Bios_Data.  DS and the resulting flags are kept.
BDATA	MACRO	INSTR
	PUSH	DS
	MOV	DS,CS:[BiosDataSeg]
	INSTR
	POP	DS
	ENDM

Bios_Data	SEGMENT
	ASSUME	CS:Bios_Data
