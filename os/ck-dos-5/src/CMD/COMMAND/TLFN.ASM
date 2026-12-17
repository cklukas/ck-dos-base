; Copyright (c) 2026 C. Klukas
; SPDX-License-Identifier: MIT
;
; TLFN.ASM -- Clean-room pure-8086 LFN support for CK-DOS 5.0 COMMAND.COM
;
; Probes whether VFAT LFN support is active via INT 21h AX=71A0h (or CKLFN
; INT 2Fh AX=CE20h BX='CK'). When inactive, returns CF=1 immediately with
; zero overhead so legacy 8.3 COMMAND.COM paths run untouched.
;
; When active, supports quoted and unquoted Long Filenames in:
;   DIR (8.3 + size + date/time + LFN + 48-bit 7303h bytes free, /B, /W),
;   MD/MKDIR, RD/RMDIR, CD/CHDIR (including LFN CWD display), DEL/ERASE
;   (with LFN wildcards), REN/RENAME, TYPE, and COPY.

        TITLE   TLFN - Clean-room COMMAND.COM LFN handlers
        NAME    TLFN

        INCLUDE comseg.asm

TRANDATA        SEGMENT PUBLIC BYTE

tlfn_msg_dir    db      ' Directory of $'
tlfn_msg_crlf   db      13,10,'$'
tlfn_msg_dtag   db      '    <DIR>         $'
tlfn_msg_files  db      ' File(s) $'
tlfn_msg_bytes  db      ' bytes',13,10,'$'
tlfn_msg_dirs   db      ' Dir(s)  $'
tlfn_msg_free   db      ' bytes free',13,10,'$'
tlfn_msg_fnf    db      'File not found',13,10,'$'
tlfn_msg_err    db      'Unable to complete command',13,10,'$'
tlfn_msg_invdir db      'Invalid directory',13,10,'$'
tlfn_msg_mkerr  db      'Unable to create directory',13,10,'$'
tlfn_msg_rmerr  db      'Invalid path, not directory,',13,10
                db      'or directory not empty',13,10,'$'
tlfn_msg_copied db      '        1 file(s) copied',13,10,'$'
tlfn_msg_star   db      '*.*',0
tlfn_root_def   db      'C:\',0

TRANDATA        ENDS

TRANSPACE       SEGMENT PUBLIC BYTE

tlfn_arg1       db      264 dup (?)
tlfn_arg2       db      264 dup (?)
tlfn_tmp        db      264 dup (?)
tlfn_wfd        db      320 dup (?)
tlfn_fbuf       db      512 dup (?)
tlfn_free_pkt   db      48 dup (?)
tlfn_u48_w0     dw      ?
tlfn_u48_w1     dw      ?
tlfn_u48_w2     dw      ?
tlfn_num_buf    db      24 dup (?)
tlfn_fcnt_lo    dw      ?
tlfn_fcnt_hi    dw      ?
tlfn_dcnt_lo    dw      ?
tlfn_dcnt_hi    dw      ?
tlfn_fbyt_lo    dw      ?
tlfn_fbyt_hi    dw      ?
tlfn_fbyt_w2    dw      ?
tlfn_sw_bare    db      ?
tlfn_sw_wide    db      ?
tlfn_wcol       db      ?
tlfn_h1         dw      ?
tlfn_h2         dw      ?
tlfn_find_h     dw      ?
tlfn_ftime      dw      ?
tlfn_fdate      dw      ?
tlfn_any_del    db      ?
tlfn_has_quote  db      ?

TRANSPACE       ENDS

TRANCODE        SEGMENT PUBLIC BYTE
        ASSUME  CS:TRANGROUP, DS:TRANGROUP, ES:TRANGROUP

        PUBLIC  TLFN_DIR
        PUBLIC  TLFN_MD
        PUBLIC  TLFN_RD
        PUBLIC  TLFN_CD
        PUBLIC  TLFN_DEL
        PUBLIC  TLFN_REN
        PUBLIC  TLFN_TYPE
        PUBLIC  TLFN_COPY

;==============================================================================
; tlfn_is_active: Check if LFN driver (INT 21h 71A0h) is active -> CF=0 yes
;==============================================================================
tlfn_is_active  proc    near
        push    ax
        push    bx
        push    cx
        push    dx
        push    di
        ; Fast check for CKLFN via INT 2Fh CE20h BX='CK' first
        push    es
        mov     ax, 0CE20h
        mov     bx, 434Bh
        int     2Fh
        pop     es
        cmp     ax, 4F4Bh
        je      tia_yes
        ; Also probe generic DOS 7 / Win95 INT 21h AX=71A0h on current drive
        mov     ah, 19h
        int     21h
        add     al, 'A'
        mov     byte ptr [tlfn_tmp], al
        mov     byte ptr [tlfn_tmp + 1], ':'
        mov     byte ptr [tlfn_tmp + 2], '\'
        mov     byte ptr [tlfn_tmp + 3], 0
        mov     ax, 71A0h
        mov     dx, offset TRANGROUP:tlfn_tmp
        mov     di, offset TRANGROUP:tlfn_free_pkt
        mov     cx, 16
        stc
        int     21h
        jc      tia_no
        cmp     ax, 7100h
        je      tia_no
tia_yes:
        clc
        jmp     short tia_ret
tia_no:
        stc
tia_ret:
        pop     di
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret
tlfn_is_active  endp

;==============================================================================
; tlfn_next_token: Parse next token (supporting "..." quotes!) from DS:SI
; Input:  SI -> current position in CR-terminated tail (starts at 81h)
;         DI -> destination ASCIIZ buffer (max 255 chars)
; Output: CF=0 -> token extracted, SI advanced past token, AL=1 if was quoted
;         CF=1 -> end of line (CR or NUL)
;==============================================================================
tlfn_next_token proc    near
        mov     byte ptr [tlfn_has_quote], 0
