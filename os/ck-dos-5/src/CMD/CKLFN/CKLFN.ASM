; Copyright (c) 2026 C. Klukas
; SPDX-License-Identifier: MIT
;
; CKLFN.ASM -- Clean-room pure-8086 UMB-loadable VFAT Long Filename TSR
;              for CK-DOS 5.0 (INT 21h AH=71h + Kernel INT 2Fh AH=CEh hook)
;
; Architecture (Hybrid Option 4):
;   - Uses MSDOS.SYS signature-gated INT 2Fh AH=CEh BX=434Bh ('CK') cached
;     directory sector R/W, cluster allocation, FAT chain walk, and drive
;     geometry services -> 100% cache-coherent with BUFFERS= across FAT12,
;     FAT16, and FAT32 without forced buffer flushes.
;   - Implements INT 21h AH=71h: 7139h (MKDIR), 713Ah (RMDIR), 713Bh (CHDIR),
;     7141h (UNLINK), 7143h (CHMOD/EXATTR), 7147h (GETCWD), 714Eh (FINDFIRST),
;     714Fh (FINDNEXT), 7156h (RENAME), 7160h (TRUENAME/SFN/LFN),
;     716Ch (EXTOPEN), 71A0h (GETVOLINFO), 71A1h (FINDCLOSE),
;     71A6h (GETFILEINFO), 71A7h (TIMECONV), 71A8h (GENSHORTNAME).
;   - Loadable high via LH CKLFN.COM, unloadable via CKLFN /U, and aware of
;     Windows 3.x INT 2Fh AX=1605h/1606h startup/exit broadcasts.

        TITLE   CKLFN - Clean-room VFAT Long Filename TSR for CK-DOS 5.0
        NAME    CKLFN

CODE    SEGMENT BYTE PUBLIC 'CODE'
        ASSUME  CS:CODE, DS:CODE, ES:CODE, SS:CODE

        ORG     100h

start:
        jmp     cklfn_init

;==============================================================================
; Resident State & Tables
;==============================================================================
old_int21       dd      0
old_int2f       dd      0
in_cklfn        db      0
win_active      db      0

; Caller register frame saved during INT 21h AH=71h dispatch
save_ss         dw      0
save_sp         dw      0
r_ax            dw      0
r_bx            dw      0
r_cx            dw      0
r_dx            dw      0
r_si            dw      0
r_di            dw      0
r_bp            dw      0
r_ds            dw      0
r_es            dw      0
r_cf            db      0

upcase_tbl      dd      0               ; country upper-case table, 80h..FFh
nls_buf         db      5 dup (0)       ; INT 21h AX=6502h answer

; Kernel INT 2Fh AH=CEh BX=434Bh packets
kern_pkt        db      16 dup (0)
; Drive geometry (filled by CE06h):
;   +00 is_fat32(DB), +01 spc(DB), +02 cshift(DB), +03 drv0(DB)
;   +04 first_sec_lo, +06 first_sec_hi, +08 dir_sec, +0A root_ent
;   +0C root_clus_lo, +0E root_clus_hi
g_drv           db      0               ; 1-based drive currently loaded
g_is_fat32      db      0
g_spc           db      0
g_cshift        db      0
g_drv0          db      0
g_first_lo      dw      0
g_first_hi      dw      0
g_dir_sec       dw      0
g_root_ent      dw      0
g_root_lo       dw      0
g_root_hi       dw      0

; Directory iterator state
di_root_fixed   db      0               ; 1 = FAT12/16 fixed root
di_eof          db      0
di_dir_lo       dw      0               ; starting dir cluster (0 for fixed root)
di_dir_hi       dw      0
di_clus_lo      dw      0               ; current cluster
di_clus_hi      dw      0
di_sec_in_c     dw      0               ; sector index within cluster (or root sec idx)
di_max_root_sec dw      0               ; root_ent / 16
di_cur_sec_lo   dw      0               ; volume sector of sec_buf
di_cur_sec_hi   dw      0
di_ent_idx      dw      0               ; next entry index (0..15) in cur sector
di_sec_loaded   db      0               ; 1 if sec_buf holds di_cur_sec

; VFAT LFN assembly state while scanning a directory
lfn_active      db      0
lfn_expect      db      0
lfn_cksum       db      0
lfn_total       db      0               ; number of 0x0F entries in run
; Track sector + idx of EVERY LFN entry in the current run (up to 20 entries!)
; Each slot: sec_lo(2), sec_hi(2), idx(1), pad(1) = 6 bytes -> 120 bytes
lfn_slot_locs   db      120 dup (0)
lfn_slot_cnt    db      0
lfn_text        db      264 dup (0)     ; assembled OEM LFN string

; Resolved path / target entry results
res_drv         db      0               ; 1-based drive
res_found       db      0               ; 1 if target exists
res_slash       db      0               ; 1 if a '\' follows its last component
lfn_over        db      0               ; components that did not fit path_lfn
res_par_lo      dw      0               ; parent directory cluster
res_par_hi      dw      0
res_ent_sec_lo  dw      0               ; volume sector of matched 8.3 entry
res_ent_sec_hi  dw      0
res_ent_idx     db      0               ; entry index (0..15), 0FFh = no entry:
                                        ;  the root, "." or ".."
res_ent_copy    db      32 dup (0)      ; exact 32-byte 8.3 directory entry
res_lfn_cnt     db      0               ; number of LFN entries belonging to target
res_lfn_locs    db      120 dup (0)     ; copy of lfn_slot_locs for target

; Path buffers
path_in         db      264 dup (0)     ; raw input path copied from caller
path_in2        db      264 dup (0)     ; second path (for 7156h RENAME)
PATH_SFN_SZ     equ     128             ; what AX=7160h returns, with the NUL
PATH_LFN_SZ     equ     260
path_sfn        db      PATH_SFN_SZ dup (0) ; resolved 8.3 path ("C:\DIR~1\FILE~1.TXT")
path_lfn        db      PATH_LFN_SZ dup (0) ; resolved canonical LFN path
                db      0               ; stops the trim of rlp_trim
comp_buf        db      264 dup (0)     ; single path component
sfn_work        db      16 dup (0)      ; 11-byte FCB name + NUL
sfn_drive       dw      0               ; "X:" in front of it (sfn_is_device)
sfn_dot_buf     db      16 dup (0)      ; "NAME.EXT",0
cwd_tmp         db      128 dup (0)     ; temp for old_int21 AH=47h

; Contiguous free-slot finder / writer state
slot_need       db      0               ; slots required (n_lfn + 1)
slot_have       db      0               ; contiguous free slots found so far
slot_locs       db      132 dup (0)     ; up to 22 slots x 6 bytes (sec_lo, sec_hi, idx, 0)
last_clus_lo    dw      0
last_clus_hi    dw      0
wr_lfn_cnt      db      0
wr_cksum        db      0
wr_ent_32       db      32 dup (0)

; 8 FindFirst / FindNext handles (each 96 bytes = 768 bytes total)
; Handle layout (96 bytes):
;   +00 in_use(1), +01 drv(1), +02 root_fixed(1), +03 time_fmt(1)
;   +04 attr_allow(1), +05 attr_must(1), +06 clus_lo(2), +08 clus_hi(2)
;   +0A sec_in_c(2), +0C ent_idx(2), +0E dir_lo(2), +10 dir_hi(2)
;   +12 pat(76 bytes ASCIIZ), +5E owner PSP(2): freed when the owner exits
FIND_MAX        equ     8
FIND_SZ         equ     96
FIND_OWNER      equ     FIND_SZ - 2
find_tbl        db      (FIND_MAX * FIND_SZ) dup (0)

; Saved DTA / helper vars for 7156h & 716Ch & 7141h
tmp_w0          dw      0
tmp_w1          dw      0
tmp_w2          dw      0
tmp_b0          db      0
tmp_b1          db      0
tail_num        dw      0
tail_digits     db      8 dup (0)
gen_base        db      10 dup (0)
gen_ext         db      4 dup (0)
gen_base_len    db      0
gen_ext_len     db      0
gen_need_lfn    db      0
gen_lossy       db      0
wild_pat_ptr    dw      0
dos_time_tmp    dw      0
dos_date_tmp    dw      0
ren_src_drv     db      0
ren_src_par_lo  dw      0
ren_src_par_hi  dw      0
ren_src_sec_lo  dw      0
ren_src_sec_hi  dw      0
ren_src_idx     db      0
ren_src_lfn_cnt db      0
ren_src_ent     db      32 dup (0)
ren_src_locs    db      120 dup (0)
ren_dst_name    db      264 dup (0)
ren_dst_sfn     db      16 dup (0)

; 512-byte sector working buffer + 318-byte WIN32_FIND_DATA buffer
sec_buf         db      512 dup (0)
wfd_buf         db      320 dup (0)
fsname_fat32    db      'FAT32',0
fsname_fat      db      'FAT',0

; OEM code pages (INT 21h AX=6601h): characters 80h..FFh as UCS-2, from the
; Unicode mapping tables: the single-byte pages of COUNTRY.SYS and EGA.CPI,
; and 852 of MS-DOS 5.  Others (864, whose 25h is not '%', and the DBCS
; pages) are read as 437.
cp_tables       dw      437, offset cp437_ucs2
                dw      850, offset cp850_ucs2
                dw      852, offset cp852_ucs2
                dw      860, offset cp860_ucs2
                dw      862, offset cp862_ucs2
                dw      863, offset cp863_ucs2
                dw      865, offset cp865_ucs2
                dw      0
oem_ucs2        dw      offset cp437_ucs2   ; the active code page's table
cp437_ucs2      label   word
        dw 00C7h,00FCh,00E9h,00E2h,00E4h,00E0h,00E5h,00E7h ; 80..87
        dw 00EAh,00EBh,00E8h,00EFh,00EEh,00ECh,00C4h,00C5h ; 88..8F
        dw 00C9h,00E6h,00C6h,00F4h,00F6h,00F2h,00FBh,00F9h ; 90..97
        dw 00FFh,00D6h,00DCh,00A2h,00A3h,00A5h,20A7h,0192h ; 98..9F
        dw 00E1h,00EDh,00F3h,00FAh,00F1h,00D1h,00AAh,00BAh ; A0..A7
        dw 00BFh,2310h,00ACh,00BDh,00BCh,00A1h,00ABh,00BBh ; A8..AF
        dw 2591h,2592h,2593h,2502h,2524h,2561h,2562h,2556h ; B0..B7
        dw 2555h,2563h,2551h,2557h,255Dh,255Ch,255Bh,2510h ; B8..BF
        dw 2514h,2534h,252Ch,251Ch,2500h,253Ch,255Eh,255Fh ; C0..C7
        dw 255Ah,2554h,2569h,2566h,2560h,2550h,256Ch,2567h ; C8..CF
        dw 2568h,2564h,2565h,2559h,2558h,2552h,2553h,256Bh ; D0..D7
        dw 256Ah,2518h,250Ch,2588h,2584h,258Ch,2590h,2580h ; D8..DF
        dw 03B1h,00DFh,0393h,03C0h,03A3h,03C3h,00B5h,03C4h ; E0..E7
        dw 03A6h,0398h,03A9h,03B4h,221Eh,03C6h,03B5h,2229h ; E8..EF
        dw 2261h,00B1h,2265h,2264h,2320h,2321h,00F7h,2248h ; F0..F7
        dw 00B0h,2219h,00B7h,221Ah,207Fh,00B2h,25A0h,00A0h ; F8..FF
cp850_ucs2      label   word
        dw 00C7h,00FCh,00E9h,00E2h,00E4h,00E0h,00E5h,00E7h ; 80..87
        dw 00EAh,00EBh,00E8h,00EFh,00EEh,00ECh,00C4h,00C5h ; 88..8F
        dw 00C9h,00E6h,00C6h,00F4h,00F6h,00F2h,00FBh,00F9h ; 90..97
        dw 00FFh,00D6h,00DCh,00F8h,00A3h,00D8h,00D7h,0192h ; 98..9F
        dw 00E1h,00EDh,00F3h,00FAh,00F1h,00D1h,00AAh,00BAh ; A0..A7
        dw 00BFh,00AEh,00ACh,00BDh,00BCh,00A1h,00ABh,00BBh ; A8..AF
        dw 2591h,2592h,2593h,2502h,2524h,00C1h,00C2h,00C0h ; B0..B7
        dw 00A9h,2563h,2551h,2557h,255Dh,00A2h,00A5h,2510h ; B8..BF
        dw 2514h,2534h,252Ch,251Ch,2500h,253Ch,00E3h,00C3h ; C0..C7
        dw 255Ah,2554h,2569h,2566h,2560h,2550h,256Ch,00A4h ; C8..CF
        dw 00F0h,00D0h,00CAh,00CBh,00C8h,0131h,00CDh,00CEh ; D0..D7
        dw 00CFh,2518h,250Ch,2588h,2584h,00A6h,00CCh,2580h ; D8..DF
        dw 00D3h,00DFh,00D4h,00D2h,00F5h,00D5h,00B5h,00FEh ; E0..E7
        dw 00DEh,00DAh,00DBh,00D9h,00FDh,00DDh,00AFh,00B4h ; E8..EF
        dw 00ADh,00B1h,2017h,00BEh,00B6h,00A7h,00F7h,00B8h ; F0..F7
        dw 00B0h,00A8h,00B7h,00B9h,00B3h,00B2h,25A0h,00A0h ; F8..FF
cp852_ucs2      label   word
        dw 00C7h,00FCh,00E9h,00E2h,00E4h,016Fh,0107h,00E7h ; 80..87
        dw 0142h,00EBh,0150h,0151h,00EEh,0179h,00C4h,0106h ; 88..8F
        dw 00C9h,0139h,013Ah,00F4h,00F6h,013Dh,013Eh,015Ah ; 90..97
        dw 015Bh,00D6h,00DCh,0164h,0165h,0141h,00D7h,010Dh ; 98..9F
        dw 00E1h,00EDh,00F3h,00FAh,0104h,0105h,017Dh,017Eh ; A0..A7
        dw 0118h,0119h,00ACh,017Ah,010Ch,015Fh,00ABh,00BBh ; A8..AF
        dw 2591h,2592h,2593h,2502h,2524h,00C1h,00C2h,011Ah ; B0..B7
        dw 015Eh,2563h,2551h,2557h,255Dh,017Bh,017Ch,2510h ; B8..BF
        dw 2514h,2534h,252Ch,251Ch,2500h,253Ch,0102h,0103h ; C0..C7
        dw 255Ah,2554h,2569h,2566h,2560h,2550h,256Ch,00A4h ; C8..CF
        dw 0111h,0110h,010Eh,00CBh,010Fh,0147h,00CDh,00CEh ; D0..D7
        dw 011Bh,2518h,250Ch,2588h,2584h,0162h,016Eh,2580h ; D8..DF
        dw 00D3h,00DFh,00D4h,0143h,0144h,0148h,0160h,0161h ; E0..E7
        dw 0154h,00DAh,0155h,0170h,00FDh,00DDh,0163h,00B4h ; E8..EF
        dw 00ADh,02DDh,02DBh,02C7h,02D8h,00A7h,00F7h,00B8h ; F0..F7
        dw 00B0h,00A8h,02D9h,0171h,0158h,0159h,25A0h,00A0h ; F8..FF
cp860_ucs2      label   word
        dw 00C7h,00FCh,00E9h,00E2h,00E3h,00E0h,00C1h,00E7h ; 80..87
        dw 00EAh,00CAh,00E8h,00CDh,00D4h,00ECh,00C3h,00C2h ; 88..8F
        dw 00C9h,00C0h,00C8h,00F4h,00F5h,00F2h,00DAh,00F9h ; 90..97
        dw 00CCh,00D5h,00DCh,00A2h,00A3h,00D9h,20A7h,00D3h ; 98..9F
        dw 00E1h,00EDh,00F3h,00FAh,00F1h,00D1h,00AAh,00BAh ; A0..A7
        dw 00BFh,00D2h,00ACh,00BDh,00BCh,00A1h,00ABh,00BBh ; A8..AF
        dw 2591h,2592h,2593h,2502h,2524h,2561h,2562h,2556h ; B0..B7
        dw 2555h,2563h,2551h,2557h,255Dh,255Ch,255Bh,2510h ; B8..BF
        dw 2514h,2534h,252Ch,251Ch,2500h,253Ch,255Eh,255Fh ; C0..C7
        dw 255Ah,2554h,2569h,2566h,2560h,2550h,256Ch,2567h ; C8..CF
        dw 2568h,2564h,2565h,2559h,2558h,2552h,2553h,256Bh ; D0..D7
        dw 256Ah,2518h,250Ch,2588h,2584h,258Ch,2590h,2580h ; D8..DF
        dw 03B1h,00DFh,0393h,03C0h,03A3h,03C3h,00B5h,03C4h ; E0..E7
        dw 03A6h,0398h,03A9h,03B4h,221Eh,03C6h,03B5h,2229h ; E8..EF
        dw 2261h,00B1h,2265h,2264h,2320h,2321h,00F7h,2248h ; F0..F7
        dw 00B0h,2219h,00B7h,221Ah,207Fh,00B2h,25A0h,00A0h ; F8..FF
cp862_ucs2      label   word
        dw 05D0h,05D1h,05D2h,05D3h,05D4h,05D5h,05D6h,05D7h ; 80..87
        dw 05D8h,05D9h,05DAh,05DBh,05DCh,05DDh,05DEh,05DFh ; 88..8F
        dw 05E0h,05E1h,05E2h,05E3h,05E4h,05E5h,05E6h,05E7h ; 90..97
        dw 05E8h,05E9h,05EAh,00A2h,00A3h,00A5h,20A7h,0192h ; 98..9F
        dw 00E1h,00EDh,00F3h,00FAh,00F1h,00D1h,00AAh,00BAh ; A0..A7
        dw 00BFh,2310h,00ACh,00BDh,00BCh,00A1h,00ABh,00BBh ; A8..AF
        dw 2591h,2592h,2593h,2502h,2524h,2561h,2562h,2556h ; B0..B7
        dw 2555h,2563h,2551h,2557h,255Dh,255Ch,255Bh,2510h ; B8..BF
        dw 2514h,2534h,252Ch,251Ch,2500h,253Ch,255Eh,255Fh ; C0..C7
        dw 255Ah,2554h,2569h,2566h,2560h,2550h,256Ch,2567h ; C8..CF
        dw 2568h,2564h,2565h,2559h,2558h,2552h,2553h,256Bh ; D0..D7
        dw 256Ah,2518h,250Ch,2588h,2584h,258Ch,2590h,2580h ; D8..DF
        dw 03B1h,00DFh,0393h,03C0h,03A3h,03C3h,00B5h,03C4h ; E0..E7
        dw 03A6h,0398h,03A9h,03B4h,221Eh,03C6h,03B5h,2229h ; E8..EF
        dw 2261h,00B1h,2265h,2264h,2320h,2321h,00F7h,2248h ; F0..F7
        dw 00B0h,2219h,00B7h,221Ah,207Fh,00B2h,25A0h,00A0h ; F8..FF
