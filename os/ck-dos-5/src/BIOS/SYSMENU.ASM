	PAGE	,132
TITLE	CK-DOS startup keys and CONFIG.SYS blocks
%OUT ...SYSMENU

; The choice of what CONFIG.SYS does (MS-DOS 6): the startup keys F5 and F8,
; the [blocks] of the file and the menu that selects one of them.
;
; It works on the text as ORGANIZE left it: DS = SYSINITSEG, ES = CONFBOT,
; [Org_Count] bytes, one line feed for each line of the file.  A line begins
; with the letter of its command (COMTAB), a block with '[' and its name.

LF	equ	10
CR	equ	13
TAB	equ	9
BS	equ	8
ESCAPE	equ	27

BIOS_DATA	equ	40h
KEY_FLAGS	equ	17h
TICKS		equ	6Ch

F5_KEY		equ	3F00h			; as INT 16h returns them
F8_KEY		equ	4200h
KEY_UP		equ	48h
KEY_DOWN	equ	50h

START_WAIT	equ	37			; ticks to press a key: 2 seconds
MAX_ITEMS	equ	9
MAX_TEXT	equ	70
MAX_NAME	equ	127
MAX_SECONDS	equ	90
MENU_ROW	equ	4			; the first item

STD_CON_OUTPUT	equ	2

include sysmenu.inc

SYSINITSEG	SEGMENT PUBLIC BYTE 'SYSTEM_INIT'

ASSUME	CS:SYSINITSEG,DS:SYSINITSEG,ES:NOTHING,SS:NOTHING

	extrn	COUNT:word,CHRPTR:word,Org_Count:word,LineCount:word
	extrn	DoNotShowNum:byte,Multi_Pass_Id:byte
	extrn	STARTLINE:byte,BYPASSLINE:byte,STEPLINE:byte,AUTOLINE:byte
	extrn	PRESSKEY:byte,ASKLINE:byte,CRLFM:byte
	extrn	MENUNAME:byte,CHOICELINE:byte,TIMELINE:byte,KEYLINE:byte
	extrn	GETCHR:near,NEWLINE:near,PRINT:near,Delim:near,Error_Line:near
	extrn	Dos_620:near,Parse_Version_Cmd:near,PVC_Number:near
	extrn	Set_NumLock:near,Set_Config_Var:near,Default_Var:near

	public	Start_Config,End_Config,First_Line,Conf_Line,Name_Char
	public	Ask_Key,Step_Mode,Pass_Line,Default_Env

Step_Mode	db	STEP_OFF
Key_Seen	db	0			; nonzero: no countdown any more
Start_Switches	db	0			; SWITCHES= of the whole file:
START_NO_KEYS	equ	1			;  /N
START_NO_WAIT	equ	2			;  /F

Chosen		dw	0			; name in the chosen MENUITEM=, or 0
Walk_Mark	db	'0'
Nested		dw	0			; bytes of return positions, see First_Line

Menu_Default	dw	?			; MENUDEFAULT= parameters, or 0
Menu_Count	db	?
Menu_Items	dw	MAX_ITEMS dup (?)	; parameters of the items
Menu_Pick	db	?
Menu_Seconds	db	?			; to go, or NO_SECONDS
NO_SECONDS	equ	0FFh
Menu_Tick	dw	?
Menu_Attr	db	07h
Menu_Shown	db	0			; row of the choice, 0: no menu shown

Common_Name	db	'COMMON',0
Menu_Name	db	'MENU',0
Def_Path	db	'PATH='
Def_Dir 	db	'C:\DOS',0
Def_Prompt	db	'PROMPT=$P$G',0
Config_Name	db	'CONFIG='
Config_Value	db	MAX_NAME+1 dup (0)

;------------------------------------------------------------------------------
; Block names
;------------------------------------------------------------------------------

; Name_Char: AL in upper case; ZF=1 and AL=0 behind the end of a block name.
Name_Char	proc	near
	cmp	al, ']'
	je	NC_End
	cmp	al, ' '
	jbe	NC_End
	call	Delim
	jz	NC_End
	cmp	al, 'a'
	jb	NC_Upper
	cmp	al, 'z'
	ja	NC_Upper
	sub	al, 'a'-'A'
NC_Upper:
	or	al, al
	ret
NC_End:
	xor	al, al
	ret
