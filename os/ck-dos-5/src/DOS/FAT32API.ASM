; Copyright (c) 2026 C. Klukas
; SPDX-License-Identifier: MIT
;
; FAT32API.ASM -- Clean-room pure-8086 FAT32 API & FSInfo engine for CK-DOS 5.0
;
; Implements:
;   FAT32_LOAD_FSINFO   - Read & validate FSInfo free-count / next-free hints
;   FAT32_NEED_FSINFO   - The same if the free count is unknown
;   FAT32_FLUSH_FSINFO  - Write updated free-count / next-free back to FSInfo
;   FAT32_CALC_FREE     - Fast O(1) FSInfo or direct FAT32 sector-scan free count
;   $FAT32_API          - INT 21h AX=7300h..7305h (FAT32 / DOS 7.1 compatible)
;   IOCTL_FAT32_KERNEL  - INT 21h AX=440Dh Cat 08h/48h (4Ah/6Ah/4Bh/6Bh/6Ch/71h)

TITLE   FAT32API - Clean-room FAT32 API and FSInfo helpers
NAME    FAT32API

.xlist
include dosseg.asm

CODE    SEGMENT BYTE PUBLIC 'CODE'
        ASSUME  SS:DOSGROUP,CS:DOSGROUP

.xcref
INCLUDE DOSSYM.INC
INCLUDE DEVSYM.INC
.cref
.list

        i_need  THISCDS,DWORD
        i_need  THISDPB,DWORD
        i_need  THISDRV,BYTE
        i_need  CurDrv,BYTE
        i_need  CURBUF,DWORD
        i_need  ALLOWED,BYTE
        i_need  HIGH_SECTOR,WORD
        i_need  EXTERR,WORD
        i_need  EXTERR_LOCUS,BYTE
        i_need  CURSC_DRIVE,BYTE
        i_need  OpenBuf,128
        i_need  NoSetDir,BYTE
        i_need  SATTRIB,BYTE
        i_need  FAT32_LOCK_FLAGS,BYTE
        i_need  FAT32_CLUS_HI,WORD
        i_need  CLUSPOS_REQ_HI,WORD
        i_need  FAT32_VAL_HI,WORD
        i_need  DIRSTART,WORD
        i_need  DIRSTART_HI,WORD
        i_need  CKLFN_PKT_OFF,WORD
        i_need  CKLFN_PKT_SEG,WORD

;==============================================================================
; FAT32_NEED_FSINFO
; Load FSInfo if the free count is unknown: before the FAT changes, or the
; count of the disk would miss the change.  Input and registers as below.
;==============================================================================
        procedure FAT32_NEED_FSINFO,NEAR
        DOSAssume CS,<DS>,"FAT32_Need_FSInfo"
        ASSUME  ES:NOTHING

        CMP     ES:[BP.dpb_free_cnt],-1
        JNE     fnf_ret
        CMP     ES:[BP.dpb_x_free_cnt_hi],-1
        JNE     fnf_ret
        invoke  FAT32_LOAD_FSINFO
fnf_ret:
        return
EndProc FAT32_NEED_FSINFO

;==============================================================================
; FAT32_LOAD_FSINFO
; Input:  ES:BP -> FAT32 DPB, DS = DOSGROUP
; Output: CF=0 if valid FSInfo loaded into DPB, CF=1 if absent/invalid.
; Preserves ES, BP, DS, BX, CX, DX.
;==============================================================================
        procedure FAT32_LOAD_FSINFO,NEAR
        DOSAssume CS,<DS>,"FAT32_Load_FSInfo"
        ASSUME  ES:NOTHING

        PUSH    AX
        PUSH    BX
        PUSH    CX
        PUSH    DX
        PUSH    SI
        PUSH    DI

        MOV     DX,ES:[BP.dpb_x_fsinfo]
        OR      DX,DX
        JZ      flf_fail_j
        CMP     DX,-1
        JE      flf_fail_j

        MOV     [HIGH_SECTOR],0
        MOV     [ALLOWED],allowed_RETRY + allowed_FAIL
        XOR     AL,AL
        invoke  GETBUFFR
        JNC     flf_got_buf
flf_fail_j:
        JMP     flf_fail
flf_got_buf:

        PUSH    DS
        LDS     SI,[CURBUF]
        ASSUME  DS:NOTHING
        ADD     SI,BUFINSIZ
        ; Verify LeadSig 41615252h ('RRaA') at +000h
        CMP     WORD PTR [SI+000h],5252h
        JNE     flf_bad_j
        CMP     WORD PTR [SI+002h],4161h
        JNE     flf_bad_j
        ; Verify StrucSig 61417272h ('rrAa') at +1E4h
        CMP     WORD PTR [SI+1E4h],7272h
        JNE     flf_bad_j
        CMP     WORD PTR [SI+1E6h],6141h
        JNE     flf_bad_j
        ; Verify TrailSig AA550000h at +1FCh
        CMP     WORD PTR [SI+1FCh],0000h
        JNE     flf_bad_j
        CMP     WORD PTR [SI+1FEh],0AA55h
        JE      flf_sig_ok
flf_bad_j:
        JMP     flf_bad
flf_sig_ok:

        ; Load Free_Count (+1E8h) if != FFFFFFFFh and <= dpb_x_max_clus - 1
        MOV     AX,[SI+1E8h]
        MOV     DX,[SI+1EAh]
        CMP     AX,-1
        JNE     flf_chk_free
        CMP     DX,-1
        JE      flf_load_nxt
flf_chk_free:
        MOV     BX,WORD PTR ES:[BP.dpb_x_max_clus]
        MOV     CX,WORD PTR ES:[BP.dpb_x_max_clus+2]
        SUB     BX,1
        SBB     CX,0
        CMP     DX,CX
        JA      flf_load_nxt
        JB      flf_store_free
        CMP     AX,BX
        JA      flf_load_nxt
flf_store_free:
        MOV     ES:[BP.dpb_free_cnt],AX
        MOV     ES:[BP.dpb_x_free_cnt_hi],DX

flf_load_nxt:
        ; Load Nxt_Free (+1ECh) if in [2 .. dpb_x_max_clus]
        MOV     AX,[SI+1ECh]
        MOV     DX,[SI+1EEh]
        AND     DH,0Fh
        OR      DX,DX
        JNZ     flf_chk_nxt
        CMP     AX,2
        JB      flf_ok
flf_chk_nxt:
        CMP     DX,WORD PTR ES:[BP.dpb_x_max_clus+2]
        JA      flf_ok
        JB      flf_store_nxt
        CMP     AX,WORD PTR ES:[BP.dpb_x_max_clus]
        JA      flf_ok
flf_store_nxt:
        MOV     WORD PTR ES:[BP.dpb_x_next_free],AX
        MOV     WORD PTR ES:[BP.dpb_x_next_free+2],DX
flf_ok:
        POP     DS
        CLC
        JMP     SHORT flf_ret
flf_bad:
        POP     DS
flf_fail:
        STC
flf_ret:
        POP     DI
        POP     SI
        POP     DX
        POP     CX
        POP     BX
        POP     AX
        return
EndProc FAT32_LOAD_FSINFO

;==============================================================================
; FAT32_FLUSH_FSINFO
; Input:  ES:BP -> FAT32 DPB, DS = DOSGROUP
; Output: CF=0 on success (or no FSInfo sector), CF=1 on I/O error.
; Preserves ES, BP, DS, BX, CX, DX.
;==============================================================================
        procedure FAT32_FLUSH_FSINFO,NEAR
        DOSAssume CS,<DS>,"FAT32_Flush_FSInfo"
        ASSUME  ES:NOTHING

        PUSH    AX
        PUSH    BX
        PUSH    CX
        PUSH    DX
        PUSH    SI
        PUSH    DI

        MOV     DX,ES:[BP.dpb_x_fsinfo]
        OR      DX,DX
        JZ      fff_ok
        CMP     DX,-1
        JE      fff_ok

        MOV     [HIGH_SECTOR],0
        MOV     [ALLOWED],allowed_RETRY + allowed_FAIL
        XOR     AL,AL
        invoke  GETBUFFR
        JC      fff_err

        PUSH    DS
        LDS     DI,[CURBUF]
        ASSUME  DS:NOTHING
        LEA     SI,[DI.BUFINSIZ]
        CMP     WORD PTR [SI+000h],5252h
        JNE     fff_pop_ok
        CMP     WORD PTR [SI+002h],4161h
        JNE     fff_pop_ok
        CMP     WORD PTR [SI+1E4h],7272h
        JNE     fff_pop_ok
        CMP     WORD PTR [SI+1E6h],6141h
        JNE     fff_pop_ok
        CMP     WORD PTR [SI+1FCh],0000h
        JNE     fff_pop_ok
        CMP     WORD PTR [SI+1FEh],0AA55h
        JNE     fff_pop_ok

        MOV     AX,ES:[BP.dpb_free_cnt]
        MOV     [SI+1E8h],AX
        MOV     AX,ES:[BP.dpb_x_free_cnt_hi]
        MOV     [SI+1EAh],AX
        MOV     AX,WORD PTR ES:[BP.dpb_x_next_free]
        MOV     [SI+1ECh],AX
        MOV     AX,WORD PTR ES:[BP.dpb_x_next_free+2]
        MOV     [SI+1EEh],AX

        TEST    [DI.buf_flags],buf_dirty
        JNZ     fff_pop_ok
        invoke  INC_DIRTY_COUNT
        OR      [DI.buf_flags],buf_dirty
