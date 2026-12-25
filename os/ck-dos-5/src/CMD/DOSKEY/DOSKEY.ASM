; Copyright (c) 2026 C. Klukas
; SPDX-License-Identifier: MIT
;
; DOSKEY.COM — Clean-room CK-DOS 5.0 Command-Line Editor, History, and Macro TSR.
;
; Implements:
;   - Dual-mode host multiplex fast path (INT 2Fh AX=0D700h / AX=0D701h, BX=1)
;   - INT 2Fh AX=4800h (installation check -> AL=0FFh, BX=0500h, ES=resident seg)
;   - INT 2Fh AX=4810h (COMMAND.COM's command line: edited with history
;                       recall and macros from the keyboard; read by DOS and
;                       still recorded when standard input is redirected)
;   - Switches: /?, /REINSTALL, /BUFSIZE=n, /MACROS (/M), /HISTORY (/H),
;               /INSERT, /OVERSTRIKE, and macro definitions NAME=[TEXT]

.8086

CODE    SEGMENT PARA PUBLIC 'CODE'
        ASSUME  CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
        ORG     100h

START:
        ; -------------------------------------------------------------------
        ; Mandatory Host Multiplex Fast Path (INT 2Fh AX=0D700h / 0D701h)
        ; -------------------------------------------------------------------
        MOV     AX,0D700h
        MOV     BX,434Bh                ; 'CK'
        XOR     CX,CX
        INT     2Fh
        CMP     AX,0D7FFh
        JNE     STANDALONE_ENTRY
        CMP     CX,434Bh
        JNE     STANDALONE_ENTRY

        MOV     AX,0D701h
        MOV     BX,0001h                ; tool 1 = DOSKEY
        XOR     CH,CH
        MOV     CL,DS:[0080h]
        MOV     DX,0081h
        PUSH    CS
        POP     ES
        MOV     DI,OFFSET HOST_RESP_BUF
        MOV     SI,0F000h
        CMP     SP,0F400h
        JAE     HOST_CALL_GO
        MOV     SI,SP
        SUB     SI,DI
        SUB     SI,0100h
HOST_CALL_GO:
        INT     2Fh
        JC      STANDALONE_ENTRY
        PUSH    DX                      ; DL = exit code
        JCXZ    HOST_NO_OUT
        PUSH    ES
        POP     DS
        MOV     DX,DI
        MOV     BX,0001h                ; stdout
        MOV     AH,40h
        INT     21h
HOST_NO_OUT:
        POP     DX
        MOV     AL,DL
        MOV     AH,4Ch
        INT     21h

STANDALONE_ENTRY:
        JMP     INIT_MAIN

; ===========================================================================
; RESIDENT TSR CODE & STATE (kept compact for UMB/low-RAM residency)
; ===========================================================================

RES_SIG         DW      4B44h           ; 'DK' signature at resident offset
OLD_INT2F       DD      0

DEF_INSERT      DB      0               ; 1 = insert, 0 = overstrike
CUR_INSERT      DB      0

HIST_CAP        DW      512             ; history buffer capacity (bytes)
HIST_USED       DW      0               ; bytes in use at HIST_OFS
HIST_IDX        DW      0FFFFh          ; current recall entry byte offset (FFFF=end)

MAC_CAP         DW      512             ; macro buffer capacity (bytes)
MAC_USED        DW      0               ; bytes in use at MAC_OFS

HIST_OFS        DW      OFFSET RES_POOL + 512 ; offset of history buffer in CS
MAC_OFS         DW      OFFSET RES_POOL       ; offset of macro buffer in CS

; A line of several commands (Ctrl+T) and a macro of several ($T) are handed
; out one by one; each pointer is 0 when nothing is left.
LINE_PTR        DW      0               ; -> rest of the typed line in PEND_LINE
BODY_PTR        DW      0               ; -> rest of the macro in MAC_BODY
NO_MACROS       DB      0               ; 1 after a command that is none

TMPL_LEN        DB      0               ; the template of F1 to F5
TMPL_POS        DB      0               ; the character the cursor has reached

LINE_ORG        DW      0               ; screen row and column where the line begins
SHOWN           DW      0               ; columns from column 0 of that row in use
CHANGED         DB      0FFh            ; first character not on the screen as it is
MAX_LEN         DB      127
COLUMNS         DB      80
PAGE_NO         DB      0
SHAPE           DW      0               ; the cursor's own shape

WORK_LINE       DB      128 DUP (0)     ; the line being edited
TEMPLATE        DB      128 DUP (0)
PEND_LINE       DB      128 DUP (0)
MAC_BODY        DB      128 DUP (0)
MAC_ARGS        DB      128 DUP (0)

; ---------------------------------------------------------------------------
; INT 2Fh Handler (AX=4800h installation check, AX=4810h read line)
; ---------------------------------------------------------------------------
NEW_INT2F       PROC    FAR
        CMP     AX,4800h
        JE      I2F_CHECK
        CMP     AX,4810h
        JE      I2F_READLINE
        JMP     DWORD PTR CS:[OLD_INT2F]

I2F_CHECK:
        MOV     AL,0FFh
        MOV     BX,0500h
        PUSH    CS
        POP     ES
        IRET

I2F_READLINE:
        STI
        PUSH    BX
        PUSH    CX
        PUSH    DX
        PUSH    SI
        PUSH    DI
        PUSH    BP
        PUSH    DS
        PUSH    ES
        CLD
        CALL    READ_COMMAND_LINE
        POP     ES
        POP     DS
        POP     BP
        POP     DI
        POP     SI
        POP     DX
        POP     CX
        POP     BX
        XOR     AX,AX
        IRET
NEW_INT2F       ENDP

; ---------------------------------------------------------------------------
; READ_COMMAND_LINE: DS:DX -> DOS 0Ah buffer. Only COMMAND.COM asks, through
; INT 2Fh AX=4810h; a program's own INT 21h AH=0Ah is DOS's, as under MS-DOS 5.
; Redirected standard input is read by DOS, and its lines still join the
; history, as MS-DOS 5's do.
;
; A line that is a macro, or several commands, gives COMMAND.COM an empty line,
; which prompts again; each command then arrives echoed at its own prompt, as
; under MS-DOS 5.
; ---------------------------------------------------------------------------
READ_COMMAND_LINE PROC NEAR
        MOV     BP,DX
        PUSH    DS
        POP     ES                      ; ES:BP -> the caller's buffer
        PUSH    CS
        POP     DS
        ASSUME  DS:CODE
        MOV     AL,ES:[BP]
        DEC     AL
        CMP     AL,127
        JBE     RCL_MAX
        MOV     AL,127
RCL_MAX:
        MOV     [MAX_LEN],AL
        MOV     AX,[LINE_PTR]
        OR      AX,[BODY_PTR]
        JNZ     RCL_NEXT

        MOV     AX,4400h
        XOR     BX,BX
        INT     21h                     ; DX bit 7: device, bit 0: console input
        JC      RCL_REDIRECTED
        AND     DL,81h
        CMP     DL,81h
        JNE     RCL_REDIRECTED
        CALL    EDIT_LINE
        JMP     SHORT RCL_LINE

RCL_REDIRECTED:
        MOV     DX,BP
        PUSH    ES
        POP     DS
        MOV     AH,0Ah
        INT     21h
        PUSH    CS
        POP     DS
        XOR     BX,BX
        MOV     CL,ES:[BP+1]
RCL_COPY:
        MOV     SI,BX
        MOV     AL,ES:[BP+SI+2]
        MOV     [WORK_LINE+BX],AL
        INC     BX
        CMP     BL,CL
        JB      RCL_COPY

RCL_LINE:
        OR      CL,CL
        JZ      RCL_RETURN
        CALL    APPEND_HISTORY
        MOV     DI,OFFSET PEND_LINE
        CALL    COPY_LINE
        MOV     [LINE_PTR],OFFSET PEND_LINE
        MOV     [NO_MACROS],0
        PUSH    CX
        CALL    TAKE_COMMAND
        POP     AX
        JC      RCL_EMPTY               ; a macro
        CMP     AL,CL
        JE      RCL_RETURN              ; a single command
        MOV     [LINE_PTR],OFFSET PEND_LINE
