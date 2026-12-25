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
; reaches the MS-DOS 5 code untouched.  DIR is one program for both cases.
;
; Only what has no 8.3 alias yet goes through the 71xxh calls directly: MD of
; a long name, REN of one name (to the new name as typed), COPY to a new long
; name and redirection to one (created empty first, then filled as in MS-DOS
; 5), DEL of a long wildcard, and DIR, which lists through 714Eh/714Fh with
; each entry's long name (AH=4Eh/4Fh without the API).  As in Windows 95, a
; new name keeps its case: one that is an 8.3 name but holds a lower-case
; letter (MD notes, REN A.TXT ReadMe.txt, COPY X readme.txt) is created with
; that long name beside its upper-case 8.3 alias, and REN readme.txt
; README.TXT drops the long name again.  Without the LFN API, DOS upper-cases
; it as MS-DOS 5 does.

        TITLE   TLFN - Clean-room COMMAND.COM LFN handlers
        NAME    TLFN

        INCLUDE comseg.asm

SW_B    equ     01h                     ; DIR switches, in tlfn_sw_chars order
SW_W    equ     02h
SW_S    equ     04h
SW_L    equ     08h
SW_P    equ     10h
SW_A    equ     20h
SW_O    equ     40h                     ; and 80h, /C[H]: compression ratios (6.22)

TRANDATA        SEGMENT PUBLIC BYTE
        EXTRN   baddrv_ptr:word
        EXTRN   badcd_ptr:word
        EXTRN   badmkd_ptr:word
        EXTRN   badrmd_ptr:word
        EXTRN   envmes_ptr:word
        EXTRN   extend_buf_ptr:word
        EXTRN   msg_disp_class:byte
        EXTRN   renerr_ptr:word
        EXTRN   totmes_ptr:word

tlfn_msg_star   db      '*.*',0
tlfn_dircmd     db      'DIRCMD='
tlfn_sw_chars   db      'BWSLPAOC'
tlfn_attr_chars db      'RHS',0FFh,'DA' ; bit n of an attribute byte
tlfn_ord_chars  db      'NESDGC'
tlfn_dst_at     dw      0               ; tail offset of the argument taken
                                        ; from tlfn_pat

TRANDATA        ENDS

TRANSPACE       SEGMENT PUBLIC BYTE
        EXTRN   bits:word
        EXTRN   bytcnt:word
        EXTRN   destbuf:byte
        EXTRN   destfcb:byte
        EXTRN   desttail:word
        EXTRN   dos_ver:word
        EXTRN   dirbuf:byte
        EXTRN   dir_tally:word
        EXTRN   dir_total:word
        EXTRN   parse_last:word
        EXTRN   srcbuf:byte
        EXTRN   tpa:word

        PUBLIC  tlfn_arg1
        PUBLIC  tlfn_arg2
        PUBLIC  tlfn_new
        PUBLIC  tlfn_path
        PUBLIC  tlfn_active

tlfn_arg1       db      264 dup (?)
tlfn_arg2       db      264 dup (?)
tlfn_tmp        db      264 + 128 dup (?)       ; a path and a pattern
tlfn_pat        db      264 dup (?)
tlfn_line       db      264 dup (?)     ; rewritten command tail
tlfn_path       db      264 dup (?)     ; DIR: the directory listed, as shown,
tlfn_walk       db      264 dup (?)     ;  and its 8.3 path, for DOS
tlfn_dent       db      32 dup (?)      ; DIR: the entry as a directory entry
tlfn_lname      db      264 dup (?)     ;      and its long name, right after;
                                        ; COPY: a new long name to copy to, or ""
tlfn_wfd        db      320 dup (?)
tlfn_dta        equ     tlfn_wfd + 40h  ; the DTA without the LFN API: a gap in it
tlfn_active     db      ?               ; 0: the LFN API is there (tlfn_is_active)
tlfn_sw         db      ?               ; DIR: SW_x
tlfn_amust      db      ?               ; DIR /A: attributes required
tlfn_anot       db      ?               ;         and refused
tlfn_order      db      8 dup (?)       ; DIR /O: keys, 80h = descending
tlfn_best       db      11 dup (?)      ; DIR /S: 8.3 name of the next directory
tlfn_last       db      11 dup (?)      ;  and of the one listed before it
tlfn_depth      db      ?               ; DIR /S: levels below the first directory
tlfn_recs       dw      ?               ; DIR /O: end of the entries in TPA
tlfn_idx        dw      ?               ;         and start of their index
tlfn_find_h     dw      ?
tlfn_old23      dd      ?               ; INT 23h while a find handle is open
tlfn_any_del    db      ?
tlfn_ask        db      ?               ; DEL /P
tlfn_changed    db      ?
tlfn_new        db      ?               ; COPY: tlfn_arg1 is to be created
wild_op         db      ?               ; fcb_each: the function
wild_rc         db      ?               ;  and its result

TRANSPACE       ENDS

TRANCODE        SEGMENT PUBLIC BYTE
        ASSUME  CS:TRANGROUP, DS:TRANGROUP, ES:TRANGROUP

        EXTRN   cerror:near
        EXTRN   crlf2:near
        EXTRN   del_ask:near
        EXTRN   dir_count:near
        EXTRN   dir_crlf:near
        EXTRN   dir_free:near
        EXTRN   dir_head:near
        EXTRN   dir_line:near
        EXTRN   dir_8_3:near
        EXTRN   dir_pause_init:near
        EXTRN   dir_sum:near
        EXTRN   dir_volume:near
        EXTRN   dir_wide:near
        EXTRN   dir_wide_end:near
        EXTRN   extend_setup:near
        EXTRN   find_name_in_environment:near
        EXTRN   get_ext_error_number:near
        EXTRN   print_char:near
        EXTRN   restudir:near
        EXTRN   savudir:near
        EXTRN   savudir1:near
        EXTRN   setrest1:near
        EXTRN   setup_parse_error_msg:near
        EXTRN   std_eprintf:near
        EXTRN   std_printf:near

        PUBLIC  TLFN_DIR
        PUBLIC  dos_version
        PUBLIC  fcb_each
        PUBLIC  wild_find
        PUBLIC  wild_match
        PUBLIC  wild_set
        PUBLIC  TLFN_MD
        PUBLIC  TLFN_RD
        PUBLIC  TLFN_CD
        PUBLIC  TLFN_DEL
        PUBLIC  TLFN_REN
        PUBLIC  TLFN_TYPE
        PUBLIC  TLFN_COPY
        PUBLIC  tlfn_dest
        PUBLIC  tlfn_dest_make
        PUBLIC  tlfn_quotes
        PUBLIC  tlfn_redir

;==============================================================================
; tlfn_is_active: CF=0 if the LFN API answers for the current drive, or
; (tlfn_drive_lfn) for the drive AL.  Keeps all registers; ES may be any.
; tlfn_chars_lfn: for the drive of the name that begins with the characters AX
;==============================================================================
tlfn_chars_lfn  proc    near
        cmp     ah, ':'
        jne     tlfn_is_active
        and     al, 0DFh
        jmp     short tlfn_drive_lfn
tlfn_chars_lfn  endp

tlfn_is_active  proc    near
        push    ax
        mov     ah, 19h
        int     21h
        add     al, 'A'
        call    tlfn_drive_lfn
        pop     ax
        ret
tlfn_is_active  endp

tlfn_drive_lfn  proc    near
        push    ax
        push    bx
        push    cx
        push    dx
        push    di
        push    ds
        push    es
        push    cs
        pop     ds
        push    cs
        pop     es
        ; Ask the LFN API itself (CKLFN or Windows 95): a loaded CKLFN passes
        ; 71xxh to DOS while Windows 3.x runs, and DOS then answers AL=0 with
        ; the carry the caller set.
        cld
        mov     byte ptr [tlfn_tmp], al
        mov     word ptr [tlfn_tmp + 1], '\' shl 8 + ':'
        mov     byte ptr [tlfn_tmp + 3], 0
        mov     ax, 71A0h
        mov     dx, offset TRANGROUP:tlfn_tmp
        mov     di, offset TRANGROUP:tlfn_wfd   ; file system name
        mov     cx, 16
        stc
        int     21h
        jc      tia_ret
        cmp     ax, 7100h
        stc
        je      tia_ret
        clc
