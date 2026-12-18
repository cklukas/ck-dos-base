; Copyright (c) 2026 C. Klukas
; SPDX-License-Identifier: MIT
;
; CHKF32.ASM -- Clean-room pure-8086 FAT32 + VFAT CHKDSK handler for CK-DOS 5.0
;
; Invoked from CHKDSK1.ASM before legacy Get_DPB (INT 21h AH=32h). Probes
; INT 21h AX=7302h; if the target drive is FAT32, validates VBR and FSInfo,
; scans FAT1 vs FAT2, walks the full 28-bit FAT32 directory tree (skipping
; and validating VFAT 0x0F LFN entries), checks file cluster chains against
; directory sizes, reports cross-linked files and lost chains as MS-DOS 5
; CHKDSK does (converting lost chains to FILEnnnn.CHK or freeing them under
; /F), repairs FSInfo / FAT2 mismatches under /F, and prints a
; 48-bit-accurate CK-DOS CHKDSK summary.
;
; A map of 2 bits per cluster, above DG + 64 KB like the FAT16 CHKDSK's
; FAT map, records which clusters a file or directory owns (1), and which
; are lost (2) or the head of a lost chain (3); the pending-directory stack
; lies above it.

        TITLE   CHKF32 - Clean-room FAT32 CHKDSK handler
        NAME    CHKF32

        include chkseg.inc

data    segment public para 'DATA'

        extrn   AllDrv:byte
        extrn   DoFix:byte
        extrn   ExitStatus:byte
        extrn   mem_size:word
        extrn   FREEMES:byte, CREATMES:byte, no_mem_arg:word

; Drive & DPB parameters
chk_drv_num     db      0
chk_num_fats    db      0
chk_spc         db      0
chk_cshift      db      0
chk_locked      db      0
chk_fsi_valid   db      0
chk_is_root     db      0
chk_lfn_active  db      0
chk_lfn_expect  db      0
chk_lfn_cksum   db      0
chk_dir_done    db      0

chk_bpc         dw      0
chk_first_fat   dw      0
chk_fsinfo_sec  dw      0
chk_bkboot_sec  dw      0
chk_rsvd_sec    dw      0
chk_fatsz_lo    dw      0
chk_fatsz_hi    dw      0
chk_data_lo     dw      0
chk_data_hi     dw      0
chk_maxc_lo     dw      0               ; max cluster number (count + 1)
chk_maxc_hi     dw      0
chk_totc_lo     dw      0               ; total data clusters (maxc - 1)
chk_totc_hi     dw      0
chk_root_lo     dw      0
chk_root_hi     dw      0
chk_serial_lo   dw      0
chk_serial_hi   dw      0
chk_vol_label   db      11 dup (' '), 0

; FSInfo values read from disk
chk_fsi_free_lo dw      0
chk_fsi_free_hi dw      0
chk_fsi_nxt_lo  dw      0
chk_fsi_nxt_hi  dw      0

; FAT scan results
chk_free_lo     dw      0
chk_free_hi     dw      0
chk_used_lo     dw      0
chk_used_hi     dw      0
chk_bad_lo      dw      0
chk_bad_hi      dw      0
chk_first_fr_lo dw      0
chk_first_fr_hi dw      0
chk_fat_diff_lo dw      0
chk_fat_diff_hi dw      0

; Directory walk tallies (count, then clusters)
chk_hid_cnt_lo  dw      0
chk_hid_cnt_hi  dw      0
chk_hid_cls_lo  dw      0
chk_hid_cls_hi  dw      0
chk_dir_cnt_lo  dw      0
chk_dir_cnt_hi  dw      0
chk_dir_cls_lo  dw      0
chk_dir_cls_hi  dw      0
chk_fil_cnt_lo  dw      0
chk_fil_cnt_hi  dw      0
chk_fil_cls_lo  dw      0
chk_fil_cls_hi  dw      0
chk_rec_cnt_lo  dw      0               ; FILEnnnn.CHK made of lost chains
chk_rec_cnt_hi  dw      0
chk_rec_cls_lo  dw      0
chk_rec_cls_hi  dw      0
chk_lfn_cnt_lo  dw      0
chk_lfn_cnt_hi  dw      0
chk_err_lost_lo dw      0               ; lost clusters
chk_err_lost_hi dw      0
chk_chains_lo   dw      0               ; lost chains
chk_chains_hi   dw      0
chk_tally_end   label   word

; Error counters
chk_err_fsi     db      0
chk_err_lfn     dw      0
chk_err_size    dw      0
chk_err_chain   dw      0
chk_any_err     db      0
chk_trunc       db      0               ; the directory stack overflowed

; Cluster map, directory stack, FAT cache state
chk_map_seg     dw      0
chk_stk_seg     dw      0
chk_stk_end     dw      0               ; stack bytes
chk_xrep        db      0               ; current chain's cross-link reported
chk_xname       dw      0               ; its 8.3 entry, 0 = root directory
chk_fdirty      db      0               ; chk_fcache_buf changed (/F)
chk_lfix        db      0               ; /F and the walk was complete
chk_head_lo     dw      0               ; lost chain being recovered
chk_head_hi     dw      0
chk_flen_lo     dw      0               ; its clusters
chk_flen_hi     dw      0
chk_fsize_lo    dw      0               ; its FILEnnnn.CHK size
chk_fsize_hi    dw      0

; Scratch variables for FAT scan & dir walk
chk_cur_sec_lo  dw      0
chk_cur_sec_hi  dw      0
chk_rem_sec_lo  dw      0
chk_rem_sec_hi  dw      0
chk_cur_cls_lo  dw      0
chk_cur_cls_hi  dw      0
chk_d_cls_lo    dw      0
chk_d_cls_hi    dw      0
chk_d_sec_lo    dw      0
chk_d_sec_hi    dw      0
chk_d_si        dw      0
chk_fcache_lo   dw      0FFFFh
chk_fcache_hi   dw      0FFFFh

chk_sp_idx      dw      0               ; directory stack depth in bytes

; DOS API packets
chk_extdpb      db      64 dup (0)
chk_pkt_sec_lo  dw      0
chk_pkt_sec_hi  dw      0
chk_pkt_cnt     dw      1
chk_pkt_off     dw      0
chk_pkt_seg     dw      0

chk_setdpb      dw      18h, 0
chk_setdpb_fn   dw      3, 0
chk_setdpb_p1   dw      0, 0
chk_setdpb_p2   dw      0, 0
                dw      0, 0, 0, 0

; 48-bit decimal printer workspace
chk_u48_w0      dw      0
chk_u48_w1      dw      0
chk_u48_w2      dw      0
chk_num_buf     db      24 dup (0)

; Sector buffers (static inside DG)
chk_sec_buf     db      512 dup (0)     ; VBR / FSInfo / directory sector
chk_fcache_buf  db      512 dup (0)     ; single-sector FAT cache for walks
chk_fat1_buf    db      2048 dup (0)    ; 4-sector FAT1 scan buffer
chk_fat2_buf    db      2048 dup (0)    ; 4-sector FAT2 compare buffer

; Messages
chk_msg_crlf    db      13,10,'$'
chk_msg_vol     db      'Volume $'
chk_msg_ser     db      'Volume Serial Number is $'
chk_msg_ioerr   db      'Error reading FAT32 disk structures.',13,10,'$'
chk_msg_badvbr  db      'Invalid FAT32 boot sector.',13,10,'$'
chk_msg_fatdiff db      'FAT1 and FAT2 differ.',13,10,'$'
chk_msg_fatfix  db      'FAT2 synchronized with FAT1.',13,10,'$'
chk_msg_fsierr  db      'FSInfo free cluster count mismatch (run CHKDSK /F to fix).',13,10,'$'
chk_msg_fsifix  db      'FSInfo free cluster count updated.',13,10,'$'
chk_msg_cherr   db      'Invalid cluster chain(s) detected.',13,10,'$'
chk_msg_szerr   db      'Allocation size mismatch(es) detected.',13,10,'$'
chk_msg_lfnerr  db      'Malformed VFAT long filename entry(s) detected.',13,10,'$'
chk_msg_nofix   db      'Errors found, F parameter not specified.',13,10,'$'

chk_msg_tot     db      ' bytes total disk space',13,10,'$'
chk_msg_in      db      ' bytes in $'
chk_msg_hid     db      ' hidden files',13,10,'$'
chk_msg_dir     db      ' directories',13,10,'$'
chk_msg_fil     db      ' user files',13,10,'$'
chk_msg_bad     db      ' bytes in bad sectors',13,10,'$'
chk_msg_avail   db      ' bytes available on disk',13,10,13,10,'$'
chk_msg_bpc     db      ' bytes in each allocation unit',13,10,'$'
chk_msg_totc    db      ' total allocation units on disk',13,10,'$'
chk_msg_frec    db      ' available allocation units on disk',13,10,'$'
chk_msg_lfnok   db      ' VFAT long filename entries verified',13,10,'$'
chk_msg_cross   db      13,10,'   Is cross linked on allocation unit $'
chk_msg_ind     db      '   $'
chk_msg_lost    db      ' lost allocation units found in $'
chk_msg_chains  db      ' chains.',13,10,'$'
chk_msg_freed   db      ' bytes disk space freed',13,10,'$'
chk_msg_wfreed  db      ' bytes disk space would be freed',13,10,'$'
chk_msg_win     db      ' bytes would be in $'
chk_msg_rec     db      ' recovered files',13,10,'$'
chk_hex_tab     db      '0123456789ABCDEF'
chk_volfcb      db      0FFh, 5 dup (0), 08h, 0, 11 dup ('?'), 25 dup (0)
chk_orph_name   db      'C:\FILE0000.CHK', 0

data    ends

code    segment public para 'CODE'

        extrn   PROMPTYN:near, PRINTF_CRLF:near
        public  CHKF32_TRY
        public  CHKF32_IS_FAT32

