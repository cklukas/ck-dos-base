; Copyright (c) 2026 C. Klukas
; SPDX-License-Identifier: MIT
;
; TLFN.ASM -- Clean-room pure-8086 LFN support for CK-DOS 5.0 COMMAND.COM
;
; When the VFAT LFN API (INT 21h AX=71A0h, CKLFN or Windows 95) answers for
; the current drive, built-in commands accept long and quoted names.  An
; argument that cannot be an 8.3 name (a component longer than 8.3, more than
; one dot, a space or one of + , ; = [ ]) is replaced in the command tail by
; the 8.3 alias of the object it names (AX=7160h CL=1), and the MS-DOS 5
; command then runs on that tail: its prompts (DEL *.*), switches, wildcards
; and messages stay exactly as they are.  A command line without long names
; reaches the MS-DOS 5 code untouched.  Case alone never needs a long name:
; DOS upper-cases 8.3 names, as Windows 95 COMMAND.COM does.
;
; Only what has no 8.3 alias yet goes through the 71xxh calls directly: MD of
; a long name, REN to a long name, COPY to a new long name (created empty
; first, then filled by the MS-DOS 5 COPY), DEL of a long wildcard, and DIR,
; which lists through 714Eh/714Fh with each entry's long name.

        TITLE   TLFN - Clean-room COMMAND.COM LFN handlers
        NAME    TLFN

        INCLUDE comseg.asm

TRANDATA        SEGMENT PUBLIC BYTE
        EXTRN   badcd_ptr:word
        EXTRN   badmkd_ptr:word
        EXTRN   badrmd_ptr:word
        EXTRN   renerr_ptr:word

tlfn_msg_dir    db      ' Directory of $'
tlfn_msg_crlf   db      13,10,'$'
tlfn_msg_dtag   db      '    <DIR>         $'
tlfn_msg_files  db      ' File(s) $'
tlfn_msg_bytes  db      ' bytes',13,10,'$'
tlfn_msg_dirs   db      ' Dir(s)  $'
tlfn_msg_free   db      ' bytes free',13,10,'$'
tlfn_msg_fnf    db      'File not found',13,10,'$'
tlfn_msg_star   db      '*.*',0
tlfn_dst_at     dw      0               ; tail offset of the argument taken
                                        ; from tlfn_pat (-1: append it)

TRANDATA        ENDS

TRANSPACE       SEGMENT PUBLIC BYTE

tlfn_arg1       db      264 dup (?)
tlfn_arg2       db      264 dup (?)
tlfn_tmp        db      264 dup (?)
tlfn_pat        db      264 dup (?)
tlfn_line       db      264 dup (?)     ; rewritten command tail
tlfn_wfd        db      320 dup (?)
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
tlfn_sw_page    db      ?
tlfn_wcol       db      ?
tlfn_lines      db      ?
tlfn_find_h     dw      ?
tlfn_old23      dd      ?               ; INT 23h while a find handle is open
tlfn_any_del    db      ?
tlfn_changed    db      ?
tlfn_src        dw      ?               ; COPY: tail offset of the first name

TRANSPACE       ENDS

TRANCODE        SEGMENT PUBLIC BYTE
        ASSUME  CS:TRANGROUP, DS:TRANGROUP, ES:TRANGROUP

        EXTRN   cerror:near
        EXTRN   extend_setup:near
        EXTRN   pause:near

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
        ; Ask the LFN API itself (CKLFN or Windows 95) for the current drive:
        ; a loaded CKLFN passes 71xxh to DOS while Windows 3.x runs, and DOS
        ; then answers AL=0 with the carry the caller set.
        cld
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
        jc      tia_ret
        cmp     ax, 7100h
        stc
        je      tia_ret
        clc
tia_ret:
        pop     di
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret
tlfn_is_active  endp

; ZF=1 if AL separates arguments (space, tab, comma, semicolon, plus)
tlfn_is_delim   proc    near
        cmp     al, ' '
        je      tid_ret
        cmp     al, 9
        je      tid_ret
        cmp     al, ','
        je      tid_ret
        cmp     al, ';'
        je      tid_ret
        cmp     al, '+'
