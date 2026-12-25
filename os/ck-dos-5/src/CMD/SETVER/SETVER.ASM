; Copyright (c) 2026 C. Klukas. All rights reserved.
; SPDX-License-Identifier: MIT
;
; SETVER.EXE — Clean-room CK-DOS 5.0 dual-mode version table driver & utility.
;
; Modes of operation:
;   1. Hosted CK-DOS Mode (INT 2Fh AX=D700h BX=434Bh detected):
;      Invokes CK-DOS Extension API service 0005h (AX=D701h BX=0005h) to list,
;      add/update, or delete per-program reported-version overrides in both the
;      live kernel and persistent session profile with zero resident memory.
;   2. Boot / Standalone DOS Mode (CONFIG.SYS DEVICE=SETVER.EXE & disk table):
;      Character device 'SETVERXX' installs CS:EMB_TABLE into DOS 5+
;      SysInitVars+34h (SYSI_SETVER_TAB); the CLI changes the table in
;      SETVER.EXE on disk, which counts from the next start, as MS-DOS 5's.

.8086

CODE    SEGMENT PARA PUBLIC 'CODE'
        ASSUME  CS:CODE, DS:CODE

; ---------------------------------------------------------------------------
; Offset 0000h: Standard DOS character device header (used by AX=4B03h load)
; ---------------------------------------------------------------------------
DEV_NEXT        DD      -1
DEV_ATTR        DW      8000h
DEV_STRAT       DW      OFFSET DEV_STRATEGY
DEV_INTR        DW      OFFSET DEV_INTERRUPT
DEV_NAME        DB      'SETVERXX'

REQ_PTR         DD      0

DEV_STRATEGY    PROC    FAR
        MOV     WORD PTR CS:[REQ_PTR],BX
        MOV     WORD PTR CS:[REQ_PTR+2],ES
        RET
DEV_STRATEGY    ENDP

DEV_INTERRUPT   PROC    FAR
        PUSH    AX
        PUSH    BX
        PUSH    DX
        PUSH    DI
        PUSH    DS
        PUSH    ES

        LES     DI,CS:[REQ_PTR]
        CMP     BYTE PTR ES:[DI+2],0    ; INIT command?
        JNE     DEV_DONE

        ; The break address is behind the 0 that ends the table.
        MOV     BX,OFFSET EMB_TABLE
        XOR     AH,AH
DEV_TABLE_END:
        MOV     AL,CS:[BX]
        INC     BX
        OR      AL,AL
        JZ      DEV_BREAK
        ADD     BX,AX
        INC     BX
        INC     BX
        JMP     DEV_TABLE_END
DEV_BREAK:
        MOV     WORD PTR ES:[DI+14],BX
        MOV     WORD PTR ES:[DI+16],CS

        ; Point DOS 5+ SETVER table pointer at CS:EMB_TABLE:
        ;   - Booted CK-DOS 5.0 stores SYSI_SETVER_TAB at ES:[BX+34h] (pre-pointed into DOSGROUP = ES)
        ;   - Retail MS-DOS 5.00 stores SETVER pointer at ES:[BX+37h] (after 3B SPLICE/special fields)
        PUSH    ES
        PUSH    DI
        MOV     AH,30h
        INT     21h
        CMP     AL,5
        JB      DEV_NO_SYSVARS
        MOV     AH,52h
        INT     21h
        MOV     AX,ES
        CMP     WORD PTR ES:[BX+36h],AX
        JE      DEV_USE_34
        MOV     WORD PTR ES:[BX+37h],OFFSET EMB_TABLE
        MOV     WORD PTR ES:[BX+39h],CS
        JMP     SHORT DEV_NO_SYSVARS
DEV_USE_34:
        MOV     WORD PTR ES:[BX+34h],OFFSET EMB_TABLE
        MOV     WORD PTR ES:[BX+36h],CS
DEV_NO_SYSVARS:
        POP     DI
        POP     ES

DEV_DONE:
        MOV     WORD PTR ES:[DI+3],0100h ; Done
        POP     ES
        POP     DS
        POP     DI
        POP     DX
        POP     BX
        POP     AX
        RET
DEV_INTERRUPT   ENDP

; The version table, the last of the resident part: the device keeps only the
; entries, not the room behind them.
TABLE_SIZE      EQU     2048            ; as MS-DOS 5's
SIG_MAGIC       DB      'CKSV'
EMB_CAPACITY    DW      TABLE_SIZE