;==============================================================================
; CHKF32_IS_FAT32
; Input:  CS = DS = ES = DG, AllDrv = 1..26
; Output: CF = 0 if FAT32, CF = 1 otherwise. Preserves BX/CX/DX/SI/DI.
;==============================================================================
CHKF32_IS_FAT32 proc    near
        push    ax
        push    cx
        push    dx
        push    di
        push    es
        push    ds
        pop     es
        mov     dl, AllDrv
        mov     ax, 7302h
        mov     cx, 63
        mov     di, offset chk_extdpb
        mov     word ptr [di], 61
        int     21h
        jc      cif_no
        cmp     word ptr [chk_extdpb + 17], 0
        jne     cif_no
        mov     ax, word ptr [chk_extdpb + 51]
        or      ax, word ptr [chk_extdpb + 53]
        jz      cif_no
        clc
        jmp     short cif_ret
cif_no:
        stc
cif_ret:
        pop     es
        pop     di
        pop     dx
        pop     cx
        pop     ax
        ret
CHKF32_IS_FAT32 endp

;==============================================================================
; CHKF32_TRY
; Input:  CS = DS = ES = SS = DG, AllDrv = 0(default) or 1..26, DoFix = 0 or !0
; Output: CF = 1 -> NOT FAT32 (caller falls through to legacy FAT12/16 CHKDSK)
;         CF = 0 -> Handled as FAT32; ExitStatus set; caller simply returns!
;==============================================================================
CHKF32_TRY      proc    near
        push    ds
        pop     es

        ; Resolve 1-based drive number
        mov     dl, AllDrv
        or      dl, dl
        jnz     cf32_have_drv
        mov     ah, 19h
        int     21h
        inc     al
        mov     dl, al
cf32_have_drv:
        mov     chk_drv_num, dl

        ; Probe FAT32 via INT 21h AX=7302h (requires CX >= 63)
        mov     ax, 7302h
        mov     dl, chk_drv_num
        mov     cx, 63
        mov     di, offset chk_extdpb
        mov     word ptr [di], 61
        int     21h
        jc      cf32_not_fat32

        ; Check dpb_FAT_size (+17) == 0 and dpb_x_fat_size (+51) != 0
        cmp     word ptr [chk_extdpb + 17], 0
        jne     cf32_not_fat32
        mov     ax, word ptr [chk_extdpb + 51]
        or      ax, word ptr [chk_extdpb + 53]
        jz      cf32_not_fat32
        jmp     short cf32_is_fat32

cf32_not_fat32:
        stc
        ret

cf32_is_fat32:
        ; Reset counters and state
        mov     byte ptr [chk_locked], 0
        mov     byte ptr [chk_trunc], 0
        mov     byte ptr [chk_fdirty], 0
        mov     byte ptr [chk_fsi_valid], 0
        mov     byte ptr [chk_err_fsi], 0
        mov     byte ptr [chk_any_err], 0
        mov     word ptr [chk_err_lfn], 0
        mov     word ptr [chk_err_size], 0
        mov     word ptr [chk_err_chain], 0
        mov     word ptr [chk_fcache_lo], 0FFFFh
        mov     word ptr [chk_fcache_hi], 0FFFFh
        mov     word ptr [chk_sp_idx], 0

        ; Zero all 32-bit tallies (chk_free_lo .. chk_tally_end)
        cld
        mov     di, offset chk_free_lo
        mov     cx, offset chk_tally_end
        sub     cx, di
        shr     cx, 1
        xor     ax, ax
        rep     stosw

        ; Extract FAT32 geometry from ExtDPB (+02h = DPB base)
        mov     al, byte ptr [chk_extdpb + 06h] ; dpb_cluster_mask = spc - 1
        inc     al
        mov     chk_spc, al
        mov     al, byte ptr [chk_extdpb + 07h] ; dpb_cluster_shift
        mov     chk_cshift, al
        xor     ah, ah
        mov     al, chk_spc
        mov     cl, 9
        shl     ax, cl
        mov     chk_bpc, ax

        mov     ax, word ptr [chk_extdpb + 08h] ; dpb_first_FAT
        mov     chk_first_fat, ax
        mov     chk_rsvd_sec, ax
        mov     al, byte ptr [chk_extdpb + 0Ah] ; dpb_FAT_count
        mov     chk_num_fats, al

        mov     ax, word ptr [chk_extdpb + 39]  ; dpb_x_fsinfo
        mov     chk_fsinfo_sec, ax
        mov     ax, word ptr [chk_extdpb + 41]  ; dpb_x_bkboot
        mov     chk_bkboot_sec, ax

        mov     ax, word ptr [chk_extdpb + 43]  ; dpb_x_first_sec
        mov     dx, word ptr [chk_extdpb + 45]
        mov     chk_data_lo, ax
        mov     chk_data_hi, dx

        mov     ax, word ptr [chk_extdpb + 47]  ; dpb_x_max_clus (count + 1)
        mov     dx, word ptr [chk_extdpb + 49]
        mov     chk_maxc_lo, ax
        mov     chk_maxc_hi, dx
        sub     ax, 1
        sbb     dx, 0
        mov     chk_totc_lo, ax
        mov     chk_totc_hi, dx

        mov     ax, word ptr [chk_extdpb + 51]  ; dpb_x_fat_size
        mov     dx, word ptr [chk_extdpb + 53]
        mov     chk_fatsz_lo, ax
        mov     chk_fatsz_hi, dx

        mov     ax, word ptr [chk_extdpb + 55]  ; dpb_x_root_clus
        mov     dx, word ptr [chk_extdpb + 57]
        mov     chk_root_lo, ax
        mov     chk_root_hi, dx

        ; Flush DOS buffers so direct 7305h reads see latest data
        mov     ah, 0Dh
        int     21h

        call    chk_alloc_map
        jnc     cf32_have_map
        mov     dx, offset no_mem_arg   ; as the FAT16 CHKDSK
        call    PRINTF_CRLF
        mov     ExitStatus, 0FFh
        clc
        ret
cf32_have_map:

        ; 1. Read and validate VBR (sector 0)
        xor     ax, ax
        xor     dx, dx
        mov     si, offset chk_sec_buf
        mov     cx, 1
        call    chk_read_secs
        jnc     cf32_vbr_read_ok
        jmp     cf32_io_fatal
cf32_vbr_read_ok:
        cmp     word ptr [chk_sec_buf + 1FEh], 0AA55h
        jne     cf32_bad_vbr_j
        cmp     word ptr [chk_sec_buf + 0Bh], 512
        jne     cf32_bad_vbr_j
        cmp     word ptr [chk_sec_buf + 11h], 0
        jne     cf32_bad_vbr_j
        cmp     word ptr [chk_sec_buf + 16h], 0
        je      cf32_vbr_ok
cf32_bad_vbr_j:
        jmp     cf32_bad_vbr
cf32_vbr_ok:

        ; Save serial number & default VBR label
        mov     ax, word ptr [chk_sec_buf + 43h]
        mov     chk_serial_lo, ax
        mov     ax, word ptr [chk_sec_buf + 45h]
        mov     chk_serial_hi, ax
        mov     si, offset chk_sec_buf + 47h
        mov     di, offset chk_vol_label
        mov     cx, 11
        rep     movsb
        mov     byte ptr [chk_vol_label + 11], 0

        ; 2. Read and validate FSInfo sector (if present)
        mov     ax, chk_fsinfo_sec
        or      ax, ax
        jz      cf32_no_fsi
        cmp     ax, 0FFFFh
        je      cf32_no_fsi
        xor     dx, dx
        mov     si, offset chk_sec_buf
        mov     cx, 1
        call    chk_read_secs
        jc      cf32_no_fsi
        cmp     word ptr [chk_sec_buf + 000h], 5252h
        jne     cf32_fsi_bad
        cmp     word ptr [chk_sec_buf + 002h], 4161h
        jne     cf32_fsi_bad
        cmp     word ptr [chk_sec_buf + 1E4h], 7272h
        jne     cf32_fsi_bad
        cmp     word ptr [chk_sec_buf + 1E6h], 6141h
        jne     cf32_fsi_bad
        cmp     word ptr [chk_sec_buf + 1FEh], 0AA55h
        jne     cf32_fsi_bad
        mov     byte ptr [chk_fsi_valid], 1
        mov     ax, word ptr [chk_sec_buf + 1E8h]
        mov     chk_fsi_free_lo, ax
        mov     ax, word ptr [chk_sec_buf + 1EAh]
        mov     chk_fsi_free_hi, ax
        mov     ax, word ptr [chk_sec_buf + 1ECh]
        mov     chk_fsi_nxt_lo, ax
        mov     ax, word ptr [chk_sec_buf + 1EEh]
        mov     chk_fsi_nxt_hi, ax
        jmp     short cf32_no_fsi
cf32_fsi_bad:
        mov     byte ptr [chk_err_fsi], 1
cf32_no_fsi:

        ; 3. Scan FAT1 (and compare with FAT2)
        call    chk_scan_fats
        jnc     cf32_fat_ok
        jmp     cf32_io_fatal
cf32_fat_ok:

        ; Volume label as the FAT16 CHKDSK finds it (extended FCB search),
        ; then the header, ahead of the cross-links the walk reports
        mov     dx, offset chk_sec_buf
        mov     ah, 1Ah
        int     21h
        mov     al, chk_drv_num
        mov     byte ptr [chk_volfcb + 7], al
        mov     dx, offset chk_volfcb
        mov     ah, 11h
        int     21h
        or      al, al
        jnz     cf32_no_label
        mov     si, offset chk_sec_buf + 8
        mov     di, offset chk_vol_label
        mov     cx, 11
        rep     movsb
