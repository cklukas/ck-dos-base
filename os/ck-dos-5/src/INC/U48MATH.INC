; Copyright (c) 2026 C. Klukas. All rights reserved.
; SPDX-License-Identifier: MIT
;
; U48MATH.INC - 32/48-bit helpers shared by the FAT32 FORMAT and CHKDSK
; handlers and COMMAND's DIR (pure 8086).  Include inside the code segment.

; DX:AX / BX -> DX:AX quotient, CX remainder
u32_div16       proc    near
        push    ax
        mov     ax, dx
        xor     dx, dx
        div     bx
        mov     cx, ax
        pop     ax
        div     bx
        xchg    cx, dx
        ret
u32_div16       endp

; DX:AX * BX -> CX:DX:AX (48-bit unsigned product)
u32_mul16       proc    near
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
u32_mul16       endp

; CX:DX:AX (unsigned) -> decimal on standard output; AX and DX are lost
u48_print       proc    near
        push    bx
        push    cx
        push    si
        push    di
        push    bp
        mov     si, ax
        mov     bp, dx
        mov     bx, 10
        xor     di, di
u48_digit:
        xor     dx, dx
        mov     ax, cx
        div     bx
        mov     cx, ax
        mov     ax, bp
        div     bx
        mov     bp, ax
        mov     ax, si
        div     bx
        mov     si, ax
        push    dx                      ; remainder: the next digit
        inc     di
        or      ax, bp
        or      ax, cx
        jnz     u48_digit
u48_out:
        pop     dx
        add     dl, '0'
        mov     ah, 02h
        int     21h
        dec     di
        jnz     u48_out
        pop     bp
        pop     di
        pop     si
        pop     cx
        pop     bx
        ret
u48_print       endp

; AX -> four hex digits on standard output
hex16_print     proc    near
        push    bx
        push    cx
        push    dx
        mov     bx, ax
        mov     cx, 4
hex16_digit:
        push    cx
        mov     cl, 4
        rol     bx, cl
        pop     cx
        mov     dl, bl
        and     dl, 0Fh
        add     dl, '0'
        cmp     dl, '9'
        jbe     hex16_out
        add     dl, 'A' - '9' - 1
hex16_out:
        mov     ah, 02h
        int     21h
        loop    hex16_digit
        pop     dx
        pop     cx
        pop     bx
        ret
hex16_print     endp
