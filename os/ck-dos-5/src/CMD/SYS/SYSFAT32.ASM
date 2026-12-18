; Copyright (c) 2026 C. Klukas
; SPDX-License-Identifier: MIT
;
; SYSFAT32.ASM -- Clean-room pure-8086 FAT32 SYS.COM handler for CK-DOS 5.0
;
; When the target drive is FAT32 (detected via INT 21h AX=7302h), transfers
; IO.SYS, MSDOS.SYS, and COMMAND.COM (when present on source) using standard
; handle I/O, then merges the clean-room FAT32 VBR (BOOT32.INC) preserving
; the volume's 79-byte FAT32 BPB + Extended BPB (offsets 0Bh..59h) and updates
; both primary VBR (sector 0) and backup VBR (BPB_BkBootSec) under a Level 0
; volume lock (INT 21h AX=440Dh CX=484Ah / 486Ah).

        TITLE   SYSFAT32 - Clean-room FAT32 SYS handler
        NAME    SYSFAT32

DATA    SEGMENT PARA PUBLIC

        extrn   TargDrvNum:BYTE
        extrn   TargDrv:BYTE
        extrn   SourceSpec:BYTE
        extrn   SourceSize:WORD
        extrn   Spec_flag:BYTE

f32_extdpb      db      64 dup (0)
f32_pkt_sec_lo  dw      0
f32_pkt_sec_hi  dw      0
f32_pkt_cnt     dw      1
f32_pkt_off     dw      offset f32_vbr_buf
f32_pkt_seg     dw      0

f32_vbr_buf     db      512 dup (0)
f32_boot_tmpl   label   byte
.xlist
        include ..\..\inc\boot32.inc
.list

f32_src_prefix  db      64 dup (0)
f32_src_path    db      80 dup (0)
f32_dst_path    db      32 dup (0)
f32_src_fh      dw      0
f32_dst_fh      dw      0
f32_fdate       dw      0
f32_ftime       dw      0
f32_cur_attr    dw      0
f32_locked      db      0
f32_optional    db      0

f32_nm_io       db      '\IO.SYS',0
f32_nm_dos      db      '\MSDOS.SYS',0
f32_nm_cmd      db      '\COMMAND.COM',0

f32_msg_ok      db      'System transferred',13,10,'$'
f32_msg_nosrc   db      'No room for system on destination disk or source system files not found.',13,10,'$'
f32_msg_ioerr   db      'Error writing FAT32 boot sector.',13,10,'$'

f32_copy_buf    db      2048 dup (0)

DATA    ENDS

CODE    SEGMENT PARA PUBLIC
        ASSUME  CS:CODE, DS:DATA, ES:NOTHING

        public  SYS_TRY_FAT32

;==============================================================================
; SYS_TRY_FAT32
; Input:  DS = DATA, TargDrvNum = 1-based drive, TargDrv = uppercase letter
; Output: Returns if target is NOT FAT32 (preserving DS/BX/CX/DX/SI/DI).
;         If target IS FAT32, performs full FAT32 system transfer and exits
;         process directly via INT 21h AH=4Ch (AL=0 ok, AL=1 error).
;==============================================================================
SYS_TRY_FAT32   PROC    NEAR
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        push    es

        push    ds
        pop     es
        ASSUME  ES:DATA

        ; Probe FAT32 via INT 21h AX=7302h (Get Extended DPB, requires CX >= 63)
        mov     ax, 7302h
        mov     dl, TargDrvNum
        mov     cx, 63
        mov     di, offset f32_extdpb
        mov     word ptr [di], 61
        int     21h
        jc      stf_not_fat32_j

        ; ExtDPB layout: +0 size(2), +2 DPB... dpb_FAT_size is at DPB+0Fh = +17
        cmp     word ptr [f32_extdpb + 17], 0
        jne     stf_not_fat32_j

        ; Sanity check: dpb_x_fat_size (DPB+31h = +51) must be non-zero
        mov     ax, word ptr [f32_extdpb + 51]
        or      ax, word ptr [f32_extdpb + 53]
        jnz     stf_is_fat32
stf_not_fat32_j:
        jmp     stf_not_fat32
