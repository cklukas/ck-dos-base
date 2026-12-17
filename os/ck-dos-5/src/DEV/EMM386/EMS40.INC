; Copyright (c) 2026 C. Klukas
; SPDX-License-Identifier: MIT
;
; EMS40.INC — Clean-room LIM EMS 4.0 implementation (INT 67h AH=40h..5Dh)
;             and shared 4 KB / 16 KB physical page pool allocator.
;
; Runs inside Ring-0 Monitor (CS=SEL_R0_CODE16, DS=SEL_R0_DATA16,
; ES=SEL_FLAT_DATA, SS=SEL_R0_STACK, BP -> unified Ring-0 V86 frame).

; ---------------------------------------------------------------------------
; Shared 4 KB Pool Bitmap Helpers
;   POOL_BITMAP[1024]: bit i = 0 (free), 1 (allocated)
;   EMS allocates 4 contiguous aligned 4 KB pages from bottom up;
;   VCPI allocates single 4 KB pages from top down to prevent fragmentation.
; ---------------------------------------------------------------------------

; Allocate 1 single 4 KB page from top down (for VCPI DE04h).
; Output: CF=0, EDX = physical address; or CF=1 if out of memory.
POOL_ALLOC_4K_TOP PROC  NEAR
        PUSH    EAX
        PUSH    EBX
        PUSH    ECX
        CMP     WORD PTR [POOL_FREE_4K],0
        JE      PA4T_FAIL
        MOV     CX,[POOL_TOTAL_4K]
        DEC     CX
PA4T_LP:
        MOV     BX,CX
        SHR     BX,3
        MOV     AL,CL
        AND     AL,7
        MOV     AH,1
        PUSH    CX
        MOV     CL,AL
        SHL     AH,CL
        POP     CX
        TEST    BYTE PTR [POOL_BITMAP+BX],AH
        JZ      PA4T_FOUND
        OR      CX,CX
        JZ      PA4T_FAIL
        DEC     CX
        JMP     SHORT PA4T_LP
PA4T_FOUND:
        OR      BYTE PTR [POOL_BITMAP+BX],AH
        DEC     WORD PTR [POOL_FREE_4K]
        MOVZX   EDX,CX
        SHL     EDX,12
        ADD     EDX,[POOL_FREE_BASE]
        CLC
        JMP     SHORT PA4T_RET
PA4T_FAIL:
        STC
PA4T_RET:
        POP     ECX
        POP     EBX
        POP     EAX
        RET
POOL_ALLOC_4K_TOP ENDP

; Free 1 single 4 KB page at EDX (for VCPI DE05h).
; Output: CF=0 if freed, CF=1 if invalid or not allocated.
POOL_FREE_4K_ADDR PROC  NEAR
        PUSH    EAX
        PUSH    EBX
        PUSH    ECX
        TEST    EDX,0FFFh
        JNZ     PF4A_FAIL
        CMP     EDX,[POOL_FREE_BASE]
        JB      PF4A_FAIL
        MOV     EAX,EDX
        SUB     EAX,[POOL_FREE_BASE]
        SHR     EAX,12
        MOVZX   ECX,WORD PTR [POOL_TOTAL_4K]
        CMP     EAX,ECX
        JAE     PF4A_FAIL
        MOV     BX,AX
        SHR     BX,3
        MOV     CL,AL
        AND     CL,7
        MOV     AH,1
        SHL     AH,CL
        TEST    BYTE PTR [POOL_BITMAP+BX],AH
        JZ      PF4A_FAIL
        NOT     AH
        AND     BYTE PTR [POOL_BITMAP+BX],AH
        INC     WORD PTR [POOL_FREE_4K]
        CLC
        JMP     SHORT PF4A_RET
PF4A_FAIL:
        STC
PF4A_RET:
        POP     ECX
        POP     EBX
        POP     EAX
        RET
POOL_FREE_4K_ADDR ENDP

; Allocate 16 KB (4 contiguous 4 KB pages aligned to 4) from bottom up.
; Output: CF=0, EDX = physical base address; or CF=1 if none available.
POOL_ALLOC_16K  PROC    NEAR
        PUSH    EAX
        PUSH    EBX
        PUSH    ECX
        CMP     WORD PTR [POOL_FREE_4K],4
        JB      PA16_FAIL
        ; Scan nibble-by-nibble (4 bits = 4 x 4 KB pages = 16 KB)
        MOV     AX,[POOL_TOTAL_4K]
        SHR     AX,2                    ; total 16 KB nibbles
        XOR     CX,CX
PA16_LP:
        CMP     CX,AX
        JAE     PA16_FAIL
        MOV     BX,CX
        SHR     BX,1                    ; byte offset in POOL_BITMAP
        MOV     DL,0Fh                  ; low nibble if CX even
        TEST    CL,1
        JZ      PA16_CHK
        MOV     DL,0F0h                 ; high nibble if CX odd
PA16_CHK:
        TEST    BYTE PTR [POOL_BITMAP+BX],DL
        JZ      PA16_FOUND
        INC     CX
        JMP     SHORT PA16_LP
PA16_FOUND:
        OR      BYTE PTR [POOL_BITMAP+BX],DL
        SUB     WORD PTR [POOL_FREE_4K],4
        MOVZX   EDX,CX
        SHL     EDX,14                  ; * 16384
        ADD     EDX,[POOL_FREE_BASE]
        CLC
        JMP     SHORT PA16_RET
PA16_FAIL:
        STC
PA16_RET:
        POP     ECX
        POP     EBX
        POP     EAX
        RET
POOL_ALLOC_16K  ENDP

; Free 16 KB block at EDX.
POOL_FREE_16K   PROC    NEAR
        PUSH    EAX
        PUSH    EBX
        PUSH    ECX
        MOV     EAX,EDX
        SUB     EAX,[POOL_FREE_BASE]
        SHR     EAX,14                  ; nibble index
        MOV     BX,AX
        SHR     BX,1
        MOV     DL,0Fh
        TEST    AL,1
        JZ      PF16_CLR
        MOV     DL,0F0h
PF16_CLR:
        NOT     DL
        AND     BYTE PTR [POOL_BITMAP+BX],DL
        ADD     WORD PTR [POOL_FREE_4K],4
        POP     ECX
        POP     EBX
        POP     EAX
        RET
POOL_FREE_16K   ENDP

; Count currently free 16 KB EMS blocks -> returns count in AX.
POOL_COUNT_FREE_16K PROC NEAR
        PUSH    BX
        PUSH    CX
        PUSH    DX
        XOR     AX,AX
        MOV     DX,[POOL_TOTAL_4K]
        SHR     DX,2
        XOR     CX,CX
PC16_LP:
        CMP     CX,DX
        JAE     PC16_DONE
        MOV     BX,CX
        SHR     BX,1
        TEST    CL,1
        JNZ     PC16_HI
        TEST    BYTE PTR [POOL_BITMAP+BX],0Fh
        JMP     SHORT PC16_TST
PC16_HI:
        TEST    BYTE PTR [POOL_BITMAP+BX],0F0h
PC16_TST:
        JNZ     PC16_NX
        INC     AX
PC16_NX:
        INC     CX
        JMP     SHORT PC16_LP
PC16_DONE:
        ; Cap by configured MAX_EMS_ALLOWED_16K
        CMP     AX,[EMS_MAX_16K]
        JBE     PC16_RET
        MOV     AX,[EMS_MAX_16K]
PC16_RET:
        POP     DX
        POP     CX
        POP     BX
        RET
POOL_COUNT_FREE_16K ENDP

; ---------------------------------------------------------------------------
; EMS Page Slot Helpers (in locked EMB at EMSOWN / EMSLOG / EMSPHY)
; ---------------------------------------------------------------------------

; Validate handle DX: CF=0 if valid & open (DX < MAX_EMS_HANDLES), else CF=1
EMS_CHECK_HDL   PROC    NEAR
        CMP     DX,MAX_EMS_HANDLES
        JAE     ECH_BAD
        PUSH    BX
        MOV     BX,DX
        CMP     BYTE PTR [EMS_HDL_ACTIVE+BX],0
        POP     BX
        JE      ECH_BAD
        CLC
        RET
