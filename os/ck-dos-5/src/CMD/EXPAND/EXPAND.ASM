; Copyright (c) 2026 C. Klukas. All rights reserved.
; SPDX-License-Identifier: MIT
;
; EXPAND.EXE — Clean-room CK-DOS 5.0 SZDD and KWAJ file decompressor.
;
; Supports:
;   - SZDD signature (53 5A 44 44 88 F0 27 33, mode 41h LZSS, 4-byte length)
;   - KWAJ signature (4B 57 41 4A 88 F0 27 D1, method 3, LZ with Huffman codes,
;     with or without the length), the format of the disks of MS-DOS 6
;   - Pass-through copy for uncompressed files (with status diagnostic)
;   - Packed DOS file date/time preservation (INT 21h AX=5700h / 5701h)
;   - Canonicalized self-overwrite protection (INT 21h AH=60h)
;   - Partial-output cleanup on write / disk-full failure
;   - Single file (EXPAND src dest), multiple files to directory, and /?

.8086

CODE    SEGMENT PARA PUBLIC 'CODE'
        ASSUME  CS:CODE, DS:CODE, ES:CODE

START:
        CLD
        MOV     AX,CODE
        MOV     ES,AX
        ; Copy command tail from PSP (DS:80h) into CS:CMD_BUF
        MOV     SI,0080h
        MOV     CL,[SI]
        XOR     CH,CH
        INC     SI
        MOV     DI,OFFSET CMD_BUF
        REP     MOVSB
        XOR     AL,AL
        STOSB

        PUSH    CS
        POP     DS

        CALL    PARSE_ARGS
        CMP     BYTE PTR [OPT_HELP],0
        JE      CHK_ARGC

SHOW_HELP_ERR:
        MOV     SI,OFFSET MSG_HELP
        CALL    WRITE_STDOUT_Z
        MOV     AX,4C01h
        INT     21h

CHK_ARGC:
        CMP     WORD PTR [ARG_COUNT],0
        JE      SHOW_HELP_ERR
        CMP     WORD PTR [ARG_COUNT],1
        JA      ARGS_TWO_OR_MORE

        ; Single argument: if not an existing directory, report missing dest dir
        MOV     SI,[ARG_PTRS]
        CALL    CHECK_IS_DIR
        OR      AL,AL
        JNZ     SHOW_HELP_ERR
        MOV     SI,OFFSET MSG_NODIR_PFX
        CALL    WRITE_STDOUT_Z
        MOV     SI,[ARG_PTRS]
        CALL    WRITE_STDOUT_Z
        CALL    WRITE_CRLF
        MOV     AX,4C01h
        INT     21h

ARGS_TWO_OR_MORE:
        ; Last argument is destination (file or directory)
        MOV     BX,[ARG_COUNT]
        DEC     BX
        MOV     [SRC_LIMIT],BX
        SHL     BX,1
        MOV     SI,[ARG_PTRS+BX]
        MOV     [DEST_ARG],SI
        CALL    CHECK_IS_DIR
        MOV     [DEST_IS_DIR],AL

        CMP     WORD PTR [SRC_LIMIT],1
        JBE     START_EXPAND_LOOP
        CMP     BYTE PTR [DEST_IS_DIR],0
        JNE     START_EXPAND_LOOP
        MOV     SI,OFFSET MSG_NODIR_PFX
        CALL    WRITE_STDOUT_Z
        MOV     SI,[DEST_ARG]
        CALL    WRITE_STDOUT_Z
        CALL    WRITE_CRLF
        MOV     AX,4C01h
        INT     21h

START_EXPAND_LOOP:
        MOV     WORD PTR [CUR_IDX],0
EXPAND_NEXT_SRC:
        MOV     BX,[CUR_IDX]
        CMP     BX,[SRC_LIMIT]
        JAE     ALL_DONE_OK
        SHL     BX,1
        MOV     SI,[ARG_PTRS+BX]
        MOV     [CUR_SRC],SI
        CALL    EXPAND_ONE_FILE
        JC      EXIT_ERR
        INC     WORD PTR [CUR_IDX]
        JMP     SHORT EXPAND_NEXT_SRC

ALL_DONE_OK:
        MOV     AX,4C00h
        INT     21h

EXIT_ERR:
        MOV     AX,4C01h
        INT     21h

; ---------------------------------------------------------------------------
; EXPAND_ONE_FILE: expands [CUR_SRC] to [DEST_ARG] (or dir + original basename)
; ---------------------------------------------------------------------------
EXPAND_ONE_FILE PROC    NEAR
        MOV     WORD PTR [IN_HANDLE],0FFFFh
        MOV     WORD PTR [OUT_HANDLE],0FFFFh
        MOV     BYTE PTR [HAS_SRC_TS],0

        ; Reject wildcards explicitly (DOS 5 EXPAND does not expand wildcards)
        MOV     SI,[CUR_SRC]
        CALL    HAS_WILDCARD
        JC      EOF_OPEN_FAIL

        MOV     DX,[CUR_SRC]
        MOV     AX,3D00h                ; open read-only
        INT     21h
        JNC     EOF_OPEN_OK

EOF_OPEN_FAIL:
        MOV     SI,OFFSET MSG_OPEN_IN
        CALL    WRITE_STDOUT_Z
        MOV     SI,[CUR_SRC]
        CALL    WRITE_STDOUT_Z
        CALL    WRITE_CRLF
        STC
        RET

