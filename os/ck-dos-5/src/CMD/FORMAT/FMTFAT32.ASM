; Copyright (c) 2026 C. Klukas
; SPDX-License-Identifier: MIT
;
; FMTFAT32.ASM -- what FORMAT does differently for a FAT32 volume
;
; FORMAT.ASM runs the same steps for every disk and calls these where the
; layout matters: which drives get FAT32, the size of its clusters and FATs,
; the format a disk already has, its bad clusters, the file system itself and
; the report, whose numbers do not fit 32 bits.

        TITLE   FMTFAT32 - FAT32 volumes
        NAME    FMTFAT32

.xlist
        include BPB.INC
        include FOREQU.INC
        include FORMACRO.INC
        include IOCTL.INC
        include FORSWTCH.INC
.list

F32_MIN_SECTORS equ     66600           ; 65525 clusters of a sector, and FATs
F32_MAX_BAD     equ     16384           ; entries of the list in fatSpace
F32_BATCH       equ     8               ; sectors of f32_buf
F32_PER_BUF     equ     F32_BATCH*128   ; its FAT entries

BAD_LO          equ     0FFF7h
BAD_HI          equ     0FFFh

data    segment public para 'DATA'
        extrn   drive:byte, switchmap:word
        extrn   deviceParameters:byte, mediaParameters:byte
        extrn   fatSpace:dword, startSector:dword, sectorsInRootDirectory:word
        extrn   Keep_Bad_Marks:byte, System_Start:word
        extrn   syssiz:dword
        extrn   Serial_Num_Low:word, Serial_Num_High:word
        extrn   msgSerialNumber:byte

        public  fFat32, f32_boot, f32_data, f32_clusters
fFat32          db      0               ; this volume is to be FAT32

; The boot sector, whose BPB is the layout of the volume
f32_boot        label   byte
.xlist
        include ..\..\inc\boot32.inc
.list
f32_bpb         equ     f32_boot + 0Bh
f32_spc         equ     f32_boot + 0Dh
f32_rsvd        equ     word ptr f32_boot + 0Eh
f32_track       equ     word ptr f32_boot + 18h ; heads and hidden sectors too
f32_total       equ     word ptr f32_boot + 20h
f32_fatsz       equ     word ptr f32_boot + 24h
f32_root        equ     word ptr f32_boot + 2Ch
f32_serial      equ     word ptr f32_boot + 43h
f32_system      equ     f32_boot + 52h
F32_BPB_SIZE    equ     53

f32_data        dw      0, 0            ; first sector of cluster 2
f32_clusters    dw      0, 0
f32_free        dw      0, 0
f32_nbad        dw      0               ; found by the verification: fatSpace
f32_bad         dw      0, 0            ; bad clusters in the FAT
f32_next        dw      0               ; of these, the next to go into the FAT
f32_first       dw      0, 0            ; cluster of the first entry in f32_buf

f32_params      db      320 dup (0)     ; device parameters, category 48h
f32_param_bpb   equ     f32_params + 7

f32_packet      dw      0, 0            ; of INT 21h AX=7305h: first sector,
                dw      0               ; their count
                dw      offset f32_buf, seg data
f32_at          dw      0, 0            ; next sector of the FAT
f32_left        dw      0, 0            ; how many are left

f32_dpb         db      64 dup (0)      ; of INT 21h AX=7302h
f32_set         dw      18h, 0          ; of INT 21h AX=7304h
f32_set_fn      dw      0, 0
f32_set_1       dw      0, 0
f32_set_2       dw      0, 0
                dw      4 dup (0)

f32_buf         db      F32_BATCH*512 dup (0)

f32_msg_small   db      'Drive is too small for FAT32 (minimum 33 MB).',13,10,'$'
f32_msg_total   db      ' bytes total disk space',13,10,'$'
f32_msg_system  db      ' bytes used by system',13,10,'$'
f32_msg_bad     db      ' bytes in bad sectors',13,10,'$'
f32_msg_avail   db      ' bytes available on disk',13,10,13,10,'$'
f32_msg_size    db      ' bytes in each allocation unit.',13,10,'$'
f32_msg_units   db      ' allocation units available on disk.',13,10,13,10,'$'
data    ends

