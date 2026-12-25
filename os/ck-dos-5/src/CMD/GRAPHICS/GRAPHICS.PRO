;----------------------------------------------------------------------------
     ;DOS (C)Copyright 1988 Microsoft
     ;Licensed Material - Program Property of Microsoft
;----------------------------------------------------------------------------
PRINTER GRAPHICS,THERMAL    ;; 5152, 4201, 4202(8"), 5201-002(8"), 5202, 3812
			    ;; 4207, 4208, 5140

   ; Maximum Print width: 8"
   ; Horizontal BPI: 120    Vertical BPI: 72
   ; SETUP Statements contain the following escape sequences:
   ;   27,51,24 = set line spacing to 24/216
   ; GRAPHICS Statements use ESC "L" with the last two bytes being
   ;  the data count (low,high)

  DISPLAYMODE 4,5,13,19     ;; 320x200 > 6.7"x8.9" rotated
    SETup 27,51,24
    GRAPHICS 32,32,32,32,32,32,27,76,LOWCOUNT,HIGHCOUNT
    PRINTBOX STD,4,2,ROTATE
    PRINTBOX LCD,2,2,ROTATE

  DISPLAYMODE 6,14	   ;; 640x200 > 6.7"x8.9" rotated
    SETup 27,51,24
    GRAPHICS 32,32,32,32,32,32,27,76,LOWCOUNT,HIGHCOUNT
    PRINTBOX STD,4,1,ROTATE
    PRINTBOX LCD,2,1,ROTATE

  DISPLAYMODE 15,16	   ;; 640x350 > 5.8"x8.9" rotated
    SETup 27,51,24
    GRAPHICS 32,32,32,32,32,32,32,27,76,LOWCOUNT,HIGHCOUNT
    PRINTBOX STD,2,1,ROTATE
    PRINTBOX LCD	     ;; PC/Convertible doesn't support these modes

  DISPLAYMODE 17,18	   ;; 640x480 > 8"x8.9" rotated
    SETup 27,51,24
    GRAPHICS 27,76,LOWCOUNT,HIGHCOUNT
    PRINTBOX STD,2,1,ROTATE
    PRINTBOX LCD	     ;; PC/Convertible doesn't support these modes


;---------------------------------------------------------------------------
PRINTER COLOR8		     ;; 5182 CMY Ribbon

   ; Maximum Print width: 8"
   ; Horizontal BPI: 168 in 1:1 aspect ratio, 140 in 5:6 aspect ratio
   ; Vertical BPI: 84
   ; SETUP Statements contain the following escape sequences:
   ;   27,51,14 = set line spacing to 14/144
   ;   27,110,[0|1] = 0 sets aspect ratio to 5:6, 1 sets it to 1:1
   ; GRAPHICS Statements use ESC "L" with the last two bytes being
   ;  the data count (low,high)

  COLORSELECT Y,27,121	     ;; yellow band
  COLORSELECT M,27,109	     ;; magenta band
  COLORSELECT C,27,99	     ;; cyan band
  COLORSELECT B,27,98	     ;; black band
			     ;;
			     ;; Following RGB's represent the first 16
			     ;; screen colors.
			     ;; SCREEN COLOR	   PRINT COLOR
			     ;; ------------	   -----------
  COLORPRINT 0,0,0,B	     ;; BLACK		   BLACK
  COLORPRINT 0,0,42,C	     ;; BLUE		   CYAN
  COLORPRINT 0,42,0,Y,C      ;; GREEN		   GREEN
  COLORPRINT 0,42,42,C	     ;; CYAN		   CYAN
  COLORPRINT 42,0,0,Y,M      ;; RED		   RED
  COLORPRINT 42,0,42,C,M     ;; PURPLE		   PURPLE
  COLORPRINT 42,21,0,Y,C,M   ;; BROWN		   BROWN
  COLORPRINT 42,42,42	     ;; LOW WHITE	   WHITE (NOTHING)
  COLORPRINT 21,21,21,B      ;; GREY		   BLACK
  COLORPRINT 21,21,63,C      ;; HIGH BLUE	   CYAN
  COLORPRINT 21,63,21,Y,C    ;; HIGH GREEN	   GREEN
  COLORPRINT 21,63,63,C      ;; HIGH CYAN	   CYAN
  COLORPRINT 63,21,21,Y,M    ;; HIGH RED	   RED
  COLORPRINT 63,21,63,M      ;; MAGENTA 	   MAGENTA
  COLORPRINT 63,63,21,Y      ;; YELLOW		   YELLOW
  COLORPRINT 63,63,63	     ;; HIGH WHITE	   WHITE (NOTHING)

  COLORPRINT 42,42,0,Y	     ;; This statement maps the "yellow" in CGA
			     ;;  palette 0 to yellow
			     ;;
  DISPLAYMODE 4,5,13,19       ;; 320x200
    SETUP 27,51,14,27,110,0   ;; aspect ratio = 5:6
    GRAPHICS 32,32,32,32,27,76,LOWCOUNT,HIGHCOUNT
    PRINTBOX STD,4,2,ROTATE
  DISPLAYMODE 6,14	      ;; 640x200
     SETUP 27,51,14,27,110,0  ;; aspect ratio = 5:6
     GRAPHICS 32,32,32,32,27,76,LOWCOUNT,HIGHCOUNT
     PRINTBOX STD,4,1,ROTATE
  DISPLAYMODE 15,16	      ;; 640x350
     SETUP 27,51,14,27,110,1  ;; aspect ratio = 1:1
     GRAPHICS 32,32,32,32,27,76,LOWCOUNT,HIGHCOUNT
     PRINTBOX STD,3,1,ROTATE
  DISPLAYMODE 17,18	      ;; 640x480
     SETUP 27,51,14,27,110,1  ;; aspect ratio = 1:1
     GRAPHICS 32,32,32,32,27,76,LOWCOUNT,HIGHCOUNT
     PRINTBOX STD,2,1

