 page 80,132
;	SCCSID = @(#)tcmd1a.asm 1.1 85/05/14
;	SCCSID = @(#)tcmd1a.asm 1.1 85/05/14
TITLE	PART4 COMMAND Transient routines.

;	Internal commands DIR,PAUSE,ERASE,TYPE,VOL,VER

	INCLUDE comsw.asm
.xlist
.xcref
	INCLUDE DOSSYM.INC
	INCLUDE comseg.asm
	INCLUDE comequ.asm		;AC000;
	include ioctl.inc		;AN000;
.list
.cref

DATARES SEGMENT PUBLIC BYTE		;AN020;
	EXTRN	append_flag:byte	;AN020;
	EXTRN	append_state:word	;AN020;
DATARES ENDS				;AN020;

TRANDATA	SEGMENT PUBLIC BYTE	;AC000;
	EXTRN	bits:word
	EXTRN	Bytmes_ptr:word
	EXTRN	dirdat_mo_day:word	;AC000;
	EXTRN	dirdat_yr:word		;AC000;
	EXTRN	dirdattim_ptr:word
	EXTRN	dircont_ptr:word
	EXTRN	dirhead_ptr:word
	EXTRN	dirtim_hr_min:word	;AC000;
	EXTRN	Dirmes_ptr:word
	EXTRN	Dirsmes_ptr:word
	EXTRN	Dmes_ptr:word
	EXTRN	fremes_ptr:word
	EXTRN	string_buf_ptr:word
	EXTRN	tab_ptr:word		;AC000;
TRANDATA	ENDS

TRANSPACE	SEGMENT PUBLIC BYTE	;AC000;
	EXTRN	charbuf:byte
	EXTRN	dir_num:word
	EXTRN	dir_tally:word
	EXTRN	dir_total:word
	EXTRN	display_ioctl:word	;AC000;
	EXTRN	display_mode:byte	;AC000;
	EXTRN	dos_ver:word
	EXTRN	dir_width:word
	EXTRN	dir_sep:byte
	EXTRN	fullscr:word
	EXTRN	lincnt:byte		;AC000;
	EXTRN	linperpag:word		;AC000;
	EXTRN	resseg:word		;AN020;
	EXTRN	string_ptr_2:word
TRANSPACE	ENDS

TRANCODE	SEGMENT PUBLIC BYTE
	EXTRN	TLFN_DIR:NEAR
	EXTRN	dos_version:NEAR

ASSUME	CS:TRANGROUP,DS:NOTHING,ES:NOTHING,SS:NOTHING

;---------------

	EXTRN	std_printf:near


	PUBLIC	catalog
	PUBLIC	dir_count
	PUBLIC	dir_crlf
	PUBLIC	dir_free
	PUBLIC	dir_head
	PUBLIC	dir_line
	PUBLIC	dir_8_3
	PUBLIC	dir_pause_init
	PUBLIC	dir_sum
	PUBLIC	dir_volume
	PUBLIC	dir_wide
	PUBLIC	dir_wide_end


	break	Catalog - Directory command
assume	ds:trangroup,es:trangroup

;
; The DIR command displays the contents of a directory.
;
; ****************************************************************
; *
; * ROUTINE:	 CATALOG - display file(s) in directory
; *
; * FUNCTION:	 Clear the counters, turn APPEND off and go on in
; *		 TLFN_DIR; what it prints with is below.
; *
; * INPUT:	 command line at offset 81H
; *
; * OUTPUT:	 none
; *
; ****************************************************************

CATALOG:
	xor	ax,ax
	mov	[lincnt],al			; no /W row begun
	mov	di,offset trangroup:dir_tally	; and dir_total
	mov	cx,10
	rep	stosw
;
; Lay the listing out as the DOS version does (INT 21h AH=30h: VERSION= in
; CONFIG.SYS): from 6.20 on, numbers have four more columns and the thousands
; separator of the country; 7.xx is Windows 95, which counts directories apart.
;
	call	dos_version
	mov	bx,10				; dir_sep = BH = none
	mov	[dos_ver],ax
	cmp	ax,0614h
	jb	cat_layout
	mov	ax,3800h
	mov	dx,offset trangroup:charbuf
	int	int_command
	mov	bl,14
	mov	bh,[charbuf+7]
cat_layout:
	mov	[dir_sep],bh
	mov	bh,0
	mov	[dir_width],bx
;
; Check to see if APPEND installed.  If it is installed, set all flags
; off.	This will be reset in the HEADFIX routine
;
	mov	ax,AppendInstall		;AN020; see if append installed
	int	2fh				;AN020;
	cmp	al,0				;AN020; append installed?
	je	cat_dir 			;AN020; no - continue
	mov	ax,AppendDOS			;AN020; see if append DOS version right
	int	2fh				;AN020;
	cmp	ax,-1				;AN020; append version correct?
	jne	cat_dir 			;AN020; no - continue
	mov	ax,AppendGetState		;AN020; Get the state of Append
	int	2fh				;AN020;
	push	ds				;AN020; save current data segment
	mov	ds,[resseg]			;AN020; get resident segment
	assume	ds:resgroup			;AN020;
	mov	append_state,bx 		;AN020; save append state
	mov	append_flag,-1			;AN020; set append flag
	xor	bx,bx				;AN020; clear out state
	mov	ax,AppendSetState		;AN020; Set the state of Append
	int	2fh				;AN020;     set everything off
	pop	ds				;AN020; save current data segment
	assume	ds:trangroup			;AN020;
cat_dir:
	jmp	TLFN_DIR

;
; The bytes free on drive DL (1 = A), below the bytes of
; dir_sum; from version 7 on, behind the directories of all, if anything was
; listed.  INT 21h AX=7303h counts past 4 GB (FAT32); AH=36h is the fallback.
;
dir_free proc near
	push	dx
	mov	cx,18
	cmp	byte ptr [dos_ver+1],7
	jb	df_drive
	inc	cx
	cmp	[dir_total],0
	je	df_drive
	mov	cl,1
	call	dir_blanks
	mov	ax,[dir_total+8]
	mov	dir_num,ax
	mov	dx,offset trangroup:Dirsmes_ptr
	call	std_printf
	mov	cl,1
df_drive:
	call	dir_blanks
	pop	dx
	mov	al,dl
	add	al,'@'
	push	bp
	push	ds
	push	es
	sub	sp,48			; [BP+0..43] = 7303h buffer, [BP+44..47] = "X:\",0
	mov	bp,sp
	push	ss
	pop	ds
	push	ss
	pop	es
	mov	ah,':'
	mov	[bp+44],ax
	mov	word ptr [bp+46],'\'
	mov	word ptr [bp+2],0
	lea	dx,[bp+44]
	mov	di,bp
	mov	cx,44
	mov	ax,7303h
	stc
	int	int_command
	mov	ax,[bp+14h]		; available sectors
	mov	dx,[bp+16h]
	mov	bx,[bp+08h]		; bytes per sector
	mov	cl,[bp+44]
	lea	sp,[bp+48]
	pop	es
	pop	ds
	pop	bp
	jc	df_legacy
	call	u32_mul16		; CX:DX:AX = bytes free
	jmp	short df_print

df_legacy:
	mov	dl,cl
	sub	dl,'@'
	mov	ah,Get_Drive_Freespace
	int	int_command
	cmp	ax,-1
	retz
	mul	cx				; AX is bytes per cluster
	mul	bx
	xor	cx,cx
df_print:
	mov	bx,offset trangroup:fremes_ptr
	jmp	short dir_bytes
dir_free endp

; Count the entry at SI in this directory and in all
dir_count proc near
	mov	ax,[si].dir_size_l
	mov	dx,[si].dir_size_h
	mov	di,offset trangroup:dir_tally
	call	dc_add
	mov	di,offset trangroup:dir_total
dc_add:
	inc	word ptr [di]
	add	[di+2],ax
	adc	[di+4],dx
	adc	word ptr [di+6],0
	test	[si].dir_attr,attr_directory
	jz	dc_done
	inc	word ptr [di+8]
dc_done:
	ret
dir_count endp

; "%1 file(s) %2 bytes" of dir_tally or dir_total at SI
dir_sum proc near
	mov	ax,[si]
	cmp	byte ptr [dos_ver+1],7
	jb	ds_files
	mov	cx,1				; files alone, a column further
	call	dir_blanks
	sub	ax,[si+8]
ds_files:
	mov	dir_num,ax
	mov	dx,offset trangroup:Dirmes_ptr
	call	std_printf
	mov	ax,[si+2]
	mov	dx,[si+4]
	mov	cx,[si+6]
	mov	bx,offset trangroup:Bytmes_ptr
						; fall into dir_bytes
dir_sum endp

; End a line with CX:DX:AX, as dir_number, and the message BX
dir_bytes proc near
	call	dir_number
	mov	dx,bx
	call	std_printf
						; fall into dir_crlf
dir_bytes endp

; End a DIR line and count it; with /P, pause when the screen is full
dir_crlf proc near
	invoke	crlf2
	dec	byte ptr [fullscr]
	jnz	dc_ret
	test	byte ptr [bits],SwitchP
	jz	dc_ret
	invoke	Pause
	mov	dx,offset trangroup:dircont_ptr
	call	std_printf
	mov	ax,linperpag
	dec	ax				; the "(continuing" line
	mov	[fullscr],ax
dc_ret:
	ret
dir_crlf endp

; "Directory of <tlfn_path>" and a blank line
dir_head proc near
	mov	dx,offset trangroup:Dirhead_ptr
	call	std_printf
	call	dir_crlf
	jmp	short dir_crlf
dir_head endp

; The volume label and serial number, two lines of the first screen
dir_volume proc near
	invoke	okvolarg
	sub	[fullscr],2
	ret
dir_volume endp

; Print CX blanks
dir_blanks proc near
	push	ax
	mov	al,blank
db_blank:
	invoke	print_char
	loop	db_blank
	pop	ax
	ret
dir_blanks endp

; Print CX:DX:AX, right-aligned in dir_width columns, with dir_sep, if there
; is one, between groups of three digits; keeps BX and SI
dir_number proc near
	push	bx
	push	si
	push	bp
	mov	si,ax
	mov	bp,dx
	mov	bx,10
	mov	di,offset trangroup:charbuf+24	; built from its end
	mov	byte ptr [di],0
dnu_digit:
	mov	al,[dir_sep]
	or	al,al
	jz	dnu_div
	mov	dx,offset trangroup:charbuf+24
	sub	dx,di
	and	dl,3
	cmp	dl,3				; three digits since the last one?
	jne	dnu_div
	dec	di
	mov	[di],al
dnu_div:
	xor	dx,dx
	mov	ax,cx
	div	bx
	mov	cx,ax
	mov	ax,bp
	div	bx
	mov	bp,ax
	mov	ax,si
	div	bx
	mov	si,ax
	add	dl,'0'
	dec	di
	mov	[di],dl
	or	ax,bp
	or	ax,cx
	jnz	dnu_digit
	mov	ax,offset trangroup:charbuf+24
	sub	ax,[dir_width]
dnu_pad:
	cmp	di,ax
	jbe	dnu_print
	dec	di
	mov	byte ptr [di],blank
	jmp	short dnu_pad
dnu_print:
	pop	bp
	pop	si
	pop	bx
	mov	dx,di
	jmp	print_string
dir_number endp

;
; Print the entry at SI as a DIR line without its end: name, size or <DIR>,
; and date and time unless the date is 0 (a 1.x diskette)
;
dir_line proc near
	push	si
	call	shoname
	pop	si
	test	[si].dir_attr,attr_directory
	jz	fileent
	mov	ax,[dir_width]
	sub	ax,6				; " <DIR>"
	cmp	byte ptr [dos_ver+1],7
	jb	dl_dir
	mov	cx,2
	sub	ax,cx
	call	dir_blanks
dl_dir:
	push	ax
	mov	dx,offset trangroup:Dmes_ptr
	call	std_printf
	pop	cx
	call	dir_blanks
	jmp	short nofsiz

fileent:
	mov	ax,[si].dir_size_l
	mov	dx,[si].dir_size_h
	xor	cx,cx
	call	dir_number

nofsiz:
	cmp	byte ptr [dos_ver+1],7
	jb	dl_date
	mov	cx,1
	call	dir_blanks
dl_date:
	mov	ax,[si].dir_date		; Get date
	or	ax,ax
	jz	dl_ret				; Skip if no date
	mov	bx,ax
	and	ax,1FH				; get day
	mov	dl,al
	mov	ax,bx
	mov	cl,5
	shr	ax,cl				; Align month
	and	al,0FH				; Get month
	mov	dh,al
	mov	cl,bh
	shr	cl,1				; Align year
	xor	ch,ch
	add	cx,80				; Relative 1980
	cmp	cl,100
	jb	millenium
	sub	cl,100

millenium:
	xchg	dh,dl				;AN000; switch month & day
	mov	DirDat_yr,cx			;AC000; put year into message control block
	mov	DirDat_mo_day,dx		;AC000; put month and day into message control block
	mov	cx,[si].dir_time		; Get time
	jcxz	prbuf				; Time field present?
	shr	cx,1
	shr	cx,1
	shr	cx,1
	shr	cl,1
	shr	cl,1				; Hours in CH, minutes in CL
	xchg	ch,cl				;AN000; switch hours & minutes
	mov	DirTim_hr_min,cx		;AC000; put hours and minutes into message subst block

prbuf:
	mov	dx,offset trangroup:DirDatTim_ptr
	call	std_printf
dl_ret:
	ret
dir_line endp

; /P: lines per page from the display, less two
dir_pause_init proc near
	or	bits,switchp
	mov	linperpag,linesperpage		;AC000; Set default for lines per page
	mov	ax,(IOCTL SHL 8) + generic_ioctl_handle ;AN000; get lines per page on display
	mov	bx,stdout			;AN000; lines for stdout
	mov	ch,ioc_sc			;AN000; type is display
	mov	cl,get_generic			;AN000; get information
	mov	dx,offset trangroup:display_ioctl ;AN000;
	int	int_command			;AN000;
	dec	linperpag			;AN000; lines per actual page should
	dec	linperpag			;AN000;     two less than the max
	mov	ax,linperpag			;AN000; get number of lines into
	mov	[fullscr],ax			;AC000;    screen line counter
	ret
dir_pause_init endp


; Print the entry at SI for /W: NAME.EXT, or [NAME.EXT] for a directory,
; five to a row with a tab between them
dir_wide proc near
	cmp	[lincnt],0
	je	dw_name
	mov	dx,offset trangroup:tab_ptr
	call	std_printf
dw_name:
	mov	di,offset trangroup:charbuf
	mov	dl,[si].dir_attr
	mov	bx,offset trangroup:charbuf+12	; BX = end of the padded name
	test	dl,attr_directory
	jz	dw_base
	mov	al,'['
	stosb
	inc	bx
	inc	bx
dw_base:
	call	dir_8_3
	test	dl,attr_directory
	jz	dw_pad
	mov	al,']'
	stosb
dw_pad:
	mov	cx,bx
	sub	cx,di
	mov	al,blank
	rep	stosb
	call	print_charbuf
	inc	[lincnt]
	cmp	[lincnt],wideperlin
	je	dir_wide_end
	ret
dir_wide endp

; Copy the 11-byte name at SI to DI as NAME.EXT
dir_8_3 proc near
	mov	cx,8
	call	dn_field
	cmp	byte ptr [si],blank
	je	dn_ret
	mov	al,'.'
	stosb
	mov	cl,3
; Copy CX characters without the blanks at their end
dn_field:
	rep	movsb
dn_trim:
	cmp	byte ptr [di-1],blank
	jne	dn_ret
	dec	di
	jmp	short dn_trim
dn_ret:
	ret
dir_8_3 endp

; End a /W row that has begun
dir_wide_end proc near
	cmp	[lincnt],0
	je	dw_ret
	mov	[lincnt],0
	jmp	dir_crlf
dw_ret:
	ret
dir_wide_end endp

shoname:
	mov	di,offset trangroup:charbuf
	mov	cx,8
	rep	movsb
	mov	al,' '
	stosb
	mov	cx,3
	rep	movsb
						; fall into print_charbuf
; Print charbuf up to DI
print_charbuf:
	xor	ax,ax
	stosb
	mov	dx,offset trangroup:charbuf
; Print the ASCIIZ string DX
print_string:
	mov	string_ptr_2,dx
	mov	dx,offset trangroup:string_buf_ptr
	jmp	std_printf

	include ..\..\inc\u48math.inc

trancode    ends
	    end
