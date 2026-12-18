; Copyright (c) 2026 C. Klukas
; SPDX-License-Identifier: MIT
;
; MONITOR.INC — Clean-room 80386 Protected-Mode / V86 Monitor for EMM386.EXE.
;
; Runs in 16-bit Ring-0 code segment SEL_R0_CODE16 (D=0, base = CODE_PHYS)
; with 16-bit Ring-0 stack SEL_R0_STACK (B=0, ESP0 = 0FFCh) and 32-bit flat
; data selector SEL_FLAT_DATA (base = 0, limit = 4 GB) in ES.

; ---------------------------------------------------------------------------
; Helper: flush TLB by reloading CR3
; ---------------------------------------------------------------------------
FLUSH_TLB       PROC    NEAR
        MOV     EAX,CR3
        MOV     CR3,EAX
        RET
FLUSH_TLB       ENDP

; ---------------------------------------------------------------------------
; Helper: update HMA A20 wrap PTEs (linear 100000h..10FFFFh = PTE 256..271)
; Input:  AL = 0 (disable A20 -> wrap to 000000h..00FFFFh)
;         AL = 1 (enable  A20 -> identity 100000h..10FFFFh)
;         DS = SEL_R0_DATA16, ES = SEL_FLAT_DATA
; ---------------------------------------------------------------------------
PM_SET_A20      PROC    NEAR
        ASSUME  DS:CODE
        PUSH    EAX
        PUSH    EBX
        PUSH    ECX
        PUSH    EDX
        AND     AL,1
        MOV     [VIRT_A20],AL
        MOV     EBX,[PT0_PHYS]
        ADD     EBX,256 * 4             ; PTE 256 = linear 100000h
        XOR     EDX,EDX
        OR      AL,AL
        JZ      PSA_WRAP
        MOV     EDX,00100000h           ; A20 ON: physical 100000h..10FFFFh
PSA_WRAP:
        OR      EDX,PTE_URW             ; Present | R/W | User
        MOV     CX,16                   ; 16 x 4 KB = 64 KB HMA
PSA_LP:
        MOV     ES:[EBX],EDX
        ADD     EBX,4
        ADD     EDX,1000h
        LOOP    PSA_LP
        CALL    FLUSH_TLB
        POP     EDX
        POP     ECX
        POP     EBX
        POP     EAX
        RET
PM_SET_A20      ENDP

; ---------------------------------------------------------------------------
; ENTER_V86_MODE: Transition from Real Mode into 80386 Paged V86 Mode.
; Called in Real Mode (CS=DS=CODE, IF=0). Returns to caller in V86 Mode
; with all registers & stack intact!
; ---------------------------------------------------------------------------
ENTER_V86_MODE  PROC    NEAR
        ASSUME  DS:NOTHING
        CLI
        PUSHF
        POP     WORD PTR CS:[SAVE_RM_FLAGS]
        MOV     CS:[SAVE_RM_SS],SS
        MOV     CS:[SAVE_RM_SP],SP
        MOV     CS:[SAVE_RM_DS],DS
        MOV     CS:[SAVE_RM_ES],ES
        MOV     CS:[SAVE_RM_FS],FS
        MOV     CS:[SAVE_RM_GS],GS
        MOV     CS:[SAVE_RM_AX],AX
        MOV     CS:[SAVE_RM_BX],BX
        MOV     CS:[SAVE_RM_CX],CX
        MOV     CS:[SAVE_RM_DX],DX
        MOV     CS:[SAVE_RM_SI],SI
        MOV     CS:[SAVE_RM_DI],DI
        MOV     CS:[SAVE_RM_BP],BP

        ; Ensure physical A20 is enabled on the hardware before entering PM
        ; (paging emulates virtual A20 in PTEs 256..271).
        IN      AL,92h
        TEST    AL,02h
        JNZ     EVM_A20_OK
        OR      AL,02h
        AND     AL,0FEh
        OUT     92h,AL
EVM_A20_OK:
        DB      66h
        LGDT    FWORD PTR CS:[PM_GDTR]
        DB      66h
        LIDT    FWORD PTR CS:[PM_IDTR]
        MOV     EAX,CS:[PD_PHYS]
        MOV     CR3,EAX
        MOV     EAX,CR0
        OR      EAX,80000001h           ; PG=1, PE=1
        MOV     CR0,EAX
        ; Far jump into SEL_R0_CODE16:PM_INIT_V86
        DB      0EAh
        DW      OFFSET PM_INIT_V86
        DW      SEL_R0_CODE16

