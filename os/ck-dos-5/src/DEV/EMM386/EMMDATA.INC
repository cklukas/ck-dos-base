; Copyright (c) 2026 C. Klukas
; SPDX-License-Identifier: MIT
;
; EMMDATA.INC — Clean-room EMM386.EXE constants, selectors, stack-frame
;               layout, and resident state tables.

; ---------------------------------------------------------------------------
; Protected-Mode GDT Selectors
; ---------------------------------------------------------------------------
SEL_NULL        EQU     0000h
SEL_R0_CODE16   EQU     0008h           ; 16-bit Ring-0 Code (base = CODE_PHYS)
SEL_R0_DATA16   EQU     0010h           ; 16-bit Ring-0 Data (base = CODE_PHYS)
SEL_FLAT_DATA   EQU     0018h           ; 32-bit Flat 4GB Data (base = 0)
SEL_R0_STACK    EQU     0020h           ; 16-bit Ring-0 Stack (base = R0_STACK_PHYS, B=0)
SEL_TSS         EQU     0028h           ; 32-bit Available TSS (base = TSS_PHYS)
SEL_REAL_DATA   EQU     0030h           ; 16-bit Real-mode Data (base = 0, limit = 64K)

R0_ESP0         EQU     0FFCh           ; Initial Ring-0 SP (top of 4KB stack page)
R0_SP_ERRCODE   EQU     R0_ESP0 - 40    ; SP when CPU pushed 9-dword V86 frame + error code
R0_SP_NOERR     EQU     R0_ESP0 - 36    ; SP when CPU pushed 9-dword V86 frame only

; ---------------------------------------------------------------------------
; Unified Ring-0 Stack Frame Offsets (relative to BP after PUSHAD)
;   [BP+00h..1Fh] = PUSHAD (EDI, ESI, EBP, ESP_dum, EBX, EDX, ECX, EAX)
;   [BP+20h]      = 2-byte vector/tag slot
;   [BP+22h..45h] = 9-dword V86 hardware frame (EIP..GS)
; ---------------------------------------------------------------------------
FR_EDI          EQU     00h
FR_ESI          EQU     04h
FR_EBP          EQU     08h
FR_ESP_DUM      EQU     0Ch
FR_EBX          EQU     10h
FR_EDX          EQU     14h
FR_ECX          EQU     18h
FR_EAX          EQU     1Ch
FR_VEC          EQU     20h
FR_EIP          EQU     22h
FR_CS           EQU     26h
FR_EFLAGS       EQU     2Ah
FR_V86_ESP      EQU     2Eh
FR_V86_SS       EQU     32h
FR_V86_ES       EQU     36h
FR_V86_DS       EQU     3Ah
FR_V86_FS       EQU     3Eh
FR_V86_GS       EQU     42h

; ---------------------------------------------------------------------------
; PTE Flags
; ---------------------------------------------------------------------------
PTE_PRESENT     EQU     0001h
PTE_RW          EQU     0002h
PTE_USER        EQU     0004h
PTE_URW         EQU     0007h           ; Present + Read/Write + User
PTE_SRW         EQU     0003h           ; Present + Read/Write + Supervisor

; ---------------------------------------------------------------------------
; Pool & EMS / VCPI / UMB Limits
; ---------------------------------------------------------------------------
MAX_EMS_HANDLES EQU     64              ; Handle 0 (OS) + 1..63 user handles
MAX_EMS_PAGES   EQU     2048            ; Up to 32 MB EMS (2048 x 16 KB)
MAX_POOL_4K     EQU     8192            ; Up to 32 MB 4KB page bitmap (1024 bytes)
MAX_UMB_BLOCKS  EQU     16              ; Up to 16 disjoint UMB regions
MAX_MAP_PAGES   EQU     4               ; 4 x 16 KB physical pages in page frame
MAX_SAVE_SLOTS  EQU     16              ; Saved page-map slots (AH=47h/48h)
MAX_ID_TABLES   EQU     16              ; Up to 64 MB identity-mapped (16 x 4 MB PT)

; Page allocation tags in POOL_OWNER_4K? Instead use compact bitmap:
;   Bit = 0 -> free 4 KB page in pool
;   Bit = 1 -> allocated (by UMB, EMS handle, or VCPI client)
; EMS handle page lists stored in our locked XMS EMB (at EMS_META_PHYS) so
; conventional RAM stays tiny (~6 KB)!
;
; Locked XMS EMB layout starting at POOL_PHYS_BASE (4 KB aligned):
;   +00000h (  4 KB) : Page Directory (1024 PDEs)
;   +01000h ( 64 KB) : Page Tables 0..15 (identity maps 0..64 MB)
;   +11000h (  4 KB) : Ring-0 Monitor Stack (ESP0 = 0FFCh)
;   +12000h ( 12 KB) : 32-bit TSS (104 B) + 8 KB I/O Permission Bitmap + FFh
;   +15000h (  4 KB) : GDT (512 B) + IDT (2048 B) + scratch
;   +16000h ( 32 KB) : EMS handle page-pointer tables & metadata:
;                      64 handles x 512 bytes? Better: linked 16KB page array!
;                      EMS_PAGE_OWNER[2048] (WORD: FFFFh=free, else handle 0..63)
;                      EMS_PAGE_LOG[2048]   (WORD: logical page index in handle)
;                      EMS_PAGE_PHYS[2048]  (DWORD: physical addr of 16KB page)
;                      Total = 4KB + 4KB + 8KB = 16 KB! (O(N) scan of <=2048
;                      entries in Ring 0 takes <2 us, zero fragmentation!)
;                      + 16 KB for GEMMIS export structure + VDS bounce buffer (4 KB)!
;   +1E000h ( 32 KB) : Reserved / VDS 16 KB contiguous DMA bounce buffer (+1E000h..+21FFFh)
;   +22000h (  ... ) : Allocatable 4 KB page pool (UMBs + EMS + VCPI)!
; Total fixed monitor overhead = 0x22000 = 136 KB (34 x 4 KB pages).

EMB_OFF_PD      EQU     00000h
EMB_OFF_PT0     EQU     01000h
EMB_OFF_R0STK   EQU     11000h
EMB_OFF_TSS     EQU     12000h
EMB_OFF_GDT     EQU     15000h
EMB_OFF_IDT     EQU     15200h
EMB_OFF_EMSOWN  EQU     16000h          ; 2048 x WORD (4 KB): handle id or FFFFh
EMB_OFF_EMSLOG  EQU     17000h          ; 2048 x WORD (4 KB): logical page #
EMB_OFF_EMSPHY  EQU     18000h          ; 2048 x DWORD (8 KB): base phys addr
EMB_OFF_GEMMIS  EQU     1A000h          ; 4 KB GEMMIS export table
EMB_OFF_DMABUF  EQU     1E000h          ; 16 KB VDS DMA bounce buffer
EMB_OVERHEAD_KB EQU     136             ; 0x22000 bytes = 136 KB

; ---------------------------------------------------------------------------
; Private Ring-0 Hypercall Codes (via trapped magic CALL/UD2 from CODE seg)
; ---------------------------------------------------------------------------
HC_SET_A20      EQU     01h             ; BL = 0 disable, 1 enable
HC_GET_A20      EQU     02h             ; returns AL = A20 state
HC_EXIT_REAL    EQU     03h             ; exit V86 mode cleanly back to real mode
HC_INT67_CHAIN  EQU     04h             ; enter PM_INT67_DISPATCH from V86 stub
HC_REFRESH_GEM  EQU     05h             ; rebuild GEMMIS export structure in EMB