RCL_EMPTY:
        XOR     CL,CL
        JMP     SHORT RCL_RETURN

RCL_NEXT:
        CMP     [BODY_PTR],0
        JNE     RCL_MACRO
        CALL    TAKE_COMMAND
        JNC     RCL_ECHO
RCL_MACRO:
        CALL    EXPAND_COMMAND
RCL_ECHO:
        MOV     AH,02h
        XOR     BX,BX
RCL_ECHO_CHAR:
        MOV     DL,[WORK_LINE+BX]
        CMP     BL,CL
        JB      RCL_ECHO_OUT
        MOV     DL,0Dh
RCL_ECHO_OUT:
        INT     21h
        INC     BX
        CMP     BL,CL
        JBE     RCL_ECHO_CHAR

RCL_RETURN:
        MOV     ES:[BP+1],CL
        XOR     CH,CH
        MOV     SI,OFFSET WORK_LINE
        LEA     DI,[BP+2]
        REP     MOVSB
        MOV     AL,0Dh
        STOSB
        RET
READ_COMMAND_LINE ENDP

; The line of CL characters to DI, with a 0 behind it, here and there.
COPY_LINE       PROC    NEAR
        PUSH    CX
        PUSH    ES
        PUSH    CS
        POP     ES
        XOR     CH,CH
        MOV     SI,CX
        MOV     BYTE PTR [WORK_LINE+SI],0
        INC     CX
        MOV     SI,OFFSET WORK_LINE
        REP     MOVSB
        POP     ES
        POP     CX
        RET
COPY_LINE       ENDP

; ---------------------------------------------------------------------------
; EDIT_LINE: a line from the keyboard to WORK_LINE.
;   CL = its length, CH = cursor; the keys only change these, the line and
;   CHANGED, and SHOW brings the screen up to date before each key.
; ---------------------------------------------------------------------------
KEY_TABLE       DW      000Dh,K_ENTER, 001Bh,K_ESC, 0008h,K_BACK, 0003h,K_BREAK
                DW      000Ah,K_NONE
                DW      14Bh,K_LEFT, 14Dh,K_RIGHT, 147h,K_HOME, 14Fh,K_END
                DW      173h,K_WORDLEFT, 174h,K_WORDRIGHT
                DW      177h,K_DELHOME, 175h,K_DELEND, 152h,K_INS, 153h,K_DEL
                DW      148h,K_UP, 150h,K_DOWN, 149h,K_PGUP, 151h,K_PGDN
                DW      13Bh,K_RIGHT, 13Ch,K_F2, 13Dh,K_F3, 13Eh,K_F4, 13Fh,K_F5
                DW      140h,K_F6, 141h,K_F7, 142h,K_F8, 143h,K_F9
                DW      16Eh,K_NOHIST, 171h,K_NOMACROS
KEY_TABLE_END   LABEL   WORD

EDIT_LINE       PROC    NEAR
        CALL    START_SHOW
        CALL    K_ESC
        MOV     AL,[DEF_INSERT]
        MOV     [CUR_INSERT],AL
EL_LOOP:
        CALL    SHOW
        CALL    GET_KEY
        MOV     SI,OFFSET KEY_TABLE
EL_FIND:
        CMP     AX,[SI]
        JE      EL_KEY
        ADD     SI,4
        CMP     SI,OFFSET KEY_TABLE_END
        JB      EL_FIND
        OR      AH,AH
        JNZ     EL_LOOP                 ; a function key without a meaning
        CALL    TYPE_CHAR
        JMP     EL_LOOP
EL_KEY:
        CALL    WORD PTR [SI+2]
        JMP     EL_LOOP
EDIT_LINE       ENDP

; AX = character, or 100h + scan code of a key without one
GET_KEY         PROC    NEAR
        XOR     AH,AH
        INT     16h
        OR      AL,AL
        JZ      GK_SCAN
        OR      AH,AH
        JZ      GK_RET                  ; Alt and digits: a character, 0E0h too
        CMP     AL,0E0h
        JNE     GK_CHAR
GK_SCAN:
        MOV     AL,AH
        MOV     AH,1
        RET
GK_CHAR:
        XOR     AH,AH
GK_RET:
        RET
GET_KEY         ENDP

; --- Keys that end the line: they drop the return to EDIT_LINE's loop -------
K_ENTER         PROC    NEAR
        MOV     CH,CL
        CALL    SHOW
        MOV     AL,0Dh
        CALL    CON_PUTC
KE_DONE:
        CALL    SET_SHAPE_OWN
        POP     AX
K_NONE:
        RET
K_ENTER         ENDP

K_BREAK         PROC    NEAR
        MOV     AL,'^'
        CALL    CON_PUTC
        MOV     AL,'C'
        CALL    CON_PUTC
        CALL    CON_CRLF
        CALL    SET_SHAPE_OWN
        XOR     CX,CX
        INT     23h
        JMP     KE_DONE
K_BREAK         ENDP

; The typed text goes and the numbered history follows, the entry reached
; marked, each on a new line and the last one unterminated: the empty line
; handed back makes COMMAND.COM prompt again below it. As in MS-DOS 5 a page
; is 23 entries, whatever the screen's rows and the entries' lengths are.
MSG_MORE        DB      '-- More --',0
HIST_PAGE       EQU     23
K_F7            PROC    NEAR
        CALL    K_CLEAR
        CALL    SHOW
        XOR     SI,SI
        MOV     BX,1
        MOV     DL,HIST_PAGE
KF7_ENTRY:
        CMP     SI,[HIST_USED]
        JAE     KE_DONE
        CALL    CON_CRLF
        SUB     DL,1
        JNC     KF7_NUMBER
        MOV     DI,OFFSET MSG_MORE
KF7_MORE:
        MOV     AL,[DI]
        CALL    CON_PUTC
        INC     DI
        CMP     BYTE PTR [DI],0
        JNE     KF7_MORE
        CALL    GET_KEY
        CMP     AX,0003h
        JE      K_BREAK
        CALL    CON_CRLF
        MOV     DL,HIST_PAGE-1
KF7_NUMBER:
        MOV     AX,BX
        CALL    CON_PRINT_UINT
        MOV     AL,':'
        CALL    CON_PUTC
        MOV     AL,' '
        CMP     SI,[HIST_IDX]
        JNE     KF7_MARK
        MOV     AL,'>'
KF7_MARK:
        CALL    CON_PUTC
KF7_CHAR:
        MOV     DI,[HIST_OFS]
        ADD     DI,SI
        MOV     AL,[DI]
        INC     SI
        OR      AL,AL
        JZ      KF7_NEXT
        CALL    CON_PUTC
        JMP     KF7_CHAR
KF7_NEXT:
        INC     BX
        JMP     KF7_ENTRY
K_F7            ENDP

; --- Cursor keys; the template follows the cursor ---------------------------
K_LEFT          PROC    NEAR
        OR      CH,CH
        JZ      ST_RET
        DEC     CH
        CMP     [TMPL_POS],0
        JE      ST_RET
        DEC     [TMPL_POS]
        RET
K_LEFT          ENDP

; At the end of the line the next character of the template is typed.
K_RIGHT         PROC    NEAR
        CMP     CH,CL
        JAE     KR_COPY
        INC     CH
        JMP     SHORT SKIP_TEMPLATE
KR_COPY:
        MOV     BL,[TMPL_POS]
        CMP     BL,[TMPL_LEN]
        JAE     ST_RET
        XOR     BH,BH
        MOV     AL,[TEMPLATE+BX]
        CALL    INSERT_CHAR
SKIP_TEMPLATE:
        INC     [TMPL_POS]
        JNZ     ST_RET
        DEC     [TMPL_POS]
