; Copyright (c) 2026 C. Klukas. All rights reserved.
; SPDX-License-Identifier: MIT
;
; LOADFIX.COM — Clean-room CK-DOS 5.0 conventional memory loader above 64 KB.
;
; Runs its command line with %COMSPEC% /C, as MS-DOS 5 and 6.22 do, so that
; internal commands, batch files and the PATH search work as at the prompt.
; COMMAND.COM and the program it starts load at or above segment 1000h
; (64 KiB): LOADFIX fills the memory below with standard DOS allocation calls,
; restores the caller's allocation strategy and UMB link state, and frees the
; fill when the command ends.  The errorlevel is 0 once a command ran.

.8086

CODE    SEGMENT PARA PUBLIC 'CODE'
        ASSUME  CS:CODE, DS:CODE, ES:CODE, SS:CODE
        ORG     100h

START:
        JMP     MAIN

SAVED_SS        DW      0
SAVED_SP        DW      0
OLD_STRAT       DB      0
OLD_UMB         DB      0
HAVE_UMB_LINK   DB      0
EXEC_FAILED     DB      0
PAD_COUNT       DW      0
PAD_SEGS        DW      64 DUP (0)

EXEC_BLK        LABEL   BYTE
EB_ENV          DW      0               ; 0 = inherit parent environment
EB_CMD_OFF      DW      OFFSET CHILD_TAIL
EB_CMD_SEG      DW      0
EB_FCB1_OFF     DW      OFFSET CHILD_FCB1
EB_FCB1_SEG     DW      0
EB_FCB2_OFF     DW      OFFSET CHILD_FCB2
EB_FCB2_SEG     DW      0

MAIN:
        CLD
        ; Set up local stack and shrink our MCB so memory above us is free
        MOV     SP,OFFSET TOP_OF_STACK
        MOV     BX,OFFSET END_IMAGE + 15
        MOV     CL,4
        SHR     BX,CL
        PUSH    CS
        POP     ES
        MOV     AH,4Ah
        INT     21h

        ; The command line: PSP:81h, ended by CR
        MOV     SI,0081h
SKIP_WS:
        MOV     AL,[SI]
        CMP     AL,' '
        JE      ADV_WS
        CMP     AL,9
        JE      ADV_WS
        JMP     SHORT CHK_ARG
ADV_WS:
        INC     SI
        JMP     SHORT SKIP_WS

CHK_ARG:
        CMP     AL,0Dh
        JE      ERR_NO_CMD
        CMP     AL,'/'
        JNE     GOT_CMD_START
        CMP     BYTE PTR [SI+1],'?'
        JNE     GOT_CMD_START

        MOV     SI,OFFSET MSG_HELP
        CALL    WRITE_STDOUT_Z
        MOV     AX,4C00h
        INT     21h

ERR_NO_CMD:
        MOV     SI,OFFSET MSG_NO_PROG
        JMP     ERR_EXIT

GOT_CMD_START:
        ; CHILD_TAIL = "/C" and the command line
        MOV     SI,0080h
        LODSB
        CMP     AL,125                  ; the tail an EXEC can pass is 127 long
        JBE     TAIL_FITS
        MOV     AL,125
TAIL_FITS:
        CBW
        MOV     CX,AX
        ADD     AL,2
        MOV     BYTE PTR [CHILD_TAIL],AL
        MOV     DI,OFFSET CHILD_TAIL + 3
        REP     MOVSB
        MOV     AL,0Dh
        STOSB

        CALL    FIND_COMSPEC
        MOV     SI,OFFSET MSG_NO_COMSPEC
        JNC     ALLOC_PADDING
        JMP     ERR_EXIT

ALLOC_PADDING:
        ; Save allocation strategy and UMB link; force low first-fit
        MOV     AX,5800h
        INT     21h
        MOV     [OLD_STRAT],AL

        MOV     BYTE PTR [HAVE_UMB_LINK],0
        MOV     AX,5802h
        INT     21h
        JC      NO_UMB_SAVE
        MOV     [OLD_UMB],AL
        MOV     BYTE PTR [HAVE_UMB_LINK],1
        MOV     AX,5803h
        XOR     BX,BX
        INT     21h
NO_UMB_SAVE:
        MOV     AX,5801h
        XOR     BX,BX
        INT     21h

PAD_LOOP:
        CMP     WORD PTR [PAD_COUNT],64
        JAE     PAD_VERIFY_ABOVE_64K
        MOV     BX,1
        MOV     AH,48h
        INT     21h
        JC      PAD_INSUFFICIENT
        CMP     AX,1000h
        JB      PAD_KEEP
        ; Already >= 1000h! Free probe block immediately and run child.
        MOV     ES,AX
        MOV     AH,49h
        INT     21h
        JMP     SHORT PAD_READY_OK

PAD_KEEP:
        ; Grow block AX up toward 1000h
        MOV     ES,AX
        MOV     BX,1000h
        SUB     BX,AX
        MOV     AH,4Ah
        INT     21h
        JNC     PAD_RECORD
        ; BX holds max available size in this gap; claim all of BX
        OR      BX,BX
        JZ      PAD_RECORD
        MOV     AH,4Ah
        INT     21h
PAD_RECORD:
        MOV     DI,[PAD_COUNT]
        SHL     DI,1
        MOV     AX,ES
        MOV     [PAD_SEGS+DI],AX
        INC     WORD PTR [PAD_COUNT]
        JMP     SHORT PAD_LOOP

