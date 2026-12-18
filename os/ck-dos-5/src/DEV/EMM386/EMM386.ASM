; Copyright (c) 2026 C. Klukas
; SPDX-License-Identifier: MIT
;
; EMM386.ASM — Clean-room 80386 Expanded Memory (LIM EMS 4.0), Upper Memory
;              Block (XMS UMB), VCPI 1.0, Virtual DMA Services (VDS), and
;              Windows 3.x GEMMIS Manager for CK-DOS 5.0.
;
; Dual-mode .EXE:
;   - Loaded via CONFIG.SYS DEVICE=EMM386.EXE [RAM|NOEMS|FRAME=...|I=...|X=...]
;     (offset 0000h is the DOS character device header 'EMMXXXX0'/'EMMQXXX0').
;   - Run from the command prompt (EMM386 [/?]) to display status or help.

.386p

CODE    SEGMENT PARA PUBLIC USE16 'CODE'
        ASSUME  CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING

INCLUDE EMMDATA.INC

; ---------------------------------------------------------------------------
; Offset 0000h: DOS Character Device Header (DEV_NAME at exact offset 000Ah!)
; ---------------------------------------------------------------------------
DEV_NEXT        DD      -1
DEV_ATTR        DW      0C000h          ; Character device + IOCTL support (GEMMIS!)
DEV_STRAT       DW      OFFSET DEV_STRATEGY
DEV_INTR        DW      OFFSET DEV_INTERRUPT
DEV_NAME        DB      'EMMXXXX0'      ; Patched to 'EMMQXXX0' under NOEMS

; ---------------------------------------------------------------------------
; Resident State & Descriptor Pointers (kept small; tables live in locked EMB)
; ---------------------------------------------------------------------------
REQ_PTR         DD      0
OLD_INT2F_EMM   DD      0
OLD_INT4B       DD      0
XMS_ORIG_ENTRY  DD      0
OLD_XMS_NEXT    DD      0

CODE_SEG        DW      0
CODE_PHYS       DD      0
EMB_RAW_PHYS    DD      0
EMB_SIZE_KB     DW      0
EMB_SIZE_BYTES  DD      0
XMS_EMB_HDL     DW      0

POOL_PHYS_BASE  DD      0
POOL_PHYS_END   DD      0
PD_PHYS         DD      0
PT0_PHYS        DD      0
R0_STACK_PHYS   DD      0
TSS_PHYS        DD      0
GDT_PHYS        DD      0
IDT_PHYS        DD      0
EMSOWN_PHYS     DD      0
EMSLOG_PHYS     DD      0
EMSPHY_PHYS     DD      0
GEMMIS_PHYS     DD      0
DMABUF_PHYS     DD      0
POOL_FREE_BASE  DD      0

POOL_TOTAL_4K   DW      0
POOL_FREE_4K    DW      0
EMS_TOTAL_16K   DW      0
EMS_MAX_16K     DW      0
EMS_MAX_SLOTS   DW      0
EMS_FRAME_SEG   DW      0

INSTALLED_OK    DB      0
IN_V86_MODE     DB      0
WIN_SUSPENDED   DB      0
VIRT_A20        DB      1
A20_GLOB_FLAG   DB      1
A20_LOCAL_CNT   DW      0
VDS_BUF_BUSY    DB      0

OPT_UMB_EN      DB      0
OPT_NOEMS       DB      0
OPT_NOVCPI      DB      0
R0_HLT_VEC      DB      0FFh            ; waking IRQ vector during Ring-0 HLT

PM_GDTR         DB      6 DUP (0)
PM_IDTR         DB      6 DUP (0)
REAL_IDTR       DW      03FFh
                DD      0

; Saved real-mode context across V86 entry / real-mode exit
SAVE_RM_FLAGS   DW      0
SAVE_RM_CS      DW      0
SAVE_RM_IP      DW      0
SAVE_RM_SS      DW      0
SAVE_RM_SP      DW      0
SAVE_RM_DS      DW      0
SAVE_RM_ES      DW      0
SAVE_RM_FS      DW      0
SAVE_RM_GS      DW      0
SAVE_RM_AX      DW      0
SAVE_RM_BX      DW      0
SAVE_RM_CX      DW      0
SAVE_RM_DX      DW      0
SAVE_RM_SI      DW      0
SAVE_RM_DI      DW      0
SAVE_RM_BP      DW      0

; VCPI state
VCPI_PIC_MASTER DW      0008h
VCPI_PIC_SLAVE  DW      0070h
VCPI_CLI_CR3    DD      0
VCPI_CLI_GDTR   DB      6 DUP (0)
VCPI_CLI_IDTR   DB      6 DUP (0)
VCPI_CLI_LDTR   DW      0
VCPI_CLI_TR     DW      0
VCPI_CLI_EIP    DD      0
VCPI_CLI_CS     DW      0
VCPI_V86_REGS   DD      6 DUP (0)       ; client EBX ECX ESI EDI + its far return
VCPI_V86_FRAME  DD      9 DUP (0)       ; must follow VCPI_V86_REGS

; Windows 3.x Startup Info Structure (SIS v3.00) node for INT 2Fh AX=1605h
WIN_SIS_NODE    DW      0003h           ; SIS_Version = 3.00
WIN_SIS_NEXT    DD      0               ; SIS_Next_Dev_Ptr
                DD      0               ; SIS_Virt_Dev_File_Ptr
                DD      0               ; SIS_Reference_Data
                DD      0               ; SIS_Instance_Data_Ptr