code    segment public para 'CODE'
        assume  cs:code, ds:data, es:data

        extrn   crlf:near, FEXIT:near
        extrn   Create_Serial_ID:near, Write_Media_ID:near

;------------------------------------------------------------------------------
; F32_Select: is the volume to be FAT32?  With /FS:FAT32, beyond 2 GB, and
; when it is FAT32 already.
;------------------------------------------------------------------------------
        public  F32_Select
F32_Select      proc    near
        mov     cx, 4800h + GET_DEVICE_PARAMETERS
        call    f32_ioctl
        jc      fsl_no
        mov     si, offset f32_param_bpb + 0Dh  ; track, heads, hidden sectors
        mov     di, offset f32_track
        mov     cx, 4
        rep     movsw
        lodsw                                   ; all sectors, 32 bits
        xchg    ax, dx
        lodsw
        xchg    ax, dx
        mov     cx, ax
        or      cx, dx
        jnz     fsl_total
        mov     ax, word ptr f32_param_bpb + 8  ; or 16
fsl_total:
        mov     f32_total, ax
        mov     f32_total+2, dx
        test    switchmap, SWITCH_FS
        jnz     fsl_yes
        or      dx, dx                          ; below 65536 sectors it is not
        jz      fsl_no                          ; FAT32.  A diskette is not read:
        sub     ax, 1                           ; it may not be in the drive yet
        sbb     dx, 0
        cmp     dx, 0040h
        jae     fsl_yes
        mov     ax, 7302h
        mov     dl, drive
        inc     dl
        mov     cx, 63
        mov     di, offset f32_dpb
        int     21h
        jc      fsl_no
        cmp     word ptr f32_dpb + 17, 0        ; sectors of a FAT, 16 bits
        jne     fsl_no
        mov     ax, word ptr f32_dpb + 51       ; and 32
        or      ax, word ptr f32_dpb + 53
        jz      fsl_no
fsl_yes:
        cmp     f32_total, F32_MIN_SECTORS and 0FFFFh
        mov     ax, f32_total+2
        sbb     ax, F32_MIN_SECTORS shr 16
        jc      fsl_small
        mov     fFat32, 1
fsl_no:
        ret
fsl_small:
        mov     dx, offset f32_msg_small
        mov     ah, 09h
        int     21h
        jmp     FEXIT
F32_Select      endp

;------------------------------------------------------------------------------
; F32_Layout: the layout of a new volume, in the boot sector and in
; deviceParameters.  Clusters have 512 bytes up to 260 MB, 4K up to 8 GB, 8K up
; to 16 GB, 16K up to 32 GB and 32K beyond.
;------------------------------------------------------------------------------
        public  F32_Layout
F32_Layout      proc    near
        mov     f32_rsvd, 32
        mov     ax, f32_total
        mov     dx, f32_total+2
        sub     ax, 1
        sbb     dx, 0
        mov     bx, 1
        cmp     dx, 0008h
        jb      fla_spc
        ja      fla_4k
        cmp     ax, 2000h
        jb      fla_spc
fla_4k:
        mov     bl, 8
fla_grow:
        cmp     dx, 0100h
        jb      fla_spc
        cmp     bl, 64
        je      fla_spc
        shl     bl, 1
        shr     dx, 1
        jmp     short fla_grow
fla_spc:
        mov     f32_spc, bl

        ; a sector of each FAT serves 128 clusters
        mov     cl, 7
        shl     bx, cl
        inc     bx
        mov     ax, f32_total
        mov     dx, f32_total+2
        sub     ax, 32
        sbb     dx, 0
        add     ax, bx
        adc     dx, 0
        sub     ax, 1
        sbb     dx, 0
        call    u32_div16
        mov     f32_fatsz, ax
        mov     f32_fatsz+2, dx
        ; and so to f32_derive
