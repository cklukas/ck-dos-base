; Copyright (c) 2026 C. Klukas
; SPDX-License-Identifier: MIT
;
; EMMCLI.INC — Clean-room EMM386.EXE Command-Line Status & /? Help Interface.

MSG_CLI_HELP    DB      'Provides access to expanded memory (EMS 4.0), upper memory blocks (UMBs),',13,10
                DB      'and VCPI 1.0 using extended memory on 80386+ computers.',13,10,13,10
                DB      'CONFIG.SYS syntax:',13,10
                DB      '  DEVICE=[drive:][path]EMM386.EXE [RAM | NOEMS] [memory] [MIN=size]',13,10
                DB      '         [FRAME=address | NONE] [I=mmmm-nnnn] [X=mmmm-nnnn] [NOVCPI]',13,10,13,10
                DB      'Command-line syntax:',13,10
                DB      '  EMM386 [/?]',13,10,'$'

MSG_CLI_NOTINST DB      'EMM386 driver not installed.',13,10,'$'
MSG_CLI_HDR     DB      'CK-DOS 5.0 EMM386 Status:',13,10,'$'
MSG_CLI_ACTIVE  DB      '  Status:         Active (V86 Mode)',13,10,'$'
MSG_CLI_INACT   DB      '  Status:         Inactive (Real Mode)',13,10,'$'
MSG_CLI_EMS_AV  DB      '  EMS available:  $'
MSG_CLI_EMS_TOT DB      ' KB of $'
MSG_CLI_KB      DB      ' KB',13,10,'$'
MSG_CLI_FRAME   DB      '  Page frame:     $'
MSG_CLI_NOFR    DB      '  Page frame:     NONE',13,10,'$'
MSG_CLI_UMB_ON  DB      '  UMB support:    Enabled',13,10,'$'
MSG_CLI_UMB_OFF DB      '  UMB support:    Disabled',13,10,'$'
MSG_CLI_VCPI    DB      '  VCPI 1.0:       Active',13,10,'$'

MSG_CLI_BADPARM DB      'Invalid parameter - $'
MSG_CLI_ON      DB      'EMM386 Active.',13,10,'$'
MSG_CLI_AUTO    DB      'EMM386 is in Auto mode.',13,10,'$'
MSG_CLI_NO_OFF  DB      'Unable to de-activate EMM386 as UMBs are being provided',13,10
                DB      'and/or EMS is being used.',13,10,'$'
MSG_CLI_WEITEK  DB      'Weitek Coprocessor not installed.',13,10,'$'

; Parameters: AX for EMM_API, length, name
CLI_WORDS       DW      0100h
                DB      2,'ON'
                DW      0101h
                DB      3,'OFF'
                DW      0102h
                DB      4,'AUTO'
                DW      0201h
                DB      4,'W=ON'
                DW      0202h
                DB      5,'W=OFF'
CLI_WORDS_END   LABEL   BYTE

CLI_API         DW      OFFSET EMM_API,0

CLI_MAIN        PROC    FAR
        ; DS = PSP on .EXE startup; check command tail at PSP:80h for /?
        CLD
        MOV     CL,DS:[80h]
        XOR     CH,CH
        MOV     SI,81h
CM_SCAN:
        JCXZ    CM_PARM
        LODSB
        CMP     AL,'?'
        JE      CM_SHOW_HELP
        LOOP    CM_SCAN

CM_PARM:
        ; One parameter; DX = its AX for EMM_API, -1 for the status report
        PUSH    CS
        POP     ES
        MOV     DX,-1
        MOV     SI,81h
        CALL    CLI_NEXT_WORD
        JCXZ    CM_STATUS
        MOV     DI,OFFSET CLI_WORDS
CM_WORD:
        MOV     DX,ES:[DI]
        MOV     BL,ES:[DI+2]
        XOR     BH,BH
        ADD     DI,3
        CMP     BX,CX
        JNE     CM_NEXT_WORD
        PUSH    SI
        PUSH    DI
        PUSH    CX
CM_COMPARE:
        LODSB
        CMP     AL,'a'
        JB      CM_UPPER
        AND     AL,0DFh
CM_UPPER:
        SCASB
        LOOPE   CM_COMPARE
        POP     CX
        POP     DI
        POP     SI
        JE      CM_MATCH
CM_NEXT_WORD:
        ADD     DI,BX
        CMP     DI,OFFSET CLI_WORDS_END
        JB      CM_WORD
        JMP     SHORT CM_INVALID
CM_MATCH:
        ADD     SI,CX
        CALL    CLI_NEXT_WORD
        JCXZ    CM_STATUS
CM_INVALID:
        PUSH    DS
        PUSH    CS
        POP     DS
        MOV     DX,OFFSET MSG_CLI_BADPARM
        MOV     AH,09h
        INT     21h
        POP     DS
        MOV     DX,SI                   ; the word as it was typed
        MOV     BX,1
        MOV     AH,40h
        INT     21h
        MOV     DX,OFFSET MSG_CRLF
        JMP     SHORT CM_LAST

CM_SHOW_HELP:
        MOV     DX,OFFSET MSG_CLI_HELP
CM_LAST:
        PUSH    CS
        POP     DS
        MOV     AH,09h
        INT     21h
        JMP     CM_DONE

CM_STATUS:
        PUSH    CS
        POP     DS
        ASSUME  DS:CODE

        ; Query resident EMM386 via INT 2Fh AX=FFA5h -> BX='CK', CX=seg
        MOV     AX,0FFA5h
        XOR     BX,BX
        INT     2Fh
        CMP     BX,434Bh
        JE      CM_FOUND
        MOV     DX,OFFSET MSG_CLI_NOTINST
        JMP     SHORT CM_LAST