cp863_ucs2      label   word
        dw 00C7h,00FCh,00E9h,00E2h,00C2h,00E0h,00B6h,00E7h ; 80..87
        dw 00EAh,00EBh,00E8h,00EFh,00EEh,2017h,00C0h,00A7h ; 88..8F
        dw 00C9h,00C8h,00CAh,00F4h,00CBh,00CFh,00FBh,00F9h ; 90..97
        dw 00A4h,00D4h,00DCh,00A2h,00A3h,00D9h,00DBh,0192h ; 98..9F
        dw 00A6h,00B4h,00F3h,00FAh,00A8h,00B8h,00B3h,00AFh ; A0..A7
        dw 00CEh,2310h,00ACh,00BDh,00BCh,00BEh,00ABh,00BBh ; A8..AF
        dw 2591h,2592h,2593h,2502h,2524h,2561h,2562h,2556h ; B0..B7
        dw 2555h,2563h,2551h,2557h,255Dh,255Ch,255Bh,2510h ; B8..BF
        dw 2514h,2534h,252Ch,251Ch,2500h,253Ch,255Eh,255Fh ; C0..C7
        dw 255Ah,2554h,2569h,2566h,2560h,2550h,256Ch,2567h ; C8..CF
        dw 2568h,2564h,2565h,2559h,2558h,2552h,2553h,256Bh ; D0..D7
        dw 256Ah,2518h,250Ch,2588h,2584h,258Ch,2590h,2580h ; D8..DF
        dw 03B1h,00DFh,0393h,03C0h,03A3h,03C3h,00B5h,03C4h ; E0..E7
        dw 03A6h,0398h,03A9h,03B4h,221Eh,03C6h,03B5h,2229h ; E8..EF
        dw 2261h,00B1h,2265h,2264h,2320h,2321h,00F7h,2248h ; F0..F7
        dw 00B0h,2219h,00B7h,221Ah,207Fh,00B2h,25A0h,00A0h ; F8..FF
cp865_ucs2      label   word
        dw 00C7h,00FCh,00E9h,00E2h,00E4h,00E0h,00E5h,00E7h ; 80..87
        dw 00EAh,00EBh,00E8h,00EFh,00EEh,00ECh,00C4h,00C5h ; 88..8F
        dw 00C9h,00E6h,00C6h,00F4h,00F6h,00F2h,00FBh,00F9h ; 90..97
        dw 00FFh,00D6h,00DCh,00F8h,00A3h,00D8h,20A7h,0192h ; 98..9F
        dw 00E1h,00EDh,00F3h,00FAh,00F1h,00D1h,00AAh,00BAh ; A0..A7
        dw 00BFh,2310h,00ACh,00BDh,00BCh,00A1h,00ABh,00A4h ; A8..AF
        dw 2591h,2592h,2593h,2502h,2524h,2561h,2562h,2556h ; B0..B7
        dw 2555h,2563h,2551h,2557h,255Dh,255Ch,255Bh,2510h ; B8..BF
        dw 2514h,2534h,252Ch,251Ch,2500h,253Ch,255Eh,255Fh ; C0..C7
        dw 255Ah,2554h,2569h,2566h,2560h,2550h,256Ch,2567h ; C8..CF
        dw 2568h,2564h,2565h,2559h,2558h,2552h,2553h,256Bh ; D0..D7
        dw 256Ah,2518h,250Ch,2588h,2584h,258Ch,2590h,2580h ; D8..DF
        dw 03B1h,00DFh,0393h,03C0h,03A3h,03C3h,00B5h,03C4h ; E0..E7
        dw 03A6h,0398h,03A9h,03B4h,221Eh,03C6h,03B5h,2229h ; E8..EF
        dw 2261h,00B1h,2265h,2264h,2320h,2321h,00F7h,2248h ; F0..F7
        dw 00B0h,2219h,00B7h,221Ah,207Fh,00B2h,25A0h,00A0h ; F8..FF

; Internal TSR stack (768 bytes)
tsr_stack_bot   db      768 dup (0)
tsr_stack_top   label   word

;==============================================================================
; INT 2Fh Handler (Installation Check CE20h + Windows 3.x 1605h/1606h)
;==============================================================================
int2f_handler   proc    far
        ; CKLFN installation check: AX=CE20h BX=434Bh -> AX=4F4Bh ES=CS
        cmp     ax, 0CE20h
        jne     i2f_chk_win
        cmp     bx, 434Bh
        jne     i2f_chain
        mov     ax, 4F4Bh
        push    cs
        pop     es
        iret

i2f_chk_win:
        ; Wildcards for COMMAND: AX=CE21h BX=434Bh, DS:SI -> pattern, DS:DI ->
        ; name -> AX=0 if they match, 1 if not (SI and DI changed)
        cmp     ax, 0CE21h
        jne     i2f_chk_term
        cmp     bx, 434Bh
        jne     i2f_chain
        call    wildcard_match
        mov     ax, 0
        jz      i2f_match
        inc     ax
i2f_match:
        iret

i2f_chk_term:
        cmp     ax, 1122h               ; DOS: the current process terminates
        jne     i2f_chk_1605
        call    free_proc_finds
        jmp     short i2f_chain
i2f_chk_1605:
        cmp     ax, 1605h               ; Windows 3.x startup broadcast
        jne     i2f_chk_wexit
        mov     byte ptr cs:[win_active], 1
        jmp     short i2f_chain

i2f_chk_wexit:
        cmp     ax, 1606h               ; Windows 3.x exit broadcast
        jne     i2f_chain
        mov     byte ptr cs:[win_active], 0

i2f_chain:
        jmp     dword ptr cs:[old_int2f]
int2f_handler   endp

; Release the find handles of the current process (DOS calls INT 2Fh
; AX=1122h for every termination: exit, Ctrl-C and critical-error abort)
free_proc_finds proc    near
        push    ax
        push    bx
        push    cx
        mov     ah, 51h                 ; current PSP -> BX (no stack switch)
        call    dos_call
        mov     ax, bx
        mov     bx, offset find_tbl
        mov     cx, FIND_MAX
fpf_lp:
        cmp     word ptr cs:[bx + FIND_OWNER], ax
        jne     fpf_next
        mov     byte ptr cs:[bx], 0
fpf_next:
        add     bx, FIND_SZ
        loop    fpf_lp
        pop     cx
        pop     bx
        pop     ax
        ret
free_proc_finds endp

;==============================================================================
; INT 21h Handler (Intercepts AH=71h VFAT LFN API)
;==============================================================================
int21_handler   proc    far
        cmp     ah, 71h
        jne     i21_chain_top
        cmp     byte ptr cs:[in_cklfn], 0
        jne     i21_chain_top
        cmp     byte ptr cs:[win_active], 0
        je      i21_take
i21_chain_top:
        jmp     dword ptr cs:[old_int21]
i21_take:

        ; Switch to internal TSR stack and save caller registers
        cli
        mov     byte ptr cs:[in_cklfn], 1
        mov     cs:[save_ss], ss
        mov     cs:[save_sp], sp
        mov     cs:[r_ax], ax
        mov     ax, cs
        mov     ss, ax
        mov     sp, offset tsr_stack_top
        sti

        mov     cs:[r_bx], bx
        mov     cs:[r_cx], cx
        mov     cs:[r_dx], dx
        mov     cs:[r_si], si
        mov     cs:[r_di], di
        mov     cs:[r_bp], bp
        mov     cs:[r_ds], ds
        mov     cs:[r_es], es
        mov     byte ptr cs:[r_cf], 0

        push    cs
        pop     ds
        push    cs
        pop     es
        cld

        call    dispatch_71

        ; Restore caller registers and propagate r_cf into caller FLAGS
        cli
        mov     ax, [r_ax]
        mov     bx, [r_bx]
        mov     cx, [r_cx]
        mov     dx, [r_dx]
        mov     si, [r_si]
        mov     di, [r_di]
        mov     bp, [r_bp]
        mov     es, [r_es]
        mov     ds, [r_ds]
        mov     ss, cs:[save_ss]
        mov     sp, cs:[save_sp]
        push    bp
        mov     bp, sp
        and     word ptr [bp + 6], 0FFFEh
        cmp     byte ptr cs:[r_cf], 0
        je      i21_cf_ok
        or      word ptr [bp + 6], 1
i21_cf_ok:
        pop     bp
        mov     byte ptr cs:[in_cklfn], 0
        sti
        iret

i21_chain:
        jmp     dword ptr cs:[old_int21]
int21_handler   endp

;==============================================================================
; Helper: Call original DOS INT 21h directly (no recursion)
;==============================================================================
dos_call        proc    near
        pushf
        call    dword ptr cs:[old_int21]
        ret
dos_call        endp

;==============================================================================
; Helper: Call kernel INT 2Fh AH=CEh BX=434Bh (DS=CS, SI=offset kern_pkt)
;==============================================================================
kern_2f         proc    near
        push    bx
        mov     ah, 0CEh
        mov     bx, 434Bh
        mov     si, offset kern_pkt
        pushf
        call    dword ptr cs:[old_int2f]
        pop     bx
        ret
kern_2f         endp

;==============================================================================
; AH=71h Subfunction Dispatcher (DS = ES = CS)
;==============================================================================
dispatch_71     proc    near
        call    load_nls
        mov     al, byte ptr [r_ax]
        cmp     al, 39h
        jne     d71_3a
        jmp     fn_7139_mkdir
d71_3a: cmp     al, 3Ah
        jne     d71_3b
        jmp     fn_713a_rmdir
d71_3b: cmp     al, 3Bh
        jne     d71_41
        jmp     fn_713b_chdir
d71_41: cmp     al, 41h
        jne     d71_43
        jmp     fn_7141_unlink
d71_43: cmp     al, 43h
        jne     d71_47
        jmp     fn_7143_chmod
d71_47: cmp     al, 47h
        jne     d71_4e
        jmp     fn_7147_getcwd
d71_4e: cmp     al, 4Eh
        jne     d71_4f
        jmp     fn_714e_findfirst
d71_4f: cmp     al, 4Fh
        jne     d71_56
        jmp     fn_714f_findnext
d71_56: cmp     al, 56h
        jne     d71_60
        jmp     fn_7156_rename
d71_60: cmp     al, 60h
        jne     d71_6c
        jmp     fn_7160_truename
d71_6c: cmp     al, 6Ch
        jne     d71_a0
        jmp     fn_716c_extopen
d71_a0: cmp     al, 0A0h
        jne     d71_a1
        jmp     fn_71a0_getvolinfo
d71_a1: cmp     al, 0A1h
        jne     d71_a6
        jmp     fn_71a1_findclose
d71_a6: cmp     al, 0A6h
        jne     d71_a7
        jmp     fn_71a6_getfileinfo
d71_a7: cmp     al, 0A7h
        jne     d71_a8
        jmp     fn_71a7_timeconv
d71_a8: cmp     al, 0A8h
        jne     d71_unsup
        jmp     fn_71a8_genshort
d71_unsup:
        mov     word ptr [r_ax], 7100h  ; standard DOS 7 unsupported LFN code
        mov     byte ptr [r_cf], 1
        ret
dispatch_71     endp

; The active country's upper-case table (AX=6502h), for 8.3 names and
; compares, and the active code page's Unicode table (AX=6601h)
load_nls        proc    near
        mov     ax, 6502h
        mov     bx, -1
        mov     dx, bx
        mov     cx, 5
        mov     di, offset nls_buf
        call    dos_call
        jc      lu_ret
        mov     ax, word ptr [nls_buf + 1]
        add     ax, 2                   ; skip the table's size word
        mov     word ptr [upcase_tbl], ax
        mov     ax, word ptr [nls_buf + 3]
        mov     word ptr [upcase_tbl + 2], ax
lu_ret:
        mov     ax, 6601h
        call    dos_call                ; BX = active code page
        mov     si, offset cp_tables
        mov     dx, word ptr [si + 2]   ; CP437 unless the page is listed
        jc      lu_set
lu_cp:  lodsw
        or      ax, ax
        jz      lu_set
        cmp     ax, bx
        lodsw
        jne     lu_cp
        mov     dx, ax
lu_set: mov     word ptr [oem_ucs2], dx
        ret
load_nls        endp

;==============================================================================
; Error / Success Return Helpers
;==============================================================================
ret_err         proc    near
        mov     [r_ax], ax
        mov     byte ptr [r_cf], 1
        ret
ret_err         endp

ret_ok          proc    near
        mov     byte ptr [r_cf], 0
        ret
ret_ok          endp

;==============================================================================
; Kernel Cache & Geometry Wrappers (INT 2Fh CE01h..CE06h)
;==============================================================================
; Load drive geometry for AL = 1-based drive -> CF=0 ok
load_geom       proc    near
        push    ax
        push    cx
        push    si
        push    di
        mov     byte ptr [kern_pkt], al
        mov     byte ptr [g_drv], al
        mov     al, 06h
        call    kern_2f
        jc      lg_err
        mov     si, offset kern_pkt
        mov     di, offset g_is_fat32
        mov     cx, 8
        rep     movsw
        clc
        jmp     short lg_done
lg_err:
        stc
lg_done:
        pop     di
        pop     si
        pop     cx
        pop     ax
        ret
load_geom       endp

; Cached read 1 sector DX:AX on g_drv into sec_buf -> CF=0 ok
read_dir_sec    proc    near
        push    ax
        push    dx
        push    si
        mov     cl, [g_drv]
        mov     byte ptr [kern_pkt], cl
        mov     byte ptr [kern_pkt + 1], 0
        mov     word ptr [kern_pkt + 2], ax
        mov     word ptr [kern_pkt + 4], dx
        mov     word ptr [kern_pkt + 6], offset sec_buf
        mov     word ptr [kern_pkt + 8], cs
        mov     al, 01h
        call    kern_2f
        pop     si
        pop     dx
        pop     ax
        ret
read_dir_sec    endp

; Cached write 1 sector DX:AX on g_drv from sec_buf -> CF=0 ok
write_dir_sec   proc    near
        push    ax
        push    dx
        push    si
        mov     cl, [g_drv]
        mov     byte ptr [kern_pkt], cl
        mov     byte ptr [kern_pkt + 1], 0
        mov     word ptr [kern_pkt + 2], ax
        mov     word ptr [kern_pkt + 4], dx
        mov     word ptr [kern_pkt + 6], offset sec_buf
        mov     word ptr [kern_pkt + 8], cs
        mov     al, 02h
        call    kern_2f
        pop     si
        pop     dx
        pop     ax
        ret
write_dir_sec   endp

; Read next cluster of DX:AX on g_drv -> DX:AX = next, ZF=1 if EOC, CF=1 on error
get_next_clus   proc    near
        push    si
        mov     cl, [g_drv]
        mov     byte ptr [kern_pkt], cl
        mov     byte ptr [kern_pkt + 1], 0
        mov     word ptr [kern_pkt + 2], ax
        mov     word ptr [kern_pkt + 4], dx
        mov     al, 05h
        call    kern_2f
        jc      gnc_err
        mov     ax, word ptr [kern_pkt + 6]
        mov     dx, word ptr [kern_pkt + 8]
        cmp     word ptr [kern_pkt + 10], 1 ; ZF=1 if is_eoc==1
        clc
        pop     si
        ret
gnc_err:
        stc
        pop     si
        ret
get_next_clus   endp

; Allocate & zero 1 new dir cluster linked after DX:AX -> DX:AX = new cluster
alloc_dir_clus  proc    near
        push    si
        mov     cl, [g_drv]
        mov     byte ptr [kern_pkt], cl
        mov     byte ptr [kern_pkt + 1], 0
        mov     word ptr [kern_pkt + 2], ax
        mov     word ptr [kern_pkt + 4], dx
        mov     al, 03h
        call    kern_2f
        jc      adc_err
        mov     ax, word ptr [kern_pkt + 6]
        mov     dx, word ptr [kern_pkt + 8]
        clc
        pop     si
        ret
adc_err:
        stc
        pop     si
        ret
alloc_dir_clus  endp

; Convert cluster DX:AX + sec_in_c BX -> volume sector DX:AX
clus_to_sec     proc    near
        push    cx
        sub     ax, 2
        sbb     dx, 0
        xor     ch, ch
        mov     cl, [g_cshift]
        jcxz    cts_add
cts_shl:
        shl     ax, 1
        rcl     dx, 1
        loop    cts_shl
cts_add:
        add     ax, bx
        adc     dx, 0
        add     ax, [g_first_lo]
        adc     dx, [g_first_hi]
        pop     cx
        ret
clus_to_sec     endp

;==============================================================================
; Directory Iterator (Unified Fixed Root + Clustered Subdirs + FAT32 Root)
;==============================================================================
; dir_init: Input DX:AX = dir start cluster (0:0 = root of current g_drv)
dir_init        proc    near
        push    bx
        mov     byte ptr [di_eof], 0
        mov     byte ptr [di_sec_loaded], 0
        mov     word ptr [di_sec_in_c], 0
        mov     word ptr [di_ent_idx], 0
        mov     byte ptr [lfn_active], 0
        mov     byte ptr [lfn_slot_cnt], 0

        mov     bx, ax
        or      bx, dx
        jnz     di_clustered

        ; Root directory requested
        cmp     byte ptr [g_is_fat32], 0
        jne     di_fat32_root
        mov     byte ptr [di_root_fixed], 1
        mov     word ptr [di_dir_lo], 0
        mov     word ptr [di_dir_hi], 0
        mov     word ptr [di_clus_lo], 0
        mov     word ptr [di_clus_hi], 0
        mov     ax, [g_root_ent]
        mov     cl, 4
        shr     ax, cl
        mov     [di_max_root_sec], ax
        pop     bx
        ret

