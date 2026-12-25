; Copyright (c) 2026 C. Klukas
; SPDX-License-Identifier: MIT
;
; EMMINIT.INC — Clean-room EMM386.EXE Device Initialization (discarded after
;               DEVICE= init): 386 check, switch parsing, UMA scanning,
;               XMS EMB allocation, 386 paging/GDT/IDT/TSS setup, V86 entry,
;               and XMS/INT 67h/INT 4Bh/INT 2Fh hook installation.

; ---------------------------------------------------------------------------
; Init-only scratch data (after RESIDENT_END -> discarded after DEVICE= init!)
; ---------------------------------------------------------------------------
INIT_REQ_OFF    DW      0
INIT_REQ_SEG    DW      0
OPT_FRAME_SEG   DW      0               ; user-requested FRAME=xxxx (0=auto)
OPT_FRAME_NONE  DB      0               ; 1 if FRAME=NONE or NOEMS
OPT_HIGHSCAN    DB      0
OPT_VERBOSE     DB      0
OPT_BAD         DB      0               ; an unknown parameter was given
OPT_MIN_KB      DW      0               ; MIN=
OPT_MAX_KB      DW      0               ; 0 = auto (half of free XMS, max 8MB;
                                        ;  NOEMS: MIN=)

TOTAL_UMB_4K    DW      0
UMB_TEMP_IDX    DW      0

; Upper Memory Map for A000h..FFFFh in 4 KB pages (96 entries):
;   0 = unscanned, 1 = free, 2 = ROM/excluded/occupied,
;   3 = forced I=, 4 = EMS page frame, 5 = allocated UMB
UMA_MAP         DB      96 DUP (0)

; Bootstrap 3-entry GDT used solely during unpaged PM EMB table setup
BOOT_GDTR       DW      23              ; 3 descriptors (24 bytes - 1)
BOOT_GDT_BASE   DD      0
        EVEN
BOOT_GDT        DB      8 DUP (0)       ; 00h: Null
                DB      0FFh,0FFh,0,0,0,9Ah,00h,0 ; 08h: 16-bit Code (patched)
                DB      0FFh,0FFh,0,0,0,92h,0CFh,0 ; 10h: 32-bit Flat 4GB Data

; Standard M1..M14 page frame table
M_FRAME_TAB     DW      0C000h,0C400h,0C800h,0CC00h,0D000h,0D400h,0D800h
                DW      0DC00h,0E000h,08000h,08400h,08800h,08C00h,09000h

; Auto-search order of 4KB page indices in UMA_MAP for 64KB EMS frame
AUTO_FRAME_ORD  DB      48, 64, 40, 44, 52, 56, 60, 0FFh

; Init messages
MSG_BANNER      DB      'CK-DOS 5.0 EMM386 Expanded Memory & UMB Manager',13,10,'$'
MSG_ERR_CPU     DB      'EMM386: 80386 or higher processor required.',13,10,'$'
MSG_ERR_V86     DB      'EMM386: Already running in Protected/V86 mode.',13,10,'$'
MSG_ERR_XMS     DB      'EMM386: XMS driver (HIMEM.SYS) not installed.',13,10,'$'
MSG_ERR_MEM     DB      'EMM386: Insufficient extended memory available.',13,10,'$'
MSG_ACTIVE      DB      'EMM386 installed successfully.$'
MSG_NOFRAME     DB      ' (no page frame)$'
MSG_BADPARM     DB      'Invalid parameter specified.',13,10,'$'
MSG_CRLF        DB      13,10,'$'

; Parameters of MS-DOS that are accepted and have no effect here (starts of
; words, each with its length)
IDLE_WORDS      DB      2,'A=',2,'B=',2,'D=',2,'H=',2,'L=',2,'W=',2,'ON',3,'OFF'
                DB      4,'AUTO',4,'WIN=',4,'ROM=',4,'NOHI',4,'NOMO',4,'NOTR'
                DB      4,'ALTB',0

; ---------------------------------------------------------------------------
; DEV_INIT_MAIN: Executed once when CONFIG.SYS loads DEVICE=EMM386.EXE
; ---------------------------------------------------------------------------
DEV_INIT_MAIN   PROC    NEAR
        PUSH    AX
        PUSH    BX
        PUSH    CX
        PUSH    DX
        PUSH    SI
        PUSH    DI
        PUSH    BP
        PUSH    DS
        PUSH    ES

        PUSH    CS
        POP     DS
        ASSUME  DS:CODE

        MOV     [CODE_SEG],CS
        MOV     [RM_JUMP_SEG],CS
        MOVZX   EAX,WORD PTR [CODE_SEG]
        SHL     EAX,4
        MOV     [CODE_PHYS],EAX

        ; Save request header pointer
        MOV     AX,WORD PTR [REQ_PTR]
        MOV     [INIT_REQ_OFF],AX
        MOV     AX,WORD PTR [REQ_PTR+2]
        MOV     [INIT_REQ_SEG],AX

        ; 1. Verify 80386+ CPU (IOPL bits 12..14 modifiable in FLAGS)
        PUSHF
        PUSHF
        POP     AX
        OR      AX,7000h
        PUSH    AX
        POPF
        PUSHF
        POP     AX
        POPF
        TEST    AX,7000h
        JNZ     DI_CPU_OK
        MOV     DX,OFFSET MSG_ERR_CPU
        JMP     DI_ABORT_MSG

DI_CPU_OK:
        ; 2. Verify CPU is in Real Mode (CR0.PE == 0 via SMSW)
        SMSW    AX
        TEST    AL,01h
        JZ      DI_RM_OK
        MOV     DX,OFFSET MSG_ERR_V86
        JMP     DI_ABORT_MSG

DI_RM_OK:
        ; 3. Verify HIMEM.SYS (XMS driver) is present
        MOV     AX,4300h
        INT     2Fh
        CMP     AL,80h
        JE      DI_XMS_OK
        MOV     DX,OFFSET MSG_ERR_XMS
        JMP     DI_ABORT_MSG

DI_XMS_OK:
        MOV     AX,4310h
        INT     2Fh
        MOV     WORD PTR [XMS_ORIG_ENTRY],BX
        MOV     WORD PTR [XMS_ORIG_ENTRY+2],ES

        ; Query initial A20 state from HIMEM before we take over virtual A20
        MOV     AH,07h
        CALL    DWORD PTR [XMS_ORIG_ENTRY]
        AND     AL,1
        MOV     [VIRT_A20],AL
        MOV     [A20_GLOB_FLAG],AL

        ; 4. Initialize UMA_MAP defaults and parse CONFIG.SYS command line
        CALL    INIT_UMA_DEFAULTS
        CALL    PARSE_INIT_ARGS

        ; If NOEMS, rename device header to 'EMMQXXX0' per EMM386 specification
        CMP     BYTE PTR [OPT_NOEMS],0
        JE      DI_KEEP_NAME
        MOV     BYTE PTR [DEV_NAME+3],'Q'
DI_KEEP_NAME:

        ; 5. Scan upper memory (C800h..EFFFh), place EMS page frame & UMBs
        CALL    SCAN_UPPER_MEMORY
        CALL    PLACE_EMS_FRAME
        CALL    PLAN_UMB_BLOCKS

        ; 6. Allocate and lock one contiguous XMS Extended Memory Block
        CALL    ALLOC_XMS_POOL
        JNC     DI_POOL_OK
        MOV     DX,OFFSET MSG_ERR_MEM
        JMP     DI_ABORT_MSG

