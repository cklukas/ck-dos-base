// Copyright (c) 2026 C. Klukas
// SPDX-License-Identifier: MIT
#include "test_harness.hpp"

#include "dosbase/devtools/mz_image.hpp"
#include "dosbase/devtools/omf_library.hpp"

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <sstream>
#include <string>
#include <vector>

namespace {
namespace fs = std::filesystem;
using dosbase::devtools::MzImage;
using dosbase::devtools::OmfLibrary;

class TemporaryDirectory {
public:
    TemporaryDirectory() {
        static std::atomic<std::uint64_t> sequence{0};
        const auto stamp = std::chrono::steady_clock::now().time_since_epoch().count();
        path_ = fs::temp_directory_path() /
                ("dosbase-rt-" + std::to_string(stamp) + "-" +
                 std::to_string(sequence.fetch_add(1)));
        fs::create_directories(path_);
    }
    ~TemporaryDirectory() {
        std::error_code ec;
        fs::remove_all(path_, ec);
    }
    [[nodiscard]] const fs::path& path() const noexcept { return path_; }

private:
    fs::path path_;
};

void write_text_file(const fs::path& path, const std::string& content) {
    std::ofstream out(path, std::ios::binary | std::ios::trunc);
    out.write(content.data(), static_cast<std::streamsize>(content.size()));
}

std::vector<std::uint8_t> read_binary_file(const fs::path& path) {
    std::ifstream in(path, std::ios::binary);
    return std::vector<std::uint8_t>(std::istreambuf_iterator<char>(in),
                                     std::istreambuf_iterator<char>());
}

bool has_symbol(const OmfLibrary& lib, const std::string& name) {
    for (const auto& entry : lib.symbols()) {
        if (entry.name == name) {
            return true;
        }
    }
    return false;
}

// Paragraph-relative address `SSSS:OOOO` of the map line naming `name`
// (a public, or a group in the "Origin Group" table), as a linear offset.
std::size_t map_address(const fs::path& map, const std::string& name) {
    std::ifstream in(map);
    std::string sym;
    for (std::string line; std::getline(in, line);) {
        std::istringstream fields(line);
        std::string at;
        if (fields >> at >> sym && sym == name && at.size() > 5 && at[4] == ':') {
            return std::stoul(at.substr(0, 4), nullptr, 16) * 16 +
                   std::stoul(at.substr(5), nullptr, 16);
        }
    }
    return 0;
}

// MS-DOS 4 MEM reads DOS_TopOfMemory, which Microsoft's C startup took from
// PSP:2 at entry: crt0 must copy `mov bx,es:[2]` into it, not keep a
// constant (the image is linked with /MAP to find the variable).
bool stores_psp_top(const fs::path& exe, const fs::path& map) {
    const std::size_t var = map_address(map, "_DOS_TopOfMemory");
    const std::size_t dgroup = map_address(map, "DGROUP");
    if (var <= dgroup) return false;
    const MzImage mz = MzImage::parse(read_binary_file(exe));
    const auto image = mz.image();
    const std::uint8_t store[] = {0x26, 0x8B, 0x1E, 0x02, 0x00, 0x89, 0x1E,
                                  static_cast<std::uint8_t>(var - dgroup),
                                  static_cast<std::uint8_t>((var - dgroup) >> 8)};
    return std::search(image.begin(), image.end(), std::begin(store), std::end(store)) !=
           image.end();
}

}  // namespace