CM_SET:
        MOV     [CLI_API+2],CX
        MOV     AX,DX
        CALL    DWORD PTR [CLI_API]
        MOV     BX,DX
        MOV     DX,OFFSET MSG_CLI_ON
        JNC     CM_SET_AUTO
        MOV     DX,OFFSET MSG_CLI_NO_OFF
        CMP     BH,1
        JE      CM_LAST
        MOV     DX,OFFSET MSG_CLI_WEITEK
        JMP     SHORT CM_LAST
CM_SET_AUTO:
        OR      BL,BL
        JZ      CM_LAST
        MOV     DX,OFFSET MSG_CLI_AUTO
        MOV     AH,09h
        INT     21h
        MOV     DX,OFFSET MSG_CLI_ON
        JMP     SHORT CM_LAST

CM_FOUND:
        CMP     DX,-1
        JNE     CM_SET
        MOV     ES,CX                   ; ES -> resident EMM386 CODE seg
        MOV     DX,OFFSET MSG_CLI_HDR
        MOV     AH,09h
        INT     21h

        CMP     BYTE PTR ES:[IN_V86_MODE],0
        JE      CM_ST_OFF
        MOV     DX,OFFSET MSG_CLI_ACTIVE
        JMP     SHORT CM_ST_PR
CM_ST_OFF:
        MOV     DX,OFFSET MSG_CLI_INACT
CM_ST_PR:
        MOV     AH,09h
        INT     21h

        ; Print EMS info if not NOEMS
        CMP     BYTE PTR ES:[OPT_NOEMS],0
        JNE     CM_FRAME_NONE
        MOV     AH,42h
        INT     67h
        OR      AH,AH
        JNZ     CM_FRAME_NONE
        ; BX = free 16K pages, DX = total 16K pages
        PUSH    DX
        PUSH    BX
        MOV     DX,OFFSET MSG_CLI_EMS_AV
        MOV     AH,09h
        INT     21h
        POP     AX
        SHL     AX,4                    ; * 16 KB
        CALL    CLI_PRINT_DEC16
        MOV     DX,OFFSET MSG_CLI_EMS_TOT
        MOV     AH,09h
        INT     21h
        POP     AX
        SHL     AX,4
        CALL    CLI_PRINT_DEC16
        MOV     DX,OFFSET MSG_CLI_KB
        MOV     AH,09h
        INT     21h

        MOV     AX,ES:[EMS_FRAME_SEG]
        OR      AX,AX
        JZ      CM_FRAME_NONE
        PUSH    AX
        MOV     DX,OFFSET MSG_CLI_FRAME
        MOV     AH,09h
        INT     21h
        POP     AX
        CALL    CLI_PRINT_HEX16
        MOV     DL,'h'
        MOV     AH,02h
        INT     21h
        MOV     DX,OFFSET MSG_CRLF
        MOV     AH,09h
        INT     21h
        JMP     SHORT CM_UMB_INFO

CM_FRAME_NONE:
        MOV     DX,OFFSET MSG_CLI_NOFR
        MOV     AH,09h
        INT     21h

CM_UMB_INFO:
        CMP     BYTE PTR ES:[OPT_UMB_EN],0
        JE      CM_U_OFF
        MOV     DX,OFFSET MSG_CLI_UMB_ON
        JMP     SHORT CM_U_PR
CM_U_OFF:
        MOV     DX,OFFSET MSG_CLI_UMB_OFF
CM_U_PR:
        MOV     AH,09h
        INT     21h

        CMP     BYTE PTR ES:[OPT_NOVCPI],0
        JNE     CM_DONE
        MOV     DX,OFFSET MSG_CLI_VCPI
        MOV     AH,09h
        INT     21h

CM_DONE:
        MOV     AX,4C00h
        INT     21h
CLI_MAIN        ENDP

; Input: DS:SI in the command tail; output: DS:SI -> next word, CX = its
; length, 0 at the end of the line
CLI_NEXT_WORD   PROC    NEAR
        XOR     CX,CX
CNW_SKIP:
        LODSB
        CMP     AL,13
        JE      CNW_END
        CMP     AL,' '
        JBE     CNW_SKIP
        PUSH    SI
CNW_COUNT:
        INC     CX
        LODSB
        CMP     AL,' '
        JA      CNW_COUNT
        POP     SI
CNW_END:
        DEC     SI
        RET
CLI_NEXT_WORD   ENDP

CLI_PRINT_DEC16 PROC    NEAR
        PUSH    BX
        PUSH    CX
        PUSH    DX
        XOR     CX,CX
        MOV     BX,10
CPD_DIV:
        XOR     DX,DX
        DIV     BX
        PUSH    DX
        INC     CX
        OR      AX,AX
        JNZ     CPD_DIV
CPD_OUT:
        POP     DX
        ADD     DL,'0'
        MOV     AH,02h
        INT     21h
        LOOP    CPD_OUT
        POP     DX
        POP     CX
        POP     BX
        RET
CLI_PRINT_DEC16 ENDP

CLI_PRINT_HEX16 PROC    NEAR
        PUSH    BX
        PUSH    CX
        PUSH    DX
        MOV     BX,AX
        MOV     CX,4
CPH_LP:
        ROL     BX,4
        MOV     DL,BL
        AND     DL,0Fh
        ADD     DL,'0'
        CMP     DL,'9'
        JBE     CPH_PR
        ADD     DL,7
CPH_PR:
        MOV     AH,02h
        INT     21h
        LOOP    CPH_LP
        POP     DX
        POP     CX
        POP     BX
        RET
CLI_PRINT_HEX16 ENDP