; EMS 57h Move/Exchange scratch
M57_LEN         DD      0
M57_SRC_TYPE    DB      0
M57_SRC_HDL     DW      0
M57_SRC_OFF     DW      0
M57_SRC_SEG     DW      0
M57_DST_TYPE    DB      0
M57_DST_HDL     DW      0
M57_DST_OFF     DW      0
M57_DST_SEG     DW      0
M57_IS_EXCH     DB      0
EBP_TMP_PHYS    DD      0

; UMB table (16 entries x 6 bytes: state, pad, seg, paras)
UMB_LIST        DB      (MAX_UMB_BLOCKS * 6) DUP (0)

; EMS resident handle tables & save slots
EMS_CUR_MAP     DW      MAX_MAP_PAGES DUP (0FFFFh)
SAVE_HDL        DW      MAX_SAVE_SLOTS DUP (0FFFFh)
SAVE_MAP        DW      (MAX_SAVE_SLOTS * MAX_MAP_PAGES) DUP (0FFFFh)
EMS_HDL_ACTIVE  DB      MAX_EMS_HANDLES DUP (0)
EMS_HDL_PAGES   DW      MAX_EMS_HANDLES DUP (0)
EMS_HDL_NAME    DB      (MAX_EMS_HANDLES * 8) DUP (0)

; Shared 4 KB pool bitmap (8192 bits = 1024 bytes = up to 32 MB pool)
POOL_BITMAP     DB      (MAX_POOL_4K / 8) DUP (0)

; ---------------------------------------------------------------------------
; DOS Device Driver Strategy & Interrupt Routines
; ---------------------------------------------------------------------------
DEV_STRATEGY    PROC    FAR
        MOV     WORD PTR CS:[REQ_PTR],BX
        MOV     WORD PTR CS:[REQ_PTR+2],ES
        RET
DEV_STRATEGY    ENDP

DEV_INTERRUPT   PROC    FAR
        CMP     BYTE PTR CS:[INSTALLED_OK],0
        JE      DI_GO_INIT
        PUSH    ES
        PUSH    DI
        LES     DI,CS:[REQ_PTR]
        CMP     BYTE PTR ES:[DI+2],03h  ; IOCTL Input (Read) -> GEMMIS!
        JE      DI_DO_IOCTL
        CMP     BYTE PTR ES:[DI+2],07h  ; Input Status (ready)
        JE      DI_STATUS_OK
        MOV     WORD PTR ES:[DI+3],0100h ; Done
        POP     DI
        POP     ES
        RET
DI_DO_IOCTL:
        CALL    DEV_IOCTL_READ
        POP     DI
        POP     ES
        RET
DI_STATUS_OK:
        MOV     WORD PTR ES:[DI+3],0100h
        POP     DI
        POP     ES
        RET
DI_GO_INIT:
        CALL    DEV_INIT_MAIN
        RET
DEV_INTERRUPT   ENDP

; ---------------------------------------------------------------------------
; V86 Interrupt Stubs (chained into IVT[67h] and IVT[4Bh])
;   - Direct INT 67h hits fast path in EXC_GP; if a TSR hooked INT 67h and
;     chains here, this stub invokes HC_INT67_CHAIN cleanly!
; ---------------------------------------------------------------------------
INT67_V86_STUB  PROC    FAR
        ; Reached only when a V86 TSR hooked INT 67h and chained to us:
        ; preserve AX on stack? No, HC_INT67_CHAIN reads registers from V86 frame!
        ; Wait: HC_INT67_CHAIN needs original AL! So use a dedicated opcode
        ; or keep INT67_V86_STUB invoking HC_INT67_CHAIN via CS:IP check!
        ; Simpler: EXC_GP checks if faulting CS:IP == CODE:INT67_V86_STUB ->
        ; direct jump to PM_INT67_DISPATCH without clobbering AL!
        DB      0Fh, 0Bh                ; UD2 (trapped in EXC_GP!)
        IRET
INT67_V86_STUB  ENDP

INT4B_V86_STUB  PROC    FAR
        CMP     AH,81h
        JNE     I4B_CHAIN
INT4B_V86_TRAP:
        DB      0Fh, 0Bh                ; UD2 -> trapped in EXC_GP -> PM_VDS_DISPATCH
        RET     2                       ; RETF 2: preserve CF set/cleared by VDS!
I4B_CHAIN:
        JMP     DWORD PTR CS:[OLD_INT4B]
INT4B_V86_STUB  ENDP

; ---------------------------------------------------------------------------
; Resident Core Modules
; ---------------------------------------------------------------------------
INCLUDE MONITOR.INC
INCLUDE EMS40.INC
INCLUDE VCPI.INC
INCLUDE UMB_VDS.INC
INCLUDE GEMMIS.INC

        EVEN
RESIDENT_END    LABEL   BYTE

; ---------------------------------------------------------------------------
; Non-Resident Init & CLI Modules (discarded after DEVICE=EMM386.EXE init)
; ---------------------------------------------------------------------------
INCLUDE EMMINIT.INC
INCLUDE EMMCLI.INC

CODE    ENDS

STACK_SEG SEGMENT PARA STACK 'STACK'
        DW      256 DUP (0)
STACK_SEG ENDS

        END     CLI_MAIN
