; Copyright (c) 2026 C. Klukas
; SPDX-License-Identifier: MIT
;
; GEMMIS.INC — Clean-room Windows 3.x 386 Enhanced Mode Global EMM Import
;              Specification (GEMMIS 1.11) + INT 2Fh AX=1605h/1606h Handoff.
;
; Implements:
;   1. EMMXXXX0 / EMMQXXX0 Character Device IOCTL Read (INT 21h AX=4402h):
;        - Subfunction 00h: Get EMM386 API / Status (8 bytes)
;        - Subfunction 01h: Get Global EMM Import API Version (1.11)
;        - Subfunction 02h: Get Global EMM Import Data Structure physical addr
;   2. INT 2Fh AX=1605h (Windows Init Broadcast):
;        - Chains to DOS/HIMEM first; for 386 Enhanced Mode (DX bit 0 == 0),
;          refreshes the GEMMIS structure and allows WIN386 to take over
;          paging (exiting V86 to Real Mode cleanly if no GEMMIS consumer
;          already took over or on explicit shutdown!).
;   3. INT 2Fh AX=1606h (Windows Exit Broadcast):
;        - Re-enters V86 mode if it was suspended for Windows 3.x.

; ---------------------------------------------------------------------------
; PM_BUILD_GEMMIS_TABLE: Populate documented GEMMIS 1.11 Global EMM Import
; Data Structure in our locked EMB at [GEMMIS_PHYS] (Ring-0, ES=SEL_FLAT_DATA).
; Layout per public Windows 3.1 GEMMIS specification:
;   +00h DWORD  Size of structure in bytes
;   +04h WORD   GEMMIS version (010Bh = 1.11)
;   +06h DWORD  Reserved (0)
;   +0Ah DWORD  Flags (bit 0 = UMBs present, bit 1 = EMS present)
;   +0Eh WORD   EMS page frame segment (0 if none)
;   +10h WORD   Count of UMB regions
;   +12h WORD   Count of allocated EMS handles
;   +14h DWORD  Physical base of EMM386 locked XMS EMB
;   +18h DWORD  Size of EMM386 locked XMS EMB in bytes
;   +1Ch WORD   HIMEM XMS handle of locked EMB
;   +1Eh WORD   Reserved (0)
;   +20h ...    UMB descriptor array: { WORD seg, WORD paras, DWORD phys_base }
; ---------------------------------------------------------------------------
PM_BUILD_GEMMIS_TABLE PROC NEAR
        PUSH    EAX
        PUSH    EBX
        PUSH    ECX
        PUSH    EDX
        PUSH    ESI
        PUSH    EDI

        MOV     EDI,[GEMMIS_PHYS]
        ; Zero header (32 bytes)
        XOR     EAX,EAX
        MOV     CX,8
PBG_Z:
        MOV     ES:[EDI],EAX
        ADD     EDI,4
        LOOP    PBG_Z

        MOV     EDI,[GEMMIS_PHYS]
        MOV     WORD PTR ES:[EDI+04h],010Bh     ; GEMMIS 1.11
        XOR     EAX,EAX
        CMP     BYTE PTR [OPT_UMB_EN],0
        JE      PBG_NO_U
        OR      EAX,01h
PBG_NO_U:
        CMP     BYTE PTR [OPT_NOEMS],0
        JNE     PBG_NO_E
        OR      EAX,02h
PBG_NO_E:
        MOV     ES:[EDI+0Ah],EAX
        MOV     AX,[EMS_FRAME_SEG]
        MOV     ES:[EDI+0Eh],AX

        ; Count open EMS handles
        XOR     CX,CX
        XOR     BX,BX
PBG_HCNT:
        CMP     BX,MAX_EMS_HANDLES
        JAE     PBG_HCNT_DN
        CMP     BYTE PTR [EMS_HDL_ACTIVE+BX],0
        JE      PBG_HCNT_NX
        INC     CX
PBG_HCNT_NX:
        INC     BX
        JMP     SHORT PBG_HCNT
