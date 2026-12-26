; Copyright (c) 2026 C. Klukas
; SPDX-License-Identifier: MIT
;
; FORSAVE.ASM -- save on the disk itself what a format overwrites
;
; UNFORMAT brings the disk back from this data.  Its layout is the one that
; MS-DOS 5 and 6 leave on a disk, for FAT32 too:
;
;   the image      header sectors and after them the saved sectors, as a file in
;                  free clusters.  The header names every saved sector and the
;                  sector that holds its copy.
;   the trailer    the first sector of one more cluster, near the end of the
;                  disk: a signature, the date, and where the header is.
;
; CK-DOS puts the image next to the trailer, where files come last, and adds a
; checksum of the image to the header.  The trailer is written last, and an
; older one is erased first.  An empty disk keeps an older image: that may still
; hold what the disk had before it was formatted.

        TITLE   FORSAVE - save the system area
        NAME    FORSAVE

.xlist
        include DOSMAC.INC
        include BPB.INC
        include ERROR.INC
        include FOREQU.INC
        include FORMACRO.INC
        include IOCTL.INC
        include FORSWTCH.INC
.list

; Buffers in fatSpace, which has room for FAT12_SECTORS sectors at least
SV_FAT          equ     0               ; two sectors of the FAT
SV_LIST         equ     2*512           ; a header sector, or the trailer
SV_BUF          equ     3*512           ; sectors on their way to the image
SV_BATCH        equ     8

; The header; the fields that UNFORMAT does not read say what MS-DOS says there
H_HIGH          equ     16h             ; 80h beyond 65535 sectors
H_SECTOR        equ     1Ah             ; its own sector, and the next
H_BYTES         equ     22h             ; of a sector, unless H_HIGH
H_COUNT         equ     24h             ; saved sectors, and below at 52h
H_FATS          equ     26h             ; boot sector and a FAT
H_ROOT          equ     28h             ; sectors of the root, and the first
H_DISK          equ     2Ch             ; 2 = diskette, 10h = hard disk
H_COPIES        equ     2Eh             ; number of FATs
H_RESERVED      equ     2Fh
H_CLUSTER       equ     31h             ; sectors of a cluster
H_TRACK         equ     32h             ; and of a track
H_HIDDEN        equ     34h
H_SECTORS       equ     36h             ; of the header
H_SIZE          equ     38h             ; of a sector
H_DRIVE         equ     41h             ; letter, and H_DISK again
H_CKDOS         equ     44h             ; "CKDV": H_SUM and H_COUNT32 are valid
H_SUM           equ     48h             ; of the image, this being 0 then
H_COUNT32       equ     4Ch
H_COUNT2        equ     52h
H_LIST          equ     54h             ; saved sector and its copy, dwords

; A position in the free clusters from sv_start on
walker          struc
w_clus          dw      0, 0
w_sec           dw      0               ; in it
walker          ends

FAT16_CLUSTER   equ     4086            ; the last one of a 16 bit FAT is not below

data    segment public para 'DATA'
        extrn   SwitchMap:word
        extrn   drive:byte, driveLetter:byte, ExitStatus:byte, fFat32:byte
        extrn   deviceParameters:byte, fatSpace:dword
        extrn   f32_data:word, f32_clusters:word, f32_boot:byte
        extrn   msgSaving:byte, msgNoRoomForControl:byte, msgNoRoomForImage:byte
        extrn   msgCannotSave:byte, msgSaveWrite:byte, msgFormatFailure:byte
        extrn   msgSaveKept:byte, msgSystemOverwrites:byte
        extrn   syssiz:dword
        extrn   Extended_Error_Msg:byte

sv_bpb          equ     deviceParameters.DP_BPB
sv_fatsz        equ     word ptr f32_boot + 24h

sv_data         dw      0, 0            ; first sector of cluster 2
sv_max          dw      0, 0            ; last cluster
sv_spc          dw      0
sv_root         dw      0, 0            ; first cluster of the root of FAT32
sv_low          dw      0, 0            ; the image and /S stay above this cluster

sv_runs         dw      0, 0, 0, 0      ; what to save: first sector, count
                dw      0, 0, 0, 0
                dw      0, 0, 0, 0