;---------------------------------------------------------------------------
PRINTER COLOR4		     ;; 5182 RGB Ribbon

   ; Maximum Print width: 8"
   ; Horizontal BPI: 168 in 1:1 aspect ratio, 140 in 5:6 aspect ratio
   ; Vertical BPI: 84
   ; SETUP Statements contain the following escape sequences:
   ;   27,51,14 = set line spacing to 14/144
   ;   27,110,[0|1] = 0 sets aspect ratio to 5:6, 1 sets it to 1:1
   ; GRAPHICS Statements use ESC "L" with the last two bytes being
   ;  the data count (low,high)

  COLORSELECT R,27,121	     ;; red band
  COLORSELECT G,27,109	     ;; green band
  COLORSELECT B,27,99	     ;; blue band
  COLORSELECT X,27,98	     ;; black band
			     ;;
			     ;; Following RGB's represent the first 16
			     ;; screen colors.
			     ;; SCREEN COLOR	   PRINT COLOR
			     ;; ------------	   -----------
  COLORPRINT 0,0,0,X	     ;; BLACK		   BLACK
  COLORPRINT 0,0,42,B	     ;; BLUE		   BLUE
  COLORPRINT 0,42,0,G	     ;; GREEN		   GREEN
  COLORPRINT 0,42,42,B	     ;; CYAN		   BLUE
  COLORPRINT 42,0,0,R	     ;; RED		   RED
  COLORPRINT 42,0,42,R	     ;; PURPLE		   RED
  COLORPRINT 42,21,0,X	     ;; BROWN		   BLACK
  COLORPRINT 42,42,42	     ;; LOW WHITE	   WHITE (NOTHING)
  COLORPRINT 21,21,21,X      ;; GREY		   BLACK
  COLORPRINT 21,21,63,B      ;; HIGH BLUE	   BLUE
  COLORPRINT 21,63,21,G      ;; HIGH GREEN	   GREEN
  COLORPRINT 21,63,63,B      ;; HIGH CYAN	   BLUE
  COLORPRINT 63,21,21,R      ;; HIGH RED	   RED
  COLORPRINT 63,21,63,R      ;; MAGENTA 	   RED
  COLORPRINT 63,63,21	     ;; YELLOW		   WHITE (NOTHING)
  COLORPRINT 63,63,63	     ;; HIGH WHITE	   WHITE (NOTHING)

  COLORPRINT 42,42,0,B	     ;; This statement maps the "yellow" in CGA
			     ;;  palette 0 to blue as was done in
			     ;;   versions of GRAPHICS
			     ;;
  DISPLAYMODE 4,5,13,19       ;; 320x200
    SETUP 27,51,14,27,110,0   ;; aspect ratio = 5:6
    GRAPHICS 32,32,32,32,27,76,LOWCOUNT,HIGHCOUNT
    PRINTBOX STD,4,2,ROTATE
  DISPLAYMODE 6,14	      ;; 640x200
     SETUP 27,51,14,27,110,0  ;; aspect ratio = 5:6
     GRAPHICS 32,32,32,32,27,76,LOWCOUNT,HIGHCOUNT
     PRINTBOX STD,4,1,ROTATE
  DISPLAYMODE 15,16	      ;; 640x350
     SETUP 27,51,14,27,110,1  ;; aspect ratio = 1:1
     GRAPHICS 32,32,32,32,27,76,LOWCOUNT,HIGHCOUNT
     PRINTBOX STD,3,1,ROTATE
  DISPLAYMODE 17,18	      ;; 640x480
     SETUP 27,51,14,27,110,1  ;; aspect ratio = 1:1
     GRAPHICS 32,32,32,32,27,76,LOWCOUNT,HIGHCOUNT
     PRINTBOX STD,2,1

