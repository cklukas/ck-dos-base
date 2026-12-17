	TITLE MSCLOCK - DOS 3.3
;----------------------------------------------------------------
;								:
;		    CLOCK DEVICE DRIVER 			:
;								:
;								:
;   This file contains the Clock Device Driver. 		:
;								:
;   The routines in this files are:				:
;								:
;	routine 		function			:
;	------- 		--------			:
;	TIM$WRIT		Set the current time		:
;	TIM$READ		Read the current time		:
;	Time_To_Ticks		Convert time to corresponding	:
;				  number of clock ticks 	:
;								:
; The clock ticks at the rate of:				:
;								:
;	1193180/65536 ticks/second (about 18.2 ticks per second):
; See each routine for information on the use.			:
;								:
;----------------------------------------------------------------


	itest=0
	INCLUDE MSGROUP.INC	;DEFINE CODE SEGMENT
	INCLUDE MSMACRO.INC

;
; DAYCNT is the number of days since 1-1-80.
; Each time the clock is read it is necessary to check if another day has
; passed.  The ROM only returns the day rollover once so if it is missed
; the time will be off by a day.
;
	EXTRN DAYCNT:WORD	;MSDATA

;;Rev 3.30 Modification ------------------------------------------------
; variables for real time clock setting
	public	HaveCMOSClock
HaveCMOSClock	db	0	;set by MSINIT.
	public	base_century
base_century	db	19
	public	base_year
base_year	db	80
	public	month_tab
month_tab	db	31,28,31,30,31,30,31,31,30,31,30,31

;;End of Modification ------------------------------------------------

Bios_Data	ENDS

Bios_Code	SEGMENT
	ASSUME	CS:Bios_Code
	EXTRN EXIT:NEAR

;--------------------------------------------------------------------
;
; Settime sets the current time
;
; On entry ES:[DI] has the current time:
;
;	number of days since 1-1-80	(WORD)
;	minutes (0-59)			(BYTE)
;	hours (0-23)			(BYTE)
;	hundredths of seconds (0-99)	(BYTE)
;	seconds (0-59)			(BYTE)
;
; Each number has been checked for the correct range.
;
	PUBLIC TIM$WRIT
TIM$WRIT PROC	NEAR
	ASSUME	DS:Bios_Data
	mov	AX,WORD PTR ES:[DI]
	push	AX		;DAYCNT. We need to set this at the very
				;  end to avoid tick windows.
;;Rev 3.30 Modification
	cmp	HaveCMOSClock, 0
	je	No_CMOS_1
	mov	al,es:[di+3]		;get binary hours
	call	Bin_to_bcd		;convert to BCD
	mov	ch,al			;CH = BCD hours
	mov	al,es:[di+2]		;get binary minutes
	call	Bin_to_bcd		;convert to BCD
	mov	cl,al			;CL = BCD minutes
	mov	al,es:[di+5]		;get binary seconds
	call	Bin_to_bcd		;convert to BCD
	mov	dh,al			;DH = BCD seconds
	mov	dl,0			;DL = 0 (ST) or 1 (DST)
	cli				;turn off timer
	mov	ah,03h			;set RTC time
	int	1Ah			;call rom bios clock routine
	sti

;;End of Modification
No_CMOS_1:
	mov	CX,WORD PTR ES:[DI+2]
	mov	DX,WORD PTR ES:[DI+4]
;;Rev 3.30 Modification
	call	time_to_ticks	; convert time to ticks
				;CX:DX now has time in ticks
	cli			; Turn off timer
	mov	AH, 1		; command is set time in clock
	int	1Ah		; call rom-bios clock routines
	pop	[DAYCNT]
	sti
;CMOS clock -------------------------------------
	cmp	HaveCMOSClock, 0
	je	No_CMOS_2
	call	Daycnt_to_day	; convert to BCD format
	cli			; Turn off timer
	mov	AH,05h		; set RTC date
	int	1Ah		; call rom-bios clock routines
	sti
;------------------------------------------------

No_CMOS_2:
	jmp	EXIT
TIM$WRIT ENDP
;;End of Modification



;
; convert time to ticks
; input : time in CX and DX
; ticks returned in CX:DX
;
public time_to_ticks
TIME_TO_TICKS PROC NEAR

		; first convert from Hour,min,sec,hund. to
		; total number of 100th of seconds
	mov	AL,60
	mul	CH		;Hours to minutes
	mov	CH,0
	add	AX,CX		;Total minutes
	mov	CX,6000 	;60*100
	mov	BX,DX		;Get out of the way of the multiply
	mul	CX		;Convert to 1/100 sec
	mov	CX,AX
	mov	AL,100
	mul	BH		;Convert seconds to 1/100 sec
	add	CX,AX		;Combine seconds with hours and min.
	adc	DX,0		;Ripple carry
	mov	BH,0
	add	CX,BX		;Combine 1/100 sec
	adc	DX,0