sv_runs_end     label   word
sv_run          dw      0               ; the one at hand
sv_count        dw      0, 0            ; sectors of all runs
sv_heads        dw      0               ; header sectors
sv_trailer      dw      0, 0            ; its cluster
sv_start        dw      0, 0            ; the image's first cluster
sv_head         walker  <>              ; the next header sector
sv_copy         walker  <>              ; and the next saved sector
sv_window       dw      0, 0            ; the FAT sector at SV_FAT
sv_sum          dw      0, 0
sv_sp           dw      0

        public  System_Start, System_Room
System_Start    dw      0, 0            ; where /S puts the system, 0 = first cluster
System_Room     dw      0, 0            ; clusters there that no old file has

sv_packet       dw      0, 0, 0, 0, 0   ; of INT 21h AX=7305h

sv_name         db      ':\MIRROR.FIL'
SV_NAME_SIZE    equ     $ - sv_name
sv_sign         db      'AMSESLIFVASRORIMESAEP'
SV_SIGN_SIZE    equ     $ - sv_sign
data    ends

code    segment public para 'CODE'
        assume  cs:code, ds:data, es:nothing

        extrn   crlf:near, Proceed:near, Yes?:near
        extrn   u32_div16:near, u32_mul16:near

;------------------------------------------------------------------------------
; Save_Format: save the system area of the disk, whose format deviceParameters
; has.  If that is not possible, ask whether to format it all the same.  Carry
; set if the disk cannot be written at all; the message is out.
;------------------------------------------------------------------------------
        public  Save_Format
Save_Format     proc    near
        Message msgSaving
        push    es
        call    sv_save
        pop     es
        jc      sfm_failed
        or      ax, ax
        jz      sfm_ret
        Message msgSaveKept
        clc
        ret
sfm_failed:
        cmp     ax, error_write_protect
        jne     sfm_ask
        push    ax
        call    crlf
        Message msgSaveWrite
        pop     ax
        Extended_Message
        Message msgFormatFailure
        mov     ExitStatus, ExitFatal
        stc
sfm_ret:
        ret
sfm_ask:
        push    ax
        call    crlf
        pop     ax
        cmp     ax, offset msgNoRoomForImage
        je      sfm_room
        cmp     ax, offset msgNoRoomForControl
        jne     sfm_cannot
sfm_room:
        mov     dx, ax
        call    Display_Interface
sfm_cannot:
        Message msgCannotSave
        call    Proceed                 ; does not return if the answer is no
        clc
        ret
Save_Format     endp

;------------------------------------------------------------------------------
; System_Harmless: may the system go on the disk?  Ask if its files, SYSSIZ
; bytes, do not fit where they leave alone what UNFORMAT brings back.  Carry set
; if the answer is no.
;------------------------------------------------------------------------------
        public  System_Harmless
System_Harmless proc    near
        mov     ax, word ptr syssiz
        mov     dx, word ptr syssiz+2
        mov     bx, 512
        call    u32_div16
        mov     bh, 0
        mov     bl, sv_bpb.BPB_SECTORSPERCLUSTER
        call    u32_div16
        mov     bx, System_Room
        mov     cx, System_Room+2
        cmp     fFat32, 1               ; on FAT12 and FAT16 DOS starts with the
        sbb     bx, ax                  ; cluster after System_Start
        sbb     cx, dx
        jnc     shl_ret
        Message msgSystemOverwrites
        call    Yes?
        pushf
        call    crlf
        popf
        jnc     shl_ret
        mov     ExitStatus, ExitNo
shl_ret:
        ret
System_Harmless endp

;------------------------------------------------------------------------------
; sv_save: carry set if it failed; AX is a DOS error or a message then.  Else AX
; is 0, or not if the disk is empty and keeps an older image.
;------------------------------------------------------------------------------
sv_save         proc    near
        mov     sv_sp, sp
        mov     es, word ptr fatSpace + 2
        cld
        cmp     sv_bpb.BPB_BYTESPERSECTOR, 512
        jne     ssv_fail
        call    sv_layout
        xor     ax, ax
        mov     System_Room, ax
        mov     System_Room+2, ax
        call    sv_is_empty
        jnc     ssv_new
        mov     bp, offset sv_is_trailer
        call    sv_search
        mov     ax, 1
        jnc     ssv_done