ECH_BAD:
        STC
        RET
EMS_CHECK_HDL   ENDP

; Find slot for (DX=handle, BX=logical_page).
; Output: CF=0, AX=slot index (0..EMS_MAX_SLOTS-1); or CF=1 if not found.
EMS_FIND_SLOT   PROC    NEAR
        PUSH    ECX
        PUSH    ESI
        PUSH    EDI
        MOV     ESI,[EMSOWN_PHYS]
        MOV     EDI,[EMSLOG_PHYS]
        XOR     ECX,ECX
        MOVZX   EAX,WORD PTR [EMS_MAX_SLOTS]
EFS_LP:
        CMP     ECX,EAX
        JAE     EFS_FAIL
        CMP     WORD PTR ES:[ESI],DX
        JNE     EFS_NX
        CMP     WORD PTR ES:[EDI],BX
        JE      EFS_OK
EFS_NX:
        ADD     ESI,2
        ADD     EDI,2
        INC     ECX
        JMP     SHORT EFS_LP
EFS_OK:
        MOV     AX,CX
        CLC
        JMP     SHORT EFS_RET
EFS_FAIL:
        STC
EFS_RET:
        POP     EDI
        POP     ESI
        POP     ECX
        RET
EMS_FIND_SLOT   ENDP

; Find a free EMS slot (EMSOWN == FFFFh). Output: CF=0, AX=slot; CF=1 none.
EMS_ALLOC_SLOT  PROC    NEAR
        PUSH    ECX
        PUSH    ESI
        MOV     ESI,[EMSOWN_PHYS]
        XOR     ECX,ECX
        MOVZX   EAX,WORD PTR [EMS_MAX_SLOTS]
EAS_LP:
        CMP     ECX,EAX
        JAE     EAS_FAIL
        CMP     WORD PTR ES:[ESI],0FFFFh
        JE      EAS_OK
        ADD     ESI,2
        INC     ECX
        JMP     SHORT EAS_LP
EAS_OK:
        MOV     AX,CX
        CLC
        JMP     SHORT EAS_RET
EAS_FAIL:
        STC
EAS_RET:
        POP     ESI
        POP     ECX
        RET
EMS_ALLOC_SLOT  ENDP

; Map physical page AL (0..3) in EMS page frame to slot BX (or FFFFh = unmap).
; Updates EMS_CUR_MAP[AL] and Page Table 0 PTEs + flushes TLB.
EMS_MAP_PHYS    PROC    NEAR
        PUSH    EAX
        PUSH    EBX
        PUSH    ECX
        PUSH    EDX
        PUSH    EDI
        MOVZX   EAX,AL
        CMP     AL,MAX_MAP_PAGES
        JAE     EMP_RET
        CMP     WORD PTR [EMS_FRAME_SEG],0
        JE      EMP_RET
        MOV     DI,AX
        SHL     DI,1
        MOV     [EMS_CUR_MAP+DI],BX

        ; Compute first PTE index in PT0 = (EMS_FRAME_SEG >> 8) + AL * 4
        MOVZX   ECX,WORD PTR [EMS_FRAME_SEG]
        SHR     ECX,8
        SHL     EAX,2
        ADD     ECX,EAX                 ; ECX = first 4KB PTE index
        MOV     EDI,ECX
        SHL     EDI,2
        ADD     EDI,[PT0_PHYS]

        CMP     BX,0FFFFh
        JE      EMP_UNMAP
        MOVZX   EDX,BX
        SHL     EDX,2
        ADD     EDX,[EMSPHY_PHYS]
        MOV     EDX,ES:[EDX]            ; EDX = physical 16KB base
        JMP     SHORT EMP_WRITE
EMP_UNMAP:
        MOV     EDX,ECX
        SHL     EDX,12                  ; identity physical address
EMP_WRITE:
        OR      EDX,PTE_URW
        MOV     CX,4
EMP_LP:
        MOV     ES:[EDI],EDX
        ADD     EDI,4
        ADD     EDX,1000h
        LOOP    EMP_LP
        CALL    FLUSH_TLB
EMP_RET:
        POP     EDI
        POP     EDX
        POP     ECX
        POP     EBX
        POP     EAX
        RET
EMS_MAP_PHYS    ENDP

; ---------------------------------------------------------------------------
; PM_INT67_DISPATCH: Master Ring-0 INT 67h Dispatcher (EMS 4.0 + VCPI 1.0)
; ---------------------------------------------------------------------------
PM_INT67_DISPATCH:
        MOV     AX,WORD PTR SS:[BP+FR_EAX]
        CMP     AH,0DEh                 ; VCPI 1.0 (DE00h..DE0Ch)?
        JNE     EMS_CHECK_NOEMS
        CMP     BYTE PTR [OPT_NOVCPI],0
        JNE     EMS_BAD_FUNC
        JMP     PM_VCPI_V86_DISPATCH

EMS_CHECK_NOEMS:
        CMP     BYTE PTR [OPT_NOEMS],0
        JE      EMS_DISPATCH_AH
        ; Under NOEMS, EMS functions 40h..5Dh are unavailable except minimal status
        JMP     EMS_BAD_FUNC

EMS_DISPATCH_AH:
        CMP     AH,40h
        JB      EMS_BAD_FUNC
        CMP     AH,5Dh
        JA      EMS_BAD_FUNC
        MOVZX   BX,AH
        SUB     BX,40h
        SHL     BX,1
        JMP     WORD PTR [EMS_JMP_TAB+BX]

EMS_JMP_TAB     DW      OFFSET EMS_40_STATUS
                DW      OFFSET EMS_41_FRAME
                DW      OFFSET EMS_42_UNALLOC
                DW      OFFSET EMS_43_ALLOC
                DW      OFFSET EMS_44_MAP
                DW      OFFSET EMS_45_DEALLOC
                DW      OFFSET EMS_46_VERSION
                DW      OFFSET EMS_47_SAVE_MAP
                DW      OFFSET EMS_48_REST_MAP
                DW      OFFSET EMS_BAD_FUNC     ; 49h reserved
                DW      OFFSET EMS_BAD_FUNC     ; 4Ah reserved
                DW      OFFSET EMS_4B_HDL_CNT
                DW      OFFSET EMS_4C_HDL_PAGES
                DW      OFFSET EMS_4D_ALL_PAGES
                DW      OFFSET EMS_4E_PAGE_MAP
                DW      OFFSET EMS_4F_PART_MAP
                DW      OFFSET EMS_50_MAP_MULTI
                DW      OFFSET EMS_51_REALLOC
                DW      OFFSET EMS_52_HDL_ATTR
                DW      OFFSET EMS_53_HDL_NAME
                DW      OFFSET EMS_54_HDL_DIR
                DW      OFFSET EMS_55_MAP_JMP
                DW      OFFSET EMS_56_MAP_CALL
                DW      OFFSET EMS_57_MOVE_EXCH
                DW      OFFSET EMS_58_MAP_ARR
                DW      OFFSET EMS_59_HW_INFO
                DW      OFFSET EMS_5A_ALLOC_RAW
                DW      OFFSET EMS_5B_ALT_MAP
                DW      OFFSET EMS_5C_WARM_BOOT
                DW      OFFSET EMS_5D_OS_FUNC

EMS_RET_OK:
        XOR     AL,AL
EMS_RET_CODE:
        MOV     BYTE PTR SS:[BP+FR_EAX+1],AL
        JMP     V86_RETURN

EMS_BAD_FUNC:
        MOV     AL,84h                  ; undefined function
        JMP     SHORT EMS_RET_CODE
EMS_BAD_SUBFUNC:
        MOV     AL,8Fh                  ; undefined subfunction
        JMP     SHORT EMS_RET_CODE
EMS_BAD_HDL:
        MOV     AL,83h                  ; handle not found
        JMP     SHORT EMS_RET_CODE