Name_Char	endp

; Same_Name: ZF=1 if the names at DS:SI and ES:DI are the same.
Same_Name	proc	near
	push	si
	push	di
SN_Next:
	mov	al, es:[di]
	inc	di
	call	Name_Char
	mov	ah, al
	lodsb
	call	Name_Char
	cmp	al, ah
	jne	SN_Ret
	or	al, al
	jnz	SN_Next
SN_Ret:
	pop	di
	pop	si
	ret
Same_Name	endp

; Next_LF: DI -> behind the line that it points into.
Next_LF 	proc	near
	mov	cx, cs:[Org_Count]
	sub	cx, di
	mov	al, LF
	repne	scasb
	ret
Next_LF 	endp

; Find_Block: the first block with the name at DS:SI.  CF=0: SI -> its first
; line; CF=1: there is none.  Destroys AX, CX, DI.
Find_Block	proc	near
	mov	al, [si]
	call	Name_Char
	jz	FB_None
	xor	di, di
FB_Line:
	cmp	di, cs:[Org_Count]
	jae	FB_None
	cmp	byte ptr es:[di], '['
	jne	FB_Next
	inc	di
	call	Same_Name
	je	FB_Found
FB_Next:
	call	Next_LF
	jmp	FB_Line
FB_Found:
	call	Next_LF
	mov	si, di
	clc
	ret
FB_None:
	stc
	ret
Find_Block	endp

; Find_Named: Find_Block with the name at ES:SI.
Find_Named	proc	near
	push	ds
	push	es
	pop	ds
	call	Find_Block
	pop	ds
	ret
Find_Named	endp

;------------------------------------------------------------------------------
; The lines that run, in their order: those in front of the first block, those
; of the blocks [COMMON], and those of the blocks with the chosen name.
; INCLUDE= inserts the first block of its name; each of these lines does it
; once only, so blocks that include each other end.  The positions to return to
; lie behind the text, where ORGANIZE left more than their two bytes for each
; word INCLUDE that it took out.
;------------------------------------------------------------------------------

; Goto_Line: the line at ES:SI is the next one.
Goto_Line	proc	near
	mov	[CHRPTR], si
	mov	ax, [Org_Count]
	sub	ax, si
	mov	[COUNT], ax
	mov	cx, si
	xor	si, si
	xor	dx, dx
	jcxz	GL_Ret
GL_Count:
	cmp	byte ptr es:[si], LF
	jne	GL_Next
	inc	dx
GL_Next:
	inc	si
	loop	GL_Count
GL_Ret:
	mov	[LineCount], dx
	ret
Goto_Line	endp

; Pass_Line: skips the rest of a line whose last character read is AL.
; Out as GETCHR: AL = first character of the next line, or CF=1.
Pass_Line	proc	near
	cmp	al, LF
	je	PL_Next
	jmp	NEWLINE
PL_Next:
	jmp	GETCHR
Pass_Line	endp

; First_Line: starts again.  Conf_Line: in: the next line, as GETCHR returns
; it.  Out of both: AL = first character of the next line that runs,
; [LineCount] = its number, or CF=1 at the end.  Destroys all but DS, ES.
First_Line	proc	near
	inc	[Walk_Mark]
	mov	[Nested], 0
	xor	si, si
CL_Goto:
	call	Goto_Line
	call	GETCHR
Conf_Line:
	jc	CL_Return
	inc	[LineCount]
	cmp	al, 'J'
	je	CL_Include
	cmp	al, '['
	je	CL_Block
	cmp	al, '?' 			; INCLUDE?= does not ask
	jne	CL_Found
	mov	si, [CHRPTR]
	cmp	byte ptr es:[si], 'J'
	jne	CL_Found
	call	GETCHR
	jmp	short CL_Include
CL_Found:
	clc
	ret

CL_Block:
	cmp	[Nested], 0
	jne	CL_Return			; the end of an included block
	mov	di, [CHRPTR]
	mov	si, offset Common_Name
	call	Same_Name
	je	CL_Pass
	mov	si, [Chosen]
	or	si, si
	jz	CL_Skip
	push	ds
	push	es
	pop	ds
	call	Same_Name
	pop	ds
	je	CL_Pass
CL_Skip:					; not this block
	mov	al, '['