tia_ret:
        sbb     al, al
        mov     [tlfn_active], al
        pop     es
        pop     ds
        pop     di
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        ret
tlfn_drive_lfn  endp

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

; CF=1 if the name at SI needs a long name to keep it as given: it is no 8.3
; name, or its last component holds a lower-case letter (Windows 95 keeps
; the case of a new name).  Preserves SI and DI.
tlfn_needs_case proc    near
        call    tlfn_needs_lfn
        jc      tnc_ret
        push    si
        call    tlfn_basename_ptr
tnc_lp:
        lodsb
        or      al, al
        jz      tnc_done                ; CF=0 from OR
        cmp     al, 'a'
        jb      tnc_lp
        cmp     al, 'z'
        ja      tnc_lp
        stc
tnc_done:
        pop     si
tnc_ret:
        ret
tlfn_needs_case endp

; 8.3 path of the name at SI -> tlfn_arg2 (AX=7160h CL=1).  A last component
; that is an 8.3 name need not exist (a new file, a wildcard, a device): then
; only the directory in front of it, if any, is translated.  CF=1: AX = DOS error
tlfn_short      proc    near
        push    si
        mov     di, offset TRANGROUP:tlfn_arg2
        call    tlfn_7160_short
        pop     si
        jnc     tsh_ret
        push    ax
        push    si
        call    tlfn_basename_ptr
        call    tlfn_needs_lfn
        pop     si
        jc      tsh_fail
        cmp     bx, si
        je      tsh_plain
        cmp     byte ptr [bx - 1], '\'
        jne     tsh_plain
        mov     di, offset TRANGROUP:tlfn_tmp
        call    tlfn_copy_dir_prefix
        mov     word ptr [di - 1], '.'
        push    bx
        mov     si, offset TRANGROUP:tlfn_tmp
        mov     di, offset TRANGROUP:tlfn_arg2
        call    tlfn_7160_short
        pop     si
        jc      tsh_fail
        call    tlfn_end_di
        call    tdir_join
        jmp     short tsh_done
tsh_plain:
        mov     di, offset TRANGROUP:tlfn_arg2
        call    tlfn_strcpy
tsh_done:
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
; replaced by the alias of tlfn_pat instead.  Switches and separators ('+'
; included) stay.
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
        call    crlf2
        clc
tcd_ret:
        ret
tcd_change:
        mov     dx, offset TRANGROUP:badcd_ptr
        jmp     tlfn_legacy
TLFN_CD         endp

; DEL: the MS-DOS 5 DEL (with its "Are you sure" for *.*) on the 8.3 tail;
; only a long wildcard, which no 8.3 pattern can express, is matched here,
; with the MS-DOS 5 rules: /P asks for each file and stops at the first
; that cannot be deleted; without /P a read-only file is skipped, and if
; nothing could be deleted, that is "Access denied".
TLFN_DEL        proc    near
        call    tlfn_is_active
        jc      tdel_x
        call    tlfn_rewrite
        cmc
        jnc     tdel_long
tdel_x:
        ret
tdel_long:
        mov     si, offset TRANGROUP:tlfn_arg1
        call    tlfn_has_wild
        je      tdel_wild
tdel_err:
        jmp     tlfn_ext_err

tdel_wild:
        mov     di, offset TRANGROUP:tlfn_arg2
        call    tlfn_copy_dir_prefix
        mov     word ptr [tlfn_any_del], 0      ; and tlfn_ask
        mov     si, 81h
tdel_sw:
        mov     di, offset TRANGROUP:tlfn_tmp
        call    tlfn_next_token
        jc      tdel_find
        mov     ax, word ptr [tlfn_tmp]
        and     ah, 0DFh
        cmp     ax, 'P' shl 8 + '/'
        jne     tdel_sw
        cmp     byte ptr [tlfn_tmp + 2], 0
        jne     tdel_sw
        mov     byte ptr [tlfn_ask], 1
        jmp     short tdel_sw

tdel_find:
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
        cmp     byte ptr [tlfn_ask], 0
        je      tdel_do
        mov     ax, 7160h               ; ask with the whole long path
        mov     cx, 2
        mov     si, offset TRANGROUP:tlfn_tmp
        mov     di, offset TRANGROUP:tlfn_pat
        stc
        int     21h
        mov     dx, offset TRANGROUP:tlfn_pat
        jnc     tdel_ask
        mov     dx, offset TRANGROUP:tlfn_tmp
tdel_ask:
        mov     bx, offset TRANGROUP:tlfn_msg_star + 3  ; ""
        call    del_ask
        jc      tdel_done
        test    al, al                  ; capital_n (COMEQU.ASM) is 0
        jz      tdel_nxt
tdel_do:
        mov     ax, 7141h
        xor     cx, cx
        xor     si, si
        mov     dx, offset TRANGROUP:tlfn_tmp
        int     21h
        jnc     tdel_ok
        cmp     byte ptr [tlfn_ask], 0
        je      tdel_nxt
        push    ax
        call    tlfn_find_close
        pop     ax
        jmp     tlfn_ext_err
tdel_ok:
        mov     byte ptr [tlfn_any_del], 1
tdel_nxt:
        call    tlfn_find_next
        jnc     tdel_lp

        cmp     byte ptr [tlfn_ask], 0
        je      tdel_done
        call    crlf2
tdel_done:
        call    tlfn_find_close
        mov     ax, word ptr [tlfn_any_del]     ; and tlfn_ask
        or      ax, ax
        mov     ax, 5                   ; matches, none deletable
        jnz     tdel_end
        jmp     tlfn_ext_err
tdel_end:
        clc
        ret
TLFN_DEL        endp

;------------------------------------------------------------------------------
; Wildcards of COPY, DEL and REN.  Where the LFN API is there, DIR goes by the
; rule of Windows 95: '?' stands for exactly one character and '*' may be
; followed by more, so that A*B.TXT is not A*.TXT as in an FCB.  These commands
; still find their files with FCBs, but pass over every one DIR does not list.
;------------------------------------------------------------------------------
; Keep the pattern that ends the path at SI (up to NUL or CR) for wild_find,
; and in tlfn_active whether the LFN API is there for its drive
wild_set        proc    near
        call    tlfn_name_lfn
ws_name:
        mov     di, offset TRANGROUP:tlfn_pat
ws_lp:
        lodsb
        cmp     al, 0Dh
        jne     ws_store
        xor     al, al
ws_store:
        stosb
        cmp     al, '\'
        je      ws_name
        cmp     al, ':'
        je      ws_name
        or      al, al
        jnz     ws_lp
        ret
wild_set        endp

; Does CKLFN say that the pattern SI matches the name DI?  AX = 0: yes, 1: no,
; other: there is no CKLFN to ask.  SI and DI are lost.
wild_match      proc    near
        push    bx
        mov     ax, 0CE21h
        mov     bx, 434Bh
        int     2Fh
        pop     bx
        ret
wild_match      endp

; AH = 11h or 12h, DX -> FCB, BX = the DTA: find the first or next file whose
; 8.3 or long name tlfn_pat matches too.  AL = 0 or 0FFh.  Without a wildcard
; in tlfn_pat, which may name a directory, the FCB decides.  The directory of
; the search is kept in tlfn_walk: COPY leaves it after the first file.
wild_find       proc    near
        push    ax
        int     21h
        pop     cx                      ; CH = function
        or      al, al
        jnz     wf_ret
        cmp     [tlfn_active], 0
        jne     wf_yes
        mov     si, offset TRANGROUP:tlfn_pat
        call    tlfn_has_wild
        jne     wf_yes
        push    dx
        push    bx
        mov     si, bx
        lodsb                           ; its drive, 1 = A
        cmp     ch, 11h
        jne     wf_name
        push    si
        mov     dl, al
        mov     di, offset TRANGROUP:tlfn_walk  ; "X:\directory"
        add     al, 'A' - 1
        mov     ah, ':'
        stosw
        mov     al, '\'
        stosb
        mov     si, di
        mov     ah, 47h
        int     21h
        pop     si