EMS_NO_MEM:
        MOV     AL,87h                  ; not enough total/free pages
        JMP     SHORT EMS_RET_CODE
EMS_NO_FREE_MEM:
        MOV     AL,88h                  ; not enough unallocated pages
        JMP     SHORT EMS_RET_CODE
EMS_ZERO_PAGES:
        MOV     AL,89h                  ; zero pages requested (43h)
        JMP     SHORT EMS_RET_CODE
EMS_BAD_LOG:
        MOV     AL,8Ah                  ; logical page out of range
        JMP     SHORT EMS_RET_CODE
EMS_BAD_PHYS:
        MOV     AL,8Bh                  ; physical page out of range
        JMP     SHORT EMS_RET_CODE

; --- 40h: Get Status ---
EMS_40_STATUS:
        JMP     SHORT EMS_RET_OK

; --- 41h: Get Page Frame Segment ---
EMS_41_FRAME:
        MOV     AX,[EMS_FRAME_SEG]
        OR      AX,AX
        JZ      EMS_BAD_PHYS
        MOV     WORD PTR SS:[BP+FR_EBX],AX
        JMP     SHORT EMS_RET_OK

; --- 42h: Get Unallocated Page Count ---
EMS_42_UNALLOC:
        CALL    POOL_COUNT_FREE_16K
        MOV     WORD PTR SS:[BP+FR_EBX],AX
        MOV     AX,[EMS_TOTAL_16K]
        MOV     WORD PTR SS:[BP+FR_EDX],AX
        JMP     SHORT EMS_RET_OK

; --- 43h: Allocate Pages (BX=count -> DX=handle) ---
EMS_43_ALLOC:
        MOV     CX,WORD PTR SS:[BP+FR_EBX]
        OR      CX,CX
        JZ      EMS_ZERO_PAGES
        JMP     SHORT EMS_ALLOC_COMMON

; --- 5Ah: Allocate Standard/Raw Pages (AL=0/1, BX=count [0 OK!] -> DX=handle) ---
EMS_5A_ALLOC_RAW:
        CMP     AL,1
        JA      EMS_BAD_SUBFUNC
        MOV     CX,WORD PTR SS:[BP+FR_EBX]

EMS_ALLOC_COMMON:
        CMP     CX,[EMS_TOTAL_16K]
        JA      EMS_NO_MEM
        CALL    POOL_COUNT_FREE_16K
        CMP     CX,AX
        JA      EMS_NO_FREE_MEM

        ; Find free handle slot 1..MAX_EMS_HANDLES-1
        MOV     DX,1
E43_FHDL:
        CMP     DX,MAX_EMS_HANDLES
        JAE     E43_NO_HDLS
        MOV     BX,DX
        CMP     BYTE PTR [EMS_HDL_ACTIVE+BX],0
        JE      E43_GOT_HDL
        INC     DX
        JMP     SHORT E43_FHDL
E43_NO_HDLS:
        MOV     AL,85h                  ; no free handles
        JMP     EMS_RET_CODE

E43_GOT_HDL:
        MOV     BYTE PTR [EMS_HDL_ACTIVE+BX],1
        MOV     SI,DX
        SHL     SI,1
        MOV     [EMS_HDL_PAGES+SI],CX
        ; Clear 8-byte handle name
        MOV     DI,DX
        SHL     DI,3
        XOR     EAX,EAX
        MOV     DWORD PTR [EMS_HDL_NAME+DI],EAX
        MOV     DWORD PTR [EMS_HDL_NAME+DI+4],EAX

        ; Allocate CX 16KB pages
        XOR     SI,SI                   ; SI = logical page index 0..CX-1
E43_PG_LP:
        CMP     SI,CX
        JAE     E43_DONE
        CALL    EMS_ALLOC_SLOT          ; AX = slot
        JC      E43_ROLLBACK
        PUSH    EDX                     ; save handle in DX
        CALL    POOL_ALLOC_16K          ; EDX = phys addr
        MOV     EDI,EDX                 ; EDI = phys addr
        POP     EDX                     ; DX = handle
        JC      E43_ROLLBACK
        MOVZX   EBX,AX
        SHL     EBX,1
        PUSH    ESI
        MOV     ESI,[EMSOWN_PHYS]
        ADD     ESI,EBX
        MOV     WORD PTR ES:[ESI],DX
        POP     ESI
        PUSH    EDI
        MOV     EDI,[EMSLOG_PHYS]
        ADD     EDI,EBX
        MOV     WORD PTR ES:[EDI],SI
        POP     EDI
        SHL     EBX,1                   ; slot * 4
        PUSH    ESI
        MOV     ESI,[EMSPHY_PHYS]
        ADD     ESI,EBX
        MOV     DWORD PTR ES:[ESI],EDI
        POP     ESI
        INC     SI
        JMP     SHORT E43_PG_LP

E43_DONE:
        MOV     WORD PTR SS:[BP+FR_EDX],DX
        JMP     EMS_RET_OK

E43_ROLLBACK:
        CALL    EMS_FREE_HDL_INTERNAL
        JMP     EMS_NO_FREE_MEM

; Internal: free all pages and close handle DX (if DX != 0)
EMS_FREE_HDL_INTERNAL PROC NEAR
        PUSH    EAX
        PUSH    EBX
        PUSH    ECX
        PUSH    EDX
        PUSH    ESI
        PUSH    EDI
        ; Unmap any frame page currently pointing to this handle's slots
        MOV     ESI,[EMSOWN_PHYS]
        XOR     ECX,ECX
        MOVZX   EAX,WORD PTR [EMS_MAX_SLOTS]
EFHI_LP:
        CMP     ECX,EAX
        JAE     EFHI_CLR_HDL
        CMP     WORD PTR ES:[ESI],DX
        JNE     EFHI_NX
        ; Check if CX is currently mapped in any frame slot
        PUSH    AX
        XOR     BL,BL
EFHI_UM:
        MOVZX   DI,BL
        SHL     DI,1
        CMP     [EMS_CUR_MAP+DI],CX
        JNE     EFHI_UM_NX
        PUSH    BX
        MOV     AL,BL
        MOV     BX,0FFFFh
        CALL    EMS_MAP_PHYS
        POP     BX
EFHI_UM_NX:
        INC     BL
        CMP     BL,MAX_MAP_PAGES
        JB      EFHI_UM
        POP     AX
        ; Free physical 16KB block and clear slot
        MOV     WORD PTR ES:[ESI],0FFFFh
        MOV     EDI,ECX
        SHL     EDI,2
        ADD     EDI,[EMSPHY_PHYS]
        PUSH    EDX
        MOV     EDX,ES:[EDI]
        CALL    POOL_FREE_16K
        POP     EDX
EFHI_NX:
        ADD     ESI,2
        INC     ECX
        JMP     SHORT EFHI_LP
EFHI_CLR_HDL:
        ; Also clear any saved page map for handle DX
        XOR     BX,BX
EFHI_SV:
        CMP     BX,MAX_SAVE_SLOTS
        JAE     EFHI_SV_DN
        MOV     DI,BX
        SHL     DI,1
        CMP     [SAVE_HDL+DI],DX
        JNE     EFHI_SV_NX
        MOV     WORD PTR [SAVE_HDL+DI],0FFFFh
EFHI_SV_NX:
        INC     BX
        JMP     SHORT EFHI_SV
EFHI_SV_DN:
        MOV     BX,DX
        MOV     SI,DX
        SHL     SI,1
        MOV     WORD PTR [EMS_HDL_PAGES+SI],0
        OR      DX,DX
        JZ      EFHI_RET                ; handle 0 remains open
        MOV     BYTE PTR [EMS_HDL_ACTIVE+BX],0
EFHI_RET:
        POP     EDI
        POP     ESI
        POP     EDX
        POP     ECX
        POP     EBX
        POP     EAX
        RET
EMS_FREE_HDL_INTERNAL ENDP