stf_is_fat32:

        ; Target drive IS FAT32! Build source prefix.
        call    f32_build_src_prefix

        ; Copy IO.SYS (required, attr 0x27 = A+H+S+R)
        mov     byte ptr [f32_optional], 0
        mov     word ptr [f32_cur_attr], 27h
        mov     si, offset f32_nm_io
        call    f32_copy_sysfile
        jc      stf_err_nosrc_j

        ; Copy MSDOS.SYS (required, attr 0x27 = A+H+S+R)
        mov     byte ptr [f32_optional], 0
        mov     word ptr [f32_cur_attr], 27h
        mov     si, offset f32_nm_dos
        call    f32_copy_sysfile
        jc      stf_err_nosrc_j

        ; Copy COMMAND.COM (optional if missing from source, attr 0x20 = A)
        mov     byte ptr [f32_optional], 1
        mov     word ptr [f32_cur_attr], 20h
        mov     si, offset f32_nm_cmd
        call    f32_copy_sysfile
        jnc     stf_copied_ok
stf_err_nosrc_j:
        jmp     stf_err_nosrc
stf_copied_ok:

        ; Flush DOS disk buffers before raw VBR update
        mov     ah, 0Dh
        int     21h

        ; Acquire Level 0 volume lock on target drive
        mov     byte ptr [f32_locked], 0
        mov     ax, 440Dh
        mov     bl, TargDrvNum
        mov     bh, 0
        mov     cx, 484Ah
        xor     dx, dx
        int     21h
        jc      stf_lock_skip
        mov     byte ptr [f32_locked], 1
stf_lock_skip:

        ; Read current FAT32 VBR (sector 0) via INT 21h AX=7305h
        mov     word ptr [f32_pkt_sec_lo], 0
        mov     word ptr [f32_pkt_sec_hi], 0
        mov     word ptr [f32_pkt_cnt], 1
        mov     word ptr [f32_pkt_off], offset f32_vbr_buf
        mov     word ptr [f32_pkt_seg], ds
        mov     ax, 7305h
        mov     dl, TargDrvNum
        mov     cx, 0FFFFh
        xor     si, si                  ; bit 0 = 0 (read)
        mov     bx, offset f32_pkt_sec_lo
        int     21h
        jc      stf_err_io_j

        ; Verify existing VBR looks like FAT32 (512 bytes/sec, FATSz16=0, RootEnt=0)
        cmp     word ptr [f32_vbr_buf + 0Bh], 512
        jne     stf_err_io_j
        cmp     word ptr [f32_vbr_buf + 11h], 0
        jne     stf_err_io_j
        cmp     word ptr [f32_vbr_buf + 16h], 0
        je      stf_vbr_ok
stf_err_io_j:
        jmp     stf_err_io
stf_vbr_ok:

        ; Merge clean-room BOOT32.INC preserving 79-byte FAT32 BPB (0Bh..59h)
        cld
        ; 1) Jump + OEM ID (00h..0Ah = 11 bytes)
        mov     si, offset f32_boot_tmpl
        mov     di, offset f32_vbr_buf
        mov     cx, 0Bh
        rep     movsb
        ; 2) Boot code + 55h AAh signature (5Ah..1FFh = 422 bytes)
        mov     si, offset f32_boot_tmpl + 5Ah
        mov     di, offset f32_vbr_buf + 5Ah
        mov     cx, 200h - 5Ah
        rep     movsb

        ; Write primary VBR to sector 0
        mov     word ptr [f32_pkt_sec_lo], 0
        mov     word ptr [f32_pkt_sec_hi], 0
        mov     ax, 7305h
        mov     dl, TargDrvNum
        mov     cx, 0FFFFh
        mov     si, 0001h               ; write
        mov     bx, offset f32_pkt_sec_lo
        int     21h
        jc      stf_err_io

        ; Write backup VBR if BPB_BkBootSec is valid (1 <= BkBootSec < RsvdSecCnt)
        mov     ax, word ptr [f32_vbr_buf + 32h]
        or      ax, ax
        jz      stf_no_bk
        cmp     ax, 0FFFFh
        je      stf_no_bk
        cmp     ax, word ptr [f32_vbr_buf + 0Eh]
        jae     stf_no_bk
        mov     word ptr [f32_pkt_sec_lo], ax
        mov     word ptr [f32_pkt_sec_hi], 0
        mov     ax, 7305h
        mov     dl, TargDrvNum
        mov     cx, 0FFFFh
        mov     si, 0001h
        mov     bx, offset f32_pkt_sec_lo
        int     21h
        jc      stf_err_io