ST_RET:
        RET
K_RIGHT         ENDP

K_HOME          PROC    NEAR
        CALL    K_LEFT
        OR      CH,CH
        JNZ     K_HOME
        RET
K_HOME          ENDP

K_END           PROC    NEAR
        CMP     CH,CL
        JAE     ST_RET
        CALL    K_RIGHT
        JMP     K_END
K_END           ENDP

; CF = 1 if the character at BL is a blank or a tab
AT_BLANK        PROC    NEAR
        XOR     BH,BH
        CMP     [WORK_LINE+BX],' '
        JE      AB_YES
        CMP     [WORK_LINE+BX],9
        JE      AB_YES
        CLC
        RET
AB_YES:
        STC
        RET
AT_BLANK        ENDP

K_WORDLEFT      PROC    NEAR
        CALL    K_LEFT
        MOV     BL,CH
        CALL    AT_BLANK
        JNC     KWL_WORD
        OR      CH,CH
        JNZ     K_WORDLEFT
KWL_WORD:
        MOV     BL,CH
        SUB     BL,1
        JC      ST_RET
        CALL    AT_BLANK
        JC      ST_RET
        CALL    K_LEFT
        JMP     KWL_WORD
K_WORDLEFT      ENDP

K_WORDRIGHT     PROC    NEAR
        CMP     CH,CL
        JAE     ST_RET
        MOV     BL,CH
        CALL    AT_BLANK
        PUSHF
        CALL    K_RIGHT
        POPF
        JNC     K_WORDRIGHT
        MOV     BL,CH
        CMP     BL,CL
        JAE     ST_RET
        CALL    AT_BLANK
        JC      K_WORDRIGHT
        RET
K_WORDRIGHT     ENDP

; --- Typing and deleting ----------------------------------------------------
TYPE_CHAR       PROC    NEAR
        CMP     [CUR_INSERT],0
        JNE     INSERT_CHAR
        CALL    SKIP_TEMPLATE
        CMP     CH,CL
        JAE     INSERT_CHAR
        CALL    TOUCH
        MOV     [WORK_LINE+BX],AL
        INC     CH
        RET
TYPE_CHAR       ENDP

INSERT_CHAR     PROC    NEAR
        CMP     CL,[MAX_LEN]
        JAE     BEEP
        CALL    TOUCH
        INC     CL
        INC     CH
        MOV     DL,CL
IC_SHIFT:
        XCHG    AL,[WORK_LINE+BX]
        INC     BX
        CMP     BL,DL
        JB      IC_SHIFT
        RET
BEEP:
        MOV     AL,07h
        JMP     CON_PUTC
INSERT_CHAR     ENDP

; The line changes from the cursor on; BX = cursor
TOUCH           PROC    NEAR
        XOR     BH,BH
        MOV     BL,CH
        CMP     BL,[CHANGED]
        JAE     TO_RET
        MOV     [CHANGED],BL
TO_RET:
        RET
TOUCH           ENDP

K_F6            PROC    NEAR
        MOV     AL,1Ah
        JMP     TYPE_CHAR
K_F6            ENDP

K_DEL           PROC    NEAR
        CALL    SKIP_TEMPLATE
DELETE_CHAR:
        CMP     CH,CL
        JAE     TO_RET
        CALL    TOUCH
        DEC     CL
DC_SHIFT:
        MOV     AL,[WORK_LINE+BX+1]
        MOV     [WORK_LINE+BX],AL
        INC     BX
        CMP     BL,CL
        JB      DC_SHIFT
        RET
K_DEL           ENDP

K_BACK          PROC    NEAR
        OR      CH,CH
        JZ      TO_RET
        CALL    K_LEFT
        JMP     DELETE_CHAR
K_BACK          ENDP

K_DELEND        PROC    NEAR
        CMP     CH,CL
        JAE     TO_RET
        CALL    K_DEL
        JMP     K_DELEND
K_DELEND        ENDP

K_DELHOME       PROC    NEAR
        MOV     DL,CH
        XOR     CH,CH
KDH_LOOP:
        SUB     DL,1
        JC      TO_RET
        CALL    DELETE_CHAR
        JMP     KDH_LOOP
K_DELHOME       ENDP

; An empty line, with what the caller's buffer holds for a template, as INT 21h
; AH=0Ah has it: the last line, the one that loaded DOSKEY too
K_ESC           PROC    NEAR
        XOR     BX,BX
        MOV     CL,ES:[BP+1]
        CMP     CL,[MAX_LEN]
        JA      KE_END
KE_COPY:
        MOV     SI,BX
        MOV     AL,ES:[BP+SI+2]
        CMP     BL,CL
        JAE     KE_END
        CMP     AL,0Dh
        JE      KE_END
        MOV     [TEMPLATE+BX],AL
        INC     BX
        JMP     KE_COPY
KE_END:
        MOV     [TMPL_LEN],BL
K_CLEAR:
        XOR     CX,CX
        MOV     [CHANGED],CL
        MOV     [TMPL_POS],CL
        RET
K_ESC           ENDP

; The other mode than the usual one shows in a cursor of half height.
K_INS           PROC    NEAR
        XOR     [CUR_INSERT],1
        MOV     AL,[CUR_INSERT]
        CMP     AL,[DEF_INSERT]
        JE      SET_SHAPE_OWN
        MOV     AX,[SHAPE]
        MOV     AH,AL
        INC     AH
        SHR     AH,1
        JMP     SHORT SET_SHAPE
SET_SHAPE_OWN:
        MOV     AX,[SHAPE]
SET_SHAPE:
        PUSH    CX
        MOV     CX,AX
        MOV     AH,01h
        INT     10h
        POP     CX
        RET
K_INS           ENDP

; --- The template keys of DOS -----------------------------------------------
K_F3            PROC    NEAR
        MOV     DH,CH
        CALL    K_RIGHT
        CMP     DH,CH
        JNE     K_F3
        RET
K_F3            ENDP

K_F2            PROC    NEAR
        CALL    FIND_CHAR
KF2_LOOP:
        SUB     DH,1
        JC      KF_RET
        CALL    K_RIGHT
        JMP     KF2_LOOP
K_F2            ENDP

K_F4            PROC    NEAR
        CALL    FIND_CHAR
KF4_LOOP:
        SUB     DH,1
        JC      KF_RET
        CALL    K_DEL
        JMP     KF4_LOOP
K_F4            ENDP

; The line goes over the template's first characters.
K_F5            PROC    NEAR
        XOR     BX,BX
KF5_LOOP:
        CMP     BL,CL
        JAE     K_CLEAR
        MOV     AL,[WORK_LINE+BX]
        MOV     [TEMPLATE+BX],AL
        INC     BX
        CMP     BL,[TMPL_LEN]
        JBE     KF5_LOOP
        MOV     [TMPL_LEN],BL
        JMP     KF5_LOOP
K_F5            ENDP

; DH = how far ahead the character typed next is, in the line and then in the
; template; 0 if it is in neither
FIND_CHAR       PROC    NEAR
        CALL    GET_KEY
        XOR     DH,DH
        OR      AH,AH
        JNZ     KF_RET
        XOR     BH,BH
FC_LOOP:
        INC     DH
        MOV     BL,CH
        ADD     BL,DH
        CMP     BL,CL
        JAE     FC_TEMPLATE
        CMP     AL,[WORK_LINE+BX]
        JMP     SHORT FC_NEXT
FC_TEMPLATE:
        MOV     BL,[TMPL_POS]
        ADD     BL,DH
        JC      FC_NONE
        CMP     BL,[TMPL_LEN]
        JAE     FC_NONE
        CMP     AL,[TEMPLATE+BX]
FC_NEXT:
        JNE     FC_LOOP
KF_RET:
        RET
FC_NONE:
        XOR     DH,DH
        RET
FIND_CHAR       ENDP

; --- History keys -----------------------------------------------------------
K_NOHIST        PROC    NEAR
        XOR     AX,AX
        MOV     [HIST_USED],AX
        MOV     [HIST_IDX],AX
        RET
