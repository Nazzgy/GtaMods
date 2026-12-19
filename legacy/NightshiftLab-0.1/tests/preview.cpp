#include "panel.hpp"
#include <filesystem>
#include <iostream>
int main() {
    using namespace lab;
    using namespace Gdiplus;
    GdiplusStartupInput input;
    ULONG_PTR token{};
    if(GdiplusStartup(&token,&input,nullptr)!=Gdiplus::Ok) return 1;
    const CLSID png={0x557cf406,0x1a04,0x11d3,{0x9a,0x73,0x00,0x00,0xf8,0x1e,0xf3,0x2e}};
    std::filesystem::create_directories("preview");
    Session panel([](const State&){return true;});
    panel.tick(0,true,0);
    panel.visible=true;
    for(int i=0;i<=Count+2;++i){
        Bitmap canvas(panelW,panelH,PixelFormat32bppPARGB);
        if(i<Count) panel.page=Page(i);
        if(i==Count) {
            panel.page=Cook;
            panel.tick(0,true,Confirm);
            panel.tick(0,true,0);
            for (int j=0;j<52;++j) panel.tick(10,true,0);
        }
        if(i==Count+1) {
            panel.tick(0,true,Toggle);
            panel.tick(0,true,0);
            panel.tick(0,true,Toggle);
            panel.page=Shift;
            panel.s={2394,6,9,821,1,1,1,1,28,92};
            panel.workerMs=22500;
        }
        if(i==Count+2){
            panel.page=Sell;
            panel.s={7483,13,16,1461,2,2,2,1,44,92};
        }
        {
            Graphics painter(&canvas);
            drawPanel(painter,panel);
            if(painter.GetLastStatus()!=Gdiplus::Ok) return 2;
        }
        std::wstring name=L"preview/view"+std::to_wstring(i)+L".png";
        if(canvas.Save(name.c_str(),&png,nullptr)!=Gdiplus::Ok) return 3;
    }
    GdiplusShutdown(token);
    return 0;
}