wf_name:
        mov     di, offset TRANGROUP:tlfn_path
        push    di
        call    dir_8_3
        mov     byte ptr [di], 0
        pop     di
        push    di
        mov     si, offset TRANGROUP:tlfn_pat
        call    wild_match
        pop     si
        cmp     ax, 1
        jne     wf_match
        call    tdir_path               ; no: its long name?
        mov     ax, 7160h
        mov     cx, 2
        mov     si, dx
        mov     di, offset TRANGROUP:tlfn_path
        stc
        int     21h
        mov     ax, 1
        jc      wf_match
        mov     si, di
        call    tlfn_basename_ptr
        mov     di, si
        mov     si, offset TRANGROUP:tlfn_pat
        call    wild_match
wf_match:
        pop     bx
        pop     dx
        cmp     ax, 1
        mov     ah, 12h
        je      wild_find
wf_yes:
        xor     al, al
wf_ret:
        ret
wild_find       endp

; FCB function AH (13h delete, 17h rename) on the FCB at 5Ch, AL = 0 or 0FFh as
; from DOS; with the LFN API and a wildcard, on one file of wild_find at a time.
; As in DOS, DEL passes over a file it may not delete, and REN stops.
fe_dos:
        int     21h
        ret
fcb_each        proc    near
        mov     dx, 5Ch
        cmp     [tlfn_active], 0
        jne     fe_dos
        mov     di, dx
        mov     al, '?'
        mov     cx, 12
        repne   scasb
        jne     fe_dos
        mov     [wild_op], ah
        mov     [wild_rc], 1            ; none found
        mov     si, 6Ch                 ; REN: the new name; DOS keeps the
        mov     di, offset TRANGROUP:tlfn_arg2  ; place of the search there
        mov     cx, 6
        rep     movsw
        mov     ah, 1Ah
        mov     dx, offset TRANGROUP:dirbuf
        int     21h
        mov     ah, 11h
fe_lp:
        mov     dx, 5Ch
        mov     bx, offset TRANGROUP:dirbuf
        call    wild_find
        or      al, al
        jnz     fe_end
        mov     si, offset TRANGROUP:tlfn_arg2
        mov     di, offset TRANGROUP:dirbuf + 10h
        mov     cx, 6
        rep     movsw
        call    fe_one
        or      al, al
        jz      fe_ok
        cmp     [wild_op], 17h
        je      fe_ret
        mov     si, offset TRANGROUP:dirbuf     ; DEL: keep it for its error
        mov     di, offset TRANGROUP:tlfn_arg2
        mov     cx, 6
        rep     movsw
        cmp     [wild_rc], 0
        je      fe_next
fe_ok:
        mov     [wild_rc], al
fe_next:
        mov     ah, 12h
        jmp     short fe_lp
fe_end:
        mov     al, [wild_rc]
        cmp     al, 1
        jb      fe_ret                  ; done for one at least
        mov     al, 0FFh
        je      fe_ret                  ; none found: the error of wild_find
        mov     si, offset TRANGROUP:tlfn_arg2  ; one that was refused, again
        mov     di, offset TRANGROUP:dirbuf
        mov     cx, 6
        rep     movsw
fe_one:
        mov     dx, offset TRANGROUP:dirbuf
        mov     ah, [wild_op]
        int     21h
fe_ret:
        ret
fcb_each        endp

; AH = major, AL = minor DOS version, as VERSION= or SETVER has it; BX and CX
; are lost
dos_version     proc    near
        mov     ah, 30h
        int     21h
        xchg    al, ah
        ret
dos_version     endp

; REN of one file or directory to a new name: AX=7156h in the source's
; directory, which gives the new name exactly as typed (README.TXT for
; readme.txt too); with a wildcard or a path for the new name, the MS-DOS 5
; REN on the 8.3 tail
TLFN_REN        proc    near
        call    tlfn_is_active
        jc      tren_ret
        mov     si, 81h
        call    tlfn_arg_one
        jc      tren_legacy
        mov     di, offset TRANGROUP:tlfn_arg2
        call    tlfn_next_token
        jc      tren_legacy
        mov     di, offset TRANGROUP:tlfn_tmp
        call    tlfn_next_token
        jnc     tren_legacy             ; Too many parameters
        mov     si, offset TRANGROUP:tlfn_arg1
        call    tlfn_name_lfn
        jc      tren_legacy
        call    tlfn_has_wild
        je      tren_legacy
        mov     si, offset TRANGROUP:tlfn_arg2
        call    tlfn_has_wild
        je      tren_legacy
        call    tlfn_basename_ptr
        cmp     si, offset TRANGROUP:tlfn_arg2
        jne     tren_legacy             ; REN gives a name, not a path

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

; MD of a long name: AX=7139h; an 8.3 path, less its quotes, is the MS-DOS 5
; MD's
TLFN_MD         proc    near
        call    tlfn_is_active
        jc      tmd_ret
        mov     si, 81h
        call    tlfn_arg_one
        jc      tmd_ret
        mov     [parse_last], si
        mov     si, offset TRANGROUP:tlfn_arg1
        call    tlfn_name_lfn
        jc      tmd_legacy
        call    tlfn_needs_case
        jnc     tmd_legacy
        cmp     byte ptr [si], '/'
        je      tmd_legacy
        mov     si, [parse_last]
        mov     di, offset TRANGROUP:tlfn_tmp
        call    tlfn_next_token
        jnc     tmd_more
        mov     ax, 7139h
        mov     dx, offset TRANGROUP:tlfn_arg1
        stc
        int     21h
        jnc     tmd_ret
        cmp     ax, 5                   ; Directory already exists?
        mov     dx, offset TRANGROUP:badmkd_ptr
        je      tmd_exists
        jmp     tlfn_msg_err
tmd_legacy:
        mov     dx, offset TRANGROUP:badmkd_ptr
tmd_exists:
        jmp     tlfn_legacy
tmd_more:
        mov     ax, 1                   ; Too many parameters
        cmp     byte ptr [tlfn_tmp], '/'
        jne     tmd_bad
        mov     al, 3                   ; Invalid switch
tmd_bad:
        call    setup_parse_error_msg   ; AX, [parse_last] up to SI
        jmp     tlfn_msg_err
tmd_ret:
        ret
TLFN_MD         endp

;------------------------------------------------------------------------------
; COPY: the MS-DOS 5 COPY on the 8.3 tail.  Whenever COPY has made up the 8.3
; name of the next file it copies to, tlfn_dest finds the long name for it: the
; one typed for a new file, or, where the source's name is taken over, that of
; the source.  A new file is only created when COPY opens it (tlfn_dest_make),
; so a COPY that is refused leaves nothing behind.
;------------------------------------------------------------------------------
TLFN_COPY       proc    near
        mov     byte ptr [tlfn_lname], 0
        call    tlfn_is_active
        jnc     tcp_go
        ret
tcp_go:
        ; BP = names, tlfn_dst_at = the last; BH = a '+' joined it to the others
        xor     bp, bp
        xor     bx, bx
        mov     si, 81h
tcp_skip:
        mov     al, [si]
        cmp     al, '+'
        jne     tcp_delim
        mov     bl, 1
tcp_delim:
        call    tlfn_is_delim
        jne     tcp_tok
        inc     si
        jmp     short tcp_skip
tcp_tok:
        call    tlfn_arg_one
        jc      tcp_scanned
        cmp     byte ptr [tlfn_arg1], '/'
        je      tcp_skip
        inc     bp
        mov     [tlfn_dst_at], dx
        mov     bh, bl
        mov     bl, 0
        jmp     short tcp_skip

tcp_scanned:
        cmp     bp, 2
        jb      tcp_plain
        or      bh, bh
        jnz     tcp_plain               ; "a+b": into the first source
        mov     si, [tlfn_dst_at]
        mov     di, offset TRANGROUP:tlfn_pat
        call    tlfn_next_token
        mov     si, offset TRANGROUP:tlfn_pat
        call    tlfn_name_lfn
        jc      tcp_plain
        call    tlfn_needs_case
        jnc     tcp_plain
        call    tlfn_has_wild
        je      tcp_plain
        mov     ax, 7143h
        mov     bl, 0
        mov     dx, si
        stc
        int     21h
        jnc     tcp_plain               ; it exists and has its alias
        mov     ah, 60h                 ; "C:/CON" for a device
        mov     di, offset TRANGROUP:tlfn_tmp
        int     21h
        jc      tcp_new
        cmp     byte ptr [tlfn_tmp + 2], '/'
        je      tcp_plain