EMB_TABLE       LABEL   BYTE
                DB      10,'WIN200.BIN',3,40
                DB      10,'WIN100.BIN',3,40
                DB      11,'WINWORD.EXE',4,10
                DB      9,'EXCEL.EXE',4,10
                DB      11,'HITACHI.SYS',4,0
                DB      10,'MSCDEX.EXE',4,0
                DB      10,'REDIR4.EXE',4,0
                DB      7,'NET.EXE',4,0
                DB      7,'NET.COM',3,30
                DB      12,'NETWKSTA.EXE',4,0
                DB      12,'DXMA0MOD.SYS',3,30
                DB      7,'BAN.EXE',4,0
                DB      7,'BAN.COM',4,0
                DB      11,'MSREDIR.EXE',4,0
                DB      9,'METRO.EXE',3,31
                DB      12,'IBMCACHE.SYS',3,40
                DB      11,'REDIR40.EXE',4,0
                DB      6,'DD.EXE',4,1
                DB      6,'DD.BIN',4,1
                DB      7,'LL3.EXE',4,1
                DB      9,'REDIR.EXE',4,0
                DB      9,'SYQ55.SYS',4,0
                DB      12,'SSTDRIVE.SYS',4,0
                DB      8,'ZDRV.SYS',4,1
                DB      8,'ZFMT.SYS',4,1
                DB      11,'TOPSRDR.EXE',4,0
                DB      0
                DB      (TABLE_SIZE - ($ - EMB_TABLE)) DUP (0)

; ---------------------------------------------------------------------------
; Command-line utility entry point (MZ CS:IP)
; ---------------------------------------------------------------------------
EXE_START:
        CLD
        MOV     AX,CODE
        MOV     ES,AX

        ; The command tail in capitals to CMD_LINE
        MOV     SI,81h
        MOV     DI,OFFSET CMD_LINE
TAIL_COPY:
        LODSB
        CALL    TO_UPPER
        STOSB
        CMP     AL,0Dh
        JNE     TAIL_COPY
        MOV     BYTE PTR ES:[DI-1],0

        ; This program's own file, behind the environment, to FILE_PATH
        MOV     DS,DS:[2Ch]
        XOR     SI,SI
FIND_ENV_END:
        LODSB
        OR      AL,[SI]
        JNZ     FIND_ENV_END
        ADD     SI,3
        MOV     DI,OFFSET FILE_PATH
OWN_PATH:
        LODSB
        STOSB
        OR      AL,AL
        JNZ     OWN_PATH

        PUSH    ES
        POP     DS                      ; DS = ES = CODE

        ; Probe CK-DOS Extension API (INT 2Fh AX=D700h BX=434Bh)
        MOV     AX,0D700h
        MOV     BX,434Bh
        INT     2Fh
        JC      CHECK_DEVICE
        CMP     AX,0D7FFh
        JNE     CHECK_DEVICE
        CMP     CX,434Bh
        JNE     CHECK_DEVICE
        MOV     BYTE PTR [IS_HOSTED_API],1

        ; The device is loaded if DOS's pointer (+34h on CK-DOS 5.0, +37h on
        ; retail MS-DOS 5.00) leads to the table of a SETVER.EXE.
CHECK_DEVICE:
        MOV     AH,52h
        INT     21h
        LES     DI,ES:[BX+34h]
        CALL    IS_OUR_TABLE
        JE      DEVICE_LOADED
        MOV     AH,52h
        INT     21h
        LES     DI,ES:[BX+37h]
        CALL    IS_OUR_TABLE
        JNE     PARSE
DEVICE_LOADED:
        MOV     BYTE PTR [IS_LOADED],1

; ---------------------------------------------------------------------------
; SETVER [drive:path] [filename n.nn | filename /DELETE [/QUIET]]
; Each part is checked before the next one is looked for, as MS-DOS 5 does.
; ---------------------------------------------------------------------------
PARSE:
        PUSH    DS
        POP     ES
        MOV     SI,OFFSET CMD_LINE
        CALL    NEXT_TOKEN
        JC      LIST_JMP
        CMP     WORD PTR [TOKEN],'?/'
        JNE     PARSE_PATH
        MOV     DX,OFFSET MSG_HELP
        MOV     AL,0
        JMP     EXIT_MSG

PARSE_PATH:
        MOV     DI,OFFSET TOKEN
FIND_COLON:
        MOV     AL,[DI]
        INC     DI
        OR      AL,AL
        JZ      PARSE_NAME
        CMP     AL,':'
        JNE     FIND_COLON
        CMP     DI,OFFSET TOKEN+2       ; a word with a : begins with a drive
        STC
        JNE     BAD_DRIVE
        MOV     BL,[TOKEN]
        SUB     BL,'A'-1
        MOV     AX,4409h                ; does the drive exist?
        INT     21h
BAD_DRIVE:
        MOV     AL,7
        MOV     DX,OFFSET MSG_BAD_DRIVE
        JC      EXIT_ERROR_JMP
        CALL    BUILD_SETVER_PATH
        CMP     BYTE PTR [IS_HOSTED_API],0
        JE      PATH_OK                 ; the file is read later
        CALL    CHECK_FILE_EXISTS
        JNC     PATH_OK
        JMP     NO_FILE