DI_POOL_OK:
        ; 7. Initialize EMS handle 0, save slots, and VCPI defaults
        CALL    INIT_EMS_TABLES

        ; 8. Build PD, PT0..15, TSS, IOBM, GDT, IDT, UMB mappings in EMB
        ;    and transition directly into 80386 Paged V86 Mode!
        CALL    SETUP_PM_AND_ENTER_V86

        ; --- NOW RUNNING IN 80386 PAGED V86 MODE! ---
        ; 9. Install INT 67h, INT 4Bh (+ BDA VDS bit), INT 2Fh, and XMS hook
        CALL    INSTALL_V86_HOOKS

        MOV     BYTE PTR [INSTALLED_OK],1

        ; Print startup banner
        MOV     DX,OFFSET MSG_BANNER
        MOV     AH,09h
        INT     21h
        CMP     BYTE PTR [OPT_BAD],0
        JE      DI_PARMS_OK
        MOV     DX,OFFSET MSG_BADPARM
        MOV     AH,09h
        INT     21h
DI_PARMS_OK:
        MOV     DX,OFFSET MSG_ACTIVE
        MOV     AH,09h
        INT     21h
        CMP     WORD PTR [EMS_FRAME_SEG],0
        JNE     DI_NL
        CMP     BYTE PTR [OPT_NOEMS],0
        JNE     DI_NL
        MOV     DX,OFFSET MSG_NOFRAME
        MOV     AH,09h
        INT     21h
DI_NL:
        MOV     DX,OFFSET MSG_CRLF
        MOV     AH,09h
        INT     21h

        ; Return resident end to DOS SYSINIT
        MOV     ES,[INIT_REQ_SEG]
        MOV     DI,[INIT_REQ_OFF]
        MOV     WORD PTR ES:[DI+14],OFFSET RESIDENT_END
        MOV     WORD PTR ES:[DI+16],CS
        MOV     WORD PTR ES:[DI+3],0100h
        JMP     SHORT DI_EXIT

DI_ABORT_MSG:
        MOV     AH,09h
        INT     21h
        MOV     ES,[INIT_REQ_SEG]
        MOV     DI,[INIT_REQ_OFF]
        MOV     WORD PTR ES:[DI+14],0
        MOV     WORD PTR ES:[DI+16],CS
        MOV     WORD PTR ES:[DI+3],0100h

DI_EXIT:
        POP     ES
        POP     DS
        POP     BP
        POP     DI
        POP     SI
        POP     DX
        POP     CX
        POP     BX
        POP     AX
        RET
DEV_INIT_MAIN   ENDP

; ---------------------------------------------------------------------------
; INIT_UMA_DEFAULTS: Mark A000-C7FF and F000-FFFF occupied (2), C800-EFFF (0)
; ---------------------------------------------------------------------------
INIT_UMA_DEFAULTS PROC  NEAR
        PUSH    CS
        POP     ES
        MOV     DI,OFFSET UMA_MAP
        MOV     AL,2                    ; A000-C7FF = 40 pages (video + VGA ROM)
        MOV     CX,40
        CLD
        REP     STOSB
        XOR     AL,AL                   ; C800-EFFF = 40 pages (scannable)
        MOV     CX,40
        REP     STOSB
        MOV     AL,2                    ; F000-FFFF = 16 pages (system BIOS)
        MOV     CX,16
        REP     STOSB
        RET
INIT_UMA_DEFAULTS ENDP

; ---------------------------------------------------------------------------
; PARSE_INIT_ARGS: Parse CONFIG.SYS DEVICE=EMM386.EXE switches
; ---------------------------------------------------------------------------
PARSE_INIT_ARGS PROC    NEAR
        PUSH    DS
        PUSH    ES
        MOV     ES,[INIT_REQ_SEG]
        MOV     DI,[INIT_REQ_OFF]
        LDS     SI,ES:[DI+18]           ; DS:SI -> CONFIG.SYS line after '='
        ASSUME  DS:NOTHING

        ; Skip driver filename token
PIA_SKIP_EXE:
        LODSB
        CMP     AL,13
        JE      PIA_DONE
        CMP     AL,10
        JE      PIA_DONE
        OR      AL,AL
        JZ      PIA_DONE
        CMP     AL,' '
        JE      PIA_NEXT_TOK
        CMP     AL,9
        JE      PIA_NEXT_TOK
        JMP     SHORT PIA_SKIP_EXE

PIA_NEXT_TOK:
        LODSB
        CMP     AL,13
        JE      PIA_DONE
        CMP     AL,10
        JE      PIA_DONE
        OR      AL,AL
        JZ      PIA_DONE
        CMP     AL,' '
        JE      PIA_NEXT_TOK
        CMP     AL,9
        JE      PIA_NEXT_TOK
        CMP     AL,'/'
        JE      PIA_NEXT_TOK
        CMP     AL,'-'
        JE      PIA_NEXT_TOK
        DEC     SI                      ; DS:SI -> start of token

        ; Check decimal digit -> standalone EMS max KB
        MOV     AL,DS:[SI]
        CMP     AL,'0'
        JB      PIA_CHK_KW
        CMP     AL,'9'
        JA      PIA_CHK_KW
        CALL    PARSE_DEC16
        MOV     CS:[OPT_MAX_KB],AX
        JMP     PIA_SKIP_TOK

PIA_CHK_KW:
        ; Upper-case first 2 chars into AL, AH
        MOV     AL,DS:[SI]
        AND     AL,0DFh
        MOV     AH,DS:[SI+1]
        AND     AH,0DFh

        ; RAM
        CMP     AX,'AR'                 ; 'R','A'
        JNE     PIA_NOT_RAM
        MOV     AL,DS:[SI+2]
        AND     AL,0DFh
        CMP     AL,'M'
        JNE     PIA_NOT_RAM
        MOV     BYTE PTR CS:[OPT_UMB_EN],1
        MOV     BYTE PTR CS:[OPT_NOEMS],0
        JMP     PIA_SKIP_TOK
PIA_NOT_RAM:

        ; NOEMS / NOVCPI
        CMP     AX,'ON'                 ; 'N','O'
        JNE     PIA_NOT_NO
        MOV     AL,DS:[SI+2]
        AND     AL,0DFh
        CMP     AL,'E'
        JNE     PIA_CHK_NOVCPI
        MOV     BYTE PTR CS:[OPT_NOEMS],1
        MOV     BYTE PTR CS:[OPT_UMB_EN],1
        MOV     BYTE PTR CS:[OPT_FRAME_NONE],1
        JMP     PIA_SKIP_TOK
PIA_CHK_NOVCPI:
        CMP     AL,'V'
        JNE     PIA_NOT_NO
        MOV     BYTE PTR CS:[OPT_NOVCPI],1
        JMP     PIA_SKIP_TOK
PIA_NOT_NO:

        ; FRAME=xxxx or FRAME=NONE
        CMP     AX,'RF'                 ; 'F','R'
        JNE     PIA_NOT_FRAME
        ADD     SI,6                    ; skip "FRAME="
        MOV     AL,DS:[SI]
        AND     AL,0DFh
        CMP     AL,'N'
        JNE     PIA_FR_HEX
        MOV     BYTE PTR CS:[OPT_FRAME_NONE],1
        JMP     PIA_SKIP_TOK
