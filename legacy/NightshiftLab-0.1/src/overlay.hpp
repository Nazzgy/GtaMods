#pragma once
#include "panel.hpp"

namespace lab {
class Overlay {
    static constexpr wchar_t name[]=L"Nightshift.Lab.Overlay.01";
    HINSTANCE instance;
    HWND handle=nullptr;
    ATOM atom=0;
    HDC dc=nullptr;
    HBITMAP buffer=nullptr;
    HGDIOBJ original=nullptr;
    void* bits=nullptr;
    int width=0, height=0;

    static LRESULT CALLBACK proc(HWND window,UINT message,WPARAM wp,LPARAM lp) {
        if(message==WM_NCHITTEST) return HTTRANSPARENT;
        if(message==WM_MOUSEACTIVATE) return MA_NOACTIVATE;
        return DefWindowProcW(window,message,wp,lp);
    }
    bool init() {
        if(!atom){
            WNDCLASSW cls{};
            cls.lpfnWndProc=proc;cls.hInstance=instance;cls.lpszClassName=name;
            atom=RegisterClassW(&cls);
            if(!atom) return false;
        }
        // Never create a window at DLL load. VODKA must pick its own swapchain target.
        if(!IsWindow(handle)) {
            handle=CreateWindowExW(WS_EX_LAYERED|WS_EX_NOACTIVATE|WS_EX_TRANSPARENT|WS_EX_TOOLWINDOW|WS_EX_TOPMOST,
                name,L"Nightshift Lab",WS_POPUP,0,0,1,1,nullptr,nullptr,instance,nullptr);
        }
        if(!dc) dc=CreateCompatibleDC(nullptr);
        return handle && dc;
    }
    bool resize(int w,int h) {
        if(buffer && w==width && h==height) return true;
        BITMAPINFO info{};
        info.bmiHeader.biSize=sizeof(BITMAPINFOHEADER);
        info.bmiHeader.biWidth=w; info.bmiHeader.biHeight=-h;
        info.bmiHeader.biPlanes=1; info.bmiHeader.biBitCount=32;
        info.bmiHeader.biCompression=BI_RGB;
        void* data=nullptr;
        HBITMAP surface=CreateDIBSection(dc,&info,DIB_RGB_COLORS,&data,nullptr,0);
        if(!surface) return false;
        HGDIOBJ old=SelectObject(dc,surface);
        if(!old || old==HGDI_ERROR) {DeleteObject(surface);return false;}
        if(!original) original=old;
        if(buffer) DeleteObject(buffer);
        buffer=surface;bits=data;width=w;height=h;
        return true;
    }
public:
    explicit Overlay(HINSTANCE h) : instance(h) {}
    Overlay(const Overlay&)=delete;
    Overlay& operator=(const Overlay&)=delete;
    ~Overlay() {
        if(handle) DestroyWindow(handle);
        if(atom) UnregisterClassW(name,instance);
        if(original) SelectObject(dc,original);
        if(buffer) DeleteObject(buffer);
        if(dc) DeleteDC(dc);
    }
    HWND window() const { return handle; }
    void show(bool on) const {
        if(!handle || !!IsWindowVisible(handle)==on) return;
        if(on) SetWindowPos(handle,HWND_TOPMOST,0,0,0,0,SWP_SHOWWINDOW|SWP_NOACTIVATE|SWP_NOMOVE|SWP_NOSIZE);
        else ShowWindow(handle,SW_HIDE);
    }
    bool paint(RECT client,const Session& session) {
        const int cw=client.right-client.left, ch=client.bottom-client.top;
        const double scale=std::min({cw*.94/panelW, ch*.91/panelH, ch/980., 2.0});
        int w=int(panelW*scale), h=int(panelH*scale);
        if(w<1 || h<1 || !init() || !resize(w,h)) return false;
        {
            Gdiplus::Bitmap bm(w,h,4*w,PixelFormat32bppPARGB,static_cast<BYTE*>(bits));
            if(bm.GetLastStatus()!=Gdiplus::Ok) return false;
            Gdiplus::Graphics g(&bm);
            g.ScaleTransform(float(w)/panelW,float(h)/panelH);
            drawPanel(g,session);
            if(g.GetLastStatus()!=Gdiplus::Ok) return false;
        }
        POINT pos{client.left+(cw-w)/2,client.top+(ch-h)/2}, src{};
        SIZE size{w,h};
        BLENDFUNCTION blend{AC_SRC_OVER,0,255,0};
        return UpdateLayeredWindow(handle,nullptr,&pos,&size,dc,&src,0,&blend,ULW_ALPHA)!=FALSE;
    }
};
}