stf_no_bk:

        ; Release volume lock if held
        call    f32_unlock

        ; Flush buffers
        mov     ah, 0Dh
        int     21h

        ; Print success and exit 0
        mov     dx, offset f32_msg_ok
        mov     ah, 09h
        int     21h
        mov     ax, 4C00h
        int     21h

stf_err_nosrc:
        call    f32_unlock
        mov     dx, offset f32_msg_nosrc
        mov     ah, 09h
        int     21h
        mov     ax, 4C01h
        int     21h

stf_err_io:
        call    f32_unlock
        mov     dx, offset f32_msg_ioerr
        mov     ah, 09h
        int     21h
        mov     ax, 4C01h
        int     21h

stf_not_fat32:
        pop     es
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret
SYS_TRY_FAT32   ENDP

;------------------------------------------------------------------------------
; f32_unlock: Release Level 0 lock if f32_locked == 1
;------------------------------------------------------------------------------
f32_unlock      PROC    NEAR
        cmp     byte ptr [f32_locked], 0
        je      fu_done
        mov     byte ptr [f32_locked], 0
        mov     ax, 440Dh
        mov     bl, TargDrvNum
        mov     cx, 486Ah
        int     21h
fu_done:
        ret
f32_unlock      ENDP

;------------------------------------------------------------------------------
; f32_build_src_prefix: Build clean NUL-terminated source prefix without
; trailing backslash in f32_src_prefix (e.g. "C:" or "A:\DOS").
;------------------------------------------------------------------------------
f32_build_src_prefix PROC NEAR
        cld
        cmp     byte ptr [Spec_flag], 0
        jne     bsp_explicit

        ; No explicit source: use current default drive "X:"
        mov     ah, 19h
        int     21h
        add     al, 'A'
        mov     byte ptr [f32_src_prefix], al
        mov     byte ptr [f32_src_prefix + 1], ':'
        mov     byte ptr [f32_src_prefix + 2], 0
        ret

bsp_explicit:
        mov     si, offset SourceSpec
        mov     di, offset f32_src_prefix
        mov     cx, SourceSize
        cmp     cx, 60
        jbe     bsp_len_ok
        mov     cx, 60
bsp_len_ok:
        jcxz    bsp_fallback
bsp_cp:
        lodsb
        or      al, al
        jz      bsp_end_cp
        ; Uppercase a-z
        cmp     al, 'a'
        jb      bsp_st
        cmp     al, 'z'
        ja      bsp_st
        sub     al, 20h
bsp_st:
        stosb
        loop    bsp_cp
bsp_end_cp:
        ; Strip trailing backslash if present
        cmp     di, offset f32_src_prefix
        je      bsp_fallback
        cmp     byte ptr [di - 1], '\'
        jne     bsp_nul
        dec     di
bsp_nul:
        mov     byte ptr [di], 0
        ret

bsp_fallback:
        mov     ah, 19h
        int     21h
        add     al, 'A'
        mov     byte ptr [f32_src_prefix], al
        mov     byte ptr [f32_src_prefix + 1], ':'
        mov     byte ptr [f32_src_prefix + 2], 0
        ret
f32_build_src_prefix ENDP

;------------------------------------------------------------------------------
; f32_copy_sysfile
; Input:  SI -> filename starting with '\' (e.g. "\IO.SYS"), DS = ES = DATA
;         f32_cur_attr = target DOS attributes, f32_optional = 1 if optional
; Output: CF=0 ok (or skipped when optional / same path), CF=1 error
;------------------------------------------------------------------------------
f32_copy_sysfile PROC   NEAR
        push    si
        cld
        ; Build f32_src_path = f32_src_prefix + filename
        mov     di, offset f32_src_path
        push    si
        mov     si, offset f32_src_prefix
fcs_p1:
        lodsb
        or      al, al
        jz      fcs_p2
        stosb
        jmp     short fcs_p1