PIA_FR_HEX:
        CALL    PARSE_HEX16
        AND     AX,0FF00h               ; 4KB aligned
        MOV     CS:[OPT_FRAME_SEG],AX
        JMP     PIA_SKIP_TOK
PIA_NOT_FRAME:

        ; I=xxxx-yyyy (include)
        CMP     AL,'I'
        JNE     PIA_NOT_INC
        CMP     BYTE PTR DS:[SI+1],'='
        JNE     PIA_NOT_INC
        ADD     SI,2
        MOV     BL,3                    ; forced include
        CALL    PARSE_UMA_RANGE
        JMP     PIA_SKIP_TOK
PIA_NOT_INC:

        ; X=xxxx-yyyy (exclude)
        CMP     AL,'X'
        JNE     PIA_NOT_EXC
        CMP     BYTE PTR DS:[SI+1],'='
        JNE     PIA_NOT_EXC
        ADD     SI,2
        MOV     BL,2                    ; excluded
        CALL    PARSE_UMA_RANGE
        JMP     PIA_SKIP_TOK
PIA_NOT_EXC:

        ; MIN=nnnn
        CMP     AX,'IM'                 ; 'M','I'
        JNE     PIA_NOT_MIN
        CMP     BYTE PTR DS:[SI+3],'='
        JNE     PIA_NOT_MIN
        ADD     SI,4
        CALL    PARSE_DEC16
        MOV     CS:[OPT_MIN_KB],AX
        JMP     PIA_SKIP_TOK
PIA_NOT_MIN:

        ; M1..M14
        CMP     AL,'M'
        JNE     PIA_NOT_MN
        MOV     AL,DS:[SI+1]
        CMP     AL,'1'
        JB      PIA_NOT_MN
        CMP     AL,'9'
        JA      PIA_NOT_MN
        INC     SI
        CALL    PARSE_DEC16
        CMP     AX,1
        JB      PIA_SKIP_TOK
        CMP     AX,14
        JA      PIA_SKIP_TOK
        DEC     AX
        SHL     AX,1
        MOV     BX,AX
        MOV     AX,CS:[M_FRAME_TAB+BX]
        MOV     CS:[OPT_FRAME_SEG],AX
        JMP     PIA_SKIP_TOK
PIA_NOT_MN:

        ; HIGHSCAN
        CMP     AX,'IH'                 ; 'H','I'
        JNE     PIA_NOT_HS
        MOV     BYTE PTR CS:[OPT_HIGHSCAN],1
        JMP     PIA_SKIP_TOK
PIA_NOT_HS:

        ; VERBOSE / V
        CMP     AL,'V'
        JNE     PIA_NOT_V
        MOV     BYTE PTR CS:[OPT_VERBOSE],1
        JMP     SHORT PIA_SKIP_TOK
PIA_NOT_V:

        ; Pmmmm (page frame, 16KB aligned)
        CMP     AL,'P'
        JNE     PIA_NOT_P
        INC     SI
        CALL    PARSE_HEX16
        CMP     BYTE PTR DS:[SI],' '
        JA      PIA_BAD
        TEST    AX,03FFh
        JNZ     PIA_BAD
        CMP     AX,0C000h
        JB      PIA_BAD
        MOV     CS:[OPT_FRAME_SEG],AX
        JMP     SHORT PIA_SKIP_TOK
PIA_BAD:
        MOV     BYTE PTR CS:[OPT_BAD],1
        JMP     SHORT PIA_SKIP_TOK
PIA_NOT_P:

        PUSH    CS
        POP     ES
        MOV     DI,OFFSET IDLE_WORDS
PIA_IDLE:
        MOV     CL,ES:[DI]
        XOR     CH,CH
        JCXZ    PIA_BAD
        INC     DI
        PUSH    SI
PIA_IDLE_CMP:
        LODSB
        CMP     AL,'a'
        JB      PIA_IDLE_UP
        AND     AL,0DFh
PIA_IDLE_UP:
        SCASB
        LOOPE   PIA_IDLE_CMP
        POP     SI
        JE      PIA_SKIP_TOK
        ADD     DI,CX
        JMP     SHORT PIA_IDLE

PIA_SKIP_TOK:
        LODSB
        CMP     AL,13
        JE      PIA_DONE
        CMP     AL,10
        JE      PIA_DONE
        OR      AL,AL
        JZ      PIA_DONE
        CMP     AL,' '
        JE      PIA_NEXT_TOK
        CMP     AL,9
        JE      PIA_NEXT_TOK
        JMP     PIA_SKIP_TOK

PIA_DONE:
        POP     ES
        POP     DS
        ASSUME  DS:CODE
        RET
PARSE_INIT_ARGS ENDP

; Parse unsigned decimal integer at DS:SI -> AX
PARSE_DEC16     PROC    NEAR
        XOR     AX,AX
        XOR     CX,CX
PD16_LP:
        MOV     CL,DS:[SI]
        CMP     CL,'0'
        JB      PD16_DN
        CMP     CL,'9'
        JA      PD16_DN
        SUB     CL,'0'
        MOV     DX,10
        MUL     DX
        ADD     AX,CX
        INC     SI
        JMP     SHORT PD16_LP
PD16_DN:
        RET
PARSE_DEC16     ENDP

; Parse up to 4 hex digits at DS:SI -> AX
PARSE_HEX16     PROC    NEAR
        XOR     AX,AX
PH16_LP:
        MOV     DL,DS:[SI]
        CMP     DL,'0'
        JB      PH16_DN
        CMP     DL,'9'
        JBE     PH16_DIG
        AND     DL,0DFh
        CMP     DL,'A'
        JB      PH16_DN
        CMP     DL,'F'
        JA      PH16_DN
        SUB     DL,'A' - 10
        JMP     SHORT PH16_ADD
PH16_DIG:
        SUB     DL,'0'
PH16_ADD:
        SHL     AX,4
        OR      AL,DL
        INC     SI
        JMP     SHORT PH16_LP
PH16_DN:
        RET
PARSE_HEX16     ENDP

; Parse xxxx-yyyy at DS:SI and mark UMA_MAP entries with BL (2=exc, 3=inc)
PARSE_UMA_RANGE PROC    NEAR
        CALL    PARSE_HEX16
        MOV     CX,AX                   ; start seg
        CMP     BYTE PTR DS:[SI],'-'
        JNE     PUR_DN
        INC     SI
        CALL    PARSE_HEX16             ; end seg
        MOV     DX,AX
        CMP     CX,0A000h
        JB      PUR_DN
        CMP     DX,CX
        JB      PUR_DN
        AND     CX,0FF00h               ; 4KB page align start
PUR_LP:
        CMP     CX,0F000h
        JAE     PUR_DN
        MOV     AX,CX
        SUB     AX,0A000h
        SHR     AX,8                    ; page index 0..79
        MOV     DI,AX
        MOV     BYTE PTR CS:[UMA_MAP+DI],BL
        ADD     CX,0100h
        JC      PUR_DN
        CMP     CX,DX
        JBE     PUR_LP
PUR_DN:
        RET
PARSE_UMA_RANGE ENDP

; ---------------------------------------------------------------------------
; SCAN_UPPER_MEMORY: Scan C800h..EFFFh (UMA_MAP[40..79]) for ROMs / free UMA
; ---------------------------------------------------------------------------
SCAN_UPPER_MEMORY PROC  NEAR
        MOV     BX,40                   ; C800h
