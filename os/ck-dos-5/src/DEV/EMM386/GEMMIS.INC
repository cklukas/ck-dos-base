; Copyright (c) 2026 C. Klukas
; SPDX-License-Identifier: MIT
;
; GEMMIS.INC — Windows 3.x 386 enhanced mode over EMM386: the INT 2Fh
;              AX=1605h virtual mode switch and the Global EMM Import
;              structure (version 1.00) that hands Windows the EMS handles,
;              the page frame and the upper memory EMM386 has mapped.
;
; Windows asks the EMMXXXX0 device (IOCTL read, subfunction 1) where the
; import structure is, switches EMM386 off through the routine the 1605h
; broadcast returned in DS:SI (AX=0) and builds its own page tables from
; the structure.  When it ends, Windows switches EMM386 on again (AX=1) and
; only then broadcasts AX=1606h.

GEM_FRAMES      EQU     0Ah             ; 64 x 6-byte 16 KB frame descriptors
GEM_UMB_COUNT   EQU     18Bh            ; count of 16-byte UMB PFN lists after it
GEM_AREA        EQU     EMB_OFF_DMABUF - EMB_OFF_GEMMIS

; ---------------------------------------------------------------------------
; PM_BUILD_IMPORT: the import structure at GEMMIS_PHYS (Ring 0, DS = data,
; ES = flat).  Layout:
;   +00h WORD  flags (0004h)          +02h WORD size up to the handle records' end
;   +04h BYTE minor, major version (1.00) +06h DWORD reserved
;   +0Ah 64 x { BYTE type, BYTE owner, WORD logical page, BYTE physical page,
;               BYTE 2 bits per 4 KB page: 10b direct, 01b UMB, 00b EMS }
;        type 3 = page frame page (owner = handle or FFh); otherwise bits
;        2..5 mark the 4 KB pages that are upper memory, owner = UMB list #
;   +18Ah BYTE 58h, as MS-DOS 5's EMM386 RAM writes it; its meaning is not
;        published, and Windows 3.1 refuses the structure below 10h
;   +18Bh BYTE UMB list count, then per list 4 DWORD page frame numbers
;   BYTE handle count, then per open handle { BYTE handle, BYTE named,
;        8 BYTE name, WORD pages, DWORD physical address of its PTEs (4 per
;        16 KB page, in logical order) }; the PTE arrays follow.
; Out: CF = 1 if the PTE arrays do not fit in the area.  Destroys registers.
; ---------------------------------------------------------------------------
PM_BUILD_IMPORT PROC    NEAR
        PUSH    BP
        MOV     EDI,[GEMMIS_PHYS]
        MOV     DWORD PTR ES:[EDI],4            ; flags; size patched below
        MOV     DWORD PTR ES:[EDI+4],0100h      ; version 1.00, reserved
        MOV     DWORD PTR ES:[EDI+6],0
        MOV     ESI,EDI
        ADD     ESI,GEM_UMB_COUNT+1             ; ESI -> next UMB PFN list
        MOV     EBX,EDI
        ADD     EBX,GEM_FRAMES                  ; EBX -> frame descriptor
        XOR     CX,CX                           ; CL = frame, CH = UMB lists
PBI_FRAME:
        MOV     EAX,0FFFFFF00h                  ; type 0, no owner, no page
        MOV     ES:[EBX],EAX
        MOV     WORD PTR ES:[EBX+4],0AAFFh      ; direct mapping
        CMP     CL,28h                          ; below A000h: conventional
        JB      PBI_NEXT
        MOV     AX,[EMS_FRAME_SEG]
        OR      AX,AX
        JZ      PBI_UPPER
        SHR     AX,10
        MOV     DL,CL
        SUB     DL,AL
        CMP     DL,MAX_MAP_PAGES
        JAE     PBI_UPPER
        ; page frame page DL
        MOV     EAX,1FFFFF03h                   ; type 3, unmapped
        MOV     ES:[EBX],EAX
        MOV     ES:[EBX+4],DL                   ; physical page, flags 0
        MOV     BYTE PTR ES:[EBX+5],0
        MOVZX   BP,DL
        SHL     BP,1
        MOVZX   EAX,WORD PTR DS:[EMS_CUR_MAP+BP]
        CMP     AX,0FFFFh
        JE      PBI_NEXT
        SHL     EAX,1
        MOV     EBP,EAX
        ADD     EAX,[EMSOWN_PHYS]
        MOV     AL,ES:[EAX]
        MOV     ES:[EBX+1],AL                   ; owner handle
        ADD     EBP,[EMSLOG_PHYS]
        MOV     AX,ES:[EBP]
        MOV     ES:[EBX+2],AX                   ; logical page
        JMP     PBI_NEXT