K_NOHIST        ENDP

K_NOMACROS      PROC    NEAR
        MOV     [MAC_USED],0
        RET
K_NOMACROS      ENDP

K_UP            PROC    NEAR
        MOV     SI,[HIST_IDX]
        CALL    PREV_HIST_ENTRY
        JMP     SHORT LOAD_ENTRY
K_UP            ENDP

K_DOWN          PROC    NEAR
        MOV     SI,[HIST_IDX]
        CALL    NEXT_HIST_ENTRY
        JMP     SHORT LOAD_ENTRY
K_DOWN          ENDP

K_PGUP          PROC    NEAR
        XOR     SI,SI
        JMP     SHORT LOAD_ENTRY
K_PGUP          ENDP

K_PGDN          PROC    NEAR
        MOV     SI,[HIST_USED]
        CALL    PREV_HIST_ENTRY
K_PGDN          ENDP

; The entry at SI becomes the line; past the last one the line is empty.
LOAD_ENTRY      PROC    NEAR
        MOV     [HIST_IDX],SI
        CALL    K_CLEAR
        CMP     SI,[HIST_USED]
        JAE     LE_RET
        ADD     SI,[HIST_OFS]
        XOR     BX,BX
LE_LOOP:
        LODSB
        OR      AL,AL
        JZ      LE_END
        CMP     BL,[MAX_LEN]
        JAE     LE_END
        MOV     [WORK_LINE+BX],AL
        INC     BX
        JMP     LE_LOOP
LE_END:
        MOV     CL,BL
        MOV     CH,CL
        MOV     [TMPL_POS],CL
LE_RET:
        RET
LOAD_ENTRY      ENDP

; The entry before this one, round the end, that begins with the text before
; the cursor, which stays there: the next F8 looks for the same text.
K_F8            PROC    NEAR
        MOV     DI,[HIST_IDX]           ; the search ends where it began
        CMP     DI,[HIST_USED]
        JB      KF8_START
        XOR     DI,DI                   ; from the end: with the oldest entry
KF8_START:
        MOV     SI,[HIST_IDX]
KF8_LOOP:
        CMP     [HIST_USED],0
        JE      LE_RET
        OR      SI,SI
        JNZ     KF8_PREV
        MOV     SI,[HIST_USED]
KF8_PREV:
        CALL    PREV_HIST_ENTRY
        PUSH    SI
        ADD     SI,[HIST_OFS]
        XOR     BX,BX
KF8_CMP:
        CMP     BL,CH
        JAE     KF8_FOUND
        MOV     AL,[SI+BX]
        CALL    TO_UPPER_AL
        MOV     AH,AL
        MOV     AL,[WORK_LINE+BX]
        CALL    TO_UPPER_AL
        INC     BX
        CMP     AL,AH
        JE      KF8_CMP
        POP     SI
        CMP     SI,DI
        JNE     KF8_LOOP
        RET
KF8_FOUND:
        POP     SI
        PUSH    CX
        CALL    LOAD_ENTRY
        POP     AX
        MOV     CH,AH
        MOV     [TMPL_POS],CH
        RET
K_F8            ENDP

; F9 asks for the number of an entry, in place of the line, if there is one.
MSG_LINE_NO     DB      'Line number: '
MSG_LINE_NO_LEN EQU     $ - MSG_LINE_NO
K_F9            PROC    NEAR
        CMP     [HIST_USED],0
        JE      LE_RET
        CALL    K_CLEAR
        MOV     SI,OFFSET MSG_LINE_NO
KF9_TEXT:
        LODSB
        CALL    INSERT_CHAR
        CMP     CL,MSG_LINE_NO_LEN
        JB      KF9_TEXT
KF9_LOOP:
        CALL    SHOW
        CALL    GET_KEY
        CMP     AX,0003h
        JE      KF9_BREAK
        CMP     AX,001Bh
        JE      KF9_CLEAR
        CMP     AX,000Dh
        JE      KF9_ENTER
        CMP     AX,0008h
        JNE     KF9_DIGIT
        CMP     CL,MSG_LINE_NO_LEN
        JE      KF9_LOOP
        CALL    K_BACK
        JMP     KF9_LOOP
KF9_DIGIT:
        CMP     AX,'0'
        JB      KF9_LOOP
        CMP     AX,'9'
        JA      KF9_LOOP
        CMP     CL,MSG_LINE_NO_LEN+5
        JAE     KF9_LOOP
        CALL    INSERT_CHAR
        JMP     KF9_LOOP
KF9_CLEAR:
        JMP     K_CLEAR
KF9_BREAK:
        JMP     K_BREAK

KF9_ENTER:
        CMP     CL,MSG_LINE_NO_LEN
        JE      KF9_CLEAR
        XOR     BH,BH
        MOV     BL,CL
        MOV     [WORK_LINE+BX],BH
        MOV     SI,OFFSET WORK_LINE+MSG_LINE_NO_LEN
        CALL    READ_UINT               ; AX = number
        MOV     DI,AX
        XOR     SI,SI
KF9_NEXT:
        SUB     DI,1
        JBE     KF9_LOAD                ; 0 is the first entry, too
        PUSH    SI
        CALL    NEXT_HIST_ENTRY
        POP     AX
        CMP     SI,[HIST_USED]
        JB      KF9_NEXT
        MOV     SI,AX                   ; the last entry for all that follow
KF9_LOAD:
        JMP     LOAD_ENTRY
K_F9            ENDP

; AX = the number at SI, 0FFFFh if it is larger; SI -> behind it
READ_UINT       PROC    NEAR
        PUSH    BX
        PUSH    DX
        XOR     AX,AX
        MOV     BX,10
RU_LOOP:
        CMP     BYTE PTR [SI],'0'
        JB      RU_RET
        CMP     BYTE PTR [SI],'9'
        JA      RU_RET
        MUL     BX
        JC      RU_LARGE
        MOV     DL,[SI]
        SUB     DL,'0'
        XOR     DH,DH
        ADD     AX,DX
        JNC     RU_NEXT
RU_LARGE:
        MOV     AX,0FFFFh
RU_NEXT:
        INC     SI
        JMP     RU_LOOP
RU_RET:
        POP     DX
        POP     BX
        RET
READ_UINT       ENDP

; ---------------------------------------------------------------------------
; The screen
; ---------------------------------------------------------------------------
CON_CRLF        PROC    NEAR
        MOV     AL,0Dh
        CALL    CON_PUTC
        MOV     AL,0Ah
CON_PUTC:
        PUSH    BX
        PUSH    BP                      ; an old BIOS loses it on scrolling
        MOV     AH,0Eh
        MOV     BH,[PAGE_NO]
        MOV     BL,07h
        INT     10h
        POP     BP
        POP     BX
        RET
CON_CRLF        ENDP

; The line begins at the cursor.
START_SHOW      PROC    NEAR
        PUSH    CX
        MOV     AH,0Fh
        INT     10h
        MOV     [COLUMNS],AH
        MOV     [PAGE_NO],BH
        MOV     AH,03h
        INT     10h
        MOV     [LINE_ORG],DX
        MOV     [SHAPE],CX
        XOR     DH,DH
        MOV     [SHOWN],DX
        MOV     [CHANGED],DH
        POP     CX
        RET
START_SHOW      ENDP

; What follows CHANGED is written, what was longer erased, and the cursor set.
SHOW            PROC    NEAR
        MOV     BL,0FFh
        XCHG    BL,[CHANGED]
        CMP     BL,CL
        JBE     SH_TEXT
        CMP     BL,0FFh
        JE      SH_CURSOR
        MOV     BL,CL
SH_TEXT:
        CALL    SET_CURSOR              ; DX = columns before it, SI = BL