SUM_LP:
        CMP     BX,80                   ; stop before F000h
        JAE     SUM_DONE
        CMP     BYTE PTR [UMA_MAP+BX],0 ; already X= (2) or I= (3)?
        JNE     SUM_NX

        ; Compute segment = A000h + BX * 100h
        MOV     AX,BX
        SHL     AX,8
        ADD     AX,0A000h
        MOV     ES,AX

        ; Check Option ROM signature 55AAh at +0000h or +0800h
        CMP     WORD PTR ES:[0],0AA55h
        JE      SUM_ROM_0
        CMP     WORD PTR ES:[0800h],0AA55h
        JE      SUM_ROM_2K

        ; Check if all 2048 words of 4KB page are uniform 0000h or FFFFh
        ; (open bus = FFFFh, unmapped/HIMEM clean shadow RAM = 0000h)
        MOV     DX,ES:[0]
        OR      DX,DX
        JZ      SUM_CHK_UNIF
        CMP     DX,0FFFFh
        JNE     SUM_OCCUPIED
SUM_CHK_UNIF:
        XOR     DI,DI
        MOV     CX,2048
        MOV     AX,DX
        CLD
        REPE    SCASW
        JNE     SUM_OCCUPIED
        MOV     BYTE PTR [UMA_MAP+BX],1 ; clean free upper memory!
        JMP     SHORT SUM_NX

SUM_ROM_0:
        XOR     AH,AH
        MOV     AL,ES:[2]               ; ROM length in 512B blocks
        ADD     AX,7
        SHR     AX,3                    ; round up to 4KB pages
        OR      AX,AX
        JNZ     SUM_MARK_ROM
        INC     AX
        JMP     SHORT SUM_MARK_ROM

SUM_ROM_2K:
        XOR     AH,AH
        MOV     AL,ES:[0802h]
        ADD     AX,4 + 7                ; +2KB offset
        SHR     AX,3
        OR      AX,AX
        JNZ     SUM_MARK_ROM
        INC     AX

SUM_MARK_ROM:
        MOV     CX,AX
SUM_MR_LP:
        CMP     BX,80
        JAE     SUM_DONE
        CMP     BYTE PTR [UMA_MAP+BX],3 ; never override explicit I=
        JE      SUM_MR_SK
        MOV     BYTE PTR [UMA_MAP+BX],2
SUM_MR_SK:
        INC     BX
        LOOP    SUM_MR_LP
        JMP     SUM_LP

SUM_OCCUPIED:
        MOV     BYTE PTR [UMA_MAP+BX],2
SUM_NX:
        INC     BX
        JMP     SUM_LP

SUM_DONE:
        RET
SCAN_UPPER_MEMORY ENDP

; ---------------------------------------------------------------------------
; PLACE_EMS_FRAME: Locate 64 KB (16 contiguous 4KB pages) for EMS page frame
; ---------------------------------------------------------------------------
PLACE_EMS_FRAME PROC    NEAR
        MOV     WORD PTR [EMS_FRAME_SEG],0
        CMP     BYTE PTR [OPT_NOEMS],0
        JNE     PEF_DONE
        CMP     BYTE PTR [OPT_FRAME_NONE],0
        JNE     PEF_DONE

        MOV     AX,[OPT_FRAME_SEG]
        OR      AX,AX
        JZ      PEF_AUTO
        CMP     AX,0A000h
        JB      PEF_DONE
        CMP     AX,0E000h
        JA      PEF_DONE
        SUB     AX,0A000h
        SHR     AX,8                    ; page index
        MOV     BX,AX
        CALL    CHECK_16_FREE
        JC      PEF_DONE
        JMP     SHORT PEF_ASSIGN

PEF_AUTO:
        MOV     SI,OFFSET AUTO_FRAME_ORD
PEF_A_LP:
        MOV     AL,[SI]
        INC     SI
        CMP     AL,0FFh
        JE      PEF_DONE
        XOR     BH,BH
        MOV     BL,AL
        CALL    CHECK_16_FREE
        JC      PEF_A_LP

PEF_ASSIGN:
        MOV     AX,BX
        SHL     AX,8
        ADD     AX,0A000h
        MOV     [EMS_FRAME_SEG],AX
        MOV     CX,16
PEF_MK:
        MOV     BYTE PTR [UMA_MAP+BX],4 ; assigned to EMS page frame
        INC     BX
        LOOP    PEF_MK

PEF_DONE:
        RET
PLACE_EMS_FRAME ENDP

; Check if 16 contiguous UMA_MAP pages starting at BX are free (1) or I= (3)
CHECK_16_FREE   PROC    NEAR
        PUSH    BX
        PUSH    CX
        MOV     CX,16
C16_LP:
        CMP     BX,80
        JAE     C16_NO
        MOV     AL,[UMA_MAP+BX]
        CMP     AL,1
        JE      C16_OK
        CMP     AL,3
        JNE     C16_NO
C16_OK:
        INC     BX
        LOOP    C16_LP
        CLC
        JMP     SHORT C16_RET
C16_NO:
        STC
C16_RET:
        POP     CX
        POP     BX
        RET
CHECK_16_FREE   ENDP

; ---------------------------------------------------------------------------
; PLAN_UMB_BLOCKS: Collect contiguous free UMA runs into UMB_LIST (if RAM/NOEMS)
; ---------------------------------------------------------------------------
PLAN_UMB_BLOCKS PROC    NEAR
        MOV     WORD PTR [TOTAL_UMB_4K],0
        CMP     BYTE PTR [OPT_UMB_EN],0
        JE      PUB_DONE

        MOV     DI,OFFSET UMB_LIST
        XOR     BX,BX                   ; UMA_MAP index 0..79
        XOR     DX,DX                   ; active UMB slot count
PUB_SCAN:
        CMP     BX,80
        JAE     PUB_DONE
        MOV     AL,[UMA_MAP+BX]
        CMP     AL,1
        JE      PUB_RUN
        CMP     AL,3
        JE      PUB_RUN
        INC     BX
        JMP     SHORT PUB_SCAN

PUB_RUN:
        CMP     DX,MAX_UMB_BLOCKS
        JAE     PUB_DONE
        MOV     SI,BX                   ; start page index
        XOR     CX,CX                   ; run length in 4KB pages
PUB_RUN_LP:
        CMP     BX,80
        JAE     PUB_RUN_END
        MOV     AL,[UMA_MAP+BX]
        CMP     AL,1
        JE      PUB_RUN_TAKE
        CMP     AL,3
        JNE     PUB_RUN_END
PUB_RUN_TAKE:
        MOV     BYTE PTR [UMA_MAP+BX],5 ; assigned to UMB
        INC     CX
        INC     BX
        JMP     SHORT PUB_RUN_LP

PUB_RUN_END:
        MOV     BYTE PTR [DI+0],1       ; free UMB block
        MOV     BYTE PTR [DI+1],0
        MOV     AX,SI
        SHL     AX,8
        ADD     AX,0A000h
        MOV     [DI+2],AX               ; segment
        MOV     AX,CX
        SHL     AX,8                    ; 4KB pages * 100h paras
        MOV     [DI+4],AX               ; size in paras
        ADD     [TOTAL_UMB_4K],CX
        ADD     DI,6
        INC     DX
        JMP     SHORT PUB_SCAN

PUB_DONE:
        RET
PLAN_UMB_BLOCKS ENDP