PATH_OK:
        CALL    NEXT_TOKEN
        JNC     PARSE_NAME
LIST_JMP:
        JMP     LIST

PARSE_NAME:
        CALL    VALID_PROG_NAME
        MOV     AL,2
        MOV     DX,OFFSET MSG_BAD_NAME
        JC      EXIT_ERROR_JMP
        CALL    NEXT_TOKEN
        MOV     AL,9
        MOV     DX,OFFSET MSG_MISSING
        JC      EXIT_ERROR_JMP
        CMP     BYTE PTR [TOKEN],'/'
        JE      PARSE_SWITCH
        CALL    PARSE_VER_STR
        MOV     AL,4
        MOV     DX,OFFSET MSG_BAD_VER
        JC      EXIT_ERROR_JMP
        CALL    NEXT_TOKEN
        JC      ADD_ENTRY
TOO_MANY:
        MOV     AL,8
        MOV     DX,OFFSET MSG_TOO_MANY
EXIT_ERROR_JMP:
        JMP     EXIT_ERROR

; Behind /DELETE, only /QUIET once is not too much.
PARSE_SWITCH:
        CALL    SET_SWITCH
        JC      SWITCH_REFUSED
        CALL    NEXT_TOKEN
        JNC     PARSE_SWITCH
        CMP     BYTE PTR [OPT_DELETE],0 ; /QUIET is for /DELETE only
        JNE     DELETE_ENTRY
BAD_SWITCH:
        MOV     AL,1
        MOV     DX,OFFSET MSG_BAD_SW
        JMP     EXIT_ERROR
SWITCH_REFUSED:
        CMP     BYTE PTR [OPT_DELETE],0
        JE      BAD_SWITCH
        JMP     TOO_MANY

; ---------------------------------------------------------------------------
ADD_ENTRY:
        MOV     DX,OFFSET MSG_WARNING
        CALL    WRITE_STDOUT_Z
        CMP     BYTE PTR [IS_HOSTED_API],0
        JNE     ADD_HOSTED
        CALL    LOAD_TABLE
        JC      NO_FILE
        MOV     DI,OFFSET DISK_TAB_BUF
        MOV     CX,TABLE_SIZE
        CALL    TABLE_SET_ENTRY
        JC      TABLE_FULL
        JMP     SHORT STORE_TABLE

ADD_HOSTED:
        MOV     AL,01h
        CALL    HOSTED_CHANGE
        JC      NO_FILE
        OR      DL,DL
        JZ      UPDATED
TABLE_FULL:
        MOV     AL,13
        MOV     DX,OFFSET MSG_FULL
        JMP     SHORT EXIT_ERROR

DELETE_ENTRY:
        CMP     BYTE PTR [IS_HOSTED_API],0
        JNE     DELETE_HOSTED
        CALL    LOAD_TABLE
        JC      NO_FILE
        MOV     DI,OFFSET DISK_TAB_BUF
        MOV     CX,TABLE_SIZE
        CALL    TABLE_DEL_ENTRY
        JC      NOT_FOUND
STORE_TABLE:
        CALL    WRITE_DISK_TABLE
        JC      NO_FILE
UPDATED:
        CMP     BYTE PTR [OPT_QUIET],0
        JNE     EXIT_OK
        MOV     DX,OFFSET MSG_UPDATED
        CALL    WRITE_STDOUT_Z
        CMP     BYTE PTR [IS_HOSTED_API],0
        JNE     EXIT_OK                 ; it counts at once
        MOV     DX,OFFSET MSG_RESTART
        CMP     BYTE PTR [IS_LOADED],0
        JNE     UPDATED_NOTE
DEVICE_NOTE:
        MOV     DX,OFFSET MSG_DEV_NOTE
UPDATED_NOTE:
        CMP     BYTE PTR [IS_HOSTED_API],0
        JNE     EXIT_OK
        CALL    WRITE_STDOUT_Z
EXIT_OK:
        MOV     AX,4C00h
        INT     21h

NO_FILE:
        MOV     AL,6
        MOV     DX,OFFSET MSG_NO_FILE
        JMP     EXIT_ERROR

LIST:
        CALL    LOAD_TABLE
        JC      NO_FILE
        CALL    PRINT_TABLE
        CMP     BYTE PTR [IS_LOADED],0
        JNE     EXIT_OK
        JMP     SHORT DEVICE_NOTE

DELETE_HOSTED:
        MOV     AL,02h
        CALL    HOSTED_CHANGE
        JC      NO_FILE
        OR      DL,DL
        JZ      UPDATED
NOT_FOUND:
        MOV     AL,5
        MOV     DX,OFFSET MSG_NOT_FOUND