;;Rev 3.30 Modification
;DX:CX IS TIME IN 1/100 SEC
	XCHG	AX,DX
	XCHG	AX,CX		;NOW TIME IS IN CX:AX
	MOV	BX,59659
	MUL	BX		;MULTIPLY LOW HALF
	XCHG	DX,CX
	XCHG	AX,DX		;CX->AX, AX->DX, DX->CX
	MUL	BX		;MULTIPLY HIGH HALF
	ADD	AX,CX		;COMBINE OVERLAPPING PRODUCTS
	ADC	DX,0
	XCHG	AX,DX		;AX:DX=TIME*59659
	MOV	BX,5
	DIV	BL		;DIVIDE HIGH HALF BY 5
	MOV	CL,AL
	MOV	CH,0
	MOV	AL,AH		;REMAINDER OF DIVIDE-BY-5
	CBW
	XCHG	AX,DX		;USE IT TO EXTEND LOW HALF
	DIV	BX		;DIVDE LOW HALF BY 5
	MOV	DX,AX
			; CX:DX is now number of ticks in time
	ret
TIME_TO_TICKS ENDP
;;End of Modification


;
; Gettime reads date and time
; and returns the following information:
;
;	ES:[DI]  =count of days since 1-1-80
;	ES:[DI+2]=hours
;	ES:[DI+3]=minutes
;	ES:[DI+4]=seconds
;	ES:[DI+5]=hundredths of seconds
;
	PUBLIC TIM$READ
TIM$READ PROC	NEAR
				; read the clock
	xor	AH, AH		; set command to read clock
	int	1Ah		; call rom-bios to get time

	or	al,al		; check for a new day
	jz	noroll1 	; if al=0 then don't reset day count
	INC	[DAYCNT]	; CATCH ROLLOVE
noroll1:
	MOV	SI,[DAYCNT]

;
; we now need to convert the time in tick to the time in 100th of
; seconds.  The relation between tick and seconds is:
;
;		 65536 seconds
;	       ----------------
;		1,193,180 tick
;
; To get to 100th of second we need to multiply by 100. The equation is:
;
;	Ticks from clock  * 65536 * 100
;      ---------------------------------  = time in 100th of seconds
;		1,193,180
;
; Fortunately this fromula simplifies to:
;
;	Ticks from clock * 5 * 65,536
;      --------------------------------- = time in 100th of seconds
;		59,659
;
; The calculation is done by first multipling tick by 5. Next we divide by
; 59,659.  In this division we multiply by 65,536 by shifting the dividend
; my 16 bits to the left.
;
; start with ticks in CX:DX
; multiply by 5
	MOV	AX,CX
	MOV	BX,DX
	SHL	DX,1
	RCL	CX,1		;TIMES 2
	SHL	DX,1
	RCL	CX,1		;TIMES 4
	ADD	DX,BX
	ADC	AX,CX		;TIMES 5
	XCHG	AX,DX		
	

; now have ticks * 5 in DX:AX
; we now need to multiply by 65,536 and divide by 59659 d.

	mov	CX,59659	; get divisor
	div	CX
				; DX now has remainder
				; AX has high word of final quotient
	mov	BX,AX		; put high work if safe place
	xor	AX,AX		; this is the multiply by 65536
	div	CX		; BX:AX now has time in 100th of seconds

;
;Rounding based on the remainder may be added here
;The result in BX:AX is time in 1/100 second.
	mov	DX,BX
	mov	CX,200		;Extract 1/100's
;Division by 200 is necessary to ensure no overflow--max result
;is number of seconds in a day/2 = 43200.
	div	CX
	cmp	DL,100		;Remainder over 100?
	jb	NOADJ
	sub	DL,100		;Keep 1/100's less than 100
NOADJ:
	cmc			;If we subtracted 100, carry is now set
	mov	BL,DL		;Save 1/100's
;To compensate for dividing by 200 instead of 100, we now multiply
;by two, shifting a one in if the remainder had exceeded 100.
	rcl	AX,1
	mov	DL,0
	rcl	DX,1
	mov	CX,60		;Divide out seconds
	div	CX
	mov	BH,DL		;Save the seconds
	div	CL		;Break into hours and minutes
	xchg	AL,AH