; ---------------------------------------------------------------------------
; ALLOC_XMS_POOL: Allocate & lock one contiguous XMS EMB from HIMEM.SYS
; ---------------------------------------------------------------------------
ALLOC_XMS_POOL  PROC    NEAR
        CALL    ID_TABLE_COUNT
        ; Query free XMS (AH=08h -> AX = largest free block in KB)
        MOV     AH,08h
        CALL    DWORD PTR [XMS_ORIG_ENTRY]
        OR      AX,AX
        JZ      AXP_FAIL
        MOV     CX,AX                   ; CX = largest free XMS in KB

        ; Required base KB = EMB_OVERHEAD_KB + 4 (align) + TOTAL_UMB_4K * 4
        ;                  + 4 per identity page table above 64 MB
        MOV     BX,[TOTAL_UMB_4K]
        ADD     BX,[ID_XTRA_TABLES]
        SHL     BX,2
        ADD     BX,EMB_OVERHEAD_KB + 4
        CMP     CX,BX
        JB      AXP_FAIL

        ; Determine EMS + VCPI pool KB from remaining XMS
        MOV     AX,CX
        SUB     AX,BX                   ; AX = available KB above overhead + UMBs
        CMP     WORD PTR [OPT_MAX_KB],0
        JE      AXP_AUTO_SIZE
        MOV     DX,[OPT_MAX_KB]
        CMP     DX,AX
        JBE     AXP_CAP_32M
        MOV     DX,AX
        JMP     SHORT AXP_CAP_32M