fff_pop_ok:
        POP     DS
fff_ok:
        CLC
        JMP     SHORT fff_ret
fff_err:
        STC
fff_ret:
        POP     DI
        POP     SI
        POP     DX
        POP     CX
        POP     BX
        POP     AX
        return
EndProc FAT32_FLUSH_FSINFO

;==============================================================================
; FAT32_CALC_FREE
; Input:  ES:BP -> FAT32 DPB, DS = DOSGROUP
; Output: CF=0: DX:AX = 32-bit free cluster count (also cached in DPB)
;         CF=1: I/O error
; Preserves ES, BP, DS.
;==============================================================================
        procedure FAT32_CALC_FREE,NEAR
        DOSAssume CS,<DS>,"FAT32_Calc_Free"
        ASSUME  ES:NOTHING

        PUSH    BX
        PUSH    CX
        PUSH    SI
        PUSH    DI

        CALL    fcf_check_dpb
        JC      fcf_try_fsi
        JMP     fcf_done
fcf_try_fsi:
        CALL    FAT32_LOAD_FSINFO
        CALL    fcf_check_dpb
        JC      fcf_need_scan
        JMP     fcf_done
fcf_need_scan:

        ; Fast direct sector-by-sector FAT32 scan (128 entries/sector)
        ; Compute active FAT start sector in DX:AX
        MOV     AX,ES:[BP.dpb_first_FAT]
        XOR     DX,DX
        MOV     CX,ES:[BP.dpb_x_flags]
        TEST    CL,80h
        JZ      fcf_fat_base_ok
        AND     CX,0Fh
        JCXZ    fcf_fat_base_ok
fcf_add_fat:
        ADD     AX,WORD PTR ES:[BP.dpb_x_fat_size]
        ADC     DX,WORD PTR ES:[BP.dpb_x_fat_size+2]
        LOOP    fcf_add_fat
fcf_fat_base_ok:
        ; Stack frame for 32-bit counters (pure 8086):
        ;   [SP+10] = sec_hi, [SP+8] = sec_lo
        ;   [SP+6]  = rem_hi, [SP+4] = rem_lo  (dpb_x_max_clus - 1)
        ;   [SP+2]  = free_hi,[SP+0] = free_lo
        PUSH    DX                      ; sec_hi
        PUSH    AX                      ; sec_lo
        MOV     AX,WORD PTR ES:[BP.dpb_x_max_clus]
        MOV     DX,WORD PTR ES:[BP.dpb_x_max_clus+2]
        SUB     AX,1
        SBB     DX,0                    ; total clusters = max_clus - 1
        PUSH    DX                      ; rem_hi
        PUSH    AX                      ; rem_lo
        XOR     AX,AX
        PUSH    AX                      ; free_hi = 0
        PUSH    AX                      ; free_lo = 0

        MOV     BX,2                    ; first sector starts at entry 2 (skip 0,1)
fcf_sec_loop:
        ; Check if rem_hi:rem_lo == 0
        MOV     SI,SP
        MOV     AX,SS:[SI+4]
        OR      AX,SS:[SI+6]
        JNZ     fcf_read_sec
        JMP     fcf_scan_done
fcf_read_sec:
        ; Read FAT sector sec_hi:sec_lo via GETBUFFRB
        MOV     DX,SS:[SI+10]
        MOV     [HIGH_SECTOR],DX
        MOV     DX,SS:[SI+8]
        PUSH    BX                      ; save starting entry index (2 or 0)
        XOR     AL,AL
        MOV     SI,1
        invoke  GETBUFFRB
        POP     BX
        JNC     fcf_sec_ok
        JMP     fcf_scan_err
fcf_sec_ok:

        ; Advance sec_hi:sec_lo for next iteration
        MOV     SI,SP
        ADD     WORD PTR SS:[SI+8],1
        ADC     WORD PTR SS:[SI+10],0

        ; Compute entries to examine in this sector: min(128 - BX, rem)
        MOV     CX,128
        SUB     CX,BX
        CMP     WORD PTR SS:[SI+6],0
        JNZ     fcf_cnt_ok
        CMP     WORD PTR SS:[SI+4],CX
        JAE     fcf_cnt_ok
        MOV     CX,WORD PTR SS:[SI+4]
fcf_cnt_ok:
        SUB     WORD PTR SS:[SI+4],CX
        SBB     WORD PTR SS:[SI+6],0

        ; Scan CX 4-byte FAT32 entries directly in CURBUF
        PUSH    DS
        LDS     DI,[CURBUF]
        ASSUME  DS:NOTHING
        ADD     DI,BUFINSIZ
        SHL     BX,1
        SHL     BX,1
        ADD     DI,BX
        XOR     BX,BX                   ; local free count in this sector (<= 128)
fcf_ent_loop:
        MOV     AX,[DI+2]
        AND     AH,0Fh
        OR      AX,[DI]
        JNZ     fcf_ent_used
        INC     BX
fcf_ent_used:
        ADD     DI,4
        LOOP    fcf_ent_loop
        POP     DS
        DOSAssume CS,<DS>,"FAT32_Calc_Free_Loop"

        MOV     SI,SP
        ADD     SS:[SI+0],BX
        ADC     WORD PTR SS:[SI+2],0
        XOR     BX,BX                   ; subsequent sectors start at entry 0
        JMP     fcf_sec_loop

fcf_scan_done:
        POP     AX                      ; free_lo
        POP     DX                      ; free_hi
        ADD     SP,8                    ; discard rem, sec
        MOV     ES:[BP.dpb_free_cnt],AX
        MOV     ES:[BP.dpb_x_free_cnt_hi],DX
        CALL    FAT32_FLUSH_FSINFO
        CLC
        JMP     SHORT fcf_done

fcf_scan_err:
        ADD     SP,12
        STC
fcf_done:
        POP     DI
        POP     SI
        POP     CX
        POP     BX
        return

; Helper: check if DPB free count is already valid (CF=0 => DX:AX = free count)
fcf_check_dpb:
        MOV     AX,ES:[BP.dpb_free_cnt]
        MOV     DX,ES:[BP.dpb_x_free_cnt_hi]
        CMP     AX,-1
        JNE     fcfc_range
        CMP     DX,-1
        JE      fcfc_invalid
fcfc_range:
        MOV     BX,WORD PTR ES:[BP.dpb_x_max_clus]
        MOV     CX,WORD PTR ES:[BP.dpb_x_max_clus+2]
        SUB     BX,1
        SBB     CX,0
        CMP     DX,CX
        JA      fcfc_invalid
        JB      fcfc_ok
        CMP     AX,BX
        JA      fcfc_invalid
fcfc_ok:
        CLC
        return
fcfc_invalid:
        STC
        return
EndProc FAT32_CALC_FREE

;==============================================================================
; $FAT32_API -- INT 21h AH=73h dispatcher (AL=00h, 02h, 03h, 04h, 05h)
;==============================================================================
        procedure $FAT32_API,NEAR
        ASSUME  CS:DOSGROUP,DS:NOTHING,ES:NOTHING,SS:DOSGROUP

        CMP     AL,00h
        JE      f73_lock_flag
        CMP     AL,02h
        JNE     f73_chk03
        JMP     f73_get_extdpb
f73_chk03:
        CMP     AL,03h
        JNE     f73_chk04
        JMP     f73_get_extfree
f73_chk04:
        CMP     AL,04h
        JNE     f73_chk05
        JMP     f73_set_dpb_fmt