PBI_UPPER:
        ; a 4 KB page whose PTE is not the identity is upper memory
        MOVZX   EBP,CL
        SHL     EBP,4                           ; 4 PTEs = 16 bytes per frame
        ADD     EBP,[PT0_PHYS]
        MOVZX   EDX,CL
        SHL     EDX,14                          ; EDX = linear frame base
        MOV     AX,0AA00h                       ; AH = flags, AL = type
        PUSH    CX
        MOV     CX,0402h                        ; CH = 4 pages, CL = type bit
PBI_PAGE:
        MOV     EDI,ES:[EBP]
        AND     DI,0F000h
        CMP     EDI,EDX
        MOV     EDI,0                           ; direct: no PFN
        JE      PBI_PAGE_PUT
        MOV     EDI,ES:[EBP]
        SHR     EDI,12                          ; PFN
        PUSH    BX
        MOV     BX,1
        SHL     BX,CL
        OR      AL,BL                           ; type bit 2 + page
        SHL     BX,CL
        SHR     BX,4                            ; bit 2 * page
        MOV     BH,BL
        SHL     BH,1
        OR      BL,BH
        XOR     AH,BL                           ; flags 10b -> 01b
        POP     BX
PBI_PAGE_PUT:
        MOV     ES:[ESI],EDI
        ADD     ESI,4
        ADD     EBP,4
        ADD     EDX,1000h
        INC     CL
        DEC     CH
        JNZ     PBI_PAGE
        POP     CX
        SUB     ESI,16
        OR      AL,AL
        JZ      PBI_NEXT
        MOV     ES:[EBX],AL                     ; type bits, owner = list #
        MOV     ES:[EBX+1],CH
        MOV     ES:[EBX+5],AH
        ADD     ESI,16                          ; keep this list
        INC     CH
PBI_NEXT:
        ADD     EBX,6
        INC     CL
        CMP     CL,64
        JB      PBI_FRAME
        MOV     EDI,[GEMMIS_PHYS]
        MOV     BYTE PTR ES:[EDI+GEM_UMB_COUNT-1],58h
        MOV     ES:[EDI+GEM_UMB_COUNT],CH

        ; handle records at ESI+1, their PTE arrays behind them (EDX)
        XOR     BX,BX
        XOR     AX,AX
PBI_HCOUNT:
        ADD     AL,[EMS_HDL_ACTIVE+BX]
        INC     BX
        CMP     BX,MAX_EMS_HANDLES
        JB      PBI_HCOUNT
        MOV     ES:[ESI],AL
        INC     ESI
        MOVZX   EDX,AL
        SHL     EDX,4
        ADD     EDX,ESI
        MOV     EAX,EDX
        SUB     EAX,EDI
        MOV     ES:[EDI+2],AX                   ; size up to the records' end
        XOR     BX,BX
PBI_HDL:
        CMP     BYTE PTR [EMS_HDL_ACTIVE+BX],0
        JE      PBI_HDL_NX
        MOV     BP,BX
        SHL     BP,3
        MOV     EAX,DWORD PTR DS:[EMS_HDL_NAME+BP]
        MOV     ES:[ESI+2],EAX
        MOV     ECX,DWORD PTR DS:[EMS_HDL_NAME+BP+4]
        MOV     ES:[ESI+6],ECX
        OR      EAX,ECX
        JZ      PBI_HDL_ID
        MOV     AH,1                            ; named
PBI_HDL_ID:
        MOV     AL,BL
        MOV     ES:[ESI],AX                     ; handle, named
        MOV     BP,BX
        SHL     BP,1
        MOVZX   ECX,WORD PTR DS:[EMS_HDL_PAGES+BP]
        MOV     ES:[ESI+10],CX
        MOV     DWORD PTR ES:[ESI+12],0
        JCXZ    PBI_HDL_REC
        MOV     ES:[ESI+12],EDX
        CALL    PBI_PTES
        JC      PBI_RET