F32_Layout      endp

;------------------------------------------------------------------------------
; f32_derive: what follows from the sizes of cluster, reserved area and FAT.
; Carry set if they do not make a FAT32 volume of this size.
;------------------------------------------------------------------------------
f32_derive      proc    near
        mov     si, offset f32_bpb
        mov     di, offset deviceParameters.DP_BPB
        mov     cx, BPB_BigTotalSectors + 4
        cld
        rep     movsb
        mov     ax, f32_fatsz
        mov     dx, f32_fatsz+2
        shl     ax, 1
        rcl     dx, 1
        add     ax, f32_rsvd
        adc     dx, 0
        mov     f32_data, ax
        mov     f32_data+2, dx
        mov     ax, f32_total
        mov     dx, f32_total+2
        sub     ax, f32_data
        sbb     dx, f32_data+2
        jc      fdr_ret
        mov     bh, 0
        mov     bl, f32_spc
        call    u32_div16
        mov     f32_clusters, ax
        mov     f32_clusters+2, dx
        or      dx, dx
        jnz     fdr_fat
        cmp     ax, 65525
        jb      fdr_ret
fdr_fat:
        add     ax, 129                 ; with entries 0 and 1, rounded up
        adc     dx, 0
        mov     bx, 128
        call    u32_div16
        cmp     f32_fatsz+2, dx
        jne     fdr_ret
        cmp     f32_fatsz, ax
fdr_ret:
        ret
f32_derive      endp

;------------------------------------------------------------------------------
; F32_Read_Format: a FAT32 volume that fills the partition keeps its layout, so
; that its bad clusters and its data stay where they are.  Otherwise carry set
; and AX = FORMAT_DIFFERS if there is another FAT volume, or 0.
;------------------------------------------------------------------------------
        public  F32_Read_Format
F32_Read_Format proc    near
        xor     ax, ax
        xor     dx, dx
        call    f32_read_1
        jc      frf_none
        cmp     word ptr f32_buf + 1FEh, 0AA55h
        jne     frf_none
        push    word ptr f32_buf + 0Eh
        call    f32_same_layout
        pop     ax                      ; there is the FAT
        sbb     di, di                  ; -1 if it is not the same
        xor     dx, dx
        call    f32_read_1
        jc      frf_none
        cmp     word ptr f32_buf, 0FFF8h
        jne     frf_none
        or      di, di
        jnz     frf_other
        mov     si, offset deviceParameters
        mov     di, offset mediaParameters
        mov     cx, DP_TrackTableEntries
        rep     movsb
        clc
        ret
frf_none:
        call    F32_Layout
        xor     ax, ax
        stc
        ret
frf_other:
        call    F32_Layout
        mov     ax, FORMAT_DIFFERS
        stc
        ret
F32_Read_Format endp

;------------------------------------------------------------------------------
; f32_same_layout: carry set if FORMAT would not make the volume, whose boot
; sector is in f32_buf, but for the size of its clusters and reserved area
;------------------------------------------------------------------------------
f32_same_layout proc    near
        mov     al, f32_buf + 0Dh
        mov     ah, al
        dec     ah
        js      fsa_other               ; no sectors in a cluster, or over 32K
        test    ah, al
        jnz     fsa_other               ; not a power of two
        mov     bx, word ptr f32_buf + 0Eh
        cmp     bx, 8                   ; two boot sectors and FSInfo sectors
        jb      fsa_ret
        mov     f32_spc, al
        mov     f32_rsvd, bx
        mov     ax, word ptr f32_buf + 24h
        mov     f32_fatsz, ax
        mov     ax, word ptr f32_buf + 26h
        mov     f32_fatsz+2, ax
        call    f32_derive
        jc      fsa_ret
        mov     si, offset f32_track    ; these may differ
        mov     di, offset f32_buf + 18h
        mov     cx, 4
        rep     movsw
        mov     si, offset f32_bpb      ; all else to the flags is as we do it
        mov     di, offset f32_buf + 0Bh
        mov     cx, 28h + 2 - 0Bh
        repe    cmpsb
        je      fsa_ret                 ; carry clear