tnt_skip:
        mov     al, [si]
        cmp     al, 0Dh
        je      tnt_eol
        or      al, al
        jz      tnt_eol
        cmp     al, ' '
        je      tnt_s_inc
        cmp     al, 9
        je      tnt_s_inc
        cmp     al, ','
        je      tnt_s_inc
        cmp     al, ';'
        jne     tnt_start
tnt_s_inc:
        inc     si
        jmp     short tnt_skip

tnt_eol:
        mov     byte ptr [di], 0
        stc
        ret

tnt_start:
        mov     cx, 255
        cmp     al, '"'
        jne     tnt_unq
        mov     byte ptr [tlfn_has_quote], 1
        inc     si
tnt_qlp:
        mov     al, [si]
        cmp     al, 0Dh
        je      tnt_end
        or      al, al
        jz      tnt_end
        inc     si
        cmp     al, '"'
        je      tnt_end
        stosb
        loop    tnt_qlp
        jmp     short tnt_end

tnt_unq:
        mov     al, [si]
        cmp     al, 0Dh
        je      tnt_end
        or      al, al
        jz      tnt_end
        cmp     al, ' '
        je      tnt_end
        cmp     al, 9
        je      tnt_end
        cmp     al, ','
        je      tnt_end
        cmp     al, ';'
        je      tnt_end
        cmp     al, '"'
        je      tnt_q_mid
        stosb
        inc     si
        loop    tnt_unq
        jmp     short tnt_end

tnt_q_mid:
        ; Quoted segment mid-token (e.g. C:\"My Dir")
        mov     byte ptr [tlfn_has_quote], 1
        inc     si
tnt_qm_lp:
        mov     al, [si]
        cmp     al, 0Dh
        je      tnt_end
        or      al, al
        jz      tnt_end
        inc     si
        cmp     al, '"'
        je      tnt_unq
        stosb
        loop    tnt_qm_lp

tnt_end:
        mov     byte ptr [di], 0
        mov     al, [tlfn_has_quote]
        clc
        ret
tlfn_next_token endp

; Check if ASCIIZ string at SI contains '*' or '?' -> ZF=1 if wildcard
tlfn_has_wild   proc    near
        push    si
thw_lp:
        mov     al, [si]
        or      al, al
        jz      thw_no
        cmp     al, '*'
        je      thw_yes
        cmp     al, '?'
        je      thw_yes
        inc     si
        jmp     short thw_lp
thw_yes:
        pop     si
        xor     ax, ax
        ret
thw_no:
        pop     si
        or      sp, sp
        ret
tlfn_has_wild   endp

;==============================================================================
; TLFN_DIR: LFN-aware DIR (8.3 + size + date/time + LFN + 48-bit free space)
;==============================================================================
TLFN_DIR        proc    near
        call    tlfn_is_active
        jnc     tdir_go
        stc
        ret

tdir_go:
        cld
        mov     byte ptr [tlfn_sw_bare], 0
        mov     byte ptr [tlfn_sw_wide], 0
        mov     byte ptr [tlfn_wcol], 0
        mov     byte ptr [tlfn_arg1], 0

        ; Parse switches (/B, /W) and optional path/pattern from DS:81h
        mov     si, 81h
tdir_tok_lp:
        mov     di, offset TRANGROUP:tlfn_tmp
        call    tlfn_next_token
        jc      tdir_parsed
        cmp     byte ptr [tlfn_tmp], '/'
        jne     tdir_set_arg
        mov     al, byte ptr [tlfn_tmp + 1]
        and     al, 0DFh
        cmp     al, 'B'
        jne     tdir_chk_w
        mov     byte ptr [tlfn_sw_bare], 1
        jmp     short tdir_tok_lp
tdir_chk_w:
        cmp     al, 'W'
        jne     tdir_tok_lp
        mov     byte ptr [tlfn_sw_wide], 1
        jmp     short tdir_tok_lp
tdir_set_arg:
        ; Copy tlfn_tmp -> tlfn_arg1
        push    si
        mov     si, offset TRANGROUP:tlfn_tmp
        mov     di, offset TRANGROUP:tlfn_arg1
tdir_cp1:
        lodsb
        stosb
        or      al, al
        jnz     tdir_cp1
        pop     si
        jmp     short tdir_tok_lp

tdir_parsed:
        ; Build search pattern in tlfn_arg2:
        ; If tlfn_arg1 is empty -> "*.*"
        ; If tlfn_arg1 ends in '\' or ':' -> append "*.*"
        ; Else if no wildcards and tlfn_arg1 is an existing dir -> append "\*.*"
        cmp     byte ptr [tlfn_arg1], 0
        jne     tdir_has_arg
        mov     si, offset TRANGROUP:tlfn_msg_star
        mov     di, offset TRANGROUP:tlfn_arg2
        call    tlfn_strcpy
        jmp     short tdir_canonical

tdir_has_arg:
        mov     si, offset TRANGROUP:tlfn_arg1
        mov     di, offset TRANGROUP:tlfn_arg2
        call    tlfn_strcpy
        ; Check trailing '\' or ':'
        dec     di                      ; DI -> NUL
        mov     al, byte ptr [di - 1]
        cmp     al, '\'
        je      tdir_app_star
        cmp     al, ':'
        je      tdir_app_star
        ; If no wildcards, check if tlfn_arg2 is an existing directory via 7143h BL=0
        mov     si, offset TRANGROUP:tlfn_arg2
        call    tlfn_has_wild
        je      tdir_canonical
        mov     ax, 7143h
        xor     bl, bl
        mov     dx, offset TRANGROUP:tlfn_arg2
        int     21h
        jc      tdir_canonical
        test    cl, 10h                 ; ATTR_DIRECTORY?
        jz      tdir_canonical
        mov     byte ptr [di], '\'
        inc     di