PM_INIT_V86:
        MOV     AX,SEL_R0_DATA16
        MOV     DS,AX
        ASSUME  DS:CODE
        MOV     AX,SEL_FLAT_DATA
        MOV     ES,AX
        MOV     FS,AX
        MOV     GS,AX
        MOV     AX,SEL_R0_STACK
        MOV     SS,AX
        MOV     ESP,R0_ESP0

        ; Clear TSS Busy bit (bit 1 of type byte) in GDT before LTR
        MOV     EBX,[GDT_PHYS]
        AND     BYTE PTR ES:[EBX + SEL_TSS + 5], NOT 02h
        MOV     AX,SEL_TSS
        LTR     AX
        XOR     AX,AX
        LLDT    AX

        ; Apply initial virtual A20 state to HMA PTEs
        MOV     AL,[VIRT_A20]
        CALL    PM_SET_A20

        ; Build 9-dword V86 IRETD frame on Ring-0 stack
        MOVZX   EAX,WORD PTR [SAVE_RM_GS]
        PUSH    EAX
        MOVZX   EAX,WORD PTR [SAVE_RM_FS]
        PUSH    EAX
        MOVZX   EAX,WORD PTR [SAVE_RM_DS]
        PUSH    EAX
        MOVZX   EAX,WORD PTR [SAVE_RM_ES]
        PUSH    EAX
        MOVZX   EAX,WORD PTR [SAVE_RM_SS]
        PUSH    EAX
        MOVZX   EAX,WORD PTR [SAVE_RM_SP]
        PUSH    EAX
        MOVZX   EAX,WORD PTR [SAVE_RM_FLAGS]
        AND     AX,0FFFh                ; IOPL=0, NT=0
        OR      EAX,00020002h           ; VM=1 (bit 17), reserved bit 1
        PUSH    EAX
        MOVZX   EAX,WORD PTR [CODE_SEG]
        PUSH    EAX
        XOR     EAX,EAX
        MOV     AX,OFFSET V86_REENTERED
        PUSH    EAX

        MOV     BYTE PTR [IN_V86_MODE],1
        ; Restore GP registers before IRETD
        MOV     AX,[SAVE_RM_AX]
        MOV     BX,[SAVE_RM_BX]
        MOV     CX,[SAVE_RM_CX]
        MOV     DX,[SAVE_RM_DX]
        MOV     SI,[SAVE_RM_SI]
        MOV     DI,[SAVE_RM_DI]
        MOV     BP,[SAVE_RM_BP]
        IRETD

V86_REENTERED:
        ; Now running in V86 mode with caller's exact stack & registers!
        RET
ENTER_V86_MODE  ENDP

; ---------------------------------------------------------------------------
; PM_EXIT_TO_REAL: Called from Ring-0 hypercall HC_EXIT_REAL.
; Cleanly disables paging + protected mode and resumes the caller in Real Mode!
; Input:  BP -> unified Ring-0 frame, DS = SEL_R0_DATA16, ES = SEL_FLAT_DATA
; ---------------------------------------------------------------------------
PM_EXIT_TO_REAL PROC    NEAR
        ; Save caller's V86 return state so we can resume right after UD2
        MOV     AX,WORD PTR SS:[BP+FR_EIP]
        MOV     [SAVE_RM_IP],AX
        MOV     AX,WORD PTR SS:[BP+FR_CS]
        MOV     [SAVE_RM_CS],AX
        MOV     AX,WORD PTR SS:[BP+FR_EFLAGS]
        AND     AX,0FFFh                ; VM=0, IOPL=0
        MOV     [SAVE_RM_FLAGS],AX
        MOV     AX,WORD PTR SS:[BP+FR_V86_ESP]
        MOV     [SAVE_RM_SP],AX
        MOV     AX,WORD PTR SS:[BP+FR_V86_SS]
        MOV     [SAVE_RM_SS],AX
        MOV     AX,WORD PTR SS:[BP+FR_V86_DS]
        MOV     [SAVE_RM_DS],AX
        MOV     AX,WORD PTR SS:[BP+FR_V86_ES]
        MOV     [SAVE_RM_ES],AX
        MOV     AX,WORD PTR SS:[BP+FR_V86_FS]
        MOV     [SAVE_RM_FS],AX
        MOV     AX,WORD PTR SS:[BP+FR_V86_GS]
        MOV     [SAVE_RM_GS],AX
        MOV     AX,WORD PTR SS:[BP+FR_EAX]
        MOV     [SAVE_RM_AX],AX
        MOV     AX,WORD PTR SS:[BP+FR_EBX]
        MOV     [SAVE_RM_BX],AX
        MOV     AX,WORD PTR SS:[BP+FR_ECX]
        MOV     [SAVE_RM_CX],AX
        MOV     AX,WORD PTR SS:[BP+FR_EDX]
        MOV     [SAVE_RM_DX],AX
        MOV     AX,WORD PTR SS:[BP+FR_ESI]
        MOV     [SAVE_RM_SI],AX
        MOV     AX,WORD PTR SS:[BP+FR_EDI]
        MOV     [SAVE_RM_DI],AX
        MOV     AX,WORD PTR SS:[BP+FR_EBP]
        MOV     [SAVE_RM_BP],AX

        MOV     BYTE PTR [IN_V86_MODE],0

        ; Load 16-bit 64KB real-mode-compatible data descriptors before PE=0
        MOV     AX,SEL_REAL_DATA
        MOV     DS,AX
        MOV     ES,AX
        MOV     FS,AX
        MOV     GS,AX
        MOV     SS,AX

        ; CODE_PHYS (< 640KB) is 1:1 identity-mapped in PT0, so disabling PG+PE
        ; in SEL_R0_CODE16 executes seamlessly at the exact same physical EIP.
        MOV     EAX,CR0
        AND     EAX,7FFFFFFEh           ; PG=0, PE=0
        MOV     CR0,EAX
        XOR     EAX,EAX
        MOV     CR3,EAX

        ; Far jump to real-mode CODE_SEG:RM_RESUMED (segment patched at init)
        DB      0EAh
        DW      OFFSET RM_RESUMED