ssv_new:
        call    sv_find_trailer
        call    sv_find_start
        call    sv_erase_trailer
        call    sv_write_image
        call    sv_write_header
        call    sv_write_trailer
        call    sv_find_room
        xor     ax, ax
ssv_done:
        clc
        ret
ssv_fail:                               ; AX is the reason, from anywhere below
        mov     sp, sv_sp
        stc
        ret
sv_save         endp

;------------------------------------------------------------------------------
; sv_layout: where the clusters are, and which sectors the format overwrites:
; the reserved sectors, the first FAT and the root directory.  On FAT32 that is
; the first good cluster, whatever is in it now.
;------------------------------------------------------------------------------
sv_layout       proc    near
        push    es
        push    ds
        pop     es
        mov     di, offset sv_runs
        mov     cx, 12
        xor     ax, ax
        rep     stosw
        pop     es
        mov     sv_window, -1
        mov     sv_window+2, -1
        mov     sv_low, 1
        mov     sv_low+2, 0
        mov     al, sv_bpb.BPB_SECTORSPERCLUSTER
        mov     sv_spc, ax
        mov     ax, sv_bpb.BPB_RESERVEDSECTORS
        cmp     fFat32, 0
        jne     sla_fat32

        mov     sv_runs+4, 1            ; the boot sector
        mov     sv_runs+8, ax
        mov     dx, sv_bpb.BPB_SECTORSPERFAT
        mov     sv_runs+12, dx
        xchg    ax, dx
        mov     bl, sv_bpb.BPB_NUMBEROFFATS
        mov     bh, 0
        push    dx
        mul     bx
        pop     dx
        add     ax, dx
        mov     sv_runs+16, ax
        mov     bx, sv_bpb.BPB_ROOTENTRIES
        add     bx, 15
        mov     cl, 4
        shr     bx, cl
        mov     sv_runs+20, bx
        add     bx, ax
        mov     sv_data, bx
        mov     sv_data+2, 0
        xor     dx, dx
        mov     ax, sv_bpb.BPB_TOTALSECTORS
        or      ax, ax
        jnz     sla_total
        mov     ax, sv_bpb.BPB_BIGTOTALSECTORS
        mov     dx, sv_bpb.BPB_BIGTOTALSECTORS+2
sla_total:
        sub     ax, bx
        sbb     dx, 0
        div     sv_spc
        xor     dx, dx
        inc     ax
        mov     sv_max, ax
        mov     sv_max+2, dx
        jmp     short sla_count

sla_fat32:
        add     ax, sv_fatsz
        mov     dx, sv_fatsz+2
        adc     dx, 0
        mov     sv_runs+4, ax
        mov     sv_runs+6, dx
        xor     ax, ax
        xor     dx, dx
        mov     cx, 1
        mov     di, SV_LIST
        mov     si, 0
        call    sv_io
        mov     ax, es:[di+2Ch]
        mov     sv_root, ax
        mov     ax, es:[di+2Eh]
        mov     sv_root+2, ax
        mov     ax, f32_data
        mov     sv_data, ax
        mov     ax, f32_data+2
        mov     sv_data+2, ax
        mov     ax, f32_clusters
        mov     dx, f32_clusters+2
        add     ax, 1
        adc     dx, 0
        mov     sv_max, ax
        mov     sv_max+2, dx
        mov     ax, 1
        xor     dx, dx
sla_good:
        add     ax, 1
        adc     dx, 0
        call    sv_state
        ja      sla_good                ; bad
        mov     sv_low, ax
        mov     sv_low+2, dx
        call    sv_sector
        mov     sv_runs+8, ax
        mov     sv_runs+10, dx
        mov     ax, sv_spc
        mov     sv_runs+12, ax

sla_count:
        xor     ax, ax
        xor     dx, dx
        mov     bx, offset sv_runs
sla_add:
        add     ax, [bx+4]
        adc     dx, [bx+6]
        add     bx, 8
        cmp     bx, offset sv_runs_end
        jb      sla_add
        mov     sv_count, ax
        mov     sv_count+2, dx
        mov     cx, 3                   ; 8 bytes each after H_LIST
sla_bytes:
        shl     ax, 1
        rcl     dx, 1
        loop    sla_bytes
        add     ax, H_LIST + 511
        adc     dx, 0
        mov     bx, 512
        div     bx
        cmp     ax, 2                   ; as MS-DOS has it
        jae     sla_heads
        mov     al, 2