AXP_AUTO_SIZE:
        ; NOEMS: only what MIN= keeps for VCPI. A DOS extender takes XMS
        ; memory (below VCPI's DE02h address) if VCPI has none; MS-DOS 5's
        ; EMM386 leaves it none either.
        XOR     DX,DX
        CMP     BYTE PTR [OPT_NOEMS],0
        JNE     AXP_MIN
        ; RAM: half of remaining XMS (at least MIN=, up to 8192 KB)
        MOV     DX,AX
        SHR     DX,1
        CMP     DX,8192
        JBE     AXP_MIN
        MOV     DX,8192
AXP_MIN:
        CMP     DX,[OPT_MIN_KB]
        JAE     AXP_CAP_32M
        MOV     DX,[OPT_MIN_KB]
        CMP     DX,AX
        JBE     AXP_CAP_32M
        MOV     DX,AX
AXP_CAP_32M:
        ; Cap pool pages at MAX_POOL_4K (8192 * 4KB = 32768 KB)
        MOV     AX,[TOTAL_UMB_4K]
        SHL     AX,2
        ADD     AX,DX                   ; total pool KB (UMBs + EMS/VCPI)
        CMP     AX,32000
        JBE     AXP_ALIGN16
        MOV     AX,32000
        SUB     AX,[TOTAL_UMB_4K]
        SUB     AX,[TOTAL_UMB_4K]
        SUB     AX,[TOTAL_UMB_4K]
        SUB     AX,[TOTAL_UMB_4K]
        MOV     DX,AX
AXP_ALIGN16:
        AND     DX,0FFF0h               ; round EMS/VCPI KB to 16 KB multiple
        ADD     DX,BX                   ; total EMB KB to request from HIMEM
        MOV     [EMB_SIZE_KB],DX

        ; Allocate EMB via HIMEM AH=09h
        MOV     AH,09h
        CALL    DWORD PTR [XMS_ORIG_ENTRY]
        CMP     AX,1
        JNE     AXP_FAIL
        MOV     [XMS_EMB_HDL],DX

        ; Lock EMB via HIMEM AH=0Ch -> DX:BX = 32-bit physical base address
        MOV     AH,0Ch
        CALL    DWORD PTR [XMS_ORIG_ENTRY]
        CMP     AX,1
        JNE     AXP_FAIL

        ; Assemble 32-bit physical base and 4KB-align up
        MOVZX   EAX,DX
        SHL     EAX,16
        MOV     AX,BX
        ADD     EAX,0FFFh
        AND     EAX,0FFFFF000h
        MOV     [POOL_PHYS_BASE],EAX

        ; Compute all fixed EMB physical addresses
        MOV     [PD_PHYS],EAX
        ADD     EAX,EMB_OFF_PT0
        MOV     [PT0_PHYS],EAX
        MOV     EAX,[POOL_PHYS_BASE]
        ADD     EAX,EMB_OFF_R0STK
        MOV     [R0_STACK_PHYS],EAX
        MOV     EAX,[POOL_PHYS_BASE]
        ADD     EAX,EMB_OFF_TSS
        MOV     [TSS_PHYS],EAX
        MOV     EAX,[POOL_PHYS_BASE]
        ADD     EAX,EMB_OFF_GDT
        MOV     [GDT_PHYS],EAX
        MOV     EAX,[POOL_PHYS_BASE]
        ADD     EAX,EMB_OFF_IDT
        MOV     [IDT_PHYS],EAX
        MOV     EAX,[POOL_PHYS_BASE]
        ADD     EAX,EMB_OFF_EMSOWN
        MOV     [EMSOWN_PHYS],EAX
        MOV     EAX,[POOL_PHYS_BASE]
        ADD     EAX,EMB_OFF_EMSLOG
        MOV     [EMSLOG_PHYS],EAX
        MOV     EAX,[POOL_PHYS_BASE]
        ADD     EAX,EMB_OFF_EMSPHY
        MOV     [EMSPHY_PHYS],EAX
        MOV     EAX,[POOL_PHYS_BASE]
        ADD     EAX,EMB_OFF_GEMMIS
        MOV     [GEMMIS_PHYS],EAX
        MOV     EAX,[POOL_PHYS_BASE]
        ADD     EAX,EMB_OFF_DMABUF
        MOV     [DMABUF_PHYS],EAX
        MOV     EAX,[POOL_PHYS_BASE]
        ADD     EAX,EMB_OVERHEAD_KB * 1024
        MOV     [ID_XTRA_PHYS],EAX
        MOVZX   EDX,WORD PTR [ID_XTRA_TABLES]
        SHL     EDX,12
        ADD     EAX,EDX
        MOV     [POOL_FREE_BASE],EAX

        ; Compute usable pool size (without the page for the alignment)
        MOVZX   ECX,WORD PTR [EMB_SIZE_KB]
        SHL     ECX,10                  ; total EMB bytes
        MOV     [EMB_SIZE_BYTES],ECX
        SUB     ECX,1000h
        ADD     ECX,[POOL_PHYS_BASE]    ; aligned physical end
        SUB     ECX,[POOL_FREE_BASE]
        SHR     ECX,12                  ; total 4 KB pages in pool
        CMP     ECX,MAX_POOL_4K
        JBE     AXP_CNT_OK
        MOV     ECX,MAX_POOL_4K
AXP_CNT_OK:
        MOV     [POOL_TOTAL_4K],CX
        MOV     [POOL_FREE_4K],CX

        ; Reserve TOTAL_UMB_4K pages at top/bottom? Reserve at bottom during PM init;
        ; remaining pages form the EMS/VCPI pool!
        MOV     AX,CX
        SUB     AX,[TOTAL_UMB_4K]
        SHR     AX,2                    ; 16 KB EMS pages available
        CMP     AX,MAX_EMS_PAGES
        JBE     AXP_EMS_OK
        MOV     AX,MAX_EMS_PAGES
AXP_EMS_OK:
        MOV     [EMS_TOTAL_16K],AX
        MOV     [EMS_MAX_16K],AX
        MOV     [EMS_MAX_SLOTS],AX
        CLC
        RET
AXP_FAIL:
        STC
        RET
ALLOC_XMS_POOL  ENDP

; ---------------------------------------------------------------------------
; ID_TABLE_COUNT: [RAM_PHYS_END] = end of the RAM (INT 15h AX=E801h; without
; it XMS 2.0's 1 MB + 64 MB), [ID_XTRA_TABLES] = identity page tables the RAM
; above 64 MB needs
; ---------------------------------------------------------------------------
ID_TABLE_COUNT  PROC    NEAR
        MOV     AX,0E801h
        INT     15h
        MOV     ESI,1024 + 65536        ; in KB
        JC      ITC_SET
        MOV     SI,AX                   ; KB from 1 MB to 16 MB
        OR      SI,BX
        JNZ     ITC_AXBX
        MOV     AX,CX                   ; (some BIOSes answer in CX/DX)
        MOV     BX,DX
ITC_AXBX:
        MOVZX   ESI,AX
        ADD     ESI,1024
        OR      BX,BX                   ; 64 KB blocks above 16 MB
        JZ      ITC_SET
        MOVZX   ESI,BX
        SHL     ESI,6
        ADD     ESI,16384
ITC_SET:
        MOV     EAX,ESI
        SHL     EAX,10
        MOV     [RAM_PHYS_END],EAX
        LEA     EAX,[ESI+4095]
        SHR     EAX,12                  ; 4 MB tables
        SUB     AX,MAX_ID_TABLES
        JA      ITC_STORE
        XOR     AX,AX
ITC_STORE:
        MOV     [ID_XTRA_TABLES],AX
        RET
ID_TABLE_COUNT  ENDP

; ---------------------------------------------------------------------------
; MAP_ID_TABLES: CX page tables at physical EBX, their PDEs at EDI, mapping
; identity from the PTE in EAX on (all three advance).  ES = flat.
; ---------------------------------------------------------------------------
MAP_ID_TABLES   PROC    NEAR
MIT_LP: OR      CX,CX
        JZ      MIT_DN
        PUSH    CX
        MOV     EDX,EBX
        OR      EDX,PTE_URW
        MOV     ES:[EDI],EDX
        ADD     EDI,4
        MOV     CX,1024
MIT_PTE:
        MOV     ES:[EBX],EAX
        ADD     EBX,4
        ADD     EAX,1000h
        LOOP    MIT_PTE
        POP     CX
        DEC     CX
        JMP     MIT_LP
MIT_DN: RET
MAP_ID_TABLES   ENDP

; ---------------------------------------------------------------------------
; INIT_EMS_TABLES: Initialize handle 0, save map slots, current map
; ---------------------------------------------------------------------------
INIT_EMS_TABLES PROC    NEAR
        MOV     BYTE PTR [EMS_HDL_ACTIVE+0],1   ; Handle 0 (OS) open with 0 pages
        MOV     WORD PTR [EMS_HDL_PAGES+0],0
        MOV     CX,MAX_MAP_PAGES
        MOV     DI,OFFSET EMS_CUR_MAP
        MOV     AX,0FFFFh
        PUSH    CS
        POP     ES
        CLD
        REP     STOSW
        MOV     CX,MAX_SAVE_SLOTS
        MOV     DI,OFFSET SAVE_HDL
        REP     STOSW
        RET
INIT_EMS_TABLES ENDP

; ---------------------------------------------------------------------------
; SETUP_PM_AND_ENTER_V86:
;   Briefly enters Unpaged Protected Mode (CR0.PE=1, PG=0) with flat 4GB ES,
;   populates PD, PT0..15, TSS+IOBM, GDT, IDT, EMSOWN, and maps UMB pages in
;   PT0, then enables Paging (CR0.PG=1), loads TSS, and executes IRETD into
;   V86 Mode right back to our caller!
; ---------------------------------------------------------------------------
SETUP_PM_AND_ENTER_V86 PROC NEAR
        CLI
        ; Save real-mode return registers & stack
        PUSHF
        POP     WORD PTR [SAVE_RM_FLAGS]
        MOV     [SAVE_RM_SS],SS
        MOV     [SAVE_RM_SP],SP
        MOV     [SAVE_RM_DS],DS
        MOV     [SAVE_RM_ES],ES
        MOV     [SAVE_RM_FS],FS
        MOV     [SAVE_RM_GS],GS

        ; Patch bootstrap GDT descriptor 08h with CODE_PHYS
        MOV     EAX,[CODE_PHYS]
        MOV     WORD PTR [BOOT_GDT + 8 + 2],AX
        SHR     EAX,16
        MOV     BYTE PTR [BOOT_GDT + 8 + 4],AL
        MOV     BYTE PTR [BOOT_GDT + 8 + 7],AH
        MOV     EAX,[CODE_PHYS]
        XOR     EBX,EBX
        MOV     BX,OFFSET BOOT_GDT
        ADD     EAX,EBX
        MOV     [BOOT_GDT_BASE],EAX

        ; Ensure physical A20 is enabled on hardware
        IN      AL,92h
        TEST    AL,02h
        JNZ     SPEV_A20_OK
        OR      AL,02h
        AND     AL,0FEh
        OUT     92h,AL
SPEV_A20_OK:
        DB      66h
        LGDT    FWORD PTR CS:[BOOT_GDTR]
        MOV     EAX,CR0
        OR      EAX,00000001h           ; PE=1 (unpaged PM)
        MOV     CR0,EAX
        DB      0EAh
        DW      OFFSET SPEV_PM_UNPAGED
        DW      0008h

SPEV_PM_UNPAGED:
        ; ES, FS, GS = BOOT_GDT's flat 4 GB data (10h) for the EMB writes.
        ; DS keeps its cached real-mode descriptor (CODE_PHYS) until the
        ; permanent GDT is loaded and SEL_R0_DATA16 replaces it.
        MOV     AX,0010h
        MOV     ES,AX
        MOV     FS,AX
        MOV     GS,AX

        ; 1. Build permanent GDT at [GDT_PHYS] (8 descriptors = 64 bytes)
        MOV     EDI,[GDT_PHYS]
        XOR     EAX,EAX
        MOV     CX,16
        CLD
SPEV_ZGDT:
        MOV     ES:[EDI],EAX
        ADD     EDI,4
        LOOP    SPEV_ZGDT

        MOV     EDI,[GDT_PHYS]
        ; 08h: SEL_R0_CODE16 (16-bit Ring-0 Code, base=CODE_PHYS, limit=FFFFh)
        MOV     EAX,[CODE_PHYS]
        MOV     WORD PTR ES:[EDI+08h+0],0FFFFh
        MOV     WORD PTR ES:[EDI+08h+2],AX
        SHR     EAX,16
        MOV     BYTE PTR ES:[EDI+08h+4],AL
        MOV     BYTE PTR ES:[EDI+08h+5],9Ah
        MOV     BYTE PTR ES:[EDI+08h+6],00h
        MOV     BYTE PTR ES:[EDI+08h+7],AH

        ; 10h: SEL_R0_DATA16 (16-bit Ring-0 Data, base=CODE_PHYS, limit=FFFFh)
        MOV     EAX,[CODE_PHYS]
        MOV     WORD PTR ES:[EDI+10h+0],0FFFFh
        MOV     WORD PTR ES:[EDI+10h+2],AX
        SHR     EAX,16
        MOV     BYTE PTR ES:[EDI+10h+4],AL
        MOV     BYTE PTR ES:[EDI+10h+5],92h
        MOV     BYTE PTR ES:[EDI+10h+6],00h
        MOV     BYTE PTR ES:[EDI+10h+7],AH

        ; 18h: SEL_FLAT_DATA (32-bit Flat 4GB Data, base=0, limit=FFFFFh*4KB)
        MOV     WORD PTR ES:[EDI+18h+0],0FFFFh
        MOV     WORD PTR ES:[EDI+18h+2],0000h
        MOV     BYTE PTR ES:[EDI+18h+4],00h
        MOV     BYTE PTR ES:[EDI+18h+5],92h
        MOV     BYTE PTR ES:[EDI+18h+6],0CFh
        MOV     BYTE PTR ES:[EDI+18h+7],00h

        ; 20h: SEL_R0_STACK (16-bit Ring-0 Stack, base=R0_STACK_PHYS, limit=0FFFh, B=0)
        MOV     EAX,[R0_STACK_PHYS]
        MOV     WORD PTR ES:[EDI+20h+0],0FFFh
        MOV     WORD PTR ES:[EDI+20h+2],AX
        SHR     EAX,16
        MOV     BYTE PTR ES:[EDI+20h+4],AL
        MOV     BYTE PTR ES:[EDI+20h+5],92h
        MOV     BYTE PTR ES:[EDI+20h+6],00h
        MOV     BYTE PTR ES:[EDI+20h+7],AH

        ; 28h: SEL_TSS (32-bit Available TSS, base=TSS_PHYS, limit=2068h)
        MOV     EAX,[TSS_PHYS]
        MOV     WORD PTR ES:[EDI+28h+0],2068h   ; 104 + 8192 bytes
        MOV     WORD PTR ES:[EDI+28h+2],AX
        SHR     EAX,16
        MOV     BYTE PTR ES:[EDI+28h+4],AL
        MOV     BYTE PTR ES:[EDI+28h+5],89h     ; Present, 32-bit Available TSS
        MOV     BYTE PTR ES:[EDI+28h+6],00h
        MOV     BYTE PTR ES:[EDI+28h+7],AH

        ; 30h: SEL_REAL_DATA (16-bit 64KB R/W Data, base=0)
        MOV     WORD PTR ES:[EDI+30h+0],0FFFFh
        MOV     WORD PTR ES:[EDI+30h+2],0000h
        MOV     BYTE PTR ES:[EDI+30h+4],00h
        MOV     BYTE PTR ES:[EDI+30h+5],92h
        MOV     BYTE PTR ES:[EDI+30h+6],00h
        MOV     BYTE PTR ES:[EDI+30h+7],00h

        ; Load permanent GDT and clean Ring-0 selectors immediately!
        MOV     WORD PTR [PM_GDTR],63           ; 8 descriptors = 64B - 1
        MOV     EAX,[GDT_PHYS]
        MOV     DWORD PTR [PM_GDTR+2],EAX
        DB      66h
        LGDT    FWORD PTR [PM_GDTR]
        DB      0EAh
        DW      OFFSET SPEV_PERM_GDT
        DW      SEL_R0_CODE16

SPEV_PERM_GDT:
        MOV     AX,SEL_R0_DATA16
        MOV     DS,AX
        MOV     AX,SEL_FLAT_DATA
        MOV     ES,AX
        MOV     FS,AX
        MOV     GS,AX
        MOV     AX,SEL_R0_STACK
        MOV     SS,AX
        MOV     ESP,R0_ESP0

        ; 2. Build Page Directory (1024 PDEs) & identity page tables for all RAM
        MOV     EDI,[PD_PHYS]
        XOR     EAX,EAX
        MOV     CX,1024
SPEV_ZPD:
        MOV     ES:[EDI],EAX
        ADD     EDI,4
        LOOP    SPEV_ZPD

        MOV     EDI,[PD_PHYS]
        MOV     EBX,[PT0_PHYS]
        MOV     EAX,PTE_URW             ; physical 00000000h | P|RW|U
        MOV     CX,MAX_ID_TABLES        ; 0..64 MB
        CALL    MAP_ID_TABLES
        MOV     EBX,[ID_XTRA_PHYS]
        MOV     CX,[ID_XTRA_TABLES]     ; the RAM above
        CALL    MAP_ID_TABLES

        ; 3. Allocate physical 4KB pages from POOL_BITMAP for every UMB page
        ;    (UMA_MAP[idx] == 5) and wire PT0 PTEs + zero each UMB page!
        XOR     BX,BX                   ; UMA_MAP index 0..79
SPEV_UMB_LP:
        CMP     BX,80
        JAE     SPEV_UMB_DN
        CMP     BYTE PTR [UMA_MAP+BX],5
        JNE     SPEV_UMB_NX
        ; Allocate 4KB page from top down (keeps bottom 16KB aligned for EMS!)
        CALL    POOL_ALLOC_4K_TOP       ; EDX = physical 4KB address
        JC      SPEV_UMB_NX
        ; Zero the 4KB physical UMB page
        PUSH    EDI
        MOV     EDI,EDX
        XOR     EAX,EAX
        MOV     CX,1024
SPEV_ZUMB:
        MOV     ES:[EDI],EAX
        ADD     EDI,4
        LOOP    SPEV_ZUMB
        POP     EDI
        ; Compute PT0 PTE index for A0000h + BX * 1000h = (0A0h + BX)
        MOVZX   EDI,BX
        ADD     EDI,0A0h
        SHL     EDI,2
        ADD     EDI,[PT0_PHYS]
        MOV     EAX,EDX
        OR      EAX,PTE_URW
        MOV     ES:[EDI],EAX
SPEV_UMB_NX:
        INC     BX
        JMP     SHORT SPEV_UMB_LP
SPEV_UMB_DN:

        ; 4. Initialize EMSOWN table in EMB to 0FFFFh (all free)
        MOV     EDI,[EMSOWN_PHYS]
        MOV     EAX,0FFFFFFFFh
        MOV     CX,MAX_EMS_PAGES / 2
SPEV_ZOWN:
        MOV     ES:[EDI],EAX
        ADD     EDI,4
        LOOP    SPEV_ZOWN

        ; 5. Build 32-bit TSS (104 bytes) + 8 KB I/O Permission Bitmap at [TSS_PHYS]
        MOV     EDI,[TSS_PHYS]
        XOR     EAX,EAX
        MOV     CX,(104 + 8192 + 4) / 4
SPEV_ZTSS:
        MOV     ES:[EDI],EAX
        ADD     EDI,4
        LOOP    SPEV_ZTSS

        MOV     EDI,[TSS_PHYS]
        MOV     EAX,R0_ESP0
        MOV     ES:[EDI+04h],EAX                ; ESP0
        MOV     WORD PTR  ES:[EDI+08h],SEL_R0_STACK   ; SS0
        MOV     EAX,[PD_PHYS]
        MOV     DWORD PTR ES:[EDI+1Ch],EAX            ; CR3
        MOV     WORD PTR  ES:[EDI+66h],104            ; IOMapBase = 104
        ; Trap the A20 gates in the IOBM: port 92h and the 8042's 60h, 64h
        OR      BYTE PTR ES:[EDI + 104 + (92h SHR 3)], (1 SHL (92h AND 7))
        OR      BYTE PTR ES:[EDI + 104 + (60h SHR 3)], (1 SHL (60h AND 7)) OR (1 SHL (64h AND 7))
        ; Terminating 0FFh byte at end of 8 KB IOBM
        MOV     BYTE PTR ES:[EDI + 104 + 8192], 0FFh

        ; 6. Build 256-entry 32-bit IDT at [IDT_PHYS] (Interrupt Gates, type 8Eh)
        MOV     EDI,[IDT_PHYS]
        MOV     AX,OFFSET IDT_STUB_BASE
        MOV     CX,256
SPEV_IDT_LP:
        MOV     WORD PTR ES:[EDI+0],AX          ; offset 0..15
        MOV     WORD PTR ES:[EDI+2],SEL_R0_CODE16
        MOV     BYTE PTR ES:[EDI+4],0
        MOV     BYTE PTR ES:[EDI+5],8Eh         ; Present, DPL=0, 32-bit Int Gate
        MOV     WORD PTR ES:[EDI+6],0           ; offset 16..31
        ADD     AX,5                            ; each stub is 5 bytes
        ADD     EDI,8
        LOOP    SPEV_IDT_LP

        ; Override #UD (06h) and exception/IRQ discriminator vectors 08h, 0Ah..0Eh
        MOV     EDI,[IDT_PHYS]
        MOV     WORD PTR ES:[EDI + 06h*8], OFFSET IDT_VEC_06
        MOV     WORD PTR ES:[EDI + 08h*8], OFFSET IDT_VEC_08
        MOV     WORD PTR ES:[EDI + 0Ah*8], OFFSET IDT_VEC_0A
        MOV     WORD PTR ES:[EDI + 0Bh*8], OFFSET IDT_VEC_0B
        MOV     WORD PTR ES:[EDI + 0Ch*8], OFFSET IDT_VEC_0C
        MOV     WORD PTR ES:[EDI + 0Dh*8], OFFSET IDT_VEC_0D
        MOV     WORD PTR ES:[EDI + 0Eh*8], OFFSET IDT_VEC_0E
        ; INT3 (CCh) and INTO (CEh) from V86 go straight to their stubs and
        ; are reflected; with DPL 0 they would raise #GP like any INT n.
        MOV     BYTE PTR ES:[EDI + 03h*8 + 5], 0EEh
        MOV     BYTE PTR ES:[EDI + 04h*8 + 5], 0EEh

        MOV     WORD PTR [PM_IDTR],2047         ; 256 * 8 - 1
        MOV     EAX,[IDT_PHYS]
        MOV     DWORD PTR [PM_IDTR+2],EAX
        DB      66h
        LIDT    FWORD PTR [PM_IDTR]

        ; 7. Enable Paging (CR3 = PD_PHYS, CR0.PG = 1), load TSS & LDTR=0!
        MOV     EAX,[PD_PHYS]
        MOV     CR3,EAX
        MOV     EAX,CR0
        OR      EAX,80000001h
        MOV     CR0,EAX
        MOV     AX,SEL_TSS
        LTR     AX
        XOR     AX,AX
        LLDT    AX

        ; Apply initial virtual A20 state to HMA PTEs 256..271
        MOV     AL,[VIRT_A20]
        CALL    PM_SET_A20

        ; 8. Build 9-dword V86 IRETD frame returning straight to SPEV_IN_V86!
        MOVZX   EAX,WORD PTR [SAVE_RM_GS]
        PUSH    EAX
        MOVZX   EAX,WORD PTR [SAVE_RM_FS]
        PUSH    EAX
        MOVZX   EAX,WORD PTR [SAVE_RM_DS]
        PUSH    EAX
        MOVZX   EAX,WORD PTR [SAVE_RM_ES]
        PUSH    EAX
        MOVZX   EAX,WORD PTR [SAVE_RM_SS]
        PUSH    EAX
        MOVZX   EAX,WORD PTR [SAVE_RM_SP]
        PUSH    EAX
        MOVZX   EAX,WORD PTR [SAVE_RM_FLAGS]
        AND     AX,0FFFh
        OR      EAX,00023202h           ; VM=1, IOPL=3, IF=1 (as MS EMM386)
        PUSH    EAX
        MOVZX   EAX,WORD PTR [CODE_SEG]
        PUSH    EAX
        XOR     EAX,EAX
        MOV     AX,OFFSET SPEV_IN_V86
        PUSH    EAX

        MOV     BYTE PTR [IN_V86_MODE],1
        IRETD

SPEV_IN_V86:
        ; Back in V86 mode with DS=CODE, original DOS stack, interrupts enabled!
        RET
SETUP_PM_AND_ENTER_V86 ENDP

; ---------------------------------------------------------------------------
; INSTALL_V86_HOOKS: Install INT 67h, INT 4Bh (+ BDA VDS bit), INT 2Fh, XMS hook
; ---------------------------------------------------------------------------
INSTALL_V86_HOOKS PROC  NEAR
        ; 1. Hook INT 67h -> CODE:INT67_V86_STUB (so ES:000Ah == 'EMMXXXX0')
        MOV     DX,OFFSET INT67_V86_STUB
        MOV     AX,2567h
        INT     21h

        ; 2. Hook INT 4Bh -> CODE:INT4B_V86_STUB and set BDA 40:7Bh bit 5 (VDS)
        MOV     AX,354Bh
        INT     21h
        MOV     WORD PTR [OLD_INT4B],BX
        MOV     WORD PTR [OLD_INT4B+2],ES
        MOV     DX,OFFSET INT4B_V86_STUB
        MOV     AX,254Bh
        INT     21h
        MOV     AX,0040h
        MOV     ES,AX
        OR      BYTE PTR ES:[007Bh],20h ; VDS present bit

        ; 3. Hook INT 2Fh -> CODE:NEW_INT2F_EMM (GEMMIS 1605h/1606h + FFA5h)
        MOV     AX,352Fh
        INT     21h
        MOV     WORD PTR [OLD_INT2F_EMM],BX
        MOV     WORD PTR [OLD_INT2F_EMM+2],ES
        MOV     DX,OFFSET NEW_INT2F_EMM
        MOV     AX,252Fh
        INT     21h

        ; 4. Patch HIMEM.SYS 5-byte hookable XMS_ENTRY header (EB xx 90 90 90)
        CLI
        LES     DI,DWORD PTR [XMS_ORIG_ENTRY]
        MOV     AL,ES:[DI]
        CMP     AL,0EBh                 ; JMP SHORT rel8?
        JE      IVH_XMS_SHORT
        CMP     AL,0EAh                 ; JMP FAR ptr16:16?
        JNE     IVH_XMS_DONE
        MOV     AX,ES:[DI+1]
        MOV     WORD PTR [OLD_XMS_NEXT],AX
        MOV     AX,ES:[DI+3]
        MOV     WORD PTR [OLD_XMS_NEXT+2],AX
        JMP     SHORT IVH_XMS_PATCH
IVH_XMS_SHORT:
        MOV     AL,ES:[DI+1]
        CBW
        ADD     AX,DI
        ADD     AX,2
        MOV     WORD PTR [OLD_XMS_NEXT],AX
        MOV     WORD PTR [OLD_XMS_NEXT+2],ES
IVH_XMS_PATCH:
        MOV     BYTE PTR ES:[DI+0],0EAh
        MOV     WORD PTR ES:[DI+1],OFFSET XMS_HOOK_ENTRY
        MOV     WORD PTR ES:[DI+3],CS
IVH_XMS_DONE:
        STI
        RET
INSTALL_V86_HOOKS ENDP