tid_ret:
        ret
tlfn_is_delim   endp

; ZF=1 if AL ends the command tail (CR or NUL)
tlfn_is_eol     proc    near
        cmp     al, 0Dh
        je      tie_ret
        or      al, al
tie_ret:
        ret
tlfn_is_eol     endp

;==============================================================================
; tlfn_next_token: next argument of the CR-terminated tail at DS:SI, with
; "..." quotes (whole or inside a token, e.g. C:\"My Dir"\x) removed.
; An unquoted name ends at '/', so a switch is always a token of its own.
; Input:  SI -> tail position, DI -> buffer (255 chars)
; Output: CF=0: token copied ASCIIZ, DX = its start, SI advanced past it
;         CF=1: end of line
;==============================================================================
tlfn_next_token proc    near
tnt_skip:
        mov     al, [si]
        call    tlfn_is_eol
        je      tnt_eol
        call    tlfn_is_delim
        jne     tnt_start
        inc     si
        jmp     short tnt_skip

tnt_eol:
        mov     byte ptr [di], 0
        stc
        ret

tnt_start:
        mov     dx, si
        mov     cx, 255
tnt_lp:
        mov     al, [si]
        call    tlfn_is_eol
        je      tnt_end
        cmp     al, '"'
        je      tnt_quote
        call    tlfn_is_delim
        je      tnt_end
        cmp     al, '/'
        jne     tnt_ch
        cmp     si, dx
        jne     tnt_end
tnt_ch:
        stosb
        inc     si
        loop    tnt_lp
        jmp     short tnt_end

tnt_quote:
        inc     si
tnt_q_lp:
        mov     al, [si]
        call    tlfn_is_eol
        je      tnt_end
        inc     si
        cmp     al, '"'
        je      tnt_lp
        stosb
        loop    tnt_q_lp

tnt_end:
        mov     byte ptr [di], 0
        clc
        ret
tlfn_next_token endp

; Next argument into tlfn_arg1 (CF=1 at end of line)
tlfn_arg_one    proc    near
        mov     di, offset TRANGROUP:tlfn_arg1
        jmp     tlfn_next_token
tlfn_arg_one    endp

; ZF=1 if ASCIIZ string at SI contains '*' or '?'
tlfn_has_wild   proc    near
        push    si
thw_lp:
        lodsb
        cmp     al, '*'
        je      thw_ret
        cmp     al, '?'
        je      thw_ret
        or      al, al
        jnz     thw_lp
        inc     ax                      ; ZF=0
thw_ret:
        pop     si
        ret
tlfn_has_wild   endp

;==============================================================================
; tlfn_needs_lfn: CF=1 if the name at SI cannot be an 8.3 name: a component
; with a base over 8 or an extension over 3 characters, a second dot, or a
; character only a long name may hold.  Preserves SI and DI.
;==============================================================================
tlfn_needs_lfn  proc    near
        push    di
        push    si
tnl_comp:
        xor     cx, cx                  ; CL = characters, CH = dots
        cmp     byte ptr [si], '.'      ; the "." and ".." components
        jne     tnl_lp
        inc     si
        cmp     byte ptr [si], '.'
        jne     tnl_lp
        inc     si
tnl_lp:
        lodsb
        or      al, al
        jz      tnl_ret                 ; CF=0 from OR
        cmp     al, '\'
        je      tnl_comp
        cmp     al, ':'
        je      tnl_comp
        cmp     al, '.'
        je      tnl_dot
        push    cx
        mov     di, offset TRANGROUP:tnl_long_chars
        mov     cx, 7
        repne   scasb
        pop     cx
        je      tnl_yes
        inc     cx
        cmp     cl, 3
        jbe     tnl_lp
        or      ch, ch
        jnz     tnl_yes                 ; extension over 3
        cmp     cl, 8
        jbe     tnl_lp
tnl_yes:
        stc