fcs_p2:
        pop     si
        push    si
fcs_p3:
        lodsb
        stosb
        or      al, al
        jnz     fcs_p3

        ; Build f32_dst_path = TargDrv + ":" + filename
        pop     si
        mov     di, offset f32_dst_path
        mov     al, TargDrv
        stosb
        mov     al, ':'
        stosb
fcs_p4:
        lodsb
        stosb
        or      al, al
        jnz     fcs_p4

        ; Open source file read-only (works even for H/S/R files)
        mov     ax, 3D00h
        mov     dx, offset f32_src_path
        int     21h
        jnc     fcs_src_open
        pop     si
        cmp     byte ptr [f32_optional], 0
        jne     fcs_opt_ok
        jmp     fcs_fail
fcs_opt_ok:
        clc
        ret
fcs_src_open:
        mov     word ptr [f32_src_fh], ax

        ; Check if source path == destination path (e.g. SYS C: while on C:)
        mov     si, offset f32_src_path
        mov     di, offset f32_dst_path
fcs_cmp:
        mov     al, [si]
        cmp     al, [di]
        jne     fcs_diff
        or      al, al
        jz      fcs_same_file
        inc     si
        inc     di
        jmp     short fcs_cmp

fcs_same_file:
        ; Same file: close source and return success without truncating!
        mov     bx, word ptr [f32_src_fh]
        mov     ah, 3Eh
        int     21h
        pop     si
        clc
        ret

fcs_diff:
        ; Save source timestamp
        mov     ax, 5700h
        mov     bx, word ptr [f32_src_fh]
        int     21h
        jc      fcs_no_ts
        mov     word ptr [f32_ftime], cx
        mov     word ptr [f32_fdate], dx
        jmp     short fcs_clr_dst
fcs_no_ts:
        mov     word ptr [f32_ftime], 0
        mov     word ptr [f32_fdate], 0

fcs_clr_dst:
        ; Clear attributes on any existing destination file before recreating
        mov     ax, 4301h
        xor     cx, cx
        mov     dx, offset f32_dst_path
        int     21h

        ; Create destination file (normal attribute first)
        mov     ah, 3Ch
        xor     cx, cx
        mov     dx, offset f32_dst_path
        int     21h
        jc      fcs_err_close_src
        mov     word ptr [f32_dst_fh], ax

fcs_copy_lp:
        mov     ah, 3Fh
        mov     bx, word ptr [f32_src_fh]
        mov     cx, 2048
        mov     dx, offset f32_copy_buf
        int     21h
        jc      fcs_err_close_both
        or      ax, ax
        jz      fcs_copy_done
        mov     cx, ax
        mov     ah, 40h
        mov     bx, word ptr [f32_dst_fh]
        mov     dx, offset f32_copy_buf
        int     21h
        jc      fcs_err_close_both
        cmp     ax, cx
        jne     fcs_err_close_both
        jmp     short fcs_copy_lp

fcs_copy_done:
        ; Restore source timestamp on destination
        mov     dx, word ptr [f32_fdate]
        or      dx, dx
        jz      fcs_skip_ts
        mov     cx, word ptr [f32_ftime]
        mov     bx, word ptr [f32_dst_fh]
        mov     ax, 5701h
        int     21h
fcs_skip_ts:
        ; Close destination and source
        mov     bx, word ptr [f32_dst_fh]
        mov     ah, 3Eh
        int     21h
        mov     bx, word ptr [f32_src_fh]
        mov     ah, 3Eh
        int     21h

        ; Set destination attributes (0x27 for IO.SYS/MSDOS.SYS, 0x20 for COMMAND.COM)
        mov     ax, 4301h
        mov     cx, word ptr [f32_cur_attr]
        mov     dx, offset f32_dst_path
        int     21h

        pop     si
        clc
        ret

fcs_err_close_both:
        mov     bx, word ptr [f32_dst_fh]
        mov     ah, 3Eh
        int     21h
fcs_err_close_src:
        mov     bx, word ptr [f32_src_fh]
        mov     ah, 3Eh
        int     21h
        pop     si
fcs_fail:
        stc
        ret
f32_copy_sysfile ENDP

CODE    ENDS
        END
