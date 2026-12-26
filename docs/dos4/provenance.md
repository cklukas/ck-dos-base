---
title: MS-DOS 4.00 Reference Provenance
description: Provenance, MIT licensing, encoding-repair lineage, and strict isolation of historical tools in third_party/ms-dos-4.
---
# MS-DOS 4.00 Reference Provenance

`CK-DOS 4.0` preserves the open-source 1988 MS-DOS 4.00 source release as an immutable, reproducible baseline on `main`.

## Upstream MIT Snapshot (`third_party/ms-dos-4`)

- **Original Release:** Published under the MIT License by Microsoft and IBM at `https://github.com/microsoft/MS-DOS`.
- **Encoding-Repaired Snapshot:** Vendored from `https://github.com/chasonr/MS-DOS.git` (`release-1`, commit `95deabd0d309ac8157f0c738a22910508de64050`, tree `a74039742f9f419a138d3eb613a285ef7ef43ccb`), restoring original CP437 byte sequences damaged by UTF-8 conversion in the initial archive.
- **License Preservation:** Retained verbatim at `third_party/ms-dos-4/LICENSE` and `NOTICE`.

## Changes to the snapshot

The snapshot is changed only where a latent defect in the source makes the
`ckcl` build behave differently from Microsoft's own build. Each change is
listed under `local_changes` in `docs/MSDOS_SOURCE.lock.json`, with the
snapshot's SHA-256 of the file, the changed file's, and the reason.

| File | Change | Why |
|---|---|---|
| `src/CMD/ATTRIB/ATTRIBA.ASM` | `_GETPSPBYTE` and `_PUTPSPBYTE` save and restore SI and DI | They loaded SI and DI without saving them. MS C 5.1 keeps ATTRIB's loop counters on the frame, so the original ATTRIB.EXE works; `ckcl` keeps them in SI and DI, as the C convention allows, and ATTRIB failed with "Extended Error 2". |
| `src/CMD/ATTRIB/ATTRIB.C` | `Regular_attrib()` declares `char string[17]` | It stores the NUL at `string[16]`. In MS C 5.1's frame that byte lands on `status`, which is 0 there; in `ckcl`'s it lands on the saved BP and ATTRIB faulted after listing a file. |
| `src/MAPPER/SETINT24.ASM` | `set_int24_vector` returns with a plain `RET` | It takes no arguments but returned with `RET 2`, so its caller returned through a shifted stack, and BACKUP ended without a word before it read its command line. |
| `src/MAPPER/QFILEINF.ASM` | DosQFileInfo stores the attributes through `BufferPtr` | It stored them in the caller's stack at the buffer structure's offset and cut the name that RESTORE used next. |
| `src/CMD/REPLACE/REPLACE.C` | `_psp` is `extern`; the paths are compared without keeping the result in `status`, which starts as `NOERROR` | REPLACE defined the runtime's `_psp` a second time. With `cklink` it kept its own, which is 0, and found no files. The runtime's `strcmp` returns the difference, and 2 was taken for the answer No. |
| `src/CMD/RESTORE/RESTORE.C` | the unused near pointer `buf_pointer` is gone | It overlapped the far pointer of the same name, so files of more than about 1000 bytes came out empty and RESTORE hung. |
| `src/CMD/RESTORE/RTDO.C` | as in `RESTORE.C`; `(attributes & SUBDIR) == SUBDIR` has parentheses | The same overlap; the test for a directory compared before it masked. |
| `src/CMD/RESTORE/RESTPARS.C` | `argv2_has_switch` and `backdir` start as `FALSE` | Two flags of the path check were used without a value. |
| `src/CMD/RESTORE/RTFILE1.C` | `fsinfo_buf` is a structure, not a pointer without a value | With a full target disk DosQFSInfo wrote through whatever the stack held. |

CK-DOS 5 carries the same changes.

## Zero Historical Binary Execution

Although the preserved `third_party/ms-dos-4` snapshot contains 1988 build tools as part of its historical archive, `ckdist` **never executes them and never ships them in native SDK packages**:

1. During `ckdist verify-build` and `ckdist release`, only `third_party/ms-dos-4/src` is staged into a clean temporary workspace.
2. Freshly compiled clean-room runtime archives (`SLIBCE.LIB`, `COMSUBS.LIB`, `CASSFAR.LIB`) are installed from `runtime/`.
3. Host-native `ckcl`, `ckmasm`, `cklink`, `cklib`, `cknmake`, `ckexe2bin`, and message builders compile all **60** source directories from scratch.
4. Every one of the **654** resulting `.OBJ`, `.LIB`, `.BIN`, `.SYS`, `.COM`, and `.EXE` outputs is verified byte-for-byte against [the pinned SHA-256 manifest](manifest-summary.md).