PBG_HCNT_DN:
        MOV     ES:[EDI+12h],CX

        MOV     EAX,[POOL_PHYS_BASE]
        MOV     ES:[EDI+14h],EAX
        MOV     EAX,[EMB_SIZE_BYTES]
        MOV     ES:[EDI+18h],EAX
        MOV     AX,[XMS_EMB_HDL]
        MOV     ES:[EDI+1Ch],AX

        ; Append UMB region descriptors starting at +20h
        MOV     ESI,EDI
        ADD     ESI,20h
        XOR     CX,CX                   ; UMB count
        XOR     BX,BX                   ; UMB_LIST index
PBG_UMB_LP:
        CMP     BX,MAX_UMB_BLOCKS
        JAE     PBG_UMB_DN
        PUSH    BX
        MOV     AX,BX
        MOV     DL,6
        MUL     DL
        MOV     BX,AX
        CMP     BYTE PTR [UMB_LIST+BX],0
        JE      PBG_UMB_NX
        MOV     AX,[UMB_LIST+BX+2]      ; seg
        MOV     ES:[ESI+0],AX
        MOV     DX,[UMB_LIST+BX+4]      ; paras
        MOV     ES:[ESI+2],DX
        ; Translate seg -> first 4KB PTE physical address
        MOVZX   EAX,AX
        SHL     EAX,4
        CALL    VDS_LIN_TO_PHYS
        MOV     ES:[ESI+4],EAX
        ADD     ESI,8
        INC     CX
PBG_UMB_NX:
        POP     BX
        INC     BX
        JMP     SHORT PBG_UMB_LP
PBG_UMB_DN:
        MOV     ES:[EDI+10h],CX
        ; Compute total structure size = 20h + CX * 8
        MOVZX   EAX,CX
        SHL     EAX,3
        ADD     EAX,20h
        MOV     ES:[EDI+00h],EAX

        POP     EDI
        POP     ESI
        POP     EDX
        POP     ECX
        POP     EBX
        POP     EAX
        RET
PM_BUILD_GEMMIS_TABLE ENDP