; --- 44h: Map/Unmap Handle Page (AL=phys 0..3, BX=log/FFFFh, DX=handle) ---
EMS_44_MAP:
        MOV     DX,WORD PTR SS:[BP+FR_EDX]
        CALL    EMS_CHECK_HDL
        JC      EMS_BAD_HDL
        MOV     AL,BYTE PTR SS:[BP+FR_EAX]
        CMP     AL,MAX_MAP_PAGES
        JAE     EMS_BAD_PHYS
        CMP     WORD PTR [EMS_FRAME_SEG],0
        JE      EMS_BAD_PHYS
        MOV     BX,WORD PTR SS:[BP+FR_EBX]
        CMP     BX,0FFFFh
        JE      E44_DO_MAP
        ; Check BX < EMS_HDL_PAGES[DX]
        MOV     SI,DX
        SHL     SI,1
        CMP     BX,[EMS_HDL_PAGES+SI]
        JAE     EMS_BAD_LOG
        PUSH    AX
        CALL    EMS_FIND_SLOT           ; AX = slot
        MOV     BX,AX
        POP     AX
        JC      EMS_BAD_LOG
E44_DO_MAP:
        CALL    EMS_MAP_PHYS
        JMP     EMS_RET_OK

; --- 45h: Deallocate Handle and Pages (DX=handle) ---
EMS_45_DEALLOC:
        MOV     DX,WORD PTR SS:[BP+FR_EDX]
        CALL    EMS_CHECK_HDL
        JC      EMS_BAD_HDL
        CALL    EMS_FREE_HDL_INTERNAL
        JMP     EMS_RET_OK

; --- 46h: Get EMM Version ---
EMS_46_VERSION:
        MOV     BYTE PTR SS:[BP+FR_EAX],40h     ; LIM EMS 4.0
        JMP     EMS_RET_OK

; --- 47h: Save Page Map (DX=handle) ---
EMS_47_SAVE_MAP:
        MOV     DX,WORD PTR SS:[BP+FR_EDX]
        CALL    EMS_CHECK_HDL
        JC      EMS_BAD_HDL
        ; Check not already saved
        XOR     BX,BX
        MOV     CX,0FFFFh               ; CX = first free slot
E47_LP:
        CMP     BX,MAX_SAVE_SLOTS
        JAE     E47_DONE_SCAN
        MOV     SI,BX
        SHL     SI,1
        CMP     [SAVE_HDL+SI],DX
        JE      E47_DUP
        CMP     WORD PTR [SAVE_HDL+SI],0FFFFh
        JNE     E47_NX
        CMP     CX,0FFFFh
        JNE     E47_NX
        MOV     CX,BX
E47_NX:
        INC     BX
        JMP     SHORT E47_LP
E47_DUP:
        MOV     AL,8Dh                  ; save area already has context for handle
        JMP     EMS_RET_CODE
E47_DONE_SCAN:
        CMP     CX,0FFFFh
        JNE     E47_SAVE
        MOV     AL,8Ch                  ; save area full
        JMP     EMS_RET_CODE
E47_SAVE:
        MOV     SI,CX
        SHL     SI,1
        MOV     [SAVE_HDL+SI],DX
        MOV     DI,CX
        SHL     DI,3                    ; slot * 8 bytes
        MOV     EAX,DWORD PTR [EMS_CUR_MAP]
        MOV     DWORD PTR [SAVE_MAP+DI],EAX
        MOV     EAX,DWORD PTR [EMS_CUR_MAP+4]
        MOV     DWORD PTR [SAVE_MAP+DI+4],EAX
        JMP     EMS_RET_OK

; --- 48h: Restore Page Map (DX=handle) ---
EMS_48_REST_MAP:
        MOV     DX,WORD PTR SS:[BP+FR_EDX]
        CALL    EMS_CHECK_HDL
        JC      EMS_BAD_HDL
        XOR     BX,BX
E48_LP:
        CMP     BX,MAX_SAVE_SLOTS
        JAE     E48_NOTFND
        MOV     SI,BX
        SHL     SI,1
        CMP     [SAVE_HDL+SI],DX
        JE      E48_FOUND
        INC     BX
        JMP     SHORT E48_LP
E48_NOTFND:
        MOV     AL,8Eh                  ; no saved page map for handle
        JMP     EMS_RET_CODE
E48_FOUND:
        MOV     WORD PTR [SAVE_HDL+SI],0FFFFh
        MOV     DI,BX
        SHL     DI,3
        XOR     CL,CL
E48_MAP:
        MOV     AL,CL
        MOV     BX,[SAVE_MAP+DI]
        CALL    EMS_MAP_PHYS
        ADD     DI,2
        INC     CL
        CMP     CL,MAX_MAP_PAGES
        JB      E48_MAP
        JMP     EMS_RET_OK

; --- 4Bh: Get Handle Count (-> BX) ---
EMS_4B_HDL_CNT:
        XOR     AX,AX
        XOR     BX,BX
E4B_LP:
        CMP     BX,MAX_EMS_HANDLES
        JAE     E4B_DN
        CMP     BYTE PTR [EMS_HDL_ACTIVE+BX],0
        JE      E4B_NX
        INC     AX
E4B_NX:
        INC     BX
        JMP     SHORT E4B_LP
E4B_DN:
        MOV     WORD PTR SS:[BP+FR_EBX],AX
        JMP     EMS_RET_OK

; --- 4Ch: Get Handle Pages (DX=handle -> BX=pages) ---
EMS_4C_HDL_PAGES:
        MOV     DX,WORD PTR SS:[BP+FR_EDX]
        CALL    EMS_CHECK_HDL
        JC      EMS_BAD_HDL
        MOV     SI,DX
        SHL     SI,1
        MOV     AX,[EMS_HDL_PAGES+SI]
        MOV     WORD PTR SS:[BP+FR_EBX],AX
        JMP     EMS_RET_OK

; --- 4Dh: Get All Handle Pages (ES:DI -> {handle, pages}[], BX=count) ---
EMS_4D_ALL_PAGES:
        MOVZX   EDI,WORD PTR SS:[BP+FR_V86_ES]
        SHL     EDI,4
        MOVZX   EAX,WORD PTR SS:[BP+FR_EDI]
        ADD     EDI,EAX
        XOR     CX,CX
        XOR     BX,BX
E4D_LP:
        CMP     BX,MAX_EMS_HANDLES
        JAE     E4D_DN
        CMP     BYTE PTR [EMS_HDL_ACTIVE+BX],0
        JE      E4D_NX
        MOV     ES:[EDI],BX
        MOV     SI,BX
        SHL     SI,1
        MOV     AX,[EMS_HDL_PAGES+SI]
        MOV     ES:[EDI+2],AX
        ADD     EDI,4
        INC     CX
E4D_NX:
        INC     BX
        JMP     SHORT E4D_LP
E4D_DN:
        MOV     WORD PTR SS:[BP+FR_EBX],CX
        JMP     EMS_RET_OK

; --- 4Eh: Get/Set Page Map (AL=00/01/02/03) ---
EMS_4E_PAGE_MAP:
        CMP     AL,3
        JA      EMS_BAD_SUBFUNC
        JE      E4E_SIZE
        CMP     AL,1
        JE      E4E_SET
        ; AL=0 or AL=2: copy current 8-byte map to V86 ES:DI
        MOVZX   EDI,WORD PTR SS:[BP+FR_V86_ES]
        SHL     EDI,4
        MOVZX   EDX,WORD PTR SS:[BP+FR_EDI]
        ADD     EDI,EDX
        MOV     EDX,DWORD PTR [EMS_CUR_MAP]
        MOV     ES:[EDI],EDX
        MOV     EDX,DWORD PTR [EMS_CUR_MAP+4]
        MOV     ES:[EDI+4],EDX
        CMP     AL,0
        JE      E4E_OK
E4E_SET:
        ; Copy 8-byte map from V86 DS:SI and apply
        MOVZX   ESI,WORD PTR SS:[BP+FR_V86_DS]
        SHL     ESI,4
        MOVZX   EDX,WORD PTR SS:[BP+FR_ESI]
        ADD     ESI,EDX
        XOR     CL,CL