cf32_no_label:
        call    chk_print_header

        ; 4. Walk full directory tree from RootClus
        call    chk_walk_tree
        jnc     cf32_tree_ok
        jmp     cf32_io_fatal
cf32_tree_ok:

        ; 5. Lost chains (repairs only after a complete walk)
        mov     al, DoFix
        cmp     byte ptr [chk_trunc], 0
        je      cf32_lfix
        xor     al, al
cf32_lfix:
        mov     chk_lfix, al
        call    chk_find_lost
        jnc     cf32_lost_ok
        jmp     cf32_io_fatal
cf32_lost_ok:

        ; 6. Check FSInfo free cluster count accuracy
        mov     ax, chk_fsinfo_sec
        or      ax, ax
        jz      cf32_chk_fix
        cmp     ax, 0FFFFh
        je      cf32_chk_fix
        cmp     byte ptr [chk_fsi_valid], 0
        je      cf32_mark_fsi_err
        mov     ax, chk_fsi_free_lo
        cmp     ax, chk_free_lo
        jne     cf32_mark_fsi_err
        mov     ax, chk_fsi_free_hi
        cmp     ax, chk_free_hi
        je      cf32_chk_fix
cf32_mark_fsi_err:
        mov     byte ptr [chk_err_fsi], 1

cf32_chk_fix:
        ; Report & optionally fix FAT1 vs FAT2 mismatch
        mov     ax, chk_fat_diff_lo
        or      ax, chk_fat_diff_hi
        jz      cf32_chk_lost
        cmp     byte ptr [DoFix], 0
        jne     cf32_fix_fat2
        mov     dx, offset chk_msg_fatdiff
        mov     ah, 09h
        int     21h
        mov     byte ptr [chk_any_err], 1
        jmp     short cf32_chk_lost
cf32_fix_fat2:
        call    chk_sync_fat2
        jc      cf32_fat2_fail
        mov     dx, offset chk_msg_fatfix
        mov     ah, 09h
        int     21h
        jmp     short cf32_chk_lost
cf32_fat2_fail:
        mov     byte ptr [chk_any_err], 1

cf32_chk_lost:
        ; "   n lost allocation units found in m chains.", then MS-DOS's
        ; question: convert them to files, or free them
        mov     ax, chk_err_lost_lo
        or      ax, chk_err_lost_hi
        jz      cf32_chk_fsi_rep
        mov     byte ptr [chk_any_err], 1
        mov     dx, offset chk_msg_ind
        mov     ah, 09h
        int     21h
        mov     ax, chk_err_lost_lo
        mov     dx, chk_err_lost_hi
        xor     cx, cx
        call    chk_print_u48
        mov     dx, offset chk_msg_lost
        mov     ah, 09h
        int     21h
        mov     ax, chk_chains_lo
        mov     dx, chk_chains_hi
        xor     cx, cx
        call    chk_print_u48
        mov     dx, offset chk_msg_chains
        mov     ah, 09h
        int     21h
        mov     dx, offset FREEMES
        call    PROMPTYN                ; ZF = yes
        jnz     cf32_free_lost
        call    chk_recover_lost
        jmp     short cf32_lost_done
cf32_free_lost:
        call    chk_free_lost
cf32_lost_done:
        pushf
        call    chk_unlock
        popf
        jnc     cf32_chk_fsi_rep
        jmp     cf32_io_fatal

cf32_chk_fsi_rep:
        ; Report & optionally fix FSInfo mismatch
        cmp     byte ptr [chk_err_fsi], 0
        je      cf32_chk_other_errs
        cmp     byte ptr [DoFix], 0
        jne     cf32_fix_fsi
        mov     dx, offset chk_msg_fsierr
        mov     ah, 09h
        int     21h
        mov     byte ptr [chk_any_err], 1
        jmp     short cf32_chk_other_errs
cf32_fix_fsi:
        call    chk_repair_fsinfo
        jc      cf32_fsi_fail
        mov     dx, offset chk_msg_fsifix
        mov     ah, 09h
        int     21h
        jmp     short cf32_chk_other_errs
cf32_fsi_fail:
        mov     byte ptr [chk_any_err], 1

cf32_chk_other_errs:
        cmp     word ptr [chk_err_chain], 0
        je      cf32_chk_sz
        mov     dx, offset chk_msg_cherr
        mov     ah, 09h
        int     21h
        mov     byte ptr [chk_any_err], 1
cf32_chk_sz:
        cmp     word ptr [chk_err_size], 0
        je      cf32_chk_lfn
        mov     dx, offset chk_msg_szerr
        mov     ah, 09h
        int     21h
        mov     byte ptr [chk_any_err], 1
cf32_chk_lfn:
        cmp     word ptr [chk_err_lfn], 0
        je      cf32_chk_nofix_msg
        mov     dx, offset chk_msg_lfnerr
        mov     ah, 09h
        int     21h
        mov     byte ptr [chk_any_err], 1

cf32_chk_nofix_msg:
        cmp     byte ptr [chk_any_err], 0
        je      cf32_print_summary
        cmp     byte ptr [DoFix], 0
        jne     cf32_print_summary
        mov     dx, offset chk_msg_nofix
        mov     ah, 09h
        int     21h

cf32_print_summary:
        call    chk_print_report

        cmp     byte ptr [chk_any_err], 0
        je      cf32_ret_ok
        mov     ExitStatus, 0FFh
        clc
        ret
cf32_ret_ok:
        mov     ExitStatus, 0
        clc
        ret

cf32_bad_vbr:
        mov     dx, offset chk_msg_badvbr
        mov     ah, 09h
        int     21h
        mov     ExitStatus, 0FFh
        clc
        ret

cf32_io_fatal:
        call    chk_unlock
        mov     dx, offset chk_msg_ioerr
        mov     ah, 09h
        int     21h
        mov     ExitStatus, 0FFh
        clc
        ret
CHKF32_TRY      endp

;------------------------------------------------------------------------------
; chk_scan_fats: Scan FAT1 (and compare with FAT2) in 4-sector batches
;------------------------------------------------------------------------------
chk_scan_fats   proc    near
        ; Start at FAT sector offset 0, cluster 0
        mov     word ptr [chk_cur_sec_lo], 0
        mov     word ptr [chk_cur_sec_hi], 0
        mov     ax, chk_fatsz_lo
        mov     chk_rem_sec_lo, ax
        mov     ax, chk_fatsz_hi
        mov     chk_rem_sec_hi, ax
        mov     word ptr [chk_cur_cls_lo], 0
        mov     word ptr [chk_cur_cls_hi], 0

csf_batch_lp:
        ; Stop once chk_cur_cls > chk_maxc or chk_rem_sec == 0
        mov     ax, chk_rem_sec_lo
        or      ax, chk_rem_sec_hi
        jnz     csf_chk_cls
        jmp     csf_done
csf_chk_cls:
        mov     ax, chk_cur_cls_hi
        cmp     ax, chk_maxc_hi
        ja      csf_done_j
        jb      csf_do_batch
        mov     ax, chk_cur_cls_lo
        cmp     ax, chk_maxc_lo
        jbe     csf_do_batch
csf_done_j:
        jmp     csf_done

csf_do_batch:
        ; chunk = min(4, chk_rem_sec)
        mov     cx, 4
        cmp     word ptr [chk_rem_sec_hi], 0
        ja      csf_read1
        cmp     word ptr [chk_rem_sec_lo], 4
        jae     csf_read1
        mov     cx, chk_rem_sec_lo

csf_read1:
        push    cx                      ; save chunk sectors
        ; Read FAT1 chunk at first_fat + cur_sec
        mov     ax, chk_first_fat
        xor     dx, dx
        add     ax, chk_cur_sec_lo
        adc     dx, chk_cur_sec_hi
        mov     si, offset chk_fat1_buf
        call    chk_read_secs
        pop     cx
        jnc     csf_read2
        jmp     csf_err

csf_read2:
        cmp     byte ptr [chk_num_fats], 2
        jb      csf_proc
        push    cx
        mov     ax, chk_first_fat
        xor     dx, dx
        add     ax, chk_fatsz_lo
        adc     dx, chk_fatsz_hi
        add     ax, chk_cur_sec_lo
        adc     dx, chk_cur_sec_hi
        mov     si, offset chk_fat2_buf
        call    chk_read_secs
        pop     cx
        jnc     csf_proc
        jmp     csf_err

csf_proc:
        ; Process chunk * 128 FAT32 entries
        push    cx                      ; save chunk sectors
        mov     ax, cx
        mov     cl, 7
        shl     ax, cl
        mov     cx, ax                  ; CX = entries in this batch
        xor     bx, bx                  ; byte offset in buffers

csf_ent_lp:
        ; Skip entries 0 and 1, stop past max_clus
        cmp     word ptr [chk_cur_cls_hi], 0
        ja      csf_chk_max
        cmp     word ptr [chk_cur_cls_lo], 2
        jae     csf_chk_max
        jmp     csf_next_ent
csf_chk_max:
        mov     ax, chk_cur_cls_hi
        cmp     ax, chk_maxc_hi
        ja      csf_batch_end_j
        jb      csf_inspect
        mov     ax, chk_cur_cls_lo
        cmp     ax, chk_maxc_lo
        jbe     csf_inspect
csf_batch_end_j:
        jmp     csf_batch_end

csf_inspect:
        mov     ax, word ptr [chk_fat1_buf + bx]
        mov     dx, word ptr [chk_fat1_buf + bx + 2]
        and     dh, 0Fh                 ; mask to 28-bit FAT32 entry

        ; Compare with FAT2 if present
        cmp     byte ptr [chk_num_fats], 2
        jb      csf_classify
        cmp     ax, word ptr [chk_fat2_buf + bx]
        jne     csf_diff
        mov     si, word ptr [chk_fat2_buf + bx + 2]
        and     si, 0FFFh
        cmp     dx, si
        je      csf_classify