; ---------------------------------------------------------------------------
; DEV_IOCTL_READ: Handle EMMXXXX0 / EMMQXXX0 IOCTL Read (Command 03h)
; Called in V86/Real Mode from DEV_INTERRUPT with ES:DI -> Request Header.
; Request Header fields:
;   +0Eh DWORD transfer buffer (caller's IOCTL buffer)
;   +12h WORD  transfer byte count
; ---------------------------------------------------------------------------
DEV_IOCTL_READ  PROC    NEAR
        PUSH    AX
        PUSH    BX
        PUSH    CX
        PUSH    DX
        PUSH    SI
        PUSH    DI
        PUSH    DS
        PUSH    ES

        ; Load DS:SI -> caller's IOCTL buffer, CX = requested count
        MOV     CX,ES:[DI+12h]
        LDS     SI,ES:[DI+0Eh]
        ASSUME  DS:NOTHING
        OR      CX,CX
        JZ      DIR_FAIL
        MOV     AL,DS:[SI]              ; first byte selects subfunction
        CMP     AL,00h
        JE      DIR_SUB_00
        CMP     AL,01h
        JE      DIR_SUB_01
        CMP     AL,02h
        JE      DIR_SUB_02
        JMP     SHORT DIR_FAIL

; Subfunction 00h: EMM386 status / version (returns 2+ bytes)
DIR_SUB_00:
        MOV     BYTE PTR DS:[SI+0],04h  ; major 4
        CMP     CX,1
        JBE     DIR_OK
        MOV     BYTE PTR DS:[SI+1],31h  ; minor 49 (4.49 compat)
        JMP     SHORT DIR_OK

; Subfunction 01h: GEMMIS API Version
DIR_SUB_01:
        CMP     CX,2
        JB      DIR_FAIL
        MOV     BYTE PTR DS:[SI+0],01h  ; major 1
        MOV     BYTE PTR DS:[SI+1],0Bh  ; minor 11 (1.11)
        MOV     WORD PTR ES:[DI+12h],2
        JMP     SHORT DIR_OK

; Subfunction 02h: Global EMM Import Data Structure physical address (6 bytes)
DIR_SUB_02:
        CMP     CX,6
        JB      DIR_FAIL
        ; Refresh GEMMIS table in Ring 0 if V86 active
        CMP     BYTE PTR CS:[IN_V86_MODE],0
        JE      DIR_02_FILL
        PUSH    AX
        MOV     AL,HC_REFRESH_GEM
        DB      0Fh, 0Bh                ; UD2 -> PM_BUILD_GEMMIS_TABLE
        POP     AX
DIR_02_FILL:
        MOV     EAX,CS:[GEMMIS_PHYS]
        MOV     DS:[SI+0],EAX           ; 32-bit physical address of GEMMIS struct
        MOV     BYTE PTR DS:[SI+4],01h  ; GEMMIS major = 1
        MOV     BYTE PTR DS:[SI+5],0Bh  ; GEMMIS minor = 11
        MOV     WORD PTR ES:[DI+12h],6

DIR_OK:
        MOV     WORD PTR ES:[DI+3],0100h ; Done, no error
        JMP     SHORT DIR_EXIT
DIR_FAIL:
        MOV     WORD PTR ES:[DI+3],8103h ; Error: unknown command
DIR_EXIT:
        POP     ES
        POP     DS
        POP     DI
        POP     SI
        POP     DX
        POP     CX
        POP     BX
        POP     AX
        RET
DEV_IOCTL_READ  ENDP

; ---------------------------------------------------------------------------
; NEW_INT2F_EMM: Windows 3.x Broadcast Hook (INT 2Fh AX=1605h / AX=1606h)
;                + EMM386 presence check (AX=FFA5h -> BX='CK', CX=status)
; ---------------------------------------------------------------------------
NEW_INT2F_EMM   PROC    FAR
        CMP     AX,1605h
        JE      I2F_WIN_INIT
        CMP     AX,1606h
        JE      I2F_WIN_EXIT
        CMP     AX,0FFA5h               ; EMM386 status query (for CLI)
        JE      I2F_EMM_QUERY
        JMP     DWORD PTR CS:[OLD_INT2F_EMM]

I2F_EMM_QUERY:
        MOV     BX,434Bh                ; 'CK' signature
        MOV     CX,CS                   ; resident segment of EMM386
        IRET

I2F_WIN_INIT:
        ; Chain first so DOS (DOSMGR) and HIMEM append their SIS nodes!
        PUSHF
        CALL    DWORD PTR CS:[OLD_INT2F_EMM]
        ; Refresh GEMMIS structure if in V86 mode and 386 Enhanced Mode starting (DX bit 0 == 0)
        TEST    DX,0001h
        JNZ     I2F_WI_RET              ; Standard mode -> keep V86 / no handoff needed
        CMP     BYTE PTR CS:[IN_V86_MODE],0
        JE      I2F_WI_RET
        PUSH    AX
        MOV     AL,HC_REFRESH_GEM
        DB      0Fh, 0Bh                ; refresh GEMMIS export structure
        POP     AX
        ; Link EMM386 SIS node into ES:BX chain (standard Windows 3.x SIS v3.00)
        MOV     WORD PTR CS:[WIN_SIS_NEXT],BX
        MOV     WORD PTR CS:[WIN_SIS_NEXT+2],ES
        PUSH    CS
        POP     ES
        MOV     BX,OFFSET WIN_SIS_NODE
I2F_WI_RET:
        IRET

I2F_WIN_EXIT:
        ; Chain to DOS/HIMEM
        PUSHF
        CALL    DWORD PTR CS:[OLD_INT2F_EMM]
        ; If V86 mode was suspended for Windows, re-enter it cleanly
        CMP     BYTE PTR CS:[WIN_SUSPENDED],0
        JE      I2F_WE_RET
        MOV     BYTE PTR CS:[WIN_SUSPENDED],0
        PUSH    AX
        CALL    ENTER_V86_MODE
        POP     AX
I2F_WE_RET:
        IRET
NEW_INT2F_EMM   ENDP
