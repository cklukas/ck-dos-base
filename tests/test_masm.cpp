// Copyright (c) 2026 C. Klukas
// SPDX-License-Identifier: MIT
//
// MASM 5.10 compatibility fixtures. Each expectation pins a rule measured
// from a reference-produced object so a regression names itself.
#include "test_harness.hpp"

#include <cstdio>
#include <filesystem>
#include <fstream>
#include <string>
#include <vector>

#include "dosbase/devtools/masm.hpp"
#include "dosbase/devtools/omf_record.hpp"

namespace {
using dosbase::devtools::MasmOptions;
using dosbase::devtools::MasmResult;
using dosbase::devtools::masm_assemble;
using dosbase::devtools::parse_omf_records;

std::filesystem::path fixture_dir() {
    const std::filesystem::path dir =
        std::filesystem::temp_directory_path() / "dosbase-masm-fixtures";
    std::filesystem::create_directories(dir);
    return dir;
}

// Writes `source` and assembles it as `name`.
MasmResult assemble_result(const std::string& name, const std::string& source) {
    const std::filesystem::path dir = fixture_dir();
    std::ofstream stream(dir / name, std::ios::binary | std::ios::trunc);
    stream << source;
    stream.close();
    MasmOptions options;
    options.preserve_public_case = true;
    const std::filesystem::path previous = std::filesystem::current_path();
    std::filesystem::current_path(dir);
    MasmResult result = masm_assemble(name, options);
    std::filesystem::current_path(previous);
    return result;
}

// The object bytes of `source`; any error fails the test.
std::vector<std::uint8_t> assemble(const std::string& name, const std::string& source) {
    const MasmResult result = assemble_result(name, source);
    for (const std::string& error : result.errors) {
        throw std::runtime_error("ckmasm: " + error);
    }
    return result.object;
}

std::string hex(const std::vector<std::uint8_t>& bytes) {
    std::string out;
    char buffer[4];
    for (std::uint8_t byte : bytes) {
        std::snprintf(buffer, sizeof buffer, "%02x", byte);
        out += buffer;
    }
    return out;
}

// The LEDATA payload of the first segment carrying data.
std::vector<std::uint8_t> code_bytes(const std::vector<std::uint8_t>& object) {
    for (const auto& record : parse_omf_records(object, 0, true)) {
        if (record.type == 0xA0) {
            return {record.body.begin() + 3, record.body.end()};
        }
    }
    return {};
}

const char* kPrologue =
    "code segment byte public 'code'\n"
    "        assume cs:code\n"
    "start proc far\n";
const char* kEpilogue =
    "start endp\n"
    "code ends\n"
    "        end\n";
}  // namespace

DOSBASE_TEST(masm_prefers_the_accumulator_immediate_form) {
    // EXIT.OBJ: `cmp ax,1` is 3D 01 00, never the shorter 83 F8 01 -- the
    // accumulator form wins for AX regardless of the immediate's size.
    const auto object = assemble("acc.asm", std::string(kPrologue) +
                                                "        cmp ax,1\n"
                                                "        cmp bx,1\n" +
                                                kEpilogue);
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(object)), std::string{"3d010083fb01"});
}

DOSBASE_TEST(masm_pads_a_relaxed_forward_jmp_with_a_nop) {
    // BEEP.OBJ: a forward JMP without SHORT reserves the near form in pass
    // 1; pass 2 finds the target in range and emits EB xx 90, keeping every
    // later offset stable. A backward JMP is short outright.
    const auto object = assemble("jmp.asm", std::string(kPrologue) +
                                                "back:   nop\n"
                                                "        jmp fwd\n"
                                                "        nop\n"
                                                "fwd:    jmp back\n" +
                                                kEpilogue);
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(object)), std::string{"90eb029090ebf9"});
}

DOSBASE_TEST(masm_elides_a_default_segment_override) {
    // GETCNTRY.OBJ: ds:[si] emits bare 8B 04 -- DS is [si]'s default -- while
    // es:[di+4] really carries the 26 prefix.
    const auto object = assemble("ovr.asm", std::string(kPrologue) +
                                                "        mov ax,ds:[si]\n"
                                                "        mov es:[di+4],ax\n" +
                                                kEpilogue);
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(object)), std::string{"8b0426894504"});
}

DOSBASE_TEST(masm_sizes_struc_fields_and_far_returns) {
    // CHDIR.OBJ: the str STRUC's fields land at 0/2/6/10, `size str` is 14,
    // and RET in a FAR proc encodes CA with the operand.
    const auto object = assemble("struc.asm",
                                 "str struc\n"
                                 "old_bp dw ?\n"
                                 "return dd ?\n"
                                 "dtrm   dd 0h\n"
                                 "dnam   dd ?\n"
                                 "str ends\n" +
                                     std::string(kPrologue) +
                                     "        mov dx,word ptr [bp].dnam\n"
                                     "        ret size str - 6\n" +
                                     kEpilogue);
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(object)), std::string{"8b560aca0800"});
}

DOSBASE_TEST(masm_restores_outer_proc_distance_after_nested_endp) {
    // NESTPROC.OBJ, assembled with MASM 5.10: the inner near procedure's RET
    // is C3, then its ENDP restores the enclosing far procedure so the outer
    // RET is CB.
    const auto object = assemble("nestproc.asm",
                                 "code segment byte public 'code'\n"
                                 "        assume cs:code\n"
                                 "outer proc far\n"
                                 "inner proc near\n"
                                 "        ret\n"
                                 "inner endp\n"
                                 "        ret\n"
                                 "outer endp\n"
                                 "code ends\n"
                                 "        end\n");
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(object)), std::string{"c3cb"});
}

DOSBASE_TEST(masm_encodes_movsx_from_byte_register) {
    // MOVSX is supported for the MEMM/XMAEM 386 sources; keep the behavior
    // explicit rather than listing the instruction in the refusal fixture.
    const auto object = assemble("movsx.asm", std::string(kPrologue) +
                                                  "        movsx ax,bl\n" +
                                                  kEpilogue);
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(object)), std::string{"0fbec3"});
}

DOSBASE_TEST(masm_emits_extdef_and_extern_fixups) {
    // SFILEINF.OBJ: EXTDEF sits between SEGDEF and PUBDEF with type byte 0;
    // a data reference to the external gets a FIXUPP whose fixdata 0x56 is
    // frame F_TARG, target T_EXT.
    const auto object = assemble("ext.asm", std::string(kPrologue) +
                                                "        extrn Outside:word\n"
                                                "        mov bx,Outside\n" +
                                                kEpilogue);
    std::vector<std::uint8_t> extdef;
    std::vector<std::uint8_t> fixupp;
    bool extdef_before_pubdef = false;
    bool pubdef_seen = false;
    for (const auto& record : parse_omf_records(object, 0, true)) {
        if (record.type == 0x8C) {
            extdef = record.body;
            extdef_before_pubdef = !pubdef_seen;
        }
        if (record.type == 0x90) pubdef_seen = true;
        if (record.type == 0x9C) fixupp = record.body;
        DOSBASE_TEST_EXPECT(record.checksum_valid());
    }
    DOSBASE_TEST_EXPECT_EQ(hex(extdef), std::string{"074f75747369646500"});
    DOSBASE_TEST_EXPECT(extdef_before_pubdef);
    // The extern was declared inside 'code' under `assume cs:code`, so the
    // reference synthesizes a 2E prefix (CHARIN.OBJ) -- the zeroed word sits
    // at data offset 3. locat 0xC403; fixdata 0x06 = frame F_SEG of the
    // declaring segment, target T_EXT (F_CLOSE.OBJ); frame 1, extern 1.
    DOSBASE_TEST_EXPECT_EQ(hex(fixupp), std::string{"c403060101"});
}

DOSBASE_TEST(masm_frames_es_overridden_accumulator_store_at_use) {
    // Real MASM 5.10 EXTFRAME.OBJ: even though VECTOR is declared inside
    // OTHER, the explicit ES: store under ASSUME ES:MAIN frames its offset
    // relocation through MAIN. AX selects the compact A3 encoding.
    const auto object = assemble("extframe.asm",
                                 "other segment para public 'code'\n"
                                 "        extrn vector:dword\n"
                                 "other ends\n"
                                 "main segment para public 'code'\n"
                                 "        assume es:main\n"
                                 "        mov word ptr es:vector + word,ax\n"
                                 "main ends\n"
                                 "        end\n");
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(object)),
                              std::string{"26a30000"});
    std::vector<std::uint8_t> fixupp;
    for (const auto& record : parse_omf_records(object, 0, true)) {
        if (record.type == 0x9C) fixupp = record.body;
    }
    DOSBASE_TEST_EXPECT_EQ(hex(fixupp),
                              std::string{"c4020202010200"});
}