tdir_app_star:
        mov     si, offset TRANGROUP:tlfn_msg_star
        call    tlfn_strcpy

tdir_canonical:
        ; Resolve canonical LFN path for header ("Directory of ...") via 7160h CL=0
        mov     ax, 7160h
        mov     cx, 0000h
        mov     si, offset TRANGROUP:tlfn_arg2
        mov     di, offset TRANGROUP:tlfn_tmp
        int     21h
        jc      tdir_hdr_skip
        ; Strip pattern after last '\' from tlfn_tmp for header display
        mov     di, offset TRANGROUP:tlfn_tmp
        mov     bx, di
tdir_fsl:
        mov     al, [di]
        or      al, al
        jz      tdir_fsl_end
        cmp     al, '\'
        jne     tdir_fsl_nxt
        mov     bx, di
tdir_fsl_nxt:
        inc     di
        jmp     short tdir_fsl
tdir_fsl_end:
        mov     ax, offset TRANGROUP:tlfn_tmp + 3
        cmp     bx, ax
        jbe     tdir_hdr_root
        mov     byte ptr [bx], 0
        jmp     short tdir_hdr_pr
tdir_hdr_root:
        mov     byte ptr [bx + 1], 0

tdir_hdr_pr:
        cmp     byte ptr [tlfn_sw_bare], 0
        jne     tdir_hdr_skip
        mov     dx, offset TRANGROUP:tlfn_msg_crlf
        call    tlfn_puts
        mov     dx, offset TRANGROUP:tlfn_msg_dir
        call    tlfn_puts
        mov     si, offset TRANGROUP:tlfn_tmp
        call    tlfn_puts_z
        mov     dx, offset TRANGROUP:tlfn_msg_crlf
        call    tlfn_puts
        mov     dx, offset TRANGROUP:tlfn_msg_crlf
        call    tlfn_puts

tdir_hdr_skip:
        xor     ax, ax
        mov     [tlfn_fcnt_lo], ax
        mov     [tlfn_fcnt_hi], ax
        mov     [tlfn_dcnt_lo], ax
        mov     [tlfn_dcnt_hi], ax
        mov     [tlfn_fbyt_lo], ax
        mov     [tlfn_fbyt_hi], ax
        mov     [tlfn_fbyt_w2], ax

        ; LFN FindFirst (714Eh, SI=1 DOS date/time, CX=0010h allow dirs + normal)
        mov     ax, 714Eh
        mov     cx, 0010h
        mov     si, 1
        mov     dx, offset TRANGROUP:tlfn_arg2
        mov     di, offset TRANGROUP:tlfn_wfd
        int     21h
        jnc     tdir_have_h
        mov     dx, offset TRANGROUP:tlfn_msg_fnf
        call    tlfn_puts
        clc
        ret

tdir_have_h:
        mov     [tlfn_find_h], ax

tdir_loop:
        call    tdir_print_entry
        ; LFN FindNext (714Fh)
        mov     ax, 714Fh
        mov     bx, [tlfn_find_h]
        mov     si, 1
        mov     di, offset TRANGROUP:tlfn_wfd
        int     21h
        jnc     tdir_loop

        ; LFN FindClose (71A1h)
        mov     ax, 71A1h
        mov     bx, [tlfn_find_h]
        int     21h

        cmp     byte ptr [tlfn_sw_bare], 0
        jne     tdir_ret
        cmp     byte ptr [tlfn_sw_wide], 0
        je      tdir_summary
        cmp     byte ptr [tlfn_wcol], 0
        je      tdir_summary
        mov     dx, offset TRANGROUP:tlfn_msg_crlf
        call    tlfn_puts

tdir_summary:
        ; Print "<files> File(s) <bytes> bytes"
        mov     ax, [tlfn_fcnt_lo]
        mov     dx, [tlfn_fcnt_hi]
        xor     cx, cx
        mov     bl, 10
        call    tlfn_print_u48_pad
        mov     dx, offset TRANGROUP:tlfn_msg_files
        call    tlfn_puts
        mov     ax, [tlfn_fbyt_lo]
        mov     dx, [tlfn_fbyt_hi]
        mov     cx, [tlfn_fbyt_w2]
        mov     bl, 14
        call    tlfn_print_u48_pad
        mov     dx, offset TRANGROUP:tlfn_msg_bytes
        call    tlfn_puts

        ; Print "<dirs> Dir(s)  <free_bytes> bytes free"
        mov     ax, [tlfn_dcnt_lo]
        mov     dx, [tlfn_dcnt_hi]
        xor     cx, cx
        mov     bl, 10
        call    tlfn_print_u48_pad
        mov     dx, offset TRANGROUP:tlfn_msg_dirs
        call    tlfn_puts
        call    tdir_print_free
        mov     dx, offset TRANGROUP:tlfn_msg_free
        call    tlfn_puts

tdir_ret:
        clc
        ret
TLFN_DIR        endp

; Print one entry from tlfn_wfd (updating file/dir/byte totals)
tdir_print_entry proc   near
        test    byte ptr [tlfn_wfd + 0], 10h
        jz      tpe_file
        add     word ptr [tlfn_dcnt_lo], 1
        adc     word ptr [tlfn_dcnt_hi], 0
        jmp     short tpe_fmt
tpe_file:
        add     word ptr [tlfn_fcnt_lo], 1
        adc     word ptr [tlfn_fcnt_hi], 0
        mov     ax, word ptr [tlfn_wfd + 20h]
        mov     dx, word ptr [tlfn_wfd + 22h]
        add     [tlfn_fbyt_lo], ax
        adc     [tlfn_fbyt_hi], dx
        adc     word ptr [tlfn_fbyt_w2], 0