f73_chk05:
        CMP     AL,05h
        JNE     f73_inv_func
        JMP     f73_ext_abs_rw
f73_inv_func:
        error   error_invalid_function

;------------------------------------------------------------------------------
; AX=7300h: Get/Set Drive Lock Flag
; Input: DL = 1-based drive (0=default), CL = 0 (get) or 1 (set), CH = flags
;------------------------------------------------------------------------------
f73_lock_flag:
        Context DS
        MOV     AL,DL
        OR      AL,AL
        JNZ     f7300_have_drv
        MOV     AL,[CurDrv]
        INC     AL
f7300_have_drv:
        DEC     AL                      ; 0-based drive
        CMP     AL,26
        JAE     f73_inv_drv
        XOR     BH,BH
        MOV     BL,AL
        CMP     CL,0
        JE      f7300_get
        CMP     CL,1
        JNE     f73_inv_func
        MOV     [FAT32_LOCK_FLAGS+BX],CH
        XOR     AX,AX
        transfer Sys_Ret_OK
f7300_get:
        XOR     AH,AH
        MOV     AL,[FAT32_LOCK_FLAGS+BX]
        transfer Sys_Ret_OK

f73_inv_drv:
        error   error_invalid_drive

;------------------------------------------------------------------------------
; AX=7302h: Get Extended DPB
; Input: DL = 1-based drive (0=default), ES:DI = user buf, CX >= 3Fh (63B),
;        SI = optional magic F1A6h (include real driver_addr/next_dpb)
;------------------------------------------------------------------------------
f73_get_extdpb:
        Context DS
        CMP     CX,DPBSIZ + 2           ; require >= 3Fh (63) bytes
        JB      f73_inv_data
        MOV     AL,DL
        invoke  GETTHISDRV
        JC      f73_inv_drv
        LES     DI,[THISCDS]
        TEST    ES:[DI.curdir_flags],curdir_isnet
        JNZ     f73_inv_drv
        EnterCrit critDisk
        invoke  FATREAD_CDS
        JC      f7302_err
        LES     BP,[THISDPB]            ; ES:BP -> DPB
        ; Copy 003Dh + 61-byte DPB into User_ES:User_DI
        PUSH    ES
        PUSH    BP
        invoke  get_user_stack          ; DS:SI -> user_regs
        ASSUME  DS:NOTHING
        MOV     DI,[SI.user_DI]
        MOV     ES,[SI.user_ES]
        MOV     DX,[SI.user_SI]         ; DX = user SI magic
        POP     SI                      ; SI = DPB offset
        POP     DS                      ; DS = DPB segment
        MOV     AX,DPBSIZ               ; 003Dh (61)
        STOSW
        PUSH    DI                      ; save start of DPB copy in user buf
        MOV     CX,DPBSIZ
        REP     MOVSB
        POP     DI
        CMP     DX,0F1A6h               ; SI == F1A6h exposes internal pointers
        JE      f7302_ok
        XOR     AX,AX
        MOV     WORD PTR ES:[DI.dpb_driver_addr],AX
        MOV     WORD PTR ES:[DI.dpb_driver_addr+2],AX
        MOV     WORD PTR ES:[DI.dpb_next_dpb],AX
        MOV     WORD PTR ES:[DI.dpb_next_dpb+2],AX
f7302_ok:
        Context DS
        LeaveCrit critDisk
        XOR     AX,AX
        transfer Sys_Ret_OK
f7302_err:
        LeaveCrit critDisk
        error   error_invalid_drive

f73_inv_data:
        error   error_bad_length