; DX -> message, AL = errorlevel
EXIT_ERROR:
        PUSH    DX
        MOV     DX,OFFSET MSG_ERROR
        CALL    WRITE_STDOUT_Z
        POP     DX
        CALL    WRITE_STDOUT_Z
        MOV     DX,OFFSET MSG_USE_HELP
EXIT_MSG:
        CALL    WRITE_STDOUT_Z
        MOV     AH,4Ch
        INT     21h

; ZF = 1 if ES:DI -> the table of a SETVER.EXE
IS_OUR_TABLE    PROC    NEAR
        CMP     DI,OFFSET EMB_TABLE
        JNE     IOT_RET
        CMP     WORD PTR ES:[SIG_MAGIC],4B43h   ; 'CK'
        JNE     IOT_RET
        CMP     WORD PTR ES:[SIG_MAGIC+2],5653h ; 'SV'
IOT_RET:
        RET
IS_OUR_TABLE    ENDP

; ---------------------------------------------------------------------------
; Hosted CK-DOS Extension API Service 0005h Helpers
; ---------------------------------------------------------------------------
HOSTED_LIST     PROC    NEAR
        PUSH    CS
        POP     ES
        MOV     BYTE PTR [EXT_REQ],00h
        MOV     AX,0D701h
        MOV     BX,0005h
        MOV     CX,1
        MOV     DX,OFFSET EXT_REQ
        MOV     SI,TABLE_SIZE
        MOV     DI,OFFSET DISK_TAB_BUF
        INT     2Fh
        RET
HOSTED_LIST     ENDP

; AL = 1: set, 2: delete TARGET_NAME. CF = 1: no service; else DL = 0 if done
HOSTED_CHANGE   PROC    NEAR
        MOV     DI,OFFSET EXT_REQ
        STOSB
        MOV     AL,[TARGET_LEN]
        STOSB
        XOR     CH,CH
        MOV     CL,AL
        MOV     SI,OFFSET TARGET_NAME
        REP     MOVSB
        CMP     BYTE PTR [EXT_REQ],2
        JE      HC_CALL
        MOV     AX,WORD PTR [TARGET_MAJ]
        STOSW
HC_CALL:
        MOV     CX,DI
        SUB     CX,OFFSET EXT_REQ
        MOV     AX,0D701h
        MOV     BX,0005h
        MOV     DX,OFFSET EXT_REQ
        MOV     SI,16
        MOV     DI,OFFSET EXT_RESP
        INT     2Fh
        RET
HOSTED_CHANGE   ENDP

; ---------------------------------------------------------------------------
; Print all entries of DISK_TAB_BUF
; ---------------------------------------------------------------------------
PRINT_TABLE     PROC    NEAR
        MOV     DX,OFFSET MSG_CRLF
        CALL    WRITE_STDOUT_Z
        MOV     DI,OFFSET DISK_TAB_BUF
        CMP     BYTE PTR [DI],0
        JNE     PT_LOOP
        MOV     DX,OFFSET MSG_EMPTY
        JMP     WRITE_STDOUT_Z
PT_LOOP:
        MOV     AL,ES:[DI]
        OR      AL,AL
        JZ      PT_DONE
        CMP     AL,0FFh
        JE      PT_DONE
        XOR     CH,CH
        MOV     CL,AL
        INC     DI
        MOV     BX,16                   ; pad column to 16 chars
PT_NAME_CH:
        MOV     AL,ES:[DI]
        INC     DI
        CALL    WRITE_CHAR_STDOUT
        DEC     BX
        LOOP    PT_NAME_CH
PT_PAD:
        CMP     BX,0
        JLE     PT_VER
        MOV     AL,' '
        CALL    WRITE_CHAR_STDOUT
        DEC     BX
        JMP     SHORT PT_PAD
PT_VER:
        MOV     AL,ES:[DI]              ; major
        INC     DI
        CALL    PRINT_DEC_BYTE
        MOV     AL,'.'
        CALL    WRITE_CHAR_STDOUT
        MOV     AL,ES:[DI]              ; minor (2 digits)
        INC     DI
        XOR     AH,AH
        MOV     BL,10
        DIV     BL
        PUSH    AX
        ADD     AL,'0'
        CALL    WRITE_CHAR_STDOUT
        POP     AX
        MOV     AL,AH
        ADD     AL,'0'
        CALL    WRITE_CHAR_STDOUT
        MOV     DX,OFFSET MSG_CRLF
        CALL    WRITE_STDOUT_Z
        JMP     SHORT PT_LOOP
PT_DONE:
        RET
PRINT_TABLE     ENDP

PRINT_DEC_BYTE  PROC    NEAR
        XOR     AH,AH
        CMP     AL,10
        JB      PDB_ONE
        MOV     BL,10
        DIV     BL
        PUSH    AX
        ADD     AL,'0'
        CALL    WRITE_CHAR_STDOUT
        POP     AX
        MOV     AL,AH