tpe_fmt:
        ; /B bare format: just print cFileName + CRLF
        cmp     byte ptr [tlfn_sw_bare], 0
        je      tpe_chk_wide
        mov     si, offset TRANGROUP:tlfn_wfd + 2Ch
        call    tlfn_puts_z
        mov     dx, offset TRANGROUP:tlfn_msg_crlf
        call    tlfn_puts
        ret

tpe_chk_wide:
        cmp     byte ptr [tlfn_sw_wide], 0
        je      tpe_full
        ; /W wide format: 5 columns of 16 chars
        mov     si, offset TRANGROUP:tlfn_wfd + 2Ch
        mov     cx, 15
tpe_w_lp:
        lodsb
        or      al, al
        jz      tpe_w_pad
        call    tlfn_putc
        loop    tpe_w_lp
        mov     al, ' '
        call    tlfn_putc
        jmp     short tpe_w_col
tpe_w_pad:
        inc     cx
tpe_w_sp:
        mov     al, ' '
        call    tlfn_putc
        loop    tpe_w_sp
tpe_w_col:
        inc     byte ptr [tlfn_wcol]
        cmp     byte ptr [tlfn_wcol], 5
        jb      tpe_w_ret
        mov     byte ptr [tlfn_wcol], 0
        mov     dx, offset TRANGROUP:tlfn_msg_crlf
        call    tlfn_puts
tpe_w_ret:
        ret

tpe_full:
        ; Standard DOS 7.1 / Win95 DIR line:
        ; "FILENAME EXT  <DIR> / 12345678  MM-DD-YY  HH:MMa Long Filename"
        ; 1) 8.3 short name (cAlternateFileName at +130h, or cFileName if empty)
        mov     si, offset TRANGROUP:tlfn_wfd + 130h
        cmp     byte ptr [si], 0
        jne     tpe_sfn_pr
        mov     si, offset TRANGROUP:tlfn_wfd + 2Ch
tpe_sfn_pr:
        ; Handle "." and ".." directly (12-char left-aligned field)
        cmp     byte ptr [si], '.'
        jne     tpe_std_sfn
        mov     cx, 12
tpe_dot_lp:
        mov     al, [si]
        or      al, al
        jz      tpe_dot_pad
        call    tlfn_putc
        inc     si
        loop    tpe_dot_lp
        jmp     short tpe_size
tpe_dot_pad:
        mov     al, ' '
        call    tlfn_putc
        loop    tpe_dot_pad
        jmp     short tpe_size

tpe_std_sfn:
        ; Print 8-char base + ' ' + 3-char ext
        mov     cx, 8
tpe_base:
        mov     al, [si]
        or      al, al
        jz      tpe_b_pad
        cmp     al, '.'
        je      tpe_b_pad
        call    tlfn_putc
        inc     si
        loop    tpe_base
        jmp     short tpe_find_dot
tpe_b_pad:
        mov     al, ' '
        call    tlfn_putc
        loop    tpe_b_pad
tpe_find_dot:
        mov     al, ' '
        call    tlfn_putc
        cmp     byte ptr [si], '.'
        jne     tpe_no_ext
        inc     si
        mov     cx, 3
tpe_ext:
        mov     al, [si]
        or      al, al
        jz      tpe_e_pad
        call    tlfn_putc
        inc     si
        loop    tpe_ext
        jmp     short tpe_size
tpe_no_ext:
        mov     cx, 3
tpe_e_pad:
        mov     al, ' '
        call    tlfn_putc
        loop    tpe_e_pad

tpe_size:
        test    byte ptr [tlfn_wfd + 0], 10h
        jz      tpe_pr_sz
        mov     dx, offset TRANGROUP:tlfn_msg_dtag
        call    tlfn_puts
        jmp     short tpe_datetime
tpe_pr_sz:
        mov     al, ' '
        call    tlfn_putc
        mov     ax, word ptr [tlfn_wfd + 20h]
        mov     dx, word ptr [tlfn_wfd + 22h]
        xor     cx, cx
        mov     bl, 15
        call    tlfn_print_u48_pad
        mov     al, ' '
        call    tlfn_putc
        mov     al, ' '
        call    tlfn_putc

tpe_datetime:
        ; Print DOS date MM-DD-YY from word at +16h
        mov     bx, word ptr [tlfn_wfd + 16h]
        mov     ax, bx
        mov     cl, 5
        shr     ax, cl
        and     ax, 0Fh                 ; month
        call    tlfn_print_2dig_0
        mov     al, '-'
        call    tlfn_putc
        mov     ax, bx
        and     ax, 1Fh                 ; day
        call    tlfn_print_2dig_0
        mov     al, '-'
        call    tlfn_putc
        mov     ax, bx
        mov     cl, 9
        shr     ax, cl
        add     ax, 80                  ; year - 1900
tpe_yr_mod:
        cmp     ax, 100
        jb      tpe_yr_ok
        sub     ax, 100
        jmp     short tpe_yr_mod
tpe_yr_ok:
        call    tlfn_print_2dig_0
        mov     al, ' '
        call    tlfn_putc
        mov     al, ' '
        call    tlfn_putc

        ; Print DOS time HH:MMa/p from word at +14h
        mov     bx, word ptr [tlfn_wfd + 14h]
        mov     ax, bx
        mov     cl, 11
        shr     ax, cl                  ; hour 0..23
        mov     dl, 'a'
        cmp     ax, 12
        jb      tpe_hr_am
        mov     dl, 'p'
        je      tpe_hr_ok
        sub     ax, 12
        jmp     short tpe_hr_ok
tpe_hr_am:
        or      ax, ax
        jnz     tpe_hr_ok
        mov     ax, 12