#ifdef DOSBASE_TOOL_DIR
DOSBASE_TEST(runtime_clean_room_libs_build_package_and_link) {
    const fs::path rt_root = fs::path(DOSBASE_SOURCE_DIR) / "runtime";
    const fs::path tool_dir(DOSBASE_TOOL_DIR);

    TemporaryDirectory temp;
    const fs::path d = temp.path();

    auto run_asm = [&](const fs::path& src, const std::string& obj) {
        const fs::path local_asm = d / src.filename();
        fs::copy_file(src, local_asm, fs::copy_options::overwrite_existing);
        DOSBASE_TEST_EXPECT_EQ(
            dosbase::bootstrap_test::run_tool(
                tool_dir, "ckmasm", {"-Mx", src.filename().string() + "," + obj + ";"}, d),
            0);
    };

    auto run_cc = [&](const fs::path& src, const std::string& obj) {
        DOSBASE_TEST_EXPECT_EQ(
            dosbase::bootstrap_test::run_tool(
                tool_dir, "ckcl", {"-c", "-AS", "-Zl", "-Fo" + obj, src.string()}, d),
            0);
    };

    auto run_lib = [&](const std::string& libname, const std::vector<std::string>& objs) {
        std::ostringstream rsp;
        rsp << libname << "\nY\n";
        for (std::size_t i = 0; i < objs.size(); ++i) {
            rsp << "+" << objs[i] << (i + 1 < objs.size() ? "&\n" : ";\n");
        }
        const std::string rsp_name = libname + ".RSP";
        write_text_file(d / rsp_name, rsp.str());
        DOSBASE_TEST_EXPECT_EQ(
            dosbase::bootstrap_test::run_tool(tool_dir, "cklib", {"@" + rsp_name}, d),
            0);
    };

    run_asm(rt_root / "crt" / "crt0.asm", "CRT0.OBJ");
    run_asm(rt_root / "crt" / "dos_io.asm", "DOS_IO.OBJ");
    run_cc(rt_root / "crt" / "crt_mem.c", "CRT_MEM.OBJ");
    run_cc(rt_root / "crt" / "crt_str.c", "CRT_STR.OBJ");
    run_cc(rt_root / "crt" / "crt_stdio.c", "CRT_STDIO.OBJ");
    run_cc(rt_root / "crt" / "setargv.c", "SETARGV.OBJ");
    run_cc(rt_root / "crt" / "binmode.c", "BINMODE.OBJ");
    run_cc(rt_root / "comsubs" / "comsubs.c", "COMSUBS.OBJ");
    run_asm(rt_root / "comsubs" / "realopen.asm", "REALOPEN.OBJ");
    run_cc(rt_root / "string" / "string_ext.c", "STRING.OBJ");
    run_asm(rt_root / "cassfar" / "cassfar.asm", "CASSFAR.OBJ");

    run_lib("SLIBCE.LIB", {"CRT0.OBJ", "DOS_IO.OBJ", "CRT_MEM.OBJ", "CRT_STR.OBJ", "CRT_STDIO.OBJ"});
    run_lib("COMSUBS.LIB", {"COMSUBS.OBJ", "REALOPEN.OBJ"});
    run_lib("CASSFAR.LIB", {"CASSFAR.OBJ"});

    const OmfLibrary slib = OmfLibrary::parse(read_binary_file(d / "SLIBCE.LIB"));
    DOSBASE_TEST_EXPECT(has_symbol(slib, "__acrtused"));
    DOSBASE_TEST_EXPECT(has_symbol(slib, "__chkstk"));
    DOSBASE_TEST_EXPECT(has_symbol(slib, "_printf"));
    DOSBASE_TEST_EXPECT(has_symbol(slib, "_malloc"));
    DOSBASE_TEST_EXPECT(has_symbol(slib, "_strlen"));
    DOSBASE_TEST_EXPECT(has_symbol(slib, "_intdos"));
    DOSBASE_TEST_EXPECT(has_symbol(slib, "_int86"));

    const OmfLibrary comsubs = OmfLibrary::parse(read_binary_file(d / "COMSUBS.LIB"));
    DOSBASE_TEST_EXPECT(has_symbol(comsubs, "_comgetarg"));
    DOSBASE_TEST_EXPECT(has_symbol(comsubs, "_computmsg"));
    DOSBASE_TEST_EXPECT(has_symbol(comsubs, "_com_toupper"));
    DOSBASE_TEST_EXPECT(has_symbol(comsubs, "REALOPEN"));

    const OmfLibrary cassfar = OmfLibrary::parse(read_binary_file(d / "CASSFAR.LIB"));
    DOSBASE_TEST_EXPECT(has_symbol(cassfar, "BOXDR"));
    DOSBASE_TEST_EXPECT(has_symbol(cassfar, "COLOR"));
    DOSBASE_TEST_EXPECT(has_symbol(cassfar, "CORNER"));
    DOSBASE_TEST_EXPECT(has_symbol(cassfar, "SLCTP"));
    DOSBASE_TEST_EXPECT(has_symbol(cassfar, "WWRAP"));

    write_text_file(
        d / "APP.C",
        "extern int printf(const char *, ...);\n"
        "extern unsigned int strlen(const char *);\n"
        "extern void *malloc(unsigned int);\n"
        "extern int com_toupper(unsigned char);\n"
        "static char big_bss[8192];\n"
        "int comm_arr[2048];\n"
        "int main(void) {\n"
        "    char *p = (char *)malloc(16);\n"
        "    big_bss[8191] = 1;\n"
        "    comm_arr[2047] = 2;\n"
        "    if (p) printf(\"%u %c %d\\n\", strlen(\"DOS\"), com_toupper('a'), big_bss[0] + comm_arr[0]);\n"
        "    return 0;\n"
        "}\n");
    run_cc(d / "APP.C", "APP.OBJ");

    DOSBASE_TEST_EXPECT_EQ(
        dosbase::bootstrap_test::run_tool(
            tool_dir, "cklink", {"APP.OBJ,APP.EXE,APP.MAP/MAP,SLIBCE.LIB+COMSUBS.LIB;"}, d),
        0);
    DOSBASE_TEST_EXPECT(fs::is_regular_file(d / "APP.EXE"));

    const auto exe_bytes = read_binary_file(d / "APP.EXE");
    DOSBASE_TEST_EXPECT(exe_bytes.size() < 10000u);
    const MzImage mz = MzImage::parse(exe_bytes);
    DOSBASE_TEST_EXPECT_EQ(mz.header().signature, std::uint16_t{0x5A4D});
    DOSBASE_TEST_EXPECT(mz.header().minimum_extra_paragraphs >= 768u);
    DOSBASE_TEST_EXPECT(stores_psp_top(d / "APP.EXE", d / "APP.MAP"));
}