csf_diff:
        add     chk_fat_diff_lo, 1
        adc     chk_fat_diff_hi, 0

csf_classify:
        mov     si, ax
        or      si, dx
        jz      csf_is_free
        cmp     dx, 0FFFh
        jne     csf_is_used
        cmp     ax, 0FFF7h
        je      csf_is_bad
csf_is_used:
        add     chk_used_lo, 1
        adc     chk_used_hi, 0
        jmp     short csf_next_ent

csf_is_bad:
        add     chk_bad_lo, 1
        adc     chk_bad_hi, 0
        jmp     short csf_next_ent

csf_is_free:
        add     chk_free_lo, 1
        adc     chk_free_hi, 0
        mov     si, chk_first_fr_lo
        or      si, chk_first_fr_hi
        jnz     csf_next_ent
        mov     ax, chk_cur_cls_lo
        mov     chk_first_fr_lo, ax
        mov     ax, chk_cur_cls_hi
        mov     chk_first_fr_hi, ax

csf_next_ent:
        add     chk_cur_cls_lo, 1
        adc     chk_cur_cls_hi, 0
        add     bx, 4
        dec     cx
        jz      csf_batch_end
        jmp     csf_ent_lp

csf_batch_end:
        pop     cx                      ; restore chunk sectors
        add     chk_cur_sec_lo, cx
        adc     chk_cur_sec_hi, 0
        sub     chk_rem_sec_lo, cx
        sbb     chk_rem_sec_hi, 0
        jmp     csf_batch_lp

csf_done:
        ; Default next free hint to 3 if disk is 100% full
        mov     ax, chk_first_fr_lo
        or      ax, chk_first_fr_hi
        jnz     csf_ok
        mov     word ptr [chk_first_fr_lo], 3
csf_ok:
        clc
        ret
csf_err:
        stc
        ret
chk_scan_fats   endp

;------------------------------------------------------------------------------
; chk_walk_tree: Iterative walk of FAT32 directory tree starting at RootClus
;------------------------------------------------------------------------------
chk_walk_tree   proc    near
        ; Mark the root directory's chain, push RootClus onto subdir stack
        mov     ax, chk_root_lo
        mov     dx, chk_root_hi
        mov     word ptr [chk_xname], 0
        push    ax
        push    dx
        call    chk_walk_file_chain
        pop     dx
        pop     ax
        call    chk_push_dir
        mov     byte ptr [chk_is_root], 1

cwt_pop_lp:
        call    chk_pop_dir             ; DX:AX = dir start cluster
        jnc     cwt_have_dir
        clc
        ret                             ; stack empty -> finished!

cwt_have_dir:
        mov     chk_d_cls_lo, ax
        mov     chk_d_cls_hi, dx
        mov     byte ptr [chk_lfn_active], 0
        mov     byte ptr [chk_dir_done], 0
        mov     cx, 0                   ; safety hop count

cwt_clus_lp:
        ; Validate current directory cluster (2 <= clus <= max_clus)
        mov     ax, chk_d_cls_lo
        mov     dx, chk_d_cls_hi
        call    chk_is_valid_clus
        jnc     cwt_clus_valid
        inc     word ptr [chk_err_chain]
        jmp     cwt_dir_finished

cwt_clus_valid:
        inc     cx
        cmp     cx, 16384               ; loop guard
        jbe     cwt_count_clus
        inc     word ptr [chk_err_chain]
        jmp     cwt_dir_finished

cwt_count_clus:
        cmp     byte ptr [chk_is_root], 0
        jne     cwt_skip_dir_tally
        add     chk_dir_cls_lo, 1
        adc     chk_dir_cls_hi, 0
cwt_skip_dir_tally:

        ; If we already hit 00h end-of-dir, still walk remaining clusters to tally them
        cmp     byte ptr [chk_dir_done], 0
        jne     cwt_next_clus

        ; Convert cluster DX:AX to starting sector
        push    cx
        call    chk_clus_to_sec         ; DX:AX = start sector
        mov     chk_d_sec_lo, ax
        mov     chk_d_sec_hi, dx
        xor     ch, ch
        mov     cl, chk_spc

cwt_sec_lp:
        push    cx
        mov     ax, chk_d_sec_lo
        mov     dx, chk_d_sec_hi
        mov     si, offset chk_sec_buf
        mov     cx, 1
        call    chk_read_secs
        pop     cx
        jnc     cwt_scan_sec
        pop     cx
        stc
        ret

cwt_scan_sec:
        push    cx
        call    chk_scan_dir_sector
        pop     cx
        cmp     byte ptr [chk_dir_done], 0
        jne     cwt_sec_break
        add     chk_d_sec_lo, 1
        adc     chk_d_sec_hi, 0
        loop    cwt_sec_lp
cwt_sec_break:
        pop     cx

cwt_next_clus:
        ; Follow FAT32 chain to next cluster of this directory
        push    cx
        mov     ax, chk_d_cls_lo
        mov     dx, chk_d_cls_hi
        call    chk_read_fat_entry      ; DX:AX = next cluster
        pop     cx
        jc      cwt_io_err
        ; Check EOC (>= 0FFFFFF8h)
        cmp     dx, 0FFFh
        jne     cwt_cont_dir
        cmp     ax, 0FFF8h
        jae     cwt_dir_finished
cwt_cont_dir:
        mov     chk_d_cls_lo, ax
        mov     chk_d_cls_hi, dx
        jmp     cwt_clus_lp

cwt_dir_finished:
        mov     byte ptr [chk_is_root], 0
        jmp     cwt_pop_lp

cwt_io_err:
        stc
        ret
chk_walk_tree   endp

;------------------------------------------------------------------------------
; chk_scan_dir_sector: Inspect 16 x 32-byte entries in chk_sec_buf
;------------------------------------------------------------------------------
chk_scan_dir_sector proc near
        mov     si, offset chk_sec_buf
        mov     cx, 16

csds_lp:
        mov     chk_d_si, si
        mov     al, byte ptr [si]
        or      al, al
        jnz     csds_not_end
        mov     byte ptr [chk_dir_done], 1
        ret

csds_not_end:
        cmp     al, 0E5h
        jne     csds_not_del
        mov     byte ptr [chk_lfn_active], 0
        jmp     csds_next

csds_not_del:
        mov     ah, byte ptr [si + 11]  ; attribute byte
        cmp     ah, 0Fh                 ; VFAT LFN entry?
        jne     csds_not_lfn

        ; Validate VFAT LFN entry (ord, checksum, sequence)
        test    al, 40h                 ; last (first on disk) LFN entry?
        jz      csds_lfn_cont
        and     al, 3Fh
        cmp     al, 1
        jb      csds_lfn_bad
        cmp     al, 20
        ja      csds_lfn_bad
        dec     al
        mov     chk_lfn_expect, al
        mov     al, byte ptr [si + 13]
        mov     chk_lfn_cksum, al
        mov     byte ptr [chk_lfn_active], 1
        add     chk_lfn_cnt_lo, 1
        adc     chk_lfn_cnt_hi, 0
        jmp     csds_next

csds_lfn_cont:
        cmp     byte ptr [chk_lfn_active], 0
        je      csds_lfn_bad
        cmp     al, chk_lfn_expect
        jne     csds_lfn_bad
        mov     bl, byte ptr [si + 13]
        cmp     bl, chk_lfn_cksum
        jne     csds_lfn_bad
        dec     byte ptr [chk_lfn_expect]
        add     chk_lfn_cnt_lo, 1
        adc     chk_lfn_cnt_hi, 0
        jmp     csds_next

csds_lfn_bad:
        inc     word ptr [chk_err_lfn]
        mov     byte ptr [chk_lfn_active], 0
        jmp     csds_next

csds_not_lfn:
        ; Volume label (attr & 08h)?
        test    ah, 08h
        jz      csds_normal
        mov     byte ptr [chk_lfn_active], 0
        jmp     csds_next

csds_normal:
        ; Skip '.' and '..' entries
        cmp     byte ptr [si], '.'
        jne     csds_chk_lfn_pair
        mov     byte ptr [chk_lfn_active], 0
        jmp     csds_next

csds_chk_lfn_pair:
        ; If LFN run preceded this 8.3 entry, verify expect==0 and checksum matches
        cmp     byte ptr [chk_lfn_active], 0
        je      csds_lfn_paired_ok
        mov     byte ptr [chk_lfn_active], 0
        cmp     byte ptr [chk_lfn_expect], 0
        jne     csds_lfn_pair_bad
        call    chk_vfat_cksum          ; AL = checksum of DS:SI[0..10]
        cmp     al, chk_lfn_cksum
        je      csds_lfn_paired_ok
csds_lfn_pair_bad:
        inc     word ptr [chk_err_lfn]

csds_lfn_paired_ok:
        ; Extract 28-bit start cluster
        mov     ax, word ptr [si + 26]  ; lo
        mov     dx, word ptr [si + 20]  ; hi
        and     dh, 0Fh

        ; Subdirectory or file?
        test    byte ptr [si + 11], 10h
        jz      csds_is_file

        ; Subdirectory: count it, mark its chain and push it, unless its
        ; first cluster is already marked (a cross-link or a loop)
        add     chk_dir_cnt_lo, 1
        adc     chk_dir_cnt_hi, 0
        mov     bx, ax
        or      bx, dx
        jz      csds_next
        call    chk_map_get
        push    bx
        push    ax
        push    dx
        call    csds_walk
        pop     dx
        pop     ax
        pop     bx
        or      bl, bl
        jnz     csds_next
        call    chk_push_dir
        jmp     short csds_next

