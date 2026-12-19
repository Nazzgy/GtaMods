#include "overlay.hpp"
#include <iostream>
using namespace lab;
#define CHECK(x) do { if(!(x)) {std::cerr << __LINE__ << " " #x "\n";return 1;} } while(false)

int main() {
    Gdiplus::GdiplusStartupInput input;
    ULONG_PTR token{};
    CHECK(Gdiplus::GdiplusStartup(&token,&input,nullptr)==Gdiplus::Ok);
    {
        Overlay overlay(GetModuleHandleW(nullptr));
        Session state([](const State&){return true;});
        RECT client{-1920,20,0,1100};
        CHECK(!overlay.window());
        CHECK(overlay.paint(client,state));
        auto w=overlay.window();
        CHECK(w!=nullptr && !IsWindowVisible(w));
        RECT actual{};
        CHECK(GetWindowRect(w,&actual) && actual.left<0 && actual.top>20 && actual.right<0);
        const LONG ex=GetWindowLongW(w,GWL_EXSTYLE);
        CHECK((ex&WS_EX_NOACTIVATE) && (ex&WS_EX_TOOLWINDOW) && (ex&WS_EX_TRANSPARENT) && (ex&WS_EX_LAYERED));
        // Use descriptive bounds here. Windows RPC headers define "small" as a macro.
        RECT compactClient{20,50,1044,680};
        CHECK(overlay.paint(compactClient,state));
        CHECK(GetWindowRect(w,&actual) && actual.left>20 && actual.bottom<680 && actual.top>50 && actual.right<1044);
        const DWORD start=GetGuiResources(GetCurrentProcess(),GR_GDIOBJECTS);
        for(int i=0;i<50;++i){
            state.page=Page(i%Count);
            CHECK(overlay.paint(compactClient,state));
        }
        CHECK(GetGuiResources(GetCurrentProcess(),GR_GDIOBJECTS)<=start+2);
    }
    Gdiplus::GdiplusShutdown(token);
    return 0;
}