EOF_OPEN_OK:
        MOV     [IN_HANDLE],AX
        MOV     BX,AX
        MOV     AX,5700h                ; get file's last-written time & date
        INT     21h
        JC      EOF_NO_TS
        MOV     [SRC_TIME],CX
        MOV     [SRC_DATE],DX
        MOV     BYTE PTR [HAS_SRC_TS],1
EOF_NO_TS:
        CALL    BUILD_DEST_PATH

        ; Prevent truncating source file onto itself before AH=3Ch create
        CALL    CHECK_SAME_FILE
        JNC     EOF_NOT_SAME
        CALL    CLOSE_HANDLES
        MOV     SI,OFFSET MSG_SELF_COPY
        CALL    WRITE_STDOUT_Z
        MOV     SI,[CUR_SRC]
        CALL    WRITE_STDOUT_Z
        CALL    WRITE_CRLF
        STC
        RET

EOF_NOT_SAME:
        MOV     WORD PTR [IN_POS],0
        MOV     WORD PTR [IN_LEN],0
        MOV     BYTE PTR [IN_EOF],0
        MOV     WORD PTR [OUT_POS],0

        ; Read first 18 bytes (or file length if < 18) to inspect the header
        MOV     DI,OFFSET HDR_BUF
        MOV     CX,18
        XOR     BX,BX
EOF_HDR_LP:
        CALL    GET_BYTE
        JC      EOF_HDR_DONE
        MOV     [DI],AL
        INC     DI
        INC     BX
        LOOP    EOF_HDR_LP
EOF_HDR_DONE:
        MOV     [HDR_READ],BX

        ; Rewind input file to 0 so format handler reads cleanly
        MOV     BX,[IN_HANDLE]
        XOR     CX,CX
        XOR     DX,DX
        MOV     AX,4200h
        INT     21h
        MOV     WORD PTR [IN_POS],0
        MOV     WORD PTR [IN_LEN],0
        MOV     BYTE PTR [IN_EOF],0

        CMP     WORD PTR [HDR_READ],14
        JB      EOF_RAW_COPY
        MOV     SI,OFFSET HDR_BUF
        MOV     DI,OFFSET SIG_SZDD
        MOV     CX,SIG_SZDD_LEN
        REPE    CMPSB
        JE      HANDLE_SZDD
        MOV     SI,OFFSET HDR_BUF
        MOV     DI,OFFSET SIG_KWAJ
        MOV     CX,SIG_KWAJ_LEN
        REPE    CMPSB
        JNE     EOF_RAW_COPY
        JMP     HANDLE_KWAJ

; --- Uncompressed pass-through copy ---
EOF_RAW_COPY:
        CALL    OPEN_DEST_FILE
        JNC     RAW_ANNOUNCE
        JMP     EOF_OPEN_OUT_FAIL
RAW_ANNOUNCE:
        MOV     SI,OFFSET MSG_ALREADY_1
        CALL    WRITE_STDOUT_Z
        MOV     SI,[CUR_SRC]
        CALL    WRITE_STDOUT_Z
        MOV     SI,OFFSET MSG_ALREADY_2
        CALL    WRITE_STDOUT_Z
RAW_LP:
        CALL    GET_BYTE
        JC      EOF_FINISH_OK
        CALL    PUT_BYTE
        JNC     RAW_LP
        JMP     SHORT EOF_WRITE_ERR

; --- SZDD Mode 41h Decompressor ---
HANDLE_SZDD:
        MOV     AX,WORD PTR [HDR_BUF+10]
        MOV     [REM_OUT_LO],AX
        MOV     AX,WORD PTR [HDR_BUF+12]
        MOV     [REM_OUT_HI],AX
        CALL    OPEN_DEST_FILE
        JC      EOF_OPEN_OUT_FAIL
        MOV     CX,14
        CALL    SKIP_HEADER
        CALL    DECOMPRESS_LZSS
        JC      EOF_WRITE_ERR

EOF_FINISH_OK:
        CALL    FLUSH_OUT
        JC      EOF_WRITE_ERR
        CMP     BYTE PTR [HAS_SRC_TS],0
        JE      EOF_CLOSE_OK
        MOV     BX,[OUT_HANDLE]
        MOV     CX,[SRC_TIME]
        MOV     DX,[SRC_DATE]
        MOV     AX,5701h                ; preserve source timestamp
        INT     21h
EOF_CLOSE_OK:
        CALL    CLOSE_HANDLES
        CLC
        RET

EOF_OPEN_OUT_FAIL:
        CALL    CLOSE_HANDLES
        MOV     SI,OFFSET MSG_OPEN_OUT
        CALL    WRITE_STDOUT_Z
        MOV     SI,OFFSET DEST_PATH
        CALL    WRITE_STDOUT_Z
        CALL    WRITE_CRLF
        STC
        RET

EOF_WRITE_ERR:
        CALL    DELETE_OUTPUT
        MOV     SI,OFFSET MSG_DISK_FULL
        CALL    WRITE_STDOUT_Z
        MOV     SI,OFFSET DEST_PATH
EOF_NAME_ERR:
        CALL    WRITE_STDOUT_Z
        CALL    WRITE_CRLF
        STC
        RET