CL_Skip_Line:
	call	Pass_Line
	jc	CL_Return
	cmp	al, '['
	je	Conf_Line
	inc	[LineCount]
	jmp	CL_Skip_Line
CL_Pass:
	mov	al, '['
	call	Pass_Line
	jmp	Conf_Line

CL_Return:					; back behind INCLUDE=
	sub	[Nested], 2
	jc	CL_End
	mov	bx, [Org_Count]
	add	bx, [Nested]
	mov	si, es:[bx]
	jmp	CL_Goto

CL_End:
	stc
	ret

CL_Include:
	mov	di, [CHRPTR]
	mov	al, [Walk_Mark]
	xchg	al, es:[di]			; ORGANIZE left room for this
	cmp	al, [Walk_Mark]
	je	CL_Pass 			; it had its turn
	inc	di
	mov	al, es:[di]
	call	Name_Char
	jz	CL_Bad
	mov	si, offset Menu_Name
	call	Same_Name
	je	CL_Bad
	mov	si, offset Common_Name
	call	Same_Name
	je	CL_Pass
	mov	si, di
	call	Find_Named
	jc	CL_Bad
	push	si
	call	NEWLINE
	mov	ax, [CHRPTR]
	cmc
	sbb	ax, 0				; the line behind INCLUDE=
	pop	si
	mov	bx, [Org_Count]
	add	bx, [Nested]
	mov	es:[bx], ax
	add	[Nested], 2
	jmp	CL_Goto
CL_Bad:
	cmp	[Multi_Pass_Id], 1		; say it once
	jne	CL_Pass
	call	Error_Line
	jmp	CL_Pass
First_Line	endp

;------------------------------------------------------------------------------
; Start_Config: VERSION= and SWITCHES=, which decide what follows, the startup
; keys and the menu.  Without a CONFIG.SYS [Org_Count] is 0.  The wait for a
; key and its line on the screen belong to MS-DOS 6.20 and up; before that a
; key counts that was pressed already.
;------------------------------------------------------------------------------
Start_Config	proc	near
	call	First_Line			; VERSION= in lines that run anyway
SC_Version:
	jc	SC_Switches
	cmp	al, 'V'
	jne	SC_Next
	mov	si, [CHRPTR]
	mov	byte ptr es:[si-1], 0FFh	; done
	call	Parse_Version_Cmd
SC_Next:
	call	Pass_Line
	call	Conf_Line
	jmp	SC_Version

SC_Switches:					; SWITCHES= in any line
	xor	di, di
SC_Line:
	cmp	di, [Org_Count]
	jae	SC_Start
	cmp	byte ptr es:[di], '1'
	jne	SC_Next_Line
SC_Char:
	inc	di
	mov	ax, es:[di]
	cmp	al, LF
	je	SC_Next_Line
	cmp	ax, '/'+256*'N'
	jne	SC_Not_N
	or	[Start_Switches], START_NO_KEYS
SC_Not_N:
	cmp	ax, '/'+256*'F'
	jne	SC_Char
	or	[Start_Switches], START_NO_WAIT
	jmp	SC_Char
SC_Next_Line:
	call	Next_LF
	jmp	SC_Line

SC_Start:
	call	Dos_620
	jc	SC_Keys
	mov	dx, offset STARTLINE
	call	PRINT
	cmp	[Start_Switches], 0
	jne	SC_Keys
	call	Get_Tick
	mov	bx, ax
SC_Wait:
	call	Startup_Key
	jnz	SC_Keys
	hlt
	call	Get_Tick
	sub	ax, bx
	cmp	ax, START_WAIT
	jb	SC_Wait
SC_Keys:
	test	[Start_Switches], START_NO_KEYS
	jnz	SC_Menu
	call	Startup_Key
	jz	SC_Menu
	or	ax, ax				; Shift
	jz	Bypass
	cmp	ax, F5_KEY
	je	SC_F5
	cmp	ax, F8_KEY
	jne	SC_Menu
	call	Get_Key
	mov	[Step_Mode], STEP_ASK
	mov	dx, offset STEPLINE
	call	PRINT
SC_Menu:
	mov	si, offset Menu_Name
	call	Find_Block
	jnc	Config_Menu
	ret
SC_F5:
	call	Get_Key
	mov	dx, offset BYPASSLINE
	call	PRINT