PDB_ONE:
        ADD     AL,'0'
        CALL    WRITE_CHAR_STDOUT
        RET
PRINT_DEC_BYTE  ENDP

; ---------------------------------------------------------------------------
; Mutate table at ES:DI (capacity CX): set or delete TARGET_NAME
; ---------------------------------------------------------------------------
TABLE_DEL_ENTRY PROC    NEAR
        MOV     BX,DI
        ADD     CX,DI
TD_SCAN:
        CMP     DI,CX
        JAE     TD_MISS
        MOV     AL,ES:[DI]
        OR      AL,AL
        JZ      TD_MISS
        CMP     AL,0FFh
        JE      TD_MISS
        XOR     AH,AH
        CMP     AL,[TARGET_LEN]
        JNE     TD_NEXT
        PUSH    DI
        PUSH    SI
        PUSH    CX
        INC     DI
        MOV     SI,OFFSET TARGET_NAME
        MOV     CL,AL
        XOR     CH,CH
        REPE    CMPSB
        POP     CX
        POP     SI
        POP     DI
        JE      TD_FOUND
        MOV     AL,ES:[DI]
        XOR     AH,AH
TD_NEXT:
        ADD     DI,AX
        ADD     DI,3
        JMP     SHORT TD_SCAN
TD_FOUND:
        MOV     AL,ES:[DI]
        XOR     AH,AH
        MOV     SI,DI
        ADD     SI,AX
        ADD     SI,3
        MOV     BX,SI
TD_END_SCAN:
        CMP     BX,CX
        JAE     TD_COMPACT
        MOV     AL,ES:[BX]
        INC     BX
        OR      AL,AL
        JZ      TD_COMPACT
        XOR     AH,AH
        ADD     BX,AX
        ADD     BX,2
        JMP     SHORT TD_END_SCAN
TD_COMPACT:
        PUSH    DS
        PUSH    ES
        POP     DS
        MOV     CX,BX
        SUB     CX,SI
        REP     MOVSB
        MOV     BYTE PTR ES:[DI],0
        POP     DS
        CLC
        RET
TD_MISS:
        STC
        RET
TABLE_DEL_ENTRY ENDP

TABLE_SET_ENTRY PROC    NEAR
        PUSH    DI
        PUSH    CX
        CALL    TABLE_DEL_ENTRY
        POP     CX
        POP     DI
        MOV     DX,DI
        ADD     DX,CX
TS_FIND_END:
        CMP     DI,DX
        JAE     TS_FULL
        MOV     AL,ES:[DI]
        OR      AL,AL
        JZ      TS_AT_END
        XOR     AH,AH
        ADD     DI,AX
        ADD     DI,3
        JMP     SHORT TS_FIND_END
TS_AT_END:
        XOR     AH,AH
        MOV     AL,[TARGET_LEN]
        MOV     BX,DI
        ADD     BX,AX
        ADD     BX,4
        CMP     BX,DX
        JA      TS_FULL
        STOSB
        MOV     SI,OFFSET TARGET_NAME
        MOV     CL,AL
        XOR     CH,CH
        REP     MOVSB
        MOV     AL,[TARGET_MAJ]
        STOSB
        MOV     AL,[TARGET_MIN]
        STOSB
        MOV     BYTE PTR ES:[DI],0
        CLC
        RET
TS_FULL:
        STC
        RET
TABLE_SET_ENTRY ENDP

; ---------------------------------------------------------------------------
; Disk persistence in SETVER.EXE (locates 'CKSV' signature and updates table)
; ---------------------------------------------------------------------------
CHECK_FILE_EXISTS PROC  NEAR
        MOV     DX,OFFSET FILE_PATH
        MOV     AX,4300h
        INT     21h
        JC      CFE_NO
        TEST    CX,10h
        JNZ     CFE_NO
        CLC
        RET
CFE_NO:
        STC
        RET
CHECK_FILE_EXISTS ENDP

; [drive:path] in TOKEN to FILE_PATH, with SETVER.EXE behind it
BUILD_SETVER_PATH PROC NEAR
        PUSH    SI
        MOV     SI,OFFSET TOKEN
        MOV     DI,OFFSET FILE_PATH
BSP_CP:
        LODSB
        STOSB
        OR      AL,AL
        JNZ     BSP_CP
        DEC     DI
        MOV     AL,[DI-1]
        CMP     AL,'\'
        JE      BSP_NAME
        CMP     AL,'/'
        JE      BSP_NAME
        CMP     AL,':'
        JE      BSP_NAME
        MOV     AL,'\'
        STOSB
BSP_NAME:
        MOV     SI,OFFSET STR_SETVER_EXE
        MOV     CX,STR_SETVER_EXE_LEN
        REP     MOVSB
        POP     SI
        RET
BUILD_SETVER_PATH ENDP

