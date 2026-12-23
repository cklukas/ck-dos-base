; Copyright (c) 2026 C. Klukas
; SPDX-License-Identifier: MIT
;
; MSBOOT32.ASM — Clean-room pure-8086 FAT32 Volume Boot Record (512 bytes)
;                for CK-DOS 5.0.
;
; Standard 90-byte FAT32 Extended BPB (00h..59h).  Reads by EDD (AH=42h)
; when AH=41h reports packet access for the drive, else by CHS (AH=02h)
; within its reach.  The FAT read is the active one BPB_ExtFlags names when
; mirroring is off, else FAT 0.  Scans the FAT32 root-directory cluster
; chain, skipping VFAT LFN, volume and directory entries, for "IO      SYS",
; stores its first cluster at 0000:0514h (high) and 0000:051Ah (low), where
; MSLOAD reads it, loads the first IBMLOADSIZE (3) sectors of IO.SYS to
; 0070:0000h (following the cluster chain if BPB_SecPerClus < 3), and jumps
; there with CH=BPB_Media, DL=BS_DrvNum, AX:BX=32-bit DATA_START,
; DS:SI=IVT[1Eh].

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
EDD_FLAG        EQU     BYTE PTR [BP-04h]   ; bit 0: EDD packet access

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

                ; EDD packet access: AH=41h answers BX=AA55h, CX bit 0
                MOV     AH,41h
                MOV     BX,55AAh
                INT     13h
                JC      NO_EDD
                CMP     BX,0AA55h
                JE      HAVE_EDD
NO_EDD:
                XOR     CX,CX
HAVE_EDD:
                MOV     EDD_FLAG,CL

                ; BL = the active FAT: ExtFlags bits 0-3 if bit 7 (no
                ; mirroring) is set, else FAT 0
                MOV     AL,[BP+28h]
                CBW
                AND     AL,AH
                AND     AL,0Fh
                XCHG    AX,BX

                ; FAT0 = HiddSec + RsvdSecCnt + active * FATSz32
                ; DATA_START = HiddSec + RsvdSecCnt + NumFATs * FATSz32
                MOV     AX,[BP+1Ch]
                MOV     DX,[BP+1Eh]
                ADD     AX,[BP+0Eh]
                ADC     DX,0
                XOR     CX,CX
                MOV     CL,[BP+10h]
ADD_FAT_LP:
                OR      BL,BL
                JS      FAT_PAST
                MOV     FAT0_L,AX
                MOV     FAT0_H,DX
FAT_PAST:
                DEC     BX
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
                CALL    READSEC                 ; DX:AX = the next sector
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
                LOOP    ROOT_SEC_LP

                CALL    NEXT_FAT32
                JC      ROOT_CL_LP
                JMP     SHORT BOOT_ERR

JUMP_MSLOAD:
                MOV     CH,[BP+15h]             ; BPB_Media
                MOV     DL,[BP+40h]             ; BS_DrvNum
                MOV     BX,DATA_L
                MOV     AX,DATA_H
                LDS     SI,DWORD PTR DS:[1Eh*4]
                JMP     FAR PTR BIOS_ENTRY

; ---------------------------------------------------------------------------
; Store IO.SYS's first cluster for MSLOAD, load the first IBMLOADSIZE (3)
; sectors of IO.SYS to 0070:0000h (0000:0700h), and jump to MSLOAD.
; ---------------------------------------------------------------------------
FOUND_IO:
                MOV     AX,[BX+1Ah]             ; IO.SYS dir_first
                MOV     DX,[BX+14h]             ; IO.SYS dir_first_hi
                MOV     DS:[DIROFF+1Ah],AX
                MOV     DS:[DIROFF+14h],DX
                MOV     BX,BIOOFF

LOAD_IO_CL:
                CALL    CLUS_TO_LBA
LOAD_IO_SEC:
                CALL    READSEC
                ADD     BH,2                    ; BX += 512
                CMP     BH,(BIOOFF + IBMLOADSIZE * 512) SHR 8
                JE      JUMP_MSLOAD
                LOOP    LOAD_IO_SEC

                CALL    NEXT_FAT32
                JC      LOAD_IO_CL
