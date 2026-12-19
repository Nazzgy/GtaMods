#include "session.hpp"
#include "storage.hpp"
#include <iostream>
#include <fstream>
#include <windows.h>
using namespace lab;
namespace fs=std::filesystem;
#define CHECK(x) do { if(!(x)) {std::cerr << __LINE__ << " " #x "\n";return 1;} } while(false)

int main(){
    const fs::path dir=fs::temp_directory_path()/(L"Nightshift-run-"+num(int(GetCurrentProcessId()))+L"-"+std::to_wstring(GetTickCount64()));
    CHECK(fs::create_directory(dir));
    struct Cleanup{
        fs::path path;
        ~Cleanup(){std::error_code ec;fs::remove_all(path,ec);}
    } cleanup{dir};
    auto save=[&](const State& data){return writeSave(dir,encode(data));};
    auto load=[&](State& out){return readSave(dir,[&](const std::string& blob){return decode(blob,out);});};
    Session app(save);
    CHECK(load(app.s)==ReadStatus::Fresh);
    app.tick(0,true,0);
    auto press=[&](unsigned b){app.tick(0,true,b);app.tick(0,true,0);};
    auto doItem=[&](Page page) {
        while(app.page!=page) press(Next);
        press(Confirm);
    };
    press(Toggle);
    // All operations use the same keyboard state machine as the DLL.
    for(int batch=0;batch<12 && !app.s.workers;++batch){
        if(!app.s.kits) doItem(Buy);
        doItem(Cook);
        CHECK(app.playing());
        for(int step=0;step<3;++step){
            for(int i=0;i<200 && std::abs(app.cursor()-app.aim())>25;++i)app.tick(10,true,0);
            press(Confirm);
        }
        CHECK(app.s.lastQuality==100 && !app.playing());
        doItem(Sell);
        CHECK(app.s.stock==0 && !app.error);
        if(!app.s.site && allowed(app.s,Move)==Ok)doItem(Move);
        if(allowed(app.s,Hire)==Ok)doItem(Hire);
    }
    CHECK(app.s.workers==1 && app.s.site==1);
    // Retain a manual sales loop to cover any first wage and the next delivery.
    if(!app.s.kits) doItem(Buy);
    if(app.s.cash<wage || app.s.kits==1){
        doItem(Cook); for(int i=0;i<3;++i)press(Confirm);
        doItem(Sell);
        if(!app.s.kits) doItem(Buy);
    }
    CHECK(app.s.kits && app.s.cash>=wage);
    doItem(Shift);
    const auto previous=encode(app.s);
    press(Toggle);
    CHECK(!app.visible);
    for(int i=0;i<600;++i)app.tick(100,true,0);
    CHECK(app.s.stock==2 && !app.error);
    Session reload(save);
    CHECK(load(reload.s)==ReadStatus::Loaded && encode(reload.s)==encode(app.s));
    std::ofstream(dir/L"save.txt",std::ios::trunc)<<"NSL1 damaged";
    CHECK(load(reload.s)==ReadStatus::Recovered && encode(reload.s)==previous);
    CHECK(save(reload.s) && load(reload.s)==ReadStatus::Loaded);
    return 0;
}
