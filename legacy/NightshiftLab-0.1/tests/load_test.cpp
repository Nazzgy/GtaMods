#include <windows.h>
#include <filesystem>
#include <fstream>
#include <iostream>
int wmain(int argc, wchar_t** argv){
    if (argc!=2) return 1;
    namespace fs=std::filesystem;
    fs::path file=fs::absolute(argv[1]);
    if (GetModuleHandleW(file.filename().c_str())) return 2;
    auto status=file.parent_path()/L"NightshiftLab"/L"status.log";
    auto before=fs::exists(status) ? fs::last_write_time(status) : fs::file_time_type::min();
    if(!LoadLibraryW(file.c_str())) {std::cerr<<"LoadLibraryW error "<<GetLastError(); return 3;}
    for(int i=0;i<100;++i){
        Sleep(50);
        if (!fs::exists(status) || fs::last_write_time(status)<=before) continue;
        std::string line;
        std::ifstream log(status);
        if(std::getline(log,line) && line.find("ready")!=std::string::npos) {
            std::cout<<line<<"\n";return 0;
        }
    }
    return 4;
}