Bypass:						; neither CONFIG.SYS nor AUTOEXEC.BAT
	mov	[Step_Mode], STEP_NO
	mov	[Org_Count], 0
	ret
Start_Config	endp

; Startup_Key: ZF=1: no key.  Else AX = the key, which stays in the buffer, or
; 0 for a Shift key that is down.
Startup_Key	proc	near
	push	ds
	mov	ax, BIOS_DATA
	mov	ds, ax
	test	byte ptr ds:[KEY_FLAGS], 3
	pop	ds
	mov	ax, 0
	jnz	SK_Ret
	mov	ah, 1
	int	16h
SK_Ret: ret
Startup_Key	endp

Get_Key proc	near
	mov	[Key_Seen], 1
	xor	ah, ah
	int	16h
	ret
Get_Key endp

Get_Tick	proc	near
	push	ds
	mov	ax, BIOS_DATA
	mov	ds, ax
	mov	ax, ds:[TICKS]
	pop	ds
	ret
Get_Tick	endp

;------------------------------------------------------------------------------
; Config_Menu: SI = the first line of [MENU] or of a submenu.  Leaves the
; chosen item in [Chosen] and in the variable CONFIG.
;------------------------------------------------------------------------------
Config_Menu	proc	near
	push	si				; errors go below the last menu
	call	Leave_Menu
	pop	si
	mov	[Menu_Default], 0
	mov	[Menu_Count], 0
	call	Goto_Line
	call	GETCHR
CM_Line:
	jc	CM_End
	cmp	al, '['
	jne	CM_Count
CM_End: jmp	CM_Loaded
CM_Count:
	inc	[LineCount]
	cmp	al, '?' 			; MENUITEM?= does not ask
	jne	CM_Command
	call	GETCHR
CM_Command:
	mov	si, [CHRPTR]
	cmp	al, 'G' 			; MENUITEM=
	je	CM_Item
	cmp	al, 'H' 			; SUBMENU=
	je	CM_Item
	cmp	al, 'R' 			; MENUDEFAULT=
	je	CM_Default
	cmp	al, 'T' 			; MENUCOLOR=
	je	CM_Color
	cmp	al, 'N'
	je	CM_NumLock
	cmp	al, LF
	je	CM_Next
	cmp	al, '0' 			; REM
	je	CM_Next
CM_Bad:
	call	Error_Line
	mov	dx, offset PRESSKEY
	call	PRINT
	xor	ah, ah
	int	16h
	mov	dx, offset CRLFM
	call	PRINT
	xor	al, al
CM_Next:
	call	Pass_Line
	jmp	CM_Line

CM_Item:
	push	ax
	push	si
	call	Find_Named
	pop	si
	pop	ax
	jc	CM_Bad				; there is no such block
	mov	bl, [Menu_Count]
	cmp	bl, MAX_ITEMS
	je	CM_Next
	inc	[Menu_Count]
	xor	bh, bh
	shl	bx, 1
	mov	Menu_Items[bx], si
	jmp	CM_Next
CM_Default:
	mov	[Menu_Default], si
	jmp	CM_Next
CM_NumLock:
	call	Set_NumLock
	jmp	CM_Next
CM_Color:
	call	PVC_Number			; foreground
	or	dl, dl
	jz	CM_Next
	mov	bl, cl
	and	bl, 0Fh
	call	Behind_Name			; background, or 0
	call	PVC_Number
	mov	al, cl
	mov	cl, 4
	shl	al, cl
	or	al, bl
	call	Visible
	mov	[Menu_Attr], al
	xor	al, al
	jmp	CM_Next

CM_Loaded:
	mov	si, offset Common_Name
	cmp	[Menu_Count], 0
	jne	CM_Find_Default
	jmp	CM_Set				; nothing to choose
CM_Find_Default:
	mov	[Menu_Pick], 0
	mov	[Menu_Seconds], NO_SECONDS
	mov	si, [Menu_Default]
	or	si, si
	jz	CM_Show
	mov	bl, [Menu_Count]
	xor	bh, bh
	push	ds
	push	es
	pop	ds
CM_Compare:					; the first item of that name
	dec	bx
	shl	bx, 1
	mov	di, cs:Menu_Items[bx]
	shr	bx, 1
	call	Same_Name
	jne	CM_Other
	mov	cs:[Menu_Pick], bl
