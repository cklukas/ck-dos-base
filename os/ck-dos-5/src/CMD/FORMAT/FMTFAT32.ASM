; Copyright (c) 2026 C. Klukas
; SPDX-License-Identifier: MIT
;
; FMTFAT32.ASM -- Clean-room pure-8086 FAT32 FORMAT.COM handler for CK-DOS 5.0
;
; Intercepts FORMAT on FAT32 drives, drives > 2 GiB, or explicit /FS:FAT32.
; Formats a full FAT32 filesystem (VBR from BOOT32.INC + backup VBR, FSInfo +
; backup FSInfo, dual FAT32 tables, zeroed root directory cluster 2 + optional
; volume label, BDS + DPB synchronization, optional /S system transfer) using
; INT 21h AX=440Dh (4840h/4846h/484Ah/4860h/486Ah), AX=7304h, and AX=7305h.

        TITLE   FMTFAT32 - Clean-room FAT32 FORMAT handler
        NAME    FMTFAT32

data    segment public para 'DATA'

        extrn   PSP_Segment:word

; Parsed CLI options
fmt_drv_num     db      0               ; 1=A, 2=B, 3=C, ...
fmt_drv_let     db      0               ; 'A'..'Z'
fmt_flag_sys    db      0               ; /S
fmt_flag_quick  db      0               ; /Q
fmt_flag_uncond db      0               ; /U
fmt_flag_auto   db      0               ; /AUTOTEST
fmt_flag_fs32   db      0               ; /FS:FAT32
fmt_flag_vol    db      0               ; /V specified
fmt_vol_set     db      0               ; non-empty label present
fmt_locked      db      0               ; Level 0 lock held
fmt_optional    db      0               ; optional flag for COMMAND.COM copy
fmt_vol_label   db      11 dup (' ')

; Geometry & FAT32 BPB computation
fmt_tot_lo      dw      0
fmt_tot_hi      dw      0
fmt_hidd_lo     dw      0
fmt_hidd_hi     dw      0
fmt_spt         dw      63
fmt_heads       dw      255
fmt_spc         db      8
fmt_rsvd        dw      32
fmt_fatsz_lo    dw      0
fmt_fatsz_hi    dw      0
fmt_datasec_lo  dw      0
fmt_datasec_hi  dw      0
fmt_nclus_lo    dw      0
fmt_nclus_hi    dw      0
fmt_free_lo     dw      0
fmt_free_hi     dw      0
fmt_bpc         dw      0               ; bytes per cluster (512..32768)
fmt_serial_lo   dw      0
fmt_serial_hi   dw      0
fmt_dos_time    dw      0
fmt_dos_date    dw      0

; Scratch variables for sector batch loop & file copy
fmt_cur_lo      dw      0
fmt_cur_hi      dw      0
fmt_rem_lo      dw      0
fmt_rem_hi      dw      0
fmt_src_fh      dw      0
fmt_dst_fh      dw      0
fmt_fdate       dw      0
fmt_ftime       dw      0
fmt_cur_attr    dw      0
fmt_src_path    db      'C:\COMMAND.COM',0,0
fmt_dst_path    db      'C:\COMMAND.COM',0,0
fmt_nm_io       db      '\IO.SYS',0
fmt_nm_dos      db      '\MSDOS.SYS',0
fmt_nm_cmd      db      '\COMMAND.COM',0

; INT 21h AX=7302h / 7304h / 7305h / 440Dh packets
fmt_extdpb      db      64 dup (0)
fmt_devp        db      320 dup (0)     ; a_DeviceParameters (Cat 48h)
fmt_dac         db      0, 1            ; SetAccessFlag = allow unformatted I/O
fmt_mid_level   dw      0               ; a_Media_ID_Info (Cat 48h 46h)
fmt_mid_ser_lo  dw      0
fmt_mid_ser_hi  dw      0
fmt_mid_label   db      11 dup (' ')
fmt_mid_fs      db      'FAT32   '

fmt_setdpb      dw      18h, 0          ; Size=24, Level=0
fmt_setdpb_fn   dw      0, 0            ; Func (DD)
fmt_setdpb_p1   dw      0, 0            ; +08h
fmt_setdpb_p2   dw      0, 0            ; +0Ch (Func 1: BPB pointer)
                dw      0, 0, 0, 0      ; Reserved

fmt_pkt_sec_lo  dw      0
fmt_pkt_sec_hi  dw      0
fmt_pkt_cnt     dw      1
fmt_pkt_off     dw      0
fmt_pkt_seg     dw      0

; 48-bit decimal formatting workspace
fmt_u48_w0      dw      0
fmt_u48_w1      dw      0
fmt_u48_w2      dw      0
fmt_num_buf     db      24 dup (0)

; Clean-room FAT32 VBR template (512 bytes from BOOT32.INC)
fmt_boot_tmpl   label   byte
.xlist
        include ..\..\inc\boot32.inc
.list

; Sector working buffers (static, no DOS AH=48h allocation needed)
fmt_vbr_buf     db      512 dup (0)
fmt_fsi_buf     db      512 dup (0)
fmt_zero_buf    db      4096 dup (0)    ; 8 sectors = 4 KB batch zero buffer

; Messages
fmt_msg_warn1   db      13,10,'WARNING, ALL DATA ON NON-REMOVABLE DISK',13,10
                db      'DRIVE '
fmt_msg_wdrv    db      'C: WILL BE LOST!',13,10
                db      'Proceed with Format (Y/N)? $'
fmt_msg_crlf    db      13,10,'$'
fmt_msg_small   db      'Drive is too small for FAT32 (minimum 33 MB).',13,10,'$'
fmt_msg_fmt     db      13,10,'Formatting FAT32 volume on drive '
fmt_msg_fdrv    db      'C:...',13,10,'$'
fmt_msg_done    db      'Format complete.',13,10,'$'
fmt_msg_sysok   db      'System transferred',13,10,'$'
fmt_msg_syserr  db      'Warning: Could not transfer system files.',13,10,'$'
fmt_msg_ioerr   db      'Error formatting FAT32 drive.',13,10,'$'
fmt_msg_tot     db      ' bytes total disk space',13,10,'$'
fmt_msg_avail   db      ' bytes available on disk',13,10,13,10,'$'
fmt_msg_bpc     db      ' bytes in each allocation unit.',13,10,'$'
fmt_msg_clus    db      ' allocation units available on disk.',13,10,13,10,'$'
fmt_msg_ser     db      'Volume Serial Number is $'
fmt_hex_tab     db      '0123456789ABCDEF'

data    ends

code    segment public para 'CODE'
        assume  cs:code, ds:data, es:data

        public  FMT_TRY_FAT32