sla_heads:
        mov     sv_heads, ax
        ret
sv_layout       endp

;------------------------------------------------------------------------------
; sv_is_empty: carry set if no cluster is in use, and the root directory has
; nothing but a label
;------------------------------------------------------------------------------
sv_is_empty     proc    near
        mov     ax, sv_runs+16
        xor     dx, dx
        mov     bp, sv_runs+20
        cmp     fFat32, 0
        je      sem_sector
        mov     ax, sv_root             ; its other clusters would be in use
        mov     dx, sv_root+2
        call    sv_sector
        mov     bp, sv_spc
sem_sector:
        mov     cx, 1
        mov     di, SV_LIST
        mov     si, 0
        call    sv_io
        mov     cx, 512 / 32
sem_entry:
        mov     bl, es:[di]
        or      bl, bl
        jz      sem_clusters            ; the end
        cmp     bl, 0E5h
        je      sem_next
        test    byte ptr es:[di+11], 8  ; a label, or part of a long name
        jz      sem_used
sem_next:
        add     di, 32
        loop    sem_entry
        add     ax, 1
        adc     dx, 0
        dec     bp
        jnz     sem_sector

sem_clusters:
        mov     ax, 2
        xor     dx, dx
sem_cluster:
        call    sv_state
        jae     sem_unused
        cmp     ax, sv_root             ; always in use
        jne     sem_used
        cmp     dx, sv_root+2
        jne     sem_used
sem_unused:
        add     ax, 1
        adc     dx, 0
        cmp     dx, sv_max+2
        jb      sem_cluster
        cmp     ax, sv_max
        jbe     sem_cluster
        stc
        ret
sem_used:
        clc
        ret
sv_is_empty     endp

;------------------------------------------------------------------------------
; sv_search: DX:AX = the last cluster for which the procedure BP sets ZF, in the
; last quarter of the disk; carry set if there is none.  UNFORMAT looks for the
; trailer there, and so does the one of MS-DOS.
;------------------------------------------------------------------------------
sv_search       proc    near
        mov     cx, sv_max              ; CX:BX = the last not to look at
        mov     bx, sv_max+2
        mov     ax, cx
        mov     dx, bx
        shr     bx, 1
        rcr     cx, 1
        shr     bx, 1
        rcr     cx, 1
        neg     bx
        neg     cx
        sbb     bx, 0
        add     cx, ax
        adc     bx, dx
sse_next:
        call    bp
        clc
        je      sse_ret
        sub     ax, 1
        sbb     dx, 0
        cmp     cx, ax
        mov     si, bx
        sbb     si, dx
        jc      sse_next
        stc
sse_ret:
        ret
sv_search       endp

;------------------------------------------------------------------------------
; sv_is_trailer: ZF set if cluster DX:AX holds the trailer of an older image
;------------------------------------------------------------------------------
sv_is_trailer   proc    near
        call    sv_state
        ja      sit_ret                 ; bad
        push    ax
        push    cx
        push    dx
        call    sv_sector
        mov     cx, 1
        mov     di, SV_LIST
        mov     si, 0
        call    sv_io
        add     di, 4
        mov     si, offset sv_sign
        mov     cx, SV_SIGN_SIZE
        repe    cmpsb
        pop     dx
        pop     cx
        pop     ax
sit_ret:
        ret
sv_is_trailer   endp

;------------------------------------------------------------------------------
; sv_find_trailer: sv_trailer, the last free cluster
; sv_erase_trailer: what is there now may be the trailer of an older image
;------------------------------------------------------------------------------
sv_find_trailer proc    near
        mov     bp, offset sv_state
        call    sv_search
        mov     sv_trailer, ax
        mov     sv_trailer+2, dx
        jnc     sft_ret
        mov     ax, offset msgNoRoomForControl
        jmp     ssv_fail
sft_ret:
        ret
sv_find_trailer endp

sv_erase_trailer proc   near
        mov     di, SV_LIST
        call    sv_clear
        call    sv_trailer_sector
        mov     si, 1
        jmp     sv_io
sv_erase_trailer endp