;------------------------------------------------------------------------------
; AX=7303h: Get Extended Free Space (FAT12 / FAT16 / FAT32)
; Input: DS:DX -> ASCIZ root path (e.g. "C:\"), ES:DI -> 44-byte struct, CX >= 2Ch
;------------------------------------------------------------------------------
f73_get_extfree:
        ; Check CX >= 2Ch (44 bytes) and Level (ES:[DI+2]) == 0
        CMP     CX,2Ch
        JB      f7303_inv_data
        CMP     WORD PTR ES:[DI+2],0
        JNE     f7303_inv_func

        ; Extract drive letter from caller DS:DX (0 = default, 1=A, 2=B...)
        MOV     SI,DX
        XOR     AL,AL
        CMP     BYTE PTR [SI],0
        JZ      f7303_have_drv
        CMP     BYTE PTR [SI+1],':'
        JNE     f7303_have_drv
        MOV     AL,[SI]
        AND     AL,0DFh                 ; toupper
        SUB     AL,'A'-1
        CMP     AL,1
        JB      f7303_inv_drv
        CMP     AL,26
        JA      f7303_inv_drv
f7303_have_drv:
        Context DS
        invoke  GETTHISDRV
        JC      f7303_inv_drv
        LES     DI,[THISCDS]
        TEST    ES:[DI.curdir_flags],curdir_isnet
        JZ      f7303_local
f7303_inv_drv:
        JMP     f73_inv_drv
f7303_inv_data:
        JMP     f73_inv_data
f7303_inv_func:
        JMP     f73_inv_func
f7303_local:

        EnterCrit critDisk
        invoke  FATREAD_CDS
        JC      f7303_io_err_j
        LES     BP,[THISDPB]            ; ES:BP -> DPB

        ; Compute 32-bit free clusters -> DX:AX
        CMP     ES:[BP.dpb_FAT_size],0
        JZ      f7303_fat32_free
        ; FAT12/16: use dpb_free_cnt if valid, else invoke DISK_INFO
        MOV     AX,ES:[BP.dpb_free_cnt]
        CMP     AX,-1
        JNE     f7303_fat16_ok
        LeaveCrit critDisk
        invoke  DISK_INFO               ; DX = free clusters
        JNC     f7303_di_ok
        JMP     f7303_disk_err
f7303_io_err_j:
        JMP     f7303_io_err
f7303_di_ok:
        EnterCrit critDisk
        LES     BP,[THISDPB]
        MOV     AX,DX
f7303_fat16_ok:
        XOR     DX,DX
        JMP     SHORT f7303_got_free
f7303_fat32_free:
        CALL    FAT32_CALC_FREE         ; DX:AX = 32-bit free clusters
        JC      f7303_io_err_j

f7303_got_free:
        ; Push free_hi, free_lo, total_hi, total_lo, spc, bps, shift
        PUSH    DX                      ; free_hi
        PUSH    AX                      ; free_lo
        MOV     AX,WORD PTR ES:[BP.dpb_x_max_clus]
        MOV     DX,WORD PTR ES:[BP.dpb_x_max_clus+2]
        SUB     AX,1
        SBB     DX,0                    ; total clusters = max_clus - 1
        PUSH    DX                      ; total_hi
        PUSH    AX                      ; total_lo
        XOR     AH,AH
        MOV     AL,ES:[BP.dpb_cluster_mask]
        INC     AX                      ; AX = SectorsPerCluster
        MOV     BX,ES:[BP.dpb_sector_size]
        MOV     CL,ES:[BP.dpb_cluster_shift]
        PUSH    AX                      ; spc
        PUSH    BX                      ; bps
        PUSH    CX                      ; shift

        ; Fill user ExtGetDskFreSpcStruc at User_ES:User_DI
        PUSH    DS
        invoke  get_user_stack
        ASSUME  DS:NOTHING
        MOV     DI,[SI.user_DI]
        MOV     ES,[SI.user_ES]
        POP     DS
        DOSAssume CS,<DS>,"FAT32_7303_Fill"

        POP     CX                      ; CL = cluster_shift
        POP     BX                      ; BX = BytesPerSector
        POP     AX                      ; AX = SectorsPerCluster
        POP     SI                      ; total_lo
        POP     DX                      ; total_hi

        ; +00h StructSize = 2Ch, +02h Level = 0
        MOV     WORD PTR ES:[DI+00h],2Ch
        MOV     WORD PTR ES:[DI+02h],0
        ; +04h SectorsPerCluster (DD)
        MOV     WORD PTR ES:[DI+04h],AX
        MOV     WORD PTR ES:[DI+06h],0
        ; +08h BytesPerSector (DD)
        MOV     WORD PTR ES:[DI+08h],BX
        MOV     WORD PTR ES:[DI+0Ah],0
        ; +10h TotalClusters (DD), +20h TotalAllocationUnits (DD)
        MOV     WORD PTR ES:[DI+10h],SI
        MOV     WORD PTR ES:[DI+12h],DX
        MOV     WORD PTR ES:[DI+20h],SI
        MOV     WORD PTR ES:[DI+22h],DX
        ; +18h TotalPhysSectors = TotalClusters << shift
        PUSH    CX
        OR      CL,CL
        JZ      f7303_tot_sh_done
f7303_tot_sh:
        SHL     SI,1
        RCL     DX,1
        DEC     CL
        JNZ     f7303_tot_sh
f7303_tot_sh_done:
        MOV     WORD PTR ES:[DI+18h],SI
        MOV     WORD PTR ES:[DI+1Ah],DX
        POP     CX

        ; Pop free_lo, free_hi
        POP     SI                      ; free_lo
        POP     DX                      ; free_hi
        ; +0Ch AvailableClusters (DD), +1Ch AvailableAllocationUnits (DD)
        MOV     WORD PTR ES:[DI+0Ch],SI
        MOV     WORD PTR ES:[DI+0Eh],DX
        MOV     WORD PTR ES:[DI+1Ch],SI
        MOV     WORD PTR ES:[DI+1Eh],DX
        ; +14h AvailablePhysSectors = AvailableClusters << shift
        OR      CL,CL
        JZ      f7303_fre_sh_done
f7303_fre_sh:
        SHL     SI,1
        RCL     DX,1
        DEC     CL
        JNZ     f7303_fre_sh
f7303_fre_sh_done:
        MOV     WORD PTR ES:[DI+14h],SI
        MOV     WORD PTR ES:[DI+16h],DX
        ; +24h..2Bh Reserved (8 bytes = 0)
        XOR     AX,AX
        MOV     WORD PTR ES:[DI+24h],AX
        MOV     WORD PTR ES:[DI+26h],AX
        MOV     WORD PTR ES:[DI+28h],AX
        MOV     WORD PTR ES:[DI+2Ah],AX

        LeaveCrit critDisk
        XOR     AX,AX
        transfer Sys_Ret_OK

f7303_io_err:
        LeaveCrit critDisk
f7303_disk_err:
        error   error_invalid_drive

;------------------------------------------------------------------------------
; AX=7304h: Set DPB For Formatting
; Input: DL = 1-based drive (0=default), ES:DI = SetDPB struct, CX >= 18h
;   +00h Size (DW >= 18h), +02h Level (DW == 0), +04h Func (DD: 0..4)
;   0: +08h free cluster count, +0Ch next free cluster, stored as given
;      (FFFFFFFFh = unknown) and written through to FSInfo
;   1: rebuild the DPB from the BPB at +0Ch (DWORD far pointer)
;   2: force media change
;   3: +08h new BPB_ExtFlags (active FAT/mirroring, FFFFFFFFh = get only),
;      +0Ch returns the previous value
;   4: +08h new root cluster (FFFFFFFFh = get only), +0Ch returns the
;      previous value
; The function numbers and layouts are those of Windows 95 / MS-DOS 7.1.
;------------------------------------------------------------------------------
f73_set_dpb_fmt:
        CMP     CX,18h
        JB      f7304_inv_data
        CMP     WORD PTR ES:[DI+2],0
        JNE     f7304_inv_func
        Context DS
        MOV     AL,DL
        invoke  GETTHISDRV
        JC      f7304_inv_drv
        LES     DI,[THISCDS]
        TEST    ES:[DI.curdir_flags],curdir_isnet
        JNZ     f7304_inv_drv

        EnterCrit critDisk
        invoke  FATREAD_CDS
        JNC     f7304_cds_ok
        JMP     f7304_io_err
f7304_cds_ok:
        LES     BP,[THISDPB]            ; ES:BP -> DPB

        ; Read user struct pointer into DS:SI temporarily
        PUSH    DS
        invoke  get_user_stack
        ASSUME  DS:NOTHING
        MOV     BX,[SI.user_DI]
        MOV     DS,[SI.user_ES]         ; DS:BX -> user SetDPB struct
        MOV     AX,[BX+04h]             ; Func low word
        CMP     WORD PTR [BX+06h],0
        JNE     f7304_bad_func_pop
        CMP     AX,4
        JA      f7304_bad_func_pop
        SHL     AX,1
        XCHG    AX,SI
        JMP     WORD PTR CS:f7304_tab[SI]
f7304_tab       LABEL   WORD
        short_addr f7304_fn0
        short_addr f7304_fn1
        short_addr f7304_fn2
        short_addr f7304_fn3
        short_addr f7304_fn4
f7304_bad_func_pop:
        POP     DS
        LeaveCrit critDisk
f7304_inv_func:
        error   error_invalid_function
f7304_inv_data:
        error   error_bad_length
f7304_inv_drv:
        error   error_invalid_drive

f7304_fn1:
        LDS     SI,DWORD PTR [BX+0Ch]   ; far pointer to the BPB
        ASSUME  DS:NOTHING
        invoke  $SETDPB
        MOV     ES:[BP.dpb_first_access],0
        POP     DS
        DOSAssume CS,<DS>,"FAT32_7304_1"
        JMP     f7304_ok

f7304_fn0:
        MOV     AX,[BX+08h]             ; free count, stored as given:
        MOV     ES:[BP.dpb_free_cnt],AX ; 0 = disk full, FFFFFFFFh = unknown
        MOV     AX,[BX+0Ah]
        MOV     ES:[BP.dpb_x_free_cnt_hi],AX
        MOV     AX,[BX+0Ch]             ; next free (FFFFFFFFh = unknown)
        MOV     WORD PTR ES:[BP.dpb_x_next_free],AX
        MOV     AX,[BX+0Eh]
        MOV     WORD PTR ES:[BP.dpb_x_next_free+2],AX
        POP     DS
        DOSAssume CS,<DS>,"FAT32_7304_0"
        CALL    FAT32_FLUSH_FSINFO
        JMP     SHORT f7304_ok

f7304_fn3:
        LEA     DI,[BP.dpb_x_flags]     ; active FAT and mirroring (WORD)
        XOR     CX,CX
        JMP     SHORT f7304_getset
f7304_fn4:
        LEA     DI,[BP.dpb_x_root_clus] ; root directory cluster (DWORD)
        MOV     CX,1
f7304_getset:                           ; CX = 0: WORD field, else DWORD
        MOV     AX,ES:[DI]              ; +0Ch returns the previous value
        MOV     [BX+0Ch],AX
        XOR     AX,AX
        JCXZ    f7304_gs_hi
        MOV     AX,ES:[DI+2]
f7304_gs_hi:
        MOV     [BX+0Eh],AX
        MOV     AX,[BX+08h]
        MOV     DX,[BX+0Ah]
        MOV     SI,AX
        AND     SI,DX
        INC     SI
        JZ      f7304_gs_done           ; FFFFFFFFh: get only
        MOV     ES:[DI],AX
        JCXZ    f7304_gs_done
        MOV     ES:[DI+2],DX
f7304_gs_done:
        POP     DS
        JMP     SHORT f7304_ok

f7304_fn2:
        POP     DS
        MOV     ES:[BP.dpb_first_access],-1
        MOV     ES:[BP.dpb_free_cnt],-1
        MOV     ES:[BP.dpb_x_free_cnt_hi],-1
        MOV     AL,ES:[BP.dpb_drive]
        invoke  FLUSHBUF
        JMP     SHORT f7304_ok

f7304_ok:
        LeaveCrit critDisk
        XOR     AX,AX
        transfer Sys_Ret_OK

f7304_io_err:
        LeaveCrit critDisk
        error   error_invalid_drive

;------------------------------------------------------------------------------
; AX=7305h: Extended Absolute Disk Read/Write (FAT12 / FAT16 / FAT32)
; Input: DL = 1-based drive (no default drive), DS:BX -> 10-byte DISKIO
;        packet, CX = FFFFh, SI = flags (bit 0: 0=read, 1=write)
;------------------------------------------------------------------------------
f73_ext_abs_rw:
        CMP     CX,0FFFFh
        JE      f7305_cx_ok
        JMP     f7305_inv_func
f7305_cx_ok:
        OR      DL,DL
        JNZ     f7305_have_drv
        JMP     f73_inv_drv
f7305_have_drv:
        ; Extract 10-byte DISKIO packet from caller DS:BX before switching DS
        PUSH    WORD PTR [BX+08h]       ; Buffer segment
        PUSH    WORD PTR [BX+06h]       ; Buffer offset
        PUSH    WORD PTR [BX+04h]       ; Sector count
        PUSH    WORD PTR [BX+02h]       ; StartSector high
        PUSH    WORD PTR [BX+00h]       ; StartSector low
        PUSH    SI                      ; Flags (bit 0 = write)

        Context DS
        MOV     AL,DL
        invoke  GETTHISDRV
        JC      f7305_bad_drv_j
        LES     DI,[THISCDS]
        TEST    ES:[DI.curdir_flags],curdir_isnet
        JZ      f7305_local
f7305_bad_drv_j:
        JMP     f7305_bad_drv
f7305_local:
        EnterCrit critDisk
        invoke  FATREAD_CDS
        JNC     f7305_cds_ok
        JMP     f7305_crit_err
f7305_cds_ok:
        LES     BP,[THISDPB]            ; ES:BP -> DPB

        POP     SI                      ; SI = flags
        TEST    SI,1                    ; write?
        JZ      f7305_do_rw
        ; Flush buffers and invalidate cached free count on direct sector write;
        ; FASTOPEN forgets the drive, as in ABSDWRT
        invoke  Fastxxx_Purge
        MOV     AL,ES:[BP.dpb_drive]
        PUSH    SI
        invoke  FLUSHBUF
        POP     SI
        MOV     ES:[BP.dpb_free_cnt],-1
        MOV     ES:[BP.dpb_x_free_cnt_hi],-1
        MOV     [CURSC_DRIVE],-1
f7305_do_rw:
        POP     DX                      ; StartSector low
        POP     [HIGH_SECTOR]           ; StartSector high
        POP     CX                      ; Sector count
        POP     BX                      ; Buffer offset
        POP     DS                      ; Buffer segment
        ASSUME  DS:NOTHING
        TEST    SI,1
        JNZ     f7305_write
        invoke  DSKREAD
        JMP     SHORT f7305_done
f7305_write:
        invoke  DSKWRITE
f7305_done:
        PUSHF                           ; save ZF from DSKREAD/DSKWRITE
        Context DS
        LeaveCrit critDisk
        POPF
        JNZ     f7305_rw_err
        XOR     AX,AX
        transfer Sys_Ret_OK

f7305_rw_err:
        AND     AX,STECODE
        MOV     DI,AX
        invoke  SET_I24_EXTENDED_ERROR
        MOV     AX,[EXTERR]
        transfer Sys_Ret_Err

f7305_crit_err:
        LeaveCrit critDisk
f7305_bad_drv:
        ADD     SP,12
        error   error_invalid_drive
f7305_inv_func:
        error   error_invalid_function
EndProc $FAT32_API

;==============================================================================
; IOCTL_FAT32_KERNEL -- INT 21h AX=440Dh Cat 08h/48h kernel-handled minors:
;   CL=4Ah/4Bh Lock Logical/Physical Vol, 6Ah/6Bh Unlock, 6Ch Get Lock Flag,
;   CL=71h Get First Cluster (DS:DX -> ASCIZ path, returns DX:AX = cluster32)
; Entry from IOCTL.ASM: DS = DOSGROUP, BL = drive (0=def, 1=A..), BH = lock lvl,
;                       CH = 08h/48h, CL = minor, SI:DX = user DS:DX
;==============================================================================
        procedure IOCTL_FAT32_KERNEL,NEAR
        DOSAssume CS,<DS>,"IOCTL_FAT32_Kernel"
        ASSUME  ES:NOTHING

        CMP     CL,71h
        JE      ik_get_first_clus

        ; Resolve 0-based drive index from BL (0=default, 1=A..)
        MOV     AL,BL
        OR      AL,AL
        JNZ     ik_drv_nz
        MOV     AL,[CurDrv]
        INC     AL
ik_drv_nz:
        DEC     AL
        CMP     AL,26
        JAE     ik_inv_drv
        XOR     AH,AH
        MOV     DI,AX                   ; DI = 0-based drive index

        CMP     CL,4Ah                  ; Lock Logical Volume
        JE      ik_lock
        CMP     CL,4Bh                  ; Lock Physical Volume
        JE      ik_lock
        CMP     CL,6Ah                  ; Unlock Logical Volume
        JE      ik_unlock
        CMP     CL,6Bh                  ; Unlock Physical Volume
        JE      ik_unlock
        CMP     CL,6Ch                  ; Get Lock Flag State
        JE      ik_get_lock
        error   error_invalid_function

ik_lock:
        PUSH    DI
        PUSH    BX
        PUSH    DX
        MOV     AX,DI
        EnterCrit critDisk
        invoke  FLUSHBUF
        LeaveCrit critDisk
        POP     DX
        POP     BX
        POP     DI
        MOV     [FAT32_LOCK_FLAGS+DI],DL
ik_unlock:
        XOR     AX,AX
        transfer Sys_Ret_OK

ik_get_lock:
        XOR     AH,AH
        MOV     AL,[FAT32_LOCK_FLAGS+DI]
        transfer Sys_Ret_OK

ik_inv_drv:
        error   error_invalid_drive

; CL=71h: Get First Cluster of file/dir named at User_DS:User_DX -> DX:AX
ik_get_first_clus:
        MOV     DS,SI                   ; DS:DX = user ASCIZ path
        ASSUME  DS:NOTHING
        MOV     SI,DX
        Context ES
        MOV     DI,OFFSET DOSGROUP:OpenBuf
        invoke  TransPathSet
        JC      ik_path_err
        Context DS
        EnterCrit critDisk
        MOV     [NoSetDir],1
        MOV     [SATTRIB],attr_all
        invoke  GetPath
        JC      ik_not_found
        OR      AH,AH
        JS      ik_not_found            ; character device has no cluster
        CMP     WORD PTR [CURBUF],-1
        JNE     ik_from_ent
        ; Root directory itself
        LES     BP,[THISDPB]
        XOR     AX,AX
        XOR     DX,DX
        CMP     ES:[BP.dpb_FAT_size],0
        JNZ     ik_got_clus
        MOV     AX,WORD PTR ES:[BP.dpb_x_root_clus]
        MOV     DX,WORD PTR ES:[BP.dpb_x_root_clus+2]
        JMP     SHORT ik_got_clus
ik_from_ent:
        LES     BP,[THISDPB]
        PUSH    DS
        MOV     DS,WORD PTR [CURBUF+2]
        ASSUME  DS:NOTHING
        MOV     AX,[BX.dir_first]
        XOR     DX,DX
        CMP     ES:[BP.dpb_FAT_size],0
        JNZ     ik_ent_pop
        MOV     DX,[BX.dir_first_hi]
        AND     DH,0Fh
ik_ent_pop:
        POP     DS
        DOSAssume CS,<DS>,"IOCTL_71h_Pop"
ik_got_clus:
        LeaveCrit critDisk
        PUSH    AX
        invoke  get_user_stack
        ASSUME  DS:NOTHING
        MOV     [SI.user_DX],DX
        POP     AX
        transfer Sys_Ret_OK

ik_not_found:
        LeaveCrit critDisk
ik_path_err:
        error   error_file_not_found
EndProc IOCTL_FAT32_KERNEL

;==============================================================================
; VFAT_CLEANUP_ORPHAN_LFN
; Clean-room 8.3 orphan-LFN cleanup invoked right before DELETE, RENAME, or
; RMDIR overwrites/deletes an 8.3 directory entry, as the Windows 95 kernel
; does.  The checksum match keeps it from touching entries of another name.
;
; Input:  DS:BX -> 8.3 directory entry (not yet overwritten with 0E5h)
;         DS:DI -> [CURBUF] header (sector data at DI + BUFINSIZ)
;         ES:BP -> [THISDPB]
;         SS    =  DOSGROUP
;         [DIRSTART],[DIRSTART_HI] = first cluster of the entry's directory
; Output: Matching preceding VFAT 0x0F entries marked 0E5h and buffers marked
;         dirty.  Stepping back to the previous sector can move the entry's
;         sector to another buffer, so DS:DI and DS:BX return pointing at
;         [CURBUF] and the entry there; the caller marks that buffer dirty
;         after the call.  Preserves AX, CX, DX, SI, ES, BP.
;==============================================================================
        procedure VFAT_CLEANUP_ORPHAN_LFN,NEAR
        ASSUME  DS:NOTHING, ES:NOTHING, SS:DOSGROUP

        CMP     BYTE PTR DS:[BX.dir_attr],0Fh
        JNE     vcol_not_lfn
        return
vcol_not_lfn:
        PUSH    AX
        PUSH    BX
        PUSH    CX
        PUSH    DX
        PUSH    SI
        PUSH    DI
        PUSH    DS
        PUSH    ES
        PUSH    BP

        ; Compute VFAT 8.3 checksum of 11-byte name at DS:BX -> AL
        XOR     AL,AL
        MOV     CX,11
        MOV     SI,BX
vcol_ck:
        ROR     AL,1
        ADD     AL,BYTE PTR DS:[SI]
        INC     SI
        LOOP    vcol_ck
        MOV     AH,AL                   ; AH = expected VFAT checksum

        ; Record original sector & relative entry offset inside buffer
        MOV     DX,WORD PTR DS:[DI.buf_sector]
        MOV     CX,WORD PTR DS:[DI.buf_sector+2]
        PUSH    CX                      ; [SP+6] orig_sec_hi
        PUSH    DX                      ; [SP+4] orig_sec_lo
        PUSH    WORD PTR SS:[HIGH_SECTOR] ; [SP+2] saved HIGH_SECTOR
        XOR     CX,CX                   ; CX = stepped_back flag (0=same sec)
        PUSH    CX                      ; [SP+0] stepped_back

        MOV     DL,1                    ; DL = expected LFN sequence ordinal
        MOV     SI,BX
        LEA     BX,[DI.BUFINSIZ]        ; BX = start of 512-byte sector data

vcol_walk:
        CMP     SI,BX                   ; the sector's first entry? (with one
        JBE     vcol_need_prev          ; buffer the sector can start at 0014h,
        SUB     SI,32                   ; so BX-32 would wrap)
        JMP     vcol_check_ent