;==============================================================================
; FMT_TRY_FAT32
; Input:  DS = ES = data, BX = PSP_Segment
; Output: Returns cleanly (preserving BX, DS, ES) if target is NOT FAT32.
;         If target IS FAT32 (existing FAT32, >2 GiB, or /FS:FAT32), formats
;         the drive as FAT32 and terminates cleanly via INT 21h AH=4Ch.
;==============================================================================
FMT_TRY_FAT32   proc    near
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        push    es

        push    ds
        pop     es

        ; Parse PSP command line
        call    fmt_parse_cmdline
        jc      ftf_pass_through_j

        ; Must have a drive letter (C:..Z:, or A:/B: only if /FS:FAT32)
        mov     al, fmt_drv_num
        or      al, al
        jz      ftf_pass_through_j
        cmp     al, 3
        jae     ftf_probe_drv
        cmp     byte ptr [fmt_flag_fs32], 0
        jne     ftf_probe_drv
ftf_pass_through_j:
        jmp     ftf_pass_through

ftf_probe_drv:
        ; Query partition geometry via INT 21h AX=440Dh Cat 48h Subfunc 60h
        cld
        mov     di, offset fmt_devp
        mov     cx, 160
        xor     ax, ax
        rep     stosw

        mov     byte ptr [fmt_devp], 0  ; SpecialFunctions=0 (recommended/BDS BPB)
        mov     ax, 440Dh
        mov     bl, fmt_drv_num
        mov     cx, 4860h
        mov     dx, offset fmt_devp
        int     21h
        jnc     ftf_got_geom

        ; Fallback to Category 08h 60h
        mov     byte ptr [fmt_devp], 0
        mov     ax, 440Dh
        mov     bl, fmt_drv_num
        mov     cx, 0860h
        mov     dx, offset fmt_devp
        int     21h
        jc      ftf_pass_through_j

ftf_got_geom:
        ; Extract geometry from fmt_devp + 7 (DP_BPB):
        ; +08h TotSec16, +0Dh SecPerTrk, +0Fh NumHeads, +11h HiddSec, +15h TotSec32
        mov     ax, word ptr [fmt_devp + 7 + 0Dh]
        or      ax, ax
        jnz     ftf_spt_ok
        mov     ax, 63
ftf_spt_ok:
        mov     fmt_spt, ax

        mov     ax, word ptr [fmt_devp + 7 + 0Fh]
        or      ax, ax
        jnz     ftf_hd_ok
        mov     ax, 255
ftf_hd_ok:
        mov     fmt_heads, ax

        mov     ax, word ptr [fmt_devp + 7 + 11h]
        mov     dx, word ptr [fmt_devp + 7 + 13h]
        mov     fmt_hidd_lo, ax
        mov     fmt_hidd_hi, dx

        mov     ax, word ptr [fmt_devp + 7 + 15h]
        mov     dx, word ptr [fmt_devp + 7 + 17h]
        mov     bx, ax
        or      bx, dx
        jnz     ftf_tot_ok
        mov     ax, word ptr [fmt_devp + 7 + 08h]
        xor     dx, dx
ftf_tot_ok:
        mov     fmt_tot_lo, ax
        mov     fmt_tot_hi, dx

        ; Decide whether to handle as FAT32:
        ; 1) Explicit /FS:FAT32?
        cmp     byte ptr [fmt_flag_fs32], 0
        jne     ftf_do_fat32

        ; 2) Partition > 2 GiB (TotSec32 > 00400000h)?
        cmp     word ptr [fmt_tot_hi], 0040h
        ja      ftf_do_fat32
        jb      ftf_chk_existing
        cmp     word ptr [fmt_tot_lo], 0
        ja      ftf_do_fat32

ftf_chk_existing:
        ; 3) Already a FAT32 partition (7302h -> dpb_FAT_size == 0, CX >= 63)?
        mov     ax, 7302h
        mov     dl, fmt_drv_num
        mov     cx, 63
        mov     di, offset fmt_extdpb
        mov     word ptr [di], 61
        int     21h
        jc      ftf_pass_through
        cmp     word ptr [fmt_extdpb + 17], 0
        jne     ftf_pass_through
        mov     ax, word ptr [fmt_extdpb + 51]
        or      ax, word ptr [fmt_extdpb + 53]
        jz      ftf_pass_through
        jmp     short ftf_do_fat32

ftf_pass_through:
        pop     es
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret

;------------------------------------------------------------------------------
; Perform Clean-Room FAT32 Format
;------------------------------------------------------------------------------
ftf_do_fat32:
        ; Verify minimum FAT32 size (>= 66600 = 00010428h sectors, ~32.5 MiB)
        cmp     word ptr [fmt_tot_hi], 0001h
        ja      ftf_size_ok
        jb      ftf_too_small
        cmp     word ptr [fmt_tot_lo], 0428h
        jae     ftf_size_ok
ftf_too_small:
        mov     dx, offset fmt_msg_small
        mov     ah, 09h
        int     21h
        mov     ax, 4C04h
        int     21h

ftf_size_ok:
        ; Confirmation prompt unless /AUTOTEST
        cmp     byte ptr [fmt_flag_auto], 0
        jne     ftf_confirmed
        mov     al, fmt_drv_let
        mov     fmt_msg_wdrv, al
        mov     dx, offset fmt_msg_warn1
        mov     ah, 09h
        int     21h
        mov     ah, 01h
        int     21h
        push    ax
        mov     dx, offset fmt_msg_crlf
        mov     ah, 09h
        int     21h
        pop     ax
        and     al, 0DFh                ; uppercase
        cmp     al, 'Y'
        je      ftf_confirmed
        mov     ax, 4C05h
        int     21h

ftf_confirmed:
        mov     al, fmt_drv_let
        mov     fmt_msg_fdrv, al
        mov     dx, offset fmt_msg_fmt
        mov     ah, 09h
        int     21h

        ; Compute FAT32 geometry (SecPerClus, FATSz32, CountOfClusters)
        call    fmt_compute_bpb
        jnc     ftf_bpb_ok
ftf_fatal_io_j1:
        jmp     ftf_fatal_io
ftf_bpb_ok:

        ; Generate volume serial & DOS timestamp
        call    fmt_gen_serial_time

        ; Build 512-byte VBR and 512-byte FSInfo in memory
        call    fmt_build_vbr_fsi

        ; Flush DOS buffers
        mov     ah, 0Dh
        int     21h

        ; Allow raw I/O on unformatted hard disk partitions (IOCTL 0847h)
        mov     byte ptr [fmt_dac], 0
        mov     byte ptr [fmt_dac + 1], 1
        mov     ax, 440Dh
        mov     bl, fmt_drv_num
        mov     cx, 0847h
        mov     dx, offset fmt_dac
        int     21h

        ; Acquire Level 0 volume lock (440Dh 484Ah)
        mov     byte ptr [fmt_locked], 0
        mov     ax, 440Dh
        mov     bl, fmt_drv_num
        mov     bh, 0
        mov     cx, 484Ah
        xor     dx, dx
        int     21h
        jc      ftf_nolock
        mov     byte ptr [fmt_locked], 1
