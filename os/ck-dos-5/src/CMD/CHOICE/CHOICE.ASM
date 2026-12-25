; Copyright (c) 2026 C. Klukas. All rights reserved.
; SPDX-License-Identifier: MIT
;
; CHOICE.COM -- wait for one of a set of keys, as in MS-DOS 6.22: ERRORLEVEL is
; the place of the key in the list, or 255 after an error.

.8086

CODE    SEGMENT PARA PUBLIC 'CODE'
        ASSUME  CS:CODE, DS:CODE, ES:CODE, SS:CODE
        ORG     100h

START:
        CLD
        MOV     SI,81h                  ; the command line, up to its CR
NEXT_ARG:
        LODSB
        CMP     AL,' '
        JE      NEXT_ARG
        CMP     AL,9
        JE      NEXT_ARG
        CMP     AL,0Dh
        JNE     GOT_ARG
        JMP     ARGS_DONE
GOT_ARG:
        CMP     AL,'/'
        JE      SWITCH

; The text to show: in quotes, or up to a switch
        MOV     DX,OFFSET MSG_ONE_TEXT
        CMP     WORD PTR [TEXT_PTR],0
        JNE     USAGE_ERROR
        MOV     AH,AL
        CMP     AL,'"'
        JE      TEXT_FOUND
        DEC     SI
        MOV     AH,'/'
TEXT_FOUND:
        MOV     [TEXT_PTR],SI
TEXT_CHAR:
        LODSB
        CMP     AL,0Dh
        JE      TEXT_END
        CMP     AL,AH
        JNE     TEXT_CHAR
TEXT_END:
        LEA     CX,[SI-1]
        SUB     CX,[TEXT_PTR]
        MOV     [TEXT_LEN],CX
        CMP     AL,'"'
        JE      NEXT_ARG
        DEC     SI                      ; the switch or the CR is next
        JMP     SHORT NEXT_ARG

SWITCH:
        LODSB
        CMP     AL,'?'
        JE      SW_HELP
        AND     AL,0DFh
        CMP     AL,'C'
        JE      SW_CHOICES
        CMP     AL,'T'
        JE      SW_TIMEOUT
        CMP     AL,'N'
        JE      SW_NO_LIST
        CMP     AL,'S'
        JE      SW_CASE
        MOV     DX,OFFSET MSG_SWITCH
USAGE_ERROR:
        CALL    PRINT
        MOV     DX,OFFSET MSG_FORM
        JMP     SHORT ERROR
SW_HELP:
        MOV     DX,OFFSET MSG_HELP
        JMP     SHORT ERROR
SW_NO_LIST:
        MOV     [NO_LIST],AL
        JMP     SHORT NEXT_ARG
SW_CASE:
        MOV     [CASE_COUNTS],AL
        JMP     SHORT NEXT_ARG

SW_CHOICES:                             ; /C[:]choices
        CALL    SKIP_COLON
        MOV     [KEYS_PTR],SI
SC_LP:
        LODSB
        CMP     AL,'/'
        JE      SC_END
        CMP     AL,' '
        JA      SC_LP
SC_END:
        DEC     SI
        MOV     CX,SI
        SUB     CX,[KEYS_PTR]
        MOV     [KEYS_LEN],CX
        MOV     DX,OFFSET MSG_CHOICES
        JZ      ERROR
        JMP     NEXT_ARG

SW_TIMEOUT:                             ; /T[:]c,nn
        CALL    SKIP_COLON
        LODSB
        MOV     [DEFAULT_KEY],AL
        MOV     DX,OFFSET MSG_TIMEOUT
        CMP     AL,0Dh
        JE      ERROR
        LODSB
        CMP     AL,','
        JNE     ERROR
        CALL    DIGIT
        JC      ERROR
        MOV     BL,AL
        CALL    DIGIT
        JC      ST_SET
        XCHG    AX,BX
        MOV     AH,10
        MUL     AH
        ADD     BL,AL
