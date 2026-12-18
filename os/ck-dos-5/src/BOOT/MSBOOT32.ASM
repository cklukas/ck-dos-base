; Copyright (c) 2026 C. Klukas
; SPDX-License-Identifier: MIT
;
; MSBOOT32.ASM — Clean-room pure-8086 FAT32 Volume Boot Record (512 bytes)
;                for CK-DOS 5.0.
;
; Standard 90-byte FAT32 Extended BPB (00h..59h), EDD LBA (AH=42h) + CHS
; (AH=02h) fallback, full FAT32 root-directory cluster-chain scan skipping
; VFAT LFN entries to locate "IO      SYS" (copied to 0000:0500h), loads
; first IBMLOADSIZE (3) sectors of IO.SYS to 0070:0000h (following FAT32
; cluster chain if BPB_SecPerClus < 3), and jumps to 0070:0000h with:
;   CH=BPB_Media, DL=BS_DrvNum, AX:BX=32-bit DATA_START, DS:SI=IVT[1Eh].

ORIGIN          EQU     7C00h
BIOSEG          EQU     0070h
BIOOFF          EQU     0700h
DIROFF          EQU     0500h
DIRBUF          EQU     1000h
FATBUF          EQU     1200h
IBMLOADSIZE     EQU     3

SCR_SP          EQU     7BE0h
DATA_L          EQU     WORD PTR [BP-10h]
DATA_H          EQU     WORD PTR [BP-0Eh]
FAT0_L          EQU     WORD PTR [BP-0Ch]
FAT0_H          EQU     WORD PTR [BP-0Ah]
CURCL_L         EQU     WORD PTR [BP-08h]
CURCL_H         EQU     WORD PTR [BP-06h]
REM_SECS        EQU     BYTE PTR [BP-04h]

SEGBIOS         SEGMENT AT BIOSEG
BIOS_ENTRY      LABEL   FAR
SEGBIOS         ENDS

CODE            SEGMENT
                ASSUME  CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
                ORG     ORIGIN

$START:
                JMP     SHORT START
                NOP

; ---------------------------------------------------------------------------
; Standard 90-byte FAT32 BIOS Parameter Block (offsets 03h..59h)
; ---------------------------------------------------------------------------
BS_OEMName      DB      'CKDOS5.0'      ; +03h
BPB_BytsPerSec  DW      512             ; +0Bh
BPB_SecPerClus  DB      8               ; +0Dh
BPB_RsvdSecCnt  DW      32              ; +0Eh
BPB_NumFATs     DB      2               ; +10h
BPB_RootEntCnt  DW      0               ; +11h
BPB_TotSec16    DW      0               ; +13h
BPB_Media       DB      0F8h            ; +15h
BPB_FATSz16     DW      0               ; +16h
BPB_SecPerTrk   DW      63              ; +18h
BPB_NumHeads    DW      255             ; +1Ah
BPB_HiddSec_L   DW      0               ; +1Ch
BPB_HiddSec_H   DW      0               ; +1Eh
BPB_TotSec32_L  DW      0               ; +20h
BPB_TotSec32_H  DW      0               ; +22h
BPB_FATSz32_L   DW      0               ; +24h
BPB_FATSz32_H   DW      0               ; +26h
BPB_ExtFlags    DW      0               ; +28h
BPB_FSVer       DW      0               ; +2Ah
BPB_RootClus_L  DW      2               ; +2Ch
BPB_RootClus_H  DW      0               ; +2Eh
BPB_FSInfo      DW      1               ; +30h
BPB_BkBootSec   DW      6               ; +32h
BPB_Reserved    DB      12 DUP (0)      ; +34h
BS_DrvNum       DB      80h             ; +40h
BS_Reserved1    DB      0               ; +41h
BS_BootSig      DB      29h             ; +42h
BS_VolID        DD      0               ; +43h
BS_VolLab       DB      'NO NAME    '   ; +47h
BS_FilSysType   DB      'FAT32   '      ; +52h