DOSBASE_TEST(runtime_medium_model_mlibce_float_and_dos_link) {
    const fs::path rt_root = fs::path(DOSBASE_SOURCE_DIR) / "runtime";
    const fs::path tool_dir(DOSBASE_TOOL_DIR);

    TemporaryDirectory temp;
    const fs::path d = temp.path();

    auto run_asm = [&](const fs::path& src, const std::string& obj, bool farcode) {
        const fs::path local_asm = d / src.filename();
        fs::copy_file(src, local_asm, fs::copy_options::overwrite_existing);
        std::vector<std::string> args = {"-Mx"};
        if (farcode) args.push_back("-DFARCODE");
        args.push_back(src.filename().string() + "," + obj + ";");
        DOSBASE_TEST_EXPECT_EQ(
            dosbase::bootstrap_test::run_tool(tool_dir, "ckmasm", args, d), 0);
    };

    auto run_cc_mm = [&](const fs::path& src, const std::string& obj, bool omit_lib = true,
                         const char* extra_def = nullptr) {
        std::vector<std::string> args = {"-c", "-AM", "-I" + (rt_root / "include").string()};
        if (omit_lib) args.push_back("-Zl");
        if (extra_def) args.push_back(extra_def);
        args.push_back("-Fo" + obj);
        args.push_back(src.string());
        DOSBASE_TEST_EXPECT_EQ(
            dosbase::bootstrap_test::run_tool(tool_dir, "ckcl", args, d), 0);
    };

    run_asm(rt_root / "crt" / "crt0.asm", "MCRT0.OBJ", true);
    run_asm(rt_root / "crt" / "crt_fmem.asm", "CRT_FMEM.OBJ", false);
    run_asm(rt_root / "crt" / "crt_fp386.asm", "CRT_FP386.OBJ", false);
    run_cc_mm(rt_root / "crt" / "crt_mem.c", "CRT_MEM.OBJ");
    run_cc_mm(rt_root / "crt" / "crt_str.c", "CRT_STR.OBJ");
    run_cc_mm(rt_root / "crt" / "crt_fp.c", "CRT_FP.OBJ");
    run_cc_mm(rt_root / "crt" / "crt_math.c", "CRT_MATH.OBJ", true, "-DCRT_PART_CORE");
    run_cc_mm(rt_root / "crt" / "crt_math.c", "CRT_MATX.OBJ", true, "-DCRT_PART_EXTRA");
    run_cc_mm(rt_root / "crt" / "crt_dos.c", "CRT_DOS.OBJ", true, "-DCRT_PART_CORE");
    run_cc_mm(rt_root / "crt" / "crt_dos.c", "CRT_DOSX.OBJ", true, "-DCRT_PART_EXTRA");
    run_cc_mm(rt_root / "crt" / "crt_mstdio.c", "CRT_MSTDIO.OBJ", true, "-DCRT_PART_CORE");
    run_cc_mm(rt_root / "crt" / "crt_mstdio.c", "CRT_MSCN.OBJ", true, "-DCRT_PART_EXTRA");

    {
        std::ostringstream rsp;
        rsp << "MLIBCE.LIB\nY\n"
            << "+MCRT0.OBJ&\n+CRT_FMEM.OBJ&\n+CRT_FP386.OBJ&\n+CRT_MEM.OBJ&\n+CRT_STR.OBJ&\n"
            << "+CRT_FP.OBJ&\n+CRT_MATH.OBJ&\n+CRT_MATX.OBJ&\n+CRT_DOS.OBJ&\n+CRT_DOSX.OBJ&\n"
            << "+CRT_MSTDIO.OBJ&\n+CRT_MSCN.OBJ;\n";
        write_text_file(d / "MLIBCE.RSP", rsp.str());
        DOSBASE_TEST_EXPECT_EQ(
            dosbase::bootstrap_test::run_tool(tool_dir, "cklib", {"@MLIBCE.RSP"}, d), 0);
    }

    const OmfLibrary mlib = OmfLibrary::parse(read_binary_file(d / "MLIBCE.LIB"));
    DOSBASE_TEST_EXPECT(has_symbol(mlib, "___dadd"));
    DOSBASE_TEST_EXPECT(has_symbol(mlib, "_sin"));
    DOSBASE_TEST_EXPECT(has_symbol(mlib, "_pow"));
    DOSBASE_TEST_EXPECT(has_symbol(mlib, "_strtod"));
    DOSBASE_TEST_EXPECT(has_symbol(mlib, "__fmalloc"));
    DOSBASE_TEST_EXPECT(has_symbol(mlib, "_spawnve"));

    write_text_file(
        d / "MAPP.C",
        "#include <dos.h>\n"
        "#include <float.h>\n"
        "#include <i86.h>\n"
        "#include <malloc.h>\n"
        "#include <math.h>\n"
        "#include <process.h>\n"
        "#include <stdio.h>\n"
        "#include <stdlib.h>\n"
        "#include <string.h>\n"
        "#include <sys/stat.h>\n"
        "int main(void) {\n"
        "    char buf[64];\n"
        "    int exp = 0;\n"
        "    double x = strtod(\"3.141592653589793\", NULL);\n"
        "    double y = sin(x / 6.0) + pow(2.0, 3.0) + ldexp(frexp(1.5, &exp), exp);\n"
        "    char __far *fp = (char __far *)_fmalloc(256);\n"
        "    if (fp) { _fmemset(fp, 'A', 16); _ffree(fp); }\n"
        "    sprintf(buf, \"%.*E|% .7G|% ld\", 4, y, y, -42L);\n"
        "    return (buf[0] != '\\0' && y < DBL_MAX) ? 0 : 1;\n"
        "}\n");
    run_cc_mm(d / "MAPP.C", "MAPP.OBJ", false);

    DOSBASE_TEST_EXPECT_EQ(
        dosbase::bootstrap_test::run_tool(
            tool_dir, "cklink", {"MAPP.OBJ,MAPP.EXE,MAPP.MAP/MAP,MLIBCE.LIB;"}, d),
        0);
    DOSBASE_TEST_EXPECT(fs::is_regular_file(d / "MAPP.EXE"));
    const MzImage mz = MzImage::parse(read_binary_file(d / "MAPP.EXE"));
    DOSBASE_TEST_EXPECT_EQ(mz.header().signature, std::uint16_t{0x5A4D});
    DOSBASE_TEST_EXPECT(stores_psp_top(d / "MAPP.EXE", d / "MAPP.MAP"));
}
#endif