vcol_need_prev:
        ; The walk reached the sector's first entry: step back one sector.
        ; The FAT12/16 root is contiguous; elsewhere VCOL_PREV_SECTOR also
        ; crosses back into the directory's previous cluster.  Any sector
        ; read from here on, FAT sectors included, can take the entry's
        ; buffer, so it is reloaded at the end even if the step finds none.
        PUSH    AX                      ; AH = checksum
        MOV     SI,SP
        MOV     WORD PTR SS:[SI+2],1    ; stepped_back
        MOV     AX,WORD PTR DS:[DI.buf_sector]
        MOV     CX,WORD PTR DS:[DI.buf_sector+2]
        CMP     ES:[BP.dpb_FAT_size],0
        JZ      vcol_step_clus
        OR      CX,CX                   ; FAT12/16 root: dpb_dir_sector up
        JNZ     vcol_step_clus          ; to dpb_first_sector
        CMP     AX,ES:[BP.dpb_first_sector]
        JAE     vcol_step_clus
        CMP     AX,ES:[BP.dpb_dir_sector]
        JBE     vcol_done_j             ; at very first sector of root dir
        DEC     AX
        JMP     SHORT vcol_load_prev
vcol_step_clus:
        PUSH    DX                      ; DL = expected ordinal
        CALL    VCOL_PREV_SECTOR
        POP     DX
        JNC     vcol_load_prev