tcp_new:
        call    tlfn_basename_ptr
        mov     di, offset TRANGROUP:tlfn_lname
        push    si
        call    tlfn_strcpy
        pop     di                      ; COPY gets a name that is a file in any
        mov     word ptr [di], 'UN'     ;  directory, and never one there
        mov     word ptr [di + 2], 'L'
        jmp     short tcp_legacy
tcp_plain:
        mov     word ptr [tlfn_dst_at], 0
tcp_legacy:
        xor     dx, dx
        jmp     tlfn_legacy
TLFN_COPY       endp

; The long name of the file COPY is to write, whose 8.3 name DESTBUF holds: if
; there is such a file, its alias goes into DESTBUF; else tlfn_new = 1 and
; tlfn_arg1 is the file to create.
tlfn_dest       proc    near
        mov     [tlfn_new], 0
        push    word ptr [tlfn_active]  ; that is the source's
        mov     si, offset TRANGROUP:destbuf
        call    tlfn_name_lfn
        pop     word ptr [tlfn_active]
        jc      tds_ret
        mov     si, offset TRANGROUP:tlfn_lname
        cmp     byte ptr [si], 0
        jne     tds_name
        mov     di, offset TRANGROUP:destfcb + 1
        mov     al, '?'
        mov     cx, 11
        repe    scasb
        clc
        jne     tds_ret                 ; not *.*
        mov     ax, 7160h
        mov     cx, 2
        mov     si, offset TRANGROUP:srcbuf
        mov     di, offset TRANGROUP:tlfn_tmp
        stc
        int     21h
        jc      tds_ret
        mov     si, di
        call    tlfn_basename_ptr
        call    tlfn_needs_case
        jnc     tds_ret
tds_name:
        push    si
        mov     si, offset TRANGROUP:destbuf
        mov     di, offset TRANGROUP:tlfn_arg1
        call    tlfn_copy_dir_prefix
        dec     di
        pop     si
        call    tlfn_strcpy
tds_alias:
        mov     si, offset TRANGROUP:tlfn_arg1
        mov     di, offset TRANGROUP:tlfn_arg2
        call    tlfn_7160_short
        adc     [tlfn_new], 0
        jnz     tds_ret
        mov     si, di
        call    tlfn_basename_ptr
        mov     di, [desttail]
        call    tlfn_strcpy
tds_ret:
        ret
tlfn_dest       endp

; COPY is about to open that file: create a new one.  CF=1: AX = DOS error
tlfn_dest_make  proc    near
        cmp     [tlfn_new], 0
        je      tds_ret                 ; CF=0
        mov     si, offset TRANGROUP:tlfn_arg1
        call    tlfn_make
        jc      tds_ret
        mov     [tlfn_new], 0
        call    tds_alias
        clc
        ret
tlfn_dest_make  endp

; Create the file at SI, empty, unless it exists.  CF=1: AX = DOS error
tlfn_make       proc    near
        mov     ax, 716Ch
        mov     bx, 1
        xor     cx, cx
        mov     dx, 10h + 1
        stc
        int     21h
        jc      tmk_ret
        mov     bx, ax
        mov     ah, 3Eh
        int     21h
tmk_ret:
        ret
tlfn_make       endp

;------------------------------------------------------------------------------
; Redirection.  The command line parser takes quotes around the name while the
; LFN API is there (tlfn_quotes), and the name is made an 8.3 one when the
; file is about to be opened (tlfn_redir): that of '<' if it needs a long
; name; that of '>' and '>>' also if it has a lower-case letter, creating the
; file first, so that it keeps its name as COPY's destination does.
;------------------------------------------------------------------------------
; AL = the character read of the name at ES:BX.  A quote with the LFN API: ZF=1,
; the part from DS:SI to the next quote copied to ES:DI and CH, the quotes still
; to come, counted down; without: CF=1 (a syntax error, as in MS-DOS 5)
tlfn_quotes     proc    near
        cmp     al, '"'
        clc
        jne     tqu_ret
        mov     ax, [si]
        cmp     di, bx
        je      tqu_drive
        mov     byte ptr es:[di], 0     ; no ':' of an earlier name
        mov     ax, es:[bx]
tqu_drive:
        call    tlfn_chars_lfn
        mov     al, 1
        inc     al                      ; ZF=0, CF kept
        jc      tqu_ret
        dec     ch
tqu_ch:
        lodsb
        cmp     al, '"'
        je      tqu_end
        stosb
        cmp     al, 0Dh
        jne     tqu_ch
        dec     si                      ; no closing quote: the line ends
        dec     di
        cmp     al, al
        ret
tqu_end:
        dec     ch
        cmp     al, al
tqu_ret:
        ret
tlfn_quotes     endp

; DS:DX -> the name; AL = 0 for '<'.  DX -> the name for DOS, in TRANGROUP;
; keeps SI, DI, DS and ES.  CF=1: AX = DOS error
tlfn_redir      proc    near
        push    si
        push    di
        push    es
        push    ds
        push    cs
        pop     es
        mov     ah, al
        mov     si, dx
        mov     di, offset TRANGROUP:tlfn_arg1
        call    tlfn_strcpy
        push    cs
        pop     ds
        mov     si, offset TRANGROUP:tlfn_arg1
        mov     di, offset TRANGROUP:tlfn_arg2
        push    si
        call    tlfn_strcpy
        pop     si
        or      ah, ah
        jz      trd_in
        call    tlfn_needs_case
        jmp     short trd_long
trd_in:
        call    tlfn_needs_lfn
trd_long:
        jnc     trd_ret
        call    tlfn_name_lfn
        cmc
        jnc     trd_ret                 ; no LFN API: the name as it is
        or      ah, ah
        jz      trd_alias
        call    tlfn_make
        jnc     trd_alias
        call    tlfn_needs_lfn
        jnc     trd_ret
trd_alias:
        call    tlfn_short              ; -> tlfn_arg2
trd_ret:
        mov     dx, offset TRANGROUP:tlfn_arg2
        pop     ds
        pop     es
        pop     di
        pop     si
        ret
tlfn_redir      endp

; CF=0 if the LFN API answers for the drive of the name at SI
tlfn_name_lfn   proc    near
        push    ax
        mov     ax, [si]
        call    tlfn_chars_lfn
        pop     ax
        ret
tlfn_name_lfn   endp

;------------------------------------------------------------------------------
; tlfn_find_first: AX=714Eh into tlfn_wfd (CX = attributes, DX -> pattern,
; DOS date/time), the handle kept in tlfn_find_h.  A ^C in a built-in goes
; back to the prompt without ending COMMAND, so DOS never tells CKLFN (INT
; 2Fh AX=1122h) to free the handle: until tlfn_find_close, INT 23h closes it
; first and then goes on to COMMAND's own handler.  CF=1: AX = DOS error
; Without the LFN API (DIR only), AH=4Eh/4Fh fill tlfn_wfd the same way.
;------------------------------------------------------------------------------
tlfn_find_first proc    near
        cmp     [tlfn_active], 0
        jne     tfp_first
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

tfp_first:
        push    dx
        mov     ah, 1Ah
        mov     dx, offset TRANGROUP:tlfn_dta
        int     21h
        pop     dx
        mov     ah, 4Eh
        jmp     short tfp_find
tfp_next:
        mov     ah, 4Fh
tfp_find:
        int     21h
        jc      tff_ret
        mov     si, offset TRANGROUP:tlfn_dta + 15h
        lodsb
        test    al, 40h
        jnz     tfp_next                ; a device
        mov     di, offset TRANGROUP:tlfn_wfd
        stosb
        mov     di, offset TRANGROUP:tlfn_wfd + 14h
        movsw                           ; time and date
        movsw
        mov     di, offset TRANGROUP:tlfn_wfd + 20h
        movsw                           ; size
        movsw
        mov     di, offset TRANGROUP:tlfn_wfd + 2Ch
        call    tlfn_strcpy
        mov     byte ptr [tlfn_wfd + 130h], 0
        clc
        ret

tlfn_find_next  proc    near
        cmp     [tlfn_active], 0
        jne     tfp_next
        mov     ax, 714Fh
        mov     bx, [tlfn_find_h]
        mov     si, 1
        mov     di, offset TRANGROUP:tlfn_wfd
        int     21h
        ret
tlfn_find_next  endp