fsa_other:
        stc
fsa_ret:
        ret
f32_same_layout endp

;------------------------------------------------------------------------------
; F32_Start: startSector and sectorsInRootDirectory
;------------------------------------------------------------------------------
        public  F32_Start
F32_Start       proc    near
        mov     ax, f32_data
        mov     word ptr startSector, ax
        mov     ax, f32_data+2
        mov     word ptr startSector+2, ax
        mov     sectorsInRootDirectory, 0
        mov     f32_nbad, 0
        ret
F32_Start       endp

;------------------------------------------------------------------------------
; F32_BadClus: note the bad cluster DX:AX.  They come in ascending order; all
; registers are kept.
;------------------------------------------------------------------------------
        public  F32_BadClus
F32_BadClus     proc    near
        push    bx
        push    es
        les     bx, fatSpace            ; its offset is 0
        mov     bx, f32_nbad
        cmp     bx, F32_MAX_BAD
        je      fbc_ret                 ; F32_Write gives up
        shl     bx, 1
        shl     bx, 1
        jz      fbc_add
        cmp     es:[bx-4], ax
        jne     fbc_add
        cmp     es:[bx-2], dx
        je      fbc_ret
fbc_add:
        mov     es:[bx], ax
        mov     es:[bx+2], dx
        inc     f32_nbad
fbc_ret:
        pop     es
        pop     bx
        ret
F32_BadClus     endp

;------------------------------------------------------------------------------
; F32_Write: write the FATs, the empty root directory and, last, the boot and
; FSInfo sectors with their copies, and tell DOS.  Carry set if that fails, or
; if there are more bad clusters than the list holds; AX is 0 then.
;------------------------------------------------------------------------------
        public  F32_Write
F32_Write       proc    near
        push    ds
        pop     es
        cmp     f32_nbad, F32_MAX_BAD
        je      fwr_fail
        call    f32_install             ; the driver may not know the volume

        call    f32_clear               ; no volume from here to the end
        xor     ax, ax
        xor     dx, dx
        mov     cx, f32_rsvd
        call    f32_write_same
        jc      fwr_fail
        call    f32_write_fats
        jc      fwr_fail
        call    f32_write_root
        jc      fwr_fail
        call    f32_write_boot
        jnc     fwr_tell
fwr_fail:
        xor     ax, ax
        stc
        ret

fwr_tell:
        call    f32_install             ; now with the root directory
        call    F32_Restore
        mov     si, offset f32_system
        call    Write_Media_ID
        jc      fwr_fail
        mov     f32_set_fn, 1           ; the DPB from the BPB
        mov     f32_set_2, offset f32_bpb
        mov     f32_set_2+2, ds
        call    f32_set_dpb
        mov     f32_set_fn, 0           ; its free and next clusters
        mov     ax, f32_free
        mov     f32_set_1, ax
        mov     ax, f32_free+2
        mov     f32_set_1+2, ax
        mov     ax, f32_root
        mov     dx, f32_root+2
        mov     bx, System_Start
        or      bx, System_Start+2
        jz      fwr_next
        mov     ax, System_Start
        mov     dx, System_Start+2
fwr_next:
        mov     f32_set_2, ax
        mov     f32_set_2+2, dx
        call    f32_set_dpb
        mov     f32_set_fn, 2           ; and the medium is new
        call    f32_set_dpb
        mov     ah, 0Dh
        int     21h
        clc
        ret
F32_Write       endp