RM_JUMP_SEG     DW      0

RM_RESUMED:
        DB      66h
        LIDT    FWORD PTR CS:[REAL_IDTR]
        MOV     SS,CS:[SAVE_RM_SS]
        MOV     SP,CS:[SAVE_RM_SP]
        MOV     DS,CS:[SAVE_RM_DS]
        MOV     ES,CS:[SAVE_RM_ES]
        MOV     FS,CS:[SAVE_RM_FS]
        MOV     GS,CS:[SAVE_RM_GS]
        PUSH    WORD PTR CS:[SAVE_RM_FLAGS]
        PUSH    WORD PTR CS:[SAVE_RM_CS]
        PUSH    WORD PTR CS:[SAVE_RM_IP]
        MOV     AX,CS:[SAVE_RM_AX]
        MOV     BX,CS:[SAVE_RM_BX]
        MOV     CX,CS:[SAVE_RM_CX]
        MOV     DX,CS:[SAVE_RM_DX]
        MOV     SI,CS:[SAVE_RM_SI]
        MOV     DI,CS:[SAVE_RM_DI]
        MOV     BP,CS:[SAVE_RM_BP]
        IRET
PM_EXIT_TO_REAL ENDP

; ---------------------------------------------------------------------------
; 256-Vector IDT Entry Stubs
; Every non-error-code vector pushes its 8-bit vector number and jumps to
; COMMON_IRQ_REFLECT. Vectors 08h, 0Ah, 0Bh, 0Ch, 0Dh, 0Eh check SP against
; R0_SP_ERRCODE to distinguish CPU exceptions (error code pushed) from
; hardware IRQs (no error code pushed).
; ---------------------------------------------------------------------------
IDT_STUB_BASE   LABEL   BYTE
VEC_NUM = 0
REPT    256
        DB      6Ah, VEC_NUM            ; PUSH imm8 (2 bytes)
        DB      0E9h                    ; Forced 3-byte JMP rel16 -> exact 5 bytes
        DW      OFFSET COMMON_IRQ_REFLECT - ($ + 2)
VEC_NUM = VEC_NUM + 1
ENDM