;---------------------------------------------------------------------------
PRINTER GRAPHICSWIDE   ;; 4202(13.5"), 5201-002(13.5")

   ; Maximum Print width: 13.5"
   ; Horizontal BPI: 120    Vertical BPI: 72
   ; SETUP Statements contain the following escape sequences:
   ;   27,88,1,255 = enable 13.5" printing
   ;   27,51,24 = set line spacing to 24/216
   ;   27,51,18 = set line spacing to 18/216 (320x200 MODES ONLY!!)
   ; GRAPHICS Statements use ESC "L" with the last two bytes being
   ;  the data count (low,high)

  DISPLAYMODE 4,5,13,19     ;; 320x200	> 10.7"x8.3" non-rotated
    SETup 27,88,1,255,27,51,18
    GRAPHICS 27,76,LOWCOUNT,HIGHCOUNT
    PRINTBOX STD,4,3

  DISPLAYMODE 6,14	    ;; 640x200 - same as for 8" printing
    SETup 27,88,1,255,27,51,24
    GRAPHICS 27,76,LOWCOUNT,HIGHCOUNT
    PRINTBOX STD,4,1,ROTATE

  DISPLAYMODE 15,16	    ;; 640x350 > 11.7"x17.8" rotated
    SETup 27,88,1,255,27,51,24
    GRAPHICS 27,76,LOWCOUNT,HIGHCOUNT
    PRINTBOX STD,4,2,ROTATE

  DISPLAYMODE 17,18	    ;; 640x480 > 12"x17.8" rotated
    SETup 27,88,1,255,27,51,24
    GRAPHICS 27,76,LOWCOUNT,HIGHCOUNT
    PRINTBOX STD,3,2,ROTATE

;---------------------------------------------------------------------------
PRINTER COLOR1		       ;; 5182 with black ribbon

   ; Maximum Print width: 8"
   ; Horizontal BPI: 168 in 1:1 aspect ratio, 140 in 5:6 aspect ratio
   ; Vertical BPI: 84
   ; SETUP Statements contain the following escape sequences:
   ;   27,51,14 = set line spacing to 14/144
   ;   27,110,[0|1] = 0 sets aspect ratio to 5:6, 1 sets it to 1:1
   ; GRAPHICS Statements use ESC "L" with the last two bytes being
   ;  the data count (low,high)

  DARKADJUST 0		      ; Code a positive number to lighten
			      ;  printing. Suggested value = 10

  DISPLAYMODE 4,5,13,19       ;; 320x200
    SETUP 27,51,14,27,110,0   ;; aspect ratio = 5:6
    GRAPHICS 32,32,32,32,32,32,27,76,LOWCOUNT,HIGHCOUNT
    PRINTBOX STD,4,2,ROTATE
    PRINTBOX LCD,2,2,ROTATE

  DISPLAYMODE 6,14	      ;; 640x200
    SETUP 27,51,14,27,110,0  ;; aspect ratio = 5:6
    GRAPHICS 32,32,32,32,32,32,27,76,LOWCOUNT,HIGHCOUNT
    PRINTBOX STD,4,1,ROTATE
    PRINTBOX LCD,2,1,ROTATE

  DISPLAYMODE 15,16	      ;; 640x350
     SETUP 27,51,14,27,110,1  ;; aspect ratio = 1:1
     GRAPHICS 32,32,32,32,32,27,76,LOWCOUNT,HIGHCOUNT
     PRINTBOX STD,3,1,ROTATE
     PRINTBOX LCD	      ;; PC/Convertible doesn't support these modes

  DISPLAYMODE 17,18	      ;; 640x480
     SETUP 27,51,14,27,110,1  ;; aspect ratio = 1:1
     GRAPHICS 32,32,32,32,27,76,LOWCOUNT,HIGHCOUNT
     PRINTBOX STD,2,1
     PRINTBOX LCD	      ;; PC/Convertible doesn't support these modes