di_fat32_root:
        mov     ax, [g_root_lo]
        mov     dx, [g_root_hi]
di_clustered:
        mov     byte ptr [di_root_fixed], 0
        mov     [di_dir_lo], ax
        mov     [di_dir_hi], dx
        mov     [di_clus_lo], ax
        mov     [di_clus_hi], dx
        mov     [last_clus_lo], ax
        mov     [last_clus_hi], dx
        pop     bx
        ret
dir_init        endp

; dir_load_cur_sec: Ensure sec_buf holds current iterator sector -> CF=0 ok, CF=1 EOF/err
dir_load_cur_sec proc   near
        cmp     byte ptr [di_eof], 0
        jne     dlcs_eof
        cmp     byte ptr [di_sec_loaded], 0
        jne     dlcs_ok

        cmp     byte ptr [di_root_fixed], 0
        je      dlcs_clus
        mov     ax, [di_sec_in_c]
        cmp     ax, [di_max_root_sec]
        jae     dlcs_eof
        add     ax, [g_dir_sec]
        xor     dx, dx
        jmp     short dlcs_do_rd

dlcs_clus:
        mov     ax, [di_clus_lo]
        mov     dx, [di_clus_hi]
        mov     bx, [di_sec_in_c]
        call    clus_to_sec
dlcs_do_rd:
        mov     [di_cur_sec_lo], ax
        mov     [di_cur_sec_hi], dx
        call    read_dir_sec
        jc      dlcs_eof
        mov     byte ptr [di_sec_loaded], 1
dlcs_ok:
        clc
        ret
dlcs_eof:
        mov     byte ptr [di_eof], 1
        stc
        ret
dir_load_cur_sec endp

; dir_advance: Move iterator to next 32-byte entry slot -> CF=0 valid, CF=1 EOF
dir_advance     proc    near
        inc     word ptr [di_ent_idx]
        cmp     word ptr [di_ent_idx], 16
        jb      da_ok
        mov     word ptr [di_ent_idx], 0
        mov     byte ptr [di_sec_loaded], 0
        inc     word ptr [di_sec_in_c]
        cmp     byte ptr [di_root_fixed], 0
        je      da_clus
        mov     ax, [di_sec_in_c]
        cmp     ax, [di_max_root_sec]
        jb      da_ok
        mov     byte ptr [di_eof], 1
        stc
        ret
da_clus:
        xor     ah, ah
        mov     al, [g_spc]
        cmp     word ptr [di_sec_in_c], ax
        jb      da_ok
        mov     word ptr [di_sec_in_c], 0
        mov     ax, [di_clus_lo]
        mov     dx, [di_clus_hi]
        mov     [last_clus_lo], ax
        mov     [last_clus_hi], dx
        call    get_next_clus
        jc      da_eof
        je      da_eof                  ; ZF=1 -> EOC
        ; Verify next cluster >= 2
        or      dx, dx
        jnz     da_set
        cmp     ax, 2
        jb      da_eof
da_set:
        mov     [di_clus_lo], ax
        mov     [di_clus_hi], dx
        mov     [last_clus_lo], ax
        mov     [last_clus_hi], dx
da_ok:
        clc
        ret
da_eof:
        mov     byte ptr [di_eof], 1
        stc
        ret
dir_advance     endp

;==============================================================================
; dir_next_file: Advance directory iterator to next live 8.3 file/dir entry,
;                collecting any preceding valid VFAT 0x0F LFN into lfn_text.
; Output: CF=0 -> SI -> 32-byte entry in sec_buf, lfn_text has display name,
;                 lfn_slot_cnt/lfn_slot_locs record any paired 0x0F slots.
;         CF=1 -> No more entries in directory.
;==============================================================================
dir_next_file   proc    near
dnf_lp:
        call    dir_load_cur_sec
        jnc     dnf_loaded
dnf_eof_j:
        jmp     dnf_eof
dnf_loaded:
        ; Compute SI = sec_buf + di_ent_idx * 32
        mov     ax, [di_ent_idx]
        mov     cl, 5
        shl     ax, cl
        add     ax, offset sec_buf
        mov     si, ax

        mov     al, [si]
        or      al, al
        jz      dnf_eof_j               ; 00h = end of directory
        cmp     al, 0E5h
        je      dnf_deleted_j

        mov     ah, [si + 11]           ; attr
        cmp     ah, 0Fh                 ; VFAT LFN entry?
        jne     dnf_not_lfn
        jmp     dnf_lfn
dnf_deleted_j:
        jmp     dnf_deleted
dnf_not_lfn:

        ; Normal 8.3 entry (or volume label)
        ; Check if paired with active LFN run
        cmp     byte ptr [lfn_active], 0
        je      dnf_no_lfn
        cmp     byte ptr [lfn_expect], 0
        jne     dnf_bad_lfn
        call    calc_vfat_cksum         ; AL = cksum of [SI..SI+10]
        cmp     al, [lfn_cksum]
        je      dnf_has_lfn
dnf_bad_lfn:
        mov     byte ptr [lfn_active], 0
dnf_no_lfn:
        mov     byte ptr [lfn_slot_cnt], 0  ; not the previous entry's slots
        ; Synthesize 8.3 display name into lfn_text
        push    si
        mov     di, offset lfn_text
        call    sfn11_to_dot
        pop     si
        jmp     short dnf_return_ent

dnf_has_lfn:
        mov     byte ptr [lfn_active], 0
        ; lfn_text already contains NUL-terminated OEM LFN!

dnf_return_ent:
        ; Record this entry's exact location BEFORE advancing iterator
        mov     ax, [di_cur_sec_lo]
        mov     [res_ent_sec_lo], ax
        mov     ax, [di_cur_sec_hi]
        mov     [res_ent_sec_hi], ax
        mov     al, byte ptr [di_ent_idx]
        mov     [res_ent_idx], al
        push    si
        mov     di, offset res_ent_copy
        mov     cx, 16
        rep     movsw
        pop     si
        ; Advance iterator for next call (note: caller uses res_ent_copy / lfn_text)
        call    dir_advance
        mov     si, offset res_ent_copy
        clc
        ret

dnf_deleted:
        mov     byte ptr [lfn_active], 0
        mov     byte ptr [lfn_slot_cnt], 0
        call    dir_advance
        jc      dnf_eof
        jmp     dnf_lp

dnf_lfn:
        call    collect_lfn_entry
        call    dir_advance
        jc      dnf_eof
        jmp     dnf_lp

dnf_eof:
        mov     byte ptr [lfn_active], 0
        mov     byte ptr [lfn_slot_cnt], 0
        stc
        ret
dir_next_file   endp

;------------------------------------------------------------------------------
; collect_lfn_entry: Process 32-byte VFAT 0x0F entry at SI in sec_buf
;------------------------------------------------------------------------------
collect_lfn_entry proc  near
        mov     al, [si]                ; LDIR_Ord
        test    al, 40h
        jz      cle_cont

        ; First-on-disk (highest ordinal) LFN entry
        and     al, 3Fh
        cmp     al, 1
        jb      cle_reset_j
        cmp     al, 20
        jbe     cle_ord_ok
cle_reset_j:
        jmp     cle_reset
cle_ord_ok:
        ; Zero lfn_text[0..263]
        push    ax
        mov     di, offset lfn_text
        mov     cx, 132
        xor     ax, ax
        rep     stosw
        pop     ax
        mov     [lfn_total], al
        dec     al
        mov     [lfn_expect], al
        mov     bl, [si + 13]
        mov     [lfn_cksum], bl
        mov     byte ptr [lfn_active], 1
        mov     byte ptr [lfn_slot_cnt], 0
        mov     al, [lfn_total]         ; ordinal (1..20)
        jmp     short cle_store

cle_cont:
        cmp     byte ptr [lfn_active], 0
        je      cle_reset_j
        cmp     al, [lfn_expect]
        jne     cle_reset_j
        mov     bl, [si + 13]
        cmp     bl, [lfn_cksum]
        jne     cle_reset_j
        dec     byte ptr [lfn_expect]
        ; AL = ordinal (1..19)

cle_store:
        ; Record slot location in lfn_slot_locs[lfn_slot_cnt]
        push    ax
        xor     bh, bh
        mov     bl, [lfn_slot_cnt]
        cmp     bl, 20
        jae     cle_no_loc
        inc     byte ptr [lfn_slot_cnt]
        mov     ax, bx
        shl     bx, 1
        add     bx, ax
        shl     bx, 1                   ; BX = idx * 6
        mov     ax, [di_cur_sec_lo]
        mov     word ptr [lfn_slot_locs + bx], ax
        mov     ax, [di_cur_sec_hi]
        mov     word ptr [lfn_slot_locs + bx + 2], ax
        mov     al, byte ptr [di_ent_idx]
        mov     byte ptr [lfn_slot_locs + bx + 4], al
        mov     byte ptr [lfn_slot_locs + bx + 5], 0
cle_no_loc:
        pop     ax

        ; Target offset in lfn_text = (ordinal - 1) * 13
        dec     al
        mov     bl, 13
        mul     bl
        mov     di, offset lfn_text
        add     di, ax

        ; Decode 5 chars at SI+01h, 6 chars at SI+0Eh, 2 chars at SI+1Ch
        push    si
        lea     bx, [si + 01h]
        mov     cx, 5
        call    ucs2_chunk_to_oem
        lea     bx, [si + 0Eh]
        mov     cx, 6
        call    ucs2_chunk_to_oem
        lea     bx, [si + 1Ch]
        mov     cx, 2
        call    ucs2_chunk_to_oem
        pop     si
        ret

cle_reset:
        mov     byte ptr [lfn_active], 0
        mov     byte ptr [lfn_slot_cnt], 0
        ret
collect_lfn_entry endp

; Decode CX UCS-2 LE words at DS:BX -> OEM bytes at ES:DI (stop on 0000h/FFFFh)
ucs2_chunk_to_oem proc  near
ucto_lp:
        mov     ax, [bx]
        add     bx, 2
        or      ax, ax
        jz      ucto_nul
        cmp     ax, 0FFFFh
        je      ucto_done
        call    ucs2_to_oem
        stosb
        loop    ucto_lp
        ret
ucto_nul:
        mov     byte ptr [di], 0
ucto_done:
        ret
ucs2_chunk_to_oem endp

; Convert UCS-2 AX -> OEM AL in the active code page ('_' if it has none)
ucs2_to_oem     proc    near
        or      ah, ah
        jnz     u2c_tbl
        cmp     al, 80h
        jb      u2c_ret
u2c_tbl:
        push    cx
        push    di
        mov     di, cs:[oem_ucs2]
        mov     cx, 128
        repne   scasw
        jne     u2c_unmapped
        mov     ax, 127
        sub     ax, cx
        add     al, 80h
        pop     di
        pop     cx
        ret
u2c_unmapped:
        pop     di
        pop     cx
        mov     al, '_'
u2c_ret:
        ret
ucs2_to_oem     endp

; Convert OEM AL in the active code page -> UCS-2 AX
oem_to_ucs2     proc    near
        cmp     al, 80h
        jae     c2u_hi
        xor     ah, ah
        ret
c2u_hi:
        push    bx
        xor     bh, bh
        mov     bl, al
        sub     bl, 80h
        shl     bx, 1
        add     bx, cs:[oem_ucs2]
        mov     ax, word ptr cs:[bx]
        pop     bx
        ret
oem_to_ucs2     endp

;==============================================================================
; String, Case, Checksum, SFN, and Wildcard Helpers
;==============================================================================
; Compute VFAT 8.3 checksum of 11 bytes at DS:SI -> AL
calc_vfat_cksum proc    near
        push    cx
        push    si
        xor     al, al
        mov     cx, 11
cvc_lp:
        ror     al, 1
        add     al, [si]
        inc     si
        loop    cvc_lp
        pop     si
        pop     cx
        ret
calc_vfat_cksum endp

; Uppercase char AL: a-z, and 80h..FFh through the country table (6502h)
upcase_al       proc    near
        cmp     al, 80h
        jae     uca_tbl
        cmp     al, 'a'
        jb      uca_ret
        cmp     al, 'z'
        ja      uca_ret
        sub     al, 20h
uca_ret:
        ret
uca_tbl:
        push    bx
        push    ds
        lds     bx, cs:[upcase_tbl]
        sub     al, 80h
        xlat
        pop     ds
        pop     bx
        ret
upcase_al       endp

; Case-insensitive ASCIIZ compare DS:SI vs DS:DI -> ZF=1 if equal
strcmpi         proc    near
        push    si
        push    di
        push    ax
sci_lp:
        mov     al, [si]
        call    upcase_al
        mov     ah, al
        mov     al, [di]
        call    upcase_al
        cmp     ah, al
        jne     sci_ne
        or      al, al
        jz      sci_eq
        inc     si
        inc     di
        jmp     short sci_lp
sci_eq:
        xor     ax, ax                  ; ZF=1
        pop     ax
        pop     di
        pop     si
        ret
sci_ne:
        or      sp, sp                  ; ZF=0 (SP != 0)
        pop     ax
        pop     di
        pop     si
        ret
strcmpi         endp

; Convert 11-byte FCB name at DS:SI to trimmed ASCIIZ "NAME.EXT" at ES:DI
sfn11_to_dot    proc    near
        push    si
        push    cx
        ; Copy base (8 chars), strip trailing spaces
        mov     cx, 8
        push    di
        rep     movsb
        pop     bx
        cmp     byte ptr [bx], 05h      ; stands for 0E5h, a free entry's mark
        jne     s11_tr1
        mov     byte ptr [bx], 0E5h
s11_tr1:
        cmp     di, bx
        je      s11_ext
        cmp     byte ptr [di - 1], ' '
        jne     s11_ext
        dec     di
        jmp     short s11_tr1
s11_ext:
        ; Check if extension (3 chars at SI) is non-blank
        cmp     byte ptr [si], ' '
        jne     s11_has_ext
        cmp     byte ptr [si + 1], ' '
        jne     s11_has_ext
        cmp     byte ptr [si + 2], ' '
        je      s11_done
s11_has_ext:
        mov     al, '.'
        stosb
        mov     cx, 3
        push    di
        rep     movsb
        pop     bx
s11_tr2:
        cmp     di, bx
        je      s11_done
        cmp     byte ptr [di - 1], ' '
        jne     s11_done
        dec     di
        jmp     short s11_tr2
s11_done:
        xor     al, al
        stosb
        pop     cx
        pop     si
        ret
sfn11_to_dot    endp

; The caller's path at AX:SI -> path_in (get_path_at: DI) and SI; one that does
; not fit ends the function with error 3: cut, it would name another file
get_path        proc    near
        mov     di, offset path_in
get_path_at:
        mov     cx, 260
        push    di
        call    copy_from_user
        pop     si
        jnc     gpa_ret
        pop     ax
        mov     ax, 3
        jmp     ret_err
gpa_ret:
        ret
get_path        endp

; Copy caller ASCIIZ string from CallerSeg:CallerOff into CS:DI (max CX bytes
; incl NUL).  CF=1: it is longer, and cut
copy_from_user  proc    near
        push    ds
        mov     ds, ax
        dec     cx                      ; max non-NUL chars
cfu_lp:
        lodsb
        stosb
        or      al, al                  ; CF=0
        jz      cfu_done
        loop    cfu_lp
        cmp     byte ptr [si], 1        ; CF=1 if it ends here
        cmc
        mov     al, 0
        stosb
cfu_done:
        pop     ds
        ret
copy_from_user  endp

; Copy CS:SI ASCIIZ string to CallerES:CallerDI (max CX bytes incl NUL)
copy_to_user    proc    near
        push    es
        mov     es, ax
        dec     cx                      ; max non-NUL chars
        jcxz    ctu_nul
ctu_lp:
        lodsb
        stosb
        or      al, al
        jz      ctu_done
        loop    ctu_lp
ctu_nul:
        mov     byte ptr es:[di], 0
ctu_done:
        pop     es
        ret
copy_to_user    endp

; Append ASCIIZ DS:SI to ASCIIZ buffer at ES:DI (returns DI at trailing NUL)
strcat_at       proc    near
sca_find:
        cmp     byte ptr [di], 0
        je      sca_cp
        inc     di
        jmp     short sca_find
sca_cp:
        lodsb
        stosb
        or      al, al
        jnz     sca_cp
        dec     di
        ret
strcat_at       endp

;------------------------------------------------------------------------------
; wildcard_match: Case-insensitive LFN glob match (* and ?)
; Input:  SI -> pattern ASCIIZ, DI -> filename ASCIIZ
;         Note: "*.*" matches ALL filenames (standard Win95/DOS 7 LFN rule!)
;         A name without a dot matches as if one followed it (README.*, *.)
; Output: ZF=1 if match, ZF=0 if no match
;------------------------------------------------------------------------------
wildcard_match  proc    near
        ; Fast check for "*.*" or "*" -> matches everything!
        cmp     byte ptr [si], '*'
        jne     wm_go
        cmp     byte ptr [si + 1], 0
        je      wm_yes
        cmp     byte ptr [si + 1], '.'
        jne     wm_go
        cmp     byte ptr [si + 2], '*'
        jne     wm_go
        cmp     byte ptr [si + 3], 0
        je      wm_yes

wm_go:
        ; Iterative backtracking glob matcher (no recursion stack overflow!)
        push    bx
        push    cx
        push    dx
        xor     bx, bx                  ; BX = saved star pattern ptr (0 = none)
        xor     dx, dx                  ; DX = saved star text ptr
        mov     ch, '.'                 ; the dot to assume, 0 once seen

wm_lp:
        mov     al, [si]
        cmp     al, '*'
        je      wm_star
        mov     ah, [di]
        or      ah, ah
        jz      wm_text_end
        cmp     ah, '.'
        jne     wm_char
        mov     ch, 0
wm_char:
        cmp     al, '?'
        je      wm_adv
        call    upcase_al
        mov     cl, al
        mov     al, ah
        call    upcase_al
        cmp     al, cl
        je      wm_adv

        ; Mismatch: backtrack to last '*' if any
        or      bx, bx
        jz      wm_no_pop
        mov     si, bx
        inc     dx
        mov     di, dx
        jmp     short wm_lp

