#pragma once
#include <filesystem>
#include <functional>
#include <string>

namespace lab {
enum class ReadStatus { Fresh, Loaded, Recovered, Invalid };

// Pro jeden profil volej nejdřív readSave, poté writeSave na stejném vlákně.
// Při odmítnutí dat musí accept ponechat herní stav beze změny.
ReadStatus readSave(const std::filesystem::path& directory,
                    const std::function<bool(const std::string&)>& accept);
bool writeSave(const std::filesystem::path& directory, const std::string& data);
}