vcol_done_j:
        POP     AX
        JMP     vcol_done

vcol_load_prev:
        ; Switch to previous sector CX:AX via GETBUFFR
        PUSH    DX                      ; DL = expected ordinal
        MOV     DX,AX
        Context DS
        MOV     [HIGH_SECTOR],CX
        MOV     [ALLOWED],allowed_FAIL + allowed_RETRY
        XOR     AL,AL
        invoke  GETBUFFR
        POP     DX
        POP     AX                      ; AH = checksum
        JC      vcol_done
        LDS     DI,SS:[CURBUF]
        ASSUME  DS:NOTHING
        OR      DS:[DI.buf_flags],buf_isDIR
        LEA     BX,[DI.BUFINSIZ]
        LEA     SI,[BX + 512 - 32]      ; last 32-byte entry of previous sector

vcol_check_ent:
        CMP     BYTE PTR DS:[SI + 11],0Fh
        JNE     vcol_done
        CMP     BYTE PTR DS:[SI + 12],0
        JNE     vcol_done
        CMP     WORD PTR DS:[SI + 26],0
        JNE     vcol_done
        CMP     BYTE PTR DS:[SI + 13],AH
        JNE     vcol_done
        MOV     DH,BYTE PTR DS:[SI]
        MOV     AL,DH
        AND     AL,3Fh
        CMP     AL,DL
        JNE     vcol_done

        ; Valid matching VFAT LFN entry -> mark deleted (0E5h) & dirty buffer
        MOV     BYTE PTR DS:[SI],0E5h
        TEST    DS:[DI.buf_flags],buf_dirty
        JNZ     vcol_already_dirty
        PUSH    DS
        PUSH    AX
        Context DS
        invoke  INC_DIRTY_COUNT
        POP     AX
        POP     DS
        ASSUME  DS:NOTHING
        OR      DS:[DI.buf_flags],buf_dirty
vcol_already_dirty:
        TEST    DH,40h                  ; was this the final (highest) LFN entry?
        JNZ     vcol_done
        INC     DL
        CMP     DL,20
        JA      vcol_done
        JMP     vcol_walk

vcol_done:
        POP     CX                      ; stepped_back flag
        JCXZ    vcol_restore_hsec
        ; Reload original directory sector so [CURBUF] points back to it
        MOV     SI,SP
        MOV     DX,SS:[SI+2]            ; orig_sec_lo
        MOV     AX,SS:[SI+4]            ; orig_sec_hi
        Context DS
        MOV     [HIGH_SECTOR],AX
        MOV     [ALLOWED],allowed_FAIL + allowed_RETRY
        XOR     AL,AL
        invoke  GETBUFFR
        JC      vcol_restore_hsec
        ; It may sit in another buffer now: move the saved DS:DI and BX with it
        MOV     SI,SP
        LES     DI,[CURBUF]
        OR      ES:[DI.buf_flags],buf_isDIR
        MOV     AX,DI
        SUB     AX,SS:[SI+12]           ; saved DI
        ADD     SS:[SI+20],AX           ; saved BX
        MOV     SS:[SI+12],DI
        MOV     SS:[SI+10],ES           ; saved DS
vcol_restore_hsec:
        POP     SS:[HIGH_SECTOR]
        ADD     SP,4                    ; orig_sec_lo/hi

        POP     BP
        POP     ES
        POP     DS
        POP     DI
        POP     SI
        POP     DX
        POP     CX
        POP     BX
        POP     AX
        return
EndProc VFAT_CLEANUP_ORPHAN_LFN

;------------------------------------------------------------------------------
; VCOL_PREV_SECTOR: the directory sector before sector CX:AX, which lies in
; the cluster area.  Before a cluster's first sector comes the last sector of
; the cluster that precedes it in the directory's chain, which is followed
; from [DIRSTART] (0 on FAT32 is the root, as '..' records it).
; Input:  CX:AX = sector, ES:BP -> DPB, SS = DOSGROUP
; Output: NC: CX:AX = previous sector; CY: none (the directory's first
;         sector, or an I/O error).  Preserves BX, DX, SI, DI, DS.
;------------------------------------------------------------------------------
VCOL_PREV_SECTOR:
        PUSH    BX
        PUSH    DX
        PUSH    SI
        PUSH    DI
        PUSH    DS
        Context DS
        PUSH    [FAT32_CLUS_HI]
        PUSH    [FAT32_VAL_HI]
        MOV     SI,CX
        MOV     DX,ES:[BP.dpb_first_sector]
        XOR     BX,BX
        CMP     ES:[BP.dpb_FAT_size],0
        JNZ     vps_rel
        MOV     DX,WORD PTR ES:[BP.dpb_x_first_sec]
        MOV     BX,WORD PTR ES:[BP.dpb_x_first_sec+2]
vps_rel:
        SUB     AX,DX
        SBB     SI,BX                   ; SI:AX = sector in the data area
        TEST    AL,ES:[BP.dpb_cluster_mask]
        JZ      vps_cluster
        ADD     AX,DX                   ; not a cluster's first sector
        SUB     AX,1
        SBB     CX,0                    ; NC
        JMP     SHORT vps_ret
vps_cluster:
        MOV     CL,ES:[BP.dpb_cluster_shift]
        XOR     CH,CH
        JCXZ    vps_clus
vps_shr:
        SHR     SI,1
        RCR     AX,1
        LOOP    vps_shr