csds_is_file:
        ; Walk file's 28-bit cluster chain -> DX:AX = chain clusters
        call    csds_walk

        ; Verify file_size vs cluster count: expected = (size + bpc - 1) / bpc
        push    ax
        push    dx
        mov     ax, word ptr [si + 28]
        mov     dx, word ptr [si + 30]
        mov     bx, ax
        or      bx, dx
        jz      csds_exp_zero
        mov     bx, chk_bpc
        add     ax, bx
        adc     dx, 0
        sub     ax, 1
        sbb     dx, 0
        push    cx
        call    chk_div32_16            ; DX:AX = expected clusters
        pop     cx
        jmp     short csds_cmp_sz
csds_exp_zero:
        xor     ax, ax
        xor     dx, dx
csds_cmp_sz:
        pop     bx                      ; actual_hi
        pop     di                      ; actual_lo
        cmp     ax, di
        jne     csds_sz_bad
        cmp     dx, bx
        je      csds_tally_file
csds_sz_bad:
        inc     word ptr [chk_err_size]

csds_tally_file:
        ; Hidden/System (attr & 06h) vs normal user file
        test    byte ptr [si + 11], 06h
        jz      csds_user_file
        add     chk_hid_cnt_lo, 1
        adc     chk_hid_cnt_hi, 0
        add     chk_hid_cls_lo, di
        adc     chk_hid_cls_hi, bx
        jmp     short csds_next
csds_user_file:
        add     chk_fil_cnt_lo, 1
        adc     chk_fil_cnt_hi, 0
        add     chk_fil_cls_lo, di
        adc     chk_fil_cls_hi, bx

csds_next:
        mov     si, chk_d_si
        add     si, 32
        dec     cx
        jz      csds_ret
        jmp     csds_lp
csds_ret:
        ret

; Walk the chain DX:AX of the entry at SI -> DX:AX = its clusters
csds_walk:
        mov     chk_xname, si
        push    cx
        push    si
        call    chk_walk_file_chain
        pop     si
        pop     cx
        ret
chk_scan_dir_sector endp

;------------------------------------------------------------------------------
; chk_walk_file_chain: Input DX:AX = start cluster; Output DX:AX = cluster count
;------------------------------------------------------------------------------
chk_walk_file_chain proc near
        mov     bx, ax
        or      bx, dx
        jnz     cwfc_start
        xor     ax, ax
        xor     dx, dx
        ret
cwfc_start:
        xor     si, si                  ; count_lo
        xor     di, di                  ; count_hi
        mov     byte ptr [chk_xrep], 0
cwfc_lp:
        call    chk_is_valid_clus
        jc      cwfc_bad
        call    chk_mark
        add     si, 1
        adc     di, 0
        ; Guard against cycles (> total clusters)
        cmp     di, chk_totc_hi
        ja      cwfc_bad
        jb      cwfc_next
        cmp     si, chk_totc_lo
        ja      cwfc_bad
cwfc_next:
        push    si
        push    di
        call    chk_read_fat_entry
        pop     di
        pop     si
        jc      cwfc_bad
        cmp     dx, 0FFFh
        jne     cwfc_lp
        cmp     ax, 0FFF8h
        jb      cwfc_bad                ; 0FFF0h..0FFF7h (reserved/bad) inside chain!
        mov     ax, si
        mov     dx, di
        ret
cwfc_bad:
        inc     word ptr [chk_err_chain]
        mov     ax, si
        mov     dx, di
        ret
chk_walk_file_chain endp

;------------------------------------------------------------------------------
; chk_vfat_cksum: Compute VFAT 8.3 checksum of 11 bytes at DS:SI -> AL
;------------------------------------------------------------------------------
chk_vfat_cksum  proc    near
        push    cx
        push    si
        xor     al, al
        mov     cx, 11
cvc_lp:
        ror     al, 1
        add     al, byte ptr [si]
        inc     si
        loop    cvc_lp
        pop     si
        pop     cx
        ret
chk_vfat_cksum  endp

;------------------------------------------------------------------------------
; chk_sync_fat2: Copy FAT1 -> FAT2 in 4-sector batches under Level 0 lock
;------------------------------------------------------------------------------
chk_sync_fat2   proc    near
        call    chk_lock
        mov     word ptr [chk_cur_sec_lo], 0
        mov     word ptr [chk_cur_sec_hi], 0
        mov     ax, chk_fatsz_lo
        mov     chk_rem_sec_lo, ax
        mov     ax, chk_fatsz_hi
        mov     chk_rem_sec_hi, ax

csf2_lp:
        mov     ax, chk_rem_sec_lo
        or      ax, chk_rem_sec_hi
        jz      csf2_ok
        mov     cx, 4
        cmp     word ptr [chk_rem_sec_hi], 0
        ja      csf2_rw
        cmp     word ptr [chk_rem_sec_lo], 4
        jae     csf2_rw
        mov     cx, chk_rem_sec_lo
csf2_rw:
        push    cx
        mov     ax, chk_first_fat
        xor     dx, dx
        add     ax, chk_cur_sec_lo
        adc     dx, chk_cur_sec_hi
        mov     si, offset chk_fat1_buf
        call    chk_read_secs
        pop     cx
        jc      csf2_err

        push    cx
        mov     ax, chk_first_fat
        xor     dx, dx
        add     ax, chk_fatsz_lo
        adc     dx, chk_fatsz_hi
        add     ax, chk_cur_sec_lo
        adc     dx, chk_cur_sec_hi
        mov     si, offset chk_fat1_buf
        call    chk_write_secs
        pop     cx
        jc      csf2_err

        add     chk_cur_sec_lo, cx
        adc     chk_cur_sec_hi, 0
        sub     chk_rem_sec_lo, cx
        sbb     chk_rem_sec_hi, 0
        jmp     short csf2_lp
csf2_ok:
        call    chk_unlock
        clc
        ret
csf2_err:
        call    chk_unlock
        stc
        ret
chk_sync_fat2   endp

;------------------------------------------------------------------------------
; chk_repair_fsinfo: Rewrite FSInfo (+ backup FSInfo) and sync kernel DPB
;------------------------------------------------------------------------------
chk_repair_fsinfo proc  near
        call    chk_lock

        ; Build valid 512-byte FSInfo in chk_sec_buf
        cld
        mov     di, offset chk_sec_buf
        mov     cx, 256
        xor     ax, ax
        rep     stosw
        mov     word ptr [chk_sec_buf + 000h], 5252h
        mov     word ptr [chk_sec_buf + 002h], 4161h
        mov     word ptr [chk_sec_buf + 1E4h], 7272h
        mov     word ptr [chk_sec_buf + 1E6h], 6141h
        mov     ax, chk_free_lo
        mov     word ptr [chk_sec_buf + 1E8h], ax
        mov     ax, chk_free_hi
        mov     word ptr [chk_sec_buf + 1EAh], ax
        mov     ax, chk_first_fr_lo
        mov     word ptr [chk_sec_buf + 1ECh], ax
        mov     ax, chk_first_fr_hi
        mov     word ptr [chk_sec_buf + 1EEh], ax
        mov     word ptr [chk_sec_buf + 1FEh], 0AA55h

        ; Write primary FSInfo
        mov     ax, chk_fsinfo_sec
        xor     dx, dx
        mov     si, offset chk_sec_buf
        mov     cx, 1
        call    chk_write_secs
        jc      crf_err

        ; Write backup FSInfo at bkboot + 1 if valid
        mov     ax, chk_bkboot_sec
        or      ax, ax
        jz      crf_sync_dpb
        cmp     ax, 0FFFFh
        je      crf_sync_dpb
        inc     ax
        cmp     ax, chk_rsvd_sec
        jae     crf_sync_dpb
        xor     dx, dx
        mov     si, offset chk_sec_buf
        mov     cx, 1
        call    chk_write_secs

crf_sync_dpb:
        ; Update kernel DPB + FSInfo via INT 21h AX=7304h Func 0
        mov     word ptr [chk_setdpb], 18h
        mov     word ptr [chk_setdpb + 2], 0
        mov     word ptr [chk_setdpb_fn], 0
        mov     word ptr [chk_setdpb_fn + 2], 0
        mov     ax, chk_free_lo
        mov     word ptr [chk_setdpb_p1], ax
        mov     ax, chk_free_hi
        mov     word ptr [chk_setdpb_p1 + 2], ax
        mov     ax, chk_first_fr_lo
        mov     word ptr [chk_setdpb_p2], ax
        mov     ax, chk_first_fr_hi
        mov     word ptr [chk_setdpb_p2 + 2], ax
        mov     ax, 7304h
        mov     dl, chk_drv_num
        mov     cx, 18h
        mov     di, offset chk_setdpb
        int     21h

        call    chk_unlock
        mov     ah, 0Dh
        int     21h
        clc
        ret
crf_err:
        call    chk_unlock
        stc
        ret
chk_repair_fsinfo endp

;------------------------------------------------------------------------------
; Low-level disk & FAT cache helpers
;------------------------------------------------------------------------------
chk_lock        proc    near
        cmp     byte ptr [chk_locked], 0
        jne     cl_ret
        mov     ax, 440Dh
        mov     bl, chk_drv_num
        mov     bh, 0
        mov     cx, 484Ah
        xor     dx, dx
        int     21h
        jc      cl_ret
        mov     byte ptr [chk_locked], 1
cl_ret:
        ret
chk_lock        endp

chk_unlock      proc    near
        cmp     byte ptr [chk_locked], 0
        je      cu_ret
        mov     byte ptr [chk_locked], 0
        mov     ax, 440Dh
        mov     bl, chk_drv_num
        mov     cx, 486Ah
        int     21h
cu_ret:
        ret
chk_unlock      endp

; Read CX sectors at LBA DX:AX into DS:SI via 7305h
chk_read_secs   proc    near
        mov     chk_pkt_sec_lo, ax
        mov     chk_pkt_sec_hi, dx
        mov     chk_pkt_cnt, cx
        mov     chk_pkt_off, si
        mov     chk_pkt_seg, ds
        mov     ax, 7305h
        mov     dl, chk_drv_num
        mov     cx, 0FFFFh
        xor     si, si
        mov     bx, offset chk_pkt_sec_lo
        int     21h
        ret