;============================================================================
; Hewlett-Packard printers

   ; PCL printers take a picture as rows of dots (raster graphics), not as
   ; columns of 8 dots: DEFINE DATA,ROW. A line of pixels is as many rows
   ; as the print box is high. DEFINE DATA stands before the DISPLAYMODE
   ; statements and is for black and white printers.
   ; SETUP, GRAPHICS and RESTORE contain these PCL commands:
   ;   ESC *t#R  = # dots per inch
   ;   ESC *r#S  = # dots in a row
   ;   ESC *r1U  = one color plane
   ;   ESC &a#H, ESC &a#V = move to column, row # (1/720 inch)
   ;   ESC *rA, ESC *r0A  = start raster graphics at the left margin
   ;   ESC *r1A  = start raster graphics at the current position
   ;   ESC *b#W  = a row of # bytes; COUNT sends # in decimal
   ;   ESC *rB   = end raster graphics
   ;   FF (12)   = print the page

;----------------------------------------------------------------------------
PRINTER HPDEFAULT	;; PCL printers in general

  DEFINE DATA,ROW

  DISPLAYMODE 4,5,13,19       ;; 320x200
    SETUP 27,42,114,65                      ;; ESC *rA
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66
    PRINTBOX STD,2,2,ROTATE

  DISPLAYMODE 6,14            ;; 640x200
    SETUP 27,42,114,65                      ;; ESC *rA
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66
    PRINTBOX STD,2,1,ROTATE

  DISPLAYMODE 15,16,17,18     ;; 640x350 and 640x480
    SETUP 27,42,114,65                      ;; ESC *rA
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66
    PRINTBOX STD,2,1

;----------------------------------------------------------------------------
PRINTER LASERJET	;; LaserJet, 75 dots per inch

  DEFINE DATA,ROW

  DISPLAYMODE 4,5,13,19       ;; 320x200
    SETUP 27,42,116,55,53,82                ;; ESC *t75R
    SETUP 27,38,97,49,48,50,48,104,53,52,51,86;; ESC &a1020h543V
    SETUP 27,42,114,49,65                   ;; ESC *r1A
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66,12
    PRINTBOX STD,2,2,ROTATE

  DISPLAYMODE 6,14            ;; 640x200
    SETUP 27,42,116,55,53,82                ;; ESC *t75R
    SETUP 27,38,97,49,48,50,48,104,53,52,51,86;; ESC &a1020h543V
    SETUP 27,42,114,49,65                   ;; ESC *r1A
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66,12
    PRINTBOX STD,2,1,ROTATE

  DISPLAYMODE 15,16           ;; 640x350
    SETUP 27,42,116,55,53,82                ;; ESC *t75R
    SETUP 27,42,114,49,65                   ;; ESC *r1A
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66,12
    PRINTBOX STD,2,1,ROTATE

  DISPLAYMODE 17,18           ;; 640x480
    SETUP 27,42,116,55,53,82                ;; ESC *t75R
    SETUP 27,42,114,48,65                   ;; ESC *r0A
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66,12
    PRINTBOX STD,2,1,ROTATE

;----------------------------------------------------------------------------
PRINTER DESKJET,LASERJETII	;; DeskJet, LaserJet II

  DEFINE DATA,ROW

  DISPLAYMODE 4,5,13,19       ;; 320x200
    SETUP 27,42,116,49,48,48,82             ;; ESC *t100R
    SETUP 27,38,97,48,104,48,86             ;; ESC &a0h0V
    SETUP 27,42,114,49,65                   ;; ESC *r1A
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66,12
    PRINTBOX STD,4,3,ROTATE

  DISPLAYMODE 6,14            ;; 640x200
    SETUP 27,42,116,49,53,48,82             ;; ESC *t150R
    SETUP 27,38,97,57,55,53,104,52,57,56,86 ;; ESC &a975h498V
    SETUP 27,42,114,49,65                   ;; ESC *r1A
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66,12
    PRINTBOX STD,4,2,ROTATE

  DISPLAYMODE 15,16           ;; 640x350
    SETUP 27,42,116,49,53,48,82             ;; ESC *t150R
    SETUP 27,38,97,49,50,49,53,104,54,48,55,86;; ESC &a1215h607V
    SETUP 27,42,114,49,65                   ;; ESC *r1A
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66,12
    PRINTBOX STD,2,2,ROTATE

  DISPLAYMODE 17,18           ;; 640x480
    SETUP 27,42,116,49,53,48,82             ;; ESC *t150R
    SETUP 27,38,97,53,56,56,104,54,57,55,86 ;; ESC &a588h697V
    SETUP 27,42,114,49,65                   ;; ESC *r1A
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66,12
    PRINTBOX STD,2,2,ROTATE