; The table to DISK_TAB_BUF
LOAD_TABLE      PROC    NEAR
        CMP     BYTE PTR [IS_HOSTED_API],0
        JE      LDT_DISK
        JMP     HOSTED_LIST
LDT_DISK:
        MOV     AX,3D00h
        MOV     DX,OFFSET FILE_PATH
        INT     21h
        JC      LDT_RET
        MOV     BX,AX
        MOV     AH,3Fh
        MOV     CX,4096
        MOV     DX,OFFSET IO_BUF
        INT     21h
        PUSHF
        PUSH    AX
        MOV     AH,3Eh
        INT     21h
        POP     CX
        POPF
        JC      LDT_RET
        CALL    FIND_CKSV_IN_IOBUF
        JC      LDT_RET
        MOV     DI,OFFSET DISK_TAB_BUF
        MOV     CX,TABLE_SIZE
        REP     MOVSB
        CLC
LDT_RET:
        RET
LOAD_TABLE      ENDP

FIND_CKSV_IN_IOBUF PROC NEAR
        SUB     CX,TABLE_SIZE+5         ; where the signature can begin
        JBE     FCI_FAIL
        MOV     SI,OFFSET IO_BUF
FCI_LP:
        CMP     WORD PTR [SI],4B43h     ; 'CK'
        JNE     FCI_NX
        CMP     WORD PTR [SI+2],5653h   ; 'SV'
        JNE     FCI_NX
        CMP     WORD PTR [SI+4],TABLE_SIZE
        JE      FCI_OK
FCI_NX:
        INC     SI
        LOOP    FCI_LP
FCI_FAIL:
        STC
        RET
FCI_OK:
        MOV     AX,SI
        SUB     AX,OFFSET IO_BUF
        ADD     AX,6
        MOV     [DISK_TAB_OFF],AX
        ADD     SI,6
        CLC
        RET
FIND_CKSV_IN_IOBUF ENDP

; DISK_TAB_BUF to the file, which may be read-only
WRITE_DISK_TABLE PROC   NEAR
        MOV     AX,4300h
        MOV     DX,OFFSET FILE_PATH
        INT     21h
        JC      WDT_FAIL
        PUSH    CX
        AND     CL,NOT 1
        CALL    SET_ATTRIBUTES
        CALL    WDT_WRITE
        POP     CX
        PUSHF
        CALL    SET_ATTRIBUTES
        POPF
        RET

WDT_WRITE:
        MOV     AX,3D02h
        MOV     DX,OFFSET FILE_PATH
        INT     21h
        JC      WDT_FAIL
        MOV     BX,AX
        XOR     CX,CX
        MOV     DX,[DISK_TAB_OFF]
        MOV     AX,4200h
        INT     21h
        JC      WDT_CLOSE_ERR
        MOV     AH,40h
        MOV     CX,TABLE_SIZE
        MOV     DX,OFFSET DISK_TAB_BUF
        INT     21h
        JC      WDT_CLOSE_ERR
        CMP     AX,TABLE_SIZE
        JNE     WDT_CLOSE_ERR
        MOV     AH,3Eh
        INT     21h
        CLC
        RET
WDT_CLOSE_ERR:
        MOV     AH,3Eh
        INT     21h
WDT_FAIL:
        STC
        RET

SET_ATTRIBUTES:
        MOV     AX,4301h
        MOV     DX,OFFSET FILE_PATH
        INT     21h
        RET
WRITE_DISK_TABLE ENDP

; ---------------------------------------------------------------------------
; Argument parsing & validation helpers
; ---------------------------------------------------------------------------
; The next word at SI to TOKEN, ended by a 0; CF = 1: there is none
NEXT_TOKEN      PROC    NEAR
        LODSB
        CMP     AL,' '
        JE      NEXT_TOKEN
        CMP     AL,9
        JE      NEXT_TOKEN
        MOV     DI,OFFSET TOKEN
        CMP     AL,1                    ; CF = 1 at the end of the line
        JC      NT_END
NT_COPY:
        STOSB
        LODSB
        CMP     AL,' '
        JA      NT_COPY
        CLC
NT_END:
        MOV     BYTE PTR [DI],0
        DEC     SI                      ; keeps CF
        RET
NEXT_TOKEN      ENDP

; The switch in TOKEN, which may be shortened; CF = 1: unknown or given before
SET_SWITCH      PROC    NEAR
        PUSH    SI
        CMP     BYTE PTR [TOKEN],'/'
        JNE     SS_BAD
        MOV     BX,OFFSET OPT_DELETE
        MOV     DI,OFFSET STR_DELETE
        CMP     BYTE PTR [TOKEN+1],'D'
        JE      SS_COMPARE
        MOV     BX,OFFSET OPT_QUIET
        MOV     DI,OFFSET STR_QUIET
SS_COMPARE:
        MOV     SI,OFFSET TOKEN+1