PBI_HDL_REC:
        ADD     ESI,16
PBI_HDL_NX:
        INC     BX
        CMP     BX,MAX_EMS_HANDLES
        JB      PBI_HDL
        CLC
PBI_RET:
        POP     BP
        RET

; PBI_PTES: the PTEs of handle BX's ECX pages at EDX, in logical page
; order; EDX advances past them.  CF = 1 if they do not fit.
PBI_PTES:
        SHL     ECX,4
        ADD     ECX,EDX
        MOV     EAX,[GEMMIS_PHYS]
        ADD     EAX,GEM_AREA
        CMP     ECX,EAX
        JA      PBI_PTES_FULL
        PUSH    ECX                             ; end of this handle's array
        PUSH    ESI
        XOR     ESI,ESI                         ; slot
PBI_SLOT:
        MOV     EAX,ESI
        SHL     EAX,1
        MOV     EBP,EAX
        ADD     EAX,[EMSOWN_PHYS]
        CMP     ES:[EAX],BX
        JNE     PBI_SLOT_NX
        ADD     EBP,[EMSLOG_PHYS]
        MOVZX   EDI,WORD PTR ES:[EBP]
        SHL     EDI,4
        ADD     EDI,EDX                         ; this page's 4 PTEs
        MOV     EAX,ESI
        SHL     EAX,2
        ADD     EAX,[EMSPHY_PHYS]
        MOV     EAX,ES:[EAX]
        OR      AL,PTE_URW
        MOV     CX,4
PBI_PTE:
        MOV     ES:[EDI],EAX
        ADD     EDI,4
        ADD     EAX,1000h
        LOOP    PBI_PTE
PBI_SLOT_NX:
        INC     ESI
        CMP     SI,[EMS_MAX_SLOTS]
        JB      PBI_SLOT
        POP     ESI
        POP     EDX
        CLC
        RET
PBI_PTES_FULL:
        STC
        RET
PM_BUILD_IMPORT ENDP

; ---------------------------------------------------------------------------
; DEV_IOCTL_READ: EMMXXXX0 IOCTL read (INT 21h AX=4402h), ES:DI -> request
; already marked done, as MS-DOS 5's EMM386 4.20 answers it.  The first
; buffer byte selects:
;   0 (6 bytes): WORD 0025h, DWORD far address of EMM_API
;   1 (6 bytes): DWORD physical address of the import structure, BYTE major,
;                BYTE minor version (1.00)
;   2 (2 bytes): BYTE major, BYTE minor version of EMM386 (4.20)
; Any other subfunction or byte count transfers nothing and is no error.
; ---------------------------------------------------------------------------
DEV_IOCTL_READ  PROC    NEAR
        PUSH    DS
        PUSH    SI
        PUSH    EAX
        LDS     SI,ES:[DI+0Eh]
        XOR     AX,AX
        XCHG    AX,ES:[DI+12h]                  ; AX = count; none yet
        CMP     BYTE PTR DS:[SI],2
        JA      SHORT DIR_EXIT
        JE      SHORT DIR_VER
        CMP     AX,6
        JNE     SHORT DIR_EXIT
        MOV     ES:[DI+12h],AX
        CMP     BYTE PTR DS:[SI],1
        JE      SHORT DIR_IMPORT
        MOV     WORD PTR DS:[SI],0025h
        MOV     WORD PTR DS:[SI+2],OFFSET EMM_API
        MOV     DS:[SI+4],CS
        JMP     SHORT DIR_EXIT
DIR_VER:
        CMP     AX,2
        JNE     SHORT DIR_EXIT
        MOV     ES:[DI+12h],AX
        MOV     WORD PTR DS:[SI],1404h          ; 4.20
        JMP     SHORT DIR_EXIT
DIR_IMPORT:
        MOV     EAX,CS:[GEMMIS_PHYS]
        MOV     DS:[SI],EAX
        MOV     WORD PTR DS:[SI+4],0001h        ; import version 1.00
DIR_EXIT:
        POP     EAX
        POP     SI
        POP     DS
        RET