;Time is now in AX:BX (hours, minutes, seconds, 1/100 sec)

	push	AX
	MOV	AX,SI		; DAYCNT
	stosw
	pop	AX
	stosw
	mov	AX,BX
	stosw
	jmp	EXIT

TIM$READ ENDP

; TTT_FAR: TIME_TO_TICKS for the clock code in Bios_Data (READCLOC.INC),
; through BCP_TTT.
	PUBLIC	TTT_FAR
TTT_FAR PROC	FAR
	CALL	TIME_TO_TICKS
	RET
TTT_FAR ENDP

	ASSUME	DS:Bios_Data
;CMOS Clock setting support routines used by MSCLOCK.

	public	Daycnt_to_day	;J.K. 4/30/86 for real time clock support
Daycnt_to_day	proc	near	;J.K. 4/30/86 for real time clock support
;Entry: [DAYCNT] = number of days since 1-1-80
;Return: CH - centry in BCD, CL - year in BCD, DH - month in BCD, DL - day in BCD

	push	[daycnt]		;save daycnt
	cmp	daycnt, (365*20+(20/4)) ;# of days from 1-1-1980 to 1-1-2000
	jae	century20
	mov	base_century, 19
	mov	base_year, 80
	jmp	years
century20:				;20th century
	mov	base_century, 20
	mov	base_year, 0
	sub	daycnt, (365*20+(20/4)) ;adjust daycnt
years:
	xor	dx, dx
	mov	ax, daycnt
	mov	bx, (366+365*3) 	;# of days in a Leap year block
	div	bx			;AX = # of leap block, DX = daycnt
	mov	daycnt, dx		;save daycnt left
;	or	ah, ah			;ax should be less than 256
;	jz	OK1
;	 jmp	 Erroroccur
;OK1:
	mov	bl,4
	mul	bl			;AX = # of years. Less than 100 years!
	add	base_year, al		;So, ah = 0. Adjust year accordingly.
	inc	daycnt			;set daycnt to 1 base
	cmp	daycnt, 366		;the daycnt here is the remainder of the leap year block.
	jbe	Leapyear		;So, it should within 366+355+355+355 days.
	inc	base_year		;First if daycnt <= 366, then leap year
	sub	daycnt, 366		;else daycnt--, base_year++;
					;And the next three years are regular years.
	mov	cx, 3
Regularyear:
	cmp	daycnt, 365		;for(i=1; i>3 or daycnt <=365;i++)
	jbe	YearDone		;{if (daycnt > 365)
	inc	base_year		;  { daycnt -= 365
	sub	daycnt, 365		;  }
	loop	regularyear		;}
;	 jmp	 Erroroccur		 ;cannot come to here
Leapyear:
	mov	byte ptr month_tab+1,29 ;leap year. change the month table.
Yeardone:
	xor	bx,bx
	xor	dx,dx
	mov	ax, daycnt
	mov	si, offset month_tab
	mov	cx, 12
Months:
	inc	bl			;
	mov	dl, byte ptr ds:[si]	;compare daycnt for each month until fits
	cmp	ax, dx			;dh=0.
	jbe	Month_done
	inc	si			;next month
	sub	ax, dx			;adjust daycnt
	loop	Months
;	 jmp	 Erroroccur
Month_done:
	mov	byte ptr month_tab+1, 28 ;restore month table value
	mov	dl, bl
	mov	dh, base_year
	mov	cl, base_century	;now, al=day, dl=month,dh=year,cl=century
	call	Bin_to_bcd
	xchg	dl, al			;dl = bcd day, al = month
	call	Bin_to_bcd
	xchg	dh, al			;dh = bcd month, al = year
	call	Bin_to_bcd
	xchg	cl, al			;cl = bcd year, al = century
	call	Bin_to_bcd
	mov	ch, al			;ch = bcd century
	pop	[daycnt]		;restore original value
	ret
Daycnt_to_day	endp

	public	Bin_to_bcd
Bin_to_bcd	proc	near		;J.K. 4/30/86 for real time clock support
;Convert a binary input in AL (less than 63h or 99 decimal)
;into a bcd value in AL.  AH destroyed.
	push	cx
	xor	ah, ah
	mov	cl, 10
	div	cl		;al - high digit for bcd, ah - low digit for bcd
	mov	cl, 4
	shl	al, cl		;mov the high digit to high nibble
	or	al, ah
	pop	cx
	ret
Bin_to_bcd	endp


Bios_Code	ENDS
	END