; ---------------------------------------------------------------------------
; Offset 5Ah: Boot Code (pure 8086, BP = 7C00h)
; ---------------------------------------------------------------------------
START:
                CLI
                XOR     AX,AX
                MOV     SS,AX
                MOV     SP,SCR_SP
                MOV     BP,ORIGIN
                MOV     DS,AX
                MOV     ES,AX
                ASSUME  DS:CODE, ES:CODE, SS:CODE
                CLD
                STI

                MOV     [BP+40h],DL             ; BS_DrvNum

                ; FAT0 = HiddSec + RsvdSecCnt
                MOV     AX,[BP+1Ch]
                MOV     DX,[BP+1Eh]
                ADD     AX,[BP+0Eh]
                ADC     DX,0
                MOV     FAT0_L,AX
                MOV     FAT0_H,DX

                ; DATA_START = FAT0 + NumFATs * FATSz32
                XOR     CX,CX
                MOV     CL,[BP+10h]
ADD_FAT_LP:
                ADD     AX,[BP+24h]
                ADC     DX,[BP+26h]
                LOOP    ADD_FAT_LP
                MOV     DATA_L,AX
                MOV     DATA_H,DX

                ; Walk FAT32 root directory cluster chain to find "IO      SYS"
                MOV     AX,[BP+2Ch]
                MOV     DX,[BP+2Eh]
ROOT_CL_LP:
                CALL    CLUS_TO_LBA             ; DX:AX = LBA, CX = SecPerClus
ROOT_SEC_LP:
                MOV     BX,DIRBUF
                CALL    READSEC
                JC      BOOT_ERR
SCAN_ENT:
                CMP     BYTE PTR [BX],0
                JE      BOOT_ERR
                TEST    BYTE PTR [BX+11],18h    ; skip vol/LFN(0Fh)/subdir
                JNZ     NEXT_ENT
                PUSH    CX
                MOV     SI,OFFSET NAME_IO
                MOV     DI,BX
                MOV     CX,11
                REPE    CMPSB
                POP     CX
                JE      FOUND_IO
NEXT_ENT:
                ADD     BX,32
                CMP     BH,12h                  ; DIRBUF+512 = 1200h
                JB      SCAN_ENT

                INC     AX
                JNZ     RS_NOC
                INC     DX
RS_NOC:
                LOOP    ROOT_SEC_LP

                CALL    NEXT_FAT32
                JNC     ROOT_CL_LP

BOOT_ERR:
                MOV     SI,OFFSET ERR_MSG
ERR_LP:
                LODSB
                OR      AL,AL
                JZ      ERR_KEY
                MOV     AH,0Eh
                MOV     BL,7
                INT     10h
                JMP     SHORT ERR_LP
ERR_KEY:
                XOR     AH,AH
                INT     16h
                INT     19h

; ---------------------------------------------------------------------------
; Copy IO.SYS directory entry -> 0000:0500h, load first IBMLOADSIZE (3)
; sectors of IO.SYS to 0070:0000h (0000:0700h), and jump to MSLOAD.
; ---------------------------------------------------------------------------
FOUND_IO:
                MOV     SI,BX
                MOV     DI,DIROFF
                MOV     CX,16
                REP     MOVSW
                MOV     AX,[BX+1Ah]             ; IO.SYS dir_first
                MOV     DX,[BX+14h]             ; IO.SYS dir_first_hi
                MOV     REM_SECS,IBMLOADSIZE
                MOV     BX,BIOOFF

LOAD_IO_CL:
                CALL    CLUS_TO_LBA
LOAD_IO_SEC:
                CALL    READSEC
                JC      BOOT_ERR
                ADD     BH,2                    ; BX += 512
                DEC     REM_SECS
                JZ      JUMP_MSLOAD
                INC     AX
                JNZ     LI_NOC
                INC     DX
LI_NOC:
                LOOP    LOAD_IO_SEC

                CALL    NEXT_FAT32
                JNC     LOAD_IO_CL
                JMP     SHORT BOOT_ERR

JUMP_MSLOAD:
                MOV     CH,[BP+15h]             ; BPB_Media
                MOV     DL,[BP+40h]             ; BS_DrvNum
                MOV     BX,DATA_L
                MOV     AX,DATA_H
                MOV     SI,1Eh*4
                LDS     SI,DWORD PTR [SI]
                JMP     FAR PTR BIOS_ENTRY

