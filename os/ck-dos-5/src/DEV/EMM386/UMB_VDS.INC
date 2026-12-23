; Copyright (c) 2026 C. Klukas
; SPDX-License-Identifier: MIT
;
; UMB_VDS.INC — Clean-room XMS UMB & Virtual A20 Hook (AH=03h..07h, 10h, 11h)
;               and Virtual DMA Services (VDS: INT 4Bh AX=8102h..810Ch).

; ---------------------------------------------------------------------------
; XMS Hook Entry Point (installed by patching HIMEM.SYS's 5-byte JMP SHORT)
; Intercepts:
;   AH=03h/04h Global Enable/Disable A20 -> virtual A20 via Ring-0 PTEs
;   AH=05h/06h Local  Enable/Disable A20 -> virtual A20 via Ring-0 PTEs
;   AH=07h     Query A20 State           -> virtual A20 state
;   AH=10h     Request UMB               -> EMM386 paged UMB table
;   AH=11h     Release UMB               -> EMM386 paged UMB table
; Chains all other XMS functions (00h..02h, 08h..0Fh, 88h/89h) to HIMEM.SYS,
; and A20 too while Windows has EMM386 off.  Upper memory never chains:
; HIMEM's own UMBs (D000h..DFFFh) are in the upper memory EMM386 manages
; (the page frame defaults there), so while it is off there is none.
; ---------------------------------------------------------------------------
XMS_HOOK_ENTRY  PROC    FAR
        JMP     SHORT XMS_HK_DISP
        NOP
        NOP
        NOP
XMS_HK_DISP:
        CMP     AH,10h
        JE      XMS_HK_REQ_UMB
        CMP     AH,11h
        JE      XMS_HK_REL_UMB
        CMP     BYTE PTR CS:[IN_V86_MODE],0
        JE      XMS_HK_CHAIN
        CMP     AH,03h
        JB      XMS_HK_CHAIN
        CMP     AH,07h
        JBE     XMS_HK_A20
XMS_HK_CHAIN:
        JMP     DWORD PTR CS:[OLD_XMS_NEXT]

; --- Virtual A20 via Ring-0 Hypercall (HC_SET_A20 / HC_GET_A20) ---
XMS_HK_A20:
        CMP     AH,07h
        JE      XMS_A20_QUERY
        CMP     AH,03h
        JE      XMS_A20_GEN
        CMP     AH,04h
        JE      XMS_A20_GDIS
        CMP     AH,05h
        JE      XMS_A20_LEN
        ; AH=06h: Local Disable A20
        CMP     WORD PTR CS:[A20_LOCAL_CNT],0
        JE      XMS_A20_OK
        DEC     WORD PTR CS:[A20_LOCAL_CNT]
        JMP     SHORT XMS_A20_APPLY
XMS_A20_LEN:
        INC     WORD PTR CS:[A20_LOCAL_CNT]
        JMP     SHORT XMS_A20_APPLY
XMS_A20_GEN:
        MOV     BYTE PTR CS:[A20_GLOB_FLAG],1
        JMP     SHORT XMS_A20_APPLY
XMS_A20_GDIS:
        MOV     BYTE PTR CS:[A20_GLOB_FLAG],0
XMS_A20_APPLY:
        PUSH    BX
        XOR     BL,BL
        CMP     BYTE PTR CS:[A20_GLOB_FLAG],0
        JNE     XMS_A20_ON
        CMP     WORD PTR CS:[A20_LOCAL_CNT],0
        JE      XMS_A20_CALL
XMS_A20_ON:
        MOV     BL,1
XMS_A20_CALL:
        MOV     AL,HC_SET_A20
        DB      0Fh, 0Bh                ; UD2 -> Ring-0 hypercall
        POP     BX
XMS_A20_OK:
        MOV     AX,1
        XOR     BL,BL
        RET
XMS_A20_QUERY:
        MOV     AL,HC_GET_A20
        DB      0Fh, 0Bh                ; UD2 -> AL = virtual A20 (0/1)
        XOR     AH,AH
        XOR     BL,BL
        RET

; --- AH=10h: Request UMB (DX = size in paragraphs) ---
; Output: AX=1, BX=seg, DX=actual paras; or AX=0, BL=B0h/B1h, DX=largest
XMS_HK_REQ_UMB:
        CMP     BYTE PTR CS:[OPT_UMB_EN],0
        JE      UMB_NONE
        CMP     BYTE PTR CS:[IN_V86_MODE],0
        JE      UMB_NONE
        PUSH    SI
        PUSH    CX
        PUSH    DI
        MOV     SI,OFFSET UMB_LIST
        MOV     CX,MAX_UMB_BLOCKS
        XOR     DI,DI                   ; DI = largest free block size
        XOR     BX,BX                   ; BX = best-fit slot ptr (0=none)
URU_SCAN:
        CMP     BYTE PTR CS:[SI],1      ; 1 = free UMB block
        JNE     URU_NX
        MOV     AX,CS:[SI+4]            ; size in paras
        CMP     AX,DI
        JBE     URU_CHK_FIT
        MOV     DI,AX
URU_CHK_FIT:
        CMP     AX,DX
        JB      URU_NX
        ; Fits! Take first/smallest fitting block
        OR      BX,BX
        JZ      URU_TAKE
        PUSH    AX
        MOV     AX,CS:[BX+4]
        CMP     CS:[SI+4],AX
        POP     AX
        JAE     URU_NX
URU_TAKE:
        MOV     BX,SI
URU_NX:
        ADD     SI,6
        LOOP    URU_SCAN

        OR      BX,BX
        JNZ     URU_ALLOC
        ; Failed: DX = largest free (DI)
        MOV     DX,DI
        XOR     AX,AX
        MOV     BL,0B1h                 ; no UMBs available
        OR      DI,DI
        JZ      URU_POP_RET
        MOV     BL,0B0h                 ; smaller UMB available
        JMP     SHORT URU_POP_RET

URU_ALLOC:
        ; Allocate entire block (or split if >= 8 paras remain)
        MOV     AX,CS:[BX+4]            ; block size
        SUB     AX,DX
        CMP     AX,8
        JB      URU_WHOLE
        ; Try to find an empty slot for the remainder
        MOV     SI,OFFSET UMB_LIST
        MOV     CX,MAX_UMB_BLOCKS
URU_FEMPTY:
        CMP     BYTE PTR CS:[SI],0
        JE      URU_SPLIT
        ADD     SI,6
        LOOP    URU_FEMPTY
        JMP     SHORT URU_WHOLE
URU_SPLIT:
        MOV     BYTE PTR CS:[SI],1      ; free remainder
        MOV     CX,CS:[BX+2]
        ADD     CX,DX
        MOV     CS:[SI+2],CX            ; remainder seg
        MOV     CS:[SI+4],AX            ; remainder paras
        MOV     CS:[BX+4],DX            ; shrunk allocated block size
URU_WHOLE:
        MOV     BYTE PTR CS:[BX],2      ; state = allocated
        MOV     DX,CS:[BX+4]            ; actual paras
        MOV     BX,CS:[BX+2]            ; segment
        MOV     AX,1
        JMP     SHORT URU_POP_RET

UMB_NONE:
        XOR     AX,AX
        XOR     DX,DX
        MOV     BL,0B1h
        RET

URU_POP_RET:
        POP     DI
        POP     CX
        POP     SI
        RET

; --- AH=11h: Release UMB (DX = segment) ---
XMS_HK_REL_UMB:
        PUSH    SI
        PUSH    CX
        MOV     SI,OFFSET UMB_LIST
        MOV     CX,MAX_UMB_BLOCKS
XRU_LP:
        CMP     BYTE PTR CS:[SI],2
        JNE     XRU_NX
        CMP     CS:[SI+2],DX
        JE      XRU_FOUND
XRU_NX:
        ADD     SI,6
        LOOP    XRU_LP
        XOR     AX,AX
        MOV     BL,0B2h                 ; invalid UMB segment
        POP     CX
        POP     SI
        RET
XRU_FOUND:
        MOV     BYTE PTR CS:[SI],1      ; mark free
        MOV     AX,1
        XOR     BL,BL
        POP     CX
        POP     SI
        RET
XMS_HOOK_ENTRY  ENDP

; ---------------------------------------------------------------------------
; PM_VDS_DISPATCH: Clean-room Virtual DMA Services (INT 4Bh AX=8102h..810Ch)
; Runs in Ring-0 Monitor (DS=SEL_R0_DATA16, ES=SEL_FLAT_DATA, BP -> frame).
; ---------------------------------------------------------------------------
PM_VDS_DISPATCH:
        MOV     AL,BYTE PTR SS:[BP+FR_EAX]
        CMP     AL,02h
        JE      VDS_02_VER
        CMP     AL,03h
        JE      VDS_03_LOCK
        CMP     AL,04h
        JE      VDS_04_UNLOCK
        CMP     AL,05h
        JE      VDS_05_SGLOCK
        CMP     AL,06h
        JE      VDS_06_SGUNLOCK
        CMP     AL,07h
        JE      VDS_07_REQBUF
        CMP     AL,08h
        JE      VDS_08_RELBUF
        CMP     AL,09h
        JE      VDS_09_COPYIN
        CMP     AL,0Ah
        JE      VDS_0A_COPYOUT
        CMP     AL,0Bh
        JE      VDS_0B_DISAUTO
        CMP     AL,0Ch
        JE      VDS_0C_ENAUTO
        ; Unsupported subfunction
        MOV     AL,0Fh
        JMP     VDS_ERR

VDS_OK:
        AND     WORD PTR SS:[BP+FR_EFLAGS], NOT 0001h
        JMP     V86_RETURN
VDS_ERR:
        MOV     BYTE PTR SS:[BP+FR_EAX],AL
        OR      WORD PTR SS:[BP+FR_EFLAGS], 0001h
        JMP     V86_RETURN

; Helper: translate linear address EAX (< 4MB) via PT0 -> physical addr in EAX
VDS_LIN_TO_PHYS PROC    NEAR
        PUSH    EBX
        MOV     EBX,EAX
        SHR     EBX,12
        CMP     EBX,1024
        JAE     VL2P_ID
        SHL     EBX,2
        ADD     EBX,[PT0_PHYS]
        MOV     EBX,ES:[EBX]
        AND     EBX,0FFFFF000h
        AND     EAX,0FFFh
        OR      EAX,EBX
VL2P_ID:
        POP     EBX
        RET
VDS_LIN_TO_PHYS ENDP

; --- 8102h: Get VDS Version ---
VDS_02_VER:
        MOV     WORD PTR SS:[BP+FR_EAX],0100h   ; VDS 1.00
        MOV     WORD PTR SS:[BP+FR_EBX],0001h   ; product #
        MOV     WORD PTR SS:[BP+FR_ECX],0001h   ; revision #
        MOV     WORD PTR SS:[BP+FR_ESI],0000h   ; max DMA buffer high
        MOV     WORD PTR SS:[BP+FR_EDI],4000h   ; max DMA buffer = 16 KB
        MOV     WORD PTR SS:[BP+FR_EDX],0000h   ; flags
        JMP     VDS_OK

; VDS_DDS: EDI = the client's DDS (ES:DI), EAX = its region's linear
; address, ECX = its size
VDS_DDS PROC    NEAR
        MOVZX   EDI,WORD PTR SS:[BP+FR_V86_ES]
        SHL     EDI,4
        MOVZX   EAX,WORD PTR SS:[BP+FR_EDI]
        ADD     EDI,EAX
        MOVZX   EAX,WORD PTR ES:[EDI+08h]
        SHL     EAX,4
        ADD     EAX,ES:[EDI+04h]
        MOV     ECX,ES:[EDI+00h]
        RET
VDS_DDS ENDP

; VDS_COPY: ECX bytes from linear ESI to linear EDX
VDS_COPY PROC   NEAR
VCP_LP: OR      ECX,ECX
        JZ      VCP_DN
        MOV     AL,ES:[ESI]
        MOV     ES:[EDX],AL
        INC     ESI
        INC     EDX
        DEC     ECX
        JMP     SHORT VCP_LP
VCP_DN: RET
VDS_COPY ENDP

; --- 8103h: Lock DMA Buffer Region (ES:DI -> DDS 16B, DX = flags) ---
; The region is locked in place when it is physically contiguous, below
; 16 MB and within the 64K/128K boundary DX bit 4/5 asks for. Otherwise
; the DMA buffer takes it (DX bit 1: with the region's data) unless DX
; bit 2 forbids that: then AL = 01h (not contiguous) or 02h (boundary)
; with the usable length in the DDS's size.
VDS_03_LOCK:
        CALL    VDS_DDS
        MOV     EBX,EAX                 ; EBX = linear start
        CALL    VDS_LIN_TO_PHYS
        MOV     ESI,EAX                 ; ESI = physical start
        MOV     ES:[EDI+0Ch],EAX
        MOV     WORD PTR ES:[EDI+0Ah],0
        MOV     EDX,EBX                 ; EDX = contiguous length
        AND     EDX,0FFFh
        NEG     EDX
        ADD     EDX,1000h
V03_WALK:
        CMP     EDX,ECX
        JAE     V03_CONTIG
        MOV     EAX,EBX
        ADD     EAX,EDX
        CALL    VDS_LIN_TO_PHYS
        SUB     EAX,ESI
        CMP     EAX,EDX
        JNE     V03_SPLIT
        ADD     EDX,1000h
        JMP     V03_WALK
V03_CONTIG:
        MOV     EDX,ECX
        MOV     EAX,ESI
        ADD     EAX,ECX
        DEC     EAX
        SHR     EAX,24                  ; ISA DMA reaches 16 MB
        JNZ     V03_SPLIT
        MOV     EAX,0FFFFh              ; DX bit 4: no 64K crossing
        TEST    BYTE PTR SS:[BP+FR_EDX],10h
        JNZ     V03_BOUND
        MOV     EAX,1FFFFh              ; DX bit 5: no 128K crossing
        TEST    BYTE PTR SS:[BP+FR_EDX],20h
        JZ      V03_OK
V03_BOUND:
        MOV     EDX,ESI
        AND     EDX,EAX
        SUB     EAX,EDX
        INC     EAX                     ; room up to the boundary
        CMP     ECX,EAX
        JBE     V03_OK
        MOV     EDX,EAX
        MOV     AL,02h
        JMP     SHORT V03_FAIL
V03_SPLIT:
        MOV     AL,01h
V03_FAIL:
        TEST    BYTE PTR SS:[BP+FR_EDX],04h
        JZ      V03_BUFFER
        MOV     ES:[EDI+00h],EDX        ; the length that would do
        JMP     VDS_ERR
V03_BUFFER:
        MOV     AL,05h                  ; region too large for the buffer
        CMP     ECX,DMABUF_SIZE
        JA      VDS_ERR
        MOV     AL,04h                  ; no buffer available
        CMP     BYTE PTR [VDS_BUF_BUSY],0
        JNE     VDS_ERR
        MOV     BYTE PTR [VDS_BUF_BUSY],1
        MOV     WORD PTR ES:[EDI+0Ah],1
        MOV     EDX,[DMABUF_PHYS]
        MOV     ES:[EDI+0Ch],EDX
        TEST    BYTE PTR SS:[BP+FR_EDX],02h
        JZ      V03_OK
        MOV     ESI,EBX
        CALL    VDS_COPY
V03_OK: JMP     VDS_OK

; --- 8104h: Unlock DMA Buffer Region (DX bit 1: copy the buffer back) ---
VDS_04_UNLOCK:
        CALL    VDS_DDS
        CMP     WORD PTR ES:[EDI+0Ah],0
        JE      V03_OK
        MOV     BYTE PTR [VDS_BUF_BUSY],0
        TEST    BYTE PTR SS:[BP+FR_EDX],02h
        JZ      V03_OK
        MOV     EDX,EAX
        MOV     ESI,[DMABUF_PHYS]
        CALL    VDS_COPY
        JMP     VDS_OK

; --- 8105h: Scatter/Gather Lock Region ---
VDS_05_SGLOCK:
        CALL    VDS_DDS                 ; EAX = start linear, ECX = size
        ; Emit 1 entry per 4KB page (or coalesce contiguous physical pages)
        MOV     DX,ES:[EDI+0Ch]         ; available entries
        XOR     BX,BX                   ; entries written
        MOV     ESI,EDI
        ADD     ESI,10h                 ; first SG entry
V05_LP:
        OR      ECX,ECX
        JZ      V05_DN
        CMP     BX,DX
        JAE     V05_OVERFLOW
        PUSH    EAX
        CALL    VDS_LIN_TO_PHYS         ; phys of current page
        MOV     [EBP_TMP_PHYS],EAX
        POP     EAX
        ; bytes remaining in this 4KB page
        MOV     EDX,1000h
        PUSH    EAX
        AND     EAX,0FFFh
        SUB     EDX,EAX
        POP     EAX
        CMP     EDX,ECX
        JBE     V05_CHUNK
        MOV     EDX,ECX
V05_CHUNK:
        PUSH    EBX
        MOV     EBX,[EBP_TMP_PHYS]
        MOV     ES:[ESI],EBX
        MOV     ES:[ESI+4],EDX
        POP     EBX
        ADD     ESI,8
        INC     BX
        ADD     EAX,EDX
        SUB     ECX,EDX
        MOV     DX,ES:[EDI+0Ch]
        JMP     SHORT V05_LP
V05_DN:
        MOV     ES:[EDI+0Eh],BX         ; entries used
        JMP     VDS_OK
V05_OVERFLOW:
        MOV     AL,09h                  ; too many regions for table
        JMP     VDS_ERR

; --- 8106h: Scatter/Gather Unlock ---
VDS_06_SGUNLOCK:
        JMP     VDS_OK

; --- 8107h: Request DMA Buffer (16 KB contiguous bounce buffer in EMB) ---
VDS_07_REQBUF:
        CALL    VDS_DDS
        CMP     ECX,DMABUF_SIZE
        JA      V07_TOOBIG
        CMP     BYTE PTR [VDS_BUF_BUSY],0
        JNE     V07_BUSY
        MOV     BYTE PTR [VDS_BUF_BUSY],1
        MOV     WORD PTR ES:[EDI+0Ah],1 ; buffer_id = 1
        MOV     EAX,[DMABUF_PHYS]
        MOV     ES:[EDI+0Ch],EAX
        JMP     VDS_OK
V07_TOOBIG:
        MOV     AL,05h
        JMP     VDS_ERR
V07_BUSY:
        MOV     AL,06h
        JMP     VDS_ERR

; --- 8108h: Release DMA Buffer ---
VDS_08_RELBUF:
        MOV     BYTE PTR [VDS_BUF_BUSY],0
        JMP     VDS_OK

; --- 8109h / 810Ah: Copy Into / Out of DMA Buffer ---
VDS_09_COPYIN:
        MOV     BL,0
        JMP     SHORT VDS_COPY_COMMON
VDS_0A_COPYOUT:
        MOV     BL,1
VDS_COPY_COMMON:
        CALL    VDS_DDS
        MOV     ESI,EAX                 ; client linear addr
        MOV     EDX,[DMABUF_PHYS]
        MOV     EAX,SS:[BP+FR_EBX]      ; BX:CX = offset in the buffer
        SHL     EAX,16
        MOV     AX,WORD PTR SS:[BP+FR_ECX]
        ADD     EDX,EAX
        OR      BL,BL
        JZ      VDS_CP_IN
        XCHG    ESI,EDX                 ; copy out
VDS_CP_IN:
        CALL    VDS_COPY
        JMP     VDS_OK

VDS_0B_DISAUTO:
VDS_0C_ENAUTO:
        JMP     VDS_OK