DOSBASE_TEST(masm_frames_based_externals_through_default_ds) {
    // Real MASM 5.10 DSFRAME.OBJ: indexed EXTWORD/EXTABS references frame
    // through the DATA segment currently ASSUMEd to DS. Direct references
    // to the same externals remain framed by their external targets.
    const auto object = assemble("dsframe.asm",
                                 "data segment word public 'data'\n"
                                 "data ends\n"
                                 "extrn extword:word\n"
                                 "extrn extabs:abs\n"
                                 "code segment word public 'code'\n"
                                 "        assume cs:code,ds:data\n"
                                 "        mov ax,extword[bx]\n"
                                 "        mov ax,extabs[bx]\n"
                                 "        mov ax,extword\n"
                                 "        mov ax,extabs\n"
                                 "code ends\n"
                                 "        end\n");
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(object)),
                              std::string{"8b8700008b870000a10000b80000"});
    std::vector<std::uint8_t> fixupp;
    for (const auto& record : parse_omf_records(object, 0, true)) {
        if (record.type == 0x9C) fixupp = record.body;
    }
    DOSBASE_TEST_EXPECT_EQ(
        hex(fixupp),
        std::string{"c402060102c406060101c409260202c40c260101"});
}

DOSBASE_TEST(masm_segment_qualified_far_pointer_data_is_relocated) {
    // MS-DOS 4 APPEND's `pars_off dd cseg: SysParse` names the frame of a
    // forward label explicitly. It is the same pointer32 relocation as a
    // plain `dd SysParse` inside CSEG, not a zero far pointer.
    const auto fixups_of = [](const char* item) {
        const std::string source = std::string{"cseg segment public para 'CODE'\n"} + item +
                                   "\nfoo:   nop\ncseg ends\n        end\n";
        std::vector<std::uint8_t> fixupp;
        for (const auto& record : parse_omf_records(assemble("segptr.asm", source), 0, true)) {
            if (record.type == 0x9C) fixupp = record.body;
        }
        return hex(fixupp);
    };
    const std::string plain = fixups_of("p      dd foo");
    DOSBASE_TEST_EXPECT(!plain.empty());
    DOSBASE_TEST_EXPECT_EQ(fixups_of("p      dd cseg: foo"), plain);
    DOSBASE_TEST_EXPECT_EQ(fixups_of("p      dd cseg:foo"), plain);
}

DOSBASE_TEST(masm_keeps_parenthesized_offset_data_relocations) {
    // Real MASM 5.10 OFFPAREN.OBJ: parentheses around the whole OFFSET or
    // around its target are decoration. All three words are zero in LEDATA
    // and carry identical offset16 relocations to TARGET at offset 6.
    const auto object = assemble("offparen.asm",
                                 "code segment byte public 'code'\n"
                                 "        assume cs:code\n"
                                 "        dw (offset target)\n"
                                 "        dw offset target\n"
                                 "        dw offset (target)\n"
                                 "target: nop\n"
                                 "code ends\n"
                                 "        end\n");
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(object)),
                              std::string{"00000000000090"});
    std::vector<std::uint8_t> fixupp;
    for (const auto& record : parse_omf_records(object, 0, true)) {
        if (record.type == 0x9C) fixupp = record.body;
    }
    DOSBASE_TEST_EXPECT_EQ(
        hex(fixupp),
        std::string{"c4000001010600c4020001010600c4040001010600"});
}

DOSBASE_TEST(masm_label_distance_in_a_memory_operand_has_no_fixup) {
    // `s[bx-offset x]` addresses BX plus the distance from X to S.  Only the
    // first label was relocated, so the linker added the segment's address in
    // its group once more.  A single label keeps its fixup.
    const auto fixups_of = [](const std::string& operand, const char* code) {
        const auto object = assemble("labdist.asm",
                                     "code segment word public 'code'\n"
                                     "        assume cs:code,ds:code\n"
                                     "        db 16 dup (0)\n"
                                     "x       db 4 dup (0)\n"
                                     "s       dw 1\n"
                                     "        mov ax," + operand + "\n"
                                     "code ends\n"
                                     "        end\n");
        const std::string bytes = hex(code_bytes(object));
        DOSBASE_TEST_EXPECT_EQ(bytes.substr(bytes.size() - 8), std::string{code});
        std::size_t count = 0;
        for (const auto& record : parse_omf_records(object, 0, true)) {
            if (record.type == 0x9C) ++count;
        }
        return count;
    };
    DOSBASE_TEST_EXPECT_EQ(fixups_of("s[bx-offset x]", "8b870400"), std::size_t{0});
    DOSBASE_TEST_EXPECT_EQ(fixups_of("[bx+offset s-offset x]", "8b870400"), std::size_t{0});
    DOSBASE_TEST_EXPECT_EQ(fixups_of("s-x[bx]", "8b870400"), std::size_t{0});
    DOSBASE_TEST_EXPECT_EQ(fixups_of("s[bx]", "8b870000"), std::size_t{1});
    DOSBASE_TEST_EXPECT_EQ(fixups_of("s[bx-2]", "8b870000"), std::size_t{1});
}

DOSBASE_TEST(masm_keeps_seg_relocation_kind_in_memory_immediates) {
    // Real MASM 5.10 OFFPAREN.OBJ: storing SEG directly to memory carries a
    // base relocation at data offset 2; storing OFFSET carries offset16 at 7.
    const auto object = assemble("memseg.asm",
                                 "code segment byte public 'code'\n"
                                 "        assume cs:code\n"
                                 "        mov word ptr [bx],seg code\n"
                                 "        mov word ptr [bx+2],offset target\n"
                                 "target: nop\n"
                                 "code ends\n"
                                 "        end\n");
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(object)),
                              std::string{"c7070000c74702000090"});
    std::vector<std::uint8_t> fixupp;
    for (const auto& record : parse_omf_records(object, 0, true)) {
        if (record.type == 0x9C) fixupp = record.body;
    }
    DOSBASE_TEST_EXPECT_EQ(hex(fixupp),
                              std::string{"c802040101c4070001010900"});
}

DOSBASE_TEST(masm_pads_a_byte_store_through_a_late_extern_alias) {
    // Real MASM 5.10 LATALIAS.OBJ: when the EQU precedes its EXTRN, pass 1
    // reserves a word store and pass 2 emits C6 plus a NOP. An alias declared
    // after its EXTRN is typed in pass 1 and needs no pad.
    const auto object = assemble("latalias.asm",
                                 "fields struc\n"
                                 "pad db ?\n"
                                 "flag db ?\n"
                                 "fields ends\n"
                                 "late equ late_ext\n"
                                 "extrn late_ext:byte\n"
                                 "extrn early_ext:byte\n"
                                 "early equ early_ext\n"
                                 "code segment byte public 'code'\n"
                                 "        assume cs:code\n"
                                 "        mov late.flag,0\n"
                                 "        mov early.flag,0\n"
                                 "code ends\n"
                                 "        end\n");
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(object)),
                              std::string{"c60600000090c606000000"});
    std::vector<std::uint8_t> fixupp;
    for (const auto& record : parse_omf_records(object, 0, true)) {
        if (record.type == 0x9C) fixupp = record.body;
    }
    DOSBASE_TEST_EXPECT_EQ(hex(fixupp),
                              std::string{"c4022201010100c4082202020100"});
}

DOSBASE_TEST(masm_pads_test_through_a_late_extern_alias) {
    // Real MASM 5.10 LATETEST.OBJ: pass 1 reserves an untyped alias as a
    // word TEST; after EXTRN supplies the byte type, pass 2 emits F6 plus a
    // trailing NOP to preserve the reserved length.
    const auto object = assemble("latetest.asm",
                                 "fields struc\n"
                                 "pad db ?\n"
                                 "flag db ?\n"
                                 "fields ends\n"
                                 "late equ late_ext\n"
                                 "extrn late_ext:byte\n"
                                 "code segment byte public 'code'\n"
                                 "        assume cs:code\n"
                                 "        test late.flag,1\n"
                                 "code ends\n"
                                 "        end\n");
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(object)),
                              std::string{"f60600000190"});
    std::vector<std::uint8_t> fixupp;
    for (const auto& record : parse_omf_records(object, 0, true)) {
        if (record.type == 0x9C) fixupp = record.body;
    }
    DOSBASE_TEST_EXPECT_EQ(hex(fixupp),
                              std::string{"c4022201010100"});
}

DOSBASE_TEST(masm_keeps_word_immediate_that_sizes_untyped_memory) {
    // Real MASM 5.10 ALUSIZE.OBJ: when the word-valued immediate is what
    // establishes an otherwise untyped memory operand's width, MASM keeps
    // 81 /digit iw. An explicit WORD PTR makes 83 /digit ib available.
    const auto object = assemble("alusize.asm",
                                 ".386p\n"
                                 "fields struc\n"
                                 "pad db ?\n"
                                 "opt dw ?\n"
                                 "fields ends\n"
                                 "code segment use16 word public 'code'\n"
                                 "        assume cs:code\n"
                                 "        xor [bx],0ffffh\n"
                                 "        xor word ptr [bx],0ffffh\n"
                                 "        and [bx],0fff0h\n"
                                 "        and word ptr [bx],0fff0h\n"
                                 "        and [bx]+opt,0fff0h\n"
                                 "        cmp word ptr [bx],1\n"
                                 "code ends\n"
                                 "        end\n");
    DOSBASE_TEST_EXPECT_EQ(
        hex(code_bytes(object)),
        std::string{"8137ffff8337ff8127f0ff8327f0836701f0833f01"});
}

