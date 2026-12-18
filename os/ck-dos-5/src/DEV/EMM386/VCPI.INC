; Copyright (c) 2026 C. Klukas
; SPDX-License-Identifier: MIT
;
; VCPI.INC — Clean-room VCPI 1.0 Server (INT 67h AX=DE00h..DE0Ch and
;            32-bit Protected-Mode Far Call Interface).

; ---------------------------------------------------------------------------
; PM_VCPI_V86_DISPATCH: Handle INT 67h AX=DE00h..DE0Ch from V86 Mode
; Input:  AL = subfunction (00h..0Ch), DS=SEL_R0_DATA16, ES=SEL_FLAT_DATA,
;         BP -> unified Ring-0 V86 frame.
; ---------------------------------------------------------------------------
PM_VCPI_V86_DISPATCH:
        CMP     AL,0Ch
        JA      VCPI_V86_BAD
        MOVZX   BX,AL
        SHL     BX,1
        JMP     WORD PTR [VCPI_V86_TAB+BX]

VCPI_V86_TAB    DW      OFFSET VCPI_V_00_PRES
                DW      OFFSET VCPI_V_01_IFACE
                DW      OFFSET VCPI_V_02_MAXPHYS
                DW      OFFSET VCPI_V_03_FREE
                DW      OFFSET VCPI_V_04_ALLOC
                DW      OFFSET VCPI_V_05_FREE4K
                DW      OFFSET VCPI_V_06_L2P
                DW      OFFSET VCPI_V_07_RDCR0
                DW      OFFSET VCPI_V_08_RDDR
                DW      OFFSET VCPI_V_09_WRDR
                DW      OFFSET VCPI_V_0A_GETPIC
                DW      OFFSET VCPI_V_0B_SETPIC
                DW      OFFSET VCPI_V_0C_TOPM

VCPI_V86_OK:
        MOV     BYTE PTR SS:[BP+FR_EAX+1],00h
        JMP     V86_RETURN
VCPI_V86_BAD:
        MOV     BYTE PTR SS:[BP+FR_EAX+1],8Fh
        JMP     V86_RETURN

; --- DE00h: VCPI Presence Detection ---
VCPI_V_00_PRES:
        MOV     WORD PTR SS:[BP+FR_EBX],0100h   ; VCPI version 1.0
        JMP     SHORT VCPI_V86_OK

; --- DE01h: Get Protected Mode Interface ---
; Input:  V86 ES:DI -> 4KB page-table buffer, V86 DS:SI -> 3 client GDT descriptors
; Output: V86 DI += 1024 (256 PTEs copied), EBX = 0 (offset in desc 0), AH = 0
VCPI_V_01_IFACE:
        ; Copy first 256 PTEs (1st MB) from PT0_PHYS to V86 ES:DI
        MOVZX   EDI,WORD PTR SS:[BP+FR_V86_ES]
        SHL     EDI,4
        MOVZX   EAX,WORD PTR SS:[BP+FR_EDI]
        ADD     EDI,EAX
        MOV     ESI,[PT0_PHYS]
        MOV     CX,256
