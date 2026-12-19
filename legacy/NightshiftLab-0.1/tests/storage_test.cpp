#include "../src/storage.hpp"
#include <windows.h>
#include <iostream>
#include <fstream>

namespace fs = std::filesystem;
using namespace lab;

#define CHECK(expr) do { if (!(expr)) { std::cerr << __LINE__ << ": " #expr "\n"; return 1; } } while (false)

int main() {
    const auto root = fs::temp_directory_path() / (L"Nightshift-test-" + std::to_wstring(GetCurrentProcessId())
        + L"-" + std::to_wstring(GetTickCount64()));
    CHECK(fs::create_directory(root));
    struct Cleanup {
        fs::path dir;
        ~Cleanup() { std::error_code ec; fs::remove_all(dir, ec); }
    } cleanup{root};
    const auto dir = root / L"lab";
    const auto mainFile = dir / L"save.txt", backup = dir / L"save.bak";
    std::string loaded;
    auto read = [&] {
        loaded.clear();
        return readSave(dir, [&](const std::string& value) {
            if (!value.starts_with("OK")) return false;
            loaded = value;
            return true;
        });
    };
    CHECK(read() == ReadStatus::Fresh);
    CHECK(writeSave(dir, "OK1\n"));
    CHECK(read() == ReadStatus::Loaded && loaded == "OK1\n");
    CHECK(!writeSave(dir, "") && !writeSave(dir, std::string(4097, 'X')));
    CHECK(writeSave(dir, "OK2"));
    CHECK(read() == ReadStatus::Loaded && loaded == "OK2");
    std::ofstream(mainFile) << "bad";
    CHECK(read() == ReadStatus::Recovered && loaded == "OK1\n");
    CHECK(writeSave(dir, "OK3"));
    CHECK(fs::remove(mainFile));
    CHECK(read() == ReadStatus::Recovered && loaded == "OK1\n");
    const std::string maxBlob = "OK" + std::string(4094, 'x');
    CHECK(writeSave(dir, maxBlob));
    CHECK(read() == ReadStatus::Loaded && loaded == maxBlob);

    HANDLE locked = CreateFileW(mainFile.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr,
                                OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
    CHECK(locked != INVALID_HANDLE_VALUE);
    const bool saved = writeSave(dir, "OK4");
    CloseHandle(locked);
    CHECK(!saved && read() == ReadStatus::Loaded && loaded == maxBlob);
    std::ofstream(mainFile) << maxBlob << "!";
    std::ofstream(backup) << "bad";
    CHECK(read() == ReadStatus::Invalid && loaded.empty());
    CHECK(!writeSave(dir, "OK5") && fs::file_size(mainFile) == 4097);
    return 0;
}