E4E_APPLY:
        MOV     BX,ES:[ESI]
        MOV     AL,CL
        CALL    EMS_MAP_PHYS
        ADD     ESI,2
        INC     CL
        CMP     CL,MAX_MAP_PAGES
        JB      E4E_APPLY
E4E_OK:
        JMP     EMS_RET_OK
E4E_SIZE:
        MOV     BYTE PTR SS:[BP+FR_EAX],8       ; 4 x WORD = 8 bytes
        JMP     EMS_RET_OK

; --- 4Fh: Get/Set Partial Page Map (AL=00/01/02) ---
EMS_4F_PART_MAP:
        CMP     AL,2
        JA      EMS_BAD_SUBFUNC
        JE      E4F_SIZE
        CMP     AL,1
        JE      E4F_SET
        ; AL=0: DS:SI -> {count, seg[0..n-1]}, ES:DI -> saved partial map
        MOVZX   ESI,WORD PTR SS:[BP+FR_V86_DS]
        SHL     ESI,4
        MOVZX   EDX,WORD PTR SS:[BP+FR_ESI]
        ADD     ESI,EDX
        MOVZX   EDI,WORD PTR SS:[BP+FR_V86_ES]
        SHL     EDI,4
        MOVZX   EDX,WORD PTR SS:[BP+FR_EDI]
        ADD     EDI,EDX
        MOV     CX,ES:[ESI]
        ADD     ESI,2
        MOV     ES:[EDI],CX
        ADD     EDI,2
E4F_GET_LP:
        JCXZ    E4F_OK
        MOV     AX,ES:[ESI]
        ADD     ESI,2
        CALL    EMS_SEG_TO_PHYS         ; returns BL=phys 0..3 or CF=1
        JC      EMS_BAD_PHYS
        MOV     ES:[EDI],BL
        MOV     BYTE PTR ES:[EDI+1],0
        MOVZX   DX,BL
        SHL     DX,1
        PUSH    SI
        MOV     SI,DX
        MOV     AX,[EMS_CUR_MAP+SI]
        POP     SI
        MOV     ES:[EDI+2],AX
        ADD     EDI,4
        DEC     CX
        JMP     SHORT E4F_GET_LP
E4F_SET:
        MOVZX   ESI,WORD PTR SS:[BP+FR_V86_DS]
        SHL     ESI,4
        MOVZX   EDX,WORD PTR SS:[BP+FR_ESI]
        ADD     ESI,EDX
        MOV     CX,ES:[ESI]
        ADD     ESI,2
E4F_SET_LP:
        JCXZ    E4F_OK
        MOV     AL,ES:[ESI]
        MOV     BX,ES:[ESI+2]
        CALL    EMS_MAP_PHYS
        ADD     ESI,4
        DEC     CX
        JMP     SHORT E4F_SET_LP
E4F_OK:
        JMP     EMS_RET_OK
E4F_SIZE:
        ; BX = number of pages -> return size = 2 + BX*4 in AL
        MOV     AX,WORD PTR SS:[BP+FR_EBX]
        SHL     AX,2
        ADD     AX,2
        MOV     BYTE PTR SS:[BP+FR_EAX],AL
        JMP     EMS_RET_OK

; Helper: convert segment AX to physical frame page index BL (0..3), CF=1 if bad
EMS_SEG_TO_PHYS PROC    NEAR
        CMP     WORD PTR [EMS_FRAME_SEG],0
        JE      ESTP_BAD
        SUB     AX,[EMS_FRAME_SEG]
        JC      ESTP_BAD
        TEST    AX,03FFh                ; must be 16 KB (400h para) aligned
        JNZ     ESTP_BAD
        SHR     AX,10
        CMP     AX,MAX_MAP_PAGES
        JAE     ESTP_BAD
        MOV     BL,AL
        CLC
        RET
ESTP_BAD:
        STC
        RET
EMS_SEG_TO_PHYS ENDP