; --- KWAJ Decompressor: method 3 ---
HANDLE_KWAJ:
        CMP     WORD PTR [HDR_BUF+8],3
        JNE     EOF_UNKNOWN
        MOV     AX,0FFFFh
        MOV     DX,AX
        TEST    BYTE PTR [HDR_BUF+12],1         ; is there a length?
        JZ      KWAJ_OPEN
        CMP     WORD PTR [HDR_READ],18
        JB      EOF_UNKNOWN
        MOV     AX,WORD PTR [HDR_BUF+14]
        MOV     DX,WORD PTR [HDR_BUF+16]
KWAJ_OPEN:
        MOV     [REM_OUT_LO],AX
        MOV     [REM_OUT_HI],DX
        CALL    OPEN_DEST_FILE
        JC      EOF_OPEN_OUT_FAIL
        MOV     CX,WORD PTR [HDR_BUF+10]        ; where the data starts
        CALL    SKIP_HEADER
        CALL    DECOMPRESS_LZH
        JC      EOF_WRITE_ERR
        JMP     EOF_FINISH_OK

EOF_DAMAGED:
        CALL    DELETE_OUTPUT
        JMP     SHORT EOF_DAMAGED_MSG
EOF_UNKNOWN:
        CALL    CLOSE_HANDLES
EOF_DAMAGED_MSG:
        MOV     SI,OFFSET MSG_DAMAGED
        CALL    WRITE_STDOUT_Z
        MOV     SI,[CUR_SRC]
        JMP     EOF_NAME_ERR
EXPAND_ONE_FILE ENDP

; Reads over the first CX bytes of the input file
SKIP_HEADER     PROC    NEAR
        CALL    GET_BYTE
        LOOP    SKIP_HEADER
        RET
SKIP_HEADER     ENDP

; Closes the files and removes the partial destination file
DELETE_OUTPUT   PROC    NEAR
        CALL    CLOSE_HANDLES
        MOV     DX,OFFSET DEST_PATH
        MOV     AH,41h
        INT     21h
        RET
DELETE_OUTPUT   ENDP

; ---------------------------------------------------------------------------
; DECOMPRESS_LZSS: 4096-byte ring buffer LZSS (SZDD mode 41h)
; ---------------------------------------------------------------------------
DECOMPRESS_LZSS PROC    NEAR
        CALL    CLEAR_RING
        MOV     SI,0FF0h                ; SI = ring write index r (0..4095)

LZ_CTRL_LOOP:
        CALL    CHECK_OUT_REMAINING
        JZ      LZ_DONE
        CALL    GET_BYTE
        JC      LZ_DONE
        MOV     BL,AL                   ; BL = 8 flag bits
        MOV     BH,8

LZ_BIT_LOOP:
        CALL    CHECK_OUT_REMAINING
        JZ      LZ_DONE
        SHR     BL,1
        JNC     LZ_MATCH

        ; Literal byte
        CALL    GET_BYTE
        JC      LZ_DONE
        CALL    RING_PUT
        JC      LZ_ERR
        JMP     SHORT LZ_NEXT_BIT

LZ_MATCH:
        CALL    GET_BYTE
        JC      LZ_DONE
        MOV     DL,AL                   ; b1
        CALL    GET_BYTE
        JC      LZ_DONE
        MOV     DH,AL                   ; b2
        ; pos = b1 | ((b2 & 0F0h) << 4)
        MOV     AH,DH
        MOV     CL,4
        SHR     AH,CL
        MOV     AL,DL
        MOV     DI,AX                   ; DI = match pos (0..4095)
        MOV     CL,DH
        AND     CL,0Fh
        ADD     CL,3
        XOR     CH,CH                   ; CX = match length (3..18)
        CALL    COPY_MATCH
        JC      LZ_ERR

LZ_NEXT_BIT:
        DEC     BH
        JNZ     LZ_BIT_LOOP
        JMP     LZ_CTRL_LOOP

LZ_DONE:
        CLC
        RET
LZ_ERR:
        STC
        RET
DECOMPRESS_LZSS ENDP

; Fills RING_BUF (4096 bytes) with 20h (' ')
CLEAR_RING      PROC    NEAR
        MOV     DI,OFFSET RING_BUF
        MOV     CX,2048
        MOV     AX,2020h
        REP     STOSW
        RET
CLEAR_RING      ENDP

; Copies CX bytes from ring index DI, at most to the end of the output.
; CF=1 on a write error
COPY_MATCH      PROC    NEAR
        CALL    CHECK_OUT_REMAINING     ; (clears CF)
        JZ      CM_RET
        MOV     AL,[RING_BUF+DI]
        INC     DI
        AND     DI,0FFFh
        CALL    RING_PUT
        JC      CM_RET
        LOOP    COPY_MATCH
CM_RET:
        RET
COPY_MATCH      ENDP

; Returns ZF=1 when REM_OUT == 0; else ZF=0
CHECK_OUT_REMAINING PROC NEAR
        MOV     AX,[REM_OUT_LO]
        OR      AX,[REM_OUT_HI]
        RET
CHECK_OUT_REMAINING ENDP

