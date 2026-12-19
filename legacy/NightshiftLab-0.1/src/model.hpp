#pragma once
#include <algorithm>
#include <cstdint>
#include <sstream>
#include <string>

namespace lab {
struct State {
    int cash=360, kits=2, stock=0, totalQuality=0;
    int site=0, level=0, workers=0, autoOn=0, batches=0, lastQuality=0;
};

enum Page { Cook, Buy, Sell, Upgrade, Move, Hire, Shift, Count };
enum Issue { Ok, NoKits, NoRoom, Full, Empty, Maxed, Small, Broke, Reserve, Alone, Capped };
constexpr int wage=45, kitPrice=80;
inline int capacity(const State& s) { return 8 + s.site*8; }
inline int maxKits(const State& s) { return 4 << s.site; }
inline int units(const State& s) { return 2+s.level; }
inline int quality(const State& s) { return s.stock ? s.totalQuality/s.stock : 0; }
inline int value(const State& s) {
    return (40*s.stock+s.totalQuality)*(quality(s)>=85 ? 115 : 100)/100;
}
inline int movePrice(const State& s) { return s.site==0?900:3200; }
inline int equipPrice(const State& s) { return s.level==0?420:1350; }
inline int hirePrice(const State& s) { return s.workers==0?550:900; }
inline int period(const State& s) { return s.workers==2 ? 30000 : 60000; }
inline int order(const State& s) { return std::min({2, maxKits(s)-s.kits, s.cash/kitPrice}); }
inline bool valid(const State& s) {
    return s.site>=0 && s.site<=2 && s.level>=0 && s.level<=2 && s.level<=s.site+1
        && s.workers>=0 && s.workers<=s.site && (s.autoOn==0 || (s.autoOn==1 && s.workers))
        && s.cash>=0 && s.cash<=1000000000 && s.kits>=0 && s.kits<=maxKits(s)
        && s.stock>=0 && s.stock<=capacity(s)
        && s.totalQuality>=s.stock*40 && s.totalQuality<=s.stock*100
        && s.batches>=0 && s.batches<=100000000 && (s.lastQuality==0 || s.lastQuality>=40)
        && s.lastQuality<=100 && (s.kits || s.stock || s.cash>=kitPrice);
}
inline Issue allowed(const State& s,Page page) {
    int cost=0;
    switch(page) {
    case Cook:
        if(!s.kits) return NoKits;
        if(s.stock+units(s)>capacity(s)) return NoRoom;
        return s.batches>=100000000 ? Capped : Ok;
    case Sell: return !s.stock? Empty : (s.cash+value(s)>1000000000 ? Capped : Ok);
    case Buy: return s.kits==maxKits(s)?Full:(order(s)?Ok:Broke);
    case Upgrade:
        if(s.level==2) return Maxed;
        if(s.level>s.site) return Small;
        cost=equipPrice(s); break;
    case Move: if(s.site==2) return Maxed;
        cost=movePrice(s); break;
    case Hire: if(s.workers==2) return Maxed;
        if(s.workers==s.site) return Small;
        cost=hirePrice(s); break;
    case Shift: return s.workers ? Ok : Alone;
    default: return Capped;
    }
    if(s.cash<cost) return Broke;
    return !s.kits && !s.stock && s.cash-cost<kitPrice ? Reserve : Ok;
}
inline bool make(State& s,int q) {
    if(q<40 || q>100 || allowed(s,Cook)!=Ok) return false;
    s.kits--; s.stock+=units(s); s.totalQuality+=q*units(s);
    s.lastQuality=q; s.batches++;
    return true;
}
inline bool workerReady(const State& s) {
    return s.autoOn && s.workers>0 && s.cash>=wage && allowed(s,Cook)==Ok;
}
inline bool work(State& s) {
    if(!workerReady(s) || !make(s,64+s.level*7)) return false;
    s.cash-=wage;
    return true;
}
inline bool action(State& s, Page page) {
    if(allowed(s,page)!=Ok) return false;
    switch(page){
    case Buy: {int n=order(s); s.cash-=n*kitPrice; s.kits+=n; break;}
    case Sell: s.cash+=value(s); s.stock=s.totalQuality=0; break;
    case Hire: s.cash-=hirePrice(s); ++s.workers; break;
    case Upgrade: s.cash-=equipPrice(s); ++s.level; break;
    case Move: s.cash-=movePrice(s); ++s.site; break;
    case Shift: s.autoOn=!s.autoOn; break;
    default: return false;
    }
    return true;
}

// The UI and the scoring rules use the same normalized positions (0..1000).
inline int target(int batches, int step) {
    constexpr int base[]{650,300,740};
    return base[step]+(int((batches*31LL+step*17)%7)-3)*30;
}
inline int marker(int ms, int step) {
    int span=1300-step*180;
    return 1000-std::abs(ms%(2*span)-span)*1000/span;
}
inline int score(int pos,int aim) {
    return std::max(40,100-std::max(0,std::abs(pos-aim)-80)/3);
}
inline unsigned checksum(const std::string& str) {
    unsigned h=2166136261u;
    for(unsigned char c : str) h=(h^c)*16777619u;
    return h;
}
inline std::string encode(const State& s) {
    std::ostringstream stream;
    stream<<"NSL1 "<<s.cash<<' '<<s.kits<<' '<<s.stock<<' '<<s.totalQuality<<' '<<s.site<<' '
          <<s.level<<' '<<s.workers<<' '<<s.autoOn<<' '<<s.batches<<' '<<s.lastQuality;
    auto body=stream.str();
    return body+" "+std::to_string(checksum(body))+"\n";
}
inline bool decode(const std::string& text, State& out) {
    State test;
    std::string version;
    std::istringstream in(text);
    if(!(in>>version>>test.cash>>test.kits>>test.stock>>test.totalQuality>>test.site
         >>test.level>>test.workers>>test.autoOn>>test.batches>>test.lastQuality)
       || version!="NSL1" || !valid(test) || encode(test)!=text) return false;
    out=test; return true;
}
}