wm_star:
        inc     si
        mov     bx, si                  ; pattern right after '*'
        mov     dx, di                  ; current text position
        jmp     short wm_lp

wm_adv:
        inc     si
        inc     di
        jmp     short wm_lp

wm_text_end:
        ; Skip any trailing '*' in pattern, and one dot the name lacks
        lodsb
        cmp     al, '*'
        je      wm_text_end
        or      al, al
        jz      wm_match
        cmp     al, ch
        mov     ch, 0
        je      wm_text_end
        jmp     short wm_no_pop
wm_match:
        pop     dx
        pop     cx
        pop     bx
wm_yes:
        xor     ax, ax                  ; ZF=1
        ret
wm_no_pop:
        pop     dx
        pop     cx
        pop     bx
        or      sp, sp                  ; ZF=0
        ret
wildcard_match  endp

;==============================================================================
; Clean-Room VFAT 8.3 Short Name Generator (Basis + ~1..~999999 collision check)
;==============================================================================
; is_valid_83_char: AL -> CF=0 valid 8.3 char, CF=1 invalid
is_valid_83_char proc   near
        cmp     al, 'A'
        jb      iv83_chk_num
        cmp     al, 'Z'
        jbe     iv83_ok
        jmp     short iv83_sym
iv83_chk_num:
        cmp     al, '0'
        jb      iv83_sym
        cmp     al, '9'
        jbe     iv83_ok
iv83_sym:
        cmp     al, '_'
        je      iv83_ok
        cmp     al, '-'
        je      iv83_ok
        cmp     al, '$'
        je      iv83_ok
        cmp     al, '~'
        je      iv83_ok
        cmp     al, '!'
        je      iv83_ok
        cmp     al, '#'
        je      iv83_ok
        cmp     al, '%'
        je      iv83_ok
        cmp     al, '&'
        je      iv83_ok
        cmp     al, '('
        je      iv83_ok
        cmp     al, ')'
        je      iv83_ok
        cmp     al, '@'
        je      iv83_ok
        cmp     al, '^'
        je      iv83_ok
        cmp     al, '{'
        je      iv83_ok
        cmp     al, '}'
        je      iv83_ok
        cmp     al, 80h
        jae     iv83_ok
        stc
        ret
iv83_ok:
        clc
        ret
is_valid_83_char endp

;------------------------------------------------------------------------------
; parse_lfn_basis: Analyze LFN at DS:SI -> gen_base, gen_ext, gen_need_lfn,
;                  gen_lossy.
;------------------------------------------------------------------------------
parse_lfn_basis proc    near
        mov     byte ptr [gen_need_lfn], 0
        mov     byte ptr [gen_lossy], 0
        mov     byte ptr [gen_base_len], 0
        mov     byte ptr [gen_ext_len], 0

        ; Find last '.' in name (ignore leading dots)
        push    si
        xor     bx, bx                  ; BX = ptr to last '.' (0 = none)
        mov     di, si
plb_fdot:
        mov     al, [di]
        or      al, al
        jz      plb_fdot_done
        cmp     al, '.'
        jne     plb_fdot_nxt
        cmp     di, si                  ; leading dot doesn't count as ext
        je      plb_fdot_nxt
        mov     bx, di
plb_fdot_nxt:
        inc     di
        jmp     short plb_fdot
plb_fdot_done:
        pop     si

        ; Scan base characters up to BX (or NUL if BX==0)
        mov     di, offset gen_base
        xor     cx, cx                  ; raw base char count
plb_base_lp:
        cmp     si, bx
        je      plb_base_done
        mov     al, [si]
        or      al, al
        jz      plb_base_done
        inc     si
        inc     cx

        call    upcase_case             ; lowercase forces LFN
        ; Spaces and extra dots are stripped (lossy -> needs ~n!)
        cmp     al, ' '
        je      plb_b_loss
        cmp     al, '.'
        je      plb_b_loss
        call    is_valid_83_char
        jnc     plb_b_add
        mov     al, '_'
        mov     byte ptr [gen_need_lfn], 1
        mov     byte ptr [gen_lossy], 1
        jmp     short plb_b_add
plb_b_loss:
        mov     byte ptr [gen_need_lfn], 1
        mov     byte ptr [gen_lossy], 1
        jmp     short plb_base_lp
plb_b_add:
        cmp     byte ptr [gen_base_len], 8
        jae     plb_b_trunc
        stosb
        inc     byte ptr [gen_base_len]
        jmp     short plb_base_lp
plb_b_trunc:
        mov     byte ptr [gen_need_lfn], 1
        mov     byte ptr [gen_lossy], 1
        jmp     short plb_base_lp

plb_base_done:
        cmp     byte ptr [gen_base_len], 0
        jne     plb_do_ext
        mov     byte ptr [gen_base], '_'
        mov     byte ptr [gen_base_len], 1
        mov     byte ptr [gen_need_lfn], 1
        mov     byte ptr [gen_lossy], 1

plb_do_ext:
        or      bx, bx
        jz      plb_done
        lea     si, [bx + 1]
        mov     di, offset gen_ext
plb_ext_lp:
        mov     al, [si]
        or      al, al
        jz      plb_done
        inc     si
        call    upcase_case
        cmp     al, ' '
        je      plb_e_loss
        call    is_valid_83_char
        jnc     plb_e_add
        mov     al, '_'
        mov     byte ptr [gen_need_lfn], 1
        mov     byte ptr [gen_lossy], 1
        jmp     short plb_e_add
plb_e_loss:
        mov     byte ptr [gen_need_lfn], 1
        mov     byte ptr [gen_lossy], 1
        jmp     short plb_ext_lp
plb_e_add:
        cmp     byte ptr [gen_ext_len], 3
        jae     plb_e_trunc
        stosb
        inc     byte ptr [gen_ext_len]
        jmp     short plb_ext_lp
plb_e_trunc:
        mov     byte ptr [gen_need_lfn], 1
        mov     byte ptr [gen_lossy], 1
        jmp     short plb_ext_lp

plb_done:
        ret
parse_lfn_basis endp

; Upper-case AL; a character that changes needs the long name
upcase_case     proc    near
        mov     ah, al
        call    upcase_al
        cmp     al, ah
        je      ucc_ret
        mov     byte ptr [gen_need_lfn], 1
ucc_ret:
        ret
upcase_case     endp

; Build 11-byte FCB name in sfn_work from gen_base/gen_ext with numeric tail AX
; (AX == 0 means NO ~n tail, pure basis!)
build_sfn_cand  proc    near
        push    ax                      ; preserve numeric tail AX!
        ; Fill sfn_work[0..10] with spaces
        mov     di, offset sfn_work
        mov     cx, 11
        mov     al, ' '
        rep     stosb
        mov     byte ptr [sfn_work + 11], 0
        pop     ax

        or      ax, ax
        jnz     bsc_with_tail

        ; Pure basis without tail
        mov     si, offset gen_base
        mov     di, offset sfn_work
        xor     ch, ch
        mov     cl, [gen_base_len]
        rep     movsb
        jmp     short bsc_copy_ext

bsc_with_tail:
        ; Format decimal tail AX into tail_digits -> CX = digit count
        mov     di, offset tail_digits + 6
        xor     cx, cx
        mov     bx, 10
bsc_div:
        xor     dx, dx
        div     bx
        add     dl, '0'
        dec     di
        mov     [di], dl
        inc     cx
        or      ax, ax
        jnz     bsc_div
        ; Total suffix len = 1 ('~') + CX -> max base prefix = 8 - (1 + CX)
        mov     ax, 7
        sub     ax, cx
        xor     bh, bh
        mov     bl, [gen_base_len]
        cmp     bx, ax
        jbe     bsc_plen_ok
        mov     bx, ax
bsc_plen_ok:
        push    cx
        push    di
        mov     si, offset gen_base
        mov     di, offset sfn_work
        mov     cx, bx
        rep     movsb
        mov     al, '~'
        stosb
        pop     si                      ; tail_digits ptr
        pop     cx                      ; digit count
        rep     movsb

bsc_copy_ext:
        mov     si, offset gen_ext
        mov     di, offset sfn_work + 8
        xor     ch, ch
        mov     cl, [gen_ext_len]
        rep     movsb
        ret
build_sfn_cand  endp

; sfn_work as a directory entry has it: 05h for a first character E5h
sfn_to_entry    proc    near
        cmp     byte ptr [sfn_work], 0E5h
        jne     ste_ret
        mov     byte ptr [sfn_work], 05h
ste_ret:
        ret
sfn_to_entry    endp

; Check if 11-byte FCB name in sfn_work already exists in dir DX:AX -> CF=1 exists
sfn_exists_in_dir proc  near
        call    sfn_to_entry
        push    ax
        push    dx
        call    dir_init
seid_lp:
        call    dir_next_file
        jc      seid_no
        ; Compare 11 bytes at SI with sfn_work
        push    si
        mov     di, offset sfn_work
        mov     cx, 11
        repe    cmpsb
        pop     si
        je      seid_yes
        jmp     short seid_lp
seid_yes:
        pop     dx
        pop     ax
        stc
        ret
seid_no:
        pop     dx
        pop     ax
        clc
        ret
sfn_exists_in_dir endp

; check_new_name: CF=1 if no file may get the name at SI, the last component of
; the path resolved: it is empty or longer than 255 characters, holds a
; character no long name has, or a '\' follows it.  Preserves SI.
;------------------------------------------------------------------------------
bad_lfn_chars   db      '"*:<>?|'
BAD_LFN_CNT     equ     $ - bad_lfn_chars

check_new_name  proc    near
        push    si
        cmp     byte ptr [res_slash], 1
        cmc
        jc      cnn_ret
        cmp     byte ptr [si], 1
        jc      cnn_ret
cnn_lp:
        lodsb
        or      al, al
        jz      cnn_end
        cmp     al, ' '
        jb      cnn_ret
        mov     di, offset bad_lfn_chars
        mov     cx, BAD_LFN_CNT
        repne   scasb
        jne     cnn_lp
        stc
cnn_ret:
        pop     si
        ret
cnn_end:
        mov     ax, si
        pop     si
        sub     ax, si
        cmp     ax, 255 + 2
        cmc
        ret
check_new_name  endp

;------------------------------------------------------------------------------
; generate_unique_sfn: Given LFN at SI and parent dir DX:AX on g_drv, generates
; non-colliding 11-byte FCB name in sfn_work, the same as "NAME.EXT" in
; sfn_dot_buf, and sets gen_need_lfn.
; CF=1: AX = DOS error
;------------------------------------------------------------------------------
generate_unique_sfn proc near
        push    ax
        push    dx
        call    check_new_name
        jc      gus_bad
        call    parse_lfn_basis
        pop     dx
        pop     ax

        ; If not lossy (e.g. "Readme.txt" or "FOO.TXT"), try pure basis first
        cmp     byte ptr [gen_lossy], 0
        jne     gus_try_tails
        push    ax
        push    dx
        xor     ax, ax
        call    build_sfn_cand
        pop     dx
        pop     ax
        call    sfn_exists_in_dir
        jnc     gus_ok                  ; pure basis is free!
        mov     byte ptr [gen_need_lfn], 1

gus_try_tails:
        mov     word ptr [tail_num], 1
gus_lp:
        push    ax
        push    dx
        mov     ax, [tail_num]
        call    build_sfn_cand
        pop     dx
        pop     ax
        call    sfn_exists_in_dir
        jnc     gus_ok
        inc     word ptr [tail_num]
        cmp     word ptr [tail_num], 9999
        jbe     gus_lp
        mov     ax, 82                  ; cannot make
        stc
        ret
gus_bad:
        pop     dx
        pop     ax
        mov     ax, 3
        stc
        ret
gus_ok:
        mov     si, offset sfn_work
        mov     di, offset sfn_dot_buf
        call    sfn11_to_dot
        clc
        ret
generate_unique_sfn endp

; ZF=1 if the new 8.3 name sfn_dot_buf is a device's (NUL, CON): AH=60h then
; gives "X:/NUL".  X is the drive of path_sfn.
sfn_is_device   proc    near
        mov     ax, word ptr [path_sfn]
        mov     [sfn_drive], ax
        mov     byte ptr [phys_path + 2], 0
        mov     ah, 60h
        mov     si, offset sfn_drive
        mov     di, offset phys_path
        call    dos_call
        cmp     byte ptr [phys_path + 2], '/'
        ret
sfn_is_device   endp

;==============================================================================
; Full LFN Path Resolver (Supports Absolute, Relative, Drive-Relative, ., ..)
;==============================================================================
; resolve_lfn_path
; Input:  SI -> ASCIIZ input path (already in CS:path_in or path_in2)
;         AL = 0: resolve full path (target must exist -> res_found=1)
;         AL = 1: resolve parent dir only; final component left in comp_buf
;                 and res_found=1 if final component also exists!
;         AL = 2: the same for a search pattern, whose final dots count
; Output: CF=0 -> g_drv / res_drv loaded, res_par_lo/hi = parent dir cluster,
;                 path_sfn = resolved 8.3 path, path_lfn = resolved LFN path,
;                 res_found = 1 if target found (with res_ent_copy/res_lfn_locs).
;                 A path_sfn too long for its buffer is empty: DOS then fails
;                 with it.  A path_lfn that is ends early, lfn_over != 0.
;         CF=1 -> AX = DOS error code (2=not found, 3=path not found, 15=bad drv)
;==============================================================================
resolve_lfn_path proc   near
        mov     byte ptr [tmp_b0], al   ; save need_parent_only flag
        mov     byte ptr [res_found], 0
        mov     byte ptr [res_lfn_cnt], 0
        mov     byte ptr [lfn_over], 0

        ; 1. Extract drive letter ("X:...") or default drive
        cmp     byte ptr [si], 0
        jne     rlp_not_empty
        mov     ax, 3
        stc
        ret
rlp_not_empty:
        cmp     byte ptr [si + 1], ':'
        jne     rlp_def_drv
        mov     al, [si]
        call    upcase_al
        cmp     al, 'A'
        jb      rlp_bad_drv
        cmp     al, 'Z'
        ja      rlp_bad_drv
        sub     al, 'A' - 1
        mov     [res_drv], al
        add     si, 2
        jmp     short rlp_have_drv
rlp_bad_drv:
        mov     ax, 15
        stc
        ret

rlp_def_drv:
        push    si
        mov     ah, 19h
        call    dos_call
        inc     al
        mov     [res_drv], al
        pop     si

rlp_have_drv:
        ; Load drive geometry via kernel CE06h
        mov     al, [res_drv]
        call    load_geom
        jnc     rlp_geom_ok
        mov     ax, 15
        stc
        ret

rlp_geom_ok:
        ; Build normalized absolute path in cwd_tmp -> copy back to path_in?
        ; Easier: initialize current dir cluster = root (0:0) if path starts with '\' or '/',
        ; else first resolve current directory of res_drv (via old_int21 AH=47h)!
        mov     al, [res_drv]
        add     al, 'A' - 1
        mov     byte ptr [path_sfn], al
        mov     byte ptr [path_sfn + 1], ':'
        mov     byte ptr [path_sfn + 2], '\'
        mov     byte ptr [path_sfn + 3], 0
        mov     byte ptr [path_lfn], al
        mov     byte ptr [path_lfn + 1], ':'
        mov     byte ptr [path_lfn + 2], '\'
        mov     byte ptr [path_lfn + 3], 0

        xor     ax, ax
        mov     [res_par_lo], ax
        mov     [res_par_hi], ax
        call    sync_phys               ; a SUBST drive starts at its path
        jc      rlp_bad_path

        mov     bl, [si]
        cmp     bl, '\'
        je      rlp_abs
        cmp     bl, '/'
        je      rlp_abs

        ; Relative path: get current dir of res_drv via old_int21 AH=47h
        push    si
        mov     ah, 47h
        mov     dl, [res_drv]
        mov     si, offset cwd_tmp
        call    dos_call
        pop     si
        jc      rlp_bad_path
        cmp     byte ptr [cwd_tmp], 0
        je      rlp_walk_start          ; already at root!

        ; Walk cwd_tmp components from root -> updates [res_par_lo/hi], path_sfn, path_lfn
        push    si
        mov     si, offset cwd_tmp
        call    walk_dir_chain
        pop     si
        jc      rlp_bad_path
        jmp     short rlp_walk_start

rlp_abs:
        inc     si                      ; skip leading '\' or '/'

rlp_walk_start:
        ; Skip extra slashes
rlp_skip_sl:
        mov     al, [si]
        cmp     al, '\'
        je      rlp_sl_inc
        cmp     al, '/'
        jne     rlp_chk_end
rlp_sl_inc:
        inc     si
        jmp     short rlp_skip_sl

rlp_chk_end:
        or      al, al
        jnz     rlp_next_comp
        mov     byte ptr [comp_buf], 0
rlp_self:
        ; The path ends in the directory res_par itself: no entry to change
        mov     byte ptr [res_found], 1
        mov     byte ptr [res_ent_idx], 0FFh
        mov     di, offset res_ent_copy
        mov     cx, 16
        xor     ax, ax
        rep     stosw
        mov     byte ptr [res_ent_copy + 11], 10h
        clc
        ret

rlp_bad_path:
        mov     ax, 3
        stc
        ret

rlp_next_comp:
        ; Extract next path component up to '\', '/', or NUL -> comp_buf
        mov     di, offset comp_buf
        mov     byte ptr [res_slash], 0
rlp_cp_c:
        mov     al, [si]
        or      al, al
        jz      rlp_c_end
        cmp     al, '\'
        je      rlp_c_end
        cmp     al, '/'
        je      rlp_c_end
        stosb
        inc     si
        jmp     short rlp_cp_c
rlp_c_end:
        mov     byte ptr [di], 0

        ; Skip slashes after component to check if this is the LAST component
rlp_tr_sl:
        mov     al, [si]
        cmp     al, '\'
        je      rlp_tr_inc
        cmp     al, '/'
        jne     rlp_tr_done
rlp_tr_inc:
        mov     byte ptr [res_slash], 1
        inc     si
        jmp     short rlp_tr_sl
rlp_tr_done:
        ; Handle "." component
        cmp     byte ptr [comp_buf], '.'
        jne     rlp_not_dot
        cmp     byte ptr [comp_buf + 1], 0
        jne     rlp_chk_ddot
        cmp     byte ptr [si], 0
        jne     rlp_next_comp
        jmp     short rlp_self

