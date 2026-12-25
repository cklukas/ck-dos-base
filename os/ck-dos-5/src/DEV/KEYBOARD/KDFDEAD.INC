;;
;; DOS - NLS Support - Keyboard Definition File
;;
;; File Name:  KDFDEAD.INC
;;
;; Description:
;;	 State Logic of the keyboards that have the same rules for all their
;;	 keys and dead keys.  A layout defines the macro ACCENTS, which calls
;;	 the macro it is given for each of its accents, and then uses
;;	 DEAD_KEY_LOGIC.
;;
;;	 A dead key and a letter of the tables <accent>_LOWER, <accent>_UPPER
;;	 make one character.  A dead key and the space bar make the accent by
;;	 itself.  Another dead key takes the place of the first one.  Any other
;;	 key: the accent, a beep and the character of the key.
;;
;;	 TWICE, if given, is a macro of the layout that translates a dead key
;;	 pressed twice.
;;

LOWER_CASE MACRO A
	IFF A
	  XLATT A&_LOWER
	ENDIFF
	ENDM

UPPER_CASE MACRO A
	IFF A
	  XLATT A&_UPPER
	ENDIFF
	ENDM

BY_ITSELF MACRO A
	IFF A
	  PUT_ERROR_CHAR A&_LOWER
	ENDIFF
	ENDM

DEAD_KEY_LOGIC MACRO N,TWICE
	LOCAL UPPER,DEAD_KEYS,NON_DEAD,LOGIC_END
N:
	DW  LOGIC_END-$
	DW  0
	OPTION EXIT_IF_FOUND	       ;; A key that is found ends INT 9 and a
				       ;;  pending accent
	IFF ANY_ACCENT_1,NOT
	ANDF ANY_ACCENT_2,NOT
	  GOTO DEAD_KEYS
	ENDIFF
				       ;; Letter with an accent
	IFF EITHER_CTL,NOT
	ANDF EITHER_ALT,NOT
	  TWICE
	  IFF EITHER_SHIFT
	    IFF CAPS_STATE,NOT
	      GOTO UPPER
	    ENDIFF
	  ELSEF
	    IFF CAPS_STATE
	      GOTO UPPER
	    ENDIFF
	  ENDIFF
	  ACCENTS LOWER_CASE
	ENDIFF
	GOTO DEAD_KEYS
UPPER:
	ACCENTS UPPER_CASE

DEAD_KEYS:
	IFF EITHER_CTL,NOT
	  IFF EITHER_ALT,NOT
	    IFF EITHER_SHIFT
	      SET_FLAG DEAD_UPPER
	    ELSEF
	      SET_FLAG DEAD_LOWER
	    ENDIFF
	  ENDIFF
	  IFF R_ALT_SHIFT
	  ANDF EITHER_SHIFT,NOT
	    SET_FLAG DEAD_THIRD
	  ENDIFF
	ENDIFF
				       ;; No letter for the accent
	IFF ANY_ACCENT_1,NOT
	ANDF ANY_ACCENT_2,NOT
	  GOTO NON_DEAD
	ENDIFF
	ACCENTS BY_ITSELF
	RESET_NLS
	IFF R_ALT_SHIFT,NOT
	  XLATT SPACE_BAR
	ENDIFF
	BEEP

NON_DEAD:
	IFF LC_E0		       ;; The gray keys are the same everywhere
	  EXIT_STATE_LOGIC
	ENDIFF
	IFF R_ALT_SHIFT
	  IFF EITHER_CTL,NOT
	  ANDF EITHER_SHIFT,NOT
	    XLATT THIRD_SHIFT
	  ENDIFF
	  EXIT_STATE_LOGIC
	ENDIFF
	IFF EITHER_ALT
	  IFKBD XT_KB+AT_KB+JR_KB      ;; They have only one Alt key
	    XLATT THIRD_SHIFT
	  ENDIFF
	  XLATT ALT_CASE
	  EXIT_STATE_LOGIC
	ENDIFF
	IFF EITHER_CTL
	  XLATT CTRL_CASE
	  EXIT_STATE_LOGIC
	ENDIFF
	IFF EITHER_SHIFT
	  IFF NUM_STATE,NOT
	    XLATT NUMERIC_PAD
	  ENDIFF
	  XLATT NON_ALPHA_UPPER
	  IFF CAPS_STATE
	    XLATT ALPHA_LOWER
	  ELSEF
	    XLATT ALPHA_UPPER
	  ENDIFF
	ELSEF
	  IFF NUM_STATE
	    XLATT NUMERIC_PAD
	  ENDIFF
	  XLATT NON_ALPHA_LOWER
	  IFF CAPS_STATE
	    XLATT ALPHA_UPPER
	  ELSEF
	    XLATT ALPHA_LOWER
	  ENDIFF
	ENDIFF
	EXIT_STATE_LOGIC
LOGIC_END:
	ENDM

SPACE_BAR_STATE MACRO		       ;; Finds the space bar, sends nothing
	BEGIN_STATE SPACE_KEY,SPACE_BAR,ANY_KB,-1
	  BEGIN_KEYS SPACE_KEY,ASCII_ONLY
	  DB  57,-1
	  END_KEYS SPACE_KEY
	END_STATE SPACE_KEY
	ENDM