tlfn_find_close proc    near
        cmp     [tlfn_active], 0
        jne     tff_ret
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

; DI -> the NUL that ends the string at DI
tlfn_end_di     proc    near
        mov     cx, -1
        xor     al, al
        repne   scasb
        dec     di
        ret
tlfn_end_di     endp

;==============================================================================
; TLFN_DIR: the MS-DOS 5 DIR.  With the LFN API on the drive listed, each line
; goes on with the long name and /B lists the long names, as in Windows 95;
; /W, /O and the directories of /S go by the 8.3 names either way.  Switches:
; /P /W /B /S /L /A[[:]attributes] /O[[:]sortorder] /C[[:]H] (no effect), each
; turned off by /-x, after those in DIRCMD.  A path that ends in '\' is that
; directory, as in Windows 95; MS-DOS refuses it.
;==============================================================================
TLFN_DIR        proc    near
        xor     ax, ax
        mov     [bits], ax              ; the /P of the printing routines
        mov     [tlfn_sw], al
        mov     word ptr [tlfn_arg1], ax        ; none, and no "X:"
        mov     si, offset TRANGROUP:tlfn_dircmd
        call    find_name_in_environment
        jc      tdir_cmdline
        push    ds                      ; DIRCMD -> tlfn_line, CR-terminated
        push    es
        pop     ds
        push    cs
        pop     es
        mov     si, di
        mov     di, offset TRANGROUP:tlfn_line
        mov     cx, 255
tdir_env:
        lodsb
        or      al, al
        jz      tdir_env_end
        stosb
        loop    tdir_env
tdir_env_end:
        mov     al, 0Dh
        stosb
        pop     ds
        mov     si, offset TRANGROUP:tlfn_line
        call    tdir_parse
        jnc     tdir_cmdline
        call    std_eprintf
        mov     dx, offset TRANGROUP:envmes_ptr
        call    std_eprintf
tdir_cmdline:
        push    ds
        pop     es
        mov     si, 81h
        call    tdir_parse
        jnc     tdir_parsed
        jmp     tlfn_msg_err

tdir_parsed:
        test    byte ptr [tlfn_sw], SW_P
        jz      tdir_volume
        call    dir_pause_init
tdir_volume:
        mov     ax, word ptr [tlfn_arg1]
        cmp     ah, ':'
        je      tdir_letter
        mov     ah, 19h
        int     21h
        add     al, 'A'
tdir_letter:
        and     al, 0DFh
        sub     al, '@'
        mov     ds:[5Ch], al            ; the FCB drive of the volume label
        mov     bl, al
        mov     ax, 4409h
        int     21h
        mov     dx, offset TRANGROUP:baddrv_ptr
        jnc     tdir_drive
        jmp     tlfn_msg_err
tdir_drive:
        test    byte ptr [tlfn_sw], SW_B
        jnz     tdir_spec
        call    dir_volume

tdir_spec:
        call    tdir_probe
        ; tlfn_walk = the directory, tlfn_pat = the names to list there: "*.*"
        ; for a directory, else the last component
        mov     si, offset TRANGROUP:tlfn_arg1
        call    tlfn_basename_ptr
        cmp     byte ptr [si], 0
        je      tdir_star               ; "", "C:", "C:\"
        call    tlfn_has_wild
        je      tdir_split
        push    si
        mov     dx, offset TRANGROUP:tlfn_arg1
        call    tdir_enter
        pop     si
        jnc     tdir_all
        cmp     word ptr [si], '..'
        jne     tdir_split
        cmp     byte ptr [si + 2], 0
        je      tdir_nodir              ; ".." in the root
tdir_split:
        mov     di, offset TRANGROUP:tlfn_pat
        cmp     byte ptr [si], '.'      ; .TXT is *.TXT
        jne     tdir_base
        mov     al, '*'
        stosb
tdir_base:
        xor     bx, bx
tdir_base_lp:
        lodsb
        stosb
        cmp     al, '.'
        jne     tdir_base_nul
        inc     bx
tdir_base_nul:
        or      al, al
        jnz     tdir_base_lp
        or      bx, bx                  ; A is A.*, unless that is longer than
        jnz     tdir_prefix             ;  what CKLFN takes as a pattern (75)
        dec     di
        cmp     di, offset TRANGROUP:tlfn_pat + 73
        ja      tdir_prefix
        mov     si, offset TRANGROUP:tlfn_msg_star + 1
        call    tlfn_strcpy
        jmp     short tdir_prefix
tdir_star:
        call    tdir_pat_all
tdir_prefix:
        mov     si, offset TRANGROUP:tlfn_arg1
        mov     di, offset TRANGROUP:tlfn_arg2
        call    tlfn_copy_dir_prefix
        dec     di
        mov     word ptr [di], '.'
        mov     dx, offset TRANGROUP:tlfn_arg2
        call    tdir_enter
        jnc     tdir_tree_go
        push    ax
        mov     si, offset TRANGROUP:tlfn_arg1
        call    tlfn_basename_ptr
        pop     ax
        cmp     ax, 5
        ja      tdir_error              ; the drive, not the path
        cmp     byte ptr [si], 0
        je      tdir_nodir              ; "NOSUCH\"
tdir_error:
        jmp     tlfn_ext_err
tdir_nodir:
        mov     dx, offset TRANGROUP:badcd_ptr
        jmp     tlfn_msg_err
tdir_all:
        call    tdir_pat_all
tdir_tree_go:
        cmp     [tlfn_active], 0        ; the disk may have come only now
        je      tdir_go
        call    tdir_probe
tdir_go:
        call    tdir_tree

        test    byte ptr [tlfn_sw], SW_B
        jnz     tdir_ret
        cmp     [dir_total], 0
        jne     tdir_total
        test    byte ptr [tlfn_sw], SW_S
        jz      tdir_none
        call    tdir_name               ; the first directory's
        call    tdir_head
tdir_none:
        mov     ax, 2                   ; File not found
        cmp     byte ptr [dos_ver + 1], 7
        jae     tdir_none95
        jmp     tlfn_ext_err
tdir_none95:                            ; Windows 95: and the bytes free
        mov     [msg_disp_class], 1     ; ext_msg_class
        mov     [extend_buf_ptr], ax
        mov     dx, offset TRANGROUP:extend_buf_ptr
        call    std_eprintf
        jmp     short tdir_free
tdir_total:
        test    byte ptr [tlfn_sw], SW_S
        jz      tdir_free
        call    dir_crlf
        mov     dx, offset TRANGROUP:totmes_ptr
        call    std_printf
        call    dir_crlf
        mov     si, offset TRANGROUP:dir_total
        call    dir_sum
tdir_free:
        mov     dl, ds:[5Ch]
        call    dir_free
tdir_ret:
        ret
TLFN_DIR        endp

; Is the LFN API there for the drive listed?  With no disk in it, DIR asks
; "Abort, Retry, Fail" as often as MS-DOS 5: the question of the API fails.
tdir_probe      proc    near
        push    es
        mov     ax, 3524h
        int     21h
        push    es
        push    bx
        mov     ax, 2524h
        mov     dx, offset TRANGROUP:tdir_fail
        int     21h
        mov     si, offset TRANGROUP:tlfn_arg1
        call    tlfn_name_lfn
        pop     dx
        pop     ds
        mov     ax, 2524h
        int     21h
        push    cs
        pop     ds
        pop     es
        ret
tdir_fail:
        mov     al, 3
        iret
tdir_probe      endp

; tlfn_pat = every name
tdir_pat_all    proc    near
        mov     si, offset TRANGROUP:tlfn_msg_star
        mov     di, offset TRANGROUP:tlfn_pat
        jmp     tlfn_strcpy
tdir_pat_all    endp

; tlfn_walk = the full 8.3 path of the directory at DX.  CF=1: it is none, or
; AX = DOS error.  Without the LFN API, going there and back tells.
tdir_enter      proc    near
        cmp     [tlfn_active], 0
        jne     ten_plain
        mov     si, dx
        mov     di, offset TRANGROUP:tlfn_walk
        call    tlfn_7160_short
        jc      ten_ret
        mov     ax, 7143h
        xor     bl, bl
        mov     dx, di
        stc
        int     21h
        jc      ten_ret
        and     cl, 10h                 ; CF=0
        jnz     ten_ret
        mov     ax, 3
        stc