;----------------------------------------------------------------------------
PRINTER PAINTJET	;; PaintJet, in black

  DEFINE DATA,ROW

  DISPLAYMODE 4,5,13,19       ;; 320x200
    SETUP 27,42,116,49,56,48,82             ;; ESC *t180R
    SETUP 27,42,114,49,85                   ;; ESC *r1U
    SETUP 27,38,97,49,50,54,48,72           ;; ESC &a1260H
    SETUP 27,42,114,49,65                   ;; ESC *r1A
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66
    PRINTBOX STD,4,3,ROTATE

  DISPLAYMODE 6,14            ;; 640x200
    SETUP 27,42,116,49,56,48,82             ;; ESC *t180R
    SETUP 27,42,114,49,85                   ;; ESC *r1U
    SETUP 27,38,97,49,50,54,48,72           ;; ESC &a1260H
    SETUP 27,42,114,49,65                   ;; ESC *r1A
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66
    PRINTBOX STD,4,2,ROTATE

  DISPLAYMODE 15,16           ;; 640x350
    SETUP 27,42,116,49,56,48,82             ;; ESC *t180R
    SETUP 27,42,114,49,85                   ;; ESC *r1U
    SETUP 27,38,97,52,53,72                 ;; ESC &a45H
    SETUP 27,42,114,49,65                   ;; ESC *r1A
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66
    PRINTBOX STD,4,3,ROTATE

  DISPLAYMODE 17,18           ;; 640x480
    SETUP 27,42,116,49,56,48,82             ;; ESC *t180R
    SETUP 27,42,114,49,85                   ;; ESC *r1U
    SETUP 27,38,97,57,53,48,72              ;; ESC &a950H
    SETUP 27,42,114,49,65                   ;; ESC *r1A
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66
    PRINTBOX STD,2,2,ROTATE

;----------------------------------------------------------------------------
PRINTER QUIETJET	;; QuietJet

  DEFINE DATA,ROW

  DISPLAYMODE 4,5,13,19       ;; 320x200
    SETUP 27,42,116,57,54,82                ;; ESC *t96R
    SETUP 27,42,114,65                      ;; ESC *rA
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66
    PRINTBOX STD,4,3,ROTATE

  DISPLAYMODE 6,14            ;; 640x200
    SETUP 27,42,114,49,50,56,48,83          ;; ESC *r1280S
    SETUP 27,42,114,65                      ;; ESC *rA
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66
    PRINTBOX STD,2,2

  DISPLAYMODE 15,16,17,18     ;; 640x350 and 640x480
    SETUP 27,42,114,49,50,56,48,83          ;; ESC *r1280S
    SETUP 27,42,114,65                      ;; ESC *rA
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66
    PRINTBOX STD,2,1

;----------------------------------------------------------------------------
PRINTER QUIETJETPLUS	;; QuietJet Plus

  DEFINE DATA,ROW

  DISPLAYMODE 4,5,13,19       ;; 320x200
    SETUP 27,42,116,57,54,82                ;; ESC *t96R
    SETUP 27,42,114,65                      ;; ESC *rA
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66
    PRINTBOX STD,4,3,ROTATE

  DISPLAYMODE 6,14            ;; 640x200
    SETUP 27,42,116,57,54,82                ;; ESC *t96R
    SETUP 27,42,114,65                      ;; ESC *rA
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66
    PRINTBOX STD,4,1,ROTATE

  DISPLAYMODE 15,16           ;; 640x350
    SETUP 27,42,114,49,50,56,48,83          ;; ESC *r1280S
    SETUP 27,42,114,65                      ;; ESC *rA
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66
    PRINTBOX STD,4,3

  DISPLAYMODE 17,18           ;; 640x480
    SETUP 27,42,116,57,54,82                ;; ESC *t96R
    SETUP 27,42,114,65                      ;; ESC *rA
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66
    PRINTBOX STD,2,2