DOSBASE_TEST(masm_preserves_size_of_forward_derived_equate) {
    // Real MASM 5.10 FWDEQU.OBJ: DELTA and PARAS are defined before their
    // source labels. Although PARAS is 10h by its pass-2 use, SUB retains
    // the pass-1 memory-sized reservation by padding the accumulator form.
    const auto object = assemble("fwdequ.asm",
                                 "delta equ (target - base)\n"
                                 "paras equ (delta / 10h)\n"
                                 "code segment word public 'code'\n"
                                 "        assume cs:code\n"
                                 "base label byte\n"
                                 "        org $+160\n"
                                 "target:\n"
                                 "        sub ax,paras\n"
                                 "code ends\n"
                                 "        end\n");
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(object)),
                              std::string{"2d0a0090"});
}

DOSBASE_TEST(masm_preserves_offset_relocation_through_equate) {
    // Real MASM 5.10 EQUOFF.OBJ: folding an OFFSET-external expression into
    // an EQU preserves its target, STACK frame, and -40 addend. The compare
    // therefore uses the full relocated immediate form, not 83 FC D8.
    const auto object = assemble("equoff.asm",
                                 "stack segment para stack 'stack'\n"
                                 "extrn kstack_top:byte\n"
                                 "stack ends\n"
                                 "vmt_stack equ offset stack:kstack_top - 40\n"
                                 "code segment word public 'code'\n"
                                 "        assume cs:code,ss:nothing\n"
                                 "        cmp sp,vmt_stack\n"
                                 "code ends\n"
                                 "        end\n");
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(object)),
                              std::string{"81fc0000"});
    std::vector<std::uint8_t> fixupp;
    for (const auto& record : parse_omf_records(object, 0, true)) {
        if (record.type == 0x9C) fixupp = record.body;
    }
    DOSBASE_TEST_EXPECT_EQ(hex(fixupp),
                              std::string{"c402020101d8ff"});
}

DOSBASE_TEST(masm_distinguishes_this_label_from_this_difference) {
    // Real MASM 5.10 THISEQU.OBJ: `HERE EQU THIS BYTE` is a DATA-relative
    // label, but adding `- START` makes LEN an absolute constant. Their
    // PUBDEF records therefore have different headers despite equal values.
    const auto object = assemble("thisequ.asm",
                                 "data segment word public 'data'\n"
                                 "START label byte\n"
                                 "        db 5 dup (0)\n"
                                 "        public LEN,HERE\n"
                                 "LEN equ this byte - START\n"
                                 "HERE equ this byte\n"
                                 "data ends\n"
                                 "        end\n");
    std::vector<std::vector<std::uint8_t>> pubdefs;
    for (const auto& record : parse_omf_records(object, 0, true)) {
        if (record.type == 0x90) pubdefs.push_back(record.body);
    }
    DOSBASE_TEST_EXPECT_EQ(pubdefs.size(), std::size_t{2});
    DOSBASE_TEST_EXPECT_EQ(hex(pubdefs[0]),
                              std::string{"00000000034c454e050000"});
    DOSBASE_TEST_EXPECT_EQ(hex(pubdefs[1]),
                              std::string{"00010448455245050000"});
}

DOSBASE_TEST(masm_uses_32bit_records_and_addresses_for_use32_absolute_segment) {
    // Real MASM 5.10 ABS32.OBJ: an absolute segment declared under .386P
    // defaults to USE32. Its initialized DUP is LIDATA32 (A3), and direct
    // references from USE16 code carry 67 + disp32 with offset32 fixups.
    const auto object = assemble("abs32.asm",
                                 ".386p\n"
                                 "abs32 segment at 80h\n"
                                 "X db 6 dup (0)\n"
                                 "abs32 ends\n"
                                 "code segment use16 word public 'code'\n"
                                 "        assume cs:code,ds:abs32\n"
                                 "        mov cx,[X]\n"
                                 "        mov ax,[X+2]\n"
                                 "code ends\n"
                                 "        end\n");
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(object)),
                              std::string{"678b0d0000000067a100000000"});
    std::vector<std::uint8_t> lidata32;
    std::vector<std::uint8_t> fixupp;
    for (const auto& record : parse_omf_records(object, 0, true)) {
        if (record.type == 0xA3) lidata32 = record.body;
        if (record.type == 0x9C) fixupp = record.body;
    }
    DOSBASE_TEST_EXPECT_EQ(
        hex(lidata32),
        std::string{"01000000000600000001000100000000000100"});
    DOSBASE_TEST_EXPECT_EQ(hex(fixupp),
                              std::string{"e403040101e4090001010200"});
}

DOSBASE_TEST(masm_frames_same_segment_data_offset_by_segment) {
    // Real MASM 5.10 SAMEFIX.OBJ: a data word pointing at a label in its own
    // segment uses F_SEG DATA, even though DATA belongs to DG and no ASSUME
    // is active at the directive.
    const auto object = assemble("samefix.asm",
                                 "dg group data\n"
                                 "data segment word public 'data'\n"
                                 "TARGET db 0\n"
                                 "POINTER dw offset TARGET\n"
                                 "data ends\n"
                                 "        end\n");
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(object)),
                              std::string{"000000"});
    std::vector<std::uint8_t> fixupp;
    for (const auto& record : parse_omf_records(object, 0, true)) {
        if (record.type == 0x9C) fixupp = record.body;
    }
    DOSBASE_TEST_EXPECT_EQ(hex(fixupp),
                              std::string{"c401040101"});
}

DOSBASE_TEST(masm_keeps_org_overlay_fixups_with_their_data_record) {
    // Real MASM 5.10 ORGFX.OBJ: the original three-entry table and the ORG
    // replacement each have their own LEDATA/FIXUPP pair. Relocations at
    // offset 4 in the segment therefore occur once in each record, not twice
    // in both records merely because the segment offsets overlap.
    const auto object = assemble("orgfx.asm",
                                 "code segment word public 'code'\n"
                                 "        assume cs:code\n"
                                 "table:\n"
                                 "        rept 3\n"
                                 "        jmp default\n"
                                 "        endm\n"
                                 "table_end:\n"
                                 "        org table+3\n"
                                 "        jmp special\n"
                                 "        org table_end\n"
                                 "        db 200 dup (0)\n"
                                 "default:\n"
                                 "        nop\n"
                                 "special:\n"
                                 "        nop\n"
                                 "code ends\n"
                                 "        end\n");
    std::vector<std::string> fixupps;
    for (const auto& record : parse_omf_records(object, 0, true)) {
        if (record.type == 0x9C) fixupps.push_back(hex(record.body));
    }
    DOSBASE_TEST_EXPECT_EQ(
        fixupps,
        (std::vector<std::string>{
            "8401000101d1008404000101d1008407000101d100",
            "8401000101d200"}));
}

DOSBASE_TEST(masm_relocates_parenthesized_external_offset_difference) {
    // Real MASM 5.10 OFFDIFF.OBJ: this is the data expression used by the
    // INDEINS long-condition macros. The word is zero and the external's
    // -4 addend rides in an F_EXT/T_EXT fixup.
    const auto object = assemble("offdiff.asm",
                                 "code segment word public 'code'\n"
                                 "        assume cs:code\n"
                                 "        extrn ext:near\n"
                                 "temp = $\n"
                                 "        db 0fh,85h\n"
                                 "        dw (offset ext)-(temp+4)\n"
                                 "code ends\n"
                                 "        end\n");
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(object)),
                              std::string{"0f850000"});
    std::vector<std::uint8_t> fixupp;
    for (const auto& record : parse_omf_records(object, 0, true)) {
        if (record.type == 0x9C) fixupp = record.body;
    }
    DOSBASE_TEST_EXPECT_EQ(hex(fixupp),
                              std::string{"c402220101fcff"});
}

DOSBASE_TEST(masm_relocates_abs_externals_used_as_based_fields) {
    // Real MASM 5.10 ABSFIELD.OBJ: an ABS external selected after [BX]
    // occupies a disp16 field and relocates that field. A numeric suffix is
    // the fixup displacement; the instruction bytes remain zeroed.
    const auto object = assemble("absfield.asm",
                                 "code segment word public 'code'\n"
                                 "        assume cs:code\n"
                                 "        extrn field:abs\n"
                                 "start:\n"
                                 "        mov word ptr [bx].field,ax\n"
                                 "        mov word ptr [bx].field,offset start\n"
                                 "        mov [bx].field+2,cs\n"
                                 "code ends\n"
                                 "        end\n");
    DOSBASE_TEST_EXPECT_EQ(
        hex(code_bytes(object)),
        std::string{"89870000c787000000008c8f0000"});
    std::vector<std::uint8_t> fixupp;
    for (const auto& record : parse_omf_records(object, 0, true)) {
        if (record.type == 0x9C) fixupp = record.body;
    }
    DOSBASE_TEST_EXPECT_EQ(
        hex(fixupp),
        std::string{
            "c402260101c406260101c408040101c40c2201010200"});
}