; Writes AL to the output and to ring index SI, which it advances
RING_PUT        PROC    NEAR
        MOV     [RING_BUF+SI],AL
        INC     SI
        AND     SI,0FFFh
        SUB     WORD PTR [REM_OUT_LO],1
        SBB     WORD PTR [REM_OUT_HI],0
        CALL    PUT_BYTE
        RET
RING_PUT        ENDP

; ---------------------------------------------------------------------------
; DECOMPRESS_LZH: 4096-byte ring buffer LZ with Huffman codes (KWAJ method 3)
;
; The data is a bit stream, the highest bit of a byte first.  It starts with
; six 4-bit numbers that tell how the code lengths of the five tables below
; are stored (the sixth is unused), then come the lengths, then the text:
;   length code 0:     a run of 1..32 literal bytes follows
;   length code 1..15: a match of 3..17 bytes; the distance is a code for the
;                      upper six bits and the lower six bits as they are
; After a run of less than 32 literals, which cannot be followed by another
; run, lengths have a table of their own.
; A table is 16 words, the number of codes of each length, and the symbols in
; the order of their codes.
; The data ends with the last byte of the text, filled up with 1 bits.  A text
; that is longer or shorter than the length in the header is damaged; without
; a length it goes on to the end of the data.
; ---------------------------------------------------------------------------
DECOMPRESS_LZH  PROC    NEAR
        MOV     [LZH_SP],SP
        MOV     BYTE PTR [BIT_BUF],80h
        MOV     DI,OFFSET LZH_KINDS
        MOV     CX,6
LH_KIND:
        CALL    GET_NIBBLE
        STOSB
        LOOP    LH_KIND

        XOR     SI,SI
LH_TABLE:
        MOV     DL,[LZH_KINDS+SI]
        PUSH    SI
        SHL     SI,1
        SHL     SI,1
        MOV     BX,[LZH_TABLES+SI]
        MOV     CX,[LZH_TABLES+SI+2]
        CALL    READ_TABLE
        POP     SI
        INC     SI
        CMP     SI,5
        JB      LH_TABLE

        CALL    CLEAR_RING
        XOR     SI,SI                   ; SI = ring write index
LH_NEXT:
        MOV     BX,OFFSET T_LENGTH
LH_ITEM:
        CALL    CHECK_OUT_REMAINING
        JZ      LH_END
        CALL    GET_SYMBOL
        OR      AX,AX
        JNZ     LH_MATCH
        MOV     BX,OFFSET T_RUN
        CALL    GET_SYMBOL
        INC     AX
        MOV     CX,AX
        MOV     DX,AX
LH_LITERAL:
        CALL    CHECK_OUT_REMAINING
        JZ      LH_DAMAGED
        MOV     BX,OFFSET T_LITERAL
        CALL    GET_SYMBOL
        CALL    RING_PUT
        JC      LH_RET
        LOOP    LH_LITERAL
        CMP     DX,32
        JE      LH_NEXT
        MOV     BX,OFFSET T_LENGTH2
        JMP     LH_ITEM
LH_MATCH:
        INC     AX
        INC     AX
        MOV     CX,AX
        MOV     BX,OFFSET T_DISTANCE
        CALL    GET_SYMBOL
        MOV     BP,6
        CALL    GET_BITS
        MOV     DI,SI
        SUB     DI,AX
        AND     DI,0FFFh
        CALL    COPY_MATCH
        JC      LH_RET
        JCXZ    LH_NEXT                 ; else it goes over the end
LH_DAMAGED:                             ; from any depth of calls
        MOV     SP,[LZH_SP]
        POP     AX                      ; not back to the caller
        JMP     EOF_DAMAGED

LH_END:
        CALL    GET_BYTE                ; is there more data?
        JNC     LH_DAMAGED
LH_OK:
        CLC
LH_RET:
        RET

LH_NO_DATA:                             ; from any depth of calls
        TEST    BYTE PTR [HDR_BUF+12],1
        JNZ     LH_DAMAGED
        MOV     SP,[LZH_SP]
        JMP     LH_OK
DECOMPRESS_LZH  ENDP

; Returns the next bit in CF
GET_BIT         PROC    NEAR
        SHL     BYTE PTR [BIT_BUF],1    ; the last 1 bit marks the end
        JNZ     GBI_RET
        PUSH    AX
        CALL    GET_BYTE
        JC      LH_NO_DATA
        STC
        RCL     AL,1
        MOV     [BIT_BUF],AL
        POP     AX
GBI_RET:
        RET
GET_BIT         ENDP

; Returns the next four bits in AX
GET_NIBBLE      PROC    NEAR
        XOR     AX,AX
        MOV     BP,4
GET_NIBBLE      ENDP

; Shifts the next BP bits into AX
GET_BITS        PROC    NEAR
        CALL    GET_BIT
        RCL     AX,1
        DEC     BP
        JNZ     GET_BITS
        RET
GET_BITS        ENDP

; Returns the next symbol of the table at BX in AX
GET_SYMBOL      PROC    NEAR
        PUSH    CX
        LEA     DI,[BX+32]
        XOR     AX,AX                   ; AX = code minus the first one of
        MOV     CX,15                   ;      its length, DI = its symbol
GS_LENGTH:
        INC     BX
        INC     BX
        CALL    GET_BIT
        RCL     AX,1
        CMP     AX,[BX]
        JB      GS_FOUND
        SUB     AX,[BX]
        ADD     DI,[BX]
        LOOP    GS_LENGTH
        JMP     LH_DAMAGED