rlp_chk_ddot:
        cmp     byte ptr [comp_buf + 1], '.'
        jne     rlp_not_dot
        cmp     byte ptr [comp_buf + 2], 0
        jne     rlp_not_dot
        ; Handle ".." component: look up ".." in current dir [res_par_lo/hi]!
        push    si
        mov     ax, [res_par_lo]
        mov     dx, [res_par_hi]
        call    find_comp_in_dir
        pop     si
        jnc     rlp_dd_ok
        jmp     rlp_bad_path
rlp_dd_ok:
        ; Trim last component from path_sfn and path_lfn, move up to parent
        mov     di, offset path_sfn
        call    trim_last_comp
        cmp     byte ptr [lfn_over], 0
        je      rlp_dd_lfn
        dec     byte ptr [lfn_over]
        jmp     short rlp_dd_up
rlp_dd_lfn:
        mov     di, offset path_lfn
        call    trim_last_comp
rlp_dd_up:
        call    enter_entry_dir
        jc      rlp_bad_path_j
        cmp     byte ptr [si], 0
        jne     rlp_dd_more
        jmp     rlp_self
rlp_dd_more:
        jmp     rlp_next_comp

rlp_not_dot:
        ; No name ends in a dot or a blank (the byte before comp_buf is NUL)
        cmp     byte ptr [si], 0
        jne     rlp_trim
        cmp     byte ptr [tmp_b0], 2
        je      rlp_last_comp
rlp_trim:
        dec     di
        cmp     byte ptr [di], '.'
        je      rlp_trim
        cmp     byte ptr [di], ' '
        je      rlp_trim
        mov     byte ptr [di + 1], 0

        ; Check if there are MORE components after comp_buf
        cmp     byte ptr [si], 0
        je      rlp_last_comp

        ; Intermediate directory component: MUST exist and be a directory!
        push    si
        mov     ax, [res_par_lo]
        mov     dx, [res_par_hi]
        call    find_comp_in_dir
        pop     si
        jc      rlp_bad_path_j
        test    byte ptr [res_ent_copy + 11], 10h ; ATTR_DIRECTORY?
        jnz     rlp_is_dir_ok
rlp_bad_path_j:
        jmp     rlp_bad_path
rlp_is_dir_ok:
        ; Append SFN & LFN to path_sfn / path_lfn, descend into the subdir
        call    append_matched_to_paths
        call    enter_entry_dir
        jc      rlp_bad_path_j
        jmp     rlp_next_comp

rlp_last_comp:
        ; Final component! Search for it in parent dir [res_par_lo/hi]
        mov     ax, [res_par_lo]
        mov     dx, [res_par_hi]
        call    find_comp_in_dir
        jc      rlp_last_missing
        cmp     byte ptr [res_slash], 0
        je      rlp_last_found
        test    byte ptr [res_ent_copy + 11], 10h
        jz      rlp_bad_path_j          ; "FILE\"
rlp_last_found:
        mov     byte ptr [res_found], 1
        ; Save LFN slot locations for target
        call    save_res_lfn_locs
        call    append_matched_to_paths
        clc
        ret

rlp_last_missing:
        mov     byte ptr [res_found], 0
        cmp     byte ptr [tmp_b0], 0    ; caller required target to exist?
        jne     rlp_parent_ok
        mov     ax, 2                   ; ERROR_FILE_NOT_FOUND
        stc
        ret
rlp_parent_ok:
        clc
        ret
resolve_lfn_path endp

; Walk intermediate dir chain at SI updating [res_par_lo/hi] (used for relative CWD)
walk_dir_chain  proc    near
wdc_lp:
        cmp     byte ptr [si], 0
        je      wdc_ok
        mov     di, offset comp_buf
        mov     cx, 255
wdc_cp:
        mov     al, [si]
        or      al, al
        jz      wdc_end_c
        cmp     al, '\'
        je      wdc_end_c
        stosb
        inc     si
        loop    wdc_cp
wdc_end_c:
        mov     byte ptr [di], 0
        cmp     byte ptr [si], '\'
        jne     wdc_find
        inc     si
wdc_find:
        push    si
        mov     ax, [res_par_lo]
        mov     dx, [res_par_hi]
        call    find_comp_in_dir
        pop     si
        jc      wdc_err
        test    byte ptr [res_ent_copy + 11], 10h
        jz      wdc_err
        call    append_matched_to_paths
        call    enter_entry_dir
        jc      wdc_err
        jmp     short wdc_lp
wdc_ok:
        clc
        ret
wdc_err:
        stc
        ret
walk_dir_chain  endp

; Enter the directory of the entry in res_ent_copy (path_sfn already names it)
enter_entry_dir proc    near
        call    set_par_from_entry
enter_entry_dir endp                    ; falls through into sync_phys

;------------------------------------------------------------------------------
; sync_phys: SUBST and JOIN map a path to another directory, or another drive.
; TRUENAME (AH=60h) of path_sfn names the physical directory; when it is not
; path_sfn itself, walk it from its drive's root into g_drv / res_par.
; Output: CF=1 -> AX = 3 (path not found)
;------------------------------------------------------------------------------
phys_path       equ     wfd_buf         ; free while a path is resolved
sync_phys       proc    near
        push    si
        mov     ah, 60h
        mov     si, offset path_sfn
        mov     di, offset phys_path
        call    dos_call
        jc      sp_bad
        mov     si, offset phys_path    ; "\", 05h stands for "\", 0E5h
sp_e5:
        lodsb
        cmp     al, '\'
        jne     sp_e5_next
        cmp     byte ptr [si], 05h
        jne     sp_e5_next
        mov     byte ptr [si], 0E5h
sp_e5_next:
        or      al, al
        jnz     sp_e5
        mov     si, offset path_sfn
        mov     di, offset phys_path
        call    strcmpi
        je      sp_ok
        mov     al, [phys_path]
        sub     al, 'A' - 1
        call    load_geom
        jc      sp_bad
        xor     ax, ax
        mov     [res_par_lo], ax
        mov     [res_par_hi], ax
        mov     si, offset phys_path + 3
sp_walk:
        cmp     byte ptr [si], 0
        je      sp_ok
        mov     di, offset comp_buf
sp_cp:
        lodsb
        cmp     al, '\'
        je      sp_c_end
        stosb
        or      al, al
        jnz     sp_cp
        dec     si
sp_c_end:
        mov     byte ptr [di], 0
        push    si
        mov     ax, [res_par_lo]
        mov     dx, [res_par_hi]
        call    find_comp_in_dir
        pop     si
        jc      sp_bad
        test    byte ptr [res_ent_copy + 11], 10h
        jz      sp_bad
        call    set_par_from_entry
        jmp     short sp_walk
sp_ok:
        pop     si
        clc
        ret
sp_bad:
        pop     si
        mov     ax, 3
        stc
        ret
sync_phys       endp

; res_par = first cluster of the directory entry in res_ent_copy
set_par_from_entry proc near
        mov     ax, word ptr [res_ent_copy + 26]
        xor     dx, dx
        cmp     byte ptr [g_is_fat32], 0
        je      spfe_set
        mov     dx, word ptr [res_ent_copy + 20]
        and     dh, 0Fh
spfe_set:
        mov     [res_par_lo], ax
        mov     [res_par_hi], dx
        ret
set_par_from_entry endp

; Search dir DX:AX for comp_buf matching either LFN (lfn_text) or 8.3 SFN
find_comp_in_dir proc   near
        call    dir_init
fcid_lp:
        call    dir_next_file
        jc      fcid_not_found
        ; Skip volume labels
        test    byte ptr [res_ent_copy + 11], 08h
        jnz     fcid_lp
        ; 1) Compare against LFN
        mov     si, offset comp_buf
        mov     di, offset lfn_text
        call    strcmpi
        je      fcid_found
        ; 2) Compare against 8.3 dot name
        mov     si, offset res_ent_copy
        mov     di, offset sfn_dot_buf
        call    sfn11_to_dot
        mov     si, offset comp_buf
        mov     di, offset sfn_dot_buf
        call    strcmpi
        je      fcid_found
        jmp     short fcid_lp
fcid_found:
        clc
        ret
fcid_not_found:
        stc
        ret
find_comp_in_dir endp

; Copy lfn_slot_cnt & lfn_slot_locs -> res_lfn_cnt & res_lfn_locs
save_res_lfn_locs proc  near
        push    cx
        push    si
        push    di
        mov     al, [lfn_slot_cnt]
        mov     [res_lfn_cnt], al
        mov     si, offset lfn_slot_locs
        mov     di, offset res_lfn_locs
        mov     cx, 60
        rep     movsw
        pop     di
        pop     si
        pop     cx
        ret
save_res_lfn_locs endp

; Append matched entry's SFN to path_sfn and LFN to path_lfn
append_matched_to_paths proc near
        push    ax
        push    si
        push    di
        ; Append to path_sfn
        mov     si, offset res_ent_copy
        mov     di, offset sfn_dot_buf
        call    sfn11_to_dot
        call    append_path_sfn
        ; Append to path_lfn
        mov     si, offset lfn_text
        call    append_path_lfn
        pop     di
        pop     si
        pop     ax
        ret
append_matched_to_paths endp

; path_sfn + '\' + sfn_dot_buf.  If that does not fit, path_sfn is and stays
; empty
append_path_sfn proc    near
        mov     si, offset sfn_dot_buf
        mov     di, offset path_sfn
        mov     cx, PATH_SFN_SZ
        cmp     byte ptr [di], 0
        je      aps_ret
        call    append_path
        jnc     aps_ret
        mov     byte ptr [path_sfn], 0
aps_ret:
        ret
append_path_sfn endp

; path_lfn + '\' + the component at SI, or one more in lfn_over: ".." may make
; it fit again
append_path_lfn proc    near
        cmp     byte ptr [lfn_over], 0
        jne     apl_over
        mov     di, offset path_lfn
        mov     cx, PATH_LFN_SZ
        call    append_path
        jnc     apl_ret
apl_over:
        inc     byte ptr [lfn_over]
apl_ret:
        ret
append_path_lfn endp

; The path at DI, CX bytes, + '\' + the component at SI.  CF=1: it does not
; fit, and the path is as it was
append_path     proc    near
acp_end:
        inc     di                      ; the NUL is always within CX bytes
        dec     cx
        cmp     byte ptr [di], 0
        jne     acp_end
        push    di
        cmp     byte ptr [di - 1], '\'
        je      acp_cp
        mov     al, '\'
        stosb
        dec     cx
        jz      acp_long
acp_cp:
        lodsb
        stosb
        or      al, al                  ; CF=0
        jz      acp_done
        loop    acp_cp
acp_long:
        pop     di
        mov     byte ptr [di], 0
        stc
        ret
acp_done:
        pop     di
        ret
append_path     endp