;------------------------------------------------------------------------------
; sv_find_start: sv_start, so that the free clusters from there up to the
; trailer hold the image
;------------------------------------------------------------------------------
sv_find_start   proc    near
        mov     ax, sv_count
        mov     dx, sv_count+2
        add     ax, sv_heads
        adc     dx, 0
        add     ax, sv_spc
        adc     dx, 0
        sub     ax, 1
        sbb     dx, 0
        mov     bx, sv_spc
        call    u32_div16
        mov     cx, ax                  ; BX:CX clusters
        mov     bx, dx
        mov     ax, sv_trailer
        mov     dx, sv_trailer+2
sfs_next:
        sub     ax, 1
        sbb     dx, 0
        cmp     dx, sv_low+2
        jne     sfs_look
        cmp     ax, sv_low
        je      sfs_none
sfs_look:
        call    sv_state
        jne     sfs_next
        sub     cx, 1
        sbb     bx, 0
        mov     si, cx
        or      si, bx
        jnz     sfs_next
        mov     sv_start, ax
        mov     sv_start+2, dx
        ret
sfs_none:
        mov     ax, offset msgNoRoomForImage
        jmp     ssv_fail
sv_find_start   endp

;------------------------------------------------------------------------------
; sv_find_room: System_Start and System_Room, the longest run of free clusters
; below the image: the system files of /S are not to overwrite what UNFORMAT
; brings back
;------------------------------------------------------------------------------
sv_find_room    proc    near
        test    SwitchMap, SWITCH_S
        jz      sfr_ret
        mov     ax, sv_low
        mov     dx, sv_low+2
sfr_run:
        xor     di, di                  ; SI:DI = the one at hand
        xor     si, si
sfr_next:
        add     ax, 1
        adc     dx, 0
        cmp     dx, sv_start+2
        jne     sfr_look
        cmp     ax, sv_start
        je      sfr_ret
sfr_look:
        call    sv_state
        jne     sfr_run
        add     di, 1
        adc     si, 0
        cmp     si, System_Room+2
        jb      sfr_next
        ja      sfr_longest
        cmp     di, System_Room
        jbe     sfr_next
sfr_longest:
        mov     System_Room, di
        mov     System_Room+2, si
        push    ax
        push    dx
        sub     ax, di
        sbb     dx, si
        add     ax, 1
        adc     dx, 0
        mov     System_Start, ax
        mov     System_Start+2, dx
        pop     dx
        pop     ax
        jmp     short sfr_next
sfr_ret:
        ret
sv_find_room    endp

;------------------------------------------------------------------------------
; sv_write_image: copy the sectors to the image, after room for the header
;------------------------------------------------------------------------------
sv_write_image  proc    near
        xor     ax, ax
        mov     sv_sum, ax
        mov     sv_sum+2, ax
        mov     bx, offset sv_head
        call    sv_rewind
        mov     bx, offset sv_copy
        call    sv_rewind
        mov     di, sv_heads
swi_skip:
        mov     cx, di
        call    sv_next
        sub     di, cx
        jnz     swi_skip
        push    sv_copy.w_sec           ; sv_write_header goes this way again
        push    sv_copy.w_clus
        push    sv_copy.w_clus+2

        mov     sv_run, offset sv_runs
swi_run:
        mov     bp, sv_run
        mov     ax, ds:[bp]
        mov     dx, ds:[bp+2]
        push    ds:[bp+4]
        push    ds:[bp+6]
swi_read:
        pop     bx                      ; BX:CX are left of the run
        pop     cx
        mov     si, cx
        or      si, bx
        jz      swi_run_done
        push    cx
        push    bx
        or      bx, bx
        jnz     swi_batch
        cmp     cx, SV_BATCH
        jbe     swi_count
swi_batch:
        mov     cx, SV_BATCH
swi_count:
        mov     di, SV_BUF
        mov     si, 0
        call    sv_io
        call    sv_add_sum
        push    ax
        push    dx
        mov     bp, cx
swi_write:
        push    cx
        mov     cx, bp
        mov     bx, offset sv_copy
        call    sv_next
        mov     si, 1
        call    sv_io
        sub     bp, cx
        mov     ah, cl
        mov     al, 0
        shl     ax, 1
        add     di, ax
        pop     cx
        or      bp, bp
        jnz     swi_write
        pop     dx
        pop     ax
        add     ax, cx
        adc     dx, 0
        pop     bx
        pop     si
        sub     si, cx
        sbb     bx, 0
        push    si
        push    bx
        jmp     short swi_read