ten_ret:
        ret
ten_plain:
        push    dx
        mov     dl, ds:[5Ch]
        call    savudir
        pop     dx
        jc      ten_error
        mov     ah, 3Bh
        int     21h
        jc      ten_error
        call    setrest1
        mov     dl, ds:[5Ch]
        mov     di, offset TRANGROUP:tlfn_walk
        call    savudir1
        call    restudir
        clc
        ret
ten_error:
        call    get_ext_error_number
        stc
        ret
tdir_enter      endp

; tlfn_path = tlfn_walk with long names, if there are any and they fit
tdir_name       proc    near
        mov     si, offset TRANGROUP:tlfn_walk
        mov     di, offset TRANGROUP:tlfn_path
        cmp     [tlfn_active], 0
        jne     tdn_copy
        mov     ax, 7160h
        mov     cx, 2
        stc
        int     21h
        jnc     ten_ret
tdn_copy:
        jmp     tlfn_strcpy
tdir_name       endp

; Switches and the argument of the CR-terminated tail at SI.  CF=1: DX = the
; message for what is wrong there
tdir_parse      proc    near
        xor     bp, bp                  ; no argument yet
tpa_lp:
        mov     [parse_last], si        ; MS-DOS 5 shows the first parameter
        dec     si                      ;  with the blanks before it
tpa_blank:
        inc     si
        mov     al, [si]
        cmp     al, ' '
        je      tpa_blank
        cmp     al, 9
        je      tpa_blank
        cmp     al, ','
        je      tpa_empty
        mov     cx, 4                   ; Invalid keyword
        cmp     al, '='
        je      tpa_odd
        mov     cl, 1                   ; Too many parameters
        or      bp, bp
        jnz     tpa_sep
        mov     cl, 9                   ; Parameter format not correct
tpa_sep:
        cmp     al, ';'
        je      tpa_odd
        cmp     al, '+'
        je      tpa_odd
        mov     di, offset TRANGROUP:tlfn_tmp
        call    tlfn_next_token
        jnc     tpa_tok
        clc
        ret

tpa_empty:                              ; Nothing before a comma: every entry
        mov     cx, 1                   ; Too many parameters
        inc     bp
        cmp     bp, cx
        jne     tpa_odd_end
        or      [tlfn_sw], SW_A
        mov     word ptr [tlfn_amust], 0
        inc     si
        jmp     short tpa_lp

tpa_odd:
        inc     si
        mov     al, [si]
        call    tlfn_is_eol
        je      tpa_odd_end
        cmp     al, '/'
        je      tpa_odd_end
        call    tlfn_is_delim
        jne     tpa_odd
tpa_odd_end:
        jmp     tpa_msg

tpa_tok:
        push    dx
        push    si
        mov     si, offset TRANGROUP:tlfn_tmp
        cmp     byte ptr [si], '/'
        je      tpa_sw
        mov     ax, 1                   ; Too many parameters
        inc     bp
        cmp     bp, 1
        jne     tpa_bad
        mov     di, offset TRANGROUP:tlfn_arg1
        mov     word ptr [di], 0        ; "" has no "X:"
        call    tlfn_strcpy
        jmp     short tpa_next
tpa_sw:
        inc     si
        call    tdir_switch
        jc      tpa_bad
tpa_next:
        pop     si
        pop     dx
        mov     al, [si]
        call    tlfn_is_delim
        jne     tpa_more
        cmp     byte ptr [tlfn_tmp], '/'
        jne     tpa_after
        cmp     al, ' '                 ; a switch takes one blank
        ja      tpa_more
        inc     si
tpa_more:
        jmp     tpa_lp
tpa_after:                              ; a name all blanks and one comma
        inc     si
        cmp     al, ' '
        ja      tpa_more
        mov     al, [si]
        cmp     al, ' '
        je      tpa_after
        cmp     al, 9
        je      tpa_after
        cmp     al, ','
        je      tpa_after
        jmp     short tpa_more

tpa_bad:
        pop     si
        pop     dx
        mov     cx, ax
        cmp     [parse_last], dx
        ja      tpa_show                ; just the value of a switch
tpa_msg:                                ; CX, up to SI and the delimiter there
        mov     al, [si]
        call    tlfn_is_delim
        jne     tpa_show
        inc     si
tpa_show:
        mov     ax, cx
        call    setup_parse_error_msg
        stc
        ret
tdir_parse      endp

; The switch at SI (after its '/'), at DX in the tail.  CF=1: AX = the parse
; message, for [parse_last]
tdir_switch     proc    near
        lodsb
        xor     bx, bx
        cmp     al, '-'
        jne     tsw_letter
        inc     bx
        lodsb
tsw_letter:
        and     al, 0DFh
        mov     di, offset TRANGROUP:tlfn_sw_chars
        mov     cx, 8
        repne   scasb
        jne     tsw_bad
        cmp     word ptr [si], ':'      ; and no value?
        je      tsw_value
        neg     cx
        add     cx, 7                   ; CL = index of the letter
        mov     ah, 1
        shl     ah, cl
        or      bx, bx
        jz      tsw_on
        not     ah
        and     [tlfn_sw], ah
        jmp     short tsw_end
tsw_on:
        or      [tlfn_sw], ah
        cmp     al, 'A'
        je      tsw_attr
        cmp     al, 'O'
        je      tsw_order
        cmp     al, 'C'
        jne     tsw_end
        call    tsw_colon
        mov     al, [si]
        and     al, 0DFh
        cmp     al, 'H'
        jne     tsw_ratio
        inc     si
tsw_ratio:
        cmp     byte ptr [si], 0
        jne     tsw_value
        ret                             ; CF=0
tsw_end:
        cmp     byte ptr [si], 0
        je      tsw_ret                 ; CF=0
tsw_bad:
        mov     ax, 3                   ; Invalid switch
        stc
tsw_ret:
        ret
tsw_value:
        mov     ax, 9                   ; Parameter format not correct
        stc
        ret

tsw_attr:
        mov     word ptr [tlfn_amust], 0        ; and tlfn_anot
        call    tsw_colon
tsa_lp:
        lodsb
        or      al, al
        jz      tsw_ret                 ; CF=0
        mov     bx, offset TRANGROUP:tlfn_amust
        mov     dx, offset TRANGROUP:tlfn_anot
        cmp     al, '-'
        jne     tsa_letter
        xchg    bx, dx
        lodsb
tsa_letter:
        and     al, 0DFh
        mov     di, offset TRANGROUP:tlfn_attr_chars
        mov     cx, 6
        repne   scasb
        jne     tsw_value
        neg     cx
        add     cx, 5
        mov     ah, 1
        shl     ah, cl
        or      [bx], ah
        not     ah                      ; the last one of a letter counts
        mov     bx, dx
        and     [bx], ah
        jmp     short tsa_lp

tsw_order:
        call    tsw_colon
        mov     bx, offset TRANGROUP:tlfn_order
        mov     byte ptr [bx], 0        ; ends the keys up to a bad one
tso_lp:
        lodsb
        or      al, al
        jz      tso_end
        mov     ah, 0
        cmp     al, '-'
        jne     tso_letter
        mov     ah, 80h
        lodsb
tso_letter:
        and     al, 0DFh
        mov     di, offset TRANGROUP:tlfn_ord_chars
        mov     cx, 6
        repne   scasb
        jne     tsw_value
        cmp     bx, offset TRANGROUP:tlfn_order + 6
        jae     tsw_value
        or      al, ah
        mov     ah, 0
        mov     [bx], ax
        inc     bx
        jmp     short tso_lp
tso_end:
        cmp     bx, offset TRANGROUP:tlfn_order
        jne     tso_ret
        mov     word ptr [bx], 'N' shl 8 + 'G'  ; /O alone: directories first,
        mov     word ptr [bx + 2], 'E'          ; by name, then extension
tso_ret:
        clc
        ret

; Skip a ':'; what follows is what a message about it shows
tsw_colon:
        cmp     byte ptr [si], ':'
        jne     tsc_value
        inc     si
tsc_value:
        mov     ax, si
        sub     ax, offset TRANGROUP:tlfn_tmp
        add     ax, dx
        mov     [parse_last], ax
        ret
tdir_switch     endp

; List tlfn_walk, then with /S each directory below it, those of a directory
; in the order of their 8.3 names
tdir_tree       proc    near
        mov     [tlfn_depth], 0
