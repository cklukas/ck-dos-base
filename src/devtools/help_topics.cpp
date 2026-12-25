// Copyright (c) 2026 C. Klukas
// SPDX-License-Identifier: MIT
#include "dosbase/devtools/help_topics.hpp"

#include <algorithm>
#include <cctype>
#include <cstdint>
#include <cstdio>
#include <fstream>
#include <functional>
#include <iterator>
#include <map>
#include <sstream>
#include <stdexcept>

namespace dosbase::devtools {
namespace {

constexpr std::size_t kScreenWidth = 79;
constexpr std::size_t kHelpWidth = 56;     // TEXT_WIDTH of HELP.ASM

std::string folded(std::string s, int (*fold)(int)) {
    for (char& c : s) c = static_cast<char>(fold(static_cast<unsigned char>(c)));
    return s;
}

// Remove the version from TEXT; kHelpNew, kHelpOld, or 0 for all versions.
char take_version(std::string& text) {
    for (const auto& [prefix, mark] : {std::pair{"[6.20+] ", kHelpNew}, std::pair{"[<6.20] ", kHelpOld}}) {
        if (text.rfind(prefix, 0) != 0) continue;
        text.erase(0, std::string_view(prefix).size());
        return mark;
    }
    return 0;
}

std::vector<std::string> wrap(const std::string& text, std::size_t width) {
    std::vector<std::string> lines;
    for (std::size_t at = 0; at < text.size();) {
        std::size_t end = text.size();
        if (end - at > width) {
            end = text.rfind(' ', at + width);
            if (end == std::string::npos || end <= at) throw std::runtime_error("topics.json: no place to break: " + text);
        }
        lines.push_back(text.substr(at, end - at));
        at = end + 1;
    }
    return lines;
}

const HelpTopic& find_topic(const std::vector<HelpTopic>& topics, std::string_view name) {
    for (const auto& t : topics) {
        if (std::find(t.aliases.begin(), t.aliases.end(), name) != t.aliases.end()) return t;
    }
    throw std::runtime_error("topics.json has no topic " + std::string(name));
}

// Byte pair encoding: the most frequent pair becomes code 80h, and so on.
// Zeros and version marks stay as they are.
std::vector<std::string> compress(std::string& text) {
    std::vector<std::string> pairs;
    for (int code = 0x80; code < 0x100; ++code) {
        std::map<std::string, int> uses;
        for (std::size_t i = 0; i + 1 < text.size(); ++i) {
            if (static_cast<unsigned char>(text[i]) >= ' ' && static_cast<unsigned char>(text[i + 1]) >= ' ') ++uses[text.substr(i, 2)];
        }
        const auto best = std::max_element(uses.begin(), uses.end(), [](const auto& a, const auto& b) { return a.second < b.second; });
        if (best == uses.end()) break;
        std::string shorter;
        for (std::size_t i = 0; i < text.size(); ++i) {
            const bool found = text.compare(i, 2, best->first) == 0;
            shorter.push_back(found ? static_cast<char>(code) : text[i]);
            if (found) ++i;
        }
        text = std::move(shorter);
        pairs.push_back(best->first);
    }
    return pairs;
}

}  // namespace

std::vector<HelpTopic> parse_help_topics(const std::filesystem::path& path) {
    std::ifstream in(path, std::ios::binary);
    if (!in) throw std::runtime_error("cannot open topics.json: " + path.string());
    const std::string text((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
    std::size_t p = 0;

    auto fail = [&](const std::string& what) -> void {
        throw std::runtime_error("topics.json:" + std::to_string(1 + std::count(text.begin(), text.begin() + static_cast<std::ptrdiff_t>(std::min(p, text.size())), '\n')) + ": " + what);
    };
    // The next character that is not blank
    auto peek = [&]() -> char {
        while (p < text.size() && std::isspace(static_cast<unsigned char>(text[p]))) ++p;
        return p < text.size() ? text[p] : '\0';
    };
    auto expect = [&](char c) {
        if (peek() != c) fail(std::string("expected ") + c);
        ++p;
    };
    auto parse_str = [&]() -> std::string {
        expect('"');
        std::string out;
        for (; p < text.size() && text[p] != '"'; ++p) {
            if (text[p] == '\\' && p + 1 < text.size()) ++p;
            if (text[p] < ' ' || text[p] > '~') fail("the text is not printable ASCII");
            out.push_back(text[p]);
        }
        expect('"');
        return out;
    };
    // The elements of an array or object, each read by ITEM
    auto parse_all = [&](char open, char close, const std::function<void()>& item) {
        expect(open);
        while (peek() != close) {
            item();
            if (peek() != close) expect(',');
        }
        ++p;
    };
    auto parse_strs = [&]() {
        std::vector<std::string> out;
        parse_all('[', ']', [&] { out.push_back(parse_str()); });
        return out;
    };
    auto parse_topic = [&]() {
        HelpTopic t;
        const std::map<std::string, std::string*> texts = {
            {"topic_id", &t.topic_id}, {"kind", &t.kind}, {"title", &t.title}, {"summary", &t.summary}};
        const std::map<std::string, std::vector<std::string>*> lists = {
            {"aliases", &t.aliases}, {"syntax", &t.syntax}, {"notes", &t.notes},
            {"details", &t.details}, {"errorlevel", &t.errorlevel}, {"see_also", &t.see_also}};
        parse_all('{', '}', [&] {
            const std::string key = parse_str();
            expect(':');
            if (const auto s = texts.find(key); s != texts.end()) {
                *s->second = parse_str();
            } else if (const auto l = lists.find(key); l != lists.end()) {
                *l->second = parse_strs();
            } else if (key == "parameters") {
                parse_all('[', ']', [&] {
                    t.parameters.push_back(parse_strs());
                    if (t.parameters.back().size() != 2) fail("a parameter is [name, description]");
                });
            } else {
                fail("unknown key " + key);
            }
        });
        return t;
    };

    std::vector<HelpTopic> topics;
    parse_all('{', '}', [&] {
        const std::string key = parse_str();
        expect(':');
        if (key == "topics") parse_all('[', ']', [&] { topics.push_back(parse_topic()); });
        else (void)parse_str();
    });
    std::sort(topics.begin(), topics.end(),
              [](const HelpTopic& a, const HelpTopic& b) { return a.topic_id < b.topic_id; });
    return topics;
}

std::vector<std::string> layout_help(const HelpTopic& t, std::size_t width, bool with_details) {
    std::vector<std::string> lines = wrap(t.summary, width);
    auto add = [&](char version, std::string line) {
        if (version != 0) line.insert(line.begin(), version);
        lines.push_back(std::move(line));
    };
    auto paragraph = [&](std::string text) {
        const char version = take_version(text);
        add(version, "");
        for (const std::string& line : wrap(text, width)) add(version, line);
    };

    lines.emplace_back();
    for (std::string line : t.syntax) {
        const char version = take_version(line);
        if (line.size() > width) throw std::runtime_error("topics.json: syntax line too long: " + line);
        add(version, line);
    }

    // The names in a column; one that is too long has a line of its own.
    std::size_t column = 0;
    for (const auto& each : t.parameters) {
        std::string name = each[0];
        (void)take_version(name);
        if (name.size() <= width / 3) column = std::max(column, name.size());
    }
    if (!t.parameters.empty()) lines.emplace_back();
    for (const auto& each : t.parameters) {
        std::string name = each[0];
        const char version = take_version(name);
        const std::string indent(column + 4, ' ');
        std::string left = "  " + name;
        if (name.size() > column) {
            add(version, left);
            left.clear();
        }
        left.resize(indent.size(), ' ');
        for (const std::string& line : wrap(each[1], width - indent.size())) {
            add(version, left + line);
            left = indent;
        }
    }
    for (const std::string& note : t.notes) paragraph(note);
    if (with_details) {
        for (const std::string& detail : t.details) paragraph(detail);
    }
    return lines;
}

std::string help_trailer(const std::vector<HelpTopic>& topics, std::string_view stem) {
    auto text = [](const HelpTopic& t) {
        std::string out;
        for (const std::string& line : layout_help(t, kScreenWidth, false)) out += line + "\r\n";
        return out;
    };
    const HelpTopic& own = find_topic(topics, stem);
    std::string out;
    for (const std::string& level : {own.errorlevel.empty() ? "0" : own.errorlevel.front(),
                                     own.errorlevel.empty() ? "0" : own.errorlevel.back()}) {
        out.push_back(static_cast<char>(std::stoi(level)));
    }
    out += text(own);
    if (stem == "COMMAND") {
        for (const HelpTopic& t : topics) {
            if (t.kind != "internal") continue;
            for (const std::string& name : t.aliases) {
                out.push_back(static_cast<char>(name.size()));
                out += name;
            }
            out += '\t' + text(t);
        }
    }
    out.push_back('\0');
    const auto back = static_cast<std::uint16_t>(-static_cast<int>(out.size() + 4));
    out.push_back(static_cast<char>(back & 0xFF));
    out.push_back(static_cast<char>(back >> 8));
    return out + "/?";
}

std::string render_help_data(const std::vector<HelpTopic>& topics) {
    std::string pool;
    std::map<std::string, std::size_t> once;
    auto add = [&](const std::string& s) {
        const auto [it, fresh] = once.emplace(s, pool.size());
        if (fresh) pool.append(s).push_back('\0');
        return it->second;
    };
    auto add_run = [&](const std::vector<std::string>& lines) {
        const std::size_t start = pool.size();
        for (const auto& line : lines) pool.append(line).push_back('\0');
        return start;
    };
    struct Alias { std::string name; std::size_t offset; std::size_t topic; };
    std::vector<Alias> aliases;
    std::string text;
    for (const auto& t : topics) {
        for (const auto& line : layout_help(t, kHelpWidth, true)) text.append(line).push_back('\0');
    }
    const std::vector<std::string> pairs = compress(text);
    std::size_t next = 0;                     // where the text of the topic begins
    std::ostringstream records;
    for (std::size_t i = 0; i < topics.size(); ++i) {
        const auto& t = topics[i];
        const std::size_t lines = layout_help(t, kHelpWidth, true).size();
        const std::size_t id = add(t.topic_id), title = add(t.title), see = add_run(t.see_also);
        records << "        DW " << id << ',' << title << ',' << next << ',' << see << " ; " << t.topic_id << "\r\n"
                << "        DB " << lines << ',' << t.see_also.size() << "\r\n";
        for (std::size_t line = 0; line < lines; ++line) next = text.find('\0', next) + 1;
        for (const auto& alias : t.aliases) aliases.push_back({alias, add(alias), i});
    }
    std::stable_sort(aliases.begin(), aliases.end(), [&](const Alias& a, const Alias& b) {
        return folded(a.name, std::toupper) < folded(b.name, std::toupper);
    });
    std::ostringstream out;
    out << "; Generated from CMD/HELP/topics.json.  Do not edit by hand.\r\n\r\n"
        << "HELP_TOPIC_COUNT EQU " << topics.size() << "\r\n"
        << "HELP_TOPIC_SIZE  EQU 10\r\n"
        << "HELP_ALIAS_COUNT EQU " << aliases.size() << "\r\n\r\n"
        << "; Per-topic record: the offsets of its name and title in HELP_POOL, of its\r\n"
        << "; lines in HELP_TEXT and of its see-also names in HELP_POOL, and the number of\r\n"
        << "; lines and names.  All of them end with a zero byte.  A line that begins with\r\n"
        << "; HELP_NEW or HELP_OLD (INC/HELPSW.INC) is not for all DOS versions.\r\n"
        << "HELP_TOPICS LABEL BYTE\r\n" << records.str()
        << "\r\n; Sorted case-folded lookup table: pool offset of name, topic index.\r\n"
        << "HELP_ALIASES LABEL BYTE\r\n";
    for (const auto& a : aliases) {
        out << "        DW " << a.offset << "\r\n        DB " << a.topic << " ; " << a.name << "\r\n";
    }
    auto bytes = [&](const char* label, const std::string& data) {
        out << "\r\n" << label << " LABEL BYTE\r\n";
        char hex[8];
        for (std::size_t i = 0; i < data.size(); ++i) {
            std::snprintf(hex, sizeof hex, "0%02XH", static_cast<unsigned char>(data[i]));
            out << (i % 16 == 0 ? "        DB " : ",") << hex << (i % 16 == 15 || i + 1 == data.size() ? "\r\n" : "");
        }
    };
    bytes("HELP_POOL", pool);
    out << "\r\n; A code from 80h on in HELP_TEXT stands for the two codes in this table.";
    std::string table;
    for (const std::string& pair : pairs) table += pair;
    bytes("HELP_PAIRS", table);
    bytes("HELP_TEXT", text);
    return out.str();
}

std::string render_command_reference(const std::vector<HelpTopic>& topics, const std::string& topics_sha) {
    auto versions = [](char mark) {
        return mark == kHelpNew ? "from version 6.20 on" : mark == kHelpOld ? "before version 6.20" : "";
    };
    auto link = [](const std::string& id) { return "[`" + id + "`](#" + folded(id, std::tolower) + ")"; };
    std::ostringstream md;
    md << "---\n"
       << "title: Command Reference\n"
       << "description: Auto-generated encyclopedia of all " << topics.size()
       << " CK-DOS 5.0 commands, full-screen DOSUI applications, and memory utilities.\n"
       << "---\n"
       << "# CK-DOS 5.0 Command Reference\n\n"
       << "> [!NOTE]\n"
       << "> Auto-generated deterministically by `ckdist gen-docs` from `os/ck-dos-5/src/CMD/HELP/topics.json` "
       << "(`" << topics_sha.substr(0, 12) << "`, " << topics.size() << " topics). "
       << "Run `ckdist gen-docs --check` in CI to verify synchronization.\n\n"
       << "The summary, the syntax, the parameters and the remarks below them are what the command prints with `/?`. "
       << "`HELP [topic]` shows the whole topic in the full-screen **CK Help** (`HELP.COM`). "
       << "Lines marked with a version are shown only when `VERSION=` selects one, "
       << "see [DOS Versions](dos-versions.md).\n\n"
       << "## Quick Index\n\n"
       << "| Command | Summary |\n"
       << "|---|---|\n";
    for (const auto& t : topics) {
        md << "| " << link(t.topic_id);
        std::string others;
        for (const auto& a : t.aliases) {
            if (a != t.topic_id) others += (others.empty() ? "`" : ", `") + a + "`";
        }
        if (!others.empty()) md << " (" << others << ")";
        md << " | " << t.summary << " |\n";
    }
    md << "\n## Detailed Command Entries\n\n";
    for (const auto& t : topics) {
        md << "### " << t.topic_id << "\n\n"
           << "**" << t.title << "** — " << t.summary << "\n\n";
        if (t.aliases.size() > 1) {
            md << "- **Spellings:** ";
            for (std::size_t i = 0; i < t.aliases.size(); ++i) md << (i > 0 ? ", `" : "`") << t.aliases[i] << "`";
            md << "\n\n";
        }
        md << "```text\n";
        for (std::string line : t.syntax) {
            const std::string when = versions(take_version(line));
            md << line << (when.empty() ? "" : "    (" + when + ")") << "\n";
        }
        md << "```\n\n";
        for (const auto& each : t.parameters) {
            std::string name = each[0];
            const std::string when = versions(take_version(name));
            md << "- `" << name << "`" << (when.empty() ? "" : " (" + when + ")") << ": " << each[1] << "\n";
        }
        if (!t.parameters.empty()) md << "\n";
        for (const auto* paragraphs : {&t.notes, &t.details}) {
            for (std::string para : *paragraphs) {
                const std::string when = versions(take_version(para));
                md << (when.empty() ? "" : "(" + when + ") ") << para << "\n\n";
            }
        }
        if (!t.see_also.empty()) {
            md << "**See also:** ";
            for (std::size_t i = 0; i < t.see_also.size(); ++i) md << (i > 0 ? " · " : "") << link(t.see_also[i]);
            md << "\n\n";
        }
    }
    return md.str();
}

}  // namespace dosbase::devtools
