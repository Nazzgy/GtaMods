#include "session.hpp"
#include <iostream>
using namespace lab;
#define CHECK(x) do { if(!(x)) {std::cerr << __LINE__ << " " #x "\n";return 1;} } while(false)

int main() {
    int writes=0; bool disk=true;
    Session panel([&](const State& s) {++writes; return valid(s) && disk;});
    // Keep locked purchases useful for planning the next run.
    CHECK(purchaseHint(panel.s,Upgrade).find(L"$420")!=Text::npos);
    CHECK(purchaseHint(panel.s,Upgrade).find(L"$60")!=Text::npos);
    CHECK(purchaseHint(panel.s,Move).find(L"$540")!=Text::npos);
    CHECK(purchaseHint(panel.s,Hire).find(L"$550")!=Text::npos);
    auto press=[&](unsigned button){panel.tick(0,true,button);panel.tick(0,true,0);};
    panel.tick(0,false,0);
    panel.tick(50,true,Toggle); // held while switching windows
    CHECK(!panel.visible);
    panel.tick(50,true,0); press(Toggle);
    CHECK(panel.visible && !writes);
    press(Prev); CHECK(panel.page==Shift);
    press(Next); CHECK(panel.page==Cook);
    press(Confirm); CHECK(panel.playing());
    for(int i=0;i<80;i++) panel.tick(16,true,Confirm);
    CHECK(panel.step==1 && !writes);
    panel.tick(0,true,0); press(Toggle);
    CHECK(!panel.visible && !panel.playing() && panel.s.kits==2 && !writes);
    press(Toggle); press(Confirm);
    for(int r=0; r<3; ++r){
        for(int i=0;i<300 && std::abs(panel.cursor()-target(0,r))>20;++i) panel.tick(10,true,0);
        press(Confirm);
    }
    CHECK(panel.s.lastQuality==100 && panel.s.stock==2 && panel.s.kits==1 && writes==1);
    press(Next); CHECK(panel.page==Buy);
    disk=false; press(Confirm); CHECK(panel.s.cash==360 && panel.s.kits==1 && panel.error);
    disk=true; press(Confirm); CHECK(panel.s.cash==200 && panel.s.kits==3 && !panel.error);
    panel.s.site=1; panel.s.workers=1; panel.s.autoOn=1;
    panel.tick(0,false,0);
    CHECK(!panel.visible);
    for(int i=0;i<600;++i) panel.tick(100,false,0);
    CHECK(panel.s.kits==3);
    for(int i=0;i<600;++i) panel.tick(100,true,0);
    CHECK(panel.s.kits==2 && panel.s.cash==155 && panel.s.stock==4);
    press(Toggle); press(Prev); press(Confirm);
    CHECK(panel.playing());
    for(int i=0;i<610;++i) panel.tick(100,true,0);
    CHECK(panel.s.kits==2);
    panel.tick(100,false,Confirm);
    CHECK(!panel.visible && !panel.playing() && panel.s.kits==2);
    panel.locked=true;
    panel.tick(0,true,0);
    press(Toggle);press(Confirm);
    CHECK(panel.visible && !panel.playing());
    return 0;
}