V01_PT_LP:
        MOV     EAX,ES:[ESI]
        AND     EAX,0FFFFF1FFh          ; clear OS-available bits 9..11 per VCPI spec
        MOV     ES:[EDI],EAX
        ADD     ESI,4
        ADD     EDI,4
        LOOP    V01_PT_LP
        ADD     WORD PTR SS:[BP+FR_EDI],1024

        ; Fill 3 GDT descriptors at V86 DS:SI:
        ;   Desc 0: 32-bit Ring-0 Code (D=1), base = CODE_PHYS + OFFSET VCPI_PM_TRAMP32
        ;   Desc 1: 16-bit Ring-0 Code (D=0), base = CODE_PHYS
        ;   Desc 2: 32-bit Flat 4GB Data (G=1, B=1), base = 0
        MOVZX   EDI,WORD PTR SS:[BP+FR_V86_DS]
        SHL     EDI,4
        MOVZX   EAX,WORD PTR SS:[BP+FR_ESI]
        ADD     EDI,EAX

        ; Desc 0 (32-bit trampoline code)
        MOV     EAX,[CODE_PHYS]
        XOR     EBX,EBX
        MOV     BX,OFFSET VCPI_PM_TRAMP32
        ADD     EAX,EBX
        MOV     WORD PTR ES:[EDI+0],0FFFFh
        MOV     WORD PTR ES:[EDI+2],AX
        SHR     EAX,16
        MOV     BYTE PTR ES:[EDI+4],AL
        MOV     BYTE PTR ES:[EDI+5],9Ah         ; Present, Ring 0, Code R/X
        MOV     BYTE PTR ES:[EDI+6],40h         ; D=1 (32-bit), G=0
        MOV     BYTE PTR ES:[EDI+7],AH

        ; Desc 1 (16-bit Ring-0 code at CODE_PHYS)
        MOV     EAX,[CODE_PHYS]
        MOV     WORD PTR ES:[EDI+8],0FFFFh
        MOV     WORD PTR ES:[EDI+10],AX
        SHR     EAX,16
        MOV     BYTE PTR ES:[EDI+12],AL
        MOV     BYTE PTR ES:[EDI+13],9Ah        ; Present, Ring 0, Code R/X
        MOV     BYTE PTR ES:[EDI+14],00h        ; D=0 (16-bit), G=0
        MOV     BYTE PTR ES:[EDI+15],AH

        ; Desc 2 (Flat 4GB Ring-0 data)
        MOV     WORD PTR ES:[EDI+16],0FFFFh
        MOV     WORD PTR ES:[EDI+18],0000h
        MOV     BYTE PTR ES:[EDI+20],00h
        MOV     BYTE PTR ES:[EDI+21],92h        ; Present, Ring 0, Data R/W
        MOV     BYTE PTR ES:[EDI+22],0CFh       ; G=1, B=1, limit[19..16]=Fh
        MOV     BYTE PTR ES:[EDI+23],00h

        XOR     EAX,EAX
        MOV     SS:[BP+FR_EBX],EAX              ; entry point offset in Desc 0
        JMP     VCPI_V86_OK

; --- DE02h: Get Maximum Physical Memory Address ---
VCPI_V_02_MAXPHYS:
        MOV     EAX,[POOL_PHYS_END]
        SUB     EAX,1000h
        MOV     SS:[BP+FR_EDX],EAX
        JMP     VCPI_V86_OK

; --- DE03h: Get Number of Free 4 KB Pages ---
VCPI_V_03_FREE:
        MOVZX   EAX,WORD PTR [POOL_FREE_4K]
        MOV     SS:[BP+FR_EDX],EAX
        JMP     VCPI_V86_OK

; --- DE04h: Allocate a 4 KB Page ---
VCPI_V_04_ALLOC:
        CALL    POOL_ALLOC_4K_TOP
        JC      V04_FAIL
        MOV     SS:[BP+FR_EDX],EDX
        JMP     VCPI_V86_OK
V04_FAIL:
        MOV     BYTE PTR SS:[BP+FR_EAX+1],88h
        JMP     V86_RETURN

; --- DE05h: Free a 4 KB Page ---
VCPI_V_05_FREE4K:
        MOV     EDX,SS:[BP+FR_EDX]
        CALL    POOL_FREE_4K_ADDR
        JC      V05_FAIL
        JMP     VCPI_V86_OK
V05_FAIL:
        MOV     BYTE PTR SS:[BP+FR_EAX+1],8Ah
        JMP     V86_RETURN

; --- DE06h: Get Physical Address of 4 KB Page in 1st MB ---
VCPI_V_06_L2P:
        MOVZX   ECX,WORD PTR SS:[BP+FR_ECX]
        CMP     ECX,256
        JAE     V06_FAIL
        SHL     ECX,2
        ADD     ECX,[PT0_PHYS]
        MOV     EAX,ES:[ECX]
        AND     EAX,0FFFFF000h
        MOV     SS:[BP+FR_EDX],EAX
        JMP     VCPI_V86_OK
V06_FAIL:
        MOV     BYTE PTR SS:[BP+FR_EAX+1],8Bh
        JMP     V86_RETURN

; --- DE07h: Read CR0 ---
VCPI_V_07_RDCR0:
        MOV     EAX,CR0
        MOV     SS:[BP+FR_EBX],EAX
        JMP     VCPI_V86_OK