ftf_nolock:

        ; Install fake FAT32 BPB into BDS via 440Dh 4840h so 7305h works even
        ; on previously unformatted or FAT16 partitions!
        mov     byte ptr [fmt_devp], 05h ; INSTALL_FAKE_BPB | TRACKLAYOUT_IS_GOOD
        mov     byte ptr [fmt_devp + 1], 5 ; DEV_HARDDISK
        mov     word ptr [fmt_devp + 2], 1 ; non-removable
        mov     word ptr [fmt_devp + 4], 1024
        mov     byte ptr [fmt_devp + 6], 0
        mov     si, offset fmt_vbr_buf + 0Bh
        mov     di, offset fmt_devp + 7
        mov     cx, 53
        rep     movsb
        mov     word ptr [fmt_devp + 60], 0 ; DP_TRACKTABLEENTRIES = 0
        mov     ax, 440Dh
        mov     bl, fmt_drv_num
        mov     cx, 4840h
        mov     dx, offset fmt_devp
        int     21h

        ; Write reserved area (sectors 0..31):
        ; First zero sectors 0..31 (4 x 8 sectors)
        xor     ax, ax
        xor     dx, dx
        mov     cx, 32
        xor     bx, bx
        call    fmt_zero_sectors
        jc      ftf_fatal_io_j2

        ; Write primary VBR (sec 0), FSInfo (sec 1), backup VBR (sec 6), backup FSInfo (sec 7)
        mov     si, offset fmt_vbr_buf
        xor     ax, ax
        xor     dx, dx
        call    fmt_write_one_sec
        jc      ftf_fatal_io_j2

        mov     si, offset fmt_fsi_buf
        mov     ax, 1
        xor     dx, dx
        call    fmt_write_one_sec
        jc      ftf_fatal_io_j2

        mov     si, offset fmt_vbr_buf
        mov     ax, 6
        xor     dx, dx
        call    fmt_write_one_sec
        jc      ftf_fatal_io_j2

        mov     si, offset fmt_fsi_buf
        mov     ax, 7
        xor     dx, dx
        call    fmt_write_one_sec
        jc      ftf_fatal_io_j2

        ; Zero FAT1 and FAT2 (2 * FATSz32 sectors starting at RsvdSecCnt = 32)
        mov     ax, fmt_fatsz_lo
        mov     dx, fmt_fatsz_hi
        shl     ax, 1
        rcl     dx, 1                   ; DX:AX = 2 * FATSz32
        mov     cx, ax
        mov     bx, dx                  ; BX:CX = count
        mov     ax, fmt_rsvd            ; start = 32
        xor     dx, dx
        call    fmt_zero_sectors
        jc      ftf_fatal_io_j2

        ; Zero root directory cluster 2 (SecPerClus sectors at fmt_datasec)
        mov     ax, fmt_datasec_lo
        mov     dx, fmt_datasec_hi
        xor     ch, ch
        mov     cl, fmt_spc
        xor     bx, bx
        call    fmt_zero_sectors
        jnc     ftf_zero_root_ok
ftf_fatal_io_j2:
        jmp     ftf_fatal_io
ftf_zero_root_ok:

        ; Write FAT1 sector 0 and FAT2 sector 0 with FAT[0..2]
        ; FAT[0]=0FFFFFF8h, FAT[1]=0FFFFFFFh, FAT[2]=0FFFFFFFh
        mov     word ptr [fmt_zero_buf + 0], 0FFF8h
        mov     word ptr [fmt_zero_buf + 2], 00FFFh
        mov     word ptr [fmt_zero_buf + 4], 0FFFFh
        mov     word ptr [fmt_zero_buf + 6], 00FFFh
        mov     word ptr [fmt_zero_buf + 8], 0FFFFh
        mov     word ptr [fmt_zero_buf + 10], 00FFFh

        mov     si, offset fmt_zero_buf
        mov     ax, fmt_rsvd
        xor     dx, dx
        call    fmt_write_one_sec
        jc      ftf_fatal_io_j3

        mov     si, offset fmt_zero_buf
        mov     ax, fmt_rsvd
        xor     dx, dx
        add     ax, fmt_fatsz_lo
        adc     dx, fmt_fatsz_hi
        call    fmt_write_one_sec
        jnc     ftf_fat0_ok
ftf_fatal_io_j3:
        jmp     ftf_fatal_io
ftf_fat0_ok:

        ; Restore fmt_zero_buf[0..11] to zeros
        xor     ax, ax
        mov     di, offset fmt_zero_buf
        mov     cx, 6
        rep     stosw

        ; If non-empty volume label specified (/V:label), write root dir volume label entry
        cmp     byte ptr [fmt_vol_set], 0
        je      ftf_no_volent
        mov     si, offset fmt_vol_label
        mov     di, offset fmt_zero_buf
        mov     cx, 11
        rep     movsb
        mov     byte ptr [fmt_zero_buf + 11], 08h ; ATTR_VOLUME_ID
        mov     ax, fmt_dos_time
        mov     word ptr [fmt_zero_buf + 22], ax
        mov     ax, fmt_dos_date
        mov     word ptr [fmt_zero_buf + 24], ax
        mov     si, offset fmt_zero_buf
        mov     ax, fmt_datasec_lo
        mov     dx, fmt_datasec_hi
        call    fmt_write_one_sec
        jc      ftf_fatal_io_j3
        ; Re-zero fmt_zero_buf[0..31]
        xor     ax, ax
        mov     di, offset fmt_zero_buf
        mov     cx, 16
        rep     stosw