vps_clus:
        ADD     AX,2
        ADC     SI,0                    ; SI:AX = the sector's cluster
        MOV     BX,[DIRSTART]
        MOV     DX,[DIRSTART_HI]        ; DX:BX = walk from the first cluster
        CMP     ES:[BP.dpb_FAT_size],0
        JNZ     vps_first
        MOV     CX,BX
        OR      CX,DX
        JNZ     vps_first
        MOV     BX,WORD PTR ES:[BP.dpb_x_root_clus]
        MOV     DX,WORD PTR ES:[BP.dpb_x_root_clus+2]
vps_first:
        XOR     CX,CX                   ; a directory has at most 65536 clusters
vps_walk:
        CMP     BX,AX
        JNE     vps_unpack
        CMP     DX,SI
        JE      vps_none                ; the directory's first cluster
vps_unpack:
        MOV     [FAT32_CLUS_HI],DX
        PUSH    SI
        invoke  UNPACK                  ; DI = next lo, [FAT32_VAL_HI] = hi
        POP     SI
        JC      vps_none
        JZ      vps_none                ; free: not in this chain
        CMP     DI,AX
        JNE     vps_next
        CMP     [FAT32_VAL_HI],SI
        JE      vps_found
vps_next:
        MOV     BX,DI
        MOV     DX,[FAT32_VAL_HI]
        MOV     [FAT32_CLUS_HI],DX
        invoke  IsEOF
        JAE     vps_none
        LOOP    vps_walk
vps_none:
        STC
        JMP     SHORT vps_ret
vps_found:
        MOV     DX,BX                   ; [FAT32_CLUS_HI] = its high word
        MOV     BL,ES:[BP.dpb_cluster_mask]
        invoke  FIGREC                  ; its last sector
        MOV     AX,DX
        MOV     CX,[HIGH_SECTOR]
        CLC
vps_ret:
        POP     [FAT32_VAL_HI]
        POP     [FAT32_CLUS_HI]
        POP     DS
        POP     DI
        POP     SI
        POP     DX
        POP     BX
        RET

;==============================================================================
; CKLFN_KERNEL_DISPATCH
; Clean-room INT 2Fh AH=CEh BX=434Bh ('CK') cached directory/FAT/alloc service
; for CKLFN.COM. Runs on DSKSTACK with SS = DS = DOSGROUP, INDOS == 1.
;
; Input:  AL = subfunction:
;           01h = Cached dir sector read  (12B pkt: drv,0,sec_lo,sec_hi,off,seg)
;           02h = Cached dir sector write (12B pkt: drv,0,sec_lo,sec_hi,off,seg)
;           03h = Alloc & zero dir clus   (12B pkt: drv,0,prev_lo,prev_hi -> new_lo,new_hi)
;           05h = Read next FAT cluster   (12B pkt: drv,0,clus_lo,clus_hi -> next_lo,next_hi,eoc)
;           06h = Get drive dir geometry  (16B pkt: drv -> geom)
;         [CKLFN_PKT_SEG]:[CKLFN_PKT_OFF] -> caller packet
; Output: CF=0, AX=0 on success; CF=1, AX=DOS error code on failure.
;==============================================================================
        procedure CKLFN_KERNEL_DISPATCH,NEAR
        DOSAssume CS,<DS>,"CKLFN_Dispatch"
        ASSUME  ES:NOTHING

        ; Read drive number (byte 0) from caller packet
        MOV     ES,[CKLFN_PKT_SEG]
        MOV     SI,[CKLFN_PKT_OFF]
        MOV     DL,BYTE PTR ES:[SI]     ; 1-based drive (0 = default)
        PUSH    AX                      ; save subfunction AL

        MOV     AL,DL
        invoke  GETTHISDRV
        JC      ckl_bad_drv_pop
        LES     DI,[THISCDS]
        TEST    ES:[DI.curdir_flags],curdir_isnet
        JNZ     ckl_bad_drv_pop

        EnterCrit critDisk
        invoke  FATREAD_CDS
        JC      ckl_bad_drv_crit
        LES     BP,[THISDPB]            ; ES:BP -> DPB
        CMP     ES:[BP.dpb_sector_size],512 ; the packets carry 512-byte
        JE      ckl_cds_ok              ; directory sectors
ckl_bad_drv_crit:
        LeaveCrit critDisk
ckl_bad_drv_pop:
        POP     AX
        MOV     AX,error_invalid_drive
        STC
        return

ckl_cds_ok:
        POP     AX
        CMP     AL,01h
        JE      ckl_read_sec
        CMP     AL,02h
        JE      ckl_write_sec
        CMP     AL,03h
        JE      ckl_alloc_clus_j
        CMP     AL,05h
        JE      ckl_next_clus_j
        CMP     AL,06h
        JE      ckl_get_geom_j
        LeaveCrit critDisk
        MOV     AX,error_invalid_function
        STC
        return
ckl_alloc_clus_j:
        JMP     ckl_alloc_clus
ckl_next_clus_j:
        JMP     ckl_next_clus
ckl_get_geom_j:
        JMP     ckl_get_geom

;--- Subfunc 01h: Cached Dir Sector Read ---
ckl_read_sec:
        PUSH    ES
        MOV     ES,[CKLFN_PKT_SEG]
        MOV     SI,[CKLFN_PKT_OFF]
        MOV     DX,WORD PTR ES:[SI+2]   ; sec_lo
        MOV     AX,WORD PTR ES:[SI+4]   ; sec_hi
        MOV     DI,WORD PTR ES:[SI+6]   ; buf_off
        MOV     CX,WORD PTR ES:[SI+8]   ; buf_seg
        POP     ES                      ; ES:BP -> DPB
        PUSH    CX                      ; save buf_seg
        PUSH    DI                      ; save buf_off
        MOV     [HIGH_SECTOR],AX
        MOV     [ALLOWED],allowed_FAIL + allowed_RETRY
        XOR     AL,AL                   ; pre-read
        invoke  GETBUFFR
        POP     DI                      ; buf_off
        POP     AX                      ; buf_seg
        JC      ckl_io_err_j
        ; Copy 512 bytes from [CURBUF + BUFINSIZ] -> AX:DI
        PUSH    DS
        MOV     ES,AX
        LDS     SI,[CURBUF]
        ASSUME  DS:NOTHING
        OR      DS:[SI.buf_flags],buf_isDIR
        ADD     SI,BUFINSIZ
        MOV     CX,256
        CLD
        REP     MOVSW
        POP     DS
        DOSAssume CS,<DS>,"CKLFN_RdDone"
        JMP     ckl_ret_ok
ckl_io_err_j:
        JMP     ckl_io_err

;--- Subfunc 02h: Cached Dir Sector Write (dirty-marked in BUFFERS=) ---
ckl_write_sec:
        PUSH    ES
        MOV     ES,[CKLFN_PKT_SEG]
        MOV     SI,[CKLFN_PKT_OFF]
        MOV     DX,WORD PTR ES:[SI+2]   ; sec_lo
        MOV     AX,WORD PTR ES:[SI+4]   ; sec_hi
        MOV     BX,WORD PTR ES:[SI+6]   ; buf_off
        MOV     CX,WORD PTR ES:[SI+8]   ; buf_seg
        POP     ES                      ; ES:BP -> DPB
        PUSH    CX                      ; save buf_seg
        PUSH    BX                      ; save buf_off
        MOV     [HIGH_SECTOR],AX
        MOV     [ALLOWED],allowed_FAIL + allowed_RETRY
        XOR     AL,AL                   ; read/locate buffer
        invoke  GETBUFFR
        POP     SI                      ; buf_off
        POP     AX                      ; buf_seg
        JC      ckl_io_err_j
        ; Mark buffer dirty if not already dirty
        LES     DI,[CURBUF]
        OR      ES:[DI.buf_flags],buf_isDIR
        TEST    ES:[DI.buf_flags],buf_dirty
        JNZ     ckl_wr_dirty_ok
        PUSH    AX
        PUSH    SI
        invoke  INC_DIRTY_COUNT
        POP     SI
        POP     AX
        LES     DI,[CURBUF]
        OR      ES:[DI.buf_flags],buf_dirty
ckl_wr_dirty_ok:
        ; Copy 512 bytes from AX:SI -> ES:[DI + BUFINSIZ]
        ADD     DI,BUFINSIZ
        PUSH    DS
        MOV     DS,AX
        ASSUME  DS:NOTHING
        MOV     CX,256
        CLD
        REP     MOVSW
        POP     DS
        DOSAssume CS,<DS>,"CKLFN_WrDone"
        MOV     [CURSC_DRIVE],-1        ; invalidate secondary cache
        JMP     ckl_ret_ok