; --- DE08h: Read Debug Registers ---
VCPI_V_08_RDDR:
        MOVZX   EDI,WORD PTR SS:[BP+FR_V86_ES]
        SHL     EDI,4
        MOVZX   EAX,WORD PTR SS:[BP+FR_EDI]
        ADD     EDI,EAX
        XOR     EAX,EAX
        MOV     CX,8
V08_LP:
        MOV     ES:[EDI],EAX
        ADD     EDI,4
        LOOP    V08_LP
        JMP     VCPI_V86_OK

; --- DE09h: Load Debug Registers ---
VCPI_V_09_WRDR:
        JMP     VCPI_V86_OK

; --- DE0Ah: Get 8259A Interrupt Vector Mappings ---
VCPI_V_0A_GETPIC:
        MOV     AX,[VCPI_PIC_MASTER]
        MOV     WORD PTR SS:[BP+FR_EBX],AX
        MOV     AX,[VCPI_PIC_SLAVE]
        MOV     WORD PTR SS:[BP+FR_ECX],AX
        JMP     VCPI_V86_OK

; --- DE0Bh: Set 8259A Interrupt Vector Mappings ---
VCPI_V_0B_SETPIC:
        MOV     AX,WORD PTR SS:[BP+FR_EBX]
        MOV     [VCPI_PIC_MASTER],AX
        MOV     AX,WORD PTR SS:[BP+FR_ECX]
        MOV     [VCPI_PIC_SLAVE],AX
        JMP     VCPI_V86_OK

