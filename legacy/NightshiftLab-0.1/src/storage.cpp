#include "storage.hpp"
#include <windows.h>
#include <fstream>

namespace lab {
namespace {
namespace fs = std::filesystem;
constexpr DWORD maxBytes = 4096;

struct Profile {
    fs::path directory;
    std::string trusted;
    bool writable = false;
};
thread_local Profile profile;

bool replaceFile(const fs::path& target, const std::string& data) {
    const fs::path tmp = target.wstring() + L"." + std::to_wstring(GetCurrentProcessId())
        + L"." + std::to_wstring(GetTickCount64()) + L".tmp";
    HANDLE file = CreateFileW(tmp.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (file == INVALID_HANDLE_VALUE) return false;
    DWORD count = 0;
    const bool complete = WriteFile(file, data.data(), static_cast<DWORD>(data.size()), &count, nullptr)
        && count == data.size() && FlushFileBuffers(file);
    if (CloseHandle(file) && complete &&
        MoveFileExW(tmp.c_str(), target.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH))
        return true;
    DeleteFileW(tmp.c_str());
    return false;
}
}

ReadStatus readSave(const fs::path& directory, const std::function<bool(const std::string&)>& accept) {
    profile = Profile{directory, {}, false};
    bool fresh = true;
    for (bool backup : {false, true}) {
        const auto path = directory / (backup ? L"save.bak" : L"save.txt");
        std::error_code ec;
        const auto status = fs::symlink_status(path, ec);
        if (status.type() == fs::file_type::not_found) continue;
        fresh = false;
        if (ec || !fs::is_regular_file(status)) continue;
        std::ifstream file(path, std::ios::binary);
        std::string data(maxBytes + 1, '\0');
        file.read(data.data(), maxBytes + 1);
        if (file.bad() || !file.eof() || file.gcount() < 1) continue;
        data.resize(static_cast<size_t>(file.gcount()));
        if (!accept(data)) continue;
        profile.trusted = std::move(data);
        profile.writable = true;
        return backup ? ReadStatus::Recovered : ReadStatus::Loaded;
    }
    profile.writable = fresh;
    return fresh ? ReadStatus::Fresh : ReadStatus::Invalid;
}

bool writeSave(const fs::path& directory, const std::string& data) {
    if (!profile.writable || directory != profile.directory || data.empty() || data.size() > maxBytes)
        return false;
    std::error_code ec;
    fs::create_directories(directory, ec);
    if (ec) return false;
    // Po obnově může být hlavní soubor poškozený. Zálohuj pouze ověřená data.
    if (!profile.trusted.empty() && !replaceFile(directory / L"save.bak", profile.trusted)) return false;
    if (!replaceFile(directory / L"save.txt", data)) return false;
    profile.trusted = data;
    return true;
}
}