;------------------------------------------------------------------------------
; f32_write_fats: write both FATs
;------------------------------------------------------------------------------
f32_write_fats  proc    near
        xor     ax, ax
        mov     f32_root, ax
        mov     f32_root+2, ax
        mov     f32_at+2, ax
        mov     di, offset f32_bad      ; and f32_next and f32_first
        mov     cx, 5
        cld
        rep     stosw
        mov     ax, f32_rsvd
        mov     f32_at, ax
        mov     ax, f32_fatsz
        mov     f32_left, ax
        mov     ax, f32_fatsz+2
        mov     f32_left+2, ax
fwr_fat:
        mov     cx, F32_BATCH
        cmp     f32_left+2, 0
        jne     fwr_count
        cmp     f32_left, cx
        jae     fwr_count
        mov     cx, f32_left
        or      cx, cx                  ; carry clear
        jz      fwr_fats_ret
fwr_count:
        call    f32_entries
        mov     ax, f32_at
        mov     dx, f32_at+2
        call    f32_write_1
        jc      fwr_fats_ret
        mov     ax, f32_at
        mov     dx, f32_at+2
        add     ax, f32_fatsz
        adc     dx, f32_fatsz+2
        call    f32_write_1
        jc      fwr_fats_ret
        add     f32_at, cx
        adc     f32_at+2, 0
        sub     f32_left, cx
        sbb     f32_left+2, 0
        add     f32_first, F32_PER_BUF
        adc     f32_first+2, 0
        jmp     short fwr_fat
fwr_fats_ret:
        ret
f32_write_fats  endp

;------------------------------------------------------------------------------
; f32_write_root: count the free clusters and clear the root directory
;------------------------------------------------------------------------------
f32_write_root  proc    near
        mov     ax, f32_clusters        ; free: all but the bad ones and the
        mov     dx, f32_clusters+2      ; root directory
        sub     ax, 1
        sbb     dx, 0
        sub     ax, f32_bad
        sbb     dx, f32_bad+2
        jc      fwr_root_ret            ; not even that
        mov     f32_free, ax
        mov     f32_free+2, dx
        call    f32_clear
        mov     ax, f32_root
        mov     dx, f32_root+2
        sub     ax, 2
        sbb     dx, 0
        mov     bh, 0
        mov     bl, f32_spc
        push    bx
        call    u32_mul16
        pop     cx
        add     ax, f32_data
        adc     dx, f32_data+2
        call    f32_write_same
fwr_root_ret:
        ret
f32_write_root  endp

;------------------------------------------------------------------------------
; f32_write_boot: the FSInfo and boot sectors, with their copies
;------------------------------------------------------------------------------
f32_write_boot  proc    near
        mov     word ptr f32_buf, 5252h ; "RRaA"
        mov     word ptr f32_buf + 2, 4161h
        mov     di, offset f32_buf + 1E4h
        mov     ax, 7272h               ; "rrAa"
        stosw
        mov     ax, 6141h
        stosw
        mov     ax, f32_free
        stosw
        mov     ax, f32_free+2
        stosw
        mov     ax, f32_root            ; the last cluster in use
        stosw
        mov     ax, f32_root+2
        stosw
        mov     word ptr f32_buf + 1FEh, 0AA55h
        mov     ax, 1
        call    f32_write_twice
        jc      fwr_boot_ret
        call    Create_Serial_ID
        mov     ax, Serial_Num_High     ; its low word, for all the name says
        mov     f32_serial, ax
        mov     ax, Serial_Num_Low
        mov     f32_serial+2, ax
        mov     si, offset f32_boot
        mov     di, offset f32_buf
        mov     cx, 256
        rep     movsw
        xor     ax, ax
        call    f32_write_twice
fwr_boot_ret:
        ret
f32_write_boot  endp