SH_CHAR:
        XOR     BH,BH
        MOV     BL,CL
        CMP     SI,BX
        JAE     SH_ERASE
        MOV     AL,[WORK_LINE+SI]
        INC     SI
        CALL    CHAR_WIDTH
        MOV     DI,BX
        ADD     DX,BX
        CMP     AL,9
        JNE     SH_NO_TAB
        MOV     AL,' '
SH_TAB:
        CALL    CON_PUTC
        DEC     DI
        JNZ     SH_TAB
        JMP     SH_CHAR
SH_NO_TAB:
        DEC     DI
        JZ      SH_PUT
        PUSH    AX
        MOV     AL,'^'
        CALL    CON_PUTC
        POP     AX
        ADD     AL,40h
SH_PUT:
        CALL    CON_PUTC
        JMP     SH_CHAR

SH_ERASE:
        MOV     DI,DX
        XCHG    DI,[SHOWN]
SH_BLANK:
        CMP     DX,DI
        JAE     SH_SCROLL
        MOV     AL,' '
        CALL    CON_PUTC
        INC     DX
        JMP     SH_BLANK
SH_SCROLL:
        CALL    ROW_COLUMN              ; where the cursor is unless the screen
        PUSH    CX                      ; scrolled, and the line with it
        PUSH    DX
        MOV     AH,03h
        MOV     BH,[PAGE_NO]
        INT     10h
        POP     AX
        POP     CX
        SUB     DH,AH
        ADD     BYTE PTR [LINE_ORG+1],DH
SH_CURSOR:
        MOV     BL,CH
SET_CURSOR:                             ; to character BL
        XOR     BH,BH
        XOR     SI,SI
        XOR     DH,DH
        MOV     DL,BYTE PTR [LINE_ORG]
SC_LOOP:
        CMP     SI,BX
        JAE     SC_SET
        PUSH    BX
        MOV     AL,[WORK_LINE+SI]
        CALL    CHAR_WIDTH
        ADD     DX,BX
        POP     BX
        INC     SI
        JMP     SC_LOOP
SC_SET:
        PUSH    DX
        CALL    ROW_COLUMN
        MOV     AH,02h
        MOV     BH,[PAGE_NO]
        INT     10h
        POP     DX
        RET
SHOW            ENDP

; DX = columns from column 0 of the first row -> row and column on the screen
ROW_COLUMN      PROC    NEAR
        MOV     AX,DX
        DIV     [COLUMNS]
        MOV     DL,AH
        MOV     DH,AL
        ADD     DH,BYTE PTR [LINE_ORG+1]
        RET
ROW_COLUMN      ENDP

; BX = columns that AL takes at column DX: two as ^X, but one for Ctrl+T and
; Ctrl+U
CHAR_WIDTH      PROC    NEAR
        MOV     BX,1
        CMP     AL,20h
        JAE     CW_RET
        CMP     AL,14h
        JE      CW_RET
        CMP     AL,15h
        JE      CW_RET
        INC     BX
        CMP     AL,9
        JNE     CW_RET
        MOV     BL,DL
        AND     BL,7
        SUB     BL,8
        NEG     BL
CW_RET:
        RET
CHAR_WIDTH      ENDP

; ---------------------------------------------------------------------------
; History Ring/List Helpers (entries stored back-to-back as ASCIIZ strings)
; ---------------------------------------------------------------------------
; In: SI = byte offset in the history (> 0) -> Out: SI = start of previous entry
PREV_HIST_ENTRY PROC    NEAR
        OR      SI,SI
        JZ      PHE_RET
        DEC     SI                      ; step onto terminating NUL of prev entry
PHE_LP:
        OR      SI,SI
        JZ      PHE_RET
        MOV     BX,[HIST_OFS]
        CMP     BYTE PTR [BX+SI-1],0
        JE      PHE_RET
        DEC     SI
        JMP     PHE_LP
PHE_RET:
        RET
PREV_HIST_ENTRY ENDP

; In: SI = byte offset in the history -> Out: SI = start of next entry (<= HIST_USED)
NEXT_HIST_ENTRY PROC    NEAR
        MOV     BX,[HIST_OFS]
NHE_LP:
        CMP     SI,[HIST_USED]
        JAE     NHE_RET
        CMP     BYTE PTR [BX+SI],0
        JE      NHE_PAST_NUL
        INC     SI
        JMP     NHE_LP
NHE_PAST_NUL:
        INC     SI
NHE_RET:
        RET
NEXT_HIST_ENTRY ENDP

APPEND_HISTORY  PROC    NEAR
        ; Compute needed bytes = CL + 1
        XOR     AH,AH
        MOV     AL,CL
        INC     AX                      ; AX = entry_bytes (with NUL)
        CMP     AX,[HIST_CAP]
        JBE     AH_CAP_OK
        RET
AH_CAP_OK:

AH_ENSURE_ROOM:
        MOV     BX,[HIST_USED]
        ADD     BX,AX
        CMP     BX,[HIST_CAP]
        JBE     AH_COPY_IN
        ; Drop oldest entry at offset 0 and compact remaining bytes down
        XOR     SI,SI
        CALL    NEXT_HIST_ENTRY         ; SI = length of oldest entry
        OR      SI,SI
        JZ      AH_RESET_ALL
        PUSH    AX
        PUSH    CX
        PUSH    ES
        PUSH    CS
        POP     ES
        MOV     CX,[HIST_USED]
        SUB     CX,SI
        MOV     [HIST_USED],CX
        MOV     DI,[HIST_OFS]
        ADD     SI,DI
        JCXZ    AH_COMP_DONE
        REP     MOVSB
AH_COMP_DONE:
        POP     ES
        POP     CX
        POP     AX
        JMP     AH_ENSURE_ROOM

AH_RESET_ALL:
        MOV     WORD PTR [HIST_USED],0

AH_COPY_IN:
        PUSH    CX
        MOV     DI,[HIST_OFS]
        ADD     DI,[HIST_USED]
        ADD     [HIST_USED],AX
        CALL    COPY_LINE               ; with the trailing NUL
        POP     CX
        MOV     AX,[HIST_USED]
        MOV     [HIST_IDX],AX
        RET
APPEND_HISTORY  ENDP

CON_PRINT_UINT  PROC    NEAR
        PUSH    BX
        PUSH    CX
        PUSH    DX
        XOR     CX,CX
        MOV     BX,10
CPU_DIV:
        XOR     DX,DX
        DIV     BX
        PUSH    DX
        INC     CX
        OR      AX,AX
        JNZ     CPU_DIV
CPU_OUT:
        POP     AX
        ADD     AL,'0'
        CALL    CON_PUTC
        LOOP    CPU_OUT
        POP     DX
        POP     CX
        POP     BX
        RET
CON_PRINT_UINT  ENDP

TO_UPPER_AL     PROC    NEAR
        CMP     AL,'a'
        JB      TUA_RET
        CMP     AL,'z'
        JA      TUA_RET
        SUB     AL,20h
TUA_RET:
        RET
TO_UPPER_AL     ENDP

; ---------------------------------------------------------------------------
; Macros (stored at MAC_OFS as UPPER_NAME,0,BODY,0; the installer lets
; only the $ codes into a body that are read here)
; ---------------------------------------------------------------------------

; The next command of PEND_LINE to WORK_LINE, CL = its length. CF = 1 if it is
; a macro, whose body and arguments are then ready for EXPAND_COMMAND. After
; the line's first command that is none, MS-DOS 5 looks for no more macros.
TAKE_COMMAND    PROC    NEAR
        MOV     SI,[LINE_PTR]
        XOR     BX,BX
TC_LOOP:
        LODSB
        CMP     AL,14h                  ; Ctrl+T
        JE      TC_END
        MOV     [WORK_LINE+BX],AL
        INC     BX
        OR      AL,AL
        JNZ     TC_LOOP
        DEC     BX
TC_LAST:
        XOR     SI,SI
        JMP     SHORT TC_REST
TC_END:
        CMP     BYTE PTR [SI],0         ; nothing follows the Ctrl+T
        JE      TC_LAST