tnl_ret:
        pop     si
        pop     di
        ret
tnl_dot:
        or      ch, ch
        jnz     tnl_yes                 ; second dot
        inc     ch
        xor     cl, cl
        jmp     short tnl_lp
tlfn_needs_lfn  endp
tnl_long_chars  db      ' +,;=[]'

; 8.3 path of the name at SI -> tlfn_arg2 (AX=7160h CL=1).  A last component
; that is an 8.3 name need not exist (a new file, a wildcard): then only the
; directory in front of it is translated.  CF=1: AX = DOS error
tlfn_short      proc    near
        push    si
        mov     di, offset TRANGROUP:tlfn_arg2
        call    tlfn_7160_short
        pop     si
        jnc     tsh_ret
        push    ax
        mov     di, offset TRANGROUP:tlfn_tmp
        call    tlfn_strcpy
        mov     si, offset TRANGROUP:tlfn_tmp
        call    tlfn_basename_ptr
        cmp     si, offset TRANGROUP:tlfn_tmp
        je      tsh_fail
        cmp     byte ptr [si - 1], '\'
        jne     tsh_fail
        call    tlfn_needs_lfn
        jc      tsh_fail
        mov     byte ptr [si - 1], 0
        push    si
        mov     si, offset TRANGROUP:tlfn_tmp
        mov     di, offset TRANGROUP:tlfn_arg2
        call    tlfn_7160_short
        pop     si
        jc      tsh_fail
        dec     si
        mov     byte ptr [si], '\'
        mov     di, offset TRANGROUP:tlfn_arg2
        mov     cx, -1
        xor     al, al
        repne   scasb
        dec     di
        call    tlfn_strcpy
        pop     ax
        clc
        ret
tsh_fail:
        pop     ax
        stc
tsh_ret:
        ret
tlfn_short      endp

; AX=7160h CL=1: SI -> name, DI -> 8.3 path.  CF=1: AX = DOS error
tlfn_7160_short proc    near
        mov     ax, 7160h
        mov     cx, 1
        stc
        int     21h
        ret
tlfn_7160_short endp

;==============================================================================
; tlfn_rewrite: rewrite the tail at 81h with each argument that needs a long
; name replaced by its 8.3 alias; the argument starting at [tlfn_dst_at] is
; replaced by the alias of tlfn_pat instead, and with [tlfn_dst_at] = -1
; that alias is appended.  Switches and separators ('+' included) stay.
; Output: CF=0: tail at 80h/81h rewritten when anything changed
;         CF=1: AX = DOS error, tlfn_arg1 = the argument without an alias
;==============================================================================
tlfn_rewrite    proc    near
        mov     byte ptr [tlfn_changed], 0
        mov     si, 81h
        mov     di, offset TRANGROUP:tlfn_line
trw_lp:
        mov     al, [si]
        call    tlfn_is_eol
        je      trw_end
        call    tlfn_is_delim
        jne     trw_tok
        movsb
        jmp     short trw_lp
trw_tok:
        push    di
        call    tlfn_arg_one
        pop     di
        mov     ax, si                  ; quotes dropped: the tail changes
        sub     ax, dx
        add     ax, cx
        cmp     ax, 255
        je      trw_same
        mov     byte ptr [tlfn_changed], 1
trw_same:
        push    si
        mov     si, offset TRANGROUP:tlfn_arg1
        cmp     dx, [tlfn_dst_at]
        jne     trw_chk
        mov     si, offset TRANGROUP:tlfn_pat
        jmp     short trw_alias
trw_chk:
        call    tlfn_needs_lfn
        jnc     trw_copy
trw_alias:
        push    di
        call    tlfn_short
        pop     di
        jc      trw_fail
        mov     si, offset TRANGROUP:tlfn_arg2
        mov     byte ptr [tlfn_changed], 1
trw_copy:
        call    tlfn_strcpy
        dec     di
        pop     si
        jmp     short trw_lp