GS_FOUND:
        ADD     DI,AX
        MOV     AL,[DI]
        XOR     AH,AH
        POP     CX
        RET
GET_SYMBOL      ENDP

; Reads the lengths of the codes for CX symbols, stored in the way DL, and
; makes the table at BX.
; DL = 0: all have the same length
;      1: bits 0 = as the one before, 10 = 1 more, 11 = a 4-bit length follows
;      2: 2 bits, 0..2 = 1 less, the same, 1 more, 3 = a 4-bit length follows
;      3: 4-bit lengths
; The first length has 4 bits.
READ_TABLE      PROC    NEAR
        MOV     DI,OFFSET LZH_LENGTHS
        PUSH    CX
        CMP     DL,3
        JA      LH_DAMAGED
        OR      DL,DL
        JNZ     RT_NIBBLE
        MOV     DX,CX
        XOR     AX,AX
RT_LOG2:
        INC     AX
        SHR     DX,1
        CMP     DX,1
        JNE     RT_LOG2
        REP     STOSB
        JMP     SHORT RT_SORT

RT_NEXT:
        CMP     DL,2
        JA      RT_NIBBLE
        JE      RT_TWO_BITS
        CALL    GET_BIT
        JNC     RT_STORE
        INC     DH
        CALL    GET_BIT
        JNC     RT_STORE
RT_NIBBLE:
        CALL    GET_NIBBLE
        MOV     DH,AL
RT_STORE:                               ; DH = length
        MOV     AL,DH
        AND     AL,0Fh
        STOSB
        LOOP    RT_NEXT
        JMP     SHORT RT_SORT
RT_TWO_BITS:
        XOR     AX,AX
        MOV     BP,2
        CALL    GET_BITS
        CMP     AL,3
        JE      RT_NIBBLE
        DEC     AX
        ADD     DH,AL
        JMP     RT_STORE

RT_SORT:
        MOV     DI,BX
        XOR     AX,AX
        MOV     CX,16
        REP     STOSW
        POP     CX
        MOV     SI,OFFSET LZH_LENGTHS
        PUSH    CX
RT_COUNT:
        LODSB
        MOV     DI,AX
        SHL     DI,1
        INC     WORD PTR [BX+DI]
        LOOP    RT_COUNT
        POP     BP
        LEA     DI,[BX+32]
        MOV     DL,1
RT_LENGTH:
        MOV     CX,BP
        MOV     SI,OFFSET LZH_LENGTHS
RT_SYMBOL:
        LODSB
        CMP     AL,DL
        JNE     RT_OTHER
        LEA     AX,[SI-1]
        SUB     AX,OFFSET LZH_LENGTHS
        STOSB
RT_OTHER:
        LOOP    RT_SYMBOL
        INC     DL
        CMP     DL,16
        JB      RT_LENGTH
        RET
READ_TABLE      ENDP

; ---------------------------------------------------------------------------
; Buffered File I/O (8 KB input buffer, 8 KB output buffer)
; ---------------------------------------------------------------------------
GET_BYTE        PROC    NEAR
        PUSH    BX
        MOV     BX,[IN_POS]
        CMP     BX,[IN_LEN]
        JB      GB_HAVE
        CMP     BYTE PTR [IN_EOF],0
        JNE     GB_EOF
        PUSH    CX
        PUSH    DX
        MOV     BX,[IN_HANDLE]
        MOV     DX,OFFSET IN_BUF
        MOV     CX,8192
        MOV     AH,3Fh
        INT     21h
        POP     DX
        POP     CX
        JC      GB_EOF
        OR      AX,AX
        JZ      GB_SET_EOF
        MOV     [IN_LEN],AX
        XOR     BX,BX
        MOV     [IN_POS],BX
        JMP     SHORT GB_HAVE
GB_SET_EOF:
        MOV     BYTE PTR [IN_EOF],1
GB_EOF:
        POP     BX
        STC
        RET
GB_HAVE:
        MOV     AL,[IN_BUF+BX]
        INC     BX
        MOV     [IN_POS],BX
        POP     BX
        CLC
        RET
GET_BYTE        ENDP

PUT_BYTE        PROC    NEAR
        PUSH    BX
        MOV     BX,[OUT_POS]
        MOV     [OUT_BUF+BX],AL
        INC     BX
        MOV     [OUT_POS],BX
        CMP     BX,8192
        POP     BX
        JB      PB_OK
        CALL    FLUSH_OUT
        RET
PB_OK:
        CLC
        RET
PUT_BYTE        ENDP

FLUSH_OUT       PROC    NEAR
        PUSH    AX
        PUSH    BX
        PUSH    CX
        PUSH    DX
        MOV     CX,[OUT_POS]
        JCXZ    FO_OK
        MOV     BX,[OUT_HANDLE]
        MOV     DX,OFFSET OUT_BUF
        MOV     AH,40h
        INT     21h
        JC      FO_ERR
        CMP     AX,CX
        JNE     FO_ERR
        MOV     WORD PTR [OUT_POS],0
FO_OK:
        POP     DX
        POP     CX
        POP     BX
        POP     AX
        CLC
        RET
FO_ERR:
        POP     DX
        POP     CX
        POP     BX
        POP     AX
        STC
        RET