ST_SET:
        MOV     [SECONDS],BL
        JMP     NEXT_ARG

ERROR:
        CALL    PRINT
        MOV     AX,4CFFh
        INT     21h

; ---------------------------------------------------------------------------
ARGS_DONE:
        CMP     BYTE PTR [CASE_COUNTS],0
        JNE     KEYS_READY
        MOV     DI,[KEYS_PTR]
        MOV     CX,[KEYS_LEN]
UP_LP:
        MOV     AL,[DI]
        CALL    UPCASE
        STOSB
        LOOP    UP_LP
        MOV     AL,[DEFAULT_KEY]
        CALL    UPCASE
        MOV     [DEFAULT_KEY],AL
KEYS_READY:
        MOV     AL,[DEFAULT_KEY]
        OR      AL,AL
        JZ      SHOW_TEXT
        CALL    FIND_KEY
        MOV     DX,OFFSET MSG_DEFAULT
        JNE     ERROR

SHOW_TEXT:
        MOV     DX,[TEXT_PTR]
        MOV     CX,[TEXT_LEN]
        CALL    WRITE
        CMP     BYTE PTR [NO_LIST],0
        JNE     GET_KEY
        MOV     SI,[KEYS_PTR]
        MOV     CX,[KEYS_LEN]
        MOV     DL,'['
LIST_LP:
        CALL    PUT_CHAR
        LODSB
        MOV     DL,AL
        CALL    PUT_CHAR
        MOV     DL,','
        LOOP    LIST_LP
        MOV     DL,']'
        CALL    PUT_CHAR
        MOV     DL,'?'
        CALL    PUT_CHAR

GET_KEY:
        MOV     AX,4400h                ; a file or pipe, or the keyboard?
        XOR     BX,BX
        INT     21h
        AND     DL,81h
        CMP     DL,81h
        JE      KEYBOARD
        MOV     DX,OFFSET KEY
        MOV     CX,1
        MOV     AH,3Fh
        INT     21h
        CMP     AX,1
        MOV     AL,[KEY]
        JE      CHECK_KEY
        MOV     AX,4CFFh                ; it ends without an answer
        INT     21h
KEYBOARD:
        CMP     BYTE PTR [SECONDS],0
        JE      READ_KEY
        CALL    WAIT_KEY
        MOV     AL,[DEFAULT_KEY]
        JC      CHECK_KEY
READ_KEY:
        MOV     AH,8
        INT     21h
        OR      AL,AL
        JNZ     CHECK_KEY
        MOV     AH,8                    ; a function key: none of the choices
        INT     21h
        XOR     AL,AL
CHECK_KEY:
        CMP     BYTE PTR [CASE_COUNTS],0
        JNE     CK_FIND
        CALL    UPCASE
CK_FIND:
        CALL    FIND_KEY
        JE      CHOSEN
        MOV     BYTE PTR [SECONDS],0             ; somebody is there: wait no longer
        MOV     DL,7
        CALL    PUT_CHAR
        JMP     SHORT GET_KEY
CHOSEN:
        PUSH    CX
        MOV     DL,AL
        CALL    PUT_CHAR
        MOV     DX,OFFSET CR_LF
        CALL    PRINT
        POP     CX
        MOV     AX,[KEYS_LEN]
        SUB     AX,CX
        MOV     AH,4Ch
        INT     21h

; Wait up to [SECONDS] for a key: CF=1 if none came
WAIT_KEY        PROC    NEAR
        MOV     AH,2Ch
        INT     21h
        MOV     BX,DX                   ; BH = the second, BL = hundredths then
WK_LP:
        MOV     AH,0Bh
        INT     21h
        OR      AL,AL
        JNZ     WK_RET                  ; CF=0
        STI
        HLT                             ; until the next tick or key
        MOV     AH,2Ch
        INT     21h
        CMP     DH,BH
        JE      WK_SAME
        MOV     BH,DH
        DEC     BYTE PTR [SECONDS]
        JS      WK_OVER                 ; one more: the hundredth went by