CM_Other:
	or	bx, bx
	jnz	CM_Compare
	pop	ds
	cmp	[Key_Seen], 0
	jne	CM_Show
	call	Behind_Name
	jc	CM_Show
	call	PVC_Number
	cmp	dl, 2
	ja	CM_Max
	cmp	cl, MAX_SECONDS
	jbe	CM_Seconds
CM_Max: mov	cl, MAX_SECONDS
CM_Seconds:
	mov	[Menu_Seconds], cl
	or	cl, cl
	jz	CM_Choose
CM_Show:
	mov	ax, 0600h			; clear the screen
	xor	cx, cx
	mov	dx, 184Fh
	mov	bh, [Menu_Attr]
	int	10h
CM_Again:
	call	Show_Menu
	call	Get_Tick
	mov	[Menu_Tick], ax

CM_Wait:
	mov	ah, 1
	int	16h
	jnz	CM_Key
	hlt
	cmp	[Menu_Seconds], NO_SECONDS
	je	CM_Wait
	call	Get_Tick
	sub	ax, [Menu_Tick]
	cmp	ax, 18
	jb	CM_Wait
	add	[Menu_Tick], ax
	dec	[Menu_Seconds]
	call	Show_Seconds
	cmp	[Menu_Seconds], 0
	jne	CM_Wait
CM_Choose:
	mov	bl, [Menu_Pick]
	xor	bh, bh
	shl	bx, 1
	mov	si, Menu_Items[bx]
	cmp	byte ptr es:[si-1], 'H'
	je	CM_Submenu
	mov	[Chosen], si
CM_Set:
	call	Leave_Menu
	jmp	Set_Config

CM_Submenu:
	call	Find_Named
	jmp	Config_Menu

CM_Back:					; to the first menu
	mov	si, offset Menu_Name
	call	Find_Block
	jmp	Config_Menu

CM_Key:
	call	Get_Key
	mov	[Menu_Seconds], NO_SECONDS
	cmp	al, CR
	je	CM_Choose
	cmp	al, BS
	je	CM_Back
	mov	bl, [Menu_Pick]
	or	al, al
	jz	CM_Function
	cmp	al, 0E0h
	je	CM_Function
	sub	al, '1'
	cmp	al, [Menu_Count]
	jae	CM_Redraw
	mov	bl, al
CM_Redraw:
	mov	[Menu_Pick], bl
	jmp	CM_Again
CM_Function:
	cmp	ah, KEY_UP
	jne	CM_Down
	sub	bl, 1
	jnc	CM_Redraw
CM_Same:
	jmp	CM_Again
CM_Down:
	cmp	ah, KEY_DOWN
	jne	CM_F8
	inc	bx
	cmp	bl, [Menu_Count]
	jb	CM_Redraw
	jmp	CM_Again
CM_F8:
	test	[Start_Switches], START_NO_KEYS
	jnz	CM_Same
	cmp	ah, F8_KEY/256
	jne	CM_F5
	xor	[Step_Mode], STEP_ASK
	jmp	CM_Again
CM_F5:
	cmp	ah, F5_KEY/256
	jne	CM_Same
	call	Leave_Menu
	jmp	Bypass
Config_Menu	endp

; Set_Config: CONFIG= the name at ES:SI if one is chosen, or else at DS:SI.
Set_Config	proc	near
	push	ds
	push	es
	cmp	[Chosen], 0
	je	ST_Name
	push	es
	pop	ds
ST_Name:
	push	cs
	pop	es
	mov	di, offset Config_Value
	mov	cx, MAX_NAME
ST_Copy:
	lodsb
	mov	ah, al
	call	Name_Char
	jz	ST_End
	mov	al, ah
	stosb
	loop	ST_Copy
	xor	al, al
ST_End: stosb
	push	cs
	pop	ds
	mov	si, offset Config_Name
	call	Set_Config_Var
	pop	es
	pop	ds
	ret
Set_Config	endp

; Behind_Name: ES:SI -> behind the name there and the delimiters after it.
; CF=1 if nothing follows.
Behind_Name	proc	near
	mov	al, es:[si]
	inc	si
	call	Name_Char
	jnz	Behind_Name
	dec	si