tpe_hr_ok:
        push    dx
        call    tlfn_print_2dig_sp
        mov     al, ':'
        call    tlfn_putc
        mov     ax, bx
        mov     cl, 5
        shr     ax, cl
        and     ax, 3Fh                 ; minute
        call    tlfn_print_2dig_0
        pop     dx
        mov     al, dl
        call    tlfn_putc
        mov     al, ' '
        call    tlfn_putc

        ; Print full Long Filename (cFileName at +2Ch) + CRLF!
        mov     si, offset TRANGROUP:tlfn_wfd + 2Ch
        call    tlfn_puts_z
        mov     dx, offset TRANGROUP:tlfn_msg_crlf
        call    tlfn_puts
        ret
tdir_print_entry endp

; Print exact 48-bit free space via INT 21h AX=7303h (with AH=36h fallback)
tdir_print_free proc    near
        ; Determine drive root "X:\" from tlfn_tmp[0] (or current drive)
        mov     al, byte ptr [tlfn_tmp]
        cmp     byte ptr [tlfn_tmp + 1], ':'
        je      tpf_drv_ok
        mov     ah, 19h
        int     21h
        add     al, 'A'
tpf_drv_ok:
        mov     byte ptr [tlfn_arg1], al
        mov     byte ptr [tlfn_arg1 + 1], ':'
        mov     byte ptr [tlfn_arg1 + 2], '\'
        mov     byte ptr [tlfn_arg1 + 3], 0

        mov     word ptr [tlfn_free_pkt + 0], 44
        mov     word ptr [tlfn_free_pkt + 2], 0
        mov     ax, 7303h
        mov     dx, offset TRANGROUP:tlfn_arg1
        mov     di, offset TRANGROUP:tlfn_free_pkt
        mov     cx, 44
        int     21h
        jc      tpf_legacy
        ; Bytes free = AvailableClusters (+0Ch, 32-bit) * (SPC (+04h) * BPS (+08h))
        mov     ax, word ptr [tlfn_free_pkt + 04h]
        mul     word ptr [tlfn_free_pkt + 08h]
        mov     bx, ax                  ; BX = bytes_per_cluster
        mov     ax, word ptr [tlfn_free_pkt + 0Ch]
        mov     dx, word ptr [tlfn_free_pkt + 0Eh]
        call    tlfn_mul32_16           ; CX:DX:AX = 48-bit free bytes
        mov     bl, 14
        call    tlfn_print_u48_pad
        ret

tpf_legacy:
        mov     dl, byte ptr [tlfn_arg1]
        sub     dl, 'A' - 1
        mov     ah, 36h
        int     21h
        cmp     ax, 0FFFFh
        je      tpf_zero
        mul     cx                      ; AX = bytes per cluster
        mul     bx                      ; DX:AX = bytes free
        xor     cx, cx
        mov     bl, 14
        call    tlfn_print_u48_pad
        ret
tpf_zero:
        xor     ax, ax
        xor     dx, dx
        xor     cx, cx
        mov     bl, 14
        call    tlfn_print_u48_pad
        ret
tdir_print_free endp

;==============================================================================
; TLFN_MD / TLFN_RD / TLFN_CD / TLFN_DEL / TLFN_REN / TLFN_TYPE / TLFN_COPY
;==============================================================================
TLFN_MD         proc    near
        call    tlfn_is_active
        jnc     tmd_go
        stc
        ret
tmd_go:
        cld
        mov     si, 81h
        mov     di, offset TRANGROUP:tlfn_arg1
        call    tlfn_next_token
        jc      tmd_err
        mov     ax, 7139h
        mov     dx, offset TRANGROUP:tlfn_arg1
        int     21h
        jnc     tmd_ok
tmd_err:
        mov     dx, offset TRANGROUP:tlfn_msg_mkerr
        call    tlfn_puts
tmd_ok:
        clc
        ret
TLFN_MD         endp

TLFN_RD         proc    near
        call    tlfn_is_active
        jnc     trd_go
        stc
        ret
trd_go:
        cld
        mov     si, 81h
        mov     di, offset TRANGROUP:tlfn_arg1
        call    tlfn_next_token
        jc      trd_err
        mov     ax, 713Ah
        mov     dx, offset TRANGROUP:tlfn_arg1
        int     21h
        jnc     trd_ok
trd_err:
        mov     dx, offset TRANGROUP:tlfn_msg_rmerr
        call    tlfn_puts
trd_ok:
        clc
        ret
TLFN_RD         endp

TLFN_CD         proc    near
        call    tlfn_is_active
        jnc     tcd_go
        stc
        ret
tcd_go:
        cld
        mov     si, 81h
        mov     di, offset TRANGROUP:tlfn_arg1
        call    tlfn_next_token
        jc      tcd_show_cur
        ; Check if arg is just "X:" -> show current LFN dir of drive X:
        cmp     byte ptr [tlfn_arg1 + 1], ':'
        jne     tcd_change
        cmp     byte ptr [tlfn_arg1 + 2], 0
        jne     tcd_change
        mov     al, byte ptr [tlfn_arg1]
        and     al, 0DFh
        mov     dl, al
        sub     dl, 'A' - 1
        jmp     short tcd_print_drv
tcd_show_cur:
        mov     ah, 19h
        int     21h
        mov     dl, al
        inc     dl
        add     al, 'A'
tcd_print_drv:
        push    ax
        mov     ax, 7147h
        mov     si, offset TRANGROUP:tlfn_tmp
        int     21h
        pop     ax
        jc      tcd_err
        call    tlfn_putc
        mov     al, ':'
        call    tlfn_putc
        mov     al, '\'
        call    tlfn_putc
        mov     si, offset TRANGROUP:tlfn_tmp
        call    tlfn_puts_z
        mov     dx, offset TRANGROUP:tlfn_msg_crlf
        call    tlfn_puts
        clc
        ret

tcd_change:
        mov     ax, 713Bh
        mov     dx, offset TRANGROUP:tlfn_arg1
        int     21h
        jnc     tcd_ok
tcd_err:
        mov     dx, offset TRANGROUP:tlfn_msg_invdir
        call    tlfn_puts