chk_read_secs   endp

; Write CX sectors from DS:SI to LBA DX:AX via 7305h
chk_write_secs  proc    near
        mov     chk_pkt_sec_lo, ax
        mov     chk_pkt_sec_hi, dx
        mov     chk_pkt_cnt, cx
        mov     chk_pkt_off, si
        mov     chk_pkt_seg, ds
        mov     ax, 7305h
        mov     dl, chk_drv_num
        mov     cx, 0FFFFh
        mov     si, 0001h
        mov     bx, offset chk_pkt_sec_lo
        int     21h
        ret
chk_write_secs  endp

; Check 2 <= DX:AX <= chk_maxc -> CF=0 valid, CF=1 invalid
chk_is_valid_clus proc  near
        or      dx, dx
        jnz     civc_hi
        cmp     ax, 2
        jb      civc_bad
civc_hi:
        cmp     dx, chk_maxc_hi
        ja      civc_bad
        jb      civc_ok
        cmp     ax, chk_maxc_lo
        ja      civc_bad
civc_ok:
        clc
        ret
civc_bad:
        stc
        ret
chk_is_valid_clus endp

; Convert cluster DX:AX -> first sector DX:AX = chk_data + (clus - 2) << cshift
chk_clus_to_sec proc    near
        sub     ax, 2
        sbb     dx, 0
        xor     ch, ch
        mov     cl, chk_cshift
        jcxz    ccts_add
ccts_shl:
        shl     ax, 1
        rcl     dx, 1
        loop    ccts_shl
ccts_add:
        add     ax, chk_data_lo
        adc     dx, chk_data_hi
        ret
chk_clus_to_sec endp

; Read 28-bit FAT32 entry for cluster DX:AX -> DX:AX (using 1-sector cache)
chk_read_fat_entry proc near
        push    si
        call    chk_fat_sector
        jc      crfe_ret
        mov     ax, [si]
        mov     dx, [si + 2]
        and     dh, 0Fh
crfe_ret:
        pop     si
        ret
chk_read_fat_entry endp

; Under /F after a complete walk, set the FAT entry of cluster DX:AX to
; CX:BX in the cache (written to every FAT by chk_flush_fat).  Preserves
; AX, DX.  CF=1: I/O error.
chk_write_fat_entry proc near
        cmp     byte ptr [chk_lfix], 0
        je      cwfe_ret                ; CF=0
        push    ax
        push    dx
        push    si
        push    ax
        push    bx
        push    cx
        push    dx
        call    chk_lock
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        call    chk_fat_sector
        jc      cwfe_pop
        mov     [si], bx
        mov     ax, [si + 2]
        and     ax, 0F000h              ; the reserved top 4 bits stay
        or      ax, cx
        mov     [si + 2], ax
        mov     byte ptr [chk_fdirty], 1
cwfe_pop:
        pop     si
        pop     dx
        pop     ax
cwfe_ret:
        ret
chk_write_fat_entry endp

; DX:AX = cluster -> SI -> its entry in chk_fcache_buf, which holds its
; FAT1 sector (the sector held before is written back first if changed).
; CF=1: I/O error.  Preserves BX, CX.
chk_fat_sector  proc    near
        push    bx
        push    cx
        mov     si, ax
        and     si, 7Fh
        shl     si, 1
        shl     si, 1
        add     si, offset chk_fcache_buf
        mov     cx, 7
cfs_shr:
        shr     dx, 1
        rcr     ax, 1
        loop    cfs_shr
        add     ax, chk_first_fat
        adc     dx, 0
        cmp     ax, chk_fcache_lo
        jne     cfs_miss
        cmp     dx, chk_fcache_hi
        je      cfs_ret                 ; CF=0
cfs_miss:
        call    chk_flush_fat
        jc      cfs_ret
        push    si
        push    ax
        push    dx
        mov     si, offset chk_fcache_buf
        mov     cx, 1
        call    chk_read_secs
        pop     dx
        pop     ax
        pop     si
        jc      cfs_ret
        mov     chk_fcache_lo, ax
        mov     chk_fcache_hi, dx
cfs_ret:
        pop     cx
        pop     bx
        ret
chk_fat_sector  endp

; Write a changed chk_fcache_buf to its sector in every FAT.  CF=1: I/O error.
chk_flush_fat   proc    near
        cmp     byte ptr [chk_fdirty], 0
        je      cff_ret                 ; CF=0
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        mov     ax, chk_fcache_lo
        mov     dx, chk_fcache_hi
        mov     bl, chk_num_fats
cff_lp:
        push    ax
        push    dx
        push    bx
        mov     si, offset chk_fcache_buf
        mov     cx, 1
        call    chk_write_secs
        pop     bx
        pop     dx
        pop     ax
        jc      cff_pop
        add     ax, chk_fatsz_lo
        adc     dx, chk_fatsz_hi
        dec     bl
        jnz     cff_lp
        mov     byte ptr [chk_fdirty], 0
        clc
cff_pop:
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
cff_ret:
        ret
chk_flush_fat   endp

; Pending-directory stack above the cluster map; overflow leaves the walk
; incomplete (chk_trunc), so no lost chain is repaired.
chk_push_dir    proc    near
        push    bx
        push    es
        mov     bx, chk_sp_idx
        cmp     bx, chk_stk_end
        jae     cpd_full
        mov     es, chk_stk_seg
        mov     es:[bx], ax
        mov     es:[bx + 2], dx
        add     bx, 4
        mov     chk_sp_idx, bx
        jmp     short cpd_ret
cpd_full:
        mov     byte ptr [chk_trunc], 1
cpd_ret:
        pop     es
        pop     bx
        ret
chk_push_dir    endp

; -> DX:AX, CF=1 when empty
chk_pop_dir     proc    near
        push    bx
        push    es
        mov     bx, chk_sp_idx
        sub     bx, 4
        jb      cpo_ret
        mov     chk_sp_idx, bx
        mov     es, chk_stk_seg
        mov     ax, es:[bx]
        mov     dx, es:[bx + 2]
cpo_ret:
        pop     es
        pop     bx
        ret
chk_pop_dir     endp

;------------------------------------------------------------------------------
; Cluster map: 2 bits per cluster, 64 clusters per paragraph
;------------------------------------------------------------------------------

; chk_alloc_map: the map (zeroed) and the directory stack above it, in the
; memory past DG + 64 KB.  CF=1: not enough memory.
chk_alloc_map   proc    near
        mov     ax, chk_maxc_lo
        mov     dx, chk_maxc_hi
        mov     cx, 6
cam_shr:
        shr     dx, 1
        rcr     ax, 1
        loop    cam_shr
        or      dx, dx
        jnz     cam_nomem
        inc     ax                      ; AX = map paragraphs
        jz      cam_nomem
        mov     cx, ax
        mov     bx, ds
        add     bx, 1000h
        mov     chk_map_seg, bx
        add     ax, bx
        jc      cam_nomem
        mov     chk_stk_seg, ax
        mov     dx, mem_size
        sub     dx, ax
        jbe     cam_nomem
        cmp     dx, 0FFFh
        jb      cam_stk
        mov     dx, 0FFFh
cam_stk:
        shl     dx, 1
        shl     dx, 1
        shl     dx, 1
        shl     dx, 1
        mov     chk_stk_end, dx
        xor     ax, ax
cam_zero:
        mov     es, bx
        xor     di, di
        push    cx
        mov     cx, 8
        rep     stosw
        pop     cx
        inc     bx
        loop    cam_zero
        push    ds
        pop     es
        clc
        ret
cam_nomem:
        stc
        ret
chk_alloc_map   endp

; DX:AX = cluster -> ES:DI -> its map byte, CL = bit shift
chk_map_at      proc    near
        push    ax
        push    dx
        mov     di, ax
        mov     cl, 6
        shr     ax, cl
        mov     cl, 10
        shl     dx, cl
        or      ax, dx
        add     ax, chk_map_seg
        mov     es, ax
        mov     cx, di
        and     cl, 3
        shl     cl, 1
        and     di, 3Fh
        shr     di, 1
        shr     di, 1
        pop     dx
        pop     ax
        ret
chk_map_at      endp

; DX:AX = cluster -> BL = its state.  Preserves everything else.
chk_map_get     proc    near
        push    cx
        push    di
        push    es
        call    chk_map_at
        mov     bl, es:[di]
        shr     bl, cl
        and     bl, 3
        pop     es
        pop     di
        pop     cx
        ret
chk_map_get     endp

; DX:AX = cluster, BL = its new state.  Preserves everything.
chk_map_set     proc    near
        push    bx
        push    cx
        push    di
        push    es
        call    chk_map_at
        mov     bh, 3
        shl     bh, cl
        not     bh
        and     es:[di], bh
        shl     bl, cl
        or      es:[di], bl
        pop     es
        pop     di
        pop     cx
        pop     bx
        ret
chk_map_set     endp

; Mark cluster DX:AX as owned by the chain being walked (chk_xname); the
; chain's first cluster that is owned already is a cross-link, reported as
; MS-DOS 5 CHKDSK does, and the rest of the chain is shared with it.
; Preserves all registers.
chk_mark        proc    near
        cmp     byte ptr [chk_xrep], 0
        jne     cm_ret
        push    bx
        call    chk_map_get
        or      bl, bl
        jnz     cm_cross
        mov     bl, 1
        call    chk_map_set
        pop     bx
cm_ret:
        ret