trw_end:
        cmp     word ptr [tlfn_dst_at], -1
        jne     trw_done
        mov     word ptr [tlfn_dst_at], 0
        mov     al, ' '
        stosb
        push    si
        mov     si, offset TRANGROUP:tlfn_pat
        jmp     short trw_alias

trw_done:
        mov     word ptr [tlfn_dst_at], 0
        cmp     byte ptr [tlfn_changed], 0
        je      trw_ret                 ; CF=0
        mov     al, 0Dh
        stosb
        mov     cx, di
        mov     si, offset TRANGROUP:tlfn_line
        sub     cx, si
        cmp     cx, 128
        jae     trw_long
        mov     di, 80h
        mov     al, cl
        dec     ax
        stosb
        rep     movsb
        ; the FCBs at 5Ch and 6Ch from the first two arguments, as COMMAND's
        ; dispatcher made them from the old tail
        mov     si, 81h
        mov     bx, 5Ch
trw_fcb:
        mov     di, offset TRANGROUP:tlfn_tmp
        call    tlfn_next_token
        jnc     trw_fcb_at
        mov     dx, si
trw_fcb_at:
        push    si
        mov     si, dx
        mov     di, bx
        mov     ax, 2901h
        int     21h
        pop     si
        add     bx, 10h
        cmp     bx, 6Ch
        je      trw_fcb
        clc
trw_ret:
        ret
trw_long:
        mov     ax, 3                   ; the 8.3 tail does not fit
        stc
        ret
trw_fail:
        pop     si
        mov     word ptr [tlfn_dst_at], 0
        ret
tlfn_rewrite    endp

; Run the MS-DOS 5 command on the 8.3 tail (CF=1); an argument that names
; nothing ends the command with message DX, or with the DOS error if DX=0
tlfn_legacy     proc    near
        push    dx
        call    tlfn_rewrite
        pop     dx
        jc      tlg_err
        stc
        ret
tlg_err:
        or      dx, dx
        jnz     tlfn_msg_err
tlfn_ext_err:
        jmp     extend_setup            ; AX = DOS error
tlfn_msg_err:
        jmp     cerror                  ; DX = message
tlfn_legacy     endp

;==============================================================================
; RD, TYPE, CD, DEL, REN, MD, COPY
;==============================================================================
TLFN_RD         proc    near
        mov     dx, offset TRANGROUP:badrmd_ptr
        jmp     short tlfn_existing
TLFN_RD         endp

TLFN_TYPE       proc    near
        xor     dx, dx
TLFN_TYPE       endp

; Arguments that name existing objects: MS-DOS 5 command on the 8.3 tail
tlfn_existing   proc    near
        call    tlfn_is_active
        jc      tex_ret
        jmp     tlfn_legacy
tex_ret:
        ret
tlfn_existing   endp

; CD without an argument, or with only "X:", shows the long directory
TLFN_CD         proc    near
        call    tlfn_is_active
        jc      tcd_ret
        mov     si, 81h
        call    tlfn_arg_one
        jc      tcd_cur
        cmp     byte ptr [tlfn_arg1 + 1], ':'
        jne     tcd_change
        cmp     byte ptr [tlfn_arg1 + 2], 0
        jne     tcd_change
        mov     al, byte ptr [tlfn_arg1]
        and     al, 0DFh
        jmp     short tcd_drive
tcd_cur:
        mov     ah, 19h
        int     21h
        add     al, 'A'
tcd_drive:
        mov     dl, al
        sub     dl, 'A' - 1
        push    ax
        mov     ax, 7147h
        mov     si, offset TRANGROUP:tlfn_tmp
        int     21h
        pop     ax
        jc      tcd_ret                 ; let the MS-DOS 5 CD report it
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
tcd_ret:
        ret
tcd_change:
        mov     dx, offset TRANGROUP:badcd_ptr
        jmp     tlfn_legacy
TLFN_CD         endp

; DEL: the MS-DOS 5 DEL (with its "Are you sure" for *.*) on the 8.3 tail;
; only a long wildcard, which no 8.3 pattern can express, is matched here.
TLFN_DEL        proc    near
        call    tlfn_is_active
        jc      tdel_ret
        call    tlfn_rewrite
        cmc
        jc      tdel_ret
        mov     si, offset TRANGROUP:tlfn_arg1
        call    tlfn_has_wild
        je      tdel_wild