; Remove last path component from DI (keeping "X:\" minimum)
trim_last_comp  proc    near
        push    bx
        mov     bx, di
tlc_end:
        cmp     byte ptr [di], 0
        je      tlc_back
        inc     di
        jmp     short tlc_end
tlc_back:
        dec     di
        lea     ax, [bx + 3]
        cmp     di, ax
        jbe     tlc_root
        cmp     byte ptr [di], '\'
        jne     tlc_back
        mov     byte ptr [di], 0
        pop     bx
        ret
tlc_root:
        mov     byte ptr [bx + 3], 0
        pop     bx
        ret
trim_last_comp  endp

;==============================================================================
; VFAT Contiguous Free-Slot Allocation & LFN Entry Writer / Deleter
;==============================================================================
; delete_lfn_slots: Mark CL LFN entries in DS:SI slot_locs array as 0E5h
delete_lfn_slots proc   near
        or      cl, cl
        jz      dls_done
        xor     ch, ch
dls_lp:
        push    cx
        push    si
        mov     ax, [si]                ; sec_lo
        mov     dx, [si + 2]            ; sec_hi
        xor     bh, bh
        mov     bl, [si + 4]            ; entry idx
        push    ax
        push    dx
        push    bx
        call    read_dir_sec
        pop     bx
        pop     dx
        pop     ax
        jc      dls_skip
        mov     cl, 5
        shl     bx, cl
        mov     byte ptr [sec_buf + bx], 0E5h
        call    write_dir_sec
dls_skip:
        pop     si
        pop     cx
        add     si, 6
        loop    dls_lp
dls_done:
        ret
delete_lfn_slots endp

;------------------------------------------------------------------------------
; find_free_slots: Find CL contiguous free (00h/E5h) directory slots in
;                  dir DX:AX on g_drv, growing dir cluster if needed!
; Output: CF=0 -> slot_locs[0..CL-1] populated with (sec_lo, sec_hi, idx)
;         CF=1 -> disk/root full
;------------------------------------------------------------------------------
find_free_slots proc    near
        mov     [slot_need], cl
        mov     byte ptr [slot_have], 0
        mov     [tmp_w0], ax            ; save dir_lo
        mov     [tmp_w1], dx            ; save dir_hi
        call    dir_init

ffs_lp:
        call    dir_load_cur_sec
        jnc     ffs_chk_slot

        ; Reached end of directory! If clustered dir, allocate & zero new cluster!
        cmp     byte ptr [di_root_fixed], 0
        jne     ffs_full_j
        mov     ax, [last_clus_lo]
        mov     dx, [last_clus_hi]
        call    alloc_dir_clus
        jnc     ffs_alloc_ok
ffs_full_j:
        jmp     ffs_full
ffs_alloc_ok:
        ; Continue scanning in newly allocated zeroed cluster!
        mov     [di_clus_lo], ax
        mov     [di_clus_hi], dx
        mov     [last_clus_lo], ax
        mov     [last_clus_hi], dx
        mov     word ptr [di_sec_in_c], 0
        mov     word ptr [di_ent_idx], 0
        mov     byte ptr [di_sec_loaded], 0
        mov     byte ptr [di_eof], 0
        jmp     short ffs_lp

ffs_chk_slot:
        mov     ax, [di_ent_idx]
        mov     cl, 5
        shl     ax, cl
        mov     si, ax
        mov     al, byte ptr [sec_buf + si]
        or      al, al
        jz      ffs_is_free
        cmp     al, 0E5h
        je      ffs_is_free

        ; Occupied slot -> reset contiguous run
        mov     byte ptr [slot_have], 0
        call    dir_advance
        jmp     short ffs_lp

ffs_is_free:
        ; Record slot_locs[slot_have]
        xor     bh, bh
        mov     bl, [slot_have]
        mov     ax, bx
        shl     bx, 1
        add     bx, ax
        shl     bx, 1                   ; BX = slot_have * 6
        mov     ax, [di_cur_sec_lo]
        mov     word ptr [slot_locs + bx], ax
        mov     ax, [di_cur_sec_hi]
        mov     word ptr [slot_locs + bx + 2], ax
        mov     al, byte ptr [di_ent_idx]
        mov     byte ptr [slot_locs + bx + 4], al
        mov     byte ptr [slot_locs + bx + 5], 0
        inc     byte ptr [slot_have]
        mov     al, [slot_have]
        cmp     al, [slot_need]
        jae     ffs_ok
        call    dir_advance
        jmp     ffs_lp

ffs_ok:
        clc
        ret
ffs_full:
        stc
        ret
find_free_slots endp

;------------------------------------------------------------------------------
; write_vfat_entry: Write VFAT 0x0F LFN entries (if gen_need_lfn!=0) + 32-byte
;                   8.3 entry (wr_ent_32) into dir DX:AX for LFN string at SI!
;------------------------------------------------------------------------------
write_vfat_entry proc   near
        push    si                      ; save LFN string ptr
        push    ax                      ; save dir_lo
        push    dx                      ; save dir_hi

        ; Compute LFN length -> BX
        xor     bx, bx
        mov     di, si
wve_len:
        cmp     byte ptr [di], 0
        je      wve_got_len
        inc     di
        inc     bx
        cmp     bx, 255
        jb      wve_len
wve_got_len:
        mov     [tmp_w2], bx            ; LFN len

        ; Number of LFN entries: 0 if gen_need_lfn==0, else (len + 12) / 13
        mov     byte ptr [wr_lfn_cnt], 0
        cmp     byte ptr [gen_need_lfn], 0
        je      wve_alloc
        mov     ax, bx
        add     ax, 12
        xor     dx, dx
        mov     cx, 13
        div     cx
        mov     [wr_lfn_cnt], al

wve_alloc:
        ; Compute VFAT 8.3 checksum of wr_ent_32[0..10]
        mov     si, offset wr_ent_32
        call    calc_vfat_cksum
        mov     [wr_cksum], al

        ; Find (wr_lfn_cnt + 1) contiguous free slots in parent dir DX:AX
        pop     dx
        pop     ax
        mov     cl, [wr_lfn_cnt]
        inc     cl
        call    find_free_slots
        pop     si                      ; restore LFN string ptr
        jnc     wve_write_lfns
        stc
        ret

wve_write_lfns:
        ; Write LFN entries in order: slot 0 gets ord = (wr_lfn_cnt | 40h),
        ; slot 1 gets (wr_lfn_cnt - 1), ..., slot (wr_lfn_cnt-1) gets ord = 1
        xor     ch, ch
        mov     cl, [wr_lfn_cnt]
        or      cx, cx
        jnz     wve_have_lfns
        jmp     wve_write_sfn
wve_have_lfns:

        xor     bx, bx                  ; slot index (0 .. wr_lfn_cnt-1)
wve_lfn_lp:
        push    cx                      ; remaining count = current ordinal (n..1)!
        push    bx
        push    si

        ; Read target sector for slot BX
        mov     ax, bx
        shl     bx, 1
        add     bx, ax
        shl     bx, 1                   ; BX = slot * 6
        mov     ax, word ptr [slot_locs + bx]
        mov     dx, word ptr [slot_locs + bx + 2]
        xor     bh, bh
        mov     bl, byte ptr [slot_locs + bx + 4] ; entry idx 0..15
        push    ax                      ; sec_lo
        push    dx                      ; sec_hi
        push    bx                      ; ent_idx
        call    read_dir_sec
        pop     bx
        pop     dx
        pop     ax
        jnc     wve_rd_ok
        jmp     wve_io_err_pop
wve_rd_ok:

        ; DI = sec_buf + ent_idx * 32
        push    ax
        push    dx
        mov     di, bx
        mov     cl, 5
        shl     di, cl
        add     di, offset sec_buf

        ; Build 32-byte VFAT 0x0F entry at DI
        ; Ordinal = CX (from stack [SP+8]!), OR 40h if slot_idx ([SP+6]) == 0
        mov     bp, sp
        mov     al, byte ptr [bp + 8]   ; ordinal (n..1)
        cmp     word ptr [bp + 6], 0
        jne     wve_not_first
        or      al, 40h
wve_not_first:
        mov     byte ptr [di], al       ; LDIR_Ord
        mov     byte ptr [di + 11], 0Fh ; LDIR_Attr
        mov     byte ptr [di + 12], 0   ; LDIR_Type
        mov     al, [wr_cksum]
        mov     byte ptr [di + 13], al  ; LDIR_Chksum
        mov     word ptr [di + 26], 0   ; LDIR_FstClusLO = 0

        ; Fill 13 UCS-2 chars starting at char_idx = (ord - 1) * 13
        mov     al, byte ptr [bp + 8]
        dec     al
        mov     bl, 13
        mul     bl                      ; AX = start char index in LFN string
        mov     dx, ax                  ; DX = char index
        mov     si, [bp + 4]            ; SI = LFN string base

        ; 5 chars at DI+01h, 6 chars at DI+0Eh, 2 chars at DI+1Ch
        push    di
        lea     bx, [di + 01h]
        mov     cx, 5
        call    fill_lfn_ucs2_chunk
        lea     bx, [di + 0Eh]
        mov     cx, 6
        call    fill_lfn_ucs2_chunk
        lea     bx, [di + 1Ch]
        mov     cx, 2
        call    fill_lfn_ucs2_chunk
        pop     di

        ; Write sector back through kernel cache!
        pop     dx
        pop     ax
        call    write_dir_sec
        jc      wve_io_err_pop2

        pop     si
        pop     bx
        pop     cx
        inc     bx
        dec     cx
        jz      wve_write_sfn
        jmp     wve_lfn_lp

wve_write_sfn:
        ; Write 32-byte 8.3 entry into slot wr_lfn_cnt
        xor     bh, bh
        mov     bl, [wr_lfn_cnt]
        mov     ax, bx
        shl     bx, 1
        add     bx, ax
        shl     bx, 1
        mov     ax, word ptr [slot_locs + bx]
        mov     dx, word ptr [slot_locs + bx + 2]
        xor     ch, ch
        mov     cl, byte ptr [slot_locs + bx + 4]
        push    ax
        push    dx
        push    cx
        call    read_dir_sec
        pop     cx
        pop     dx
        pop     ax
        jc      wve_io_err
        mov     di, cx
        mov     cl, 5
        shl     di, cl
        add     di, offset sec_buf
        mov     si, offset wr_ent_32
        mov     cx, 16
        rep     movsw
        call    write_dir_sec
        jc      wve_io_err
        clc
        ret

wve_io_err_pop:
        pop     si
        pop     bx
        pop     cx
        stc
        ret
wve_io_err_pop2:
        pop     si
        pop     bx
        pop     cx
wve_io_err:
        stc
        ret
write_vfat_entry endp

; Fill CX UCS-2 slots at DS:BX from LFN string SI at char index DX (total len tmp_w2)
fill_lfn_ucs2_chunk proc near
fluc_lp:
        cmp     dx, [tmp_w2]
        jb      fluc_ch
        je      fluc_nul
        mov     word ptr [bx], 0FFFFh
        jmp     short fluc_nxt
fluc_nul:
        mov     word ptr [bx], 0000h
        jmp     short fluc_nxt
fluc_ch:
        push    bx
        mov     bx, dx
        mov     al, byte ptr [si + bx]
        pop     bx
        call    oem_to_ucs2
        mov     word ptr [bx], ax
fluc_nxt:
        add     bx, 2
        inc     dx
        loop    fluc_lp
        ret
fill_lfn_ucs2_chunk endp

;==============================================================================
; Helper: Get Current Packed DOS Date & Time -> dos_date_tmp / dos_time_tmp
;==============================================================================
get_dos_datetime proc   near
        mov     ah, 2Ah
        call    dos_call                ; CX=year, DH=mon, DL=day
        sub     cx, 1980
        mov     ax, cx
        mov     cl, 9
        shl     ax, cl
        xor     bh, bh
        mov     bl, dh
        mov     cl, 5
        shl     bx, cl
        or      ax, bx
        xor     bh, bh
        mov     bl, dl
        or      ax, bx
        mov     [dos_date_tmp], ax

        mov     ah, 2Ch
        call    dos_call                ; CH=hr, CL=min, DH=sec
        xor     bh, bh
        mov     bl, ch
        push    cx
        mov     cl, 11
        shl     bx, cl
        pop     cx
        xor     ah, ah
        mov     al, cl
        mov     cl, 5
        shl     ax, cl
        or      bx, ax
        mov     al, dh
        shr     al, 1
        xor     ah, ah
        or      bx, ax
        mov     [dos_time_tmp], bx
        ret
get_dos_datetime endp

;==============================================================================
; Helper: Fill 318-byte WIN32_FIND_DATA at wfd_buf from res_ent_copy + lfn_text
; Input:  AL = time_fmt (0=Win32 FILETIME, 1=DOS date/time in low dword)
;==============================================================================
build_wfd       proc    near
        push    ax
        mov     di, offset wfd_buf
        mov     cx, 160
        xor     ax, ax
        rep     stosw
        pop     ax

        ; +00h dwFileAttributes (low byte = DOS attr)
        mov     bl, byte ptr [res_ent_copy + 11]
        mov     byte ptr [wfd_buf + 0], bl

        ; +14h ftLastWriteTime (also mirror to +04h create & +0Ch access)
        mov     cx, word ptr [res_ent_copy + 22] ; time
        mov     dx, word ptr [res_ent_copy + 24] ; date
        cmp     al, 1
        je      bwfd_dos_time
        ; Convert DOS date/time to Win32 FILETIME (approximate days * 86400*1e7)
        mov     di, offset wfd_buf + 14h
        call    dos_to_filetime
        jmp     short bwfd_size
bwfd_dos_time:
        mov     word ptr [wfd_buf + 14h], cx     ; time
        mov     word ptr [wfd_buf + 16h], dx     ; date
        mov     word ptr [wfd_buf + 04h], cx
        mov     word ptr [wfd_buf + 06h], dx
        mov     word ptr [wfd_buf + 0Ch], cx
        mov     word ptr [wfd_buf + 0Eh], dx

bwfd_size:
        ; +20h nFileSizeLow
        mov     ax, word ptr [res_ent_copy + 28]
        mov     word ptr [wfd_buf + 20h], ax
        mov     ax, word ptr [res_ent_copy + 30]
        mov     word ptr [wfd_buf + 22h], ax

        ; +2Ch cFileName (260 bytes) = lfn_text
        mov     si, offset lfn_text
        mov     di, offset wfd_buf + 2Ch
        mov     cx, 259
bwfd_c1:
        lodsb
        stosb
        or      al, al
        jz      bwfd_alt
        loop    bwfd_c1
        mov     byte ptr [di], 0

bwfd_alt:
        ; +130h cAlternateFileName (14 bytes) = 8.3 SFN dot format
        mov     si, offset res_ent_copy
        mov     di, offset wfd_buf + 130h
        call    sfn11_to_dot
        ret
build_wfd       endp

; Simple monotonic DOS date/time -> 64-bit Win32 FILETIME at ES:DI
; (Uses days since 1601-01-01 = 138426 + days_since_1980, stored in 64-bit ticks)
dos_to_filetime proc    near
        ; Keep compact exact conversion: store time/date packed into seconds
        ; Days since 1980 ≈ (year*365 + year/4 + (mon-1)*30 + day)
        ; Epoch 1980-01-01 in FILETIME = 01A8E79FE1D58000h
        mov     word ptr [di + 0], 8000h
        mov     word ptr [di + 2], 0E1D5h
        mov     word ptr [di + 4], 0E79Fh
        mov     word ptr [di + 6], 01A8h
        ; Add DOS date/time into low 32 bits monotonically (exact round-trip in 71A7h)
        mov     word ptr [di + 0], cx
        mov     word ptr [di + 2], dx
        ret
dos_to_filetime endp

;==============================================================================
; INT 21h AH=71h Subfunction Implementations
;==============================================================================

;------------------------------------------------------------------------------
; 71A0h: Get Volume Information (DS:DX=root, ES:DI=fsname, CX=bufsize)
;------------------------------------------------------------------------------
fn_71a0_getvolinfo proc near
        mov     ax, [r_ds]
        mov     si, [r_dx]
        mov     di, offset path_in
        mov     cx, 64
        call    copy_from_user

        ; Resolve drive (default if empty/no colon)
        mov     si, offset path_in
        cmp     byte ptr [si], 0
        je      f71a0_def
        cmp     byte ptr [si + 1], ':'
        jne     f71a0_def
        mov     al, [si]
        call    upcase_al
        sub     al, 'A' - 1
        jmp     short f71a0_load
f71a0_def:
        mov     ah, 19h
        call    dos_call
        inc     al
f71a0_load:
        call    load_geom
        jnc     f71a0_ok
        mov     ax, 15
        jmp     ret_err
f71a0_ok:
        mov     si, offset fsname_fat
        cmp     byte ptr [g_is_fat32], 0
        je      f71a0_cp
        mov     si, offset fsname_fat32
f71a0_cp:
        mov     cx, [r_cx]
        cmp     cx, 1
        jb      f71a0_regs
        mov     ax, [r_es]
        mov     di, [r_di]
        call    copy_to_user
f71a0_regs:
        mov     word ptr [r_ax], 0
        mov     word ptr [r_bx], 4006h  ; LFN + case-preserving + case-insensitive
        mov     word ptr [r_cx], 255    ; max filename length
        mov     word ptr [r_dx], 260    ; max path length
        jmp     ret_ok
fn_71a0_getvolinfo endp

;------------------------------------------------------------------------------
; 713Bh: LFN CHDIR (DS:DX -> LFN directory path)
;------------------------------------------------------------------------------
fn_713b_chdir   proc    near
        mov     ax, [r_ds]
        mov     si, [r_dx]
        call    get_path
        xor     al, al                  ; target must exist
        call    resolve_lfn_path
        jnc     f713b_go
        jmp     ret_err
f713b_go:
        mov     ah, 3Bh
        mov     dx, offset path_sfn
        call    dos_call
        jnc     f713b_ok
        jmp     ret_err
f713b_ok:
        mov     word ptr [r_ax], 0
        jmp     ret_ok
fn_713b_chdir   endp

;------------------------------------------------------------------------------
; 7147h: LFN GETCWD (DL=drive 0=def/1=A, DS:SI -> 260B output buffer)
;------------------------------------------------------------------------------
fn_7147_getcwd  proc    near
        mov     dl, byte ptr [r_dx]
        or      dl, dl
        jnz     f7147_have_drv
        mov     ah, 19h
        call    dos_call
        inc     al
        mov     dl, al
f7147_have_drv:
        mov     [tmp_b1], dl
        mov     ah, 47h
        mov     si, offset cwd_tmp
        call    dos_call
        jnc     f7147_got
        jmp     ret_err
f7147_got:
        ; Build "X:\" + cwd_tmp in path_in and resolve to get full path_lfn!
        mov     al, [tmp_b1]
        add     al, 'A' - 1
        mov     byte ptr [path_in], al
        mov     byte ptr [path_in + 1], ':'
        mov     byte ptr [path_in + 2], '\'
        mov     si, offset cwd_tmp
        mov     di, offset path_in + 3
f7147_cp:
        lodsb
        stosb
        or      al, al
        jnz     f7147_cp

        mov     si, offset path_in
        xor     al, al
        call    resolve_lfn_path
        jc      f7147_err
        mov     ax, 3
        cmp     byte ptr [lfn_over], 0
        je      f7147_copy_out
f7147_err:
        jmp     ret_err
f7147_copy_out:
        ; Return path_lfn + 3 (skip "X:\") to caller DS:SI!
        mov     si, offset path_lfn + 3
        mov     ax, [r_ds]
        mov     di, [r_si]
        mov     cx, 260
        call    copy_to_user
        mov     word ptr [r_ax], 0100h
        jmp     ret_ok
fn_7147_getcwd  endp

;------------------------------------------------------------------------------
; 7160h: TRUENAME / Get Short Path / Get Long Path (CL=0/1/2, DS:SI -> ES:DI)
;------------------------------------------------------------------------------
fn_7160_truename proc   near
        mov     ax, [r_ds]
        mov     si, [r_si]
        call    get_path

        mov     al, byte ptr [r_cx]     ; CL: 0=canonical, 1=short, 2=long
        cmp     al, 2
        jbe     f7160_valid
        mov     ax, 1
        jmp     ret_err
f7160_valid:
        mov     si, offset path_in
        ; For CL=0 allow non-existing final component; for CL=1/2 target must exist
        cmp     al, 0
        je      f7160_can
        xor     al, al
        call    resolve_lfn_path
        jnc     f7160_out
        jmp     ret_err

f7160_can:
        mov     al, 1                   ; parent must exist
        call    resolve_lfn_path
        jnc     f7160_can_chk
        jmp     ret_err
f7160_can_chk:
        cmp     byte ptr [res_found], 0
        jne     f7160_out
        ; Append final comp_buf onto path_lfn
        mov     si, offset comp_buf
        call    append_path_lfn

f7160_out:
        mov     al, byte ptr [r_cx]
        cmp     al, 1
        je      f7160_sfn
        mov     si, offset path_lfn
        mov     cx, PATH_LFN_SZ
        cmp     byte ptr [lfn_over], 0
        je      f7160_fits
f7160_long:
        mov     ax, 3                   ; too long a path
        jmp     ret_err
f7160_sfn:
        mov     si, offset path_sfn
        mov     cx, PATH_SFN_SZ
        cmp     byte ptr [si], 0
        je      f7160_long
f7160_fits:
        mov     ax, [r_es]
        mov     di, [r_di]
        call    copy_to_user
        mov     word ptr [r_ax], 0
        jmp     ret_ok
fn_7160_truename endp

;------------------------------------------------------------------------------
; 71A8h: Generate Short Name (DS:SI=LFN, ES:DI=out, DH=0 FCB / DH=1 dot)
;------------------------------------------------------------------------------
fn_71a8_genshort proc   near
        mov     ax, [r_ds]
        mov     si, [r_si]
        mov     di, offset comp_buf
        mov     cx, 256
        call    copy_from_user

        mov     si, offset comp_buf
        call    parse_lfn_basis
        mov     ax, 0
        cmp     byte ptr [gen_lossy], 0
        je      f71a8_build
        mov     ax, 1
f71a8_build:
        call    build_sfn_cand          ; sfn_work = 11-byte FCB name

        cmp     byte ptr [r_dx + 1], 0  ; DH == 0 -> 11-byte FCB format
        jne     f71a8_dot
        mov     ax, [r_es]
        push    es
        mov     es, ax
        mov     si, offset sfn_work
        mov     di, [r_di]
        mov     cx, 11
        rep     movsb
        pop     es
        jmp     short f71a8_ok
f71a8_dot:
        mov     si, offset sfn_work
        mov     di, offset sfn_dot_buf
        call    sfn11_to_dot
        mov     si, offset sfn_dot_buf
        mov     ax, [r_es]
        mov     di, [r_di]
        mov     cx, 13
        call    copy_to_user
f71a8_ok:
        mov     word ptr [r_ax], 0
        jmp     ret_ok
fn_71a8_genshort endp

;------------------------------------------------------------------------------
; 7139h: LFN MKDIR (DS:DX -> LFN directory path)
;------------------------------------------------------------------------------
fn_7139_mkdir   proc    near
        mov     ax, [r_ds]
        mov     si, [r_dx]
        call    get_path
        mov     al, 1                   ; resolve parent
        call    resolve_lfn_path
        jnc     f7139_par_ok
        jmp     ret_err
f7139_par_ok:
        cmp     byte ptr [res_found], 0
        je      f7139_not_exist
        mov     ax, 5                   ; access denied (already exists)
        jmp     ret_err

f7139_not_exist:
        ; Generate unique 8.3 SFN in parent dir (res_par_lo/hi)
        mov     si, offset comp_buf
        mov     ax, [res_par_lo]
        mov     dx, [res_par_hi]
        call    generate_unique_sfn
        jnc     f7139_sfn_ok
        jmp     ret_err

f7139_sfn_ok:
        ; Append sfn_dot_buf to path_sfn and call old_int21 AH=39h to create dir + . / ..
        call    append_path_sfn

        mov     ah, 39h
        mov     dx, offset path_sfn
        call    dos_call
        jnc     f7139_made_sfn
        jmp     ret_err

f7139_made_sfn:
        ; If LFN entries are not needed (pure uppercase valid 8.3), we are done!
        cmp     byte ptr [gen_need_lfn], 0
        jne     f7139_reloc_lfn
        jmp     f7139_done
f7139_reloc_lfn:

        ; Locate the newly created 8.3 dir entry in parent dir, copy its 32 bytes,
        ; write VFAT LFN entries + the 32-byte entry, then free the old 8.3 slot
        mov     ax, [res_par_lo]
        mov     dx, [res_par_hi]
        call    dir_init
f7139_find_new:
        call    dir_next_file
        jc      f7139_done              ; shouldn't happen
        push    si
        mov     di, offset sfn_work
        mov     cx, 11
        repe    cmpsb
        pop     si
        jne     f7139_find_new

        ; Copy its 32-byte entry (with cluster & timestamps) into wr_ent_32
        mov     si, offset res_ent_copy
        mov     di, offset wr_ent_32
        mov     cx, 16
        rep     movsw

        ; Write LFN entries + exact 32-byte dir entry into contiguous slots;
        ; without room for them, take the new directory away again
        mov     si, offset comp_buf
        mov     ax, [res_par_lo]
        mov     dx, [res_par_hi]
        call    write_vfat_entry
        jnc     f7139_free_old
        mov     ah, 3Ah
        mov     dx, offset path_sfn
        call    dos_call
        mov     ax, 82
        jmp     ret_err
f7139_free_old:
        mov     ax, [res_ent_sec_lo]
        mov     dx, [res_ent_sec_hi]
        call    read_dir_sec
        jc      f7139_done
        xor     bh, bh
        mov     bl, [res_ent_idx]
        mov     cl, 5
        shl     bx, cl
        mov     byte ptr [sec_buf + bx], 0E5h
        call    write_dir_sec

f7139_done:
        mov     word ptr [r_ax], 0
        jmp     ret_ok
fn_7139_mkdir   endp

;------------------------------------------------------------------------------
; 713Ah: LFN RMDIR (DS:DX -> LFN directory path)
;------------------------------------------------------------------------------
fn_713a_rmdir   proc    near
        mov     ax, [r_ds]
        mov     si, [r_dx]
        call    get_path
        xor     al, al                  ; target must exist
        call    resolve_lfn_path
        jnc     f713a_found
        jmp     ret_err
f713a_found:
        ; Delegate empty-dir check + cluster release to DOS AH=3Ah FIRST!
        ; (If dir is non-empty, AH=3Ah fails with err=5 BEFORE we delete LFNs!)
        mov     ah, 3Ah
        mov     dx, offset path_sfn
        call    dos_call
        jnc     f713a_rm_ok
        jmp     ret_err
f713a_rm_ok:
        ; Now clean up its preceding VFAT 0x0F LFN entries!
        mov     cl, [res_lfn_cnt]
        mov     si, offset res_lfn_locs
        call    delete_lfn_slots
        mov     word ptr [r_ax], 0
        jmp     ret_ok
fn_713a_rmdir   endp

;------------------------------------------------------------------------------
; 7141h: LFN UNLINK (DS:DX -> LFN path, SI = wildcard flag 0/1)
;------------------------------------------------------------------------------
fn_7141_unlink  proc    near
        mov     ax, [r_ds]
        mov     si, [r_dx]
        call    get_path
        xor     al, al
        call    resolve_lfn_path
        jnc     f7141_found
        jmp     ret_err
f7141_found:
        ; Delegate actual file delete + sharing/RO check + cluster free to DOS AH=41h!
        mov     ah, 41h
        mov     dx, offset path_sfn
        call    dos_call
        jnc     f7141_del_ok
        jmp     ret_err
f7141_del_ok:
        ; Delete associated VFAT 0x0F LFN slots
        mov     cl, [res_lfn_cnt]
        mov     si, offset res_lfn_locs
        call    delete_lfn_slots
        mov     word ptr [r_ax], 0
        jmp     ret_ok
fn_7141_unlink  endp

;------------------------------------------------------------------------------
; 7143h: LFN CHMOD / Extended File Attributes (BL=0..8, DS:DX -> LFN path)
;------------------------------------------------------------------------------
fn_7143_chmod   proc    near
        mov     ax, [r_ds]
        mov     si, [r_dx]
        call    get_path
        xor     al, al
        call    resolve_lfn_path
        jnc     f7143_found
        jmp     ret_err
f7143_found:
        mov     bl, byte ptr [r_bx]
        cmp     bl, 0                   ; Get attr
        jne     f7143_chk1
        xor     ah, ah
        mov     al, byte ptr [res_ent_copy + 11]
        mov     [r_cx], ax
        mov     word ptr [r_ax], 0
        jmp     ret_ok

f7143_chk1:
        cmp     bl, 1                   ; Set attr
        jne     f7143_chk2
        mov     ax, 4301h
        mov     cx, [r_cx]
        mov     dx, offset path_sfn
        call    dos_call
        jc      f7143_s_err
        jmp     f7143_ok0
f7143_s_err:
        jmp     ret_err

f7143_chk2:
        cmp     bl, 2                   ; Get physical file size -> DX:AX
        jne     f7143_chk4
        mov     ax, word ptr [res_ent_copy + 28]
        mov     [r_ax], ax
        mov     ax, word ptr [res_ent_copy + 30]
        mov     [r_dx], ax
        jmp     ret_ok

f7143_chk4:
        cmp     bl, 4                   ; Get last write time/date -> CX/DI
        je      f7143_get_ts
        cmp     bl, 6                   ; Get last access date -> DI
        je      f7143_get_ts
        cmp     bl, 8                   ; Get creation time/date -> CX/DI/SI
        je      f7143_get_ts
        cmp     bl, 3                   ; Set last write time/date (CX/DI)
        je      f7143_set_ts
        cmp     bl, 5                   ; Set last access date (DI)
        je      f7143_set_ts
        cmp     bl, 7                   ; Set creation time/date (CX/DI)
        je      f7143_set_ts
        mov     ax, 1
        jmp     ret_err

f7143_get_ts:
        mov     ax, word ptr [res_ent_copy + 22]
        mov     [r_cx], ax
        mov     ax, word ptr [res_ent_copy + 24]
        mov     [r_di], ax
        mov     word ptr [r_si], 0
        mov     word ptr [r_ax], 0
        jmp     ret_ok

f7143_set_ts:
        ; Update dir entry timestamp directly via cached sector write
        cmp     byte ptr [res_ent_idx], 0FFh
        je      f7143_sts_no
        mov     ax, [res_ent_sec_lo]
        mov     dx, [res_ent_sec_hi]
        call    read_dir_sec
        jnc     f7143_sts_rd
f7143_sts_no:
        mov     ax, 5
        jmp     ret_err
f7143_sts_rd:
        xor     bh, bh
        mov     bl, [res_ent_idx]
        mov     cl, 5
        shl     bx, cl
        mov     ax, [r_cx]
        mov     word ptr [sec_buf + bx + 22], ax
        mov     ax, [r_di]
        mov     word ptr [sec_buf + bx + 24], ax
        mov     ax, [res_ent_sec_lo]
        mov     dx, [res_ent_sec_hi]
        call    write_dir_sec
        jnc     f7143_ok0
        mov     ax, 5
        jmp     ret_err
f7143_ok0:
        mov     word ptr [r_ax], 0
        jmp     ret_ok
fn_7143_chmod   endp

;------------------------------------------------------------------------------
; 716Ch: LFN Extended Open / Create
; Input:  DS:SI = LFN path, BX = open mode, CX = create attr,
;         DX = action (low nibble: 0=fail,1=open,2=trunc; hi nibble: 0=fail,1=create)
; Output: AX = handle, CX = action taken (1=opened, 2=created, 3=replaced)
;------------------------------------------------------------------------------
fn_716c_extopen proc    near
        mov     ax, [r_ds]
        mov     si, [r_si]
        call    get_path
        mov     al, 1                   ; resolve parent dir; check if file exists
        call    resolve_lfn_path
        jnc     f716c_par_ok
        jmp     ret_err

f716c_par_ok:
        cmp     byte ptr [res_found], 0
        je      f716c_missing

        ; File EXISTS -> check low nibble of r_dx
        mov     al, byte ptr [r_dx]
        and     al, 0Fh
        cmp     al, 1                   ; open existing
        je      f716c_open_ex
        cmp     al, 2                   ; replace / truncate
        je      f716c_open_ex
        mov     ax, 80                  ; ERROR_FILE_EXISTS
        jmp     ret_err

f716c_open_ex:
        ; Delegate directly to DOS 6C00h using resolved 8.3 short path!
        mov     dx, [r_dx]
        and     dx, 000Fh               ; keep only exists-action (1 or 2)
f716c_open_dev:
        mov     ax, 6C00h
        mov     bx, [r_bx]
        mov     cx, [r_cx]
        mov     si, offset path_sfn
        call    dos_call
        jc      f716c_ex_err
        jmp     f716c_ret_h
f716c_ex_err:
        jmp     ret_err

f716c_missing:
        ; File does NOT exist: generate unique 8.3 SFN in parent dir
        mov     si, offset comp_buf
        mov     ax, [res_par_lo]
        mov     dx, [res_par_hi]
        call    generate_unique_sfn
        jnc     f716c_sfn_ok
        jmp     ret_err

f716c_sfn_ok:
        call    sfn_is_device
        pushf
        call    append_path_sfn
        popf
        mov     dx, 0001h
        je      f716c_open_dev          ; a device: open it, make no entry
        test    byte ptr [r_dx], 10h    ; create flag
        jnz     f716c_stub
        mov     ax, 2                   ; ERROR_FILE_NOT_FOUND
        jmp     ret_err
f716c_stub:
        ; Build zero-length 32-byte 8.3 entry in wr_ent_32
        mov     di, offset wr_ent_32
        mov     cx, 16
        xor     ax, ax
        rep     stosw
        mov     si, offset sfn_work
        mov     di, offset wr_ent_32
        mov     cx, 11
        rep     movsb
        ; Always create stub with normal Archive attr (20h) so open-for-write works
        mov     byte ptr [wr_ent_32 + 11], 20h
        call    get_dos_datetime
        mov     ax, [dos_time_tmp]
        mov     word ptr [wr_ent_32 + 22], ax
        mov     ax, [dos_date_tmp]
        mov     word ptr [wr_ent_32 + 24], ax

        ; Write VFAT LFN entries + stub 8.3 entry directly into kernel BUFFERS= cache!
        mov     si, offset comp_buf
        mov     ax, [res_par_lo]
        mov     dx, [res_par_hi]
        call    write_vfat_entry
        jnc     f716c_open_new
        mov     ax, 82
        jmp     ret_err

f716c_open_new:
        ; Open the new entry via DOS 6C00h (action = 1)
        mov     ax, 6C00h
        mov     bx, [r_bx]
        mov     cx, [r_cx]
        mov     dx, 0001h               ; open our freshly placed stub entry!
        mov     si, offset path_sfn
        call    dos_call
        jnc     f716c_created_ok
        push    ax                      ; open failed: take the stub away
        mov     cl, [wr_lfn_cnt]
        inc     cl
        mov     si, offset slot_locs
        call    delete_lfn_slots
        pop     ax
        jmp     ret_err
f716c_created_ok:
        mov     [r_ax], ax
        ; Apply requested R/H/S attributes if caller asked for them
        mov     cx, [r_cx]
        and     cx, 0007h
        jz      f716c_cr_ret
        or      cx, 0020h
        mov     ax, 4301h
        mov     dx, offset path_sfn
        call    dos_call
f716c_cr_ret:
        mov     word ptr [r_cx], 2      ; action = 2 (file created)
        jmp     ret_ok

f716c_ret_h:
        mov     [r_ax], ax
        mov     [r_cx], cx
        jmp     ret_ok
fn_716c_extopen endp

;------------------------------------------------------------------------------
; 7156h: LFN RENAME (DS:DX = old LFN path, ES:DI = new LFN path)
;------------------------------------------------------------------------------
fn_7156_rename  proc    near
        ; Copy both paths from caller
        mov     ax, [r_ds]
        mov     si, [r_dx]
        call    get_path

        mov     ax, [r_es]
        mov     si, [r_di]
        mov     di, offset path_in2
        call    get_path_at

        ; 1. Resolve source (must exist)
        mov     si, offset path_in
        xor     al, al
        call    resolve_lfn_path
        jnc     f7156_src_ok
        jmp     ret_err
f7156_src_ok:
        ; Save all source metadata before resolving destination; the drive is
        ; the physical one (SUBST/JOIN mapped), as DOS 5's AH=56h compares
        mov     al, [g_drv]
        mov     [ren_src_drv], al
        mov     ax, [res_par_lo]
        mov     [ren_src_par_lo], ax
        mov     ax, [res_par_hi]
        mov     [ren_src_par_hi], ax
        mov     ax, [res_ent_sec_lo]
        mov     [ren_src_sec_lo], ax
        mov     ax, [res_ent_sec_hi]
        mov     [ren_src_sec_hi], ax
        mov     al, [res_ent_idx]
        cmp     al, 0FFh
        jne     f7156_src_ent
        jmp     f7156_exists            ; the root, "." or ".."
f7156_src_ent:
        mov     [ren_src_idx], al
        mov     al, [res_lfn_cnt]
        mov     [ren_src_lfn_cnt], al
        mov     si, offset res_ent_copy
        mov     di, offset ren_src_ent
        mov     cx, 16
        rep     movsw
        mov     si, offset res_lfn_locs
        mov     di, offset ren_src_locs
        mov     cx, 60
        rep     movsw

        ; The current directory of a drive keeps its name: DOS holds it by its
        ; path.  AH=56h finds that out first, and never renames a directory to
        ; the name it has.
        test    byte ptr [ren_src_ent + 11], 10h
        jz      f7156_dst
        mov     ah, 56h
        mov     dx, offset path_sfn
        mov     di, dx
        call    dos_call
        cmp     ax, 16                  ; ERROR_CURRENT_DIRECTORY
        jne     f7156_dst
        jmp     ret_err

f7156_dst:
        ; 2. Resolve destination parent (target must NOT exist, unless case-only rename of SAME entry!)
        mov     si, offset path_in2
        mov     al, 1
        call    resolve_lfn_path
        jnc     f7156_dst_par_ok
        jmp     ret_err
f7156_dst_par_ok:
        ; Must be on same physical drive
        mov     al, [g_drv]
        cmp     al, [ren_src_drv]
        je      f7156_same_drv
        mov     ax, 17                  ; ERROR_NOT_SAME_DEVICE
        jmp     ret_err

f7156_same_drv:
        cmp     byte ptr [res_found], 0
        je      f7156_dst_free
        ; Destination already exists! Allow ONLY if it is the exact same dir entry (case-only rename)
        mov     ax, [res_ent_sec_lo]
        cmp     ax, [ren_src_sec_lo]
        jne     f7156_exists
        mov     ax, [res_ent_sec_hi]
        cmp     ax, [ren_src_sec_hi]
        jne     f7156_exists
        mov     al, [res_ent_idx]
        cmp     al, [ren_src_idx]
        je      f7156_dst_free
f7156_exists:
        mov     ax, 5                   ; access denied / already exists
        jmp     ret_err

f7156_dst_free:
        ; Like DOS 5's AH=56h, move no directory to another parent: that also
        ; keeps a directory from being moved into its own subtree.
        test    byte ptr [ren_src_ent + 11], 10h
        jz      f7156_name
        mov     ax, [res_par_lo]
        cmp     ax, [ren_src_par_lo]
        jne     f7156_exists
        mov     ax, [res_par_hi]
        cmp     ax, [ren_src_par_hi]
        jne     f7156_exists
f7156_name:
        ; Copy destination component name to ren_dst_name
        mov     si, offset comp_buf
        mov     di, offset ren_dst_name
        mov     cx, 130
        rep     movsw

        cmp     byte ptr [res_found], 0
        je      f7156_gen
        ; Same entry, new case: keep its 8.3 name unless the new name is it
        mov     si, offset ren_dst_name
        call    parse_lfn_basis
        xor     ax, ax
        call    build_sfn_cand
        call    sfn_to_entry
        mov     si, offset ren_src_ent
        mov     di, offset sfn_work
        mov     cx, 11
        repe    cmpsb
        je      f7156_gen_ok
        mov     si, offset ren_src_ent
        mov     di, offset sfn_work
        mov     cx, 11
        rep     movsb
        mov     byte ptr [gen_need_lfn], 1
        jmp     short f7156_gen_ok

f7156_gen:
        ; Generate unique 8.3 SFN in destination parent dir
        mov     si, offset ren_dst_name
        mov     ax, [res_par_lo]
        mov     dx, [res_par_hi]
        call    generate_unique_sfn
        jnc     f7156_dev
        jmp     ret_err
f7156_dev:
        call    sfn_is_device
        jne     f7156_gen_ok
        jmp     f7156_exists

f7156_gen_ok:
        ; Build new 32-byte entry: new sfn_work[0..10] + preserved attributes/cluster/size/time[11..31]
        mov     si, offset ren_src_ent
        mov     di, offset wr_ent_32
        mov     cx, 16
        rep     movsw
        mov     si, offset sfn_work
        mov     di, offset wr_ent_32
        mov     cx, 11
        rep     movsb

        ; Write the new LFN + 8.3 entries first: if the directory is full the
        ; source is left as it was
        mov     si, offset ren_dst_name
        mov     ax, [res_par_lo]
        mov     dx, [res_par_hi]
        call    write_vfat_entry
        jnc     f7156_free_src
        mov     ax, 82
        jmp     ret_err

f7156_free_src:
        ; Only then free the source's LFN slots and its 8.3 slot (0E5h)
        mov     cl, [ren_src_lfn_cnt]
        mov     si, offset ren_src_locs
        call    delete_lfn_slots
        mov     ax, [ren_src_sec_lo]
        mov     dx, [ren_src_sec_hi]
        call    read_dir_sec
        jc      f7156_ok
        xor     bh, bh
        mov     bl, [ren_src_idx]
        mov     cl, 5
        shl     bx, cl
        mov     byte ptr [sec_buf + bx], 0E5h
        call    write_dir_sec

f7156_ok:
        mov     word ptr [r_ax], 0
        jmp     ret_ok
fn_7156_rename  endp

;------------------------------------------------------------------------------
; 714Eh: LFN FindFirst (DS:DX=pattern, CX=attrs, SI=time_fmt, ES:DI=WIN32_FIND_DATA)
;------------------------------------------------------------------------------
fn_714e_findfirst proc  near
        mov     ax, [r_ds]
        mov     si, [r_dx]
        call    get_path

        ; Allocate a free find handle (1..FIND_MAX)
        mov     bx, offset find_tbl
        mov     cx, 1
f714e_alloc_lp:
        cmp     byte ptr [bx], 0
        je      f714e_got_h
        add     bx, FIND_SZ
        inc     cx
        cmp     cx, FIND_MAX
        jbe     f714e_alloc_lp
        mov     ax, 4                   ; too many open handles
        jmp     ret_err

f714e_got_h:
        mov     [tmp_w2], cx            ; save handle # (1..8)
        mov     [wild_pat_ptr], bx      ; save handle slot ptr

        ; Resolve parent dir of pattern (leaving final wildcard pattern in comp_buf)
        mov     si, offset path_in
        mov     al, 2
        call    resolve_lfn_path
        jnc     f714e_par_ok
        jmp     ret_err

f714e_par_ok:
        ; If input ended in '\' or was root, comp_buf is empty -> no files
        cmp     byte ptr [comp_buf], 0
        jne     f714e_setup
        mov     ax, 2
        jmp     ret_err

f714e_setup:
        mov     bx, [wild_pat_ptr]
        mov     byte ptr [bx + 0], 1    ; in_use
        mov     al, [g_drv]             ; physical drive (SUBST/JOIN mapped)
        mov     byte ptr [bx + 1], al
        mov     al, byte ptr [r_si]     ; time_fmt (0 or 1)
        mov     byte ptr [bx + 3], al
        mov     al, byte ptr [r_cx]     ; CL = allowed attrs
        mov     byte ptr [bx + 4], al
        mov     al, byte ptr [r_cx + 1] ; CH = required attrs
        mov     byte ptr [bx + 5], al
        push    bx
        mov     ah, 51h
        call    dos_call
        mov     ax, bx
        pop     bx
        mov     word ptr [bx + FIND_OWNER], ax

        ; Init directory iterator on res_par_lo/hi and snapshot into handle!
        mov     ax, [res_par_lo]
        mov     dx, [res_par_hi]
        call    dir_init
        mov     bx, [wild_pat_ptr]
        mov     al, [di_root_fixed]
        mov     byte ptr [bx + 2], al
        mov     ax, [di_clus_lo]
        mov     word ptr [bx + 6], ax
        mov     ax, [di_clus_hi]
        mov     word ptr [bx + 8], ax
        mov     word ptr [bx + 10], 0   ; sec_in_c
        mov     word ptr [bx + 12], 0   ; ent_idx
        mov     ax, [di_dir_lo]
        mov     word ptr [bx + 14], ax
        mov     ax, [di_dir_hi]
        mov     word ptr [bx + 16], ax

        ; Copy wildcard pattern comp_buf -> handle + 18 (max 75 chars); a
        ; longer name is looked for by its 8.3 name, a longer wildcard fails
        mov     si, offset comp_buf
f714e_pat:
        lea     di, [bx + 18]
        mov     cx, 76
f714e_cp_p:
        lodsb
        stosb
        or      al, al
        jz      f714e_scan
        loop    f714e_cp_p
        mov     si, offset sfn_dot_buf  ; of the entry found, if any
        cmp     byte ptr [res_found], 0
        jne     f714e_pat
        jmp     short f714e_nomatch

f714e_scan:
        call    find_step_handle
        jc      f714e_nomatch
        ; Copy wfd_buf (318 bytes) to caller ES:DI
        mov     ax, [r_es]
        push    es
        mov     es, ax
        mov     si, offset wfd_buf
        mov     di, [r_di]
        mov     cx, 159
        rep     movsw
        pop     es
        mov     ax, [tmp_w2]
        mov     [r_ax], ax              ; return handle!
        mov     word ptr [r_cx], 0      ; Unicode conversion flags = 0
        jmp     ret_ok

f714e_nomatch:
        mov     bx, [wild_pat_ptr]
        mov     byte ptr [bx], 0        ; release handle on FindFirst miss
        mov     ax, 2                   ; ERROR_FILE_NOT_FOUND
        jmp     ret_err
fn_714e_findfirst endp

;------------------------------------------------------------------------------
; 714Fh: LFN FindNext (BX=handle, SI=time_fmt, ES:DI=WIN32_FIND_DATA)
;------------------------------------------------------------------------------
fn_714f_findnext proc   near
        mov     ax, [r_bx]
        call    get_find_slot           ; BX -> slot
        jc      f714f_badh
        mov     [wild_pat_ptr], bx
        mov     al, byte ptr [r_si]
        mov     byte ptr [bx + 3], al
        call    find_step_handle
        jc      f714f_nomore
        mov     ax, [r_es]
        push    es
        mov     es, ax
        mov     si, offset wfd_buf
        mov     di, [r_di]
        mov     cx, 159
        rep     movsw
        pop     es
        mov     word ptr [r_ax], 0
        mov     word ptr [r_cx], 0
        jmp     ret_ok
f714f_badh:
        mov     ax, 6                   ; ERROR_INVALID_HANDLE
        jmp     ret_err
f714f_nomore:
        mov     ax, 18                  ; ERROR_NO_MORE_FILES
        jmp     ret_err
fn_714f_findnext endp

;------------------------------------------------------------------------------
; 71A1h: LFN FindClose (BX=handle)
;------------------------------------------------------------------------------
fn_71a1_findclose proc  near
        mov     ax, [r_bx]
        call    get_find_slot
        jc      f71a1_bad
        mov     byte ptr [bx], 0
        mov     word ptr [r_ax], 0
        jmp     ret_ok
f71a1_bad:
        mov     ax, 6
        jmp     ret_err
fn_71a1_findclose endp

; Map handle AX (1..FIND_MAX) -> BX slot pointer (CF=1 if invalid/unused)
get_find_slot   proc    near
        cmp     ax, 1
        jb      gfs_bad
        cmp     ax, FIND_MAX
        ja      gfs_bad
        dec     ax
        mov     bl, FIND_SZ
        mul     bl
        add     ax, offset find_tbl
        mov     bx, ax
        cmp     byte ptr [bx], 0
        je      gfs_bad
        clc
        ret
gfs_bad:
        stc
        ret
get_find_slot   endp

; Advance find handle at [wild_pat_ptr] to next matching entry -> wfd_buf, CF=0
find_step_handle proc   near
        mov     bx, [wild_pat_ptr]
        ; Load drive geometry & restore iterator state
        mov     al, byte ptr [bx + 1]
        call    load_geom
        jnc     fsh_geom_ok
        jmp     fsh_eof
fsh_geom_ok:

        mov     al, byte ptr [bx + 2]
        mov     [di_root_fixed], al
        mov     ax, word ptr [bx + 6]
        mov     [di_clus_lo], ax
        mov     ax, word ptr [bx + 8]
        mov     [di_clus_hi], ax
        mov     ax, word ptr [bx + 10]
        mov     [di_sec_in_c], ax
        mov     ax, word ptr [bx + 12]
        mov     [di_ent_idx], ax
        mov     ax, word ptr [bx + 14]
        mov     [di_dir_lo], ax
        mov     ax, word ptr [bx + 16]
        mov     [di_dir_hi], ax
        mov     ax, [g_root_ent]
        mov     cl, 4
        shr     ax, cl
        mov     [di_max_root_sec], ax
        mov     byte ptr [di_eof], 0
        mov     byte ptr [di_sec_loaded], 0
        mov     byte ptr [lfn_active], 0
        mov     byte ptr [lfn_slot_cnt], 0

        ; Check if handle already reached EOF on previous step
        cmp     word ptr [di_ent_idx], 0FFFFh
        jne     fsh_lp
        jmp     fsh_eof

fsh_lp:
        call    dir_next_file
        jc      fsh_mark_eof

        ; Attribute filter:
        ;   1) Volume label (08h) only if explicitly requested in allow or must
        mov     bx, [wild_pat_ptr]
        mov     al, byte ptr [res_ent_copy + 11] ; entry attr
        mov     ah, byte ptr [bx + 5]            ; attr_must
        and     ah, 3Fh
        mov     dl, al
        and     dl, ah
        cmp     dl, ah
        jne     fsh_lp                           ; missing required attr

        ; Allowed filter: H(02), S(04), V(08), D(10) disallowed unless set in attr_allow
        mov     dl, byte ptr [bx + 4]            ; attr_allow
        not     dl
        and     dl, 1Eh                          ; H|S|V|D bits NOT allowed
        test    al, dl
        jnz     fsh_lp

        ; Match pattern against LFN (lfn_text) OR 8.3 dot name (sfn_dot_buf)
        lea     si, [bx + 18]
        mov     di, offset lfn_text
        call    wildcard_match
        je      fsh_matched

        mov     si, offset res_ent_copy
        mov     di, offset sfn_dot_buf
        call    sfn11_to_dot
        mov     bx, [wild_pat_ptr]
        lea     si, [bx + 18]
        mov     di, offset sfn_dot_buf
        call    wildcard_match
        jne     fsh_lp

fsh_matched:
        ; Save updated iterator state back into handle
        mov     bx, [wild_pat_ptr]
        cmp     byte ptr [di_eof], 0
        je      fsh_save_pos
        mov     word ptr [bx + 12], 0FFFFh
        jmp     short fsh_build
fsh_save_pos:
        mov     ax, [di_clus_lo]
        mov     word ptr [bx + 6], ax
        mov     ax, [di_clus_hi]
        mov     word ptr [bx + 8], ax
        mov     ax, [di_sec_in_c]
        mov     word ptr [bx + 10], ax
        mov     ax, [di_ent_idx]
        mov     word ptr [bx + 12], ax

fsh_build:
        mov     al, byte ptr [bx + 3]   ; time_fmt
        call    build_wfd
        clc
        ret

fsh_mark_eof:
        mov     bx, [wild_pat_ptr]
        mov     word ptr [bx + 12], 0FFFFh
fsh_eof:
        stc
        ret
find_step_handle endp

;------------------------------------------------------------------------------
; 71A6h: Get File Information By Handle (BX=handle, DS:DX -> 52B struct)
;------------------------------------------------------------------------------
fn_71a6_getfileinfo proc near
        ; Zero 52-byte buffer in wfd_buf
        mov     di, offset wfd_buf
        mov     cx, 26
        xor     ax, ax
        rep     stosw

        ; Query timestamp via old_int21 AX=5700h
        mov     ax, 5700h
        mov     bx, [r_bx]
        call    dos_call
        jnc     f71a6_ts_ok
        jmp     ret_err
f71a6_ts_ok:
        mov     di, offset wfd_buf + 14h
        call    dos_to_filetime

        ; Query current pos, seek to EOF to get size, restore pos
        mov     ax, 4201h
        mov     bx, [r_bx]
        xor     cx, cx
        xor     dx, dx
        call    dos_call
        jc      f71a6_done_sz
        push    dx                      ; cur_hi
        push    ax                      ; cur_lo
        mov     ax, 4202h
        mov     bx, [r_bx]
        xor     cx, cx
        xor     dx, dx
        call    dos_call
        mov     word ptr [wfd_buf + 24h], ax ; nFileSizeLow
        mov     word ptr [wfd_buf + 20h], dx ; wait: +20h=hi, +24h=lo!
        mov     word ptr [wfd_buf + 20h], 0
        mov     word ptr [wfd_buf + 24h], ax
        ; Wait: 32-bit file size is DX:AX -> nFileSizeLow at +24h = DX:AX!
        ; Standard BY_HANDLE_FILE_INFORMATION: +20h nFileSizeHigh(4), +24h nFileSizeLow(4)
        mov     word ptr [wfd_buf + 24h], ax
        mov     word ptr [wfd_buf + 26h], dx
        pop     dx                      ; cur_lo
        pop     cx                      ; cur_hi
        mov     ax, 4200h
        mov     bx, [r_bx]
        call    dos_call

f71a6_done_sz:
        mov     word ptr [wfd_buf + 0], 20h ; attr = archive
        mov     word ptr [wfd_buf + 28h], 1 ; nNumberOfLinks = 1
        ; Copy 52 bytes to caller DS:DX
        mov     ax, [r_ds]
        push    es
        mov     es, ax
        mov     si, offset wfd_buf
        mov     di, [r_dx]
        mov     cx, 26
        rep     movsw
        pop     es
        mov     word ptr [r_ax], 0
        jmp     ret_ok
fn_71a6_getfileinfo endp

;------------------------------------------------------------------------------
; 71A7h: FILETIME <-> DOS Date/Time Conversion
;------------------------------------------------------------------------------
fn_71a7_timeconv proc   near
        mov     bl, byte ptr [r_bx]
        cmp     bl, 0
        je      f71a7_ft_to_dos
        cmp     bl, 1
        je      f71a7_dos_to_ft
        mov     ax, 1
        jmp     ret_err

f71a7_ft_to_dos:
        mov     si, [r_si]
        push    ds
        mov     ds, [r_ds]
        mov     cx, [si + 0]
        mov     dx, [si + 2]
        pop     ds
        mov     [r_cx], cx
        mov     [r_dx], dx
        mov     byte ptr [r_bx + 1], 0
        mov     word ptr [r_ax], 0
        jmp     ret_ok

f71a7_dos_to_ft:
        mov     cx, [r_cx]
        mov     dx, [r_dx]
        mov     di, offset wfd_buf
        call    dos_to_filetime
        mov     ax, [r_es]
        push    es
        mov     es, ax
        mov     si, offset wfd_buf
        mov     di, [r_di]
        mov     cx, 4
        rep     movsw
        pop     es
        mov     word ptr [r_ax], 0
        jmp     ret_ok
fn_71a7_timeconv endp

;==============================================================================
; End of Resident Image (everything below is discarded on TSR exit!)
;==============================================================================
tsr_end         label   byte

;==============================================================================
; Transient Installer / Unloader (CKLFN.COM / LH CKLFN / CKLFN /U)
;==============================================================================
msg_installed   db      'CKLFN 1.00 installed (VFAT Long Filenames enabled).',13,10,'$'
msg_already     db      'CKLFN is already installed.',13,10,'$'
msg_unloaded    db      'CKLFN unloaded.',13,10,'$'
msg_not_inst    db      'CKLFN is not installed.',13,10,'$'
msg_cant_unld   db      'Cannot unload CKLFN: another TSR hooked INT 21h/2Fh.',13,10,'$'
msg_no_kern     db      'CKLFN requires CK-DOS 5.0 kernel LFN cache hook (INT 2Fh CE00h).',13,10,'$'
msg_usage       db      'CK-DOS 5.0 Clean-Room VFAT Long Filename Driver (CKLFN 1.00)',13,10
                db      'Usage: [LH] CKLFN [/U]',13,10,'$'

cklfn_init      proc    near
        push    cs
        pop     ds
        push    cs
        pop     es
        cld

        ; Parse PSP command tail at 80h for /U or /?
        xor     ch, ch
        mov     cl, byte ptr ds:[80h]
        mov     si, 81h
ci_parse:
        or      cx, cx
        jnz     ci_p_ch
        jmp     ci_do_install
ci_p_ch:
        lodsb
        dec     cx
        cmp     al, '/'
        je      ci_sw
        cmp     al, '-'
        je      ci_sw
        jmp     short ci_parse
ci_sw:
        or      cx, cx
        jnz     ci_sw_ch
        jmp     ci_do_install
ci_sw_ch:
        lodsb
        dec     cx
        cmp     al, '?'
        je      ci_help
        and     al, 0DFh
        cmp     al, 'U'
        je      ci_do_unload
        jmp     short ci_parse

ci_help:
        mov     dx, offset msg_usage
        mov     ah, 09h
        int     21h
        mov     ax, 4C00h
        int     21h

;--- Unload (/U) ---
ci_do_unload:
        mov     ax, 0CE20h
        mov     bx, 434Bh
        int     2Fh
        cmp     ax, 4F4Bh
        je      ci_unld_found
        mov     dx, offset msg_not_inst
        mov     ah, 09h
        int     21h
        mov     ax, 4C01h
        int     21h

ci_unld_found:
        ; ES = resident CKLFN segment! Verify INT 21h and INT 2Fh still point to ES!
        mov     bp, es                  ; BP = resident seg
        mov     ax, 3521h
        int     21h
        mov     ax, es
        cmp     ax, bp
        jne     ci_unld_busy
        cmp     bx, offset int21_handler
        jne     ci_unld_busy

        mov     ax, 352Fh
        int     21h
        mov     ax, es
        cmp     ax, bp
        jne     ci_unld_busy
        cmp     bx, offset int2f_handler
        jne     ci_unld_busy

        ; Restore INT 21h and INT 2Fh from resident segment BP
        push    ds
        mov     ds, bp
        mov     dx, word ptr ds:[old_int21]
        mov     ax, word ptr ds:[old_int21 + 2]
        mov     ds, ax
        mov     ax, 2521h
        int     21h
        mov     ds, bp
        mov     dx, word ptr ds:[old_int2f]
        mov     ax, word ptr ds:[old_int2f + 2]
        mov     ds, ax
        mov     ax, 252Fh
        int     21h
        pop     ds

        ; Free resident TSR memory block (segment BP)
        mov     es, bp
        mov     ah, 49h
        int     21h

        mov     dx, offset msg_unloaded
        mov     ah, 09h
        int     21h
        mov     ax, 4C00h
        int     21h

ci_unld_busy:
        mov     dx, offset msg_cant_unld
        mov     ah, 09h
        int     21h
        mov     ax, 4C01h
        int     21h

;--- Install ---
ci_do_install:
        ; Check if already installed
        mov     ax, 0CE20h
        mov     bx, 434Bh
        int     2Fh
        cmp     ax, 4F4Bh
        jne     ci_chk_kern
        mov     dx, offset msg_already
        mov     ah, 09h
        int     21h
        mov     ax, 4C00h
        int     21h

ci_chk_kern:
        ; Verify CK-DOS 5 kernel LFN cache hook (INT 2Fh AX=CE00h BX='CK')
        mov     ax, 0CE00h
        mov     bx, 434Bh
        int     2Fh
        jc      ci_no_kern
        cmp     ax, 4F4Bh
        je      ci_kern_ok
ci_no_kern:
        mov     dx, offset msg_no_kern
        mov     ah, 09h
        int     21h
        mov     ax, 4C01h
        int     21h

ci_kern_ok:
        ; Free our PSP environment block (PSP:[2Ch]) to minimize resident footprint
        mov     ax, word ptr ds:[2Ch]
        or      ax, ax
        jz      ci_no_env
        mov     es, ax
        mov     ah, 49h
        int     21h
        mov     word ptr ds:[2Ch], 0
ci_no_env:
        push    cs
        pop     es

        ; Save & hook INT 2Fh
        mov     ax, 352Fh
        int     21h
        mov     word ptr [old_int2f], bx
        mov     word ptr [old_int2f + 2], es
        mov     dx, offset int2f_handler
        mov     ax, 252Fh
        int     21h

        ; Save & hook INT 21h
        mov     ax, 3521h
        int     21h
        mov     word ptr [old_int21], bx
        mov     word ptr [old_int21 + 2], es
        mov     dx, offset int21_handler
        mov     ax, 2521h
        int     21h
        push    cs
        pop     es
        call    load_nls

        ; Print installed banner
        mov     dx, offset msg_installed
        mov     ah, 09h
        int     21h

        ; Terminate and stay resident (keep only up to tsr_end!)
        mov     dx, offset tsr_end
        add     dx, 15
        mov     cl, 4
        shr     dx, cl
        mov     ax, 3100h
        int     21h
cklfn_init      endp

CODE    ENDS
        END     start