swi_run_done:
        add     sv_run, 8
        cmp     sv_run, offset sv_runs_end
        jb      swi_run

        pop     sv_copy.w_clus+2
        pop     sv_copy.w_clus
        pop     sv_copy.w_sec
        ret
sv_write_image  endp

;------------------------------------------------------------------------------
; sv_write_header: the header sectors, the first of them last
;------------------------------------------------------------------------------
sv_write_header proc    near
        mov     bx, offset sv_head
        mov     cx, 1
        call    sv_next
        push    ax
        push    dx
        mov     bp, sv_heads
        mov     di, SV_BUF              ; the first stays there, the others are
        call    sv_clear                ; written from SV_LIST when full
        mov     di, SV_BUF + H_LIST
        mov     bx, offset sv_runs
swh_run:
        mov     ax, [bx]
        mov     dx, [bx+2]
        mov     cx, [bx+4]
        mov     si, [bx+6]
swh_pair:
        push    cx
        or      cx, si
        pop     cx
        jz      swh_run_done
        call    swh_put
        push    ax
        push    bx
        push    cx
        push    dx
        mov     cx, 1
        mov     bx, offset sv_copy
        call    sv_next
        call    swh_put
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        add     ax, 1
        adc     dx, 0
        sub     cx, 1
        sbb     si, 0
        jmp     short swh_pair
swh_run_done:
        add     bx, 8
        cmp     bx, offset sv_runs_end
        jb      swh_run
swh_rest:                               ; also those without pairs
        call    swh_flush
        or      bp, bp
        jnz     swh_rest

        mov     di, SV_BUF
        call    sv_fill_header
        pop     dx
        pop     ax
        mov     es:[di+H_SECTOR], ax
        mov     es:[di+H_SECTOR+2], dx
        mov     bx, ax
        inc     bx
        mov     es:[di+H_SECTOR+4], bx
        mov     es:[di+H_SECTOR+6], dx
        jnz     swh_sum
        inc     word ptr es:[di+H_SECTOR+6]
swh_sum:
        mov     cx, 1
        call    sv_add_sum
        mov     bx, sv_sum
        mov     es:[di+H_SUM], bx
        mov     bx, sv_sum+2
        mov     es:[di+H_SUM+2], bx
        mov     si, 1
        jmp     sv_io
sv_write_header endp

swh_put         proc    near            ; DX:AX; a pair may be in two sectors
        test    di, 511
        jnz     swp_room
        call    swh_flush
swp_room:
        stosw
        xchg    ax, dx
        stosw
        xchg    ax, dx
        ret
swh_put         endp

swh_flush       proc    near            ; the sector that ends at or after DI;
        push    ax                      ; DI = the next one, empty
        push    bx
        push    cx
        push    dx
        push    si
        mov     di, SV_LIST
        cmp     bp, sv_heads
        je      swf_first
        mov     cx, 1
        mov     bx, es:[di]             ; UNFORMAT does not look for a sector
        or      bx, es:[di+2]           ; without a pair
        jz      swf_write
        call    sv_add_sum
swf_write:
        mov     bx, offset sv_head
        call    sv_next
        mov     si, 1
        call    sv_io
swf_first:
        dec     bp
        call    sv_clear
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret
swh_flush       endp

;------------------------------------------------------------------------------
; sv_fill_header: all fields but H_SECTOR and H_SUM, into the sector at ES:DI
;------------------------------------------------------------------------------
sv_fill_header  proc    near
        push    di
        mov     al, driveLetter
        mov     es:[di+H_DRIVE], al
        stosb
        mov     si, offset sv_name
        mov     cx, SV_NAME_SIZE
        rep     movsb
        pop     di
        mov     ax, sv_bpb.BPB_TOTALSECTORS
        or      ax, ax
        mov     word ptr es:[di+H_HIGH], 80h
        jz      sfh_size
        mov     word ptr es:[di+H_HIGH], 0
        mov     word ptr es:[di+H_BYTES], 512