tcd_ok:
        clc
        ret
TLFN_CD         endp

TLFN_DEL        proc    near
        call    tlfn_is_active
        jnc     tdel_go
        stc
        ret
tdel_go:
        cld
        mov     si, 81h
        mov     di, offset TRANGROUP:tlfn_arg1
        call    tlfn_next_token
        jc      tdel_fnf

        ; Extract directory prefix of tlfn_arg1 into tlfn_arg2
        mov     si, offset TRANGROUP:tlfn_arg1
        mov     di, offset TRANGROUP:tlfn_arg2
        call    tlfn_copy_dir_prefix

        ; Enumerate matching non-dir/non-hidden/non-sys files via 714Eh/714Fh
        mov     byte ptr [tlfn_any_del], 0
        mov     ax, 714Eh
        mov     cx, 0000h               ; normal files only
        mov     si, 1
        mov     dx, offset TRANGROUP:tlfn_arg1
        mov     di, offset TRANGROUP:tlfn_wfd
        int     21h
        jc      tdel_fnf
        mov     [tlfn_find_h], ax

tdel_lp:
        ; Build full path = tlfn_arg2 (prefix) + cFileName into tlfn_tmp
        mov     si, offset TRANGROUP:tlfn_arg2
        mov     di, offset TRANGROUP:tlfn_tmp
        call    tlfn_strcpy
        dec     di
        mov     si, offset TRANGROUP:tlfn_wfd + 2Ch
        call    tlfn_strcpy

        mov     ax, 7141h
        xor     cx, cx
        xor     si, si
        mov     dx, offset TRANGROUP:tlfn_tmp
        int     21h
        jc      tdel_nxt
        mov     byte ptr [tlfn_any_del], 1

tdel_nxt:
        mov     ax, 714Fh
        mov     bx, [tlfn_find_h]
        mov     si, 1
        mov     di, offset TRANGROUP:tlfn_wfd
        int     21h
        jnc     tdel_lp

        mov     ax, 71A1h
        mov     bx, [tlfn_find_h]
        int     21h

        cmp     byte ptr [tlfn_any_del], 0
        jne     tdel_ok
tdel_fnf:
        mov     dx, offset TRANGROUP:tlfn_msg_fnf
        call    tlfn_puts
tdel_ok:
        clc
        ret
TLFN_DEL        endp

TLFN_REN        proc    near
        call    tlfn_is_active
        jnc     tren_go
        stc
        ret
tren_go:
        cld
        mov     si, 81h
        mov     di, offset TRANGROUP:tlfn_arg1
        call    tlfn_next_token
        jc      tren_err
        mov     di, offset TRANGROUP:tlfn_arg2
        call    tlfn_next_token
        jc      tren_err

        ; If tlfn_arg2 has no '\' or ':', prepend directory prefix of tlfn_arg1
        mov     si, offset TRANGROUP:tlfn_arg2
tren_chk_p:
        mov     al, [si]
        or      al, al
        jz      tren_prep
        cmp     al, '\'
        je      tren_do
        cmp     al, ':'
        je      tren_do
        inc     si
        jmp     short tren_chk_p

tren_prep:
        mov     si, offset TRANGROUP:tlfn_arg1
        mov     di, offset TRANGROUP:tlfn_tmp
        call    tlfn_copy_dir_prefix
        dec     di
        mov     si, offset TRANGROUP:tlfn_arg2
        call    tlfn_strcpy
        mov     di, offset TRANGROUP:tlfn_tmp
        jmp     short tren_call

tren_do:
        mov     di, offset TRANGROUP:tlfn_arg2
tren_call:
        mov     ax, 7156h
        mov     dx, offset TRANGROUP:tlfn_arg1
        int     21h
        jnc     tren_ok
tren_err:
        mov     dx, offset TRANGROUP:tlfn_msg_err
        call    tlfn_puts
tren_ok:
        clc
        ret
TLFN_REN        endp

TLFN_TYPE       proc    near
        call    tlfn_is_active
        jnc     ttype_go
        stc
        ret
ttype_go:
        cld
        mov     si, 81h
        mov     di, offset TRANGROUP:tlfn_arg1
        call    tlfn_next_token
        jc      ttype_fnf

        ; Open read-only via 716Ch
        mov     ax, 716Ch
        mov     bx, 0000h               ; read-only
        xor     cx, cx
        mov     dx, 0001h               ; open existing
        mov     si, offset TRANGROUP:tlfn_arg1
        int     21h
        jc      ttype_fnf
        mov     [tlfn_h1], ax

ttype_lp:
        mov     ah, 3Fh
        mov     bx, [tlfn_h1]
        mov     cx, 512
        mov     dx, offset TRANGROUP:tlfn_fbuf
        int     21h
        jc      ttype_close
        or      ax, ax
        jz      ttype_close

        ; Scan for Ctrl+Z (1Ah) EOF marker
        push    ax                      ; preserve bytes read across SCASB
        mov     cx, ax
        mov     di, offset TRANGROUP:tlfn_fbuf
        mov     al, 1Ah
        repne   scasb
        jne     ttype_wr_all
        ; Found 1Ah: write bytes before 1Ah and stop!
        pop     ax
        sub     di, offset TRANGROUP:tlfn_fbuf + 1
        mov     cx, di
        jcxz    ttype_close
        mov     ah, 40h
        mov     bx, 1
        mov     dx, offset TRANGROUP:tlfn_fbuf
        int     21h
        jmp     short ttype_close

ttype_wr_all:
        pop     cx
        mov     ah, 40h
        mov     bx, 1
        mov     dx, offset TRANGROUP:tlfn_fbuf
        int     21h
        jmp     short ttype_lp

ttype_close:
        mov     ah, 3Eh
        mov     bx, [tlfn_h1]
        int     21h
        clc
        ret