DEV_IOCTL_READ  ENDP

; ---------------------------------------------------------------------------
; EMM_API: the entry IOCTL subfunction 0 names, called far from virtual-8086
; mode, answering as MS-DOS 5's EMM386 does.  That one refuses OFF while it
; provides upper memory or EMS is in use; this one cannot be switched off, so
; it always does.  AH = 0: AH = 0 (ON) or 2 (AUTO), CF = 1 outside AUTO as
; the Microsoft one leaves it.  AH = 1: AL = 0 (ON) or 2 (AUTO) sets the
; mode, AL = 1 (OFF) is refused with CF = 1.  AH = 2: AL = 0 reads AL = 0
; (no Weitek coprocessor), AL = 1 or 2 fails with AH = 2.  Else AH = 1, CF.
; ---------------------------------------------------------------------------
EMM_API         PROC    FAR
        CMP     AH,1
        JA      SHORT EA_WEITEK
        JE      SHORT EA_MODE
        MOV     AH,CS:[API_MODE]
        CMP     AH,2
        RET
EA_MODE:
        TEST    AL,0FDh                 ; 0 or 2, CF = 0
        JNZ     SHORT EA_FAIL
        MOV     CS:[API_MODE],AL
        RET
EA_WEITEK:
        CMP     AH,2
        JNE     SHORT EA_BAD
        CMP     AL,2
        JA      SHORT EA_BAD
        CMP     AL,1                    ; CF = 0 only for AL = 0
        CMC
        RET
EA_BAD: MOV     AH,1
EA_FAIL:
        STC
        RET
EMM_API         ENDP

; ---------------------------------------------------------------------------
; WIN_SWITCH: the virtual mode switch the 1605h broadcast hands Windows,
; called with interrupts off.  AX = 0: build the import structure and leave
; virtual-8086 mode for real mode (CF = 1: the structure cannot describe the
; EMS pages in use); AX = 1: return to virtual-8086 mode.  All registers but
; the flags come back as they were, their upper halves too: the mode switch
; itself keeps only the low 16 bits.
; ---------------------------------------------------------------------------
WIN_SWITCH      PROC    FAR
        PUSHAD
        OR      AX,AX
        JNZ     WS_ON
        CMP     BYTE PTR CS:[IN_V86_MODE],0
        JE      WS_OK
        MOV     AL,HC_EXIT_REAL
        DB      0Fh, 0Bh                        ; UD2 -> real mode, or CF = 1
        POPAD                                   ; keeps CF
        RET
WS_ON:
        CMP     BYTE PTR CS:[IN_V86_MODE],0
        JNE     WS_OK
        IN      AL,92h                          ; the A20 state Windows left
        SHR     AL,1
        AND     AL,1
        MOV     CS:[VIRT_A20],AL
        CALL    ENTER_V86_MODE
WS_OK:
        POPAD
        CLC
        RET
WIN_SWITCH      ENDP

; ---------------------------------------------------------------------------
; NEW_INT2F_EMM: AX=1605h (Windows starts) answers with WIN_SWITCH in DS:SI
; for 386 enhanced mode (DX bit 0 clear) while EMM386 is on; AX=FFA5h is the
; EMM386 presence check (BX = 'CK', CX = resident segment).
; ---------------------------------------------------------------------------
NEW_INT2F_EMM   PROC    FAR
        CMP     AX,0FFA5h
        JE      I2F_EMM_QUERY
        CMP     AX,1605h
        JE      I2F_WIN_INIT
        JMP     DWORD PTR CS:[OLD_INT2F_EMM]

I2F_EMM_QUERY:
        MOV     BX,434Bh                        ; 'CK'
        MOV     CX,CS
        IRET

I2F_WIN_INIT:
        PUSHF
        CALL    DWORD PTR CS:[OLD_INT2F_EMM]
        TEST    DX,0001h                        ; standard mode: VCPI client
        JNZ     I2F_WI_RET
        CMP     BYTE PTR CS:[IN_V86_MODE],0
        JE      I2F_WI_RET
        PUSH    CS
        POP     DS
        MOV     SI,OFFSET WIN_SWITCH
I2F_WI_RET:
        IRET
NEW_INT2F_EMM   ENDP