tdel_err:
        jmp     tlfn_ext_err

tdel_wild:
        mov     di, offset TRANGROUP:tlfn_arg2
        call    tlfn_copy_dir_prefix
        mov     byte ptr [tlfn_any_del], 0
        xor     cx, cx                  ; normal files only
        mov     dx, offset TRANGROUP:tlfn_arg1
        call    tlfn_find_first
        jc      tdel_err

tdel_lp:
        ; Full path = directory prefix + cFileName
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

        call    tlfn_find_close
        cmp     byte ptr [tlfn_any_del], 0
        mov     ax, 5                   ; matches, none deletable
        je      tdel_err
        clc
tdel_ret:
        ret
TLFN_DEL        endp

; REN to a long name: AX=7156h in the source's directory; otherwise the
; MS-DOS 5 REN on the 8.3 tail
TLFN_REN        proc    near
        call    tlfn_is_active
        jc      tren_ret
        mov     dx, offset TRANGROUP:renerr_ptr
        mov     si, 81h
        call    tlfn_arg_one
        jc      tren_legacy
        mov     di, offset TRANGROUP:tlfn_arg2
        call    tlfn_next_token
        jc      tren_legacy
        mov     si, offset TRANGROUP:tlfn_arg2
        call    tlfn_needs_lfn
        jnc     tren_legacy
        call    tlfn_basename_ptr
        cmp     si, offset TRANGROUP:tlfn_arg2
        jne     tren_err                ; REN gives a name, not a path

        mov     si, offset TRANGROUP:tlfn_arg1
        mov     di, offset TRANGROUP:tlfn_tmp
        call    tlfn_copy_dir_prefix
        dec     di
        mov     si, offset TRANGROUP:tlfn_arg2
        call    tlfn_strcpy
        mov     ax, 7156h
        mov     dx, offset TRANGROUP:tlfn_arg1
        mov     di, offset TRANGROUP:tlfn_tmp
        stc
        int     21h
        jc      tren_err
tren_ret:
        ret
tren_err:
        mov     dx, offset TRANGROUP:renerr_ptr
        jmp     tlfn_msg_err
tren_legacy:
        mov     dx, offset TRANGROUP:renerr_ptr
        jmp     tlfn_legacy
TLFN_REN        endp

; MD of a long name: AX=7139h; an 8.3 path is the MS-DOS 5 MD's
TLFN_MD         proc    near
        call    tlfn_is_active
        jc      tmd_ret
        mov     si, 81h
        call    tlfn_arg_one
        jc      tmd_ret
        mov     si, offset TRANGROUP:tlfn_arg1
        call    tlfn_needs_lfn
        cmc
        jc      tmd_ret
        mov     ax, 7139h
        mov     dx, si
        stc
        int     21h
        jnc     tmd_ret
        mov     dx, offset TRANGROUP:badmkd_ptr
        jmp     tlfn_msg_err
tmd_ret:
        ret
TLFN_MD         endp

;------------------------------------------------------------------------------
; COPY: the MS-DOS 5 COPY on the 8.3 tail.  A destination file that will
; carry a long name is created empty first, so that it has an 8.3 alias for
; the tail: a new long destination name, or, copying one file into a
; directory or the current directory, the source's long name.
;------------------------------------------------------------------------------
TLFN_COPY       proc    near
        call    tlfn_is_active
        jnc     tcp_go
        ret
tcp_go:
        ; BP = names; tlfn_src = the first, tlfn_dst_at = the last
        xor     bp, bp
        mov     si, 81h
tcp_scan:
        call    tlfn_arg_one
        jc      tcp_scanned
        cmp     byte ptr [tlfn_arg1], '/'
        je      tcp_scan
        or      bp, bp
        jnz     tcp_more
        mov     [tlfn_src], dx