;----------------------------------------------------------------------------
PRINTER RUGGEDWRITER	;; RuggedWriter

  DEFINE DATA,ROW

  DISPLAYMODE 4,5,13,19       ;; 320x200
    SETUP 27,42,116,49,56,48,82             ;; ESC *t180R
    SETUP 27,38,97,49,50,54,48,72           ;; ESC &a1260H
    SETUP 27,42,114,49,65                   ;; ESC *r1A
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66
    PRINTBOX STD,4,3,ROTATE

  DISPLAYMODE 6,14            ;; 640x200
    SETUP 27,42,116,49,56,48,82             ;; ESC *t180R
    SETUP 27,38,97,49,50,54,48,72           ;; ESC &a1260H
    SETUP 27,42,114,49,65                   ;; ESC *r1A
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66
    PRINTBOX STD,4,2,ROTATE

  DISPLAYMODE 15,16           ;; 640x350
    SETUP 27,42,116,57,48,82                ;; ESC *t90R
    SETUP 27,38,97,49,51,53,72              ;; ESC &a135H
    SETUP 27,42,114,49,65                   ;; ESC *r1A
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66
    PRINTBOX STD,2,1,ROTATE

  DISPLAYMODE 17,18           ;; 640x480
    SETUP 27,42,116,49,56,48,82             ;; ESC *t180R
    SETUP 27,38,97,57,53,48,72              ;; ESC &a950H
    SETUP 27,42,114,49,65                   ;; ESC *r1A
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66
    PRINTBOX STD,2,2,ROTATE

;----------------------------------------------------------------------------
PRINTER RUGGEDWRITERWIDE	;; RuggedWriter, wide paper

  DEFINE DATA,ROW

  DISPLAYMODE 4,5,13,19       ;; 320x200
    SETUP 27,42,116,57,48,82                ;; ESC *t90R
    SETUP 27,38,97,49,55,49,48,72           ;; ESC &a1710H
    SETUP 27,42,114,49,65                   ;; ESC *r1A
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66
    PRINTBOX STD,4,3,ROTATE

  DISPLAYMODE 6,14            ;; 640x200
    SETUP 27,42,116,57,48,82                ;; ESC *t90R
    SETUP 27,38,97,49,55,49,48,72           ;; ESC &a1710H
    SETUP 27,42,114,49,65                   ;; ESC *r1A
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66
    PRINTBOX STD,4,1,ROTATE

  DISPLAYMODE 15,16           ;; 640x350
    SETUP 27,42,116,57,48,82                ;; ESC *t90R
    SETUP 27,38,97,50,48,55,48,72           ;; ESC &a2070H
    SETUP 27,42,114,49,65                   ;; ESC *r1A
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66
    PRINTBOX STD,2,1,ROTATE

  DISPLAYMODE 17,18           ;; 640x480
    SETUP 27,42,116,49,56,48,82             ;; ESC *t180R
    SETUP 27,38,97,50,57,55,48,72           ;; ESC &a2970H
    SETUP 27,42,114,49,65                   ;; ESC *r1A
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66
    PRINTBOX STD,2,2,ROTATE

;----------------------------------------------------------------------------
PRINTER THINKJET	;; ThinkJet

  DEFINE DATA,ROW

  DISPLAYMODE 4,5,13,19       ;; 320x200
    SETUP 27,42,114,49,50,56,48,83          ;; ESC *r1280S
    SETUP 27,42,114,65                      ;; ESC *rA
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66
    PRINTBOX STD,4,2

  DISPLAYMODE 6,14            ;; 640x200
    SETUP 27,42,114,49,50,56,48,83          ;; ESC *r1280S
    SETUP 27,42,114,65                      ;; ESC *rA
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66
    PRINTBOX STD,2,2

  DISPLAYMODE 15,16,17,18     ;; 640x350 and 640x480
    SETUP 27,42,114,49,50,56,48,83          ;; ESC *r1280S
    SETUP 27,42,114,65                      ;; ESC *rA
    GRAPHICS 27,42,98,COUNT,87
    RESTORE 27,42,114,66
    PRINTBOX STD,2,1

;===========================================================================
;			    End of Profile
;===========================================================================