BN_Delim:
	mov	al, es:[si]
	cmp	al, TAB
	je	BN_Next
	cmp	al, ' '
	jb	BN_Ret
	call	Delim
	clc
	jnz	BN_Ret
BN_Next:
	inc	si
	jmp	BN_Delim
BN_Ret: ret
Behind_Name	endp

; Visible: other than its background, the foreground of attribute AL.
Visible proc	near
	mov	ah, al
	mov	cl, 4
	shr	ah, cl
	xor	ah, al
	test	ah, 0Fh
	jnz	VI_Ret
	xor	al, 8
VI_Ret: ret
Visible endp

;------------------------------------------------------------------------------
; The menu on the screen, by the BIOS: DH, DL = row, column; BL = attribute
;------------------------------------------------------------------------------
Put_Char	proc	near			; AL, and DL to the next column
	push	ax
	push	bx
	push	cx
	mov	bh, 0
	mov	cx, 1
	push	ax
	mov	ah, 2
	int	10h
	pop	ax
	mov	ah, 9
	int	10h
	inc	dx
	pop	cx
	pop	bx
	pop	ax
	ret
Put_Char	endp

Put_Text	proc	near			; DS:SI up to '$'
	lodsb
	cmp	al, '$'
	je	PT_Ret
	call	Put_Char
	jmp	Put_Text
PT_Ret: ret
Put_Text	endp

Put_2_Digits	proc	near			; AL
	aam
	or	ax, 3030h
	xchg	al, ah
	call	Put_Char
	mov	al, ah
	jmp	Put_Char
Put_2_Digits	endp

Put_Spaces	proc	near			; CX of them, at the start of DX
	mov	bh, 0
	mov	ah, 2
	int	10h
	mov	ax, 0920h
	int	10h
	ret
Put_Spaces	endp

Show_Menu	proc	near
	mov	bl, [Menu_Attr]
	mov	dx, 0101h
	mov	si, offset MENUNAME		; CK-DOS
	call	Put_Text
	push	bx
	mov	ah, 30h
	int	21h
	pop	bx
	push	ax
	add	al, '0'
	call	Put_Char
	mov	al, '.'
	call	Put_Char
	pop	ax
	mov	al, ah
	call	Put_2_Digits
	call	Put_Text			; Startup Menu
	mov	cl, dl
	mov	dx, 0201h
SM_Line:
	mov	al, 0CDh
	call	Put_Char
	cmp	dl, cl
	jb	SM_Line

	mov	dh, MENU_ROW
	xor	cx, cx
SM_Item:
	mov	dl, 5
	mov	al, [Menu_Attr]
	cmp	cl, [Menu_Pick]
	jne	SM_Color
	push	cx
	or	al, 70h
	call	Visible
	pop	cx
SM_Color:
	mov	bl, al
	mov	al, cl
	add	al, '1'
	call	Put_Char
	mov	al, '.'
	call	Put_Char
	mov	al, ' '
	call	Put_Char
	mov	di, cx
	shl	di, 1
	mov	si, Menu_Items[di]
	push	si
	call	Behind_Name
	pop	di
	jnc	SM_Text
	mov	si, di				; no text: the name
SM_Text:
	mov	al, es:[si]
	inc	si
	cmp	al, CR
	je	SM_Next
	cmp	al, LF
	je	SM_Next
	cmp	al, TAB
	jne	SM_Char
	mov	al, ' '
SM_Char:
	call	Put_Char
	cmp	dl, 8+MAX_TEXT
	jb	SM_Text
SM_Next:
	inc	dh
	inc	cx
	cmp	cl, [Menu_Count]
	jb	SM_Item

	inc	dh
	mov	[Menu_Shown], dh
	mov	dl, 2
	mov	bl, [Menu_Attr]
	mov	si, offset CHOICELINE
	call	Put_Text
	mov	al, [Menu_Pick]
	add	al, '1'
	call	Put_Char
	test	[Start_Switches], START_NO_KEYS
	jnz	SM_Ret
	mov	dx, 1800h
	mov	si, offset KEYLINE
	call	Put_Text
	mov	al, 'N'
	cmp	[Step_Mode], STEP_ASK
	jne	SM_Step
	mov	al, 'Y'
SM_Step:
	call	Put_Char
	mov	al, ']'
	call	Put_Char