ftf_no_volent:

        ; Clear RETURN_FAKE_BPB in BDS (440Dh 4840h SpecialFunctions=04h)
        mov     byte ptr [fmt_devp], 04h
        mov     ax, 440Dh
        mov     bl, fmt_drv_num
        mov     cx, 4840h
        mov     dx, offset fmt_devp
        int     21h

        ; Update Media ID in BDS (440Dh 4846h)
        mov     word ptr [fmt_mid_level], 0
        mov     ax, fmt_serial_lo
        mov     fmt_mid_ser_lo, ax
        mov     ax, fmt_serial_hi
        mov     fmt_mid_ser_hi, ax
        mov     si, offset fmt_vbr_buf + 47h
        mov     di, offset fmt_mid_label
        mov     cx, 11
        rep     movsb
        mov     ax, 440Dh
        mov     bl, fmt_drv_num
        mov     cx, 4846h
        mov     dx, offset fmt_mid_level
        int     21h

        ; Rebuild kernel DPB from our 53-byte FAT32 BPB (INT 21h AX=7304h Func 1)
        mov     word ptr [fmt_setdpb], 18h
        mov     word ptr [fmt_setdpb + 2], 0
        mov     word ptr [fmt_setdpb_fn], 1
        mov     word ptr [fmt_setdpb_fn + 2], 0
        mov     word ptr [fmt_setdpb_p2], offset fmt_vbr_buf + 0Bh
        mov     word ptr [fmt_setdpb_p2 + 2], ds
        mov     ax, 7304h
        mov     dl, fmt_drv_num
        mov     cx, 18h
        mov     di, offset fmt_setdpb
        int     21h

        ; Sync DPB + FSInfo free count & next free (INT 21h AX=7304h Func 0)
        mov     word ptr [fmt_setdpb_fn], 0
        mov     ax, fmt_free_lo
        mov     word ptr [fmt_setdpb_p1], ax
        mov     ax, fmt_free_hi
        mov     word ptr [fmt_setdpb_p1 + 2], ax
        mov     word ptr [fmt_setdpb_p2], 3
        mov     word ptr [fmt_setdpb_p2 + 2], 0
        mov     ax, 7304h
        mov     dl, fmt_drv_num
        mov     cx, 18h
        mov     di, offset fmt_setdpb
        int     21h

        ; Force media re-read cleanly (INT 21h AX=7304h Func 2) & unlock
        mov     word ptr [fmt_setdpb_fn], 2
        mov     ax, 7304h
        mov     dl, fmt_drv_num
        mov     cx, 18h
        mov     di, offset fmt_setdpb
        int     21h

        call    fmt_unlock

        mov     ah, 0Dh
        int     21h

        ; Trigger fresh BPB build into kernel DPB via 7302h
        mov     ax, 7302h
        mov     dl, fmt_drv_num
        mov     cx, 63
        mov     di, offset fmt_extdpb
        mov     word ptr [di], 61
        int     21h

        ; Print Format complete.
        mov     dx, offset fmt_msg_done
        mov     ah, 09h
        int     21h

        ; Optional /S: transfer IO.SYS, MSDOS.SYS, COMMAND.COM
        cmp     byte ptr [fmt_flag_sys], 0
        je      ftf_print_report
        call    fmt_transfer_sys
        jc      ftf_sys_warn
        mov     dx, offset fmt_msg_sysok
        mov     ah, 09h
        int     21h
        jmp     short ftf_print_report
ftf_sys_warn:
        mov     dx, offset fmt_msg_syserr
        mov     ah, 09h
        int     21h

ftf_print_report:
        ; Re-query free clusters via 7303h so report reflects /S files if copied
        mov     dx, offset fmt_msg_crlf
        mov     ah, 09h
        int     21h

        ; Print total bytes = fmt_nclus * fmt_bpc (48-bit)
        mov     ax, fmt_nclus_lo
        mov     dx, fmt_nclus_hi
        mov     bx, fmt_bpc
        call    fmt_mul32_16            ; CX:DX:AX = 48-bit bytes
        call    fmt_print_u48
        mov     dx, offset fmt_msg_tot
        mov     ah, 09h
        int     21h

        ; Print available bytes = fmt_free * fmt_bpc
        mov     ax, fmt_free_lo
        mov     dx, fmt_free_hi
        mov     bx, fmt_bpc
        call    fmt_mul32_16
        call    fmt_print_u48
        mov     dx, offset fmt_msg_avail
        mov     ah, 09h
        int     21h

        ; Print bytes per allocation unit
        mov     ax, fmt_bpc
        xor     dx, dx
        xor     cx, cx
        call    fmt_print_u48
        mov     dx, offset fmt_msg_bpc
        mov     ah, 09h
        int     21h

        ; Print allocation units available
        mov     ax, fmt_free_lo
        mov     dx, fmt_free_hi
        xor     cx, cx
        call    fmt_print_u48
        mov     dx, offset fmt_msg_clus
        mov     ah, 09h
        int     21h

        ; Print Volume Serial Number XXXX-XXXX
        mov     dx, offset fmt_msg_ser
        mov     ah, 09h
        int     21h
        mov     ax, fmt_serial_hi
        call    fmt_print_hex16
        mov     dl, '-'
        mov     ah, 02h
        int     21h
        mov     ax, fmt_serial_lo
        call    fmt_print_hex16
        mov     dx, offset fmt_msg_crlf
        mov     ah, 09h
        int     21h

        mov     ax, 4C00h
        int     21h

ftf_fatal_io:
        call    fmt_unlock
        mov     dx, offset fmt_msg_ioerr
        mov     ah, 09h
        int     21h
        mov     ax, 4C04h
        int     21h
FMT_TRY_FAT32   endp

;------------------------------------------------------------------------------
; fmt_unlock: Release Level 0 lock if held
;------------------------------------------------------------------------------
fmt_unlock      proc    near
        cmp     byte ptr [fmt_locked], 0
        je      fmu_ret
        mov     byte ptr [fmt_locked], 0
        mov     ax, 440Dh
        mov     bl, fmt_drv_num
        mov     cx, 486Ah
        int     21h
fmu_ret:
        ret
fmt_unlock      endp

;------------------------------------------------------------------------------
; fmt_parse_cmdline
; Reads PSP:0080h command tail. Returns CF=0 on success, CF=1 if legacy-only
; floppy/FS switch forces fallback to legacy FORMAT.
;------------------------------------------------------------------------------
fmt_parse_cmdline proc  near
        push    ds
        mov     ds, PSP_Segment
        assume  ds:nothing
        xor     ch, ch
        mov     cl, byte ptr ds:[80h]
        mov     si, 81h
        ; Copy command line into es:fmt_zero_buf (safe temp up to 127 bytes)
        mov     di, offset fmt_zero_buf
        cmp     cl, 127
        jbe     fpc_cl_ok
        mov     cl, 127
fpc_cl_ok:
        cld
        rep     movsb
        xor     al, al
        stosb
        pop     ds
        assume  ds:data

        mov     si, offset fmt_zero_buf
fpc_skip:
        lodsb
        or      al, al
        jz      fpc_done_j
        cmp     al, 0Dh
        je      fpc_done_j
        cmp     al, ' '
        je      fpc_skip
        cmp     al, 9
        je      fpc_skip

        cmp     al, '/'
        je      fpc_switch
        cmp     al, '-'
        je      fpc_switch

        ; Check for drive letter "X:"
        mov     ah, al
        and     ah, 0DFh
        cmp     ah, 'A'
        jb      fpc_skip_tok
        cmp     ah, 'Z'
        ja      fpc_skip_tok
        cmp     byte ptr [si], ':'
        jne     fpc_skip_tok
        mov     fmt_drv_let, ah
        sub     ah, 'A' - 1
        mov     fmt_drv_num, ah
        inc     si
        jmp     short fpc_skip