;--- Subfunc 03h: Allocate & Zero 1 New Directory Cluster ---
ckl_alloc_clus:
        PUSH    ES
        MOV     ES,[CKLFN_PKT_SEG]
        MOV     SI,[CKLFN_PKT_OFF]
        MOV     BX,WORD PTR ES:[SI+2]   ; prev_clus_lo
        MOV     AX,WORD PTR ES:[SI+4]   ; prev_clus_hi
        POP     ES                      ; ES:BP -> DPB
        MOV     [FAT32_CLUS_HI],AX
        MOV     CX,1                    ; allocate 1 cluster
        MOV     [CLUSPOS_REQ_HI],0
        invoke  ALLOCATE                ; BX = new_clus_lo, [FAT32_CLUS_HI] = new_hi
        JNC     ckl_alloc_ok
        JMP     ckl_disk_full
ckl_alloc_ok:
        ; Zero all SecPerClus sectors of newly allocated cluster in BUFFERS=
        MOV     DX,BX                   ; new_clus_lo
        XOR     AX,AX
        CMP     ES:[BP.dpb_FAT_size],0
        JNZ     ckl_ac_hi_ok
        MOV     AX,[FAT32_CLUS_HI]
ckl_ac_hi_ok:
        PUSH    AX                      ; save new_clus_hi
        PUSH    DX                      ; save new_clus_lo
        MOV     [FAT32_CLUS_HI],AX
        XOR     BL,BL                   ; sector-within-cluster = 0
        invoke  FIGREC                  ; HIGH_SECTOR:DX = first sector of cluster
        XOR     CH,CH
        MOV     CL,ES:[BP.dpb_cluster_mask]
        INC     CX                      ; CX = SecPerClus
ckl_zero_lp:
        PUSH    CX
        PUSH    DX
        PUSH    [HIGH_SECTOR]
        MOV     [ALLOWED],allowed_FAIL + allowed_RETRY
        MOV     AL,1                    ; no pre-read (overwriting full sector)
        invoke  GETBUFFR
        JC      ckl_zero_err
        PUSH    ES
        LES     DI,[CURBUF]
        OR      ES:[DI.buf_flags],buf_isDIR
        TEST    ES:[DI.buf_flags],buf_dirty
        JNZ     ckl_z_dirty_ok
        invoke  INC_DIRTY_COUNT
        LES     DI,[CURBUF]
        OR      ES:[DI.buf_flags],buf_dirty
ckl_z_dirty_ok:
        ADD     DI,BUFINSIZ
        XOR     AX,AX
        MOV     CX,256
        CLD
        REP     STOSW
        POP     ES
        POP     [HIGH_SECTOR]
        POP     DX
        POP     CX
        ADD     DX,1
        ADC     [HIGH_SECTOR],0
        LOOP    ckl_zero_lp

        ; Flush FSInfo on FAT32 so free count stays synchronized
        CMP     ES:[BP.dpb_FAT_size],0
        JNZ     ckl_ac_store
        CALL    FAT32_FLUSH_FSINFO
ckl_ac_store:
        MOV     [CURSC_DRIVE],-1
        POP     DX                      ; new_clus_lo
        POP     AX                      ; new_clus_hi
        MOV     ES,[CKLFN_PKT_SEG]
        MOV     SI,[CKLFN_PKT_OFF]
        MOV     WORD PTR ES:[SI+6],DX
        MOV     WORD PTR ES:[SI+8],AX
        JMP     ckl_ret_ok

ckl_zero_err:
        ADD     SP,10                   ; pop HIGH_SECTOR, DX, CX, new_lo, new_hi
        JMP     ckl_io_err

ckl_disk_full:
        LeaveCrit critDisk
        MOV     AX,error_cannot_make
        STC
        return

;--- Subfunc 05h: Read Next FAT Cluster (FAT12/16/32 via UNPACK + IsEof) ---
ckl_next_clus:
        PUSH    ES
        MOV     ES,[CKLFN_PKT_SEG]
        MOV     SI,[CKLFN_PKT_OFF]
        MOV     BX,WORD PTR ES:[SI+2]   ; clus_lo
        MOV     AX,WORD PTR ES:[SI+4]   ; clus_hi
        POP     ES                      ; ES:BP -> DPB
        MOV     [FAT32_CLUS_HI],AX
        invoke  UNPACK                  ; DI = next_lo, [FAT32_VAL_HI] = next_hi
        JNC     ckl_nc_upk_ok
        JMP     ckl_io_err
ckl_nc_upk_ok:
        XOR     AX,AX
        CMP     ES:[BP.dpb_FAT_size],0
        JNZ     ckl_nc_hi_ok
        MOV     AX,[FAT32_VAL_HI]
ckl_nc_hi_ok:
        MOV     [FAT32_CLUS_HI],AX      ; IsEof checks FAT32_CLUS_HI:BX!
        MOV     BX,DI
        invoke  IsEof                   ; JAE (CF=0) => EOC
        MOV     CX,0
        JB      ckl_nc_not_eoc
        MOV     CX,1
ckl_nc_not_eoc:
        MOV     ES,[CKLFN_PKT_SEG]
        MOV     SI,[CKLFN_PKT_OFF]
        MOV     WORD PTR ES:[SI+6],DI   ; next_lo
        MOV     WORD PTR ES:[SI+8],AX   ; next_hi
        MOV     WORD PTR ES:[SI+10],CX  ; is_eoc (0 or 1)
        JMP     ckl_ret_ok

;--- Subfunc 06h: Get Drive Dir Geometry (16B output into caller packet) ---
ckl_get_geom:
        ; Caller ES:SI buffer receives 16 bytes:
        ; +00 is_fat32(DB), +01 spc(DB), +02 cshift(DB), +03 drv0(DB)
        ; +04 first_sec_lo, +06 first_sec_hi, +08 dir_sec, +0A root_ent
        ; +0C root_clus_lo, +0E root_clus_hi
        PUSH    DS
        PUSH    ES
        POP     DS                      ; DS:BP -> DPB
        ASSUME  DS:NOTHING
        MOV     ES,SS:[CKLFN_PKT_SEG]
        MOV     DI,SS:[CKLFN_PKT_OFF]
        MOV     AL,DS:[BP.dpb_cluster_mask]
        INC     AL
        MOV     BYTE PTR ES:[DI+1],AL
        MOV     AL,DS:[BP.dpb_cluster_shift]
        MOV     BYTE PTR ES:[DI+2],AL
        MOV     AL,DS:[BP.dpb_drive]
        MOV     BYTE PTR ES:[DI+3],AL
        CMP     DS:[BP.dpb_FAT_size],0
        JZ      ckl_gg_32
        MOV     BYTE PTR ES:[DI+0],0    ; FAT12/16
        MOV     AX,DS:[BP.dpb_first_sector]
        MOV     WORD PTR ES:[DI+4],AX
        MOV     WORD PTR ES:[DI+6],0
        MOV     AX,DS:[BP.dpb_dir_sector]
        MOV     WORD PTR ES:[DI+8],AX
        MOV     AX,DS:[BP.dpb_root_entries]
        MOV     WORD PTR ES:[DI+10],AX
        MOV     WORD PTR ES:[DI+12],0
        MOV     WORD PTR ES:[DI+14],0
        JMP     SHORT ckl_gg_done
ckl_gg_32:
        MOV     BYTE PTR ES:[DI+0],1    ; FAT32
        MOV     AX,WORD PTR DS:[BP.dpb_x_first_sec]
        MOV     WORD PTR ES:[DI+4],AX
        MOV     AX,WORD PTR DS:[BP.dpb_x_first_sec+2]
        MOV     WORD PTR ES:[DI+6],AX
        MOV     WORD PTR ES:[DI+8],0
        MOV     WORD PTR ES:[DI+10],0
        MOV     AX,WORD PTR DS:[BP.dpb_x_root_clus]
        MOV     WORD PTR ES:[DI+12],AX
        MOV     AX,WORD PTR DS:[BP.dpb_x_root_clus+2]
        MOV     WORD PTR ES:[DI+14],AX
ckl_gg_done:
        POP     DS
        DOSAssume CS,<DS>,"CKLFN_GeomDone"

ckl_ret_ok:
        LeaveCrit critDisk
        XOR     AX,AX
        CLC
        return

ckl_io_err:
        LeaveCrit critDisk
        MOV     AX,error_read_fault
        STC
        return
EndProc CKLFN_KERNEL_DISPATCH

CODE    ENDS
        END