SM_Ret: 					; goes on in Show_Seconds
Show_Menu	endp

; Show_Seconds: the time that is left, or blanks, and the cursor behind the
; choice.  In: [Menu_Shown] = row, [Menu_Seconds], [Menu_Attr].
Show_Seconds	proc	near
	mov	bl, [Menu_Attr]
	mov	dh, [Menu_Shown]
	mov	dl, 26
	cmp	[Menu_Seconds], NO_SECONDS
	je	SS_None
	mov	si, offset TIMELINE
	call	Put_Text
	mov	al, [Menu_Seconds]
	call	Put_2_Digits
	jmp	short SS_Cursor
SS_None:
	mov	cx, 18
	call	Put_Spaces
SS_Cursor:
	mov	dl, 18				; on the number of the choice
Show_Seconds	endp				; goes on in Set_Cursor

; Set_Cursor: in: DH, DL = row, column.  Destroys AH, BH.
Set_Cursor	proc	near
	mov	bh, 0
	mov	ah, 2
	int	10h
	ret
Set_Cursor	endp

; Leave_Menu: the lines of CONFIG.SYS go on below the menu.
Leave_Menu	proc	near
	mov	dh, [Menu_Shown]
	or	dh, dh
	jz	LM_Ret
	push	dx
	mov	dx, 1800h
	mov	bl, [Menu_Attr]
	mov	cx, 80
	call	Put_Spaces
	pop	dx
	add	dh, 2
	mov	dl, 0
	call	Set_Cursor
LM_Ret: ret
Leave_Menu	endp

;------------------------------------------------------------------------------
; Questions
;------------------------------------------------------------------------------

; Ask_Key: asks " [Y,N]?".  CF=1: no.  F5 and Esc also answer all that follow.
; Destroys AX, DX.
Ask_Key proc	near
	mov	dx, offset ASKLINE
	call	PRINT
AK_Key:
	xor	ah, ah
	int	16h
	cmp	ax, F5_KEY
	je	AK_None
	cmp	al, ESCAPE
	je	AK_All
	and	al, 0DFh
	cmp	al, 'N'
	je	AK_Echo
	cmp	al, 'Y'
	jne	AK_Key
AK_Echo:
	push	ax
	mov	dl, al
	mov	ah, STD_CON_OUTPUT
	int	21h
	mov	dx, offset CRLFM
	call	PRINT
	pop	ax
	cmp	al, 'Y' 			; 'N' is below
	ret
AK_None:
	mov	[Step_Mode], STEP_NO
	mov	al, 'N'
	jmp	AK_Echo
AK_All:
	cmp	[DoNotShowNum], 1		; not for the last question
	je	AK_Key
	mov	[Step_Mode], STEP_YES
	mov	al, 'Y'
	jmp	AK_Echo
Ask_Key endp

; End_Config: behind the last line of CONFIG.SYS.  Asks for AUTOEXEC.BAT.  Out:
; AL = 'Y' or 'D', the switch that COMMAND.COM needs to step through
; AUTOEXEC.BAT or to ignore it, or 0.
End_Config	proc	near
	cmp	[Step_Mode], STEP_ASK
	jne	EC_Switch
	mov	dx, offset AUTOLINE
	call	PRINT
	call	Ask_Key
	mov	al, 'Y'
	jnc	EC_Ret
	mov	[Step_Mode], STEP_NO
EC_Switch:
	xor	al, al
	cmp	[Step_Mode], STEP_NO
	jne	EC_Ret
	call	Default_Env			; AUTOEXEC.BAT does not set it
	mov	al, 'D'
EC_Ret: ret
End_Config	endp

; Default_Env: completes the environment with PATH and PROMPT as MS-DOS 6 does.
Default_Env	proc	near
	push	ds
	push	es
	push	cs
	pop	ds
	push	cs
	pop	es
	mov	dx, offset Def_Dir		; does the directory exist?
	mov	ax, 4300h
	int	21h
	jc	DE_No_Dir
	test	cl, 10h
	jnz	DE_Path
DE_No_Dir:
	mov	[Def_Dir], 0
DE_Path:
	mov	si, offset Def_Path
	call	Default_Var
	mov	si, offset Def_Prompt
	call	Default_Var
	pop	es
	pop	ds
	ret
Default_Env	endp

SYSINITSEG	ENDS
	END
