#include "overlay.hpp"
#include "storage.hpp"
#include <fstream>
#include <array>

namespace {
namespace fs=std::filesystem;
using namespace lab;
bool focused(RECT& bounds) {
    HWND h=GetForegroundWindow();
    DWORD pid=0;
    if(!h || !GetWindowThreadProcessId(h,&pid) || pid!=GetCurrentProcessId()
        || !IsWindowVisible(h) || IsIconic(h) || (GetWindowLongW(h,GWL_EXSTYLE)&WS_EX_TOOLWINDOW))
        return false;
    RECT r{};
    POINT pt{};
    if(!GetClientRect(h,&r) || !ClientToScreen(h,&pt) || r.right<480 || r.bottom<320) return false;
    OffsetRect(&r,pt.x,pt.y);
    bounds=r;
    return true;
}
unsigned sampleKeys() {
    unsigned result=0;
    if(GetAsyncKeyState(VK_MENU)&0x8000) return 0;
    for(unsigned i=0;i<4;i++) if(GetAsyncKeyState(VK_F1+i)&0x8000) result|=(1u<<i);
    return result;
}
void logStatus(const fs::path& dir, const char* text) {
    std::ofstream out(dir/L"status.log",std::ios::trunc);
    out<<"NightshiftLab 0.1 | "<<text<<"\n";
}
void run(HMODULE mod,const fs::path& dir) {
    Session session([&](const State& s) {return writeSave(dir,encode(s));});
    auto status=readSave(dir,[&](const std::string& data){return decode(data,session.s);});
    if(status==ReadStatus::Invalid) {
        session.locked=true;
        session.message=L"Profil nelze načíst. Původní soubory zůstaly beze změny.";
    } else if(status==ReadStatus::Recovered) {
        session.message=L"Poškozené uložení. Načtena poslední funkční záloha.";
    }
    Overlay overlay(mod);
    logStatus(dir,session.locked?"ready | save invalid | read-only":"ready | F4");
    ULONGLONG before=GetTickCount64();
    RECT previous{};
    bool painted=false;
    for(;;) {
        MSG msg{};
        while(PeekMessageW(&msg,nullptr,0,0,PM_REMOVE)){
            if(msg.message==WM_QUIT) return;
            TranslateMessage(&msg);DispatchMessageW(&msg);
        }
        RECT bounds{};
        const bool active=focused(bounds);
        const auto now=GetTickCount64();
        const int dt=int(std::min<ULONGLONG>(now-before,200));
        before=now;
        const bool dirty=session.tick(dt,active,active?sampleKeys():0u);
        if(active && session.visible) {
            if(dirty || !painted || !EqualRect(&bounds,&previous)){
                painted=overlay.paint(bounds,session);
                if(!painted){
                    logStatus(dir,"overlay failed | retry with F4");
                    session.visible=false;session.step=-1;
                }
                previous=bounds;
            }
            overlay.show(painted);
        } else {
            overlay.show(false);
            painted=false;
        }
        const DWORD interval=active ? (session.playing()?12u:20u) : 150u;
        MsgWaitForMultipleObjectsEx(0,nullptr,interval,QS_ALLINPUT,MWMO_INPUTAVAILABLE);
    }
}
DWORD WINAPI start(void* arg) noexcept {
    auto mod=static_cast<HMODULE>(arg);
    try {
        std::wstring name(32768,L'\0');
        auto size=GetModuleFileNameW(mod,name.data(),DWORD(name.size()));
        if(!size || size==name.size()) return 1;
        name.resize(size);
        const fs::path dir=fs::path(name).parent_path()/L"NightshiftLab";
        std::error_code ec;
        fs::create_directories(dir,ec);
        SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
        ULONG_PTR token{};
        Gdiplus::GdiplusStartupInput input;
        if(Gdiplus::GdiplusStartup(&token,&input,nullptr)!=Gdiplus::Ok) {
            logStatus(dir,"GDI+ unavailable");return 2;
        }
        try { run(mod,dir); }
        catch(...) {logStatus(dir,"stopped after an unexpected error");}
        Gdiplus::GdiplusShutdown(token);
    } catch(...) {return 3;}
    return 0;
}
}

// VODKA holds the library for the lifetime of the process. Never wait here.
BOOL WINAPI DllMain(HINSTANCE dll,DWORD reason,LPVOID) {
    if(reason==DLL_PROCESS_ATTACH){
        HANDLE thread=CreateThread(nullptr,0,start,dll,0,nullptr);
        if(!thread) return FALSE;
        CloseHandle(thread);
    }
    return TRUE;
}
