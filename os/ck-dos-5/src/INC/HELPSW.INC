; Copyright (c) 2026 C. Klukas. All rights reserved.
; SPDX-License-Identifier: MIT
;
; HELPSW.INC - the /? help of a program.
;
; ckdist writes the text, from CMD\HELP\topics.json, to the end of the program
; file, so it takes no memory:
;	DB	errorlevel before DOS 6.20, errorlevel from DOS 6.20 on
;	DB	text, 0
;	DW	minus the length of all this
;	DB	'/?'
; A program without the last two bytes has no help.
; A line that begins with HELP_NEW or HELP_OLD is only for DOS 6.20 and later,
; or only for the versions before.  Behind the text of COMMAND.COM itself are
; those of its commands, each preceded by its names, DB length, name, and DB 9.

HELP_NEW	EQU	0Eh
HELP_OLD	EQU	0Fh
HELP_BUF	EQU	64

IFNDEF HELP_PRINT_ONLY
; If /? is on the command line, and not in quotes, HELP_SHOW.  Else all
; registers are kept.
HELP_SWITCH PROC NEAR
	push	ax
	push	bx
	push	cx
	push	si
	push	ds
	mov	ah,62h
	int	21h
	mov	ds,bx
	mov	si,80h
	lodsb
	mov	cl,al
	xor	ch,ch
	xor	ah,ah			; 1 = in quotes
HSW_NEXT:
	jcxz	HSW_NONE
	lodsb
	dec	cx
	cmp	al,'"'
	jne	HSW_CHAR
	xor	ah,1
HSW_CHAR:
	cmp	ax,'/'
	jne	HSW_NEXT
	cmp	byte ptr [si],'?'
	jne	HSW_NEXT
	jmp	short HELP_SHOW
HSW_NONE:
	pop	ds
	pop	si
	pop	cx
	pop	bx
	pop	ax
	ret
HELP_SWITCH ENDP

; Print the text and end the program.
HELP_SHOW PROC NEAR
	cld
	mov	ah,62h
	int	21h
	mov	ds,bx
	mov	ds,ds:[2Ch]
	xor	si,si
HSH_ENV:				; the program's path is behind the
	lodsw				;  environment: 0, 0, count word
	dec	si
	or	ax,ax
	jnz	HSH_ENV
	lea	dx,[si+3]
	call	HELP_VERSION
	mov	es,di			; an errorlevel, if there is no file
	mov	ax,3D00h
	int	21h
	jc	HSH_END
	xchg	bx,ax
	push	ss
	pop	ds
	sub	sp,HELP_BUF
	mov	dx,-4
	call	HELP_SEEK
	cmp	word ptr [si+2],'?/'
	jne	HSH_END
	mov	dx,[si]
	call	HELP_SEEK
	add	di,si
	mov	al,[di-HELP_NEW]
	sub	di,si
	mov	es,ax
	lodsw
	dec	cx
	dec	cx
	xor	bp,bp
HSH_PRINT:
	call	HELP_PRINT
	jc	HSH_END
	call	HELP_READ
	jcxz	HSH_END
	jmp	HSH_PRINT
HSH_END:
	mov	ax,es
	mov	ah,4Ch
	int	21h
HELP_SHOW ENDP

; Read from DX before the end of the file BX, or from where it is, to the
; buffer above the return address.  Returns SI -> buffer, CX = length.
HELP_SEEK PROC NEAR
	mov	cx,-1
	mov	ax,4202h
	int	21h
HELP_READ:
	mov	si,sp
	inc	si
	inc	si
	mov	dx,si
	mov	cx,HELP_BUF
	mov	ah,3Fh
	int	21h
	xchg	cx,ax
	ret
HELP_SEEK ENDP
ENDIF

; DI = the mark of the lines that are not for this DOS version.
HELP_VERSION PROC NEAR
	mov	ah,30h
	int	21h
	xchg	al,ah
	cmp	ax,0614h
	sbb	di,di
	add	di,HELP_OLD
	ret
HELP_VERSION ENDP

; Print CX characters at DS:SI.  BP = 0 at the start of the text; it is not 0
; inside a line that is left out.  Returns carry at the end of the text: a 0
; or the length of a name.
HELP_PRINT PROC NEAR
	lodsb
	cmp	al,9
	jb	HPR_RET
	cbw
	cmp	ax,di
	jne	HPR_CHAR
	mov	bp,ax
HPR_CHAR:
	xchg	dx,ax
	or	bp,bp
	jnz	HPR_LINE
	cmp	dl,HELP_NEW
	je	HPR_LINE
	cmp	dl,HELP_OLD
	je	HPR_LINE
	mov	ah,2
	int	21h
HPR_LINE:
	cmp	dl,10
	jne	HPR_NEXT
	xor	bp,bp
HPR_NEXT:				; no carry: a tab is not in the text
	loop	HELP_PRINT
HPR_RET:
	ret
HELP_PRINT ENDP