DOSBASE_TEST(masm_relocates_abs_externals_in_byte_data) {
    // Real MASM 5.10 ABSBYTE.OBJ: DB leaves each ABS external byte zero and
    // emits an F_EXT/T_EXT low-byte fixup at its LEDATA offset.
    const auto object = assemble("absbyte.asm",
                                 "        extrn e_cr:abs\n"
                                 "data segment word public 'data'\n"
                                 "        db 'X',e_cr,e_cr\n"
                                 "data ends\n"
                                 "        end\n");
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(object)),
                              std::string{"580000"});
    std::vector<std::uint8_t> fixupp;
    for (const auto& record : parse_omf_records(object, 0, true)) {
        if (record.type == 0x9C) fixupp = record.body;
    }
    DOSBASE_TEST_EXPECT_EQ(hex(fixupp),
                              std::string{"c001260101c002260101"});
}

DOSBASE_TEST(masm_fixupp_cap_preflights_extended_indices_as_one_byte) {
    // Real MASM 5.10 FIXCAPX.OBJ: the preflight accepts a 1019-byte logical
    // body, then index 128 extends twice and the emitted FIXUPP body reaches
    // 1021 bytes. The following word starts a new LEDATA/FIXUPP pair.
    std::string source = "data segment word public 'data'\n";
    char external[5];
    for (int index = 1; index <= 128; ++index) {
        if (index == 99) continue;
        std::snprintf(external, sizeof external, "X%03d", index);
        source += std::string{"        extrn "} + external + ":abs\n";
    }
    source += "        extrn X099:abs\n"
              "        rept 200\n"
              "        dw offset X001\n"
              "        endm\n"
              "        dw offset X001+1\n"
              "        dw offset X001+2\n"
              "        dw offset X099\n"
              "        dw offset X001\n"
              "data ends\n"
              "        end\n";
    const auto object = assemble("fixcapx.asm", source);
    std::vector<std::size_t> ledata_bodies;
    std::vector<std::size_t> fixupp_bodies;
    for (const auto& record : parse_omf_records(object, 0, true)) {
        if (record.type == 0xA0) ledata_bodies.push_back(record.body.size());
        if (record.type == 0x9C) fixupp_bodies.push_back(record.body.size());
    }
    DOSBASE_TEST_EXPECT_EQ(
        ledata_bodies, (std::vector<std::size_t>{409, 5}));
    DOSBASE_TEST_EXPECT_EQ(
        fixupp_bodies, (std::vector<std::size_t>{1021, 5}));
}

DOSBASE_TEST(masm_relocates_offset_label_in_struc_override_lidata) {
    // Real MASM 5.10 STROFF.OBJ: OFFSET in a structure initializer leaves
    // the two-byte field zero and attaches its relocation to the LIDATA.
    const auto object = assemble("stroff.asm",
                                 "entry struc\n"
                                 "pointer dw 0\n"
                                 "value db 0\n"
                                 "entry ends\n"
                                 "code segment word public 'code'\n"
                                 "target db 0\n"
                                 "table entry <offset target,1>\n"
                                 "code ends\n"
                                 "        end\n");
    std::vector<std::uint8_t> lidata;
    std::vector<std::uint8_t> fixupp;
    for (const auto& record : parse_omf_records(object, 0, true)) {
        if (record.type == 0xA2) lidata = record.body;
        if (record.type == 0x9C) fixupp = record.body;
    }
    DOSBASE_TEST_EXPECT_EQ(
        hex(lidata),
        std::string{"01010001000000020000010000000101"});
    DOSBASE_TEST_EXPECT_EQ(hex(fixupp),
                              std::string{"c405040101"});
}

DOSBASE_TEST(masm_relocates_label_in_initialized_dup_lidata) {
    // Real MASM 5.10 DUPLABEL.OBJ: one relocation at block-image offset 9
    // applies TARGET's offset to every repetition of the zero word.
    const auto object = assemble("duplabel.asm",
                                 "code segment word public 'code'\n"
                                 "table dw 3 dup(target)\n"
                                 "target db 0\n"
                                 "code ends\n"
                                 "        end\n");
    std::vector<std::uint8_t> lidata;
    std::vector<std::uint8_t> fixupp;
    for (const auto& record : parse_omf_records(object, 0, true)) {
        if (record.type == 0xA2) lidata = record.body;
        if (record.type == 0x9C) fixupp = record.body;
    }
    DOSBASE_TEST_EXPECT_EQ(
        hex(lidata),
        std::string{"0100000300010001000000020000"});
    DOSBASE_TEST_EXPECT_EQ(hex(fixupp),
                              std::string{"c4090001010600"});
}

DOSBASE_TEST(masm_sizes_untyped_store_from_immediate_ptr_cast) {
    // MODEPARS.OBJ's `MOV ES:[DI],BYTE PTR blank`: the PTR cast belongs to
    // the immediate, but it still chooses the byte form for the memory store.
    const auto object = assemble("immptr.asm",
                                 "blank equ ' '\n"
                                 "code segment word public 'code'\n"
                                 "        mov es:[di],byte ptr blank\n"
                                 "code ends\n"
                                 "        end\n");
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(object)),
                              std::string{"26c60520"});
}

DOSBASE_TEST(masm_shadows_bracketed_register_equ_with_type_suffix) {
    // Real MASM 5.10 BRALIAS.OBJ: TYPE in the bracket following PARM_LIST
    // shadows its `[BX]` EQU body; the no-TYPE and literal controls combine.
    const auto object = assemble("bralias.asm",
                                 "parm_list equ [bx]\n"
                                 "current_parm equ di\n"
                                 "entry struc\n"
                                 "value db 0\n"
                                 "item_tag db 0\n"
                                 "entry ends\n"
                                 "code segment word public 'code'\n"
                                 "mov parm_list[current_parm+type entry].item_tag,56h\n"
                                 "mov parm_list[current_parm].item_tag,55h\n"
                                 "mov byte ptr [bx][si],56h\n"
                                 "code ends\n"
                                 "        end\n");
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(object)),
                              std::string{"c6450356c6410155c60056"});
}

DOSBASE_TEST(masm_reaches_system_instruction_label_through_cs) {
    // Real MASM 5.10 SYSLABEL.OBJ: with DS:NOTHING, a bare same-segment
    // LGDT label takes a CS override and retains its offset relocation.
    const auto object = assemble("syslabel.asm",
                                 ".286p\n"
                                 "code segment word public 'code'\n"
                                 "assume cs:code,ds:nothing\n"
                                 "table dw 0,0,0\n"
                                 "lgdt fword ptr table\n"
                                 "code ends\n"
                                 "        end\n");
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(object)),
                              std::string{"0000000000002e0f01160000"});
}

DOSBASE_TEST(masm_folds_same_segment_label_difference_immediate) {
    // RAMDRIVE.OBJ's descriptor selectors are same-segment differences and
    // use MOV-immediate, without a relocation to the first label.
    const auto object = assemble("labdiff.asm",
                                 "code segment word public 'code'\n"
                                 "first db 0,0\n"
                                 "second db 0\n"
                                 "mov ax,second-first\n"
                                 "add di,offset second-offset first\n"
                                 "code ends\n"
                                 "        end\n");
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(object)),
                              std::string{"000000b8020081c70200"});
}

DOSBASE_TEST(masm_orders_names_by_the_seed_tables_hash) {
    // LNAMES, EXTDEF, and PUBDEF walk MASM's name table: buckets ascending
    // by sum of the uppercased bytes mod 451, later insertions first within
    // a bucket. Fitted against all 155 reference objects; the 118 EXTDEF
    // records leave 451 as the only modulus (GETCNTRY.OBJ: BUFFER defined
    // first still lands after DOSXXX/DOS because sum("DOSXXX") = 494 wraps
    // to 43).
    const auto object = assemble("names.asm",
                                 "buffer segment word public 'buffer'\n"
                                 "buffer ends\n" +
                                     std::string(kPrologue) + kEpilogue);
    std::vector<std::string> lnames;
    for (const auto& record : parse_omf_records(object, 0, true)) {
        if (record.type != 0x96) continue;
        std::size_t at = 0;
        while (at < record.body.size()) {
            const std::size_t length = record.body[at];
            lnames.emplace_back(record.body.begin() + static_cast<long>(at) + 1,
                                record.body.begin() + static_cast<long>(at) + 1 +
                                    static_cast<long>(length));
            at += 1 + length;
        }
    }
    const std::vector<std::string> expected{"", "CODE", "BUFFER"};
    // sum("CODE") = 288, sum("BUFFER") = 442: CODE's bucket comes first
    // although BUFFER is defined first.
    DOSBASE_TEST_EXPECT_EQ(lnames.size(), expected.size());
    for (std::size_t i = 0; i < expected.size(); ++i) {
        DOSBASE_TEST_EXPECT_EQ(lnames[i], expected[i]);
    }
}