TC_REST:
        MOV     [LINE_PTR],SI
        MOV     BYTE PTR [WORK_LINE+BX],0
        MOV     CL,BL

        ; Search the name; a blank before a command keeps it from the macros.
        CMP     [NO_MACROS],0
        JNE     TC_NONE
        MOV     DI,[MAC_OFS]
        MOV     DX,DI
        ADD     DX,[MAC_USED]
TC_MACRO:
        CMP     DI,DX
        JAE     TC_NONE
        MOV     SI,OFFSET WORK_LINE
TC_NAME:
        LODSB
        CALL    TO_UPPER_AL
        CMP     AL,[DI]
        JNE     TC_DIFFER
        INC     DI
        OR      AL,AL
        JNZ     TC_NAME
        DEC     SI
        JMP     SHORT TC_FOUND
TC_DIFFER:
        CMP     BYTE PTR [DI],0
        JNE     TC_SKIP
        INC     DI
        CMP     AL,' '
        JE      TC_FOUND
        CMP     AL,9
        JE      TC_FOUND
        DEC     DI
TC_SKIP:
        CALL    SKIP_STRING             ; the name's rest
        CALL    SKIP_STRING             ; the body
        JMP     TC_MACRO
TC_NONE:
        MOV     [NO_MACROS],1
        CLC
        RET

TC_FOUND:
        PUSH    ES
        PUSH    CS
        POP     ES
        PUSH    DI
        CALL    SKIP_BLANKS
        MOV     DI,OFFSET MAC_ARGS
        CALL    COPY_STRING
        POP     SI
        MOV     DI,OFFSET MAC_BODY
        MOV     [BODY_PTR],DI
        CALL    COPY_STRING
        POP     ES
        STC
        RET
TAKE_COMMAND    ENDP

SKIP_STRING     PROC    NEAR
        INC     DI
        CMP     BYTE PTR [DI-1],0
        JNE     SKIP_STRING
        RET
SKIP_STRING     ENDP

COPY_STRING     PROC    NEAR
        LODSB
        STOSB
        OR      AL,AL
        JNZ     COPY_STRING
        RET
COPY_STRING     ENDP

SKIP_BLANKS     PROC    NEAR
        LODSB
        CMP     AL,' '
        JE      SKIP_BLANKS
        CMP     AL,9
        JE      SKIP_BLANKS
        DEC     SI
        RET
SKIP_BLANKS     ENDP

; The macro's next command to WORK_LINE, CL = its length
EXPAND_COMMAND  PROC    NEAR
        XOR     CL,CL
        MOV     SI,[BODY_PTR]
EC_LOOP:
        LODSB
        OR      AL,AL
        JZ      EC_LAST
        CMP     AL,'$'
        JNE     EC_PUT
        LODSB
        CMP     AL,'t'
        JE      EC_DONE
        MOV     AH,'>'
        CMP     AL,'g'
        JE      EC_CODE
        MOV     AH,'<'
        CMP     AL,'l'
        JE      EC_CODE
        MOV     AH,'|'
        CMP     AL,'b'
        JE      EC_CODE
        CMP     AL,'$'
        JE      EC_PUT
        CALL    PUT_ARGUMENT
        JMP     EC_LOOP
EC_CODE:
        MOV     AL,AH
EC_PUT:
        CALL    PUT_CHAR
        JMP     EC_LOOP
EC_LAST:
        XOR     SI,SI
EC_DONE:
        MOV     [BODY_PTR],SI
        RET
EXPAND_COMMAND  ENDP

PUT_CHAR        PROC    NEAR
        CMP     CL,[MAX_LEN]
        JAE     PC_FULL
        XOR     BH,BH
        MOV     BL,CL
        MOV     [WORK_LINE+BX],AL
        INC     CL
PC_FULL:
        RET
PUT_CHAR        ENDP

; AL = '*' for all arguments, or the digit of one
PUT_ARGUMENT    PROC    NEAR
        PUSH    SI
        MOV     SI,OFFSET MAC_ARGS
        MOV     AH,AL
PA_WORD:
        CMP     AH,'*'
        JE      PA_COPY
        CALL    SKIP_BLANKS
        DEC     AH
        CMP     AH,'0'
        JE      PA_COPY
PA_SKIP:
        LODSB
        OR      AL,AL
        JZ      PA_DONE
        CMP     AL,' '
        JE      PA_WORD
        CMP     AL,9
        JE      PA_WORD
        JMP     PA_SKIP
PA_COPY:
        LODSB
        OR      AL,AL
        JZ      PA_DONE
        CMP     AH,'*'
        JE      PA_PUT
        CMP     AL,' '
        JE      PA_DONE
        CMP     AL,9
        JE      PA_DONE
PA_PUT:
        CALL    PUT_CHAR
        JMP     PA_COPY
PA_DONE:
        POP     SI
        RET
PUT_ARGUMENT    ENDP

        EVEN
RES_POOL        LABEL   BYTE
        DB      1024 DUP (0)            ; default 512B history + 512B macro pool

; ===========================================================================
; TRANSIENT CLI / INSTALLER CODE
; ===========================================================================

INIT_MAIN:
        CLD
        PUSH    CS
        POP     DS
        PUSH    CS
        POP     ES
        ASSUME  DS:CODE, ES:CODE

        ; Copy PSP command tail (80h) into CMD_TAIL before anything touches memory
        MOV     SI,0080h
        MOV     CL,[SI]
        XOR     CH,CH
        INC     SI
        MOV     DI,OFFSET CMD_TAIL
        REP     MOVSB
        XOR     AL,AL
        STOSB

        ; Parse switches & macro definition in CMD_TAIL
        CALL    PARSE_CLI
        CMP     BYTE PTR [SW_HELP],0
        JE      CLI_NO_HELP
        MOV     DX,OFFSET MSG_HELP
        MOV     AH,09h
        INT     21h
        MOV     AX,4C00h
        INT     21h

CLI_NO_HELP:
        CMP     BYTE PTR [SW_BAD],0
        JE      CLI_SW_OK
        MOV     DX,OFFSET MSG_BAD_DEF
CLI_ERROR:
        MOV     AH,09h
        INT     21h
        MOV     AX,4C01h
        INT     21h

CLI_SW_OK:
        ; Check if CK-DOS DOSKEY is already resident via INT 2Fh AX=4800h
        XOR     BX,BX
        MOV     ES,BX
        CMP     BYTE PTR [SW_REINSTALL],0
        JNE     CLI_NEED_INSTALL

        MOV     AX,4800h
        INT     2Fh
        CMP     AL,0FFh
        JNE     CLI_NEED_INSTALL
        CMP     WORD PTR ES:[RES_SIG],4B44h
        JE      CLI_HAVE_RESIDENT

CLI_NEED_INSTALL:
        MOV     BYTE PTR [DO_STAY_RES],1
        PUSH    CS
        POP     ES                      ; target our own segment prior to TSR!

CLI_HAVE_RESIDENT:
        ; ES = resident DOSKEY segment (either existing TSR or CS when installing)
        MOV     AX,[REQ_BUFSIZE]
        CMP     BYTE PTR [DO_STAY_RES],0
        JNE     CLI_NEW_BUFFERS
        MOV     DX,OFFSET MSG_BUFSIZE
        OR      AX,AX
        JNZ     CLI_ERROR
        JMP     SHORT CLI_APPLY_MODES
CLI_NEW_BUFFERS:
        OR      AX,AX
        JNZ     CLI_BUFFERS
        MOV     AX,512
CLI_BUFFERS:
        MOV     [HIST_CAP],AX
        MOV     [MAC_CAP],AX
        ADD     AX,OFFSET RES_POOL
        MOV     [HIST_OFS],AX
        MOV     AX,3000h                ; MS-DOS 6.2 says no word about it
        INT     21h
        XCHG    AL,AH
        CMP     AX,0614h
        JAE     CLI_APPLY_MODES
        MOV     DX,OFFSET MSG_INSTALLED
        MOV     AH,09h
        INT     21h