; --- 50h: Map/Unmap Multiple Handle Pages (AL=0 phys#, AL=1 seg, CX=cnt, DX=hdl, DS:SI) ---
EMS_50_MAP_MULTI:
        CMP     AL,1
        JA      EMS_BAD_SUBFUNC
        MOV     DX,WORD PTR SS:[BP+FR_EDX]
        CALL    EMS_CHECK_HDL
        JC      EMS_BAD_HDL
        MOV     CX,WORD PTR SS:[BP+FR_ECX]
        JCXZ    E50_OK
        MOVZX   ESI,WORD PTR SS:[BP+FR_V86_DS]
        SHL     ESI,4
        MOVZX   EDI,WORD PTR SS:[BP+FR_ESI]
        ADD     ESI,EDI
        MOV     AH,AL                   ; AH = 0 (phys#) or 1 (seg)
E50_LP:
        MOV     BX,ES:[ESI]             ; logical page or FFFFh
        MOV     AX,ES:[ESI+2]           ; phys page# or segment
        ADD     ESI,4
        PUSH    AX
        MOV     AL,BYTE PTR SS:[BP+FR_EAX]
        OR      AL,AL
        POP     AX
        JZ      E50_IS_PHYS
        CALL    EMS_SEG_TO_PHYS
        JC      EMS_BAD_PHYS
        MOV     AL,BL
        JMP     SHORT E50_HAVE_P
E50_IS_PHYS:
        CMP     AX,MAX_MAP_PAGES
        JAE     EMS_BAD_PHYS
E50_HAVE_P:
        CMP     BX,0FFFFh
        JE      E50_DO
        PUSH    AX
        MOV     DI,DX
        SHL     DI,1
        CMP     BX,[EMS_HDL_PAGES+DI]
        JAE     E50_BAD_L
        CALL    EMS_FIND_SLOT
        MOV     BX,AX
        POP     AX
        JC      EMS_BAD_LOG
E50_DO:
        CALL    EMS_MAP_PHYS
        DEC     CX
        JNZ     E50_LP
E50_OK:
        JMP     EMS_RET_OK
E50_BAD_L:
        POP     AX
        JMP     EMS_BAD_LOG

; --- 51h: Reallocate Pages (DX=handle, BX=new_count -> BX=actual) ---
EMS_51_REALLOC:
        MOV     DX,WORD PTR SS:[BP+FR_EDX]
        CALL    EMS_CHECK_HDL
        JC      EMS_BAD_HDL
        MOV     CX,WORD PTR SS:[BP+FR_EBX]
        MOV     SI,DX
        SHL     SI,1
        MOV     AX,[EMS_HDL_PAGES+SI]   ; AX = current count
        CMP     CX,AX
        JE      E51_OK
        JB      E51_SHRINK
        ; Grow by (CX - AX) pages
        MOV     DI,CX
        SUB     DI,AX                   ; DI = delta
        PUSH    AX
        CALL    POOL_COUNT_FREE_16K
        CMP     DI,AX
        POP     AX
        JA      EMS_NO_FREE_MEM
        MOV     SI,AX                   ; SI = next logical page index
E51_GROW_LP:
        CMP     SI,CX
        JAE     E51_UPD
        CALL    EMS_ALLOC_SLOT
        JC      EMS_NO_FREE_MEM
        PUSH    EDX
        CALL    POOL_ALLOC_16K
        MOV     EDI,EDX
        POP     EDX
        JC      EMS_NO_FREE_MEM
        MOVZX   EBX,AX
        SHL     EBX,1
        PUSH    ESI
        MOV     ESI,[EMSOWN_PHYS]
        ADD     ESI,EBX
        MOV     WORD PTR ES:[ESI],DX
        POP     ESI
        PUSH    EDI
        MOV     EDI,[EMSLOG_PHYS]
        ADD     EDI,EBX
        MOV     WORD PTR ES:[EDI],SI
        POP     EDI
        SHL     EBX,1
        PUSH    ESI
        MOV     ESI,[EMSPHY_PHYS]
        ADD     ESI,EBX
        MOV     DWORD PTR ES:[ESI],EDI
        POP     ESI
        INC     SI
        JMP     SHORT E51_GROW_LP

E51_SHRINK:
        ; Free pages with logical index >= CX
        MOV     ESI,[EMSOWN_PHYS]
        MOV     EDI,[EMSLOG_PHYS]
        XOR     EBX,EBX
        MOVZX   EAX,WORD PTR [EMS_MAX_SLOTS]
E51_SH_LP:
        CMP     EBX,EAX
        JAE     E51_UPD
        CMP     WORD PTR ES:[ESI],DX
        JNE     E51_SH_NX
        CMP     WORD PTR ES:[EDI],CX
        JB      E51_SH_NX
        MOV     WORD PTR ES:[ESI],0FFFFh
        PUSH    EDI
        MOV     EDI,EBX
        SHL     EDI,2
        ADD     EDI,[EMSPHY_PHYS]
        PUSH    EDX
        MOV     EDX,ES:[EDI]
        CALL    POOL_FREE_16K
        POP     EDX
        POP     EDI
E51_SH_NX:
        ADD     ESI,2
        ADD     EDI,2
        INC     EBX
        JMP     SHORT E51_SH_LP

E51_UPD:
        MOV     SI,DX
        SHL     SI,1
        MOV     [EMS_HDL_PAGES+SI],CX
E51_OK:
        MOV     WORD PTR SS:[BP+FR_EBX],CX
        JMP     EMS_RET_OK

; --- 52h: Get/Set Handle Attribute (volatile only) ---
EMS_52_HDL_ATTR:
        CMP     AL,2
        JA      EMS_BAD_SUBFUNC
        JE      E52_CAP
        MOV     DX,WORD PTR SS:[BP+FR_EDX]
        CALL    EMS_CHECK_HDL
        JC      EMS_BAD_HDL
        CMP     AL,0
        JE      E52_GET
        CMP     BYTE PTR SS:[BP+FR_EBX],0
        JE      E52_OK
        MOV     AL,91h                  ; non-volatile not supported
        JMP     EMS_RET_CODE
E52_GET:
E52_CAP:
        MOV     BYTE PTR SS:[BP+FR_EAX],0 ; 0 = volatile only
E52_OK:
        JMP     EMS_RET_OK

; --- 53h: Get/Set Handle Name (AL=0 get ES:DI, AL=1 set DS:SI) ---
EMS_53_HDL_NAME:
        CMP     AL,1
        JA      EMS_BAD_SUBFUNC
        MOV     DX,WORD PTR SS:[BP+FR_EDX]
        CALL    EMS_CHECK_HDL
        JC      EMS_BAD_HDL
        MOV     BX,DX
        SHL     BX,3
        OR      AL,AL
        JNZ     E53_SET
        MOVZX   EDI,WORD PTR SS:[BP+FR_V86_ES]
        SHL     EDI,4
        MOVZX   EAX,WORD PTR SS:[BP+FR_EDI]
        ADD     EDI,EAX
        MOV     EAX,DWORD PTR [EMS_HDL_NAME+BX]
        MOV     ES:[EDI],EAX
        MOV     EAX,DWORD PTR [EMS_HDL_NAME+BX+4]
        MOV     ES:[EDI+4],EAX
        JMP     EMS_RET_OK
E53_SET:
        MOVZX   ESI,WORD PTR SS:[BP+FR_V86_DS]
        SHL     ESI,4
        MOVZX   EAX,WORD PTR SS:[BP+FR_ESI]
        ADD     ESI,EAX
        MOV     EAX,ES:[ESI]
        MOV     DWORD PTR [EMS_HDL_NAME+BX],EAX
        MOV     EAX,ES:[ESI+4]
        MOV     DWORD PTR [EMS_HDL_NAME+BX+4],EAX
        JMP     EMS_RET_OK

; --- 54h: Get Handle Directory (AL=0 list ES:DI, AL=1 search DS:SI, AL=2 total) ---
EMS_54_HDL_DIR:
        CMP     AL,2
        JA      EMS_BAD_SUBFUNC
        JE      E54_TOTAL
        CMP     AL,1
        JE      E54_SEARCH
        MOVZX   EDI,WORD PTR SS:[BP+FR_V86_ES]
        SHL     EDI,4
        MOVZX   EAX,WORD PTR SS:[BP+FR_EDI]
        ADD     EDI,EAX
        XOR     CX,CX
        XOR     BX,BX
E54_LP:
        CMP     BX,MAX_EMS_HANDLES
        JAE     E54_DN
        CMP     BYTE PTR [EMS_HDL_ACTIVE+BX],0
        JE      E54_NX
        MOV     ES:[EDI],BX
        MOV     SI,BX
        SHL     SI,3
        MOV     EAX,DWORD PTR [EMS_HDL_NAME+SI]
        MOV     ES:[EDI+2],EAX
        MOV     EAX,DWORD PTR [EMS_HDL_NAME+SI+4]
        MOV     ES:[EDI+6],EAX
        ADD     EDI,10
        INC     CX
E54_NX:
        INC     BX
        JMP     SHORT E54_LP
E54_DN:
        MOV     BYTE PTR SS:[BP+FR_EAX],CL
        JMP     EMS_RET_OK
E54_SEARCH:
        MOVZX   ESI,WORD PTR SS:[BP+FR_V86_DS]
        SHL     ESI,4
        MOVZX   EAX,WORD PTR SS:[BP+FR_ESI]
        ADD     ESI,EAX
        MOV     ECX,ES:[ESI]
        MOV     EDX,ES:[ESI+4]
        MOV     EAX,ECX
        OR      EAX,EDX
        JZ      E54_NO_NAME
        XOR     BX,BX
E54_SLP:
        CMP     BX,MAX_EMS_HANDLES
        JAE     E54_NOTFND
        CMP     BYTE PTR [EMS_HDL_ACTIVE+BX],0
        JE      E54_SNX
        MOV     SI,BX
        SHL     SI,3
        CMP     DWORD PTR [EMS_HDL_NAME+SI],ECX
        JNE     E54_SNX
        CMP     DWORD PTR [EMS_HDL_NAME+SI+4],EDX
        JNE     E54_SNX
        MOV     WORD PTR SS:[BP+FR_EDX],BX
        JMP     EMS_RET_OK
E54_SNX:
        INC     BX
        JMP     SHORT E54_SLP
E54_NO_NAME:
        MOV     AL,0A1h
        JMP     EMS_RET_CODE
E54_NOTFND:
        MOV     AL,0A0h
        JMP     EMS_RET_CODE
E54_TOTAL:
        MOV     WORD PTR SS:[BP+FR_EBX],MAX_EMS_HANDLES
        JMP     EMS_RET_OK

; --- 55h: Alter Page Map & Jump ---
EMS_55_MAP_JMP:
        CMP     AL,1
        JA      EMS_BAD_SUBFUNC
        MOV     DX,WORD PTR SS:[BP+FR_EDX]
        CALL    EMS_CHECK_HDL
        JC      EMS_BAD_HDL
        MOVZX   ESI,WORD PTR SS:[BP+FR_V86_DS]
        SHL     ESI,4
        MOVZX   EAX,WORD PTR SS:[BP+FR_ESI]
        ADD     ESI,EAX
        ; Struct: +00h target_off, +02h target_seg, +04h map_len(byte), +05h ptr(dword)
        MOV     AX,ES:[ESI]
        MOV     WORD PTR SS:[BP+FR_EIP],AX
        MOV     AX,ES:[ESI+2]
        MOV     WORD PTR SS:[BP+FR_CS],AX
        MOVZX   CX,BYTE PTR ES:[ESI+4]
        JCXZ    E55_OK
        MOVZX   EDI,WORD PTR ES:[ESI+7]
        SHL     EDI,4
        MOVZX   EAX,WORD PTR ES:[ESI+5]
        ADD     EDI,EAX
        CALL    EMS_APPLY_MAP_ARRAY
        JC      EMS_RET_CODE
E55_OK:
        JMP     EMS_RET_OK

; --- 56h: Alter Page Map & Call ---
EMS_56_MAP_CALL:
        CMP     AL,2
        JA      EMS_BAD_SUBFUNC
        JE      E56_STK_SIZE
        MOV     DX,WORD PTR SS:[BP+FR_EDX]
        CALL    EMS_CHECK_HDL
        JC      EMS_BAD_HDL
        MOVZX   ESI,WORD PTR SS:[BP+FR_V86_DS]
        SHL     ESI,4
        MOVZX   EAX,WORD PTR SS:[BP+FR_ESI]
        ADD     ESI,EAX
        ; Push return CS:IP onto V86 stack and jump to target (simplified direct call)
        MOV     AX,WORD PTR SS:[BP+FR_V86_ESP]
        SUB     AX,4
        MOV     WORD PTR SS:[BP+FR_V86_ESP],AX
        MOVZX   EDI,WORD PTR SS:[BP+FR_V86_SS]
        SHL     EDI,4
        MOVZX   EBX,AX
        ADD     EDI,EBX
        MOV     AX,WORD PTR SS:[BP+FR_EIP]
        MOV     ES:[EDI],AX
        MOV     AX,WORD PTR SS:[BP+FR_CS]
        MOV     ES:[EDI+2],AX
        MOV     AX,ES:[ESI]
        MOV     WORD PTR SS:[BP+FR_EIP],AX
        MOV     AX,ES:[ESI+2]
        MOV     WORD PTR SS:[BP+FR_CS],AX
        MOVZX   CX,BYTE PTR ES:[ESI+4]
        JCXZ    E56_OK
        MOVZX   EDI,WORD PTR ES:[ESI+7]
        SHL     EDI,4
        MOVZX   EAX,WORD PTR ES:[ESI+5]
        ADD     EDI,EAX
        CALL    EMS_APPLY_MAP_ARRAY
        JC      EMS_RET_CODE
E56_OK:
        JMP     EMS_RET_OK
E56_STK_SIZE:
        MOV     WORD PTR SS:[BP+FR_EBX],16
        JMP     EMS_RET_OK

; Helper for 55h/56h: apply CX map pairs at flat ES:[EDI] for handle DX
EMS_APPLY_MAP_ARRAY PROC NEAR
        PUSH    SI
EAMA_LP:
        MOV     BX,ES:[EDI]
        MOV     AX,ES:[EDI+2]
        ADD     EDI,4
        CMP     BYTE PTR SS:[BP+FR_EAX],0
        JZ      EAMA_P
        CALL    EMS_SEG_TO_PHYS
        JC      EAMA_ERR_P
        MOV     AL,BL
        JMP     SHORT EAMA_MAP
EAMA_P:
        CMP     AX,MAX_MAP_PAGES
        JAE     EAMA_ERR_P
EAMA_MAP:
        CMP     BX,0FFFFh
        JE      EAMA_DO
        PUSH    AX
        CALL    EMS_FIND_SLOT
        MOV     BX,AX
        POP     AX
        JC      EAMA_ERR_L
EAMA_DO:
        CALL    EMS_MAP_PHYS
        DEC     CX
        JNZ     EAMA_LP
        CLC
        POP     SI
        RET
EAMA_ERR_P:
        MOV     AL,8Bh
        STC
        POP     SI
        RET
EAMA_ERR_L:
        POP     AX
        MOV     AL,8Ah
        STC
        POP     SI
        RET
EMS_APPLY_MAP_ARRAY ENDP

; --- 57h: Move/Exchange Memory Region (AL=0 Move, AL=1 Exchange, DS:SI -> 18B struct) ---
EMS_57_MOVE_EXCH:
        CMP     AL,1
        JA      EMS_BAD_SUBFUNC
        MOV     [M57_IS_EXCH],AL
        MOVZX   ESI,WORD PTR SS:[BP+FR_V86_DS]
        SHL     ESI,4
        MOVZX   EAX,WORD PTR SS:[BP+FR_ESI]
        ADD     ESI,EAX
        MOV     EAX,ES:[ESI+00h]
        MOV     [M57_LEN],EAX
        OR      EAX,EAX
        JZ      E57_DONE_OK
        MOV     AL,ES:[ESI+04h]
        MOV     [M57_SRC_TYPE],AL
        MOV     AX,ES:[ESI+05h]
        MOV     [M57_SRC_HDL],AX
        MOV     AX,ES:[ESI+07h]
        MOV     [M57_SRC_OFF],AX
        MOV     AX,ES:[ESI+09h]
        MOV     [M57_SRC_SEG],AX
        MOV     AL,ES:[ESI+0Bh]
        MOV     [M57_DST_TYPE],AL
        MOV     AX,ES:[ESI+0Ch]
        MOV     [M57_DST_HDL],AX
        MOV     AX,ES:[ESI+0Eh]
        MOV     [M57_DST_OFF],AX
        MOV     AX,ES:[ESI+10h]
        MOV     [M57_DST_SEG],AX

        ; Validate types (0 or 1) and handles
        CMP     BYTE PTR [M57_SRC_TYPE],1
        JA      E57_BAD_TYPE
        JB      E57_CHK_DST
        MOV     DX,[M57_SRC_HDL]
        CALL    EMS_CHECK_HDL
        JC      EMS_BAD_HDL
        CMP     WORD PTR [M57_SRC_OFF],4000h
        JAE     E57_BAD_OFF
E57_CHK_DST:
        CMP     BYTE PTR [M57_DST_TYPE],1
        JA      E57_BAD_TYPE
        JB      E57_COPY_LOOP
        MOV     DX,[M57_DST_HDL]
        CALL    EMS_CHECK_HDL
        JC      EMS_BAD_HDL
        CMP     WORD PTR [M57_DST_OFF],4000h
        JAE     E57_BAD_OFF

E57_COPY_LOOP:
        ; Transfer chunk-by-chunk (up to page boundary) using flat ES
        MOV     EAX,[M57_LEN]
        OR      EAX,EAX
        JZ      E57_DONE_OK
        ; Resolve current source flat address -> ESI, max chunk -> ECX
        CALL    M57_RESOLVE_SRC         ; ESI = flat src, ECX = max bytes before wrap
        JC      EMS_RET_CODE
        PUSH    ESI
        PUSH    ECX
        CALL    M57_RESOLVE_DST         ; EDI = flat dst, EDX = max bytes before wrap
        POP     ECX
        POP     ESI
        JC      EMS_RET_CODE
        ; chunk = min(ECX, EDX, M57_LEN)
        CMP     ECX,EDX
        JBE     E57_MIN1
        MOV     ECX,EDX
E57_MIN1:
        CMP     ECX,[M57_LEN]
        JBE     E57_MIN2
        MOV     ECX,[M57_LEN]
E57_MIN2:
        ; Copy or exchange ECX bytes between ES:[ESI] and ES:[EDI]
        PUSH    ECX
        CMP     BYTE PTR [M57_IS_EXCH],0
        JNE     E57_DO_EXCH
        ; Handle intra-chunk overlap when EDI > ESI and EDI < ESI + ECX
        CMP     EDI,ESI
        JBE     E57_FWD
        MOV     EAX,ESI
        ADD     EAX,ECX
        CMP     EDI,EAX
        JB      E57_BWD
E57_FWD:
        OR      ECX,ECX
        JZ      E57_ADV
        MOV     AL,ES:[ESI]
        MOV     ES:[EDI],AL
        INC     ESI
        INC     EDI
        DEC     ECX
        JMP     SHORT E57_FWD
E57_BWD:
        ADD     ESI,ECX
        ADD     EDI,ECX
E57_BWD_LP:
        OR      ECX,ECX
        JZ      E57_ADV
        DEC     ESI
        DEC     EDI
        MOV     AL,ES:[ESI]
        MOV     ES:[EDI],AL
        DEC     ECX
        JMP     SHORT E57_BWD_LP
E57_DO_EXCH:
        OR      ECX,ECX
        JZ      E57_ADV
        MOV     AL,ES:[ESI]
        MOV     AH,ES:[EDI]
        MOV     ES:[EDI],AL
        MOV     ES:[ESI],AH
        INC     ESI
        INC     EDI
        DEC     ECX
        JMP     SHORT E57_DO_EXCH

E57_ADV:
        POP     ECX                     ; ECX = bytes transferred
        SUB     [M57_LEN],ECX
        ; Advance SRC pointer by ECX
        CMP     BYTE PTR [M57_SRC_TYPE],0
        JNE     E57_ADV_SEMS
        MOVZX   EAX,WORD PTR [M57_SRC_OFF]
        ADD     EAX,ECX
        MOV     [M57_SRC_OFF],AX
        SHR     EAX,4
        AND     AX,0F000h
        ADD     [M57_SRC_SEG],AX
        JMP     SHORT E57_ADV_DST
E57_ADV_SEMS:
        MOV     AX,[M57_SRC_OFF]
        ADD     AX,CX
        CMP     AX,4000h
        JB      E57_SEMS_OK
        SUB     AX,4000h
        INC     WORD PTR [M57_SRC_SEG]
E57_SEMS_OK:
        MOV     [M57_SRC_OFF],AX
E57_ADV_DST:
        CMP     BYTE PTR [M57_DST_TYPE],0
        JNE     E57_ADV_DEMS
        MOVZX   EAX,WORD PTR [M57_DST_OFF]
        ADD     EAX,ECX
        MOV     [M57_DST_OFF],AX
        SHR     EAX,4
        AND     AX,0F000h
        ADD     [M57_DST_SEG],AX
        JMP     E57_COPY_LOOP
E57_ADV_DEMS:
        MOV     AX,[M57_DST_OFF]
        ADD     AX,CX
        CMP     AX,4000h
        JB      E57_DEMS_OK
        SUB     AX,4000h
        INC     WORD PTR [M57_DST_SEG]
E57_DEMS_OK:
        MOV     [M57_DST_OFF],AX
        JMP     E57_COPY_LOOP

E57_DONE_OK:
        JMP     EMS_RET_OK
E57_BAD_TYPE:
        MOV     AL,98h
        JMP     EMS_RET_CODE
E57_BAD_OFF:
        MOV     AL,95h
        JMP     EMS_RET_CODE

M57_RESOLVE_SRC PROC    NEAR
        CMP     BYTE PTR [M57_SRC_TYPE],0
        JNE     M57RS_EMS
        MOVZX   ESI,WORD PTR [M57_SRC_SEG]
        SHL     ESI,4
        MOVZX   EAX,WORD PTR [M57_SRC_OFF]
        ADD     ESI,EAX
        MOV     ECX,4000h
        CLC
        RET
M57RS_EMS:
        MOV     DX,[M57_SRC_HDL]
        MOV     BX,[M57_SRC_SEG]        ; logical page
        CALL    EMS_FIND_SLOT
        JC      M57RS_BAD
        MOVZX   ESI,AX
        SHL     ESI,2
        ADD     ESI,[EMSPHY_PHYS]
        MOV     ESI,ES:[ESI]
        MOVZX   EAX,WORD PTR [M57_SRC_OFF]
        ADD     ESI,EAX
        MOV     ECX,4000h
        SUB     ECX,EAX
        CLC
        RET
M57RS_BAD:
        MOV     AL,8Ah
        STC
        RET
M57_RESOLVE_SRC ENDP

M57_RESOLVE_DST PROC    NEAR
        CMP     BYTE PTR [M57_DST_TYPE],0
        JNE     M57RD_EMS
        MOVZX   EDI,WORD PTR [M57_DST_SEG]
        SHL     EDI,4
        MOVZX   EAX,WORD PTR [M57_DST_OFF]
        ADD     EDI,EAX
        MOV     EDX,4000h
        CLC
        RET
M57RD_EMS:
        MOV     DX,[M57_DST_HDL]
        MOV     BX,[M57_DST_SEG]
        CALL    EMS_FIND_SLOT
        JC      M57RD_BAD
        MOVZX   EDI,AX
        SHL     EDI,2
        ADD     EDI,[EMSPHY_PHYS]
        MOV     EDI,ES:[EDI]
        MOVZX   EAX,WORD PTR [M57_DST_OFF]
        ADD     EDI,EAX
        MOV     EDX,4000h
        SUB     EDX,EAX
        CLC
        RET
M57RD_BAD:
        MOV     AL,8Ah
        STC
        RET
M57_RESOLVE_DST ENDP

; --- 58h: Get Mappable Physical Address Array (AL=0 fill ES:DI, AL=1 count -> CX) ---
EMS_58_MAP_ARR:
        CMP     AL,1
        JA      EMS_BAD_SUBFUNC
        MOV     CX,MAX_MAP_PAGES
        CMP     WORD PTR [EMS_FRAME_SEG],0
        JNE     E58_HAS_F
        XOR     CX,CX
E58_HAS_F:
        MOV     WORD PTR SS:[BP+FR_ECX],CX
        CMP     AL,1
        JE      E58_OK
        JCXZ    E58_OK
        MOVZX   EDI,WORD PTR SS:[BP+FR_V86_ES]
        SHL     EDI,4
        MOVZX   EAX,WORD PTR SS:[BP+FR_EDI]
        ADD     EDI,EAX
        MOV     AX,[EMS_FRAME_SEG]
        XOR     BX,BX
E58_LP:
        MOV     ES:[EDI],AX
        MOV     ES:[EDI+2],BX
        ADD     AX,0400h                ; +16 KB
        INC     BX
        ADD     EDI,4
        LOOP    E58_LP
E58_OK:
        JMP     EMS_RET_OK

; --- 59h: Get Expanded Memory Hardware Information (AL=0 ES:DI 10B, AL=1 raw count) ---
EMS_59_HW_INFO:
        CMP     AL,1
        JA      EMS_BAD_SUBFUNC
        JE      E59_RAW
        MOVZX   EDI,WORD PTR SS:[BP+FR_V86_ES]
        SHL     EDI,4
        MOVZX   EAX,WORD PTR SS:[BP+FR_EDI]
        ADD     EDI,EAX
        MOV     WORD PTR ES:[EDI+0],0400h ; raw page size = 1024 paras (16 KB)
        MOV     WORD PTR ES:[EDI+2],0     ; alternate register sets = 0
        MOV     WORD PTR ES:[EDI+4],8     ; context save area size = 8 bytes
        MOV     WORD PTR ES:[EDI+6],0     ; DMA register sets = 0
        MOV     WORD PTR ES:[EDI+8],0     ; DMA channel operation = 0
        JMP     EMS_RET_OK
E59_RAW:
        JMP     EMS_42_UNALLOC

; --- 5Bh: Alternate Map Register Set (minimal LIM 4.0 compliant) ---
EMS_5B_ALT_MAP:
        CMP     AL,0
        JE      E5B_GET
        CMP     AL,1
        JE      E5B_SET
        CMP     AL,2
        JE      E5B_SIZE
        CMP     AL,8
        JA      EMS_BAD_SUBFUNC
        MOV     BYTE PTR SS:[BP+FR_EBX],0
        JMP     EMS_RET_OK
E5B_GET:
        MOV     BYTE PTR SS:[BP+FR_EBX],0
        MOV     WORD PTR SS:[BP+FR_V86_ES],0
        MOV     WORD PTR SS:[BP+FR_EDI],0
        JMP     EMS_RET_OK
E5B_SET:
        JMP     EMS_RET_OK
E5B_SIZE:
        MOV     WORD PTR SS:[BP+FR_EDX],8
        JMP     EMS_RET_OK

; --- 5Ch: Prepare Expanded Memory Hardware for Warm Boot ---
EMS_5C_WARM_BOOT:
        JMP     EMS_RET_OK

; --- 5Dh: Enable/Disable OS/E Function Set ---
EMS_5D_OS_FUNC:
        CMP     AL,2
        JA      EMS_BAD_SUBFUNC
        JMP     EMS_RET_OK