DOSBASE_TEST(masm_reports_what_it_refuses_by_name) {
    // Unverified behavior is refused by name, never guessed at.
    const std::filesystem::path dir = fixture_dir();
    std::ofstream stream(dir / "bad.asm", std::ios::binary | std::ios::trunc);
    stream << kPrologue << "        bound ax,[bx]\n" << kEpilogue;
    stream.close();
    const std::filesystem::path previous = std::filesystem::current_path();
    std::filesystem::current_path(dir);
    const MasmResult result = masm_assemble("bad.asm", {});
    std::filesystem::current_path(previous);
    DOSBASE_TEST_EXPECT(!result.errors.empty());
    DOSBASE_TEST_EXPECT(result.errors.front().find("BOUND") != std::string::npos);
}

DOSBASE_TEST(masm_encodes_386_mul_div_bsr_shld_shrd) {
    const auto object = assemble("fp386.asm",
                                 std::string(kPrologue) +
                                     ".386\n"
                                     "        mul ebx\n"
                                     "        div DWORD PTR [bp-8]\n"
                                     "        test eax, edx\n"
                                     "        bsr edx, eax\n"
                                     "        shld edx, eax, 11\n"
                                     "        shld edx, eax, cl\n"
                                     "        shrd eax, edx, 7\n"
                                     "        shrd eax, edx, cl\n" +
                                     kEpilogue);
    DOSBASE_TEST_EXPECT_EQ(
        hex(code_bytes(object)),
        std::string{"66f7e3"       // mul ebx
                    "66f776f8"     // div dword ptr [bp-8]
                    "6685c2"       // test eax, edx
                    "660fbdd0"     // bsr edx, eax
                    "660fa4c20b"   // shld edx, eax, 11
                    "660fa5c2"     // shld edx, eax, cl
                    "660facd007"   // shrd eax, edx, 7
                    "660fadd0"});  // shrd eax, edx, cl
}

DOSBASE_TEST(masm_defines_a_reserved_word_named_by_a_directive_and_warns) {
    // Real MASM 5.10: a reserved word before a naming directive is still
    // the name -- `mov record,al` is a record MOV with a field AL and no
    // instruction, `push dw` a word label without data, `add dw 5` a data
    // word -- each with A4016 "Reserved word used as symbol". So is a
    // `mov:` label. ckmasm used to define them without saying so, which
    // silently lost the instruction the line looked like.
    const MasmResult result = assemble_result("resword.asm",
                                              std::string(kPrologue) +
                                                  "        mov record,al\n"
                                                  "        push dw\n"
                                                  "        add dw 5\n"
                                                  "mov:    nop\n" +
                                                  kEpilogue);
    DOSBASE_TEST_EXPECT(result.errors.empty());
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(result.object)), std::string{"050090"});
    const std::vector<std::string> names{"MOV", "PUSH", "ADD", "MOV"};
    DOSBASE_TEST_EXPECT_EQ(result.warnings.size(), names.size());
    for (std::size_t i = 0; i < names.size() && i < result.warnings.size(); ++i) {
        DOSBASE_TEST_EXPECT(result.warnings[i].rfind(
                                "reserved word used as symbol: " + names[i] + " |", 0) == 0);
    }
}

DOSBASE_TEST(masm_reserves_mnemonics_from_their_cpu_select_on) {
    // STR is a 286 instruction: a free name under .8086 and .186, a
    // reserved one from .286 on (real MASM 5.10 warns only there).
    const std::string body = std::string(kPrologue) + "str     db 0\n" + kEpilogue;
    DOSBASE_TEST_EXPECT(assemble_result("cpu86.asm", body).warnings.empty());
    DOSBASE_TEST_EXPECT(assemble_result("cpu186.asm", ".186\n" + body).warnings.empty());
    DOSBASE_TEST_EXPECT_EQ(assemble_result("cpu286.asm", ".286p\n" + body).warnings.size(),
                           std::size_t{1});
}

DOSBASE_TEST(masm_refuses_two_base_or_two_index_registers) {
    // A 16-bit address takes one base (BX or BP) and one index (SI or DI).
    // Real MASM 5.10 rejects the rest with A2046/A2047, in every spelling;
    // ckmasm used to encode [BX+BP] as [BP] and [SI+DI] as [SI].
    const std::vector<std::pair<std::string, std::string>> cases{
        {"mov ax,[bx+bp]", "multiple base registers"},
        {"mov ax,[bp][bx]", "multiple base registers"},
        {"mov ax,[bx+bx]", "multiple base registers"},
        {"mov ax,[bx.bp]", "multiple base registers"},
        {"lea ax,[bx+bp+2]", "multiple base registers"},
        {"mov ax,bxa[bp]", "multiple base registers"},
        {"mov [bx+bp],al", "multiple base registers"},
        {"mov ax,[si+di]", "multiple index registers"},
        {"mov ax,[di][si]", "multiple index registers"},
        {"mov ax,[bx+si+di]", "multiple index registers"}};
    for (const auto& [line, message] : cases) {
        const MasmResult result = assemble_result(
            "twobase.asm", "bxa equ [bx]\n" + std::string(kPrologue) + "        " + line +
                               "\n" + kEpilogue);
        DOSBASE_TEST_EXPECT(!result.errors.empty());
        DOSBASE_TEST_EXPECT(!result.errors.empty() &&
                            result.errors.front().rfind(message + " |", 0) == 0);
    }
    // Any one base with any one index, in either order (MASM's bytes).
    const auto object = assemble("onebase.asm", std::string(kPrologue) +
                                                    "        mov ax,[bx+si]\n"
                                                    "        mov ax,[bp+di+2]\n"
                                                    "        mov ax,[di][bx]\n"
                                                    "        mov ax,[si][bp]\n" +
                                                    kEpilogue);
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(object)), std::string{"8b008b43028b018b02"});
}

DOSBASE_TEST(masm_refuses_a_label_or_endp_that_names_nothing) {
    // Real MASM 5.10: `mov label,ax` is LABEL with an unknown type (A2003)
    // and `mov endp,ax` does not close the open procedure START (A2000).
    // ckmasm used to accept both without a byte or a word. Every real
    // LABEL type still works, a STRUC's and a RECORD's name included.
    const std::vector<std::pair<std::string, std::string>> cases{
        {"        mov label,ax\n", "unknown type specifier"},
        {"x       label\n", "unknown type specifier"},
        {"        mov endp,ax\n", "block nesting error"}};
    for (const auto& [line, message] : cases) {
        const MasmResult result =
            assemble_result("noname.asm", std::string(kPrologue) + line + kEpilogue);
        DOSBASE_TEST_EXPECT(!result.errors.empty() &&
                            result.errors.front().rfind(message + " |", 0) == 0);
    }
    const auto object = assemble("labels.asm",
                                 "foo struc\n"
                                 "f1 db ?\n"
                                 "foo ends\n"
                                 "myrec record ra:4,rb:4\n"
                                 "code segment byte public 'code'\n"
                                 "        assume cs:code\n"
                                 "a label foo\n"
                                 "b label myrec\n"
                                 "c label fword\n"
                                 "d label proc\n"
                                 "        nop\n"
                                 "code ends\n"
                                 "        end\n");
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(object)), std::string{"90"});
}

DOSBASE_TEST(masm_encodes_every_ret_form_like_masm) {
    // Real MASM 5.10's bytes for this source. RETF and RETN name their
    // distance, RET takes the innermost PROC's (near outside one), and a pop
    // count of 0 is the bare form. ckmasm used to drop the count of RETF
    // and RETN: `RETF 4` came out as CB.
    const auto object = assemble("retforms.asm",
                                 "        .186\n"
                                 "code    segment\n"
                                 "        assume cs:code\n"
                                 "n4      equ 4\n"
                                 "        ret\n"
                                 "        ret 4\n"
                                 "        ret 0\n"
                                 "        ret n4\n"
                                 "        ret n4*2+1\n"
                                 "        retf\n"
                                 "        retf 4\n"
                                 "        retf 0\n"
                                 "        retn\n"
                                 "        retn 4\n"
                                 "        retn 0\n"
                                 "np      proc near\n"
                                 "        ret\n"
                                 "        ret 6\n"
                                 "        retf\n"
                                 "        retf 6\n"
                                 "        retn 6\n"
                                 "np      endp\n"
                                 "fp      proc far\n"
                                 "        ret\n"
                                 "        ret 8\n"
                                 "        ret 0\n"
                                 "        retn\n"
                                 "        retn 8\n"
                                 "        retf 8\n"
                                 "        retf 0\n"
                                 "np2     proc near\n"
                                 "        ret 2\n"
                                 "np2     endp\n"
                                 "        ret 2\n"
                                 "fp      endp\n"
                                 "        ret 10\n"
                                 "        ret 0ffffh\n"
                                 "        int 3\n"
                                 "        int 21h\n"
                                 "        int n4\n"
                                 "        int n4-1\n"
                                 "        xlat [bx]\n"
                                 "        enter 8,0\n"
                                 "        leave\n"
                                 "        aam\n"
                                 "        aad\n"
                                 "        pusha\n"
                                 "code    ends\n"
                                 "        end\n");
    DOSBASE_TEST_EXPECT_EQ(
        hex(code_bytes(object)),
        std::string{"c3c20400c3c20400c20900cbca0400cbc3c20400c3c3c20600cbca0600c20600"
                    "cbca0800cbc3c20800ca0800cbc20200ca0200c20a00c2ffffcccd21cd04ccd7"
                    "c8080000c9d40ad50a60"});
}