tt_dir:
        call    tdir_name
        call    tdir_list
        test    byte ptr [tlfn_sw], SW_S
        jnz     tt_sub
        ret
tt_sub:
        mov     byte ptr [tlfn_last], 0 ; none listed here yet
tt_next:
        ; tlfn_best = the first 8.3 name after tlfn_last
        mov     byte ptr [tlfn_best], 0
        mov     si, offset TRANGROUP:tlfn_msg_star
        call    tdir_path
        mov     cx, 10h
        call    tlfn_find_first
        jc      tt_end
tt_lp:
        test    byte ptr [tlfn_wfd], 10h
        jz      tt_skip
        call    tdir_is_dot
        je      tt_skip
        call    tdir_dent
        mov     di, offset TRANGROUP:tlfn_last
        call    tt_cmp
        jbe     tt_skip
        mov     di, offset TRANGROUP:tlfn_best
        cmp     byte ptr [di], 0
        je      tt_take
        call    tt_cmp
        jae     tt_skip
        mov     di, offset TRANGROUP:tlfn_best
tt_take:
        mov     si, offset TRANGROUP:tlfn_dent
        mov     cx, 11
        rep     movsb
tt_skip:
        call    tlfn_find_next
        jnc     tt_lp
        call    tlfn_find_close
tt_end:
        cmp     byte ptr [tlfn_best], 0
        je      tt_up
        mov     si, offset TRANGROUP:tlfn_best
        mov     di, offset TRANGROUP:tlfn_last
        mov     cx, 11
        rep     movsb
        ; Go down, unless the path would grow past what DOS takes
        mov     di, offset TRANGROUP:tlfn_walk
        call    tlfn_end_di
        cmp     di, offset TRANGROUP:tlfn_walk + 128 - 14
        ja      tt_again
        push    di
        mov     si, offset TRANGROUP:tlfn_best
        mov     di, offset TRANGROUP:tlfn_arg2
        call    dir_8_3
        mov     byte ptr [di], 0
        pop     di
        mov     si, offset TRANGROUP:tlfn_arg2
        call    tdir_join
        inc     [tlfn_depth]
        jmp     tt_dir
tt_up:
        ; Back in the parent, go on after the 8.3 name of this directory
        dec     [tlfn_depth]
        js      tt_ret
        mov     si, offset TRANGROUP:tlfn_walk
        call    tlfn_basename_ptr
        call    tdir_fcb
        mov     si, offset TRANGROUP:tlfn_dent
        mov     di, offset TRANGROUP:tlfn_last
        mov     cx, 11
        rep     movsb
        mov     si, offset TRANGROUP:tlfn_walk
        call    tdir_cut
tt_again:
        jmp     tt_next

; Compare the 8.3 names of tlfn_dent and at DI
tt_cmp:
        mov     si, offset TRANGROUP:tlfn_dent
        mov     cx, 11
        repe    cmpsb
tt_ret:
        ret
tdir_tree       endp

; The entries of tlfn_walk that match tlfn_pat; with /S, a directory without
; any is left out
tdir_list       proc    near
        xor     ax, ax
        mov     di, offset TRANGROUP:dir_tally
        mov     cx, 5
        rep     stosw
        test    byte ptr [tlfn_sw], SW_S
        jnz     tl_find
        call    tdir_head
tl_find:
        mov     si, offset TRANGROUP:tlfn_pat
        call    tdir_path
        mov     cx, 10h                 ; directories and files
        test    byte ptr [tlfn_sw], SW_A
        jz      tl_first
        mov     cl, 37h                 ; /A: every entry
tl_first:
        call    tlfn_find_first
        jnc     tl_found
        ret
tl_found:
        call    tdir_sort_init
tl_lp:
        test    byte ptr [tlfn_sw], SW_A
        jz      tl_bare
        mov     al, [tlfn_wfd]
        mov     ah, al
        and     ah, [tlfn_amust]
        cmp     ah, [tlfn_amust]
        jne     tl_next
        test    al, [tlfn_anot]
        jnz     tl_next
tl_bare:
        test    byte ptr [tlfn_sw], SW_B
        jz      tl_take
        call    tdir_is_dot             ; /B leaves out "." and ".."
        je      tl_next
tl_take:
        call    tdir_dent
        cmp     [dir_tally], 0
        jne     tl_count
        test    byte ptr [tlfn_sw], SW_S
        jz      tl_count
        call    tdir_head
tl_count:
        mov     si, offset TRANGROUP:tlfn_dent
        call    dir_count
        test    byte ptr [tlfn_sw], SW_O
        jz      tl_print
        call    tdir_store
        jmp     short tl_next
tl_print:
        call    tdir_entry
tl_next:
        call    tlfn_find_next
        jnc     tl_lp
        call    tlfn_find_close
        call    tdir_flush

        cmp     [dir_tally], 0
        je      tl_ret
        test    byte ptr [tlfn_sw], SW_B
        jnz     tl_ret
        call    dir_wide_end
        mov     si, offset TRANGROUP:dir_tally
        jmp     dir_sum
tl_ret:
        ret
tdir_list       endp

; The heading of tlfn_path: behind a blank, or with /S below a blank line
tdir_head       proc    near
        test    byte ptr [tlfn_sw], SW_B
        jnz     th_ret
        test    byte ptr [tlfn_sw], SW_S
        jz      th_blank
        call    dir_crlf
        jmp     dir_head
th_blank:
        mov     al, ' '
        call    print_char
        jmp     dir_head
th_ret:
        ret
tdir_head       endp

; Cut the last component off the path at SI; a root keeps its '\'
tdir_cut        proc    near
        call    tlfn_basename_ptr
        cmp     byte ptr [si - 2], ':'
        je      tcu_end
        dec     si
tcu_end:
        mov     byte ptr [si], 0
        ret
tdir_cut        endp

; tlfn_tmp = tlfn_walk, '\' and the name at SI
tdir_path       proc    near
        push    si
        mov     si, offset TRANGROUP:tlfn_walk
        mov     di, offset TRANGROUP:tlfn_tmp
        mov     dx, di
        call    tlfn_strcpy
        dec     di
        pop     si
; DI -> the NUL ending a path: a '\' unless it ends in one, then the name SI
tdir_join:
        cmp     byte ptr [di - 1], '\'
        je      tdj_name
        mov     al, '\'
        stosb
tdj_name:
        jmp     tlfn_strcpy
tdir_path       endp

; ZF=1 if the entry found is "." or ".."
tdir_is_dot     proc    near
        cmp     byte ptr [tlfn_wfd + 2Ch], '.'
        jne     tdd_ret
        cmp     byte ptr [tlfn_wfd + 2Dh], 0
        je      tdd_ret
        cmp     word ptr [tlfn_wfd + 2Dh], '.' ; ".." and NUL
tdd_ret:
        ret
tdir_is_dot     endp

; tlfn_dent = the 8.3 name at SI in FCB form
tdir_fcb        proc    near
        mov     di, offset TRANGROUP:tlfn_dent
        push    di
        mov     cx, 11
        mov     al, ' '
        rep     stosb
        pop     di
        mov     cl, 8
tdf_base:
        lodsb
        or      al, al
        jz      tdf_ret
        cmp     al, '.'
        jne     tdf_char
        cmp     di, offset TRANGROUP:tlfn_dent
        je      tdf_char                ; "." and ".."
        cmp     byte ptr [di - 1], '.'
        je      tdf_char
        mov     di, offset TRANGROUP:tlfn_dent + 8
        mov     cl, 3
        jmp     short tdf_base
tdf_char:
        jcxz    tdf_base
        stosb
        dec     cx
        jmp     short tdf_base
tdf_ret:
        ret
tdir_fcb        endp

; The entry found -> tlfn_dent as a directory entry (8.3 name in FCB form,
; attribute, time, date, size) and its long name -> tlfn_lname
tdir_dent       proc    near
        mov     si, offset TRANGROUP:tlfn_wfd + 130h
        cmp     byte ptr [si], 0
        jne     tdt_name
        mov     si, offset TRANGROUP:tlfn_wfd + 2Ch