tcp_more:
        inc     bp
        mov     [tlfn_dst_at], dx
        jmp     short tcp_scan

tcp_scanned:
        mov     di, 81h                 ; '+' combines files: no new names
        mov     cl, ds:[80h]
        xor     ch, ch
        mov     al, '+'
        repne   scasb
        je      tcp_plain
        cmp     bp, 2
        jb      tcp_into_cwd
        jne     tcp_plain               ; several names (DOS 5 rejects it)

        ; COPY src dst: dst names a new file, an existing file or a directory
        mov     si, [tlfn_dst_at]
        mov     di, offset TRANGROUP:tlfn_pat
        call    tlfn_next_token
        mov     si, offset TRANGROUP:tlfn_pat
        call    tlfn_has_wild
        je      tcp_plain
        mov     ax, 7143h
        xor     bl, bl
        mov     dx, si
        stc
        int     21h
        jc      tcp_new
        test    cl, 10h
        jz      tcp_plain               ; an existing file has its alias
        call    tlfn_end_pat
        cmp     byte ptr [di - 1], '\'
        je      tcp_long_base
        mov     al, '\'
        stosb
        mov     byte ptr [di], 0
        jmp     short tcp_long_base

tcp_plain:
        mov     word ptr [tlfn_dst_at], 0
tcp_legacy:
        xor     dx, dx
        jmp     tlfn_legacy

tcp_into_cwd:
        or      bp, bp
        jz      tcp_plain               ; no name at all
        mov     word ptr [tlfn_dst_at], -1
        mov     byte ptr [tlfn_pat], 0

tcp_long_base:
        ; the copy takes the source's long name, when it has one
        mov     si, [tlfn_src]
        call    tlfn_arg_one
        mov     si, offset TRANGROUP:tlfn_arg1
        call    tlfn_has_wild
        je      tcp_plain
        mov     ax, 7160h
        mov     cx, 2
        mov     di, offset TRANGROUP:tlfn_tmp
        stc
        int     21h
        jc      tcp_plain
        mov     si, offset TRANGROUP:tlfn_tmp
        call    tlfn_basename_ptr
        call    tlfn_needs_lfn
        jnc     tcp_plain
        push    si
        call    tlfn_end_pat
        pop     si
        call    tlfn_strcpy
        jmp     short tcp_create

tcp_new:
        mov     si, offset TRANGROUP:tlfn_pat
        call    tlfn_needs_lfn
        jnc     tcp_plain
        mov     si, [tlfn_src]          ; create nothing for a missing source
        call    tlfn_arg_one
        mov     ax, 714Eh
        xor     cx, cx
        mov     si, 1
        mov     dx, offset TRANGROUP:tlfn_arg1
        mov     di, offset TRANGROUP:tlfn_wfd
        stc
        int     21h
        jc      tcp_plain
        mov     bx, ax
        mov     ax, 71A1h
        int     21h

tcp_create:
        mov     ax, 716Ch               ; create; an existing file is kept
        mov     bx, 1
        xor     cx, cx
        mov     dx, 10h
        mov     si, offset TRANGROUP:tlfn_pat
        stc
        int     21h
        jc      tcp_created
        mov     bx, ax
        mov     ah, 3Eh
        int     21h
tcp_created:
        jmp     tcp_legacy
TLFN_COPY       endp

;------------------------------------------------------------------------------
; tlfn_find_first: AX=714Eh into tlfn_wfd (CX = attributes, DX -> pattern,
; DOS date/time), the handle kept in tlfn_find_h.  A ^C in a built-in goes
; back to the prompt without ending COMMAND, so DOS never tells CKLFN (INT
; 2Fh AX=1122h) to free the handle: until tlfn_find_close, INT 23h closes it
; first and then goes on to COMMAND's own handler.  CF=1: AX = DOS error
;------------------------------------------------------------------------------
tlfn_find_first proc    near
        mov     ax, 714Eh
        mov     si, 1
        mov     di, offset TRANGROUP:tlfn_wfd
        stc
        int     21h
        jc      tff_ret
        mov     [tlfn_find_h], ax
        push    es
        mov     ax, 3523h
        int     21h
        mov     word ptr [tlfn_old23], bx
        mov     word ptr [tlfn_old23 + 2], es
        pop     es
        mov     ax, 2523h
        mov     dx, offset TRANGROUP:tlfn_break
        int     21h
        clc