WK_SAME:
        CMP     BYTE PTR [SECONDS],0
        JNE     WK_LP
        CMP     DL,BL                   ; the last one, to the hundredth
        JB      WK_LP
WK_OVER:
        STC
WK_RET:
        RET
WAIT_KEY        ENDP

; ZF=1 if AL is one of the choices; CX = how many come after it
FIND_KEY        PROC    NEAR
        MOV     DI,[KEYS_PTR]
        MOV     CX,[KEYS_LEN]
        REPNE   SCASB
        RET
FIND_KEY        ENDP

UPCASE          PROC    NEAR
        MOV     DL,AL
        MOV     AX,6520h
        INT     21h
        MOV     AL,DL
        RET
UPCASE          ENDP

SKIP_COLON      PROC    NEAR
        CMP     BYTE PTR [SI],':'
        JNE     SK_RET
        INC     SI
SK_RET:
        RET
SKIP_COLON      ENDP

; The digit at SI in AL, or CF=1
DIGIT           PROC    NEAR
        MOV     AL,[SI]
        SUB     AL,'0'
        CMP     AL,10
        CMC
        JC      DG_RET
        INC     SI
DG_RET:
        RET
DIGIT           ENDP

PUT_CHAR        PROC    NEAR            ; DL
        PUSH    AX
        MOV     AH,2
        INT     21h
        POP     AX
        RET
PUT_CHAR        ENDP

PRINT           PROC    NEAR            ; the ASCIIZ text at DX
        MOV     DI,DX
        XOR     AL,AL
        MOV     CX,-1
        REPNE   SCASB
        NOT     CX
        DEC     CX
WRITE:                                  ; CX characters at DX
        JCXZ    PR_RET
        MOV     BX,1
        MOV     AH,40h
        INT     21h
PR_RET:
        RET
PRINT           ENDP

; ---------------------------------------------------------------------------
YES_NO          DB      'YN'
KEYS_PTR        DW      OFFSET YES_NO
KEYS_LEN        DW      2
TEXT_PTR        DW      0
TEXT_LEN        DW      0
DEFAULT_KEY     DB      0
SECONDS         DB      0               ; to wait for a key, 0: for ever
NO_LIST         DB      0
CASE_COUNTS     DB      0
KEY             DB      0

MSG_ONE_TEXT    DB      'CHOICE: only one prompt string allowed. Expected Form:',13,10,0
MSG_SWITCH      DB      'Invalid switch on command line. Expected form:',13,10,0
MSG_FORM        DB      '    CHOICE [/C[:]choices] [/N] [/S] [/T[:]c,nn] [text]',13,10
CR_LF           DB      13,10,0
MSG_CHOICES     DB      'CHOICE: invalid choice switch syntax. Expected form: /C[:]choices',13,10,0
MSG_TIMEOUT     DB      'CHOICE: Incorrect timeout syntax.  Expected form Tc,nn or T:c,nn',13,10,0
MSG_DEFAULT     DB      'CHOICE: Timeout default not in specified (or default) choices.',13,10,0
MSG_HELP        DB      'Asks for a key in a batch file and waits until one of the choices is pressed.',13,10,13,10
                DB      'CHOICE [/C[:]choices] [/N] [/S] [/T[:]c,nn] [text]',13,10,13,10
                DB      '  /C[:]choices  The keys to choose from (YN if there is no /C).',13,10
                DB      '  /N            Does not show the list of keys after the text.',13,10
                DB      '  /S            Tells upper case from lower case.',13,10
                DB      '  /T[:]c,nn     Chooses c if no key is pressed for nn seconds (1 to 99).',13,10
                DB      '  text          What to ask; in quotes if there is a / in it.',13,10,13,10
                DB      'ERRORLEVEL is 1 for the first of the choices, 2 for the second, and so on,',13,10
                DB      'and 255 after an error.',13,10,0

CODE    ENDS
        END     START