tdt_name:
        call    tdir_fcb
        mov     al, [tlfn_wfd]
        mov     [tlfn_dent + 11], al
        mov     si, offset TRANGROUP:tlfn_wfd + 14h     ; DOS time and date
        mov     di, offset TRANGROUP:tlfn_dent + 22
        movsw
        movsw
        mov     si, offset TRANGROUP:tlfn_wfd + 20h     ; size
        add     di, 2
        movsw
        movsw
        mov     si, offset TRANGROUP:tlfn_wfd + 2Ch
        mov     di, offset TRANGROUP:tlfn_lname
        jmp     tlfn_strcpy
tdir_dent       endp

; Print tlfn_dent and tlfn_lname as /B, /W or full DIR line.  As in Windows
; 95, /L lower-cases what the 8.3 DIR prints, not a long name beside it.
tdir_entry      proc    near
        test    byte ptr [tlfn_sw], SW_B
        jz      te_full
        test    byte ptr [tlfn_sw], SW_S
        jz      te_bare
        mov     si, offset TRANGROUP:tlfn_path  ; /B /S: the whole path
        mov     cx, -1
        call    te_lower
        call    tlfn_puts_z
        mov     al, '\'
        cmp     byte ptr [tlfn_path + 3], 0
        je      te_bare                 ; a root ends in it
        call    tlfn_putc
te_bare:
        mov     si, offset TRANGROUP:tlfn_lname
        mov     cx, -1
        call    te_lower
        jmp     short te_puts
te_full:
        mov     si, offset TRANGROUP:tlfn_dent
        mov     cx, 11
        call    te_lower
        test    byte ptr [tlfn_sw], SW_W
        jz      te_line
        jmp     dir_wide
te_line:
        call    dir_line
        cmp     [tlfn_active], 0
        jne     te_end
        mov     al, ' '
        call    tlfn_putc
        mov     si, offset TRANGROUP:tlfn_lname
te_puts:
        call    tlfn_puts_z
te_end:
        jmp     dir_crlf
tdir_entry      endp

; With /L, lower-case A-Z of the string at SI, CX characters or up to its NUL
te_lower        proc    near
        test    byte ptr [tlfn_sw], SW_L
        jz      tel_ret
        push    si
tel_lp:
        mov     al, [si]
        or      al, al
        jz      tel_end
        cmp     al, 'A'
        jb      tel_next
        cmp     al, 'Z'
        ja      tel_next
        or      byte ptr [si], 20h
tel_next:
        inc     si
        loop    tel_lp
tel_end:
        pop     si
tel_ret:
        ret
te_lower        endp

;------------------------------------------------------------------------------
; DIR /O: the entries of a directory are kept in COMMAND's buffer below the
; transient (TPA, BYTCNT bytes, as COPY uses it), each as tlfn_dent and its
; long name, with a sorted index of their offsets growing down from the top.
; An entry that does not fit lists what is sorted so far and starts again.
;------------------------------------------------------------------------------
tdir_store      proc    near
        mov     di, offset TRANGROUP:tlfn_lname
        call    tlfn_end_di
        inc     di
        sub     di, offset TRANGROUP:tlfn_dent
        mov     bx, di                  ; BX = bytes of the entry
        call    tdir_room
        jae     ts_room
        cmp     [tlfn_recs], 0
        jne     ts_full
        jmp     tdir_entry              ; not even alone: list it now
ts_full:
        call    tdir_flush              ; it uses tlfn_dent and tlfn_lname
        call    tdir_dent
        jmp     short tdir_store
ts_room:
        mov     es, [tpa]
        mov     dx, [tlfn_idx]          ; binary search in [DX, CX)
        mov     cx, [bytcnt]
        and     cl, 0FEh
ts_search:
        cmp     dx, cx
        jae     ts_insert
        mov     ax, cx
        sub     ax, dx
        shr     ax, 1
        and     al, 0FEh
        add     ax, dx
        mov     di, ax
        mov     di, es:[di]
        push    ax
        call    tdir_cmp
        or      al, al
        pop     ax
        js      ts_lower
        inc     ax
        inc     ax
        mov     dx, ax                  ; after equal entries: stable
        jmp     short ts_search
ts_lower:
        mov     cx, ax
        jmp     short ts_search
ts_insert:
        mov     si, [tlfn_idx]          ; move the index below DX down
        mov     di, si
        dec     di
        dec     di
        mov     [tlfn_idx], di
        mov     cx, dx
        sub     cx, si
        shr     cx, 1
        mov     ax, [tlfn_recs]
        push    ds
        push    es
        pop     ds
        rep     movsw
        stosw                           ; the new entry's offset
        pop     ds
        mov     di, ax
        mov     si, offset TRANGROUP:tlfn_dent
        mov     cx, bx
        rep     movsb
        mov     [tlfn_recs], di
        push    ds
        pop     es
        ret
tdir_store      endp

; CF=0 if BX bytes and an index word fit between entries and index
tdir_room       proc    near
        mov     ax, [tlfn_idx]
        sub     ax, [tlfn_recs]
        sub     ax, 2
        jb      tr_ret
        cmp     ax, bx
tr_ret:
        ret
tdir_room       endp

; List the stored entries in index order and empty the buffer
tdir_flush      proc    near
        mov     si, [tlfn_idx]
tf_lp:
        mov     ax, [bytcnt]
        and     al, 0FEh
        cmp     si, ax
        jae     tdir_sort_init
        push    si
        push    ds
        mov     ds, [tpa]
        mov     si, [si]
        mov     di, offset TRANGROUP:tlfn_dent
        mov     cx, 32
        rep     movsb
tf_name:
        lodsb
        stosb
        or      al, al
        jnz     tf_name
        pop     ds
        call    tdir_entry
        pop     si
        inc     si
        inc     si
        jmp     short tf_lp
tdir_flush      endp

tdir_sort_init  proc    near
        mov     [tlfn_recs], 0
        mov     ax, [bytcnt]
        and     al, 0FEh
        mov     [tlfn_idx], ax
        ret
tdir_sort_init  endp


; Compare the new entry (tlfn_dent) with the stored one at ES:DI by the /O
; keys: AL = -1 if the new one goes first, 1 if after, 0 if equal
tdir_cmp        proc    near
        push    bx
        mov     bx, offset TRANGROUP:tlfn_order
tc_key:
        mov     al, [bx]
        or      al, al
        jz      tc_ret
        push    bx
        push    di
        and     al, 7Fh
        cmp     al, 'S'
        je      tc_size
        cmp     al, 'D'
        je      tc_date
        cmp     al, 'G'
        je      tc_group
        cmp     al, 'C'
        je      tc_ratio
        mov     si, offset TRANGROUP:tlfn_dent  ; N and E: the 8.3 name
        push    cx
        mov     cx, 8
        cmp     al, 'E'
        jne     tc_str
        add     si, cx
        add     di, cx
        mov     cl, 3
tc_str:
        repe    cmpsb
        pop     cx
        jmp     short tc_last
tc_size:
        mov     ax, word ptr [tlfn_dent + 30]
        cmp     ax, es:[di + 30]
        jne     tc_diff
        mov     ax, word ptr [tlfn_dent + 28]
        cmp     ax, es:[di + 28]
        jmp     short tc_last
tc_date:
        mov     ax, word ptr [tlfn_dent + 24]
        cmp     ax, es:[di + 24]
        jne     tc_diff
        mov     ax, word ptr [tlfn_dent + 22]
        cmp     ax, es:[di + 22]
        jmp     short tc_last
tc_ratio:
        mov     al, [tlfn_dent + 11]    ; every file is 1.0 to 1.0, a directory
        mov     ah, es:[di + 11]        ; has no ratio and goes last
        jmp     short tc_dirs
tc_group:
        mov     al, es:[di + 11]        ; directories first
        mov     ah, [tlfn_dent + 11]
tc_dirs:
        and     ax, 1010h
        cmp     al, ah
tc_last:
        je      tc_eq
tc_diff:
        mov     al, -1                  ; flags of "new against stored"
        jb      tc_sign
        mov     al, 1
tc_sign:
        pop     di
        pop     bx
        test    byte ptr [bx], 80h
        jz      tc_ret
        neg     al
tc_ret:
        pop     bx
        ret
tc_eq:
        pop     di
        pop     bx
        inc     bx
        jmp     tc_key
tdir_cmp        endp

;==============================================================================
; Utility Helpers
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

TRANCODE        ENDS
        END