;------------------------------------------------------------------------------
; f32_entries: the FAT entries of the clusters from f32_first on, for CX sectors
; from f32_at, into f32_buf; CX is kept.  All are free but the bad clusters of
; the old FAT, if they stay, and of the list.  The first good cluster of the
; volume becomes the root directory.
;------------------------------------------------------------------------------
f32_entries     proc    near
        push    cx
        call    f32_clear
        cmp     Keep_Bad_Marks, YES
        jne     fen_listed
        pop     cx
        push    cx
        mov     ax, f32_at
        mov     dx, f32_at+2
        call    f32_read
        jnc     fen_listed
        call    f32_clear
fen_listed:
        mov     bx, f32_next
        cmp     bx, f32_nbad
        je      fen_scan
        shl     bx, 1
        shl     bx, 1
        push    es
        mov     es, word ptr fatSpace+2
        mov     ax, es:[bx]
        mov     dx, es:[bx+2]
        pop     es
        sub     ax, f32_first
        sbb     dx, f32_first+2
        jnz     fen_scan
        cmp     ax, F32_PER_BUF
        jae     fen_scan
        mov     bx, ax
        shl     bx, 1
        shl     bx, 1
        mov     word ptr f32_buf[bx], BAD_LO
        mov     word ptr f32_buf[bx+2], BAD_HI
        inc     f32_next
        jmp     short fen_listed

fen_scan:
        mov     di, offset f32_buf
        mov     cx, F32_PER_BUF
        mov     ax, f32_first           ; DX:AX the cluster from 0 on
        mov     dx, f32_first+2
        sub     ax, 2
        sbb     dx, 0
fen_entry:
        cmp     dx, f32_clusters+2
        jb      fen_cluster
        ja      fen_free                ; entries 0 and 1, and past the end
        cmp     ax, f32_clusters
        jae     fen_free
fen_cluster:
        cmp     word ptr [di], BAD_LO
        jne     fen_good
        and     word ptr [di+2], 0FFFh
        cmp     word ptr [di+2], BAD_HI
        jne     fen_good
        add     f32_bad, 1
        adc     f32_bad+2, 0
        jmp     short fen_next
fen_good:
        mov     bx, f32_root
        or      bx, f32_root+2
        jnz     fen_free
        mov     f32_root, ax
        mov     f32_root+2, dx
        add     f32_root, 2
        adc     f32_root+2, 0
        mov     word ptr [di], 0FFFFh
        mov     word ptr [di+2], 0FFFh
        jmp     short fen_next
fen_free:
        mov     word ptr [di], 0
        mov     word ptr [di+2], 0
fen_next:
        add     di, 4
        add     ax, 1
        adc     dx, 0
        loop    fen_entry
        mov     ax, f32_first
        or      ax, f32_first+2
        jnz     fen_ret
        mov     di, offset f32_buf      ; entries 0 and 1
        mov     ax, 0FFF8h
        stosw
        mov     ax, 0FFFh
        stosw
        mov     ax, 0FFFFh
        stosw
        mov     ax, 0FFFh
        stosw
fen_ret:
        pop     cx
        ret
f32_entries     endp

;------------------------------------------------------------------------------
; Sectors between the disk and f32_buf, from DX:AX on; CX is kept
;------------------------------------------------------------------------------
f32_read_1:                             ; one
        mov     cx, 1
f32_read:                               ; CX
        xor     si, si
        jmp     short f32_transfer
f32_write_1:                            ; CX
        mov     si, 1
f32_transfer:
        push    cx
        mov     bx, offset f32_packet
        mov     [bx], ax
        mov     [bx+2], dx
        mov     [bx+4], cx
        mov     dl, drive
        inc     dl
        mov     cx, 0FFFFh
        mov     ax, 7305h
        int     21h
        pop     cx
        ret

; Write CX sectors, F32_BATCH at a time from f32_buf
f32_write_same:
        push    cx
        cmp     cx, F32_BATCH
        jbe     fws_batch
        mov     cx, F32_BATCH
fws_batch:
        push    ax
        push    dx
        call    f32_write_1
        pop     dx
        pop     ax
        pop     bx
        jc      fws_ret
        add     ax, cx
        adc     dx, 0
        sub     bx, cx
        mov     cx, bx
        jnz     f32_write_same