FLUSH_OUT       ENDP

OPEN_DEST_FILE  PROC    NEAR
        MOV     SI,OFFSET DEST_PATH
        CALL    HAS_WILDCARD
        JC      ODF_FAIL
        MOV     DX,OFFSET DEST_PATH
        XOR     CX,CX
        MOV     AH,3Ch
        INT     21h
        JC      ODF_FAIL
        MOV     [OUT_HANDLE],AX
        CLC
        RET
ODF_FAIL:
        STC
        RET
OPEN_DEST_FILE  ENDP

CLOSE_HANDLES   PROC    NEAR
        MOV     BX,[OUT_HANDLE]
        CMP     BX,0FFFFh
        JE      CH_IN
        MOV     AH,3Eh
        INT     21h
        MOV     WORD PTR [OUT_HANDLE],0FFFFh
CH_IN:
        MOV     BX,[IN_HANDLE]
        CMP     BX,0FFFFh
        JE      CH_DONE
        MOV     AH,3Eh
        INT     21h
        MOV     WORD PTR [IN_HANDLE],0FFFFh
CH_DONE:
        RET
CLOSE_HANDLES   ENDP

; ---------------------------------------------------------------------------
; Destination Path Builder & Self-Copy Protection
; ---------------------------------------------------------------------------
BUILD_DEST_PATH PROC    NEAR
        PUSH    SI
        PUSH    DI
        MOV     SI,[DEST_ARG]
        MOV     DI,OFFSET DEST_PATH
        CMP     BYTE PTR [DEST_IS_DIR],0
        JNE     BDP_DIR
BDP_CP_DIRECT:
        LODSB
        STOSB
        OR      AL,AL
        JNZ     BDP_CP_DIRECT
        POP     DI
        POP     SI
        RET

BDP_DIR:
        LODSB
        OR      AL,AL
        JZ      BDP_ADD_SEP
        STOSB
        JMP     SHORT BDP_DIR
BDP_ADD_SEP:
        CMP     DI,OFFSET DEST_PATH
        JE      BDP_FROM_SRC
        MOV     AL,[DI-1]
        CMP     AL,'\'
        JE      BDP_FROM_SRC
        CMP     AL,'/'
        JE      BDP_FROM_SRC
        CMP     AL,':'
        JE      BDP_FROM_SRC
        MOV     AL,'\'
        STOSB

BDP_FROM_SRC:
        ; Keep original source basename (MS-DOS 5.00 EXPAND behavior)
        MOV     SI,[CUR_SRC]
        MOV     BX,SI
BDP_SCAN_BASE:
        LODSB
        OR      AL,AL
        JZ      BDP_GOT_BASE
        CMP     AL,'\'
        JE      BDP_SET_BASE
        CMP     AL,'/'
        JE      BDP_SET_BASE
        CMP     AL,':'
        JNE     BDP_SCAN_BASE
BDP_SET_BASE:
        MOV     BX,SI
        JMP     SHORT BDP_SCAN_BASE
BDP_GOT_BASE:
        MOV     SI,BX
BDP_BASE_CP:
        LODSB
        STOSB
        OR      AL,AL
        JNZ     BDP_BASE_CP
        POP     DI
        POP     SI
        RET
BUILD_DEST_PATH ENDP

; Sets CF=1 if CUR_SRC and DEST_PATH resolve to the same file, else CF=0
CHECK_SAME_FILE PROC    NEAR
        PUSH    SI
        PUSH    DI
        PUSH    CS
        POP     ES
        MOV     SI,[CUR_SRC]
        MOV     DI,OFFSET TRUE_SRC
        MOV     AH,60h
        INT     21h
        JC      CSF_RAW
        MOV     SI,OFFSET DEST_PATH
        MOV     DI,OFFSET TRUE_DST
        MOV     AH,60h
        INT     21h
        JC      CSF_RAW
        MOV     SI,OFFSET TRUE_SRC
        MOV     DI,OFFSET TRUE_DST
        JMP     SHORT CSF_CMP
CSF_RAW:
        MOV     SI,[CUR_SRC]
        MOV     DI,OFFSET DEST_PATH
CSF_CMP:
        CALL    STRICMP_Z
        JZ      CSF_SAME
        CLC
        JMP     SHORT CSF_RET
CSF_SAME:
        STC
CSF_RET:
        POP     DI
        POP     SI
        RET
CHECK_SAME_FILE ENDP

; ZF=1 if ASCIIZ strings at DS:SI and DS:DI match case-insensitively
STRICMP_Z       PROC    NEAR
SCZ_LP:
        MOV     AL,[SI]
        MOV     AH,[DI]
        INC     SI
        INC     DI
        CMP     AL,'a'
        JB      SCZ_U1
        CMP     AL,'z'
        JA      SCZ_U1
        SUB     AL,20h
SCZ_U1:
        CMP     AH,'a'
        JB      SCZ_U2
        CMP     AH,'z'
        JA      SCZ_U2
        SUB     AH,20h
SCZ_U2:
        CMP     AL,'/'
        JNE     SCZ_S1
        MOV     AL,'\'
SCZ_S1:
        CMP     AH,'/'
        JNE     SCZ_S2
        MOV     AH,'\'
SCZ_S2:
        CMP     AL,AH
        JNE     SCZ_RET
        OR      AL,AL
        JNZ     SCZ_LP
