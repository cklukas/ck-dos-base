// Copyright (c) 2026 C. Klukas
// SPDX-License-Identifier: MIT
#include "test_harness.hpp"

#include "dosbase/devtools/cl_compiler.hpp"
#include "dosbase/devtools/cl_preproc.hpp"
#include "dosbase/devtools/core/diskimg_core.h"

#include <algorithm>
#include <chrono>
#include <cstdint>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <string>
#include <vector>

#ifndef _WIN32
#include <sys/stat.h>
#endif

namespace {

int vec_write_cb(void* ctx, const ck_u8* buf, ck_u32 len) {
    auto* out = static_cast<std::vector<std::uint8_t>*>(ctx);
    out->insert(out->end(), buf, buf + len);
    return 0;
}

std::string read_file_str(const std::filesystem::path& p) {
    std::ifstream in(p, std::ios::binary);
    return std::string((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
}

}  // namespace

DOSBASE_TEST(diskimg_floppy_fat12_orders_sys_files_and_subdirs) {
    ck_fat_geom geom{};
    ck_diskimg_floppy_geom(CK_FLOPPY_1440K, "CKDOS 4.00", &geom);

    const std::string cmd_data = "COMMANDPAYLOAD";
    const std::string io_data(600, 'I');
    const std::string msdos_data(700, 'M');
    const std::string fmt_data = "FORMAT_UTILITY";

    ck_img_file files[4]{};
    files[0].dos_path = "COMMAND.COM";
    files[0].attr = 0x20u;
    files[0].size = static_cast<ck_u32>(cmd_data.size());
    files[0].mem_data = reinterpret_cast<const ck_u8*>(cmd_data.data());

    files[1].dos_path = "DOS/FORMAT.COM";
    files[1].attr = 0x20u;
    files[1].size = static_cast<ck_u32>(fmt_data.size());
    files[1].mem_data = reinterpret_cast<const ck_u8*>(fmt_data.data());

    files[2].dos_path = "MSDOS.SYS";
    files[2].attr = 0x07u;
    files[2].size = static_cast<ck_u32>(msdos_data.size());
    files[2].mem_data = reinterpret_cast<const ck_u8*>(msdos_data.data());

    files[3].dos_path = "IO.SYS";
    files[3].attr = 0x07u;
    files[3].size = static_cast<ck_u32>(io_data.size());
    files[3].mem_data = reinterpret_cast<const ck_u8*>(io_data.data());

    std::vector<std::uint8_t> img;
    ck_error err{};
    DOSBASE_TEST_EXPECT_EQ(
        ck_diskimg_write_fat_volume(&geom, nullptr, files, 4, vec_write_cb, &img, &err), 0);
    DOSBASE_TEST_EXPECT_EQ(img.size(), std::size_t{1474560});

    // Boot signature & FAT12 BPB tag
    DOSBASE_TEST_EXPECT_EQ(img[0x1FE], std::uint8_t{0x55});
    DOSBASE_TEST_EXPECT_EQ(img[0x1FF], std::uint8_t{0xAA});
    DOSBASE_TEST_EXPECT(std::memcmp(img.data() + 0x36, "FAT12   ", 8) == 0);

    // Root directory starts at sector 1 + 2*9 = 19 (offset 9728)
    const std::size_t root_off = 19u * 512u;
    // Entry #0 MUST be IO.SYS starting at cluster 2
    DOSBASE_TEST_EXPECT(std::memcmp(img.data() + root_off + 0, "IO      SYS", 11) == 0);
    DOSBASE_TEST_EXPECT_EQ(img[root_off + 11], std::uint8_t{0x07});
    DOSBASE_TEST_EXPECT_EQ(ck_read_u16_le(img.data() + root_off + 26), std::uint16_t{2});

    // Entry #1 MUST be MSDOS.SYS starting immediately after IO.SYS (2 sectors -> cluster 4)
    DOSBASE_TEST_EXPECT(std::memcmp(img.data() + root_off + 32, "MSDOS   SYS", 11) == 0);
    DOSBASE_TEST_EXPECT_EQ(ck_read_u16_le(img.data() + root_off + 32 + 26), std::uint16_t{4});

    // Entry #2 is volume label
    DOSBASE_TEST_EXPECT_EQ(img[root_off + 64 + 11], std::uint8_t{0x08});

    // Data area starts at sector 19 + 14 = 33; cluster 2 is IO.SYS
    const std::size_t data_off = 33u * 512u;
    DOSBASE_TEST_EXPECT_EQ(img[data_off], static_cast<std::uint8_t>('I'));
    DOSBASE_TEST_EXPECT_EQ(img[data_off + 599], static_cast<std::uint8_t>('I'));
}

DOSBASE_TEST(diskimg_hdd_fat16_and_fixed_vhd_footer) {
    const std::string hi = "HELLO DOS HDD";
    ck_img_file file{};
    file.dos_path = "HELLO.TXT";
    file.attr = 0x20u;
    file.size = static_cast<ck_u32>(hi.size());
    file.mem_data = reinterpret_cast<const ck_u8*>(hi.data());

    std::vector<std::uint8_t> vhd;
    ck_error err{};
    // 16 cyl * 16 heads * 63 spt = 16,128 sectors (>4085 clusters with spc=2 -> FAT16)
    DOSBASE_TEST_EXPECT_EQ(
        ck_diskimg_write_hdd_image(16, 16, 63, "CKDOSHDD", nullptr, &file, 1, 1, vec_write_cb, &vhd, &err),
        0);

    const std::size_t disk_bytes = 16u * 16u * 63u * 512u;
    DOSBASE_TEST_EXPECT_EQ(vhd.size(), disk_bytes + 512u);

    // MBR active flag + signature
    DOSBASE_TEST_EXPECT_EQ(vhd[0x1BE], std::uint8_t{0x80});
    DOSBASE_TEST_EXPECT_EQ(vhd[0x1FE], std::uint8_t{0x55});
    DOSBASE_TEST_EXPECT_EQ(vhd[0x1FF], std::uint8_t{0xAA});

    // Partition VBR at sector 63 has FAT16 signature
    const std::size_t vbr_off = 63u * 512u;
    DOSBASE_TEST_EXPECT(std::memcmp(vhd.data() + vbr_off + 0x36, "FAT16   ", 8) == 0);

    // VHD Footer cookie & valid one's-complement checksum
    const std::uint8_t* footer = vhd.data() + disk_bytes;
    DOSBASE_TEST_EXPECT(std::memcmp(footer, "conectix", 8) == 0);
    std::uint32_t sum = 0;
    for (int i = 0; i < 512; ++i) {
        if (i >= 0x40 && i < 0x44) continue;
        sum += footer[i];
    }
    const std::uint32_t expected_csum = ~sum;
    const std::uint32_t actual_csum =
        (static_cast<std::uint32_t>(footer[0x40]) << 24) |
        (static_cast<std::uint32_t>(footer[0x41]) << 16) |
        (static_cast<std::uint32_t>(footer[0x42]) << 8) |
        static_cast<std::uint32_t>(footer[0x43]);
    DOSBASE_TEST_EXPECT_EQ(actual_csum, expected_csum);
}

DOSBASE_TEST(diskimg_hdd_fat32_structure_fsinfo_and_subdirs) {
    const std::string io_data(1024, 'I');
    const std::string msdos_data(1536, 'M');
    const std::string fmt_data = "FAT32_SUBDIR_PAYLOAD";

    ck_img_file files[3]{};
    files[0].dos_path = "DOS/FORMAT.COM";
    files[0].attr = 0x20u;
    files[0].size = static_cast<ck_u32>(fmt_data.size());
    files[0].mem_data = reinterpret_cast<const ck_u8*>(fmt_data.data());

    files[1].dos_path = "MSDOS.SYS";
    files[1].attr = 0x27u;
    files[1].size = static_cast<ck_u32>(msdos_data.size());
    files[1].mem_data = reinterpret_cast<const ck_u8*>(msdos_data.data());

    files[2].dos_path = "IO.SYS";
    files[2].attr = 0x27u;
    files[2].size = static_cast<ck_u32>(io_data.size());
    files[2].mem_data = reinterpret_cast<const ck_u8*>(io_data.data());

    std::vector<std::uint8_t> img;
    ck_error err{};
    // 68,000 sectors (~34.8 MB) with spc=1 -> >65,525 clusters (minimal real FAT32!)
    const ck_u32 total_secs = 68000u;
    DOSBASE_TEST_EXPECT_EQ(
        ck_diskimg_write_hdd_fat32_image(total_secs, "CKDOS5F32", nullptr, files, 3, 0, vec_write_cb, &img, &err),
        0);
    DOSBASE_TEST_EXPECT_EQ(img.size(), static_cast<std::size_t>(total_secs) * 512u);

    // MBR active 0x0C FAT32 LBA partition at LBA 63
    DOSBASE_TEST_EXPECT_EQ(img[0x1BE + 0], std::uint8_t{0x80});
    DOSBASE_TEST_EXPECT_EQ(img[0x1BE + 4], std::uint8_t{0x0C});
    DOSBASE_TEST_EXPECT_EQ(ck_read_u32_le(img.data() + 0x1BE + 8), ck_u32{63});
    // ending on the last whole cylinder of 16 x 63 (67 cylinders)
    DOSBASE_TEST_EXPECT_EQ(ck_read_u32_le(img.data() + 0x1BE + 12), 67u * 16u * 63u - 63u);

    // VBR at sector 63 and backup VBR at sector 63+6
    const std::size_t vbr = 63u * 512u;
    DOSBASE_TEST_EXPECT_EQ(ck_read_u16_le(img.data() + vbr + 0x11), std::uint16_t{0});
    DOSBASE_TEST_EXPECT_EQ(ck_read_u16_le(img.data() + vbr + 0x16), std::uint16_t{0});
    DOSBASE_TEST_EXPECT_EQ(ck_read_u32_le(img.data() + vbr + 0x2C), ck_u32{2});
    DOSBASE_TEST_EXPECT(std::memcmp(img.data() + vbr + 0x52, "FAT32   ", 8) == 0);
    DOSBASE_TEST_EXPECT(std::memcmp(img.data() + vbr, img.data() + vbr + 6u * 512u, 512) == 0);

    // FSInfo at sector 63+1 and backup FSInfo at sector 63+7
    const std::size_t fsi = 64u * 512u;
    DOSBASE_TEST_EXPECT_EQ(ck_read_u32_le(img.data() + fsi + 0x000), ck_u32{0x41615252u});
    DOSBASE_TEST_EXPECT_EQ(ck_read_u32_le(img.data() + fsi + 0x1E4), ck_u32{0x61417272u});
    DOSBASE_TEST_EXPECT_EQ(ck_read_u32_le(img.data() + fsi + 0x1FC), ck_u32{0xAA550000u});
    DOSBASE_TEST_EXPECT(std::memcmp(img.data() + fsi, img.data() + vbr + 7u * 512u, 512) == 0);

    // FAT1 == FAT2
    const ck_u32 fat_sz = ck_read_u32_le(img.data() + vbr + 0x24);
    const std::size_t fat1 = (63u + 32u) * 512u;
    const std::size_t fat2 = (63u + 32u + fat_sz) * 512u;
    DOSBASE_TEST_EXPECT(std::memcmp(img.data() + fat1, img.data() + fat2, fat_sz * 512u) == 0);
    DOSBASE_TEST_EXPECT_EQ(ck_read_u32_le(img.data() + fat1 + 0), ck_u32{0x0FFFFFF8u});
    DOSBASE_TEST_EXPECT_EQ(ck_read_u32_le(img.data() + fat1 + 8), ck_u32{0x0FFFFFFFu});

    // Root cluster 2 contains IO.SYS, MSDOS.SYS, volume label, and DOS dir
    const std::size_t root = (63u + 32u + 2u * fat_sz) * 512u;
    DOSBASE_TEST_EXPECT(std::memcmp(img.data() + root + 0, "IO      SYS", 11) == 0);
    DOSBASE_TEST_EXPECT(std::memcmp(img.data() + root + 32, "MSDOS   SYS", 11) == 0);
    DOSBASE_TEST_EXPECT_EQ(img[root + 64 + 11], std::uint8_t{0x08});
    DOSBASE_TEST_EXPECT(std::memcmp(img.data() + root + 96, "DOS        ", 11) == 0);
    DOSBASE_TEST_EXPECT_EQ(img[root + 96 + 11], std::uint8_t{0x10});

    // Subdir DOS ".." entry MUST have cluster 0 per FAT32 spec
    const ck_u32 dos_clus = ck_read_u16_le(img.data() + root + 96 + 26) |
                            (static_cast<ck_u32>(ck_read_u16_le(img.data() + root + 96 + 20)) << 16);
    const std::size_t dos_dir = root + (dos_clus - 2u) * 512u;
    DOSBASE_TEST_EXPECT(std::memcmp(img.data() + dos_dir + 0, ".          ", 11) == 0);
    DOSBASE_TEST_EXPECT(std::memcmp(img.data() + dos_dir + 32, "..         ", 11) == 0);
    DOSBASE_TEST_EXPECT_EQ(ck_read_u16_le(img.data() + dos_dir + 32 + 26), std::uint16_t{0});
    DOSBASE_TEST_EXPECT_EQ(ck_read_u16_le(img.data() + dos_dir + 32 + 20), std::uint16_t{0});
    DOSBASE_TEST_EXPECT(std::memcmp(img.data() + dos_dir + 64, "FORMAT  COM", 11) == 0);
}

// The BPB and the MBR's CHS fields use the BIOS LBA-assist head count, the
// geometry INT 13h AH=08h reports (32 heads for a 600 MB disk), not 255, and
// the partition ends on the last whole cylinder of that geometry.
DOSBASE_TEST(diskimg_hdd_fat32_heads_follow_lba_assist) {
    struct Head {
        std::vector<std::uint8_t> bytes;
        std::uint64_t size = 0;
    };
    const auto write_head = [](void* ctx, const ck_u8* buf, ck_u32 len) -> int {
        auto* h = static_cast<Head*>(ctx);
        const std::uint64_t keep = 64u * 512u;
        if (h->size < keep) h->bytes.insert(h->bytes.end(), buf, buf + std::min<std::uint64_t>(len, keep - h->size));
        h->size += len;
        return 0;
    };
    const struct { ck_u32 sectors; std::uint8_t heads; } cases[] = {
        {68000u, 16u}, {1228800u, 32u}, {8388608u, 255u}, {17000000u, 255u}};
    for (const auto& c : cases) {
        Head h;
        ck_error err{};
        DOSBASE_TEST_EXPECT_EQ(
            ck_diskimg_write_hdd_fat32_image(c.sectors, nullptr, nullptr, nullptr, 0, 0, write_head, &h, &err), 0);
        DOSBASE_TEST_EXPECT_EQ(h.size, std::uint64_t{c.sectors} * 512u);
        DOSBASE_TEST_EXPECT_EQ(ck_read_u16_le(h.bytes.data() + 63u * 512u + 0x1A), std::uint16_t{c.heads});
        const ck_u32 per_cyl = c.heads * 63u, cyls = c.sectors / per_cyl;
        const bool fits = cyls <= 1024u;
        const ck_u32 end = (fits ? cyls * per_cyl : c.sectors) - 1u;
        DOSBASE_TEST_EXPECT_EQ(ck_read_u32_le(h.bytes.data() + 0x1BE + 12), end + 1u - 63u);
        DOSBASE_TEST_EXPECT_EQ(ck_read_u32_le(h.bytes.data() + 63u * 512u + 0x20), end + 1u - 63u);
        DOSBASE_TEST_EXPECT_EQ(h.bytes[0x1BE + 5], static_cast<std::uint8_t>(c.heads - 1u));
        DOSBASE_TEST_EXPECT_EQ(h.bytes[0x1BE + 6] & 0x3Fu, 63u);
        DOSBASE_TEST_EXPECT_EQ(h.bytes[0x1BE + 7] | ((h.bytes[0x1BE + 6] & 0xC0u) << 2), fits ? cyls - 1u : 1023u);
    }
}

// A disk whose whole cylinders hold less than the FAT32 minimum is refused
// before anything is written, down to disks smaller than one cylinder.
DOSBASE_TEST(diskimg_hdd_fat32_refuses_small_disks) {
    const auto count = [](void* ctx, const ck_u8*, ck_u32 len) -> int {
        auto* written = static_cast<std::uint64_t*>(ctx);
        *written += len;
        return *written > (1u << 20) ? -1 : 0;
    };
    for (const ck_u32 sectors : {0u, 1000u, 67535u}) {
        std::uint64_t written = 0;
        ck_error err{};
        DOSBASE_TEST_EXPECT_EQ(
            ck_diskimg_write_hdd_fat32_image(sectors, nullptr, nullptr, nullptr, 0, 0, count, &written, &err), -1);
        DOSBASE_TEST_EXPECT_EQ(written, std::uint64_t{0});
    }
}

#ifdef DOSBASE_TOOL_DIR
// ckmkimg refuses sizes it cannot address, labels CK-DOS 5 FAT32 disks as
// such, and leaves the zeroed data area as a hole.
DOSBASE_TEST(ckmkimg_hdd_size_limit_label_and_sparse_output) {
    namespace fs = std::filesystem;
    const fs::path tool_dir(DOSBASE_TOOL_DIR);
    const auto stamp = std::chrono::steady_clock::now().time_since_epoch().count();
    const fs::path dir = fs::temp_directory_path() / ("ckmkimg-test-" + std::to_string(stamp));
    fs::create_directories(dir);
    const fs::path big = dir / "BIG.IMG";
    DOSBASE_TEST_EXPECT(dosbase::bootstrap_test::run_tool(
                            tool_dir, "ckmkimg", {"hdd", "--size-mb", "2097152", "-o", big.string()}, dir) != 0);
    DOSBASE_TEST_EXPECT(!fs::exists(big));

    const fs::path img = dir / "F32.IMG";
    DOSBASE_TEST_EXPECT_EQ(dosbase::bootstrap_test::run_tool(
                               tool_dir, "ckmkimg", {"hdd", "--size-mb", "256", "--fs", "fat32", "-o", img.string()}, dir),
                           0);
    DOSBASE_TEST_EXPECT_EQ(fs::file_size(img), std::uintmax_t{256u} << 20);
    std::ifstream in(img, std::ios::binary);
    std::vector<char> vbr(512);
    in.seekg(63 * 512);
    in.read(vbr.data(), 512);
    in.close();  // Windows does not remove an open file
    DOSBASE_TEST_EXPECT(std::memcmp(vbr.data() + 0x47, "CKDOS 5.00 ", 11) == 0);
#ifndef _WIN32
    struct stat st {};
    DOSBASE_TEST_EXPECT_EQ(::stat(img.c_str(), &st), 0);
    DOSBASE_TEST_EXPECT(static_cast<std::uintmax_t>(st.st_blocks) * 512u < (std::uintmax_t{16u} << 20));
#endif
    fs::remove_all(dir);
}
#endif

DOSBASE_TEST(diskimg_eltorito_iso9660_boot_catalog_and_extents) {
    std::vector<std::uint8_t> boot1440(1474560, 0);
    boot1440[0] = 0xEB;
    boot1440[510] = 0x55;
    boot1440[511] = 0xAA;

    ck_img_file boot_f{};
    boot_f.dos_path = "BOOT1440.IMG";
    boot_f.attr = 0x20u;
    boot_f.size = static_cast<ck_u32>(boot1440.size());
    boot_f.mem_data = boot1440.data();

    const std::string readme = "ISO README\r\n";
    ck_img_file extra{};
    extra.dos_path = "DOS/README.TXT";
    extra.attr = 0x20u;
    extra.size = static_cast<ck_u32>(readme.size());
    extra.mem_data = reinterpret_cast<const ck_u8*>(readme.data());

    std::vector<std::uint8_t> iso;
    ck_error err{};
    DOSBASE_TEST_EXPECT_EQ(
        ck_diskimg_write_eltorito_iso("CKDOS_400", &boot_f, &extra, 1, vec_write_cb, &iso, &err),
        0);
    DOSBASE_TEST_EXPECT(iso.size() > 1474560u);
    DOSBASE_TEST_EXPECT_EQ(iso.size() % 2048u, std::size_t{0});

    // Primary Volume Descriptor at block 16, El-Torito Boot Record at block 17, Catalog at block 19
    DOSBASE_TEST_EXPECT(std::memcmp(iso.data() + 16u * 2048u + 1u, "CD001", 5) == 0);
    DOSBASE_TEST_EXPECT(std::memcmp(iso.data() + 17u * 2048u + 7u, "EL TORITO SPECIFICATION", 23) == 0);
    DOSBASE_TEST_EXPECT_EQ(ck_read_u32_le(iso.data() + 17u * 2048u + 0x47u), std::uint32_t{19});

    const std::uint8_t* cat = iso.data() + 19u * 2048u;
    std::uint16_t wsum = 0;
    for (std::size_t i = 0; i < 32; i += 2) {
        wsum = static_cast<std::uint16_t>(wsum + ck_read_u16_le(cat + i));
    }
    DOSBASE_TEST_EXPECT_EQ(wsum, std::uint16_t{0});
    DOSBASE_TEST_EXPECT_EQ(cat[0x20], std::uint8_t{0x88});
    DOSBASE_TEST_EXPECT_EQ(cat[0x21], std::uint8_t{0x02});
    const std::uint32_t boot_rba = ck_read_u32_le(cat + 0x28);
    DOSBASE_TEST_EXPECT_EQ(iso[boot_rba * 2048u], std::uint8_t{0xEB});
}

DOSBASE_TEST(diskimg_crc32_and_zip_archive_format) {
    const char* check_str = "123456789";
    DOSBASE_TEST_EXPECT_EQ(
        ck_diskimg_crc32(0, reinterpret_cast<const ck_u8*>(check_str), 9),
        std::uint32_t{0xCBF43926u});

    ck_zip_item z{};
    z.archive_path = "bin/ckmkimg";
    z.unix_mode = 0100755u;
    z.size = 9;
    z.mem_data = reinterpret_cast<const ck_u8*>(check_str);

    std::vector<std::uint8_t> zip_bytes;
    ck_error err{};
    DOSBASE_TEST_EXPECT_EQ(ck_diskimg_write_zip(&z, 1, vec_write_cb, &zip_bytes, &err), 0);
    DOSBASE_TEST_EXPECT_EQ(ck_read_u32_le(zip_bytes.data()), std::uint32_t{0x04034B50u});
    DOSBASE_TEST_EXPECT_EQ(
        ck_read_u32_le(zip_bytes.data() + zip_bytes.size() - 22u),
        std::uint32_t{0x06054B50u});
}

DOSBASE_TEST(diskimg_compiles_for_16bit_dos_with_ckcl) {
    using namespace dosbase::devtools;
    const std::filesystem::path root(DOSBASE_SOURCE_DIR);
    for (const auto& rel : {"src/devtools/core/diskimg_core.c", "src/devtools/dos/ckmkimg.c"}) {
        const auto src_path = root / rel;
        PreprocOptions popts;
        popts.include_dirs = {root / "include", root / "src/devtools/dos"};
        popts.defines = {{"M_I86", "1"}, {"M_I86SM", "1"}, {"MSDOS", "1"}, {"CK_DOS_LEAN", "1"}};
        const std::string pp = preprocess_c_source(read_file_str(src_path), src_path, popts);

        CompileOptions copts;
        copts.module_name = src_path.stem().string();
        copts.model = MemoryModel::small_model;
        copts.pack_structs = true;
        const auto obj = compile_c_to_omf(pp, copts);
        DOSBASE_TEST_EXPECT(obj.size() > 64u);
        DOSBASE_TEST_EXPECT_EQ(obj[0], std::uint8_t{0x80});
    }
}

DOSBASE_TEST(diskimg_floppy_1440k_holds_what_dos_format_leaves_free) {
    // A 1.44 MB disk formatted by DOS (or mformat -f 1440) has 2847 clusters
    // of 512 bytes, 1,457,664 bytes free. ckmkimg's 1.44 MB volume holds
    // exactly that: one file of 2847 clusters fits, one byte more does not.
    // The CK-DOS 5 release payload outgrew this, not the calculation.
    ck_fat_geom geom{};
    ck_diskimg_floppy_geom(CK_FLOPPY_1440K, "CAPACITY", &geom);
    const std::vector<std::uint8_t> payload(2847u * 512u + 1u, 0xE5);
    for (const ck_u32 size : {2847u * 512u, 2847u * 512u + 1u}) {
        ck_img_file file{};
        file.dos_path = "FULL.BIN";
        file.attr = 0x20u;
        file.size = size;
        file.mem_data = payload.data();
        std::vector<std::uint8_t> img;
        ck_error err{};
        const int rc = ck_diskimg_write_fat_volume(&geom, nullptr, &file, 1, vec_write_cb, &img, &err);
        DOSBASE_TEST_EXPECT_EQ(rc, size == 2847u * 512u ? 0 : -1);
    }
}