cm_cross:
        mov     byte ptr [chk_xrep], 1
        mov     byte ptr [chk_any_err], 1
        push    ax
        push    cx
        push    dx
        push    si
        push    di
        mov     si, chk_xname
        or      si, si
        jnz     cmc_name
        mov     dl, '\'
        mov     ah, 02h
        int     21h
        jmp     short cmc_msg
cmc_name:
        mov     cx, 8
        call    chk_put_field
        cmp     byte ptr [si], ' '
        je      cmc_msg
        mov     dl, '.'
        mov     ah, 02h
        int     21h
        mov     cx, 3
        call    chk_put_field
cmc_msg:
        mov     dx, offset chk_msg_cross
        mov     ah, 09h
        int     21h
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     ax
        push    ax
        push    cx
        push    dx
        xor     cx, cx
        call    chk_print_u48
        mov     dx, offset chk_msg_crlf
        mov     ah, 09h
        int     21h
        pop     dx
        pop     cx
        pop     ax
        pop     bx
        ret
chk_mark        endp

; Print the CX-byte blank-padded field at SI without its trailing blanks;
; SI -> past the field.
chk_put_field   proc    near
        mov     dx, si
        add     si, cx
        mov     di, si
cpf_trim:
        dec     di
        cmp     byte ptr [di], ' '
        loope   cpf_trim
        jz      cpf_ret                 ; all blank
        inc     cx
        mov     bx, 1
        mov     ah, 40h
        int     21h
cpf_ret:
        ret
chk_put_field   endp

;------------------------------------------------------------------------------
; Lost chains, found and repaired as the FAT16 CHKDSK does (FINDCHAIN,
; CHKMAP): a used cluster that no chain owns is lost; the first one found
; of each chain is its head, and a chain that runs into an earlier head
; absorbs it.  A chain that runs into an owned or already claimed cluster,
; a free, bad or invalid one, or back to its own head, ends at the cluster
; before (under /F).
;------------------------------------------------------------------------------
chk_find_lost   proc    near
        mov     ax, 2
        xor     dx, dx
cfl_lp:
        call    chk_is_valid_clus
        cmc
        jnc     cfl_ret                 ; past the last cluster
        call    chk_map_get
        or      bl, bl
        jnz     cfl_next
        call    chk_lost_entry
        jc      cfl_ret
        jz      cfl_next
        push    ax
        push    dx
        call    chk_lost_chain
        pop     dx
        pop     ax
        jc      cfl_ret
cfl_next:
        add     ax, 1
        adc     dx, 0
        jmp     cfl_lp
cfl_ret:
        ret
chk_find_lost   endp

; Claim the lost chain whose first cluster found is DX:AX.  CF=1: I/O error.
chk_lost_chain  proc    near
        mov     chk_cur_cls_lo, ax
        mov     chk_cur_cls_hi, dx
        mov     bl, 3                   ; head of a new chain
        call    chk_map_set
        add     chk_chains_lo, 1
        adc     chk_chains_hi, 0
clc_link:
        add     chk_err_lost_lo, 1
        adc     chk_err_lost_hi, 0
        mov     chk_d_cls_lo, ax
        mov     chk_d_cls_hi, dx
        call    chk_read_fat_entry
        jc      clc_ret
        cmp     dx, 0FFFh
        jne     clc_mid
        cmp     ax, 0FFF8h
        jae     clc_ret                 ; end of chain (CF=0)
clc_mid:
        call    chk_is_valid_clus
        jc      clc_eof
        cmp     ax, chk_cur_cls_lo
        jne     clc_state
        cmp     dx, chk_cur_cls_hi
        je      clc_eof                 ; back to its own head
clc_state:
        call    chk_map_get
        cmp     bl, 3
        je      clc_merge
        or      bl, bl
        jnz     clc_eof
        call    chk_lost_entry
        jc      clc_ret
        jz      clc_eof
        mov     bl, 2
        call    chk_map_set
        jmp     clc_link
clc_merge:
        mov     bl, 2                   ; an earlier chain's head: absorb it
        call    chk_map_set
        sub     chk_chains_lo, 1
        sbb     chk_chains_hi, 0
        clc
        ret
clc_eof:
        mov     ax, chk_d_cls_lo
        mov     dx, chk_d_cls_hi
        mov     bx, 0FFFFh
        mov     cx, 0FFFh
        call    chk_write_fat_entry
clc_ret:
        ret
chk_lost_chain  endp

; DX:AX = cluster -> ZF=1 when its FAT entry is free or bad, CF=1 on an
; I/O error.  Preserves AX, DX.
chk_lost_entry  proc    near
        push    ax
        push    dx
        call    chk_read_fat_entry
        jc      cle_ret
        mov     bx, ax
        or      bx, dx
        jz      cle_clc
        cmp     ax, 0FFF7h
        jne     cle_clc
        cmp     dx, 0FFFh
cle_clc:
        clc
cle_ret:
        pop     dx
        pop     ax
        ret
chk_lost_entry  endp

; Answer N: free every lost cluster (/F); "n bytes disk space (would be) freed"
chk_free_lost   proc    near
        mov     dx, offset chk_msg_wfreed
        cmp     byte ptr [chk_lfix], 0
        je      cfr_report
        mov     ax, 2
        xor     dx, dx
        xor     bx, bx
        xor     cx, cx
cfr_lp:
        call    chk_is_valid_clus
        jc      cfr_done
        push    bx
        call    chk_map_get
        cmp     bl, 2
        pop     bx
        jb      cfr_next
        call    chk_write_fat_entry     ; free
        jc      cfr_ret
cfr_next:
        add     ax, 1
        adc     dx, 0
        jmp     cfr_lp
cfr_done:
        call    chk_flush_fat
        jc      cfr_ret
        mov     ax, chk_err_lost_lo
        add     chk_free_lo, ax
        mov     ax, chk_err_lost_hi
        adc     chk_free_hi, ax
        mov     byte ptr [chk_err_fsi], 1       ; FSInfo is rewritten
        mov     dx, offset chk_msg_freed
cfr_report:
        push    dx
        mov     ax, chk_err_lost_lo
        mov     dx, chk_err_lost_hi
        mov     bx, chk_bpc
        call    chk_mul32_16
        call    chk_print_u48
        pop     dx
        mov     ah, 09h
        int     21h
        clc
cfr_ret:
        ret
chk_free_lost   endp

; Answer Y: make each lost chain a root-directory file FILEnnnn.CHK (/F);
; the summary reports the bytes in (that would be in) recovered files.
chk_recover_lost proc   near
        push    ds
        pop     es
        cld
        cmp     byte ptr [chk_lfix], 0
        jne     crl_fix
        mov     si, offset chk_chains_lo
        mov     di, offset chk_rec_cnt_lo
        movsw
        movsw
        mov     si, offset chk_err_lost_lo
        movsw
        movsw
        clc
        ret
crl_fix:
        call    chk_flush_fat
        jc      crl_ret
        mov     ah, 0Dh                 ; DOS sees the repaired FAT
        int     21h
        mov     al, chk_drv_num
        add     al, 'A' - 1
        mov     chk_orph_name, al
        mov     ax, 2
        xor     dx, dx
crl_lp:
        call    chk_is_valid_clus
        jc      crl_done
        call    chk_map_get
        cmp     bl, 3
        jne     crl_next
        call    chk_make_file
        jc      crl_ret
crl_next:
        add     ax, 1
        adc     dx, 0
        jmp     crl_lp
crl_done:
        mov     ah, 0Dh
        int     21h
        clc
crl_ret:
        ret
chk_recover_lost endp

; Make the lost chain headed by DX:AX the file chk_orph_name; then the name
; moves on.  Preserves AX, DX.  CF=1: I/O error or no room (reported).
chk_make_file   proc    near
        push    ax
        push    dx
        mov     chk_head_lo, ax
        mov     chk_head_hi, dx
        xor     si, si                  ; DI:SI = clusters in the chain
        xor     di, di
cmf_len:
        add     si, 1
        adc     di, 0
        call    chk_read_fat_entry
        jnc     cmf_next
        jmp     cmf_ret
cmf_next:
        call    chk_is_valid_clus
        jc      cmf_size
        call    chk_map_get
        cmp     bl, 2
        je      cmf_len
cmf_size:
        mov     chk_flen_lo, si
        mov     chk_flen_hi, di
        mov     ax, si
        mov     dx, di
        mov     bx, chk_bpc
        call    chk_mul32_16
        jcxz    cmf_fits
        mov     ax, 0FFFFh
        mov     dx, ax
cmf_fits:
        mov     chk_fsize_lo, ax
        mov     chk_fsize_hi, dx
cmf_create:
        mov     dx, offset chk_orph_name
        xor     cx, cx
        mov     ah, 5Bh                 ; create new: an existing name fails
        int     21h
        jnc     cmf_made
        cmp     ax, 50h
        jne     cmf_noroom
        call    chk_next_name
        jnc     cmf_create
cmf_noroom:
        mov     dx, offset CREATMES
        call    PRINTF_CRLF
        stc
        jmp     short cmf_ret
cmf_made:
        mov     bx, ax
        mov     ah, 3Eh
        int     21h
        mov     ah, 0Dh
        int     21h
        mov     word ptr [chk_fcache_lo], 0FFFFh    ; DOS may have grown
        mov     word ptr [chk_fcache_hi], 0FFFFh    ; the root directory
        call    chk_set_entry
        jc      cmf_ret
        call    chk_next_name
        add     chk_rec_cnt_lo, 1
        adc     chk_rec_cnt_hi, 0
        mov     ax, chk_flen_lo
        add     chk_rec_cls_lo, ax
        mov     ax, chk_flen_hi
        adc     chk_rec_cls_hi, ax
        clc
cmf_ret:
        pop     dx
        pop     ax
        ret
chk_make_file   endp

; FILEnnnn.CHK -> the next number.  CF=1 after FILE9999.CHK.
chk_next_name   proc    near
        mov     si, offset chk_orph_name + 10