CLI_APPLY_MODES:
        CMP     BYTE PTR [SW_SET_INS],0
        JE      CLI_CHK_MACRO
        MOV     AL,[SW_INS_VAL]
        MOV     ES:[DEF_INSERT],AL

CLI_CHK_MACRO:
        CMP     WORD PTR [MAC_DEF_PTR],0
        JE      CLI_CHK_LISTS
        CALL    APPLY_MACRO_DEF         ; DX = error message
        JNC     CLI_CHK_LISTS
        CMP     BYTE PTR [DO_STAY_RES],0
        JNE     CLI_MACRO_ERROR
        JMP     CLI_ERROR
CLI_MACRO_ERROR:
        MOV     AH,09h                  ; DOSKEY stays although the macro is wrong
        INT     21h

CLI_CHK_LISTS:
        CMP     BYTE PTR [SW_HISTORY],0
        JE      CLI_CHK_MACLIST
        CALL    DUMP_RESIDENT_HIST
CLI_CHK_MACLIST:
        CMP     BYTE PTR [SW_MACROS],0
        JE      CLI_FINISH
        CALL    DUMP_RESIDENT_MACS

CLI_FINISH:
        CMP     BYTE PTR [DO_STAY_RES],0
        JNE     INSTALL_TSR_NOW
        MOV     AX,4C00h
        INT     21h

INSTALL_TSR_NOW:
        ; Free environment block (PSP:002Ch) so zero conventional/UMB leak occurs
        MOV     AX,DS:[002Ch]
        OR      AX,AX
        JZ      TSR_HOOK_VECS
        PUSH    ES
        MOV     ES,AX
        MOV     AH,49h
        INT     21h
        POP     ES
        MOV     WORD PTR DS:[002Ch],0

TSR_HOOK_VECS:
        ; Save and hook INT 2Fh
        MOV     AX,352Fh
        INT     21h
        MOV     WORD PTR [OLD_INT2F],BX
        MOV     WORD PTR [OLD_INT2F+2],ES

        MOV     DX,OFFSET NEW_INT2F
        MOV     AX,252Fh
        INT     21h

        ; Resident paragraphs = (HIST_OFS + HIST_CAP + 15) >> 4
        MOV     DX,[HIST_OFS]
        ADD     DX,[HIST_CAP]
        ADD     DX,15
        MOV     CL,4
        SHR     DX,CL
        MOV     AX,3100h
        INT     21h

; ---------------------------------------------------------------------------
; APPLY_MACRO_DEF: ES = resident segment, [MAC_DEF_PTR] -> "NAME=[BODY]";
; blanks round the = do not count. CF = 1: an error, DX -> its message
; ---------------------------------------------------------------------------
APPLY_MACRO_DEF PROC    NEAR
        MOV     SI,[MAC_DEF_PTR]
        MOV     DI,SI                   ; the name stays here, in upper case
AMD_NAME:
        LODSB
        CMP     AL,' '
        JE      AMD_NAME_END
        CMP     AL,9
        JE      AMD_NAME_END
        CMP     AL,'='
        JE      AMD_EQUALS
        OR      AL,AL
        JZ      AMD_INVALID
        CALL    TO_UPPER_AL
        MOV     [DI],AL
        INC     DI
        JMP     AMD_NAME
AMD_NAME_END:
        CALL    SKIP_BLANKS
        LODSB
        CMP     AL,'='
        JE      AMD_EQUALS
AMD_INVALID:
        MOV     DX,OFFSET MSG_BAD_DEF
        STC
        RET
AMD_EQUALS:
        MOV     BYTE PTR [DI],0
        CMP     DI,[MAC_DEF_PTR]
        JNE     AMD_BODY
        CLC                             ; no name: nothing to do
        RET

        ; The body, with the $ codes in the form that the resident part reads:
        ; other $ pairs and a last $ are not in it.
AMD_BODY:
        CALL    SKIP_BLANKS
        MOV     DI,SI
        MOV     [MAC_BODY_PTR],SI
AMD_BODY_CHAR:
        LODSB
        CMP     AL,'$'
        JNE     AMD_BODY_PUT
        LODSB
        OR      AL,AL
        JZ      AMD_BODY_PUT
        PUSH    ES
        PUSH    DI
        PUSH    CS
        POP     ES
        MOV     DI,OFFSET MACRO_CODES
        MOV     CX,MACRO_CODES_LEN
        REPNE   SCASB
        POP     DI
        POP     ES
        JNE     AMD_BODY_CHAR
        MOV     BYTE PTR [DI],'$'
        INC     DI
        OR      AL,20h                  ; T G L B in small letters; the digits,
                                        ; $ and * have this bit
AMD_BODY_PUT:
        MOV     [DI],AL
        INC     DI
        OR      AL,AL
        JNZ     AMD_BODY_CHAR

        ; First remove the macro of this name in ES:[MAC_OFS..+MAC_USED]
        MOV     DI,ES:[MAC_OFS]
        MOV     BX,DI
        ADD     BX,ES:[MAC_USED]
AMD_FIND_LP:
        CMP     DI,BX
        JAE     AMD_ADD_NEW
        PUSH    DI
        MOV     SI,[MAC_DEF_PTR]
AMD_CMP_LP:
        MOV     AL,[SI]
        CMP     AL,ES:[DI]
        JNE     AMD_SKIP_ENT
        INC     SI
        INC     DI
        OR      AL,AL
        JNZ     AMD_CMP_LP
        ; Found matching macro starting at [SP]! Advance DI past body+NUL and compact.
AMD_SK_BODY:
        CMP     BYTE PTR ES:[DI],0
        JE      AMD_DO_DEL
        INC     DI
        JMP     AMD_SK_BODY
AMD_DO_DEL:
        INC     DI                      ; DI = next entry
        POP     AX                      ; AX = start of deleted entry
        MOV     CX,BX
        SUB     CX,DI                   ; trailing bytes to shift down
        MOV     DX,DI
        SUB     DX,AX                   ; deleted byte count
        SUB     ES:[MAC_USED],DX
        PUSH    DS
        PUSH    ES
        POP     DS
        MOV     SI,DI
        MOV     DI,AX
        JCXZ    AMD_DEL_DONE
        REP     MOVSB
AMD_DEL_DONE:
        POP     DS
        JMP     AMD_ADD_NEW

AMD_SKIP_ENT:
        POP     DI
AMD_SK1:
        CMP     BYTE PTR ES:[DI],0
        JE      AMD_SK2S
        INC     DI
        JMP     AMD_SK1
AMD_SK2S:
        INC     DI
AMD_SK2:
        CMP     BYTE PTR ES:[DI],0
        JE      AMD_SK_END
        INC     DI
        JMP     AMD_SK2
AMD_SK_END:
        INC     DI
        JMP     AMD_FIND_LP

AMD_ADD_NEW:
        ; If body is empty, deletion only -> done!
        MOV     SI,[MAC_BODY_PTR]
        CMP     BYTE PTR [SI],0
        JE      AMD_DONE

        ; Measure name_len+1 + body_len+1
        MOV     SI,[MAC_DEF_PTR]
        XOR     CX,CX
AMD_NL:
        INC     CX
        LODSB
        OR      AL,AL
        JNZ     AMD_NL
        MOV     SI,[MAC_BODY_PTR]
AMD_BL:
        INC     CX
        LODSB
        OR      AL,AL
        JNZ     AMD_BL

        MOV     AX,ES:[MAC_USED]
        ADD     AX,CX
        CMP     AX,ES:[MAC_CAP]
        JA      AMD_FULL

        MOV     DI,ES:[MAC_OFS]
        ADD     DI,ES:[MAC_USED]
        ADD     ES:[MAC_USED],CX
        MOV     SI,[MAC_DEF_PTR]
AMD_CP_N:
        LODSB
        STOSB
        OR      AL,AL
        JNZ     AMD_CP_N
        MOV     SI,[MAC_BODY_PTR]