; ---------------------------------------------------------------------------
; CLUS_TO_LBA: Mask DX:AX to 28b, save in CURCL, return DX:AX=LBA, CX=SecPerClus
; ---------------------------------------------------------------------------
CLUS_TO_LBA     PROC    NEAR
                AND     DH,0Fh
                MOV     CURCL_L,AX
                MOV     CURCL_H,DX
                SUB     AX,2
                SBB     DX,0
                XOR     CX,CX
                MOV     CL,[BP+0Dh]
                PUSH    CX
CTL_SH:
                SHR     CL,1
                JZ      CTL_ADD
                SHL     AX,1
                RCL     DX,1
                JMP     SHORT CTL_SH
CTL_ADD:
                POP     CX
                ADD     AX,DATA_L
                ADC     DX,DATA_H
                RET
CLUS_TO_LBA     ENDP

; ---------------------------------------------------------------------------
; NEXT_FAT32: Read next 28-bit FAT32 cluster for CURCL -> DX:AX (CF=1 on EOC/err)
; ---------------------------------------------------------------------------
NEXT_FAT32      PROC    NEAR
                PUSH    BX
                MOV     AX,CURCL_L
                MOV     DX,CURCL_H
                MOV     BX,AX
                AND     BX,7Fh
                SHL     BX,1
                SHL     BX,1
                SHL     AX,1
                RCL     DX,1
                MOV     AL,AH
                MOV     AH,DL
                MOV     DL,DH
                XOR     DH,DH
                ADD     AX,FAT0_L
                ADC     DX,FAT0_H
                PUSH    BX
                MOV     BX,FATBUF
                CALL    READSEC
                POP     BX
                JC      NF_RET
                MOV     AX,[BX+FATBUF]
                MOV     DX,[BX+FATBUF+2]
                AND     DH,0Fh
                CMP     DX,0FFFh
                JC      NF_OK
                CMP     AX,0FFF8h
                CMC                             ; CF=1 iff DX:AX >= 0FFFFFF8h (EOC)
                JMP     SHORT NF_RET
NF_OK:
                CLC
NF_RET:
                POP     BX
                RET
NEXT_FAT32      ENDP

; ---------------------------------------------------------------------------
; READSEC: Read 1 sector at LBA DX:AX into ES:BX (EDD AH=42h + CHS fallback)
; Preserves AX, BX, CX, DX, ES, DS. CF=1 on error.
; ---------------------------------------------------------------------------
READSEC         PROC    NEAR
                PUSH    AX
                PUSH    CX
                PUSH    DX
                XOR     SI,SI
                PUSH    SI
                PUSH    SI
                PUSH    DX
                PUSH    AX
                PUSH    ES
                PUSH    BX
                INC     SI
                PUSH    SI
                MOV     SI,10h
                PUSH    SI
                MOV     SI,SP
                MOV     AH,42h
                MOV     DL,[BP+40h]
                INT     13h
                POP     SI
                POP     SI
                POP     BX
                POP     ES
                POP     AX
                POP     DX
                POP     SI
                POP     SI
                JNC     RS_DONE
                CMP     DX,[BP+18h]
                JAE     RS_ERR                  ; beyond CHS reach
                DIV     WORD PTR [BP+18h]
                INC     DL
                MOV     CL,DL
                XOR     DX,DX
                DIV     WORD PTR [BP+1Ah]
                CMP     AH,3                    ; cylinder above 1023?
                JA      RS_ERR
                MOV     DH,DL
                MOV     CH,AL
                ROR     AH,1
                ROR     AH,1
                OR      CL,AH
                MOV     DL,[BP+40h]
                MOV     AX,0201h
                INT     13h
                JMP     SHORT RS_DONE
RS_ERR:
                STC
RS_DONE:
                POP     DX
                POP     CX
                POP     AX
                RET
READSEC         ENDP

NAME_IO         DB      'IO      SYS'
ERR_MSG         DB      'No OS',0

FREE32          EQU     (512 - 2) - ($ - $START)
IF FREE32 LT 0
                %OUT FATAL: MSBOOT32.BIN exceeds 510 bytes!
ENDIF
                ORG     ORIGIN + 510
                DB      55h, 0AAh

CODE            ENDS
                END