SS_NEXT:
        CMPSB
        JE      SS_NEXT                 ; the texts end differently
        CMP     BYTE PTR [SI-1],0
        JNE     SS_BAD
        CMP     SI,OFFSET TOKEN+2       ; a / alone
        JE      SS_BAD
        CMP     BYTE PTR [BX],1
        JE      SS_BAD
        MOV     BYTE PTR [BX],1
        POP     SI
        CLC
        RET
SS_BAD:
        POP     SI
        STC
        RET
SET_SWITCH      ENDP

TO_UPPER        PROC    NEAR
        CMP     AL,'a'
        JB      TU_RET
        CMP     AL,'z'
        JA      TU_RET
        SUB     AL,20h
TU_RET:
        RET
TO_UPPER        ENDP

; TOKEN to TARGET_NAME: validates strict 8.3 DOS filename (1..8 stem, optional '.' + 1..3 ext, no wildcards/separators,
; no device)
VALID_PROG_NAME PROC    NEAR
        PUSH    SI
        MOV     SI,OFFSET TOKEN
        MOV     DI,OFFSET TARGET_NAME
        XOR     CL,CL                   ; total length
        XOR     CH,CH                   ; stem/ext counter
        MOV     BYTE PTR [SEEN_DOT],0
VPN_LP:
        LODSB
        OR      AL,AL
        JZ      VPN_END
        CMP     AL,'.'
        JE      VPN_DOT
        CMP     AL,20h
        JBE     VPN_BAD
        PUSH    DI
        PUSH    CX
        MOV     DI,OFFSET BAD_CHARS
        MOV     CX,BAD_CHARS_LEN
        REPNE   SCASB
        POP     CX
        POP     DI
        JE      VPN_BAD
        INC     CH
        CMP     BYTE PTR [SEEN_DOT],0
        JNE     VPN_CHK_EXT
        CMP     CH,8
        JA      VPN_BAD
        JMP     SHORT VPN_STORE
VPN_CHK_EXT:
        CMP     CH,3
        JA      VPN_BAD
VPN_STORE:
        INC     CL
        CMP     CL,12
        JA      VPN_BAD
        STOSB
        JMP     SHORT VPN_LP
VPN_DOT:
        CMP     BYTE PTR [SEEN_DOT],0
        JNE     VPN_BAD
        OR      CH,CH
        JZ      VPN_BAD
        MOV     BYTE PTR [SEEN_DOT],1
        XOR     CH,CH
        INC     CL
        CMP     CL,12
        JA      VPN_BAD
        STOSB
        JMP     SHORT VPN_LP
VPN_END:
        OR      CL,CL
        JZ      VPN_BAD
        CMP     BYTE PTR [DI-1],'.'     ; NAME. is NAME
        JNE     VPN_LEN
        DEC     CL
VPN_LEN:
        MOV     [TARGET_LEN],CL
        MOV     SI,OFFSET TARGET_NAME
        MOV     DI,OFFSET DISK_TAB_BUF
        MOV     AX,6000h                ; full name: a device's is C:/NAME
        INT     21h
        CMP     BYTE PTR [DISK_TAB_BUF+2],'/'
        JE      VPN_BAD
        POP     SI
        CLC
        RET
VPN_BAD:
        POP     SI
        STC
        RET
VALID_PROG_NAME ENDP

BAD_CHARS       DB      '\/:*?"<>|;+=[]'
BAD_CHARS_LEN   EQU     $ - BAD_CHARS

; Parses n[.[n[n]]] in 2.11 .. 9.99 (matching MS-DOS 5.00 SETVER range), with
; zeros before it, from TOKEN
PARSE_VER_STR   PROC    NEAR
        PUSH    SI
        MOV     SI,OFFSET TOKEN
PVS_ZERO:
        LODSB
        CMP     AL,'0'
        JE      PVS_ZERO
        SUB     AL,'0'
        CMP     AL,2
        JB      PVS_BAD
        CMP     AL,9
        JA      PVS_BAD
        MOV     [TARGET_MAJ],AL
        LODSB
        OR      AL,AL                   ; n alone: n.00
        JZ      PVS_CHK_MIN
        CMP     AL,'.'
        JNE     PVS_BAD
        CALL    PVS_DIGIT
        MOV     BL,10
        MUL     BL
        MOV     BL,AL
        CALL    PVS_DIGIT
        ADD     AL,BL
        CMP     BYTE PTR [SI],0
        JNE     PVS_BAD
PVS_CHK_MIN:
        MOV     [TARGET_MIN],AL
        CMP     BYTE PTR [TARGET_MAJ],2
        JNE     PVS_OK
        CMP     AL,11
        JB      PVS_BAD
PVS_OK:
        POP     SI
        CLC
        RET
PVS_BAD:
        POP     SI
        STC
        RET