sfh_size:
        mov     word ptr es:[di+H_SIZE], 512
        mov     ax, sv_count
        mov     es:[di+H_COUNT], ax
        mov     es:[di+H_COUNT2], ax
        mov     es:[di+H_COUNT32], ax
        mov     ax, sv_count+2
        mov     es:[di+H_COUNT32+2], ax
        mov     ax, sv_bpb.BPB_SECTORSPERFAT
        inc     ax
        mov     es:[di+H_FATS], ax
        mov     ax, sv_runs+20
        mov     es:[di+H_ROOT], ax
        mov     ax, sv_runs+16
        mov     es:[di+H_ROOT+2], ax
        mov     al, 2
        cmp     deviceParameters.DP_DeviceType, DEV_HARDDISK
        jne     sfh_disk
        mov     al, 10h
sfh_disk:
        mov     es:[di+H_DISK], al
        mov     es:[di+H_DRIVE+1], al
        mov     al, sv_bpb.BPB_NUMBEROFFATS
        mov     es:[di+H_COPIES], al
        mov     ax, sv_bpb.BPB_RESERVEDSECTORS
        mov     es:[di+H_RESERVED], ax
        mov     al, byte ptr sv_spc
        mov     es:[di+H_CLUSTER], al
        mov     ax, sv_bpb.BPB_SECTORSPERTRACK
        mov     es:[di+H_TRACK], ax
        mov     ax, sv_bpb.BPB_HIDDENSECTORS
        mov     es:[di+H_HIDDEN], ax
        mov     ax, sv_heads
        mov     es:[di+H_SECTORS], ax
        mov     word ptr es:[di+H_CKDOS], 'KC'
        mov     word ptr es:[di+H_CKDOS+2], 'VD'
        ret
sv_fill_header  endp

;------------------------------------------------------------------------------
; sv_write_trailer: now that the image is on the disk, say so
;------------------------------------------------------------------------------
sv_write_trailer proc   near
        mov     ah, 0Dh                 ; a disk cache keeps the order, too
        int     21h
        mov     di, SV_LIST
        call    sv_clear
        push    di
        mov     ax, es:[SV_BUF + H_SECTOR]
        stosw
        mov     ax, es:[SV_BUF + H_SECTOR + 2]
        stosw
        mov     si, offset sv_sign
        mov     cx, SV_SIGN_SIZE
        rep     movsb
        mov     ah, 2Ah
        int     21h
        mov     ax, cx                  ; year
        stosw
        mov     ax, dx                  ; day and month
        stosw
        mov     ah, 2Ch
        int     21h
        mov     ax, cx                  ; minute and hour
        stosw
        pop     di
        call    sv_trailer_sector
        mov     si, 1
        call    sv_io
        mov     ah, 0Dh
        int     21h
        ret
sv_write_trailer endp

;------------------------------------------------------------------------------
; sv_rewind: walker BX to the first sector of the image
; sv_next: the walker's next sector, DX:AX, and how many of CX sectors follow
; one another there; it goes on behind them
;------------------------------------------------------------------------------
sv_rewind       proc    near
        mov     ax, sv_start
        mov     [bx].w_clus, ax
        mov     ax, sv_start+2
        mov     [bx].w_clus+2, ax
        mov     [bx].w_sec, 0
        ret
sv_rewind       endp

sv_next         proc    near
        push    si
        mov     ax, [bx].w_clus
        mov     dx, [bx].w_clus+2
        mov     si, sv_spc
        sub     si, [bx].w_sec
        jnz     snx_here
snx_free:
        add     ax, 1
        adc     dx, 0
        call    sv_state
        jne     snx_free
        mov     [bx].w_clus, ax
        mov     [bx].w_clus+2, dx
        mov     [bx].w_sec, 0
        mov     si, sv_spc
snx_here:
        cmp     cx, si
        jbe     snx_count
        mov     cx, si
snx_count:
        call    sv_sector
        add     ax, [bx].w_sec
        adc     dx, 0
        add     [bx].w_sec, cx
        pop     si
        ret
sv_next         endp

;------------------------------------------------------------------------------
; sv_sector: DX:AX = the first sector of cluster DX:AX
; sv_trailer_sector: the same for the trailer, and CX = 1
;------------------------------------------------------------------------------
sv_trailer_sector proc  near
        mov     ax, sv_trailer
        mov     dx, sv_trailer+2
        mov     cx, 1
sv_sector:
        push    bx
        push    cx
        sub     ax, 2
        sbb     dx, 0
        mov     bx, sv_spc
        call    u32_mul16
        add     ax, sv_data
        adc     dx, sv_data+2
        pop     cx
        pop     bx
        ret
