	TITLE	MESSAGE MODULE FOR RAMDRIVE.ASM
;
;   WRITTEN BY S. P. 3/3/87
;
PAGE	58,132

BREAK	MACRO	subtitle
	SUBTTL	subtitle
	PAGE
ENDM

BREAK <messages and common data>

RAMCODE	SEGMENT
ASSUME	CS:RAMCODE,DS:RAMCODE,ES:NOTHING,SS:NOTHING

;**	Message texts and common data
;
;	Init data. This data is disposed of after initialization.
;	it is mostly texts of all of the messages
;
;	COMMON TO ALL drivers
;
; THIS IS THE START OF DATA SUBJECT TO TRANSLATION

	PUBLIC	NO_ABOVE,BAD_ABOVE,NO_XMS,BAD_XMS,NO_MEM,ERRMSG1,ERRMSG2
	PUBLIC	SSIZE_MES,INIT_IO_ERR
	PUBLIC	HEADERMES,DOS_DRV
	PUBLIC	STATMES1,STATMES2,STATMES3,STATMES4,STATMES4,STATMES5

NO_ABOVE db	"RAMDrive: Expanded Memory Manager not present",13,10,"$"
BAD_ABOVE db	"RAMDrive: Expanded Memory Status shows error",13,10,"$"
NO_XMS	db	"RAMDrive: Extended Memory Manager not present",13,10,"$"
BAD_XMS db	"RAMDrive: Error in extended memory allocation",13,10,"$"
SSIZE_MES db	"RAMDrive: Incompatible parameters: sector size adjusted",13,10,"$"
NO_MEM	db	"RAMDrive: No expanded memory available",13,10,"$"
ERRMSG1 db	"RAMDrive: Invalid parameter",13,10,"$"
ERRMSG2 db	"RAMDrive: Insufficient memory",13,10,"$"
INIT_IO_ERR db	"RAMDrive: I/O error accessing drive memory",13,10,"$"

;
; This is the Ramdrive header message. The DOS drive letter of the RAMDRIVE
;   is added at DOS_DRV.
;
HEADERMES db	13,10,"Microsoft RAMDrive version 2.12 virtual disk "
DOS_DRV   db	"A"
	  db	":",13,10,"$"

;
; This is the status message used to display RAMDRIVE configuration
;  it is:
;
;    STATMES1<size in K>STATMES2<Sector size in bytes>STATMES3
;    <sectors per alloc unit>STATMES4<Number of root dir entries>
;    STATMES5
;
; It is up to translator to move the message text around the numbers
; so that the message is printed correctly when translated
;
STATMES1  db	"    Disk size: $"
STATMES2  db	"k",13,10,"    Sector size: $"
STATMES3  db	" bytes",13,10,"    Allocation unit: $"
STATMES4  db	" sectors",13,10,"    Directory entries: $"
STATMES5  db	13,10,"$"


RAMCODE ENDS
	END