tff_ret:
        ret
tlfn_find_first endp

tlfn_find_close proc    near
        mov     ax, 71A1h
        mov     bx, [tlfn_find_h]
        int     21h
        push    ds
        lds     dx, [tlfn_old23]
        mov     ax, 2523h
        int     21h
        pop     ds
        ret
tlfn_find_close endp

tlfn_break      proc    far
        push    ax
        push    bx
        push    dx
        push    ds
        push    cs
        pop     ds
        call    tlfn_find_close
        pop     ds
        pop     dx
        pop     bx
        pop     ax
        jmp     dword ptr cs:[tlfn_old23]
tlfn_break      endp

; DI -> the NUL that ends tlfn_pat
tlfn_end_pat    proc    near
        mov     di, offset TRANGROUP:tlfn_pat
        mov     cx, -1
        xor     al, al
        repne   scasb
        dec     di
        ret
tlfn_end_pat    endp

;==============================================================================
; TLFN_DIR: LFN-aware DIR (8.3 + size + date/time + LFN + 48-bit free space)
; with /W, /P and /B; any other switch is left to the MS-DOS 5 DIR.
;==============================================================================
TLFN_DIR        proc    near
        call    tlfn_is_active
        jnc     tdir_go
        ret

tdir_go:
        xor     ax, ax
        mov     word ptr [tlfn_sw_bare], ax     ; and tlfn_sw_wide
        mov     word ptr [tlfn_sw_page], ax     ; and tlfn_wcol
        mov     byte ptr [tlfn_lines], al
        mov     byte ptr [tlfn_arg1], al

        ; Parse switches and the optional path/pattern from DS:81h
        mov     si, 81h
tdir_tok_lp:
        mov     di, offset TRANGROUP:tlfn_tmp
        call    tlfn_next_token
        jc      tdir_parsed
        cmp     byte ptr [tlfn_tmp], '/'
        jne     tdir_set_arg
        cmp     byte ptr [tlfn_tmp + 2], 0
        jne     tdir_legacy
        mov     al, byte ptr [tlfn_tmp + 1]
        and     al, 0DFh
        mov     di, offset TRANGROUP:tlfn_sw_bare
        cmp     al, 'B'
        je      tdir_sw
        inc     di
        cmp     al, 'W'
        je      tdir_sw
        inc     di
        cmp     al, 'P'
        je      tdir_sw
tdir_legacy:
        xor     dx, dx                  ; a long name nothing has: DOS error
        jmp     tlfn_legacy
tdir_sw:
        mov     byte ptr [di], 1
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
        call    tdir_crlf
        mov     dx, offset TRANGROUP:tlfn_msg_dir
        call    tlfn_puts
        mov     si, offset TRANGROUP:tlfn_tmp
        call    tlfn_puts_z
        call    tdir_crlf
        call    tdir_crlf

tdir_hdr_skip:
        xor     ax, ax
        mov     [tlfn_fcnt_lo], ax
        mov     [tlfn_fcnt_hi], ax
        mov     [tlfn_dcnt_lo], ax
        mov     [tlfn_dcnt_hi], ax
        mov     [tlfn_fbyt_lo], ax
        mov     [tlfn_fbyt_hi], ax
        mov     [tlfn_fbyt_w2], ax

        ; LFN FindFirst (CX=0010h allow dirs + normal)
        mov     cx, 0010h
        mov     dx, offset TRANGROUP:tlfn_arg2
        call    tlfn_find_first
        jnc     tdir_loop
        mov     dx, offset TRANGROUP:tlfn_msg_fnf
        call    tlfn_puts
        clc
        ret