fpc_done_j:
        jmp     fpc_done

fpc_skip_tok:
        lodsb
        or      al, al
        jz      fpc_done_j
        cmp     al, 0Dh
        je      fpc_done_j
        cmp     al, ' '
        je      fpc_skip
        cmp     al, 9
        je      fpc_skip
        cmp     al, '/'
        je      fpc_switch
        jmp     short fpc_skip_tok

fpc_switch:
        lodsb
        or      al, al
        jz      fpc_done_j
        and     al, 0DFh                ; uppercase first switch char
        cmp     al, 'S'
        je      fpc_sw_s
        cmp     al, 'Q'
        je      fpc_sw_q
        cmp     al, 'U'
        je      fpc_sw_u
        cmp     al, 'V'
        je      fpc_sw_v
        cmp     al, 'A'
        je      fpc_sw_a
        cmp     al, 'F'
        je      fpc_sw_f
        ; Legacy floppy-specific switches (/1 /4 /8 /B /T /N /C) -> fallback
        jmp     fpc_legacy

fpc_sw_s:
        mov     byte ptr [fmt_flag_sys], 1
        jmp     short fpc_skip_tok
fpc_sw_q:
        mov     byte ptr [fmt_flag_quick], 1
        jmp     short fpc_skip_tok
fpc_sw_u:
        mov     byte ptr [fmt_flag_uncond], 1
        jmp     short fpc_skip_tok
fpc_sw_a:
        ; /AUTOTEST (check next char 'U')
        mov     al, [si]
        and     al, 0DFh
        cmp     al, 'U'
        jne     fpc_skip_tok
        mov     byte ptr [fmt_flag_auto], 1
        jmp     short fpc_skip_tok

fpc_sw_v:
        mov     byte ptr [fmt_flag_vol], 1
        mov     byte ptr [fmt_vol_set], 0
        ; Reset label to 11 spaces
        mov     di, offset fmt_vol_label
        mov     cx, 11
        mov     al, ' '
        rep     stosb
        cmp     byte ptr [si], ':'
        jne     fpc_skip_tok
        inc     si
        mov     di, offset fmt_vol_label
        mov     cx, 11
fpc_vol_lp:
        mov     al, [si]
        or      al, al
        jz      fpc_done
        cmp     al, 0Dh
        je      fpc_done
        cmp     al, ' '
        je      fpc_skip_j
        cmp     al, 9
        je      fpc_skip_j
        cmp     al, '/'
        jne     fpc_vol_char
fpc_skip_j:
        jmp     fpc_skip
fpc_vol_char:
        inc     si
        cmp     cx, 0
        je      fpc_vol_lp
        ; Uppercase a-z
        cmp     al, 'a'
        jb      fpc_vol_st
        cmp     al, 'z'
        ja      fpc_vol_st
        sub     al, 20h
fpc_vol_st:
        stosb
        mov     byte ptr [fmt_vol_set], 1
        dec     cx
        jmp     short fpc_vol_lp

fpc_sw_f:
        ; Check /FS:FAT32 vs /FS:FAT16/FAT12 vs /F:<floppy>
        mov     al, [si]
        and     al, 0DFh
        cmp     al, 'S'
        jne     fpc_legacy              ; /F:<size> is floppy switch
        inc     si
        cmp     byte ptr [si], ':'
        jne     fpc_legacy
        inc     si
        ; Expect "FAT32"
        mov     al, [si]
        and     al, 0DFh
        cmp     al, 'F'
        jne     fpc_legacy
        mov     al, [si+1]
        and     al, 0DFh
        cmp     al, 'A'
        jne     fpc_legacy
        mov     al, [si+2]
        and     al, 0DFh
        cmp     al, 'T'
        jne     fpc_legacy
        cmp     byte ptr [si+3], '3'
        jne     fpc_legacy
        cmp     byte ptr [si+4], '2'
        jne     fpc_legacy
        mov     byte ptr [fmt_flag_fs32], 1
        add     si, 5
        jmp     fpc_skip_tok

fpc_legacy:
        ; Clear temp zero_buf[0..127] before returning
        mov     di, offset fmt_zero_buf
        mov     cx, 64
        xor     ax, ax
        rep     stosw
        stc
        ret

fpc_done:
        mov     di, offset fmt_zero_buf
        mov     cx, 64
        xor     ax, ax
        rep     stosw
        clc
        ret
fmt_parse_cmdline endp

;------------------------------------------------------------------------------
; fmt_compute_bpb: Standard clean-room FAT32 SecPerClus, FATSz32, CountOfClusters
;------------------------------------------------------------------------------
fmt_compute_bpb proc    near
        mov     ax, fmt_tot_lo
        mov     dx, fmt_tot_hi

        ; Select SecPerClus from standard FAT32 capacity thresholds:
        ; <= 532480 (00082000h, ~260 MB):  spc = 1 (512B)
        ; <= 16777216 (01000000h, 8 GB):   spc = 8 (4KB)
        ; <= 33554432 (02000000h, 16 GB):  spc = 16 (8KB)
        ; <= 67108864 (04000000h, 32 GB):  spc = 32 (16KB)
        ; >  67108864:                     spc = 64 (32KB)
        cmp     dx, 0008h
        jb      fcb_spc1
        ja      fcb_chk8g
        cmp     ax, 2000h
        jbe     fcb_spc1
fcb_chk8g:
        cmp     dx, 0100h
        jb      fcb_spc8
        ja      fcb_chk16g
        or      ax, ax
        jz      fcb_spc8
fcb_chk16g:
        cmp     dx, 0200h
        jb      fcb_spc16
        ja      fcb_chk32g
        or      ax, ax
        jz      fcb_spc16
fcb_chk32g:
        cmp     dx, 0400h
        jb      fcb_spc32
        ja      fcb_spc64
        or      ax, ax
        jz      fcb_spc32
fcb_spc64:
        mov     bl, 64
        jmp     short fcb_got_spc
fcb_spc32:
        mov     bl, 32
        jmp     short fcb_got_spc
fcb_spc16:
        mov     bl, 16
        jmp     short fcb_got_spc
fcb_spc8:
        mov     bl, 8
        jmp     short fcb_got_spc
fcb_spc1:
        mov     bl, 1