; --- DE0Ch: Switch from V86 Mode to Client Protected Mode ---
; Input: V86 ESI = linear address of VCPI switch-to-PM structure (in 1st MB)
VCPI_V_0C_TOPM:
        MOV     ESI,SS:[BP+FR_ESI]
        ; Read switch structure fields before switching CR3
        MOV     EAX,ES:[ESI+00h]
        MOV     [VCPI_CLI_CR3],EAX
        MOV     EBX,ES:[ESI+04h]        ; linear ptr to 6-byte client GDTR
        MOV     AX,ES:[EBX]
        MOV     WORD PTR [VCPI_CLI_GDTR],AX
        MOV     EAX,ES:[EBX+2]
        MOV     DWORD PTR [VCPI_CLI_GDTR+2],EAX
        MOV     EBX,ES:[ESI+08h]        ; linear ptr to 6-byte client IDTR
        MOV     AX,ES:[EBX]
        MOV     WORD PTR [VCPI_CLI_IDTR],AX
        MOV     EAX,ES:[EBX+2]
        MOV     DWORD PTR [VCPI_CLI_IDTR+2],EAX
        MOV     AX,ES:[ESI+0Ch]
        MOV     [VCPI_CLI_LDTR],AX
        MOV     AX,ES:[ESI+0Eh]
        MOV     [VCPI_CLI_TR],AX
        MOV     EAX,ES:[ESI+10h]
        MOV     [VCPI_CLI_EIP],EAX
        MOV     AX,ES:[ESI+14h]
        MOV     [VCPI_CLI_CS],AX

        ; VCPI preserves all but EAX, ESI and the segment registers: the
        ; client resumes with its own EBX..EBP (DOSX rebuilds SP from BP).
        ; Load them now: our stack is not mapped under the client's CR3.
        CLI
        MOV     EBX,SS:[BP+FR_EBX]
        MOV     ECX,SS:[BP+FR_ECX]
        MOV     EDX,SS:[BP+FR_EDX]
        MOV     EDI,SS:[BP+FR_EDI]
        MOV     EBP,SS:[BP+FR_EBP]
        ; Switch to client CR3, GDTR, IDTR, LDTR, TR and far-jump to client CS:EIP.
        ; All CS: reads live in CODE_PHYS (< 640 KB), mapped by the client's PT0.
        MOV     EAX,CS:[VCPI_CLI_CR3]
        MOV     CR3,EAX
        DB      66h
        LGDT    FWORD PTR CS:[VCPI_CLI_GDTR]
        DB      66h
        LIDT    FWORD PTR CS:[VCPI_CLI_IDTR]
        ; LTR marked the client's TSS busy at its last switch: clear the
        ; bit (through the client's paging) or this LTR faults.
        MOVZX   EAX,WORD PTR CS:[VCPI_CLI_TR]
        AND     AL,0F8h
        ADD     EAX,DWORD PTR CS:[VCPI_CLI_GDTR+2]
        AND     BYTE PTR ES:[EAX+5],NOT 02h
        LLDT    WORD PTR CS:[VCPI_CLI_LDTR]
        LTR     WORD PTR CS:[VCPI_CLI_TR]
        ; 32-bit indirect far jump: JMP FWORD PTR CS:[VCPI_CLI_EIP] (zero stack access!)
        DB      66h, 2Eh, 0FFh, 2Eh
        DW      OFFSET VCPI_CLI_EIP

; ---------------------------------------------------------------------------
; 32-bit Protected-Mode VCPI Entry Trampoline (runs in client's Desc 0, D=1)
; Raw 32-bit machine code (since ckmasm emits USE16 prefixes); switches CS
; from Desc 0 (D=1) to Desc 1 (Desc 0 + 8, D=0 USE16 at CODE_PHYS) with
; zero hardcoded selectors and full register preservation!
; ---------------------------------------------------------------------------
        EVEN
VCPI_PM_TRAMP32 LABEL   BYTE
        DB      50h                     ; PUSH EAX (save client EAX)
        DB      0Eh                     ; PUSH CS  (32-bit sel_0)
        DB      58h                     ; POP  EAX
        DB      83h, 0C0h, 08h          ; ADD  EAX, 8 (sel_1 = USE16 code)
        DB      50h                     ; PUSH EAX
        DB      68h                     ; PUSH imm32 (OFFSET VCPI_PM_ENTRY16)
        DW      OFFSET VCPI_PM_ENTRY16, 0
        DB      0CBh                    ; RETF (32-bit) -> sel_1:VCPI_PM_ENTRY16

; ---------------------------------------------------------------------------
; VCPI_PM_ENTRY16: Protected-Mode VCPI Handler (runs in client's Desc 1, D=0)
;   Client called sel_0:0 via 32-bit CALL FAR (so client's 32-bit EIP, CS are
;   on SS:ESP; we return via 32-bit RETFD = DB 66h, 0CBh!).
;   sel_2 = CS + 8 = Flat 4GB Data (base=0).
; ---------------------------------------------------------------------------
VCPI_PM_ENTRY16:
        POP     EAX                     ; restore client EAX
        CMP     AX,0DE0Ch
        JE      VPM_0C_TOV86

        PUSH    DS
        PUSH    ES
        PUSH    EBX
        MOV     BX,CS
        ADD     BX,8                    ; BX = sel_2 (Flat 4 GB data)
        MOV     ES,BX
        POP     EBX

        CMP     AX,0DE03h
        JE      VPM_03_FREE
        CMP     AX,0DE04h
        JE      VPM_04_ALLOC
        CMP     AX,0DE05h
        JE      VPM_05_FREE4K
        CMP     AX,0DE06h
        JE      VPM_06_L2P
        CMP     AX,0DE07h
        JE      VPM_07_RDCR0
        CMP     AX,0DE0Ah
        JE      VPM_0A_GETPIC
        CMP     AX,0DE0Bh
        JE      VPM_0B_SETPIC
        MOV     AH,8Fh
        JMP     VPM_RET

VPM_03_FREE:
        MOVZX   EDX,WORD PTR CS:[POOL_FREE_4K]
        XOR     AH,AH
        JMP     VPM_RET

VPM_04_ALLOC:
        ; Allocate from POOL_BITMAP via flat ES:[CODE_PHYS + ...]
        PUSH    ECX
        PUSH    ESI
        MOV     ESI,CS:[CODE_PHYS]
        CMP     WORD PTR ES:[ESI + OFFSET POOL_FREE_4K],0
        JE      VPM04_FAIL
        MOVZX   ECX,WORD PTR ES:[ESI + OFFSET POOL_TOTAL_4K]
        DEC     ECX
VPM04_LP:
        MOV     EBX,ECX
        SHR     EBX,3
        ADD     EBX,ESI
        PUSH    ECX
        AND     CL,7
        MOV     DL,1
        SHL     DL,CL
        POP     ECX
        TEST    BYTE PTR ES:[EBX + OFFSET POOL_BITMAP],DL
        JZ      VPM04_GOT
        OR      ECX,ECX
        JZ      VPM04_FAIL
        DEC     ECX
        JMP     SHORT VPM04_LP
VPM04_GOT:
        OR      BYTE PTR ES:[EBX + OFFSET POOL_BITMAP],DL
        DEC     WORD PTR ES:[ESI + OFFSET POOL_FREE_4K]
        MOV     EDX,ECX
        SHL     EDX,12
        ADD     EDX,ES:[ESI + OFFSET POOL_FREE_BASE]
        XOR     AH,AH
        POP     ESI
        POP     ECX
        JMP     VPM_RET
VPM04_FAIL:
        MOV     AH,88h
        POP     ESI
        POP     ECX
        JMP     VPM_RET

VPM_05_FREE4K:
        PUSH    ECX
        PUSH    ESI
        PUSH    EBX
        MOV     ESI,CS:[CODE_PHYS]
        TEST    EDX,0FFFh
        JNZ     VPM05_FAIL
        MOV     EBX,ES:[ESI + OFFSET POOL_FREE_BASE]
        CMP     EDX,EBX
        JB      VPM05_FAIL
        MOV     ECX,EDX
        SUB     ECX,EBX
        SHR     ECX,12
        MOVZX   EBX,WORD PTR ES:[ESI + OFFSET POOL_TOTAL_4K]
        CMP     ECX,EBX
        JAE     VPM05_FAIL
        MOV     EBX,ECX
        SHR     EBX,3
        ADD     EBX,ESI
        AND     CL,7
        MOV     AL,1
        SHL     AL,CL
        TEST    BYTE PTR ES:[EBX + OFFSET POOL_BITMAP],AL
        JZ      VPM05_FAIL
        NOT     AL
        AND     BYTE PTR ES:[EBX + OFFSET POOL_BITMAP],AL
        INC     WORD PTR ES:[ESI + OFFSET POOL_FREE_4K]
        XOR     AH,AH
        JMP     SHORT VPM05_DN
VPM05_FAIL:
        MOV     AH,8Ah
VPM05_DN:
        POP     EBX
        POP     ESI
        POP     ECX
        JMP     VPM_RET

VPM_06_L2P:
        CMP     CX,256
        JAE     VPM06_BAD
        PUSHFD
        CLI
        PUSH    EBX
        PUSH    ECX
        MOV     EBX,CR3
        MOV     EDX,CS:[PD_PHYS]
        MOV     CR3,EDX                 ; temporarily switch to EMM386 CR3
        MOVZX   ECX,CX
        SHL     ECX,2
        ADD     ECX,CS:[PT0_PHYS]
        MOV     EDX,ES:[ECX]
        AND     EDX,0FFFFF000h
        MOV     CR3,EBX                 ; restore client CR3
        POP     ECX
        POP     EBX
        POPFD
        XOR     AH,AH
        JMP     VPM_RET
VPM06_BAD:
        MOV     AH,8Bh
        JMP     VPM_RET

VPM_07_RDCR0:
        MOV     EBX,CR0
        XOR     AH,AH
        JMP     VPM_RET

VPM_0A_GETPIC:
        MOV     BX,CS:[VCPI_PIC_MASTER]
        MOV     CX,CS:[VCPI_PIC_SLAVE]
        XOR     AH,AH
        JMP     VPM_RET

VPM_0B_SETPIC:
        PUSH    ESI
        MOV     ESI,CS:[CODE_PHYS]
        MOV     ES:[ESI + OFFSET VCPI_PIC_MASTER],BX
        MOV     ES:[ESI + OFFSET VCPI_PIC_SLAVE],CX
        POP     ESI
        XOR     AH,AH

VPM_RET:
        POP     ES
        POP     DS
        DB      66h, 0CBh               ; 32-bit RETFD back to client!

; --- DE0Ch (Protected Mode): Switch from Client PM back to V86 Mode ---
; Per VCPI 1.0 spec:
;   Client calls DE0Ch with IF=0 and SS:ESP pointing to the 9-dword V86 frame
;   (after the 8-byte 32-bit CALL FAR return address, wait: spec says client
;    executes CALL FAR so SS:[ESP+8] has EIP, CS, reserved, ESP, SS, ES, DS, FS, GS!).
; Wait: per VCPI 1.0 spec section 5.2 (DE0Ch):
;   Client uses CALL FAR to enter DE0Ch, and the V86 IRETD frame is right at
;   SS:[ESP+8] (after the 8-byte 32-bit far return address pushed by CALL FAR)!
VPM_0C_TOV86:
        CLI
        ; DE0Ch destroys only EAX: park the registers this path uses
        PUSH    EDI
        PUSH    ESI
        PUSH    ECX
        PUSH    EBX
        MOV     BX,CS
        ADD     BX,8                    ; BX = sel_2 (Flat 4 GB data)
        MOV     ES,BX
        MOV     EDI,CS:[CODE_PHYS]
        XOR     EAX,EAX
        MOV     AX,OFFSET VCPI_V86_REGS
        ADD     EDI,EAX
        ; Copy the 4 parked registers, the 32-bit CALL FAR return and the
        ; 9-dword V86 frame (15 dwords) from client SS:[ESP] to CODE_PHYS
        MOV     ESI,ESP
        MOV     CX,15
VPM0C_CP:
        MOV     EAX,SS:[ESI]
        MOV     ES:[EDI],EAX
        ADD     ESI,4
        ADD     EDI,4
        LOOP    VPM0C_CP

        ; Switch back to EMM386 CR3, GDTR, IDTR, LDTR=0, TSS, and Ring-0 stack!
        MOV     EAX,CS:[PD_PHYS]
        MOV     CR3,EAX
        DB      66h
        LGDT    FWORD PTR CS:[PM_GDTR]
        DB      66h
        LIDT    FWORD PTR CS:[PM_IDTR]
        DB      0EAh
        DW      OFFSET VPM0C_MON_CS
        DW      SEL_R0_CODE16

VPM0C_MON_CS:
        MOV     AX,SEL_R0_DATA16
        MOV     DS,AX
        MOV     AX,SEL_FLAT_DATA
        MOV     ES,AX
        MOV     FS,AX
        MOV     GS,AX
        MOV     AX,SEL_R0_STACK
        MOV     SS,AX
        MOV     ESP,R0_ESP0

        ; Clear TSS Busy bit and reload TR + LDTR=0
        MOV     EBX,[GDT_PHYS]
        AND     BYTE PTR ES:[EBX + SEL_TSS + 5], NOT 02h
        MOV     AX,SEL_TSS
        LTR     AX
        XOR     AX,AX
        LLDT    AX

        ; Push 9-dword V86 frame from [VCPI_V86_FRAME] onto Ring-0 stack
        ; Order on stack (high to low): GS, FS, DS, ES, SS, ESP, EFLAGS, CS, EIP
        MOV     EAX,[VCPI_V86_FRAME + 32]
        PUSH    EAX                             ; GS
        MOV     EAX,[VCPI_V86_FRAME + 28]
        PUSH    EAX                             ; FS
        MOV     EAX,[VCPI_V86_FRAME + 24]
        PUSH    EAX                             ; DS
        MOV     EAX,[VCPI_V86_FRAME + 20]
        PUSH    EAX                             ; ES
        MOV     EAX,[VCPI_V86_FRAME + 16]
        PUSH    EAX                             ; SS
        MOV     EAX,[VCPI_V86_FRAME + 12]
        PUSH    EAX                             ; ESP
        MOV     EAX,00023002h                   ; VM=1, IF=0 (per VCPI 1.0 spec), IOPL=3
        PUSH    EAX                             ; EFLAGS
        MOV     EAX,[VCPI_V86_FRAME + 4]
        PUSH    EAX                             ; CS
        MOV     EAX,[VCPI_V86_FRAME + 0]
        PUSH    EAX                             ; EIP
        MOV     EBX,[VCPI_V86_REGS + 0]
        MOV     ECX,[VCPI_V86_REGS + 4]
        MOV     ESI,[VCPI_V86_REGS + 8]
        MOV     EDI,[VCPI_V86_REGS + 12]
        IRETD