PVS_DIGIT:                              ; the end of the text counts as 0s
        MOV     AL,[SI]
        OR      AL,AL
        JZ      PVD_RET
        INC     SI
        SUB     AL,'0'
        CMP     AL,10
        JB      PVD_RET
        POP     AX                      ; the return address
        JMP     PVS_BAD
PVD_RET:
        RET
PARSE_VER_STR   ENDP

; DX -> text, ended by a 0
WRITE_STDOUT_Z  PROC    NEAR
        PUSH    AX
        PUSH    BX
        PUSH    CX
        PUSH    DX
        PUSH    SI
        MOV     SI,DX
        XOR     CX,CX
WSZ_LP:
        LODSB
        OR      AL,AL
        JZ      WSZ_DO
        INC     CX
        JMP     SHORT WSZ_LP
WSZ_DO:
        JCXZ    WSZ_RET
        MOV     BX,1
        MOV     AH,40h
        INT     21h
WSZ_RET:
        POP     SI
        POP     DX
        POP     CX
        POP     BX
        POP     AX
        RET
WRITE_STDOUT_Z  ENDP

WRITE_CHAR_STDOUT PROC  NEAR
        PUSH    AX
        PUSH    BX
        PUSH    CX
        PUSH    DX
        MOV     [CHAR_TMP],AL
        MOV     BX,1
        MOV     CX,1
        MOV     DX,OFFSET CHAR_TMP
        MOV     AH,40h
        INT     21h
        POP     DX
        POP     CX
        POP     BX
        POP     AX
        RET
WRITE_CHAR_STDOUT ENDP

; ---------------------------------------------------------------------------
; Messages and working buffers
; ---------------------------------------------------------------------------
STR_SETVER_EXE  DB      'SETVER.EXE',0
STR_SETVER_EXE_LEN EQU  $ - STR_SETVER_EXE
STR_DELETE      DB      'DELETE',0FFh
STR_QUIET       DB      'QUIET',0FFh

MSG_HELP        DB      'Sets the version number that CK-DOS reports to a program.',13,10,13,10
                DB      'Display current version table:  SETVER [drive:path]',13,10
                DB      'Add entry:                      SETVER [drive:path] filename n.nn',13,10
                DB      'Delete entry:                   SETVER [drive:path] filename /DELETE [/QUIET]',13,10,0

MSG_ERROR       DB      13,10,'ERROR: ',0
MSG_USE_HELP    DB      13,10,'       Use "SETVER /?" for help',13,10,0
MSG_BAD_SW      DB      'Invalid switch.',0
MSG_BAD_NAME    DB      'Invalid filename.',0
MSG_BAD_VER     DB      'Invalid version number, format must be 2.11 - 9.99.',0
MSG_NOT_FOUND   DB      'Specified entry was not found in the version table.',0
MSG_NO_FILE     DB      'Could not find the file SETVER.EXE.',0
MSG_BAD_DRIVE   DB      'Invalid drive specifier.',0
MSG_TOO_MANY    DB      'Too many command line parameters.',0
MSG_MISSING     DB      'Missing parameter.',0
MSG_FULL        DB      'There is no more space in version table new entries.',0
MSG_EMPTY       DB      13,10,'No entries found in version table',13,10,0
MSG_WARNING     DB      13,10,'WARNING - A program that is told another version number may not run',13,10
                DB      'correctly under this version of CK-DOS and could damage data. Ask its',13,10
                DB      'supplier whether it works with this version.',13,10,0
MSG_UPDATED     DB      13,10,'Version table successfully updated',13,10,0
MSG_RESTART     DB      'The version change will take effect the next time you restart your system',13,10,0
MSG_DEV_NOTE    DB      13,10,'NOTE: SETVER device not loaded. To activate SETVER version reporting',13,10
                DB      '      you must load the SETVER.EXE device in your CONFIG.SYS.',13,10,0
MSG_CRLF        DB      13,10,0

CHAR_TMP        DB      0
IS_HOSTED_API   DB      0
SEEN_DOT        DB      0
IS_LOADED       DB      0
OPT_DELETE      DB      0
OPT_QUIET       DB      0
TARGET_LEN      DB      0
TARGET_MAJ      DB      0
TARGET_MIN      DB      0
TARGET_NAME     DB      16 DUP (0)
DISK_TAB_OFF    DW      0

EXT_REQ         DB      24 DUP (0)
EXT_RESP        DB      24 DUP (0)
CMD_LINE        DB      132 DUP (0)
TOKEN           DB      132 DUP (0)
FILE_PATH       DB      148 DUP (0)
DISK_TAB_BUF    DB      TABLE_SIZE DUP (0)
IO_BUF          DB      4096 DUP (0)

CODE    ENDS

STACK   SEGMENT PARA STACK 'STACK'
        DB      512 DUP (?)
STACK   ENDS

        END     EXE_START