sv_trailer_sector endp

;------------------------------------------------------------------------------
; sv_state: what cluster DX:AX is: flags E = free, B = in use, A = bad.  All
; registers are kept.
;------------------------------------------------------------------------------
sv_state        proc    near
        push    ax
        push    bx
        push    cx
        push    dx
        push    di
        mov     di, ax
        cmp     fFat32, 0
        jne     sst_32
        cmp     sv_max, FAT16_CLUSTER
        jae     sst_16
        shr     ax, 1                   ; 12 bits
        pushf
        add     di, ax
        mov     ax, di
        mov     cl, 9
        shr     ax, cl
        call    sst_load
        and     di, 511
        mov     ax, es:[di+SV_FAT]
        mov     cl, 4
        popf
        jnc     sst_even
        shr     ax, cl
sst_even:
        and     ax, 0FFFh
        mov     bx, 0FF7h
        jmp     short sst_low
sst_16:
        mov     al, ah
        mov     ah, 0
        call    sst_load
        and     di, 255
        shl     di, 1
        mov     ax, es:[di+SV_FAT]
        mov     bx, 0FFF7h
sst_low:
        xor     dx, dx
        xor     cx, cx
        jmp     short sst_compare
sst_32:
        mov     bx, 128
        call    u32_div16
        call    sst_load
        and     di, 127
        shl     di, 1
        shl     di, 1
        mov     ax, es:[di+SV_FAT]
        mov     dx, es:[di+SV_FAT+2]
        and     dh, 0Fh
        mov     bx, 0FFF7h
        mov     cx, 0FFFh
sst_compare:
        xor     di, di                  ; 0 = in use, 1 = free, 2 = bad
        sub     bx, ax
        sbb     cx, dx
        or      bx, cx
        jnz     sst_free
        mov     di, 2
sst_free:
        or      ax, dx
        jnz     sst_flags
        inc     di
sst_flags:
        cmp     di, 1
        pop     di
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret
sv_state        endp

sst_load        proc    near            ; the FAT sectors DX:AX and the next
        cmp     ax, sv_window
        jne     ssl_read
        cmp     dx, sv_window+2
        je      ssl_ret
ssl_read:
        mov     sv_window, ax
        mov     sv_window+2, dx
        push    cx
        push    si
        push    di
        add     ax, sv_bpb.BPB_RESERVEDSECTORS
        adc     dx, 0
        mov     cx, 2                   ; an entry of 12 bits may be in both
        mov     di, SV_FAT
        mov     si, 0
        call    sv_io
        pop     di
        pop     si
        pop     cx
ssl_ret:
        ret
sst_load        endp

;------------------------------------------------------------------------------
; sv_io: read (SI = 0) or write (1) CX sectors from DX:AX on at ES:DI.  All
; registers are kept.  An error ends sv_save.
;------------------------------------------------------------------------------
sv_io           proc    near
        push    ax
        push    bx
        push    cx
        push    dx
        mov     bx, offset sv_packet
        mov     [bx], ax
        mov     [bx+2], dx
        mov     [bx+4], cx
        mov     [bx+6], di
        mov     [bx+8], es
        mov     ax, 7305h
        mov     cx, -1
        mov     dl, drive
        inc     dl
        int     21h
        jnc     sio_ok
        jmp     ssv_fail
sio_ok:
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret
sv_io           endp

;------------------------------------------------------------------------------
; sv_add_sum: add the CX sectors at ES:DI to the checksum; UNFORMAT.C has the
; same
;------------------------------------------------------------------------------
sv_add_sum      proc    near
        push    ax
        push    bx
        push    cx
        push    dx
        push    di
        mov     ch, cl
        mov     cl, 0                   ; 256 words each
        mov     bx, sv_sum
        mov     dx, sv_sum+2
sas_word:
        add     bx, es:[di]
        rol     dx, 1
        add     dx, bx
        inc     di
        inc     di
        loop    sas_word
        mov     sv_sum, bx
        mov     sv_sum+2, dx
        pop     di
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret
sv_add_sum      endp

sv_clear        proc    near            ; the sector at ES:DI
        push    cx
        push    di
        xor     ax, ax
        mov     cx, 256
        rep     stosw
        pop     di
        pop     cx
        ret
sv_clear        endp

code    ends
        end