PAD_VERIFY_ABOVE_64K:
        ; Ensure the next allocation actually lands >= 1000h before EXEC
        MOV     BX,1
        MOV     AH,48h
        INT     21h
        JC      PAD_INSUFFICIENT
        PUSH    AX
        MOV     ES,AX
        MOV     AH,49h
        INT     21h
        POP     AX
        CMP     AX,1000h
        JAE     PAD_READY_OK

PAD_INSUFFICIENT:
        CALL    RESTORE_STRAT
        MOV     BYTE PTR [EXEC_FAILED],1
        JMP     SHORT FREE_PADS

PAD_READY_OK:
        CALL    RESTORE_STRAT

        ; Execute child above 1000h
        MOV     AX,CS
        MOV     [EB_CMD_SEG],AX
        MOV     [EB_FCB1_SEG],AX
        MOV     [EB_FCB2_SEG],AX
        MOV     [SAVED_SS],SS
        MOV     [SAVED_SP],SP

        LDS     DX,[COMSPEC]
        PUSH    CS
        POP     ES
        MOV     BX,OFFSET EXEC_BLK
        MOV     AX,4B00h
        INT     21h
        CLI
        MOV     SS,CS:[SAVED_SS]
        MOV     SP,CS:[SAVED_SP]
        STI
        PUSH    CS
        POP     DS
        PUSH    CS
        POP     ES
        MOV     BYTE PTR [EXEC_FAILED],0
        JNC     FREE_PADS
        MOV     BYTE PTR [EXEC_FAILED],1

FREE_PADS:
        MOV     CX,[PAD_COUNT]
        JCXZ    AFTER_FREE
        XOR     SI,SI
FP_LP:
        MOV     ES,[PAD_SEGS+SI]
        MOV     AH,49h
        INT     21h
        ADD     SI,2
        LOOP    FP_LP
        PUSH    CS
        POP     ES

AFTER_FREE:
        CMP     BYTE PTR [EXEC_FAILED],0
        JNE     EXEC_ERR
        MOV     AX,4C00h
        INT     21h
EXEC_ERR:
        MOV     SI,OFFSET MSG_EXEC_ERR
ERR_EXIT:
        CALL    WRITE_STDOUT_Z
        MOV     AX,4C01h
        INT     21h

RESTORE_STRAT   PROC    NEAR
        PUSH    CS
        POP     ES
        XOR     BH,BH
        MOV     BL,[OLD_STRAT]
        MOV     AX,5801h
        INT     21h
        CMP     BYTE PTR [HAVE_UMB_LINK],0
        JE      RS_DONE
        XOR     BH,BH
        MOV     BL,[OLD_UMB]
        MOV     AX,5803h
        INT     21h
RS_DONE:
        RET
RESTORE_STRAT   ENDP

; COMSPEC = the value of COMSPEC= in the environment; CF set if there is none
FIND_COMSPEC    PROC    NEAR
        MOV     ES,DS:[002Ch]
        XOR     DI,DI
        XOR     AL,AL
FC_VAR:
        CMP     ES:[DI],AL              ; the empty string ends the environment
        JE      FC_NONE
        MOV     SI,OFFSET COMSPEC_NAME
        MOV     CX,COMSPEC_LEN
        REPE    CMPSB
        JE      FC_FOUND
        DEC     DI                      ; past the end of this variable
        MOV     CX,0FFFFh
        REPNE   SCASB
        JMP     SHORT FC_VAR
FC_FOUND:
        MOV     WORD PTR [COMSPEC],DI
        MOV     WORD PTR [COMSPEC+2],ES
        CLC
        RET
FC_NONE:
        STC
        RET
FIND_COMSPEC    ENDP

WRITE_STDOUT_Z  PROC    NEAR
        PUSH    AX
        PUSH    BX
        PUSH    CX
        PUSH    DX
        PUSH    SI
        MOV     DX,SI
        XOR     CX,CX
WS_LP:
        LODSB
        OR      AL,AL
        JZ      WS_DO
        INC     CX
        JMP     SHORT WS_LP
WS_DO:
        JCXZ    WS_RET
        MOV     BX,1
        MOV     AH,40h
        INT     21h
WS_RET:
        POP     SI
        POP     DX
        POP     CX
        POP     BX
        POP     AX
        RET
WRITE_STDOUT_Z  ENDP

COMSPEC_NAME    DB      'COMSPEC='
COMSPEC_LEN     EQU     $ - COMSPEC_NAME

MSG_HELP        DB      'Loads a program above the first 64K of memory, and runs the program.',13,10,13,10
                DB      'LOADFIX [drive:][path]filename [program-parameters]',13,10,0
MSG_NO_PROG     DB      'Error: No program name given',0
MSG_NO_COMSPEC  DB      'Error: missing COMSPEC',0
MSG_EXEC_ERR    DB      'Error executing the given program',0

COMSPEC         DD      0
CHILD_TAIL      DB      0,'/C',126 DUP (0)
CHILD_FCB1      DB      16 DUP (0)
CHILD_FCB2      DB      16 DUP (0)

        EVEN
        DW      128 DUP (0)
TOP_OF_STACK    LABEL   WORD
END_IMAGE       LABEL   BYTE

CODE    ENDS
        END     START