AMD_CP_B:
        LODSB
        STOSB
        OR      AL,AL
        JNZ     AMD_CP_B
        JMP     AMD_DONE

AMD_FULL:
        MOV     DX,OFFSET MSG_MAC_FULL
        STC
        RET
AMD_DONE:
        CLC
        RET
APPLY_MACRO_DEF ENDP

; ---------------------------------------------------------------------------
; /HISTORY and /MACROS Dump Helpers (writes to stdout handle 1); an empty
; list is an empty line, as MS-DOS 5's.
; ---------------------------------------------------------------------------
DUMP_RESIDENT_HIST PROC NEAR
        MOV     SI,ES:[HIST_OFS]
        MOV     BX,ES:[HIST_USED]
        XOR     AH,AH
        JMP     SHORT DUMP_LIST
DUMP_RESIDENT_HIST ENDP

DUMP_RESIDENT_MACS PROC NEAR
        MOV     SI,ES:[MAC_OFS]
        MOV     BX,ES:[MAC_USED]
        MOV     AH,'='                  ; between name and body
DUMP_LIST:
        ADD     BX,SI                   ; end of the list
        CMP     SI,BX
        JAE     DL_CRLF
DL_ENTRY:
        MOV     DH,AH
DL_CHAR:
        MOV     AL,ES:[SI]
        INC     SI
        OR      AL,AL
        JNZ     DL_OUT
        XCHG    AL,DH
        CMP     AL,'='
        JNE     DL_CRLF
DL_OUT:
        CALL    STDOUT_CHAR
        JMP     DL_CHAR
DL_CRLF:
        MOV     AL,0Dh
        CALL    STDOUT_CHAR
        MOV     AL,0Ah
        CALL    STDOUT_CHAR
        CMP     SI,BX
        JB      DL_ENTRY
        RET
DUMP_RESIDENT_MACS ENDP

STDOUT_CHAR     PROC    NEAR
        PUSH    AX
        PUSH    BX
        PUSH    CX
        PUSH    DX
        MOV     [ONE_CHAR],AL
        MOV     BX,1
        MOV     CX,1
        MOV     DX,OFFSET ONE_CHAR
        MOV     AH,40h
        INT     21h
        POP     DX
        POP     CX
        POP     BX
        POP     AX
        RET
STDOUT_CHAR     ENDP

; ---------------------------------------------------------------------------
; PARSE_CLI: parses switches and optional macro definition in CMD_TAIL
; ---------------------------------------------------------------------------
PARSE_CLI       PROC    NEAR
        MOV     SI,OFFSET CMD_TAIL
PC_LOOP:
        CALL    SKIP_BLANKS
        MOV     AL,[SI]
        OR      AL,AL
        JZ      PC_RET
        CMP     AL,'/'
        JE      PC_SWITCH
        MOV     [MAC_DEF_PTR],SI        ; the rest of the line is a macro
PC_RET:
        RET

PC_SWITCH:
        INC     SI
        CMP     BYTE PTR [SI],'?'
        JNE     PC_WORD
        MOV     BYTE PTR [SW_HELP],1
        RET
PC_WORD:
        MOV     DI,OFFSET SWITCH_WORDS
PC_NEXT_WORD:
        MOV     DX,SI
PC_CMP:
        MOV     AL,[SI]
        CMP     BYTE PTR [DI],0
        JE      PC_WORD_END
        CALL    TO_UPPER_AL
        CMP     AL,[DI]
        JNE     PC_OTHER
        INC     SI
        INC     DI
        JMP     PC_CMP
PC_WORD_END:
        CMP     BYTE PTR [SI-1],'='     ; a value follows
        JE      PC_FOUND
        CMP     AL,'/'
        JE      PC_FOUND
        CMP     AL,' '                  ; a blank, a tab or the end
        JBE     PC_FOUND
PC_OTHER:
        MOV     SI,DX
        CALL    SKIP_STRING
        ADD     DI,2
        CMP     DI,OFFSET SWITCH_WORDS_END
        JB      PC_NEXT_WORD
        MOV     BYTE PTR [SW_BAD],1
        RET
PC_FOUND:
        CALL    WORD PTR [DI+1]
        JMP     PC_LOOP
PARSE_CLI       ENDP

SWITCH_WORDS    DB      'REINSTALL',0
                DW      PS_REINSTALL
                DB      'BUFSIZE=',0
                DW      PS_BUFSIZE
                DB      'MACROS',0
                DW      PS_MACROS
                DB      'M',0
                DW      PS_MACROS
                DB      'HISTORY',0
                DW      PS_HISTORY
                DB      'H',0
                DW      PS_HISTORY
                DB      'INSERT',0
                DW      PS_INSERT
                DB      'OVERSTRIKE',0
                DW      PS_OVERSTRIKE
SWITCH_WORDS_END LABEL  BYTE

PS_REINSTALL:
        MOV     BYTE PTR [SW_REINSTALL],1
        RET
PS_MACROS:
        MOV     BYTE PTR [SW_MACROS],1
        RET
PS_HISTORY:
        MOV     BYTE PTR [SW_HISTORY],1
        RET
PS_INSERT:
        MOV     BYTE PTR [SW_INS_VAL],1
        MOV     BYTE PTR [SW_SET_INS],1
        RET
PS_OVERSTRIKE:
        MOV     BYTE PTR [SW_INS_VAL],0
        MOV     BYTE PTR [SW_SET_INS],1
        RET
PS_BUFSIZE:
        CALL    READ_UINT
        CMP     AX,256
        JAE     PB_MIN
        MOV     AX,256
PB_MIN:
        CMP     AX,4096
        JBE     PB_MAX
        MOV     AX,4096
PB_MAX:
        MOV     [REQ_BUFSIZE],AX
        RET

; ---------------------------------------------------------------------------
; Transient Messages & Variables
; ---------------------------------------------------------------------------
MSG_INSTALLED   DB      'DOSKey installed.',13,10,'$'
MSG_BAD_DEF     DB      'Invalid macro definition.',13,10,'$'
MSG_BUFSIZE     DB      7,'Cannot change BUFSIZE.',13,10,'$'
MSG_MAC_FULL    DB      'Out of macro space. DOSKEY /REINSTALL /BUFSIZE=size gives more.',13,10,'$'
MACRO_CODES     DB      'TtGgLlBb$*123456789'
MACRO_CODES_LEN EQU     $ - MACRO_CODES
MSG_HELP        DB      'Edits command lines, recalls CK-DOS commands, and creates macros.',13,10,13,10
                DB      'DOSKEY [/REINSTALL] [/BUFSIZE=size] [/MACROS] [/HISTORY]',13,10
                DB      '       [/INSERT | /OVERSTRIKE] [macroname=[text]]',13,10,13,10
                DB      '  /REINSTALL    Installs a new copy of DOSKey.',13,10
                DB      '  /BUFSIZE=size Sets size of command history and macro buffer.',13,10
                DB      '  /MACROS       Displays all DOSKey macros.',13,10
                DB      '  /HISTORY      Displays all commands stored in memory.',13,10
                DB      '  /INSERT       Inserts new characters into line when typing.',13,10
                DB      '  /OVERSTRIKE   Overwrites characters on line when typing.',13,10
                DB      '  macroname     Specifies a name for a macro you create.',13,10
                DB      '  text          Specifies commands you want to record.',13,10,'$'

SW_HELP         DB      0
SW_BAD          DB      0
SW_REINSTALL    DB      0
SW_MACROS       DB      0
SW_HISTORY      DB      0
SW_SET_INS      DB      0
SW_INS_VAL      DB      1
DO_STAY_RES     DB      0
ONE_CHAR        DB      0

REQ_BUFSIZE     DW      0               ; 0 = no /BUFSIZE
MAC_DEF_PTR     DW      0
MAC_BODY_PTR    DW      0

CMD_TAIL        DB      132 DUP (0)

HOST_RESP_BUF   LABEL   BYTE

CODE    ENDS
        END     START