DOSBASE_TEST(masm_warns_about_operands_an_instruction_does_not_take) {
    // Real MASM 5.10 assembles from the operands an instruction takes and
    // warns about the rest (A4001 "Extra characters on line"); ckmasm
    // used to drop them without a word. The bytes are MASM's.
    const std::vector<std::string> lines{
        "ret 4,5", "retf 4,5", "nop 5",   "nop ax",  "cbw ax", "pushf 1",
        "iret 4",  "clts 1",   "movsb 1", "pusha 1", "into 1", "int 3,4",
        "aam 10",  "leave 1",  "hlt x",   "ret ,",   "retf ,4", "enter 1,2,3"};
    std::string source = ".286p\ncode segment\n        assume cs:code\nx dw 0\n";
    for (const std::string& line : lines) source += "        " + line + "\n";
    const MasmResult result = assemble_result("extra.asm", source + "code ends\n        end\n");
    DOSBASE_TEST_EXPECT(result.errors.empty());
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(result.object)),
                           std::string{"0000c20400ca0400909098" "9ccf0f06a460cecc"
                                       "d40ac9f4c3cbc8010002"});
    DOSBASE_TEST_EXPECT_EQ(result.warnings.size(), lines.size());
    for (const std::string& warning : result.warnings) {
        DOSBASE_TEST_EXPECT(warning.rfind("extra characters on line |", 0) == 0);
    }
    // The 386 forms behind a 66 prefix take no operand either.
    const MasmResult wide = assemble_result(
        "extra386.asm", ".386\ncode segment use16\n        assume cs:code\n"
                        "        cdq 1\n        movsd 1\n        pushad 1\n        iretd 1\n"
                        "code ends\n        end\n");
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(wide.object)), std::string{"669966a5666066cf"});
    DOSBASE_TEST_EXPECT_EQ(wide.warnings.size(), std::size_t{4});
}

DOSBASE_TEST(masm_reads_ret_int_and_enter_operands_like_masm) {
    // Real MASM 5.10: a count is a constant (A2042) within 16 bits either
    // sign (A2029), an INT vector's magnitude fits a byte (A2050) and a
    // missing one is zero (A4101), and two operands without a comma are
    // A2028. A forward-referenced constant keeps the form pass 1 reserved.
    const std::vector<std::pair<std::string, std::string>> rejected{
        {"retf x", "constant expected"},
        {"retf x+1", "constant expected"},
        {"ret ax", "constant expected"},
        {"retf 10000h", "division by 0 or overflow"},
        {"ret -65536", "division by 0 or overflow"},
        {"retn 4 5", "operator expected"},
        {"int 21h 5", "operator expected"},
        {"mov ax,bx cx", "operator expected"},
        {"add ax,1 2", "operator expected"},
        {"int ax", "constant expected"},
        {"int 256", "value out of range"},
        {"int -256", "value out of range"},
        {"enter 1", "expected: comma"},
        {"enter x,0", "constant expected"},
        {"enter 10000h,0", "division by 0 or overflow"}};
    for (const auto& [line, message] : rejected) {
        const MasmResult result = assemble_result(
            "badcount.asm", ".186\ncode segment\n        assume cs:code\nx dw 0\n        " +
                                line + "\ncode ends\n        end\n");
        DOSBASE_TEST_EXPECT(!result.errors.empty() &&
                            result.errors.front().rfind(message + " |", 0) == 0);
    }
    const MasmResult result = assemble_result("counts.asm",
                                              ".186\n"
                                              "code segment\n"
                                              "        assume cs:code\n"
                                              "        ret -1\n"
                                              "        ret -65535\n"
                                              "        int -2\n"
                                              "        int -3\n"
                                              "        int\n"
                                              "        enter 8,256\n"
                                              "        int fwd3\n"
                                              "        ret fwd0\n"
                                              "        ret fwdm\n"
                                              "        enter fwd3,1\n"
                                              "fwd3    equ 3\n"
                                              "fwd0    equ 0\n"
                                              "fwdm    equ -1\n"
                                              "code ends\n"
                                              "        end\n");
    DOSBASE_TEST_EXPECT(result.errors.empty());
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(result.object)),
                           std::string{"c2ffffc20100cd02cccd00c8080000cd03c20000c2ffffc8030001"});
    DOSBASE_TEST_EXPECT_EQ(result.warnings.size(), std::size_t{1});
    DOSBASE_TEST_EXPECT(!result.warnings.empty() &&
                        result.warnings.front().rfind("missing data; zero assumed |", 0) == 0);
}

DOSBASE_TEST(masm_knows_enter_and_leave_only_from_186_on) {
    // Real MASM 5.10 rejects both under the default .8086 (A2105), and has
    // no INT3 mnemonic at all; INT 3 is how MASM spells the breakpoint.
    for (const std::string line : {"enter 8,0", "leave", "int3"}) {
        const MasmResult result = assemble_result(
            "no186.asm", "code segment\n        assume cs:code\n        " + line +
                             "\ncode ends\n        end\n");
        DOSBASE_TEST_EXPECT(!result.errors.empty());
    }
}

DOSBASE_TEST(masm_takes_an_address_as_a_ret_count_like_masm) {
    // The whole object is real MASM 5.10's for this source. An OFFSET count
    // is CA/C2 with the data word 0 and the offset in an offset16 fixup,
    // framed by the target's segment even under ASSUME DS:DGROUP, by the
    // group or segment an `OFFSET name:x` names, and by the external for an
    // external target. A count whose offset is 0 is the bare form and its
    // fixup is dropped (`RET OFFSET X`, `RETF OFFSET EXT`). ckmasm used to
    // refuse all of them ("constant expected").
    const auto object = assemble("RET3.ASM",
                                 "        EXTRN EXT:NEAR\n"
                                 "DATA    SEGMENT WORD PUBLIC 'DATA'\n"
                                 "        DB 3 DUP (0)\n"
                                 "D       DW 0\n"
                                 "DATA    ENDS\n"
                                 "DGROUP  GROUP DATA\n"
                                 "CODE    SEGMENT PUBLIC 'CODE'\n"
                                 "        ASSUME CS:CODE\n"
                                 "X:      NOP\n"
                                 "        NOP\n"
                                 "Y       LABEL BYTE\n"
                                 "        RETF OFFSET Y\n"
                                 "        RETN OFFSET Y\n"
                                 "        RET OFFSET X\n"
                                 "        RETF OFFSET Y+2\n"
                                 "        RETF OFFSET EXT\n"
                                 "        RETF OFFSET Y-X\n"
                                 "        RETF OFFSET EXT+3\n"
                                 "        RET OFFSET Y\n"
                                 "CODE    ENDS\n"
                                 "CODE2   SEGMENT BYTE PUBLIC 'CODE'\n"
                                 "        ASSUME CS:CODE2,DS:DGROUP\n"
                                 "        RETF OFFSET D\n"
                                 "        RETF OFFSET DGROUP:D\n"
                                 "        RETF OFFSET DATA:D\n"
                                 "        RETN OFFSET CODE:Y\n"
                                 "        ASSUME DS:NOTHING\n"
                                 "        RETF OFFSET D\n"
                                 "F       PROC FAR\n"
                                 "        RET OFFSET Y\n"
                                 "F       ENDP\n"
                                 "CODE2   ENDS\n"
                                 "        END\n");
    DOSBASE_TEST_EXPECT_EQ(
        hex(object),
        std::string{
            "800a0008524554332e41534d4196190000064447524f5550044441544104434f4445"
            "05434f444532eb9807004805000303010d980700681600040401da98070028120005"
            "04011d9a040002ff01608c060003455854007a88040000a201d1a20e000100000300"
            "010001000000010049a00600010300000056a01a000200009090ca0000c20000c3ca"
            "0000cbca0200ca0000c20000e89c2400c4030002020200c4060002020200c40a0002"
            "020400c4112201010300c4140002020200f3a01600030000ca0000ca0000ca0000c2"
            "0000ca0000ca0000939c2b00c4010001010300c4041001010300c4070001010300c4"
            "0a0002020200c40d0001010300c41000020202003e8a02000074"});
}