fcb_got_spc:
        mov     fmt_spc, bl
        xor     bh, bh
        ; fmt_bpc = spc * 512
        mov     ax, bx
        mov     cl, 9
        shl     ax, cl
        mov     fmt_bpc, ax

        ; TmpVal1 = TotSec32 - 32 (RsvdSecCnt)
        mov     ax, fmt_tot_lo
        mov     dx, fmt_tot_hi
        sub     ax, 32
        sbb     dx, 0

        ; TmpVal2 = 128 * spc + 1 (fits in 16-bit BX: 129..8193)
        mov     bx, 0
        mov     bl, fmt_spc
        mov     cl, 7
        shl     bx, cl
        inc     bx

        ; FATSz32 = (TmpVal1 + TmpVal2 - 1) / TmpVal2
        add     ax, bx
        adc     dx, 0
        sub     ax, 1
        sbb     dx, 0
        call    fmt_div32_16            ; DX:AX = FATSz32
        mov     fmt_fatsz_lo, ax
        mov     fmt_fatsz_hi, dx

fcb_verify_fatsz:
        ; DataSec = RsvdSecCnt + 2 * FATSz32
        mov     ax, fmt_fatsz_lo
        mov     dx, fmt_fatsz_hi
        shl     ax, 1
        rcl     dx, 1
        add     ax, 32
        adc     dx, 0
        mov     fmt_datasec_lo, ax
        mov     fmt_datasec_hi, dx

        ; TotalDataSectors = TotSec32 - DataSec
        mov     ax, fmt_tot_lo
        mov     dx, fmt_tot_hi
        sub     ax, fmt_datasec_lo
        sbb     dx, fmt_datasec_hi
        jc      fcb_fail

        ; CountOfClusters = TotalDataSectors / spc
        xor     bh, bh
        mov     bl, fmt_spc
        call    fmt_div32_16
        mov     fmt_nclus_lo, ax
        mov     fmt_nclus_hi, dx

        ; Check FAT capacity: ((nclus + 2) + 127) / 128 <= FATSz32
        add     ax, 129
        adc     dx, 0
        mov     bx, 128
        call    fmt_div32_16            ; DX:AX = required FAT sectors
        cmp     dx, fmt_fatsz_hi
        ja      fcb_bump_fat
        jb      fcb_fat_ok
        cmp     ax, fmt_fatsz_lo
        jbe     fcb_fat_ok
fcb_bump_fat:
        add     fmt_fatsz_lo, 1
        adc     fmt_fatsz_hi, 0
        jmp     short fcb_verify_fatsz

fcb_fat_ok:
        ; Must have >= 65525 clusters (FAT32 spec)
        cmp     word ptr [fmt_nclus_hi], 0
        ja      fcb_cnt_ok
        cmp     word ptr [fmt_nclus_lo], 65525
        jb      fcb_fail
fcb_cnt_ok:
        ; Free clusters = CountOfClusters - 1 (root cluster 2 allocated)
        mov     ax, fmt_nclus_lo
        mov     dx, fmt_nclus_hi
        sub     ax, 1
        sbb     dx, 0
        mov     fmt_free_lo, ax
        mov     fmt_free_hi, dx
        clc
        ret
fcb_fail:
        stc
        ret
fmt_compute_bpb endp

;------------------------------------------------------------------------------
; fmt_gen_serial_time: Compute volume serial and packed DOS date/time
;------------------------------------------------------------------------------
fmt_gen_serial_time proc near
        mov     ah, 2Ah                 ; Get Date: CX=year, DH=mon, DL=day
        int     21h
        push    cx
        push    dx
        ; Packed DOS date: ((year-1980)<<9) | (mon<<5) | day
        sub     cx, 1980
        mov     ax, cx
        mov     cl, 9
        shl     ax, cl
        xor     bh, bh
        mov     bl, dh
        mov     cl, 5
        shl     bx, cl
        or      ax, bx
        xor     bh, bh
        mov     bl, dl
        or      ax, bx
        mov     fmt_dos_date, ax

        mov     ah, 2Ch                 ; Get Time: CH=hr, CL=min, DH=sec, DL=1/100
        int     21h
        ; Packed DOS time: (hr<<11) | (min<<5) | (sec>>1)
        xor     ax, ax
        mov     al, ch
        mov     bx, ax
        push    cx
        mov     cl, 11
        shl     bx, cl
        pop     cx
        xor     ax, ax
        mov     al, cl
        push    cx
        mov     cl, 5
        shl     ax, cl
        or      bx, ax
        mov     al, dh
        shr     al, 1
        xor     ah, ah
        or      bx, ax
        mov     fmt_dos_time, bx
        pop     cx

        ; Volume serial: hi = (DH<<8|DL) + year, lo = (CH<<8|CL) + (mon<<8|day)
        pop     bx                      ; BX = mon<<8 | day
        pop     ax                      ; AX = year
        add     ax, dx
        mov     fmt_serial_hi, ax
        mov     ax, cx
        add     ax, bx
        mov     fmt_serial_lo, ax
        ret
fmt_gen_serial_time endp