ttype_fnf:
        mov     dx, offset TRANGROUP:tlfn_msg_fnf
        call    tlfn_puts
        clc
        ret
TLFN_TYPE       endp

TLFN_COPY       proc    near
        call    tlfn_is_active
        jnc     tcopy_chk
        stc
        ret

tcopy_chk:
        ; Only intercept COPY when quotes or LFN (>12 char non-switch arg) present;
        ; let legacy COPY handle '+', CON, /A, /B, wildcards on 8.3!
        cld
        mov     si, 81h
        mov     byte ptr [tlfn_any_del], 0 ; reuse as "needs LFN COPY" flag
tcopy_scan:
        mov     al, [si]
        cmp     al, 0Dh
        je      tcopy_scan_end
        or      al, al
        jz      tcopy_scan_end
        cmp     al, '+'
        je      tcopy_fallback
        cmp     al, '"'
        jne     tcopy_snxt
        mov     byte ptr [tlfn_any_del], 1
tcopy_snxt:
        inc     si
        jmp     short tcopy_scan

tcopy_scan_end:
        mov     si, 81h
        mov     di, offset TRANGROUP:tlfn_arg1
        call    tlfn_next_token
        jc      tcopy_fallback
        ; Skip /Y or /-Y or /B or /V if first token
        cmp     byte ptr [tlfn_arg1], '/'
        je      tcopy_fallback
        mov     di, offset TRANGROUP:tlfn_arg2
        call    tlfn_next_token
        jnc     tcopy_two_args
        mov     byte ptr [tlfn_arg2], 0
tcopy_two_args:
        cmp     byte ptr [tlfn_arg2], '/'
        je      tcopy_fallback

        ; Check if either arg has wildcards -> fallback if 8.3
        mov     si, offset TRANGROUP:tlfn_arg1
        call    tlfn_has_wild
        je      tcopy_fallback

        ; Decide if LFN COPY needed (quotes OR either component > 12 chars)
        cmp     byte ptr [tlfn_any_del], 0
        jne     tcopy_do
        mov     si, offset TRANGROUP:tlfn_arg1
        call    tlfn_is_long_spec
        je      tcopy_do
        mov     si, offset TRANGROUP:tlfn_arg2
        call    tlfn_is_long_spec
        je      tcopy_do

tcopy_fallback:
        stc
        ret

tcopy_do:
        ; Open source via 716Ch (read-only, open existing)
        mov     ax, 716Ch
        mov     bx, 0000h
        xor     cx, cx
        mov     dx, 0001h
        mov     si, offset TRANGROUP:tlfn_arg1
        int     21h
        jnc     tcopy_src_open
        jmp     tcopy_fnf
tcopy_src_open:
        mov     [tlfn_h1], ax

        ; Save source timestamp
        mov     ax, 5700h
        mov     bx, [tlfn_h1]
        int     21h
        mov     [tlfn_ftime], cx
        mov     [tlfn_fdate], dx

        ; If tlfn_arg2 is empty, use basename of tlfn_arg1 in current dir!
        cmp     byte ptr [tlfn_arg2], 0
        jne     tcopy_chk_dst_dir
        mov     si, offset TRANGROUP:tlfn_arg1
        call    tlfn_basename_ptr
        mov     di, offset TRANGROUP:tlfn_arg2
        call    tlfn_strcpy
        jmp     short tcopy_create_dst

tcopy_chk_dst_dir:
        ; Check if tlfn_arg2 ends with '\' or is an existing directory
        mov     si, offset TRANGROUP:tlfn_arg2
        mov     di, si
tcopy_dlen:
        cmp     byte ptr [di], 0
        je      tcopy_dchk
        inc     di
        jmp     short tcopy_dlen
tcopy_dchk:
        cmp     byte ptr [di - 1], '\'
        je      tcopy_app_base
        mov     ax, 7143h
        xor     bl, bl
        mov     dx, offset TRANGROUP:tlfn_arg2
        int     21h
        jc      tcopy_create_dst
        test    cl, 10h
        jz      tcopy_create_dst
        mov     byte ptr [di], '\'
        inc     di
tcopy_app_base:
        mov     si, offset TRANGROUP:tlfn_arg1
        call    tlfn_basename_ptr
        call    tlfn_strcpy

tcopy_create_dst:
        ; Create/replace destination via 716Ch (write-only, attr=20h, action=12h)
        mov     ax, 716Ch
        mov     bx, 0001h
        mov     cx, 0020h
        mov     dx, 0012h
        mov     si, offset TRANGROUP:tlfn_arg2
        int     21h
        jnc     tcopy_dst_open
        jmp     tcopy_err_src
tcopy_dst_open:
        mov     [tlfn_h2], ax

tcopy_lp:
        mov     ah, 3Fh
        mov     bx, [tlfn_h1]
        mov     cx, 512
        mov     dx, offset TRANGROUP:tlfn_fbuf
        int     21h
        jc      tcopy_err_both
        or      ax, ax
        jz      tcopy_done
        mov     cx, ax
        mov     ah, 40h
        mov     bx, [tlfn_h2]
        mov     dx, offset TRANGROUP:tlfn_fbuf
        int     21h
        jc      tcopy_err_both
        cmp     ax, cx
        jne     tcopy_err_both
        jmp     short tcopy_lp

tcopy_done:
        mov     ax, 5701h
        mov     bx, [tlfn_h2]
        mov     cx, [tlfn_ftime]
        mov     dx, [tlfn_fdate]
        int     21h
        mov     ah, 3Eh
        mov     bx, [tlfn_h2]
        int     21h
        mov     ah, 3Eh
        mov     bx, [tlfn_h1]
        int     21h
        mov     dx, offset TRANGROUP:tlfn_msg_copied
        call    tlfn_puts
        clc
        ret