fws_ret:
        ret

; Write sector AX, 0 or 1, and its copy six sectors on
f32_write_twice:
        push    ax
        xor     dx, dx
        mov     cx, 1
        call    f32_write_1
        pop     ax
        jc      fwt_ret
        add     ax, 6
        xor     dx, dx
        call    f32_write_1
fwt_ret:
        ret

f32_clear:
        push    cx
        mov     di, offset f32_buf
        mov     cx, F32_BATCH * 256
        xor     ax, ax
        rep     stosw
        pop     cx
        ret

;------------------------------------------------------------------------------
; f32_install: the layout of the new volume, for the driver
;------------------------------------------------------------------------------
f32_install:
        mov     si, offset f32_bpb
        mov     di, offset f32_param_bpb
        mov     cx, F32_BPB_SIZE
        cld
        rep     movsb
        mov     f32_params, INSTALL_FAKE_BPB or TRACKLAYOUT_IS_GOOD
        jmp     short f32_set_params

;------------------------------------------------------------------------------
; F32_Restore: end the formatting, with the parameters in f32_params: those the
; drive had, or those of the new volume
;------------------------------------------------------------------------------
        public  F32_Restore
F32_Restore:
        mov     f32_params, TRACKLAYOUT_IS_GOOD
f32_set_params:
        mov     word ptr f32_param_bpb + F32_BPB_SIZE, 0 ; no track table
        mov     cx, 4800h + SET_DEVICE_PARAMETERS
f32_ioctl:
        mov     ax, 440Dh
        mov     bl, drive
        inc     bl
        mov     dx, offset f32_params
        int     21h
        ret

f32_set_dpb:
        mov     ax, 7304h
        mov     dl, drive
        inc     dl
        mov     cx, 18h
        mov     di, offset f32_set
        int     21h
        ret

;------------------------------------------------------------------------------
; F32_Report: what REPORT says, with numbers of up to 48 bits
;------------------------------------------------------------------------------
        public  F32_Report
F32_Report      proc    near
        call    crlf
        mov     ax, f32_clusters
        mov     dx, f32_clusters+2
        mov     si, offset f32_msg_total
        call    f32_bytes
        mov     ax, word ptr syssiz
        mov     dx, word ptr syssiz+2
        mov     bx, ax
        or      bx, dx
        jz      frp_bad
        push    ax
        push    dx
        xor     cx, cx
        mov     si, offset f32_msg_system
        call    f32_number
        pop     dx
        pop     ax
        call    f32_cluster_size
        call    u32_div16
        sub     f32_free, ax
        sbb     f32_free+2, dx
frp_bad:
        mov     ax, f32_bad
        mov     dx, f32_bad+2
        mov     bx, ax
        or      bx, dx
        jz      frp_free
        mov     si, offset f32_msg_bad
        call    f32_bytes
frp_free:
        mov     ax, f32_free
        mov     dx, f32_free+2
        mov     si, offset f32_msg_avail
        call    f32_bytes
        mov     ax, 1
        xor     dx, dx
        mov     si, offset f32_msg_size
        call    f32_bytes
        mov     ax, f32_free
        mov     dx, f32_free+2
        xor     cx, cx
        mov     si, offset f32_msg_units
        call    f32_number
        Message msgSerialNumber
        jmp     crlf
F32_Report      endp

f32_cluster_size:                       ; bytes, into BX
        mov     bh, f32_spc
        mov     bl, 0
        shl     bx, 1
        ret

f32_bytes:                              ; of DX:AX clusters, and the text SI
        call    f32_cluster_size
        call    u32_mul16
f32_number:                             ; CX:DX:AX, and the text SI
        call    u48_print
        mov     dx, si
        mov     ah, 09h
        int     21h
        ret

        public  u32_div16, u32_mul16    ; FORMAT.ASM's track counts
        include ..\..\inc\u48math.inc

code    ends
        end
