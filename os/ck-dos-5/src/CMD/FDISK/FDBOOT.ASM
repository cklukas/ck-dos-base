; Copyright (c) 2026 C. Klukas
; SPDX-License-Identifier: MIT
;
; FDBOOT.ASM -- Clean-room pure-8086 LBA + CHS Master Boot Record for CK-DOS 5.0
;
; Relocates from 0000:7C00h to 0000:0600h, scans the 4-entry MBR partition table
; at 07BEh for the active (80h) partition, verifies all other entries are 00h,
; loads the active partition's Volume Boot Record to 0000:7C00h using BIOS EDD
; LBA (INT 13h AH=42h) when supported (with CHS INT 13h AH=02h fallback),
; verifies the 0AA55h signature, and transfers control with DS:SI -> active
; partition entry and DL = BIOS boot drive.

_data   segment public
        assume  cs:_data, ds:_data

        org     600h

mbr_start:
        cli
        xor     ax, ax
        mov     ss, ax
        mov     sp, 7C00h
        mov     ds, ax
        mov     es, ax
        sti

        cld
        mov     si, 7C00h
        mov     di, 0600h
        mov     cx, 0100h
        rep     movsw

        ; Far jump to relocated code at 0000:entry2
        db      0EAh
        dw      offset entry2, 0000h

entry2:
        mov     si, offset tab
        mov     bl, 4
find_act:
        cmp     byte ptr [si], 80h
        je      found_act
        cmp     byte ptr [si], 00h
        jne     bad_tbl
        add     si, 16
        dec     bl
        jnz     find_act
        int     18h                     ; no active partition

found_act:
        mov     bp, si                  ; BP -> active partition entry
chk_rest:
        add     si, 16
        dec     bl
        jz      tbl_ok
        cmp     byte ptr [si], 00h
        je      chk_rest

bad_tbl:
        mov     si, offset m1
        jmp     print_halt

tbl_ok:
        ; Check if partition has non-zero LBA start sector
        mov     ax, word ptr [bp + 8]
        or      ax, word ptr [bp + 10]
        jz      try_chs

        ; Probe BIOS EDD LBA extensions (INT 13h AH=41h BX=55AAh)
        mov     ah, 41h
        mov     bx, 55AAh
        mov     dl, byte ptr [bp]
        int     13h
        jc      try_chs
        cmp     bx, 0AA55h
        jne     try_chs
        test    cl, 01h
        jz      try_chs

        ; Read VBR via INT 13h AH=42h (3 retries)
        mov     di, 3
lba_retry:
        xor     ax, ax
        push    ax                      ; LBA bits 48..63 = 0
        push    ax                      ; LBA bits 32..47 = 0
        push    word ptr [bp + 10]      ; LBA bits 16..31
        push    word ptr [bp + 8]       ; LBA bits 0..15
        push    ax                      ; dest seg = 0000h
        mov     ax, 7C00h
        push    ax                      ; dest off = 7C00h
        mov     ax, 0001h
        push    ax                      ; count = 1 sector
        mov     ax, 0010h
        push    ax                      ; DAP size = 16, res = 0
        mov     si, sp
        mov     dl, byte ptr [bp]
        mov     ah, 42h
        int     13h
        lea     sp, [si + 16]           ; clean up 16-byte DAP preserving CF
        jnc     goboot
        xor     ax, ax
        mov     dl, byte ptr [bp]
        int     13h
        dec     di
        jnz     lba_retry
        ; Fall through to CHS retry as last resort

try_chs:
        mov     di, 5
chs_retry:
        mov     dx, word ptr [bp]       ; DL=drive, DH=head
        mov     cx, word ptr [bp + 2]   ; CL=sec|cyl_hi, CH=cyl_lo
        mov     bx, 7C00h
        mov     ax, 0201h
        int     13h
        jnc     goboot
        xor     ax, ax
        mov     dl, byte ptr [bp]
        int     13h
        dec     di
        jnz     chs_retry
        mov     si, offset m2
        jmp     short print_halt

goboot:
        mov     si, offset m3
        cmp     word ptr ds:[7DFEh], 0AA55h
        jne     print_halt
        mov     si, bp                  ; DS:SI -> active partition entry
        mov     dl, byte ptr [bp]       ; DL = boot drive
        db      0EAh
        dw      7C00h, 0000h

print_halt:
        lodsb
        or      al, al
        jz      halt_loop
        push    si
        mov     bx, 0007h
        mov     ah, 0Eh
        int     10h
        pop     si
        jmp     short print_halt
halt_loop:
        jmp     short halt_loop

include fdisk5.cl1

        org     7BEh
tab:
        db      64 dup (0)
signa   db      55h, 0AAh

_data   ends
        end