DOSBASE_TEST(masm_reads_labels_and_segments_as_counts_like_masm) {
    // Real MASM 5.10: a code label without OFFSET counts as its offset and
    // warns (A4057 "Illegal size for operand"); SEG x and a segment name
    // read as 0, the bare form; INT takes an address's offset without a
    // fixup; ENTER's frame size relocates like a RET count.
    const MasmResult result = assemble_result("lcount.asm",
                                              "        .186\n"
                                              "code    segment\n"
                                              "        assume cs:code\n"
                                              "        nop\n"
                                              "        nop\n"
                                              "y:      nop\n"
                                              "        retf y\n"
                                              "        retf seg y\n"
                                              "        retf code\n"
                                              "        int offset y\n"
                                              "        int y\n"
                                              "        retn y\n"
                                              "        enter offset y,0\n"
                                              "        enter y,0\n"
                                              "        retf offset y-1\n"
                                              "        retf 1+offset y\n"
                                              "code    ends\n"
                                              "        end\n");
    DOSBASE_TEST_EXPECT(result.errors.empty());
    DOSBASE_TEST_EXPECT_EQ(hex(code_bytes(result.object)),
                           std::string{"909090ca0000cbcbcd02cd02c20000c8000000c8000000ca0000ca0000"});
    std::vector<std::uint8_t> fixupp;
    for (const auto& record : parse_omf_records(result.object, 0, true)) {
        if (record.type == 0x9C) fixupp = record.body;
    }
    // Offset fixups at 04, 0D, 10, 14, 18 and 1B, each framed and targeted
    // by CODE, the addend in the displacement.
    DOSBASE_TEST_EXPECT_EQ(hex(fixupp),
                           std::string{"c4040001010200c40d0001010200c4100001010200"
                                       "c4140001010200c4180001010100c41b0001010300"});
    DOSBASE_TEST_EXPECT_EQ(result.warnings.size(), std::size_t{4});
    for (const std::string& warning : result.warnings) {
        DOSBASE_TEST_EXPECT(warning.rfind("illegal size for operand |", 0) == 0);
    }
}

DOSBASE_TEST(masm_refuses_counts_masm_refuses_or_mangles) {
    // Real MASM 5.10 rejects a byte label, a variable and an offset that is
    // not a plain address (A2042). It takes ENTER's level as an address too
    // but patches the byte with a 16-bit fixup that runs into the next
    // byte, so ckmasm refuses that one.
    for (const std::string line :
         {"retf b1", "retf w1", "retf word ptr y", "retf [bx]", "enter 4,offset y",
          "enter offset y,offset y"}) {
        const MasmResult result = assemble_result(
            "badaddr.asm", ".186\ncode segment\n        assume cs:code\n"
                           "b1 label byte\nw1 dw 0\ny:      nop\n        " +
                               line + "\ncode ends\n        end\n");
        DOSBASE_TEST_EXPECT(!result.errors.empty() &&
                            result.errors.front().rfind("constant expected |", 0) == 0);
    }
}

DOSBASE_TEST(masm_sizes_a_forward_count_as_masm_does) {
    // MASM 5.10's pass 1 reads a forward count as 0 and reserves the bare
    // form; pass 2 writes the counted one, so the next label is a phase
    // error (A2006) -- for a forward EQU, a forward label and a forward
    // OFFSET alike.
    for (const std::string count : {"fwd4", "fwd0", "w", "offset w"}) {
        const MasmResult result = assemble_result(
            "fwdcount.asm", "code segment\n        assume cs:code\n        retf " + count +
                                "\nw:      nop\nfwd4    equ 4\nfwd0    equ 0\n"
                                "code ends\n        end\n");
        DOSBASE_TEST_EXPECT(!result.errors.empty() &&
                            result.errors.front().rfind("phase error on w |", 0) == 0);
    }
}

DOSBASE_TEST(masm_writes_segment_attributes_like_masm) {
    // Whole objects are real MASM 5.10's. A segment opened under .386 is
    // USE32 unless it says USE16, and SEGDEF marks it with P (acbp bit 0);
    // DWORD is align 5 and MEMORY combine 1. From the first non-absolute
    // USE32 segment on, every LEDATA is the 32-bit A1, a USE16 segment's
    // too; .386 alone or an absolute USE32 segment keeps A0. ckmasm used to
    // write every SEGDEF without P and ignore DWORD and MEMORY.
    DOSBASE_TEST_EXPECT_EQ(
        hex(assemble("SEG32B.ASM", "        .386\n"
                                   "CAL     SEGMENT DWORD USE32 PUBLIC 'DATA'\n"
                                   "        DD 1\n"
                                   "CAL     ENDS\n"
                                   "CMEM    SEGMENT MEMORY\n"
                                   "        DB 1\n"
                                   "CMEM    ENDS\n"
                                   "CPG     SEGMENT PAGE\n"
                                   "        DB 1\n"
                                   "CPG     ENDS\n"
                                   "CPR     SEGMENT 'X' USE16 WORD\n"
                                   "        DB 1\n"
                                   "CPR     ENDS\n"
                                   "        END\n")),
        std::string{"800c000a5345473332422e41534dd5961a000001580343414c03435047034350520444"
                    "41544104434d454d1b980700a90400030601aa980700650100070101f2980700810100"
                    "040101d99807004001000502011888040000a201d1a10a0001000000000100000053a1"
                    "070002000000000155a1070003000000000154a10700040000000001538a02000074"});
    DOSBASE_TEST_EXPECT_EQ(
        hex(assemble("MIX6.ASM", "C       SEGMENT PUBLIC 'DATA'\n"
                                 "X       DW OFFSET X\n"
                                 "C       ENDS\n"
                                 "        .386\n"
                                 "D       SEGMENT USE16\n"
                                 "        DB 2\n"
                                 "D       ENDS\n"
                                 "        END\n")),
        std::string{"800a00084d4958362e41534d3b960b0000014301440444415441b8980700680200020401"
                    "f0980700600100030101fb88040000a201d1a006000100000000599c0600c40004010194"
                    "a0050002000002578a02000074"});
    DOSBASE_TEST_EXPECT_EQ(
        hex(assemble("MIX1.ASM", "        .386\n"
                                 "C       SEGMENT USE16\n"
                                 "        DB 1\n"
                                 "C       ENDS\n"
                                 "A       SEGMENT AT 0\n"
                                 "A       ENDS\n"
                                 "        END\n")),
        std::string{"800a00084d4958312e41534d409606000001410143de980700600100030101fb980a0001"
                    "00000000000201015988040000a201d1a0050001000001598a02000074"});
    DOSBASE_TEST_EXPECT_EQ(
        hex(assemble("R386F.ASM", "        .386P\nC       SEGMENT\n        NOP\n"
                                  "C       ENDS\n        END\n")),
        std::string{"800b000952333836462e41534d2496040000014322980700610100020101fb880400"
                    "00a201d1a10700010000000090c78a02000074"});
    // A module that names no segment has no LNAMES record.
    DOSBASE_TEST_EXPECT_EQ(hex(assemble("NOSEG.ASM", "X       EQU 5\n        END\n")),
                           std::string{"800b00094e4f5345472e41534de188040000a201d18a02000074"});
}

DOSBASE_TEST(masm_rejects_segment_attributes_like_masm) {
    // Real MASM 5.10's verdict on each SEGMENT statement: an unknown word,
    // or USE16/USE32 before .386, is A2025; a number or a comma is A2105;
    // a second align, combine, use or class is A2024. ckmasm used to skip
    // whatever it did not know.
    const std::vector<std::pair<std::string, std::string>> rejected{
        {"segment foo", "improper align/combine type"},
        {"segment public byte bar 'code'", "improper align/combine type"},
        {"segment private", "improper align/combine type"},
        {"segment use32", "improper align/combine type"},
        {"segment use16", "improper align/combine type"},
        {"segment 5", "expected: align, combine, or 'class'"},
        {"segment public,byte", "expected: align, combine, or 'class'"},
        {"segment byte word", "segment parameters are changed"},
        {"segment public common", "segment parameters are changed"},
        {"segment memory stack", "segment parameters are changed"},
        {"segment 'a' 'b'", "segment parameters are changed"}};
    for (const auto& [line, message] : rejected) {
        const MasmResult result =
            assemble_result("segattr.asm", "a1 " + line + "\na1 ends\n        end\n");
        DOSBASE_TEST_EXPECT(!result.errors.empty() &&
                            result.errors.front().rfind(message + " |", 0) == 0);
    }
    const MasmResult twice = assemble_result(
        "segattr.asm", ".386\na1 segment use16 use32\na1 ends\n        end\n");
    DOSBASE_TEST_EXPECT(!twice.errors.empty() &&
                        twice.errors.front().rfind("segment parameters are changed |", 0) == 0);
    // MASM takes these: DWORD before .386, AT with no frame, any case.
    for (const std::string line : {"segment dword", "segment at", "segment Byte Public 'x'"}) {
        DOSBASE_TEST_EXPECT(
            assemble_result("segattr.asm", "a1 " + line + "\na1 ends\n        end\n")
                .errors.empty());
    }
}