;------------------------------------------------------------------------------
; fmt_build_vbr_fsi: Populate fmt_vbr_buf (512B) and fmt_fsi_buf (512B)
;------------------------------------------------------------------------------
fmt_build_vbr_fsi proc near
        cld
        ; Copy 512-byte clean-room BOOT32.INC template into fmt_vbr_buf
        mov     si, offset fmt_boot_tmpl
        mov     di, offset fmt_vbr_buf
        mov     cx, 256
        rep     movsw

        ; Populate FAT32 BPB fields in fmt_vbr_buf
        mov     word ptr [fmt_vbr_buf + 0Bh], 512
        mov     al, fmt_spc
        mov     byte ptr [fmt_vbr_buf + 0Dh], al
        mov     ax, fmt_rsvd
        mov     word ptr [fmt_vbr_buf + 0Eh], ax
        mov     byte ptr [fmt_vbr_buf + 10h], 2 ; NumFATs
        mov     word ptr [fmt_vbr_buf + 11h], 0 ; RootEntCnt
        mov     word ptr [fmt_vbr_buf + 13h], 0 ; TotSec16
        mov     byte ptr [fmt_vbr_buf + 15h], 0F8h ; Media
        mov     word ptr [fmt_vbr_buf + 16h], 0 ; FATSz16
        mov     ax, fmt_spt
        mov     word ptr [fmt_vbr_buf + 18h], ax
        mov     ax, fmt_heads
        mov     word ptr [fmt_vbr_buf + 1Ah], ax
        mov     ax, fmt_hidd_lo
        mov     word ptr [fmt_vbr_buf + 1Ch], ax
        mov     ax, fmt_hidd_hi
        mov     word ptr [fmt_vbr_buf + 1Eh], ax
        mov     ax, fmt_tot_lo
        mov     word ptr [fmt_vbr_buf + 20h], ax
        mov     ax, fmt_tot_hi
        mov     word ptr [fmt_vbr_buf + 22h], ax
        mov     ax, fmt_fatsz_lo
        mov     word ptr [fmt_vbr_buf + 24h], ax
        mov     ax, fmt_fatsz_hi
        mov     word ptr [fmt_vbr_buf + 26h], ax
        mov     word ptr [fmt_vbr_buf + 28h], 0 ; ExtFlags
        mov     word ptr [fmt_vbr_buf + 2Ah], 0 ; FSVer
        mov     word ptr [fmt_vbr_buf + 2Ch], 2 ; RootClus low
        mov     word ptr [fmt_vbr_buf + 2Eh], 0 ; RootClus high
        mov     word ptr [fmt_vbr_buf + 30h], 1 ; FSInfo sector
        mov     word ptr [fmt_vbr_buf + 32h], 6 ; BkBootSec
        ; Clear reserved 34h..3Fh
        xor     ax, ax
        mov     di, offset fmt_vbr_buf + 34h
        mov     cx, 6
        rep     stosw
        ; Extended boot fields 40h..59h
        mov     byte ptr [fmt_vbr_buf + 40h], 80h ; BS_DrvNum
        mov     byte ptr [fmt_vbr_buf + 41h], 0
        mov     byte ptr [fmt_vbr_buf + 42h], 29h ; BS_BootSig
        mov     ax, fmt_serial_lo
        mov     word ptr [fmt_vbr_buf + 43h], ax
        mov     ax, fmt_serial_hi
        mov     word ptr [fmt_vbr_buf + 45h], ax
        ; BS_VolLab (47h..51h): label if given, else "NO NAME    "
        cmp     byte ptr [fmt_vol_set], 0
        je      fbvf_noname
        mov     si, offset fmt_vol_label
        mov     di, offset fmt_vbr_buf + 47h
        mov     cx, 11
        rep     movsb
        jmp     short fbvf_fsid
fbvf_noname:
        ; Keep "NO NAME    " already in template
fbvf_fsid:
        ; BS_FilSysType = "FAT32   " already in template; ensure 55h AAh
        mov     word ptr [fmt_vbr_buf + 1FEh], 0AA55h

        ; Build 512-byte FSInfo sector in fmt_fsi_buf
        xor     ax, ax
        mov     di, offset fmt_fsi_buf
        mov     cx, 256
        rep     stosw
        ; LeadSig = 41615252h ("RRaA")
        mov     word ptr [fmt_fsi_buf + 000h], 5252h
        mov     word ptr [fmt_fsi_buf + 002h], 4161h
        ; StrucSig = 61417272h ("rrAa")
        mov     word ptr [fmt_fsi_buf + 1E4h], 7272h
        mov     word ptr [fmt_fsi_buf + 1E6h], 6141h
        ; Free_Count = fmt_free
        mov     ax, fmt_free_lo
        mov     word ptr [fmt_fsi_buf + 1E8h], ax
        mov     ax, fmt_free_hi
        mov     word ptr [fmt_fsi_buf + 1EAh], ax
        ; Nxt_Free = 3
        mov     word ptr [fmt_fsi_buf + 1ECh], 3
        mov     word ptr [fmt_fsi_buf + 1EEh], 0
        ; TrailSig = AA550000h
        mov     word ptr [fmt_fsi_buf + 1FCh], 0
        mov     word ptr [fmt_fsi_buf + 1FEh], 0AA55h
        ret
fmt_build_vbr_fsi endp

;------------------------------------------------------------------------------
; fmt_write_one_sec: Write 1 sector from DS:SI to LBA DX:AX via 7305h
;------------------------------------------------------------------------------
fmt_write_one_sec proc near
        mov     fmt_pkt_sec_lo, ax
        mov     fmt_pkt_sec_hi, dx
        mov     word ptr [fmt_pkt_cnt], 1
        mov     fmt_pkt_off, si
        mov     fmt_pkt_seg, ds
        mov     ax, 7305h
        mov     dl, fmt_drv_num
        mov     cx, 0FFFFh
        mov     si, 0001h
        mov     bx, offset fmt_pkt_sec_lo
        int     21h
        ret
fmt_write_one_sec endp

;------------------------------------------------------------------------------
; fmt_zero_sectors: Zero BX:CX sectors starting at LBA DX:AX in 8-sector batches
;------------------------------------------------------------------------------
fmt_zero_sectors proc   near
        mov     fmt_cur_lo, ax
        mov     fmt_cur_hi, dx
        mov     fmt_rem_lo, cx
        mov     fmt_rem_hi, bx

fzs_lp:
        mov     ax, fmt_rem_lo
        or      ax, fmt_rem_hi
        jz      fzs_ok

        ; chunk = min(8, fmt_rem)
        mov     cx, 8
        cmp     word ptr [fmt_rem_hi], 0
        ja      fzs_do
        cmp     word ptr [fmt_rem_lo], 8
        jae     fzs_do
        mov     cx, fmt_rem_lo
fzs_do:
        mov     ax, fmt_cur_lo
        mov     fmt_pkt_sec_lo, ax
        mov     ax, fmt_cur_hi
        mov     fmt_pkt_sec_hi, ax
        mov     fmt_pkt_cnt, cx
        mov     word ptr [fmt_pkt_off], offset fmt_zero_buf
        mov     fmt_pkt_seg, ds
        push    cx
        mov     ax, 7305h
        mov     dl, fmt_drv_num
        mov     cx, 0FFFFh
        mov     si, 0001h
        mov     bx, offset fmt_pkt_sec_lo
        int     21h
        pop     cx
        jc      fzs_err

        add     fmt_cur_lo, cx
        adc     fmt_cur_hi, 0
        sub     fmt_rem_lo, cx
        sbb     fmt_rem_hi, 0
        jmp     short fzs_lp
fzs_ok:
        clc
        ret
fzs_err:
        stc
        ret
fmt_zero_sectors endp