SCZ_RET:
        RET
STRICMP_Z       ENDP

; Sets CF=1 if DS:SI contains '*' or '?', else CF=0
HAS_WILDCARD    PROC    NEAR
        PUSH    SI
HW_LP:
        LODSB
        OR      AL,AL
        JZ      HW_NO
        CMP     AL,'*'
        JE      HW_YES
        CMP     AL,'?'
        JE      HW_YES
        JMP     SHORT HW_LP
HW_YES:
        POP     SI
        STC
        RET
HW_NO:
        POP     SI
        CLC
        RET
HAS_WILDCARD    ENDP

; Input: DS:SI -> path -> Output: AL=1 if existing directory / valid drive root, else 0
CHECK_IS_DIR    PROC    NEAR
        PUSH    BX
        PUSH    CX
        PUSH    DX
        PUSH    SI
        PUSH    DI
        PUSH    CS
        POP     ES

        CALL    HAS_WILDCARD
        JNC     CID_COPY_INIT
        JMP     CID_NO

CID_COPY_INIT:
        ; Copy path to TMP_DIR_BUF and compute length in CX
        MOV     DI,OFFSET TMP_DIR_BUF
        XOR     CX,CX
CID_CP:
        LODSB
        STOSB
        OR      AL,AL
        JZ      CID_CP_DONE
        INC     CX
        CMP     CX,126
        JB      CID_CP
        MOV     BYTE PTR [DI],0
CID_CP_DONE:
        OR      CX,CX
        JNZ     CID_CHK_ROOT
        JMP     CID_NO

CID_CHK_ROOT:
        ; Check "\" or "/" (root of current drive)
        CMP     CX,1
        JNE     CID_CHK_DRV
        MOV     AL,[TMP_DIR_BUF]
        CMP     AL,'\'
        JNE     CID_CHK_ROOT_SL
        JMP     CID_YES
CID_CHK_ROOT_SL:
        CMP     AL,'/'
        JNE     CID_CHK_DRV
        JMP     CID_YES

CID_CHK_DRV:
        ; Check "X:" or "X:\" or "X:/"
        CMP     BYTE PTR [TMP_DIR_BUF+1],':'
        JNE     CID_STRIP_SEP
        CMP     CX,2
        JE      CID_TEST_DRV
        CMP     CX,3
        JNE     CID_STRIP_SEP
        MOV     AL,[TMP_DIR_BUF+2]
        CMP     AL,'\'
        JE      CID_TEST_DRV
        CMP     AL,'/'
        JNE     CID_STRIP_SEP

CID_TEST_DRV:
        MOV     AL,[TMP_DIR_BUF]
        CMP     AL,'a'
        JB      CID_DRV_UP
        CMP     AL,'z'
        JA      CID_DRV_UP
        SUB     AL,20h
CID_DRV_UP:
        CMP     AL,'A'
        JB      CID_NO
        CMP     AL,'Z'
        JA      CID_NO
        SUB     AL,'A'-1
        MOV     DL,AL
        MOV     AH,36h                  ; Get Disk Free Space (validates drive)
        INT     21h
        CMP     AX,0FFFFh
        JE      CID_NO
        JMP     SHORT CID_YES

CID_STRIP_SEP:
        ; Strip trailing '\' or '/' on non-root path before AX=4300h
        MOV     BX,CX
        DEC     BX
        MOV     AL,[TMP_DIR_BUF+BX]
        CMP     AL,'\'
        JE      CID_DO_STRIP
        CMP     AL,'/'
        JNE     CID_ATTR
CID_DO_STRIP:
        MOV     BYTE PTR [TMP_DIR_BUF+BX],0

CID_ATTR:
        MOV     DX,OFFSET TMP_DIR_BUF
        MOV     AX,4300h
        INT     21h
        JC      CID_NO
        TEST    CX,10h
        JNZ     CID_YES

CID_NO:
        XOR     AL,AL
        JMP     SHORT CID_RET
CID_YES:
        MOV     AL,1
CID_RET:
        POP     DI
        POP     SI
        POP     DX
        POP     CX
        POP     BX
        RET
CHECK_IS_DIR    ENDP

; ---------------------------------------------------------------------------
; Argument Parser & Handle-1 Output
; ---------------------------------------------------------------------------
PARSE_ARGS      PROC    NEAR
        MOV     WORD PTR [ARG_COUNT],0
        MOV     BYTE PTR [OPT_HELP],0
        MOV     SI,OFFSET CMD_BUF
PA_SKIP:
        MOV     AL,[SI]
        OR      AL,AL
        JZ      PA_DONE
        CMP     AL,0Dh
        JE      PA_DONE
        CMP     AL,' '
        JE      PA_ADV
        CMP     AL,9
        JE      PA_ADV
        CMP     AL,'/'
        JNE     PA_TOK
        CMP     BYTE PTR [SI+1],'?'
        JNE     PA_TOK
        MOV     BYTE PTR [OPT_HELP],1
        RET
PA_ADV:
        INC     SI
        JMP     SHORT PA_SKIP

PA_TOK:
        MOV     BX,[ARG_COUNT]
        CMP     BX,32
        JAE     PA_DONE
        SHL     BX,1
        MOV     [ARG_PTRS+BX],SI
        INC     WORD PTR [ARG_COUNT]