cnn_lp:
        inc     byte ptr [si]
        cmp     byte ptr [si], '9'
        jbe     cnn_ok
        mov     byte ptr [si], '0'
        dec     si
        cmp     si, offset chk_orph_name + 7
        jae     cnn_lp
        stc
        ret
cnn_ok:
        clc
        ret
chk_next_name   endp

; Point the root-directory entry chk_orph_name at chk_head with
; chk_fsize bytes.  CF=1: I/O error or not found.
chk_set_entry   proc    near
        push    ds
        pop     es
        cld
        mov     ax, chk_root_lo
        mov     dx, chk_root_hi
cse_clus:
        call    chk_is_valid_clus
        jnc     cse_valid
        ret                             ; CF=1: not found
cse_valid:
        mov     chk_d_cls_lo, ax
        mov     chk_d_cls_hi, dx
        call    chk_clus_to_sec
        mov     chk_d_sec_lo, ax
        mov     chk_d_sec_hi, dx
        mov     cl, chk_spc
        xor     ch, ch
cse_sec:
        push    cx
        mov     ax, chk_d_sec_lo
        mov     dx, chk_d_sec_hi
        mov     si, offset chk_sec_buf
        mov     cx, 1
        call    chk_read_secs
        jc      cse_pop
        mov     si, offset chk_sec_buf
        mov     bx, 16
cse_ent:
        cmp     byte ptr [si], 0
        je      cse_none
        push    si
        mov     di, offset chk_orph_name + 3
        mov     cx, 8
        repe    cmpsb
        jne     cse_differ
        inc     di                      ; the dot
        mov     cx, 3
        repe    cmpsb
cse_differ:
        pop     si
        je      cse_found
        add     si, 32
        dec     bx
        jnz     cse_ent
        pop     cx
        add     chk_d_sec_lo, 1
        adc     chk_d_sec_hi, 0
        loop    cse_sec
        mov     ax, chk_d_cls_lo
        mov     dx, chk_d_cls_hi
        call    chk_read_fat_entry
        jc      cse_ret
        jmp     cse_clus
cse_found:
        mov     ax, chk_head_lo
        mov     [si + 26], ax
        mov     ax, chk_head_hi
        mov     [si + 20], ax
        mov     ax, chk_fsize_lo
        mov     [si + 28], ax
        mov     ax, chk_fsize_hi
        mov     [si + 30], ax
        mov     ax, chk_d_sec_lo
        mov     dx, chk_d_sec_hi
        mov     si, offset chk_sec_buf
        mov     cx, 1
        call    chk_write_secs
        jmp     short cse_pop
cse_none:
        stc
cse_pop:
        pop     cx
cse_ret:
        ret
chk_set_entry   endp

;------------------------------------------------------------------------------
; Report & Math Helpers
;------------------------------------------------------------------------------
chk_print_header proc   near
        mov     dx, offset chk_msg_vol
        mov     ah, 09h
        int     21h
        mov     si, offset chk_vol_label
        mov     cx, 11
cph_vl:
        lodsb
        mov     dl, al
        mov     ah, 02h
        int     21h
        loop    cph_vl
        mov     dx, offset chk_msg_crlf
        mov     ah, 09h
        int     21h

        mov     dx, offset chk_msg_ser
        mov     ah, 09h
        int     21h
        mov     ax, chk_serial_hi
        call    chk_print_hex16
        mov     dl, '-'
        mov     ah, 02h
        int     21h
        mov     ax, chk_serial_lo
        call    chk_print_hex16
        mov     dx, offset chk_msg_crlf
        mov     ah, 09h
        int     21h
        mov     dx, offset chk_msg_crlf
        mov     ah, 09h
        int     21h
        ret
chk_print_header endp

chk_print_report proc   near
        ; Total disk space
        mov     ax, chk_totc_lo
        mov     dx, chk_totc_hi
        mov     bx, chk_bpc
        call    chk_mul32_16
        call    chk_print_u48
        mov     dx, offset chk_msg_tot
        mov     ah, 09h
        int     21h

        ; Hidden files, directories, user files, recovered files
        mov     di, offset chk_msg_in
        mov     ax, chk_hid_cnt_lo
        or      ax, chk_hid_cnt_hi
        jz      cpr_dirs
        mov     si, offset chk_hid_cnt_lo
        mov     dx, offset chk_msg_hid
        call    chk_print_tally
cpr_dirs:
        mov     ax, chk_dir_cnt_lo
        or      ax, chk_dir_cnt_hi
        jz      cpr_files
        mov     si, offset chk_dir_cnt_lo
        mov     dx, offset chk_msg_dir
        call    chk_print_tally
cpr_files:
        mov     si, offset chk_fil_cnt_lo
        mov     dx, offset chk_msg_fil
        call    chk_print_tally
        mov     ax, chk_rec_cnt_lo
        or      ax, chk_rec_cnt_hi
        jz      cpr_bad
        cmp     byte ptr [chk_lfix], 0
        jne     cpr_rec
        mov     di, offset chk_msg_win
cpr_rec:
        mov     si, offset chk_rec_cnt_lo
        mov     dx, offset chk_msg_rec
        call    chk_print_tally

cpr_bad:
        ; Bad sectors (if any)
        mov     ax, chk_bad_lo
        or      ax, chk_bad_hi
        jz      cpr_avail
        mov     ax, chk_bad_lo
        mov     dx, chk_bad_hi
        mov     bx, chk_bpc
        call    chk_mul32_16
        call    chk_print_u48
        mov     dx, offset chk_msg_bad
        mov     ah, 09h
        int     21h

cpr_avail:
        mov     ax, chk_free_lo
        mov     dx, chk_free_hi
        mov     bx, chk_bpc
        call    chk_mul32_16
        call    chk_print_u48
        mov     dx, offset chk_msg_avail
        mov     ah, 09h
        int     21h

        ; Allocation units summary
        mov     ax, chk_bpc
        xor     dx, dx
        xor     cx, cx
        call    chk_print_u48
        mov     dx, offset chk_msg_bpc
        mov     ah, 09h
        int     21h

        mov     ax, chk_totc_lo
        mov     dx, chk_totc_hi
        xor     cx, cx
        call    chk_print_u48
        mov     dx, offset chk_msg_totc
        mov     ah, 09h
        int     21h

        mov     ax, chk_free_lo
        mov     dx, chk_free_hi
        xor     cx, cx
        call    chk_print_u48
        mov     dx, offset chk_msg_frec
        mov     ah, 09h
        int     21h

        ; VFAT LFN entries verified (if any)
        mov     ax, chk_lfn_cnt_lo
        or      ax, chk_lfn_cnt_hi
        jz      cpr_done
        mov     ax, chk_lfn_cnt_lo
        mov     dx, chk_lfn_cnt_hi
        xor     cx, cx
        call    chk_print_u48
        mov     dx, offset chk_msg_lfnok
        mov     ah, 09h
        int     21h
cpr_done:
        ret
chk_print_report endp

; "<clusters at SI+4, in bytes><DI message><count at SI><DX message>"
chk_print_tally proc    near
        push    dx
        mov     ax, [si + 4]
        mov     dx, [si + 6]
        mov     bx, chk_bpc
        call    chk_mul32_16
        call    chk_print_u48
        mov     dx, di
        mov     ah, 09h
        int     21h
        mov     ax, [si]
        mov     dx, [si + 2]
        xor     cx, cx
        call    chk_print_u48
        pop     dx
        mov     ah, 09h
        int     21h
        ret
chk_print_tally endp

; DX:AX / BX -> DX:AX quotient, CX remainder
chk_div32_16    proc    near
        push    ax
        mov     ax, dx
        xor     dx, dx
        div     bx
        mov     cx, ax
        pop     ax
        div     bx
        xchg    cx, dx
        ret
chk_div32_16    endp

; DX:AX * BX -> CX:DX:AX (48-bit unsigned product)
chk_mul32_16    proc    near
        push    si
        push    di
        mov     si, dx
        mul     bx
        mov     di, ax
        mov     cx, dx
        mov     ax, si
        mul     bx
        add     ax, cx
        adc     dx, 0
        mov     cx, dx
        mov     dx, ax
        mov     ax, di
        pop     di
        pop     si
        ret
chk_mul32_16    endp

chk_print_u48   proc    near
        push    bx
        push    si
        push    di
        mov     chk_u48_w0, ax
        mov     chk_u48_w1, dx
        mov     chk_u48_w2, cx
        mov     di, offset chk_num_buf + 22
        mov     byte ptr [di], '$'
        mov     bx, 10
cpu_lp:
        xor     dx, dx
        mov     ax, chk_u48_w2
        div     bx
        mov     chk_u48_w2, ax
        mov     ax, chk_u48_w1
        div     bx
        mov     chk_u48_w1, ax
        mov     ax, chk_u48_w0
        div     bx
        mov     chk_u48_w0, ax
        add     dl, '0'
        dec     di
        mov     [di], dl
        mov     ax, chk_u48_w0
        or      ax, chk_u48_w1
        or      ax, chk_u48_w2
        jnz     cpu_lp

        mov     dx, di
        mov     ah, 09h
        int     21h
        pop     di
        pop     si
        pop     bx
        ret
chk_print_u48   endp

chk_print_hex16 proc    near
        push    bx
        push    cx
        push    dx
        mov     bx, ax
        mov     cx, 4
cpx_lp:
        push    cx
        mov     cl, 4
        rol     bx, cl
        mov     ax, bx
        and     ax, 0Fh
        push    bx
        mov     bx, offset chk_hex_tab
        xlat
        mov     dl, al
        mov     ah, 02h
        int     21h
        pop     bx
        pop     cx
        loop    cpx_lp
        pop     dx
        pop     cx
        pop     bx
        ret
chk_print_hex16 endp

code    ends
        end