;------------------------------------------------------------------------------
; fmt_transfer_sys: Copy IO.SYS, MSDOS.SYS, COMMAND.COM from default drive root
;------------------------------------------------------------------------------
fmt_transfer_sys proc   near
        mov     byte ptr [fmt_optional], 0
        mov     word ptr [fmt_cur_attr], 27h
        mov     si, offset fmt_nm_io
        call    fmt_copy_file
        jc      fts_fail

        mov     byte ptr [fmt_optional], 0
        mov     word ptr [fmt_cur_attr], 27h
        mov     si, offset fmt_nm_dos
        call    fmt_copy_file
        jc      fts_fail

        mov     byte ptr [fmt_optional], 1
        mov     word ptr [fmt_cur_attr], 20h
        mov     si, offset fmt_nm_cmd
        call    fmt_copy_file
        jc      fts_fail

        ; Refresh free cluster count via 7303h so summary matches post-/S space
        mov     al, fmt_drv_let
        mov     byte ptr [fmt_src_path], al
        mov     byte ptr [fmt_src_path + 1], ':'
        mov     byte ptr [fmt_src_path + 2], '\'
        mov     byte ptr [fmt_src_path + 3], 0
        mov     dx, offset fmt_src_path
        mov     word ptr [fmt_extdpb + 0], 44
        mov     word ptr [fmt_extdpb + 2], 0
        mov     ax, 7303h
        mov     cx, 44
        mov     di, offset fmt_extdpb
        int     21h
        jc      fts_ok
        mov     ax, word ptr [fmt_extdpb + 0Ch]
        mov     fmt_free_lo, ax
        mov     ax, word ptr [fmt_extdpb + 0Eh]
        mov     fmt_free_hi, ax
fts_ok:
        clc
        ret
fts_fail:
        stc
        ret
fmt_transfer_sys endp

fmt_copy_file   proc    near
        cld
        ; Build src = "<curdrv>:" + filename
        mov     ah, 19h
        int     21h
        add     al, 'A'
        mov     di, offset fmt_src_path
        stosb
        mov     al, ':'
        stosb
        push    si
fcf_p1:
        lodsb
        stosb
        or      al, al
        jnz     fcf_p1
        pop     si

        ; Build dst = "<fmt_drv_let>:" + filename
        mov     di, offset fmt_dst_path
        mov     al, fmt_drv_let
        stosb
        mov     al, ':'
        stosb
fcf_p2:
        lodsb
        stosb
        or      al, al
        jnz     fcf_p2

        mov     ax, 3D00h
        mov     dx, offset fmt_src_path
        int     21h
        jnc     fcf_open_ok
        cmp     byte ptr [fmt_optional], 0
        jne     fcf_opt_ok
        jmp     fcf_fail
fcf_opt_ok:
        clc
        ret
fcf_open_ok:
        mov     fmt_src_fh, ax
        mov     ax, 5700h
        mov     bx, fmt_src_fh
        int     21h
        mov     fmt_ftime, cx
        mov     fmt_fdate, dx

        mov     ah, 3Ch
        xor     cx, cx
        mov     dx, offset fmt_dst_path
        int     21h
        jc      fcf_err_src
        mov     fmt_dst_fh, ax

fcf_lp:
        mov     ah, 3Fh
        mov     bx, fmt_src_fh
        mov     cx, 4096
        mov     dx, offset fmt_zero_buf
        int     21h
        jc      fcf_err_both
        or      ax, ax
        jz      fcf_done
        mov     cx, ax
        mov     ah, 40h
        mov     bx, fmt_dst_fh
        mov     dx, offset fmt_zero_buf
        int     21h
        jc      fcf_err_both
        cmp     ax, cx
        jne     fcf_err_both
        jmp     short fcf_lp

fcf_done:
        mov     ax, 5701h
        mov     bx, fmt_dst_fh
        mov     cx, fmt_ftime
        mov     dx, fmt_fdate
        int     21h
        mov     ah, 3Eh
        mov     bx, fmt_dst_fh
        int     21h
        mov     ah, 3Eh
        mov     bx, fmt_src_fh
        int     21h
        mov     ax, 4301h
        mov     cx, fmt_cur_attr
        mov     dx, offset fmt_dst_path
        int     21h
        clc
        ret

fcf_err_both:
        mov     ah, 3Eh
        mov     bx, fmt_dst_fh
        int     21h
fcf_err_src:
        mov     ah, 3Eh
        mov     bx, fmt_src_fh
        int     21h
fcf_fail:
        stc
        ret
fmt_copy_file   endp

;------------------------------------------------------------------------------
; Math & Formatting Helpers (pure 8086)
;------------------------------------------------------------------------------
; DX:AX / BX -> DX:AX quotient, CX remainder
fmt_div32_16    proc    near
        push    ax
        mov     ax, dx
        xor     dx, dx
        div     bx
        mov     cx, ax
        pop     ax
        div     bx
        xchg    cx, dx
        ret
fmt_div32_16    endp

; DX:AX * BX -> CX:DX:AX (48-bit unsigned product)
fmt_mul32_16    proc    near
        push    si
        push    di
        mov     si, dx                  ; save hi
        mul     bx                      ; DX:AX = lo * BX
        mov     di, ax                  ; save res_w0
        mov     cx, dx                  ; carry to w1
        mov     ax, si
        mul     bx                      ; DX:AX = hi * BX
        add     ax, cx                  ; res_w1
        adc     dx, 0                   ; res_w2
        mov     cx, dx                  ; CX = w2
        mov     dx, ax                  ; DX = w1
        mov     ax, di                  ; AX = w0
        pop     di
        pop     si
        ret
fmt_mul32_16    endp

; Print unsigned 48-bit integer CX:DX:AX in decimal
fmt_print_u48   proc    near
        push    bx
        push    si
        push    di
        mov     fmt_u48_w0, ax
        mov     fmt_u48_w1, dx
        mov     fmt_u48_w2, cx
        mov     di, offset fmt_num_buf + 22
        mov     byte ptr [di], '$'
        mov     bx, 10
fpu_lp:
        xor     dx, dx
        mov     ax, fmt_u48_w2
        div     bx
        mov     fmt_u48_w2, ax
        mov     ax, fmt_u48_w1
        div     bx
        mov     fmt_u48_w1, ax
        mov     ax, fmt_u48_w0
        div     bx
        mov     fmt_u48_w0, ax
        add     dl, '0'
        dec     di
        mov     [di], dl
        mov     ax, fmt_u48_w0
        or      ax, fmt_u48_w1
        or      ax, fmt_u48_w2
        jnz     fpu_lp

        mov     dx, di
        mov     ah, 09h
        int     21h
        pop     di
        pop     si
        pop     bx
        ret
fmt_print_u48   endp

; Print 16-bit AX as 4 uppercase hex digits
fmt_print_hex16 proc    near
        push    bx
        push    cx
        push    dx
        mov     bx, ax
        mov     cx, 4
fph_lp:
        push    cx
        mov     cl, 4
        rol     bx, cl
        mov     ax, bx
        and     ax, 0Fh
        push    bx
        mov     bx, offset fmt_hex_tab
        xlat
        mov     dl, al
        mov     ah, 02h
        int     21h
        pop     bx
        pop     cx
        loop    fph_lp
        pop     dx
        pop     cx
        pop     bx
        ret
fmt_print_hex16 endp

code    ends
        end