PA_TOK_CH:
        MOV     AL,[SI]
        OR      AL,AL
        JZ      PA_DONE
        CMP     AL,0Dh
        JE      PA_TERM
        CMP     AL,' '
        JE      PA_TERM
        CMP     AL,9
        JE      PA_TERM
        CMP     AL,'/'
        JNE     PA_TOK_NEXT
        CMP     BYTE PTR [SI+1],'?'
        JNE     PA_TOK_NEXT
        MOV     BYTE PTR [OPT_HELP],1
        RET
PA_TOK_NEXT:
        INC     SI
        JMP     SHORT PA_TOK_CH
PA_TERM:
        MOV     BYTE PTR [SI],0
        INC     SI
        JMP     SHORT PA_SKIP
PA_DONE:
        RET
PARSE_ARGS      ENDP

; Writes NUL-terminated string at DS:SI to stdout (handle 1)
WRITE_STDOUT_Z  PROC    NEAR
        PUSH    AX
        PUSH    BX
        PUSH    CX
        PUSH    DX
        PUSH    SI
        MOV     DX,SI
        XOR     CX,CX
WSZ_LEN:
        LODSB
        OR      AL,AL
        JZ      WSZ_DO
        INC     CX
        JMP     SHORT WSZ_LEN
WSZ_DO:
        JCXZ    WSZ_DONE
        MOV     BX,1
        MOV     AH,40h
        INT     21h
WSZ_DONE:
        POP     SI
        POP     DX
        POP     CX
        POP     BX
        POP     AX
        RET
WRITE_STDOUT_Z  ENDP

WRITE_CRLF      PROC    NEAR
        MOV     SI,OFFSET MSG_CRLF
        CALL    WRITE_STDOUT_Z
        RET
WRITE_CRLF      ENDP

; ---------------------------------------------------------------------------
; Messages and Buffers
; ---------------------------------------------------------------------------
MSG_HELP        DB      'Expands one or more compressed files.',13,10,13,10
                DB      'EXPAND [drive:][path]filename [[drive1:][path1]filename[ ...]] destination',13,10,13,10
                DB      '  [drive:][path]filename  Compressed source file(s) to expand (no wildcards).',13,10
                DB      '  destination             Target file (single source) or existing directory.',13,10,0
MSG_NODIR_PFX   DB      'Destination directory does not exist: ',0
MSG_OPEN_IN     DB      'Can',27h,'t open input file: ',0
MSG_OPEN_OUT    DB      'Can',27h,'t open output file: ',0
MSG_ALREADY_1   DB      'Input file ',27h,0
MSG_ALREADY_2   DB      27h,' already in expanded format',13,10,0
MSG_DISK_FULL   DB      'Out of disk space while writing output file: ',0
MSG_DAMAGED     DB      'Input file is damaged or has an unknown format: ',0
MSG_SELF_COPY   DB      'File cannot be copied onto itself: ',0
MSG_CRLF        DB      13,10,0

OPT_HELP        DB      0
DEST_IS_DIR     DB      0
IN_EOF          DB      0
HAS_SRC_TS      DB      0

ARG_COUNT       DW      0
SRC_LIMIT       DW      0
CUR_IDX         DW      0
CUR_SRC         DW      0
DEST_ARG        DW      0
IN_HANDLE       DW      0FFFFh
OUT_HANDLE      DW      0FFFFh
SRC_TIME        DW      0
SRC_DATE        DW      0
IN_POS          DW      0
IN_LEN          DW      0
OUT_POS         DW      0
HDR_READ        DW      0
REM_OUT_LO      DW      0
REM_OUT_HI      DW      0

SIG_SZDD        DB      'SZDD',88h,0F0h,27h,33h,41h      ; mode 41h
SIG_SZDD_LEN    EQU     $-SIG_SZDD
SIG_KWAJ        DB      'KWAJ',88h,0F0h,27h,0D1h
SIG_KWAJ_LEN    EQU     $-SIG_KWAJ

BIT_BUF         DB      0
LZH_KINDS       DB      6 DUP (0)
LZH_SP          DW      0
LZH_TABLES      DW      T_LENGTH,16, T_LENGTH2,16, T_RUN,32
                DW      T_DISTANCE,64, T_LITERAL,256
T_LENGTH        DB      32+16 DUP (0)
T_LENGTH2       DB      32+16 DUP (0)
T_RUN           DB      32+32 DUP (0)
T_DISTANCE      DB      32+64 DUP (0)
T_LITERAL       DB      32+256 DUP (0)
LZH_LENGTHS     DB      256 DUP (0)

ARG_PTRS        DW      32 DUP (0)
CMD_BUF         DB      132 DUP (0)
HDR_BUF         DB      20 DUP (0)
DEST_PATH       DB      132 DUP (0)
TMP_DIR_BUF     DB      132 DUP (0)
TRUE_SRC        DB      132 DUP (0)
TRUE_DST        DB      132 DUP (0)

RING_BUF        DB      4096 DUP (0)
IN_BUF          DB      8192 DUP (0)
OUT_BUF         DB      8192 DUP (0)

CODE    ENDS

STACK   SEGMENT PARA STACK 'STACK'
        DB      512 DUP (?)
STACK   ENDS

        END     START