tdir_loop:
        call    tdir_print_entry
        ; LFN FindNext (714Fh)
        mov     ax, 714Fh
        mov     bx, [tlfn_find_h]
        mov     si, 1
        mov     di, offset TRANGROUP:tlfn_wfd
        int     21h
        jnc     tdir_loop
        call    tlfn_find_close

        cmp     byte ptr [tlfn_sw_bare], 0
        jne     tdir_ret
        cmp     byte ptr [tlfn_sw_wide], 0
        je      tdir_summary
        cmp     byte ptr [tlfn_wcol], 0
        je      tdir_summary
        call    tdir_crlf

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

; End a DIR line; with /P, pause when a screen is full
tdir_crlf       proc    near
        mov     dx, offset TRANGROUP:tlfn_msg_crlf
        call    tlfn_puts
        cmp     byte ptr [tlfn_sw_page], 0
        je      tdc_ret
        inc     byte ptr [tlfn_lines]
        cmp     byte ptr [tlfn_lines], 23
        jb      tdc_ret
        mov     byte ptr [tlfn_lines], 0
        call    pause
tdc_ret:
        ret
tdir_crlf       endp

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
        mov     si, offset TRANGROUP:tlfn_wfd + 2Ch
        ; /B bare format: cFileName + CRLF, without "." and ".."
        cmp     byte ptr [tlfn_sw_bare], 0
        je      tpe_chk_wide
        cmp     byte ptr [si], '.'
        jne     tpe_b_name
        cmp     byte ptr [si + 1], 0
        je      tpe_b_ret
        cmp     word ptr [si + 1], '.'  ; ".." and NUL
        je      tpe_b_ret
tpe_b_name:
        call    tlfn_puts_z
        jmp     tdir_crlf
tpe_b_ret:
        ret

tpe_chk_wide:
        cmp     byte ptr [tlfn_sw_wide], 0
        je      tpe_full
        ; /W wide format: 5 columns of 16 chars; a longer name takes as many
        ; columns as it needs, directories in brackets
        mov     di, si
        xor     al, al
        mov     cx, -1
        repne   scasb
        not     cx                      ; name length + 1
        test    byte ptr [tlfn_wfd + 0], 10h
        jz      tpe_w_cols
        inc     cx
        inc     cx
tpe_w_cols:
        mov     bx, cx                  ; BX = characters incl. a blank
        add     cx, 15
        shr     cx, 1
        shr     cx, 1
        shr     cx, 1
        shr     cx, 1                   ; CL = columns
        mov     al, [tlfn_wcol]
        add     al, cl
        cmp     al, 5
        jbe     tpe_w_fit
        cmp     byte ptr [tlfn_wcol], 0
        je      tpe_w_fit
        push    cx
        push    bx
        call    tdir_crlf               ; start the name on a new row
        pop     bx
        pop     cx
        mov     al, cl
tpe_w_fit:
        mov     [tlfn_wcol], al
        push    cx
        push    bx
        mov     si, offset TRANGROUP:tlfn_wfd + 2Ch
        test    byte ptr [tlfn_wfd + 0], 10h
        jz      tpe_w_name
        mov     al, '['
        call    tlfn_putc
        call    tlfn_puts_z
        mov     al, ']'
        call    tlfn_putc
        jmp     short tpe_w_named
tpe_w_name:
        call    tlfn_puts_z
tpe_w_named:
        pop     bx
        pop     cx
        cmp     byte ptr [tlfn_wcol], 5
        jae     tpe_w_row
        shl     cx, 1
        shl     cx, 1
        shl     cx, 1
        shl     cx, 1
        sub     cx, bx
        inc     cx                      ; blanks up to the next column
tpe_w_sp:
        mov     al, ' '
        call    tlfn_putc
        loop    tpe_w_sp
tpe_w_ret:
        ret
tpe_w_row:
        mov     byte ptr [tlfn_wcol], 0
        jmp     tdir_crlf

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
        jmp     tdir_crlf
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
; Utility Helpers (Strings, Output, 48-bit Decimal Formatting)
;==============================================================================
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