BOOT_ERR:
                MOV     SI,OFFSET ERR_MSG
                XOR     BX,BX                   ; page 0
ERR_LP:
                LODSB
                OR      AL,AL
                JZ      ERR_KEY
                MOV     AH,0Eh
                INT     10h
                JMP     SHORT ERR_LP
ERR_KEY:
                XOR     AH,AH
                INT     16h
                INT     19h

; ---------------------------------------------------------------------------
; READSEC: Read 1 sector at LBA DX:AX into ES:BX, by EDD (AH=42h) if
; EDD_FLAG says so, else by CHS (AH=02h), and advance DX:AX to the next
; sector.  Preserves BX, CX, ES, DS.  An error, or a sector CHS cannot
; reach, ends in BOOT_ERR.
; ---------------------------------------------------------------------------
READSEC         PROC    NEAR
                PUSH    CX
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
                TEST    EDD_FLAG,1
                JZ      RS_CHS
                MOV     AH,42h
                JMP     SHORT RS_INT
RS_CHS:
                CMP     DX,[BP+18h]
                JAE     BOOT_ERR                ; beyond CHS reach
                DIV     WORD PTR [BP+18h]
                MOV     CL,DL
                INC     CX                      ; CL = sector 1..63
                XOR     DX,DX
                DIV     WORD PTR [BP+1Ah]
                CMP     AH,4                    ; cylinder above 1023?
                JAE     BOOT_ERR
                MOV     DH,DL
                MOV     CH,AL
                ROR     AH,1
                ROR     AH,1
                OR      CL,AH
                MOV     AX,0201h
RS_INT:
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
                JC      BOOT_ERR
                INC     AX
                JNZ     RS_NOC
                INC     DX
RS_NOC:
                POP     CX
                RET
READSEC         ENDP

; ---------------------------------------------------------------------------
; CLUS_TO_LBA: Mask DX:AX to 28b, save in CURCL, return DX:AX=LBA, CX=SecPerClus
; ---------------------------------------------------------------------------
CLUS_TO_LBA     PROC    NEAR
                AND     DH,0Fh
                MOV     CURCL_L,AX
                MOV     CURCL_H,DX
                SUB     AX,2
                SBB     DX,0
                MOV     CL,[BP+0Dh]
                MOV     CH,CL
CTL_SH:
                SHR     CH,1
                JZ      CTL_ADD                 ; CH = 0, CX = SecPerClus
                SHL     AX,1
                RCL     DX,1
                JMP     SHORT CTL_SH
CTL_ADD:
                ADD     AX,DATA_L
                ADC     DX,DATA_H
                RET
CLUS_TO_LBA     ENDP

; ---------------------------------------------------------------------------
; NEXT_FAT32: The FAT32 entry of CURCL, masked to 28 bits -> DX:AX; CF=0 at
; the end of the chain (0FFFFFF8h and above).  CX and DI are lost.
; ---------------------------------------------------------------------------
NEXT_FAT32      PROC    NEAR
                PUSH    BX
                MOV     AX,CURCL_L
                MOV     DX,CURCL_H
                MOV     DI,AX
                AND     DI,7Fh
                SHL     DI,1
                SHL     DI,1                    ; DI = entry offset in sector
                MOV     CX,7
NF_SH:
                SHR     DX,1
                RCR     AX,1
                LOOP    NF_SH                   ; DX:AX = FAT sector index
                ADD     AX,FAT0_L
                ADC     DX,FAT0_H
                MOV     BX,FATBUF
                CALL    READSEC
                MOV     AX,[BX+DI]
                MOV     DX,[BX+DI+2]
                AND     DH,0Fh
                CMP     AX,0FFF8h
                MOV     CX,DX
                SBB     CX,0FFFh                ; CF=0 iff DX:AX >= 0FFFFFF8h
                POP     BX
                RET
NEXT_FAT32      ENDP

NAME_IO         DB      'IO      SYS'
ERR_MSG         DB      'No OS',0

FREE32          EQU     (512 - 2) - ($ - $START)
IF FREE32 LT 0
                .ERR                            ; boot code beyond 510 bytes
ENDIF
                ORG     ORIGIN + 510
                DB      55h, 0AAh

CODE            ENDS
                END