tcopy_err_both:
        mov     ah, 3Eh
        mov     bx, [tlfn_h2]
        int     21h
tcopy_err_src:
        mov     ah, 3Eh
        mov     bx, [tlfn_h1]
        int     21h
        mov     dx, offset TRANGROUP:tlfn_msg_err
        call    tlfn_puts
        clc
        ret

tcopy_fnf:
        mov     dx, offset TRANGROUP:tlfn_msg_fnf
        call    tlfn_puts
        clc
        ret
TLFN_COPY       endp

;==============================================================================
; Utility Helpers (Strings, Output, 48-bit Decimal Formatting)
;==============================================================================
; Check if any path component in SI exceeds 8.3 (len > 12 or contains space) -> ZF=1
tlfn_is_long_spec proc  near
        push    si
        xor     cx, cx
tils_lp:
        mov     al, [si]
        or      al, al
        jz      tils_chk
        cmp     al, ' '
        je      tils_yes
        cmp     al, '\'
        je      tils_reset
        cmp     al, ':'
        je      tils_reset
        inc     cx
        cmp     cx, 12
        ja      tils_yes
        inc     si
        jmp     short tils_lp
tils_reset:
        xor     cx, cx
        inc     si
        jmp     short tils_lp
tils_chk:
        pop     si
        or      sp, sp                  ; ZF=0 (not long)
        ret
tils_yes:
        pop     si
        xor     ax, ax                  ; ZF=1 (long)
        ret
tlfn_is_long_spec endp

; Return SI pointing to basename (after last '\' or ':') of SI
tlfn_basename_ptr proc  near
        mov     bx, si
tbp_lp:
        mov     al, [si]
        or      al, al
        jz      tbp_done
        inc     si
        cmp     al, '\'
        je      tbp_mark
        cmp     al, ':'
        jne     tbp_lp
tbp_mark:
        mov     bx, si
        jmp     short tbp_lp
tbp_done:
        mov     si, bx
        ret
tlfn_basename_ptr endp

; Copy directory prefix (up to and including last '\' or ':') of SI into DI
tlfn_copy_dir_prefix proc near
        push    si
        call    tlfn_basename_ptr       ; SI = start of basename
        mov     cx, si
        pop     si
        sub     cx, si                  ; CX = prefix length
        rep     movsb
        mov     byte ptr [di], 0
        inc     di                      ; leave DI = end+1 like strcpy
        ret
tlfn_copy_dir_prefix endp

; Copy ASCIIZ SI -> DI (leaves DI pointing right after NUL)
tlfn_strcpy     proc    near
tsc_lp:
        lodsb
        stosb
        or      al, al
        jnz     tsc_lp
        ret
tlfn_strcpy     endp

tlfn_puts       proc    near
        mov     ah, 09h
        int     21h
        ret
tlfn_puts       endp

tlfn_puts_z     proc    near
        push    si
tpz_lp:
        lodsb
        or      al, al
        jz      tpz_done
        call    tlfn_putc
        jmp     short tpz_lp
tpz_done:
        pop     si
        ret
tlfn_puts_z     endp

tlfn_putc       proc    near
        push    ax
        push    dx
        mov     dl, al
        mov     ah, 02h
        int     21h
        pop     dx
        pop     ax
        ret
tlfn_putc       endp

; Print 2-digit decimal AX (0..99) with leading '0' or ' '
tlfn_print_2dig_0 proc  near
        push    dx
        xor     dx, dx
        mov     cx, 10
        div     cx
        add     al, '0'
        call    tlfn_putc
        mov     al, dl
        add     al, '0'
        call    tlfn_putc
        pop     dx
        ret
tlfn_print_2dig_0 endp

tlfn_print_2dig_sp proc near
        push    dx
        xor     dx, dx
        mov     cx, 10
        div     cx
        or      al, al
        jnz     tp2s_d1
        mov     al, ' '
        jmp     short tp2s_p1
tp2s_d1:
        add     al, '0'
tp2s_p1:
        call    tlfn_putc
        mov     al, dl
        add     al, '0'
        call    tlfn_putc
        pop     dx
        ret
tlfn_print_2dig_sp endp

; DX:AX * BX -> CX:DX:AX (48-bit unsigned)
tlfn_mul32_16   proc    near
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
tlfn_mul32_16   endp

; Print 48-bit unsigned CX:DX:AX right-aligned to BL width
tlfn_print_u48_pad proc near
        push    bx
        push    si
        push    di
        mov     [tlfn_u48_w0], ax
        mov     [tlfn_u48_w1], dx
        mov     [tlfn_u48_w2], cx
        mov     di, offset TRANGROUP:tlfn_num_buf + 22
        mov     byte ptr [di], 0
        xor     cx, cx                  ; digit count
        push    bx                      ; save desired width in BL
        mov     bx, 10
tpu_lp:
        xor     dx, dx
        mov     ax, [tlfn_u48_w2]
        div     bx
        mov     [tlfn_u48_w2], ax
        mov     ax, [tlfn_u48_w1]
        div     bx
        mov     [tlfn_u48_w1], ax
        mov     ax, [tlfn_u48_w0]
        div     bx
        mov     [tlfn_u48_w0], ax
        add     dl, '0'
        dec     di
        mov     [di], dl
        inc     cx
        mov     ax, [tlfn_u48_w0]
        or      ax, [tlfn_u48_w1]
        or      ax, [tlfn_u48_w2]
        jnz     tpu_lp

        pop     bx
        xor     bh, bh
        cmp     cx, bx
        jae     tpu_pr
        sub     bx, cx
tpu_sp:
        mov     al, ' '
        call    tlfn_putc
        dec     bx
        jnz     tpu_sp
tpu_pr:
        mov     si, di
        call    tlfn_puts_z
        pop     di
        pop     si
        pop     bx
        ret
tlfn_print_u48_pad endp

TRANCODE        ENDS
        END
