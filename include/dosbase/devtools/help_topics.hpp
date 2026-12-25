// Copyright (c) 2026 C. Klukas
// SPDX-License-Identifier: MIT
//
// CMD/HELP/topics.json of CK-DOS 5: the one source of the /? texts, of HELP
// and of docs/dos5/command-reference.md.
#pragma once

#include <cstddef>
#include <filesystem>
#include <string>
#include <string_view>
#include <vector>

namespace dosbase::devtools {

// A syntax line, a note, a detail or the name of a parameter that begins with
// "[6.20+] " is only for DOS 6.20 and later, with "[<6.20] " only for the
// versions before.  In the laid out lines these are the first characters
// HELP_NEW and HELP_OLD of INC/HELPSW.INC.
inline constexpr char kHelpNew = 0x0E;
inline constexpr char kHelpOld = 0x0F;

struct HelpTopic {
    std::string topic_id;
    std::string kind;                                   // "internal" (in COMMAND.COM) or empty
    std::vector<std::string> aliases;                   // the names of a command
    std::string title;
    std::string summary;
    std::vector<std::string> syntax;
    std::vector<std::vector<std::string>> parameters;   // name, description
    std::vector<std::string> notes;                     // in /? too
    std::vector<std::string> details;                   // in HELP and the reference
    std::vector<std::string> errorlevel;                // after /?: always, or before and from 6.20
    std::vector<std::string> see_also;
};

std::vector<HelpTopic> parse_help_topics(const std::filesystem::path& json);

// The topic as lines of at most WIDTH characters.
std::vector<std::string> layout_help(const HelpTopic& topic, std::size_t width, bool with_details);

// What INC/HELPSW.INC reads at the end of the program file STEM.COM or .EXE;
// for COMMAND with the texts of the internal commands.
std::string help_trailer(const std::vector<HelpTopic>& topics, std::string_view stem);

// CMD/HELP/HELPDATA.INC
std::string render_help_data(const std::vector<HelpTopic>& topics);

std::string render_command_reference(const std::vector<HelpTopic>& topics, const std::string& topics_sha);

}  // namespace dosbase::devtools
