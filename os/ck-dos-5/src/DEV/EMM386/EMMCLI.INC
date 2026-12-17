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

CLI_MAIN        PROC    FAR
        ; DS = PSP on .EXE startup; check command tail at PSP:80h for /?
        MOV     CL,DS:[80h]
        XOR     CH,CH
        MOV     SI,81h
CM_SCAN:
        JCXZ    CM_STATUS
        LODSB
        CMP     AL,'?'
        JE      CM_SHOW_HELP
        LOOP    CM_SCAN
        JMP     SHORT CM_STATUS

CM_SHOW_HELP:
        PUSH    CS
        POP     DS
        MOV     DX,OFFSET MSG_CLI_HELP
        MOV     AH,09h
        INT     21h
        MOV     AX,4C00h
        INT     21h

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
        MOV     AH,09h
        INT     21h
        MOV     AX,4C01h
        INT     21h

CM_FOUND:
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