DOSBASE_TEST(masm_reports_blocks_left_open_at_end_like_masm) {
    // Real MASM 5.10 counts each segment, procedure and conditional still
    // open at END as a severe error ("Open segments:", "Open procedures:",
    // "Number of open conditionals:"); a STRUC left open passes. ckmasm used
    // to accept all of them.
    const std::vector<std::pair<std::string, std::vector<std::string>>> cases{
        {"code segment\nassume cs:code\np proc near\nret\nend\n",
         {"open segments: CODE", "open procedures: P"}},
        {"code segment\nnop\nend\n", {"open segments: CODE"}},
        {"code segment\nassume cs:code\np proc near\nret\ncode ends\nend\n",
         {"open procedures: P"}},
        {"code segment\nassume cs:code\np proc near\nq proc far\nret\nq endp\ncode ends\nend\n",
         {"open procedures: P"}},
        {"code segment\nnop\nif 1\nnop\ncode ends\nend\n", {"number of open conditionals: 1"}},
        {"s struc\nf db ?\nend\n", {}}};
    for (const auto& [source, messages] : cases) {
        const MasmResult result = assemble_result("open.asm", source);
        DOSBASE_TEST_EXPECT_EQ(result.errors.size(), messages.size());
        for (std::size_t i = 0; i < messages.size() && i < result.errors.size(); ++i) {
            DOSBASE_TEST_EXPECT(result.errors[i].rfind(messages[i] + " |", 0) == 0);
        }
    }
}

DOSBASE_TEST(masm_evaluates_operators_with_masm_precedence_and_grouping) {
    // Every immediate below is MASM 5.10's own (PREC.ASM assembled by the
    // real MASM under the dos-program-runner harness, 2026-12-23). A
    // same-segment OFFSET difference is an absolute constant that keeps its
    // parentheses -- `(offset tend-offset tbeg)/2` is 32, not
    // `offset tend-(offset tbeg/2)` -- also as a second operand, also under
    // MOD/SHR and unary minus, and stays a word immediate (81, never 83)
    // when pass 1 saw it as a forward reference. AND binds tighter than
    // OR/XOR; unary minus, * / MOD SHL SHR, binary + - and EQ nest as MASM's
    // precedence table says.
    const auto object = assemble(
        "prec.asm",
        std::string(kPrologue) +
            "        mov cx,(offset tend - offset tbeg) / 2\n"        // b92000
            "        mov cx,((offset tend - offset tbeg) + 15) / 16\n" // b90400
            "        mov ax,1 OR 2 AND 0\n"                           // b80100
            "        mov ax,6 XOR 3 AND 1\n"                          // b80700
            "        mov ax,2 + 3 * 4\n"                              // b80e00
            "        mov ax,(2 + 3) * 4\n"                            // b81400
            "        mov ax,-2 * 3\n"                                 // b8faff
            "        mov ax,10 - -3\n"                                // b80d00
            "        mov ax,17 MOD 5 + 1\n"                           // b80300
            "        mov ax,1 SHL 3 + 1\n"                            // b80900
            "        mov ax,40h SHR 2 * 2\n"                          // b82000
            "        mov ax,100 / 7 * 7\n"                            // b86200
            "        mov ax,NOT 1 AND 0Fh\n"                          // b80e00
            "        mov ax,3 EQ 3 AND 5\n"                           // b80500
            "        mov ax,offset tend - offset tbeg - 2\n"          // b83e00
            "        mov ax,(offset tend - offset tbeg) MOD 7\n"      // b80100
            "        mov ax,(offset tend - offset tbeg) SHR 1\n"      // b82000
            "        mov ax,-(offset tend - offset tbeg)\n"           // b8c0ff
            "        add cx,(offset tend - offset tbeg) / 2\n"        // 81c12000
            "        mov cx,(offset fend - offset fbeg) / 2\n"        // b90500
            // RAMDRIVE.ASM's form (its pinned MS-DOS 4 object is 81 FB):
            "        cmp bx,((offset tend - offset tbeg) + 15) / 16\n" // 81fb0400
            "        ret\n"
            "tbeg    dw 0\n"
            "        db 62 dup (0)\n"
            "tend    db 0\n"
            "fbeg    db 10 dup (0)\n"
            "fend    db 0\n" +
            kEpilogue);
    DOSBASE_TEST_EXPECT_EQ(
        hex(code_bytes(object)).substr(0, 2 * 66),
        std::string{"b92000b90400b80100b80700b80e00b81400b8faffb80d00b80300"
                    "b80900b82000b86200b80e00b80500b83e00b80100b82000b8c0ff"
                    "81c12000b9050081fb0400cb"});
}

DOSBASE_TEST(masm_keeps_an_offset_difference_grouped_beside_a_relocation) {
    // Real MASM 5.10 (dos-program-runner, 2026-12-23): a grouped OFFSET
    // difference added to a relocatable OFFSET keeps its grouping on either
    // side and rides the fixup displacement (0113 = 0103 + 20h/2); only a
    // lone `(OFFSET x)` is decoration. A forward grouped difference stays a
    // word immediate under CMP BX (81 FB), as pass 2 emits it.
    const auto object = assemble(
        "grp.asm",
        "code    segment\n"
        "        assume cs:code, ds:code\n"
        "        org     100h\n"
        "start:  jmp     go\n"
        "bbeg    dw      0\n"
        "        db      30 dup (0)\n"
        "bend    db      0\n"
        "go:\n"
        "        mov     dx, offset bbeg + (offset bend - offset bbeg) / 2\n"
        "        mov     dx, (offset bend - offset bbeg) / 2 + offset bbeg\n"
        "        mov     dx, offset fbeg + (offset fend - offset fbeg) / 2\n"
        "        mov     dx, (offset fend - offset fbeg) / 2 + offset fbeg\n"
        "        mov     dx, 4 + (offset bbeg)\n"
        "        mov     ax, (offset fend - offset fbeg) * 2\n"
        "        mov     ax, ((offset fend - offset fbeg) + 1) * 2\n"
        "        mov     ax, -(offset fend - offset fbeg)\n"
        "        cmp     bx, ((offset fend - offset fbeg) + 15) / 16\n"
        "        cmp     bl, ((offset fend - offset fbeg) + 15) / 16\n"
        "        ret\n"
        "fbeg    db      10 dup (0)\n"
        "fend    db      0\n"
        "code    ends\n"
        "        end     start\n");
    std::string code;
    std::string fixupp;
    for (const auto& record : parse_omf_records(object, 0, true)) {
        if (record.type == 0xA0 && hex(record.body).starts_with("012301")) {
            code = hex(record.body);
        }
        if (record.type == 0x9C) fixupp = hex(record.body);
    }
    DOSBASE_TEST_EXPECT_EQ(
        code, std::string{"01230100ba0000ba0000ba0000ba0000ba0000b81400b81600"
                          "b8f6ff81fb010080fb01c3"});
    DOSBASE_TEST_EXPECT_EQ(
        fixupp, std::string{"c4020001011301c4050001011301c4080001014901"
                            "c40b0001014901c40e0001010701"});
}

DOSBASE_TEST(masm_sign_behind_a_label_belongs_to_its_term_alone) {
    // `x - 100h + 2` is x-0feh, not x-102h, in every operand form, and an
    // address one below the segment's start keeps its displacement FFFFh.
    const auto object = assemble(
        "sign.asm",
        "code    segment\n"
        "        assume cs:code, ds:code\n"
        "        org     100h\n"
        "x:      mov     ax, offset x - 100h + 2\n"
        "        mov     ax, word ptr x - 100h + 2\n"
        "        mov     ax, x[bx] - 100h + 2\n"
        "        mov     ax, offset x - 7 shr 1 - 1\n"
        "        dw      offset x - 100h + 2\n"
        "        mov     ax, offset x - 101h\n"
        "        mov     ax, word ptr x - 101h\n"
        "        dw      offset x - 101h\n"
        "        mov     ax, offset x - 100h\n"
        "code    ends\n"
        "        end     x\n");
    std::string fixupp;
    for (const auto& record : parse_omf_records(object, 0, true)) {
        if (record.type == 0x9C) fixupp = hex(record.body);
    }
    DOSBASE_TEST_EXPECT_EQ(
        fixupp, std::string{"c4010001010200c4040001010200c4080001010200"
                            "c40b000101fc00c40d0001010200"
                            "c410000101ffffc413000101ffffc415000101ffff"
                            "c418040101"});
}