; Dedicated handler for vector 06h (#UD): authenticates EMM386 UD2 hypercalls!
IDT_VEC_06:
        PUSH    06h
        PUSHAD
        MOV     BP,SP
        MOV     AX,SEL_R0_DATA16
        MOV     DS,AX
        MOV     AX,SEL_FLAT_DATA
        MOV     ES,AX
        MOV     AX,WORD PTR SS:[BP+FR_CS]
        CMP     AX,[CODE_SEG]
        JNE     UD_REFLECT
        MOVZX   ESI,AX
        SHL     ESI,4
        MOVZX   EAX,WORD PTR SS:[BP+FR_EIP]
        ADD     ESI,EAX
        CMP     WORD PTR ES:[ESI],0B0Fh ; UD2 (0Fh, 0Bh)?
        JNE     UD_REFLECT
        ADD     WORD PTR SS:[BP+FR_EIP],2
        JMP     GP_HC_DISPATCH
UD_REFLECT:
        MOV     AL,06h
        JMP     V86_REFLECT_AL

; Dedicated discriminators for vectors 08h, 0Ah..0Eh
IDT_VEC_08:
        CMP     SP,R0_SP_ERRCODE
        JE      EXC_FATAL_ERR
        PUSH    08h
        JMP     COMMON_IRQ_REFLECT
IDT_VEC_0A:
        CMP     SP,R0_SP_ERRCODE
        JE      EXC_FATAL_ERR
        PUSH    0Ah
        JMP     COMMON_IRQ_REFLECT
IDT_VEC_0B:
        CMP     SP,R0_SP_ERRCODE
        JE      EXC_FATAL_ERR
        PUSH    0Bh
        JMP     COMMON_IRQ_REFLECT
IDT_VEC_0C:
        CMP     SP,R0_SP_ERRCODE
        JE      EXC_FATAL_ERR
        PUSH    0Ch
        JMP     COMMON_IRQ_REFLECT
IDT_VEC_0D:
        CMP     SP,R0_SP_ERRCODE
        JE      EXC_GP_ENTRY
        PUSH    0Dh                     ; Hardware IRQ5 -> reflect to V86
        JMP     COMMON_IRQ_REFLECT
IDT_VEC_0E:
        CMP     SP,R0_SP_ERRCODE
        JE      EXC_PF_ENTRY
        PUSH    0Eh                     ; Hardware IRQ6 (floppy!) -> reflect to V86
        JMP     COMMON_IRQ_REFLECT

EXC_FATAL_ERR:
        ; Drop 4-byte error code -> leave 2-byte tag slot and reflect INT 0Dh
        ADD     SP,2
        PUSHAD
        MOV     BP,SP
        MOV     AX,SEL_R0_DATA16
        MOV     DS,AX
        MOV     AX,SEL_FLAT_DATA
        MOV     ES,AX
        MOV     AL,0Dh
        JMP     V86_REFLECT_AL

EXC_PF_ENTRY:
        ; Unexpected #PF from V86: discard error code and reflect INT 0Eh?
        ; No, reflecting INT 0Eh would fire floppy IRQ6 handler! Reflect INT 0Dh.
        ADD     SP,2
        PUSHAD
        MOV     BP,SP
        MOV     AX,SEL_R0_DATA16
        MOV     DS,AX
        MOV     AX,SEL_FLAT_DATA
        MOV     ES,AX
        MOV     AL,0Dh
        JMP     V86_REFLECT_AL

; ---------------------------------------------------------------------------
; COMMON_IRQ_REFLECT: Reflect vector byte at [BP+FR_VEC] to V86 IVT
; ---------------------------------------------------------------------------
COMMON_IRQ_REFLECT:
        PUSHAD
        MOV     BP,SP
        MOV     AX,SEL_R0_DATA16
        MOV     DS,AX
        MOV     AX,SEL_FLAT_DATA
        MOV     ES,AX
        MOV     AL,BYTE PTR SS:[BP+FR_VEC]
        TEST    WORD PTR SS:[BP+FR_EFLAGS+2],0002h ; VM=1 (from V86)?
        JNZ     V86_REFLECT_AL
        ; Hardware IRQ woke our Ring-0 HLT in GP_HLT: save vector, clear IF, return to GP_HLT.
        MOV     [R0_HLT_VEC],AL
        AND     WORD PTR SS:[BP+FR_EFLAGS], NOT 0200h
        JMP     V86_RETURN

; ---------------------------------------------------------------------------
; V86_REFLECT_AL: Reflect interrupt AL (0..255) onto the V86 stack and IVT
; Input:  AL = vector, BP -> Ring-0 frame, DS = SEL_R0_DATA16, ES = SEL_FLAT_DATA
; ---------------------------------------------------------------------------
V86_REFLECT_AL:
        MOVZX   EBX,AL
        ; Push FLAGS, CS, IP onto V86 stack (SS:SP -= 6)
        MOV     AX,WORD PTR SS:[BP+FR_V86_ESP]
        SUB     AX,6
        MOV     WORD PTR SS:[BP+FR_V86_ESP],AX
        MOVZX   EDI,WORD PTR SS:[BP+FR_V86_SS]
        SHL     EDI,4
        MOVZX   EAX,AX
        ADD     EDI,EAX
        MOV     AX,WORD PTR SS:[BP+FR_EIP]
        MOV     ES:[EDI],AX
        MOV     AX,WORD PTR SS:[BP+FR_CS]
        MOV     ES:[EDI+2],AX
        MOV     AX,WORD PTR SS:[BP+FR_EFLAGS]
        AND     AX,0FFFh
        OR      AX,[V86_VIOPL_NT]
        MOV     ES:[EDI+4],AX
        ; Clear IF & TF for target ISR (per real-mode INT semantics)
        AND     WORD PTR SS:[BP+FR_EFLAGS], NOT 0300h
        ; Load CS:IP from real-mode IVT at linear 0000:vec*4
        SHL     EBX,2
        MOVZX   EAX,WORD PTR ES:[EBX]
        MOV     SS:[BP+FR_EIP],EAX
        MOVZX   EAX,WORD PTR ES:[EBX+2]
        MOV     SS:[BP+FR_CS],EAX

V86_RETURN:
        POPAD
        ADD     SP,2
        IRETD

; ---------------------------------------------------------------------------
; EXC_GP_ENTRY: Full V86 #GP Sensitive-Instruction Emulator
; ---------------------------------------------------------------------------
EXC_GP_ENTRY:
        ADD     SP,2                    ; shrink 4B error code to 2B FR_VEC slot
        PUSHAD
        MOV     BP,SP
        MOV     AX,SEL_R0_DATA16
        MOV     DS,AX
        MOV     AX,SEL_FLAT_DATA
        MOV     ES,AX

        ; Compute linear address of faulting V86 instruction: ESI = (CS<<4) + IP
        MOVZX   ESI,WORD PTR SS:[BP+FR_CS]
        SHL     ESI,4
        MOVZX   EAX,WORD PTR SS:[BP+FR_EIP]
        ADD     ESI,EAX
        MOV     EDX,ESI                 ; EDX = start linear addr (to compute len)
        XOR     CL,CL                   ; CL bit 0 = 66h (op32), bit 1 = 67h (addr32)

GP_PREFIX_LP:
        MOV     AL,ES:[ESI]
        CMP     AL,66h
        JNE     GP_CHK_67
        OR      CL,01h
        INC     ESI
        JMP     SHORT GP_PREFIX_LP
GP_CHK_67:
        CMP     AL,67h
        JNE     GP_CHK_SEG
        OR      CL,02h
        INC     ESI
        JMP     SHORT GP_PREFIX_LP
GP_CHK_SEG:
        CMP     AL,26h
        JE      GP_SKIP_PFX
        CMP     AL,2Eh
        JE      GP_SKIP_PFX
        CMP     AL,36h
        JE      GP_SKIP_PFX
        CMP     AL,3Eh
        JE      GP_SKIP_PFX
        CMP     AL,64h
        JE      GP_SKIP_PFX
        CMP     AL,65h
        JE      GP_SKIP_PFX
        CMP     AL,0F0h                 ; LOCK
        JE      GP_SKIP_PFX
        CMP     AL,0F2h                 ; REPNE
        JE      GP_SKIP_PFX
        CMP     AL,0F3h                 ; REP
        JNE     GP_DECODE
GP_SKIP_PFX:
        INC     ESI
        JMP     SHORT GP_PREFIX_LP

GP_DECODE:
        INC     ESI                     ; ESI now points past primary opcode byte
        CMP     AL,0FAh                 ; CLI
        JE      GP_CLI
        CMP     AL,0FBh                 ; STI
        JE      GP_STI
        CMP     AL,9Ch                  ; PUSHF / PUSHFD
        JE      GP_PUSHF
        CMP     AL,9Dh                  ; POPF / POPFD
        JE      GP_POPF
        CMP     AL,0CFh                 ; IRET / IRETD
        JE      GP_IRET
        CMP     AL,0CDh                 ; INT imm8
        JE      GP_INT_NN
        CMP     AL,0F4h                 ; HLT
        JE      GP_HLT
        CMP     AL,0E4h                 ; IN AL, imm8
        JE      GP_IN_IMM8
        CMP     AL,0E6h                 ; OUT imm8, AL
        JE      GP_OUT_IMM8
        CMP     AL,0ECh                 ; IN AL, DX
        JE      GP_IN_DX
        CMP     AL,0EEh                 ; OUT DX, AL
        JE      GP_OUT_DX
        CMP     AL,0Fh                  ; 2-byte 0Fh opcode
        JE      GP_OP_0F
        ; Unknown #GP -> reflect INT 0Dh to V86
        MOV     AL,0Dh
        JMP     V86_REFLECT_AL

; --- CLI ---
GP_CLI:
        AND     WORD PTR SS:[BP+FR_EFLAGS], NOT 0200h
        JMP     GP_ADV_RET

; --- STI ---
GP_STI:
        OR      WORD PTR SS:[BP+FR_EFLAGS], 0200h
        JMP     GP_ADV_RET

; --- HLT ---
GP_HLT:
        ; When V86 IF=1, halt in Ring 0 until the next hardware interrupt and
        ; reflect that interrupt to V86 (resuming right after HLT) instead of
        ; busy-spinning on idle DOS prompts (CON / ANSI.SYS STI;HLT).
        TEST    WORD PTR SS:[BP+FR_EFLAGS],0200h
        JZ      GP_HLT_RET
        SUB     ESI,EDX
        ADD     WORD PTR SS:[BP+FR_EIP],SI
        MOV     BYTE PTR [R0_HLT_VEC],0FFh
        STI
        HLT
        CLI
        MOV     AL,[R0_HLT_VEC]
        CMP     AL,0FFh
        JE      GP_HLT_DONE
        JMP     V86_REFLECT_AL
GP_HLT_DONE:
        JMP     V86_RETURN
GP_HLT_RET:
        JMP     GP_ADV_RET

; --- PUSHF / PUSHFD ---
GP_PUSHF:
        TEST    CL,01h
        JNZ     GP_PUSHFD
        MOV     AX,WORD PTR SS:[BP+FR_V86_ESP]
        SUB     AX,2
        MOV     WORD PTR SS:[BP+FR_V86_ESP],AX
        MOVZX   EDI,WORD PTR SS:[BP+FR_V86_SS]
        SHL     EDI,4
        MOVZX   EAX,AX
        ADD     EDI,EAX
        MOV     AX,WORD PTR SS:[BP+FR_EFLAGS]
        AND     AX,0FFFh
        OR      AX,[V86_VIOPL_NT]
        MOV     ES:[EDI],AX
        JMP     GP_ADV_RET
GP_PUSHFD:
        MOV     AX,WORD PTR SS:[BP+FR_V86_ESP]
        SUB     AX,4
        MOV     WORD PTR SS:[BP+FR_V86_ESP],AX
        MOVZX   EDI,WORD PTR SS:[BP+FR_V86_SS]
        SHL     EDI,4
        MOVZX   EAX,AX
        ADD     EDI,EAX
        MOV     EAX,SS:[BP+FR_EFLAGS]
        AND     EAX,00000FFFh           ; clear VM (17), RF (16), IOPL/NT
        OR      AX,[V86_VIOPL_NT]
        MOV     ES:[EDI],EAX
        JMP     GP_ADV_RET

; --- POPF / POPFD ---
GP_POPF:
        MOVZX   EDI,WORD PTR SS:[BP+FR_V86_SS]
        SHL     EDI,4
        MOVZX   EAX,WORD PTR SS:[BP+FR_V86_ESP]
        ADD     EDI,EAX
        TEST    CL,01h
        JNZ     GP_POPFD
        MOV     AX,ES:[EDI]
        ADD     WORD PTR SS:[BP+FR_V86_ESP],2
        JMP     SHORT GP_APPLY_F
GP_POPFD:
        MOV     EAX,ES:[EDI]
        ADD     WORD PTR SS:[BP+FR_V86_ESP],4
GP_APPLY_F:
        MOV     BX,AX
        AND     BX,7000h
        MOV     [V86_VIOPL_NT],BX
        AND     AX,0FFFh                ; keep CF..OF including TF, IF, DF
        OR      AX,0002h
        MOV     WORD PTR SS:[BP+FR_EFLAGS],AX
        JMP     GP_ADV_RET

; --- IRET / IRETD ---
GP_IRET:
        MOVZX   EDI,WORD PTR SS:[BP+FR_V86_SS]
        SHL     EDI,4
        MOVZX   EAX,WORD PTR SS:[BP+FR_V86_ESP]
        ADD     EDI,EAX
        TEST    CL,01h
        JNZ     GP_IRETD
        MOVZX   EAX,WORD PTR ES:[EDI]
        MOV     SS:[BP+FR_EIP],EAX
        MOVZX   EAX,WORD PTR ES:[EDI+2]
        MOV     SS:[BP+FR_CS],EAX
        MOV     AX,ES:[EDI+4]
        ADD     WORD PTR SS:[BP+FR_V86_ESP],6
        JMP     SHORT GP_IRET_F
GP_IRETD:
        MOV     EAX,ES:[EDI]
        MOV     SS:[BP+FR_EIP],EAX
        MOVZX   EAX,WORD PTR ES:[EDI+4]
        MOV     SS:[BP+FR_CS],EAX
        MOV     AX,ES:[EDI+8]
        ADD     WORD PTR SS:[BP+FR_V86_ESP],12
GP_IRET_F:
        MOV     BX,AX
        AND     BX,7000h
        MOV     [V86_VIOPL_NT],BX
        AND     AX,0FFFh
        OR      AX,0002h
        MOV     WORD PTR SS:[BP+FR_EFLAGS],AX
        JMP     V86_RETURN

; --- INT imm8 ---
GP_INT_NN:
        MOV     AL,ES:[ESI]             ; AL = interrupt vector number
        INC     ESI
        ; Advance V86_EIP past INT imm8 first!
        SUB     ESI,EDX
        ADD     WORD PTR SS:[BP+FR_EIP],SI

        CMP     AL,67h
        JNE     GP_INT_NOT67
        ; Fast path if IVT[67h] still points to our own INT67_V86_STUB
        MOV     BX,ES:[67h*4 + 2]
        CMP     BX,[CODE_SEG]
        JNE     GP_INT_REFL
        CMP     WORD PTR ES:[67h*4], OFFSET INT67_V86_STUB
        JNE     GP_INT_REFL
        JMP     PM_INT67_DISPATCH

GP_INT_NOT67:
        CMP     AL,4Bh
        JNE     GP_INT_NOT4B
        CMP     BYTE PTR SS:[BP+FR_EAX+1], 81h
        JNE     GP_INT_REFL
        MOV     BX,ES:[4Bh*4 + 2]
        CMP     BX,[CODE_SEG]
        JNE     GP_INT_REFL
        CMP     WORD PTR ES:[4Bh*4], OFFSET INT4B_V86_STUB
        JNE     GP_INT_REFL
        JMP     PM_VDS_DISPATCH

GP_INT_NOT4B:
        CMP     AL,15h
        JNE     GP_INT_REFL
        CMP     BYTE PTR SS:[BP+FR_EAX+1], 87h
        JE      PM_INT15_87
        CMP     BYTE PTR SS:[BP+FR_EAX+1], 24h
        JE      PM_INT15_24

GP_INT_REFL:
        JMP     V86_REFLECT_AL

; --- IN/OUT trapped ports (Port 92h virtual A20) ---
GP_IN_IMM8:
        MOVZX   BX,BYTE PTR ES:[ESI]
        INC     ESI
        JMP     SHORT GP_DO_IN8
GP_IN_DX:
        MOV     BX,WORD PTR SS:[BP+FR_EDX]
GP_DO_IN8:
        CMP     BX,92h
        JNE     GP_IN8_HW
        IN      AL,92h
        AND     AL,0FDh                 ; clear real A20 bit
        CMP     BYTE PTR [VIRT_A20],0
        JZ      GP_IN92_PUT
        OR      AL,02h                  ; inject virtual A20 bit
GP_IN92_PUT:
        MOV     BYTE PTR SS:[BP+FR_EAX],AL
        JMP     GP_ADV_RET
GP_IN8_HW:
        MOV     DX,BX
        IN      AL,DX
        MOV     BYTE PTR SS:[BP+FR_EAX],AL
        JMP     GP_ADV_RET

GP_OUT_IMM8:
        MOVZX   BX,BYTE PTR ES:[ESI]
        INC     ESI
        JMP     SHORT GP_DO_OUT8
GP_OUT_DX:
        MOV     BX,WORD PTR SS:[BP+FR_EDX]
GP_DO_OUT8:
        MOV     AL,BYTE PTR SS:[BP+FR_EAX]
        CMP     BX,92h
        JNE     GP_OUT8_HW
        TEST    AL,01h                  ; Fast CPU reset bit?
        JNZ     GP_OUT92_RESET
        SHR     AL,1
        AND     AL,1                    ; bit 1 = virtual A20 enable
        CALL    PM_SET_A20
        JMP     GP_ADV_RET
GP_OUT92_RESET:
        OUT     92h,AL                  ; pass reset through
        JMP     GP_ADV_RET
GP_OUT8_HW:
        MOV     DX,BX
        OUT     DX,AL
        JMP     GP_ADV_RET

; --- 0Fh Two-Byte Opcodes ---
GP_OP_0F:
        MOV     AL,ES:[ESI]
        INC     ESI
        CMP     AL,0Bh                  ; UD2 = private EMM386 hypercall
        JE      GP_HYPERCALL
        CMP     AL,06h                  ; CLTS
        JE      GP_ADV_RET
        CMP     AL,08h                  ; INVD
        JE      GP_ADV_RET
        CMP     AL,09h                  ; WBINVD
        JE      GP_ADV_RET
        CMP     AL,20h                  ; MOV r32, CRn
        JE      GP_MOV_FROM_CR
        CMP     AL,22h                  ; MOV CRn, r32
        JE      GP_MOV_TO_CR
        MOV     AL,06h                  ; reflect #UD
        JMP     V86_REFLECT_AL

GP_MOV_FROM_CR:
        MOV     AL,ES:[ESI]             ; ModRM: reg=CR#, rm=dest r32
        INC     ESI
        MOV     BL,AL
        SHR     BL,3
        AND     BL,7                    ; BL = CR#
        MOV     ECX,CR0
        OR      BL,BL
        JZ      GP_MCR_GOT
        XOR     ECX,ECX
        CMP     BL,3
        JNE     GP_MCR_GOT
        MOV     ECX,CR3
GP_MCR_GOT:
        AND     AL,7                    ; AL = r32 (0=EAX..7=EDI)
        ; Map r32 index (0..7) to PUSHAD offset: 7-r32 -> (7-r)*4
        MOV     BL,7
        SUB     BL,AL
        SHL     BL,2
        XOR     BH,BH
        PUSH    SI
        MOV     SI,BX
        MOV     SS:[BP+SI],ECX
        POP     SI
        JMP     SHORT GP_ADV_RET

GP_MOV_TO_CR:
        INC     ESI                     ; skip ModRM (ignore in V86)
        JMP     SHORT GP_ADV_RET

GP_HYPERCALL:
        ; Only honor private hypercalls originating from EMM386's own CODE_SEG!
        MOV     AX,WORD PTR SS:[BP+FR_CS]
        CMP     AX,[CODE_SEG]
        JE      GP_HC_AUTH
        MOV     AL,06h                  ; foreign UD2 -> reflect #UD
        JMP     V86_REFLECT_AL
GP_HC_AUTH:
        SUB     ESI,EDX
        ADD     WORD PTR SS:[BP+FR_EIP],SI
GP_HC_DISPATCH:
        ; Chained INT 67h / INT 4Bh traps preserve V86 AL without touching it
        CMP     WORD PTR SS:[BP+FR_EIP], OFFSET INT67_V86_STUB + 2
        JE      HC_DO_INT67
        CMP     WORD PTR SS:[BP+FR_EIP], OFFSET INT4B_V86_TRAP + 2
        JE      HC_DO_VDS
        MOV     AL,BYTE PTR SS:[BP+FR_EAX]
        CMP     AL,HC_SET_A20
        JE      HC_DO_SET_A20
        CMP     AL,HC_GET_A20
        JE      HC_DO_GET_A20
        CMP     AL,HC_EXIT_REAL
        JE      HC_DO_EXIT_REAL
        CMP     AL,HC_INT67_CHAIN
        JE      HC_DO_INT67
        CMP     AL,HC_REFRESH_GEM
        JE      HC_DO_REFRESH_GEM
        JMP     V86_RETURN

HC_DO_VDS:
        JMP     PM_VDS_DISPATCH

HC_DO_SET_A20:
        MOV     AL,BYTE PTR SS:[BP+FR_EBX]
        CALL    PM_SET_A20
        JMP     V86_RETURN

HC_DO_GET_A20:
        MOV     AL,[VIRT_A20]
        MOV     BYTE PTR SS:[BP+FR_EAX],AL
        JMP     V86_RETURN

HC_DO_EXIT_REAL:
        JMP     PM_EXIT_TO_REAL

HC_DO_INT67:
        JMP     PM_INT67_DISPATCH

HC_DO_REFRESH_GEM:
        CALL    PM_BUILD_GEMMIS_TABLE
        JMP     V86_RETURN

GP_ADV_RET:
        SUB     ESI,EDX
        ADD     WORD PTR SS:[BP+FR_EIP],SI
        JMP     V86_RETURN

; ---------------------------------------------------------------------------
; PM_INT15_87: Clean-room Ring-0 BIOS Extended Memory Block Move (INT 15h/87h)
; Allows HIMEM.SYS XMS AH=0Bh, RAMDRIVE, etc. to move extended memory cleanly
; while CPU runs in V86 mode (bypassing BIOS's real-mode PM switch).
; Input:  V86 CX = word count, V86 ES:SI -> 48-byte GDT
; Output: V86 AH = 00h, CF = 0, ZF = 1
; ---------------------------------------------------------------------------
PM_INT15_87:
        MOVZX   ECX,WORD PTR SS:[BP+FR_ECX]
        OR      ECX,ECX
        JZ      I15_87_OK
        ; Linear address of caller's GDT: EBX = (V86_ES << 4) + V86_SI
        MOVZX   EBX,WORD PTR SS:[BP+FR_V86_ES]
        SHL     EBX,4
        MOVZX   EAX,WORD PTR SS:[BP+FR_ESI]
        ADD     EBX,EAX
        ; Extract 32-bit source base from descriptor at [EBX+10h]
        MOV     AH,ES:[EBX+17h]         ; base 24..31 (high byte of high word)
        MOV     AL,ES:[EBX+14h]         ; base 16..23 (low byte of high word)
        SHL     EAX,16
        MOV     AX,ES:[EBX+12h]         ; base 0..15
        MOV     ESI,EAX
        ; Extract 32-bit dest base from descriptor at [EBX+18h]
        MOV     AH,ES:[EBX+1Fh]         ; base 24..31
        MOV     AL,ES:[EBX+1Ch]         ; base 16..23
        SHL     EAX,16
        MOV     AX,ES:[EBX+1Ah]
        MOV     EDI,EAX

        ; Temporarily force physical HMA identity if virtual A20 is off
        MOV     BL,[VIRT_A20]
        OR      BL,BL
        JNZ     I15_87_COPY
        MOV     AL,1
        CALL    PM_SET_A20
I15_87_COPY:
        ; Copy ECX words from ES:[ESI] to ES:[EDI] (handles arbitrary overlap)
        SHL     ECX,1                   ; byte count
        CMP     EDI,ESI
        JE      I15_87_RESTORE
        JB      I15_87_FWD
        MOV     EAX,ESI
        ADD     EAX,ECX
        CMP     EDI,EAX
        JB      I15_87_BWD
I15_87_FWD:
        ; Fast dword copy forward using flat ES
        PUSH    DS
        MOV     AX,SEL_FLAT_DATA
        MOV     DS,AX
        CLD
I15_FWD_LP:
        CMP     ECX,4
        JB      I15_FWD_B
        MOV     EAX,DS:[ESI]
        MOV     ES:[EDI],EAX
        ADD     ESI,4
        ADD     EDI,4
        SUB     ECX,4
        JMP     SHORT I15_FWD_LP
I15_FWD_B:
        OR      ECX,ECX
        JZ      I15_FWD_DN
        MOV     AL,DS:[ESI]
        MOV     ES:[EDI],AL
        INC     ESI
        INC     EDI
        DEC     ECX
        JMP     SHORT I15_FWD_B
I15_FWD_DN:
        POP     DS
        JMP     SHORT I15_87_RESTORE

I15_87_BWD:
        PUSH    DS
        MOV     AX,SEL_FLAT_DATA
        MOV     DS,AX
        ADD     ESI,ECX
        ADD     EDI,ECX
I15_BWD_LP:
        OR      ECX,ECX
        JZ      I15_BWD_DN
        DEC     ESI
        DEC     EDI
        MOV     AL,DS:[ESI]
        MOV     ES:[EDI],AL
        DEC     ECX
        JMP     SHORT I15_BWD_LP
I15_BWD_DN:
        POP     DS

I15_87_RESTORE:
        OR      BL,BL
        JNZ     I15_87_OK
        XOR     AL,AL
        CALL    PM_SET_A20

I15_87_OK:
        MOV     BYTE PTR SS:[BP+FR_EAX+1], 00h
        AND     WORD PTR SS:[BP+FR_EFLAGS], NOT 0001h ; CF=0
        OR      WORD PTR SS:[BP+FR_EFLAGS], 0040h     ; ZF=1
        JMP     V86_RETURN

; ---------------------------------------------------------------------------
; PM_INT15_24: Virtualize BIOS A20 Gate Control (INT 15h AX=2400h..2403h)
; Keeps physical A20 permanently enabled for Protected Mode page tables while
; emulating virtual A20 wrap in PT0 PTEs 256..271.
; ---------------------------------------------------------------------------
PM_INT15_24:
        MOV     AL,BYTE PTR SS:[BP+FR_EAX]
        CMP     AL,00h
        JE      I15_24_OFF
        CMP     AL,01h
        JE      I15_24_ON
        CMP     AL,02h
        JE      I15_24_STAT
        CMP     AL,03h
        JE      I15_24_SUP
        MOV     AL,15h
        JMP     V86_REFLECT_AL
I15_24_OFF:
        XOR     AL,AL
        CALL    PM_SET_A20
        JMP     SHORT I15_24_OK
I15_24_ON:
        MOV     AL,1
        CALL    PM_SET_A20
        JMP     SHORT I15_24_OK
I15_24_STAT:
        MOV     AL,[VIRT_A20]
        MOV     BYTE PTR SS:[BP+FR_EAX],AL
        JMP     SHORT I15_24_OK
I15_24_SUP:
        MOV     WORD PTR SS:[BP+FR_EBX],0003h
I15_24_OK:
        MOV     BYTE PTR SS:[BP+FR_EAX+1],00h
        AND     WORD PTR SS:[BP+FR_EFLAGS], NOT 0001h
        JMP     V86_RETURN
