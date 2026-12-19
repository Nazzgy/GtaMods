#pragma once
#include "model.hpp"
#include <functional>
#include <utility>

namespace lab {
using Text=std::wstring;
inline Text num(int n) {return std::to_wstring(n);}
inline Text price(int n) {
    auto t=num(n);
    for(int pos=int(t.size())-3;pos>0;pos-=3) t.insert(pos, L" ");
    return L"$"+t;
}
enum Button : unsigned { Prev=1, Next=2, Confirm=4, Toggle=8 };
inline Text purchaseHint(const State& s,Page page) {
    const Issue why=allowed(s,page);
    if(why!=Broke && why!=Small && why!=Reserve) return {};
    const int cost=page==Move ? movePrice(s) : page==Upgrade ? equipPrice(s)
                   : page==Hire ? hirePrice(s) : kitPrice;
    const Text prefix=L"Cena "+price(cost)+L"   /   ";
    if(why==Small) return prefix+L"Potřebuješ větší prostory.";
    if(why==Reserve) return prefix+L"Nech si $80 na další sadu.";
    return prefix+L"Chybí "+price(cost-s.cash)+L".";
}

struct Session {
    explicit Session(std::function<bool(const State&)> save) : persist(std::move(save)) {}
    State s;
    Page page=Cook;
    bool visible=false, locked=false, error=false;
    int step=-1, points=0, elapsed=0, workerMs=0;
    Text message;
    bool playing() const {return step>=0;}
    int cursor() const {return playing()? marker(elapsed,step):0;}
    int aim() const {return playing()?target(s.batches,step):0;}
    bool tick(int ms, bool active, unsigned buttons) {
        const unsigned pressed=buttons & ~held;
        // Outside the game no keys are sampled. Require release on re-entry.
        held=active ? buttons : allKeys;
        if(!active) {
            bool redraw=visible;
            visible=false; step=-1;
            return redraw;
        }
        ms=std::clamp(ms,0,200);
        bool dirty=false;
        if (pressed&Toggle) {
            visible=!visible; step=-1;
            dirty=true;
        } else if(visible && !locked) {
            if(playing()) {
                elapsed=(elapsed+ms)%((1300-step*180)*2);
                if(pressed&Confirm) {
                    points+=score(cursor(),aim()); elapsed=0;
                    if(++step==3) {
                        step=-1;
                        State next=s;
                        int q=points/3;
                        if(make(next,q)) commit(next,L"Várka #"+num(next.batches)+L" hotová.  +"+num(units(s))+L" Neon  /  jakost "+num(q)+L" %");
                    }
                }
                dirty=true;
            } else if(pressed&(Prev|Next)) {
                page=Page((int(page)+((pressed&Next)?1:Count-1))%Count);
                dirty=true;
            } else if(pressed&Confirm) {
                if(allowed(s,page)==Ok) execute();
                dirty=true;
            }
        }
        if(!playing() && !locked && !error && workerReady(s)) {
            int before=workerMs/1000;
            workerMs+=ms;
            if(workerMs>=period(s)) {
                State next=s;
                if(work(next)) commit(next,L"Směna dokončila várku #"+num(next.batches)+L".  +"+num(units(s))+L" Neon  /  mzda "+price(wage));
                workerMs=0;
                dirty=true;
            }
            if(before!=workerMs/1000) dirty=true;
        }
        return dirty;
    }
private:
    std::function<bool(const State&)> persist;
    static constexpr unsigned allKeys=Prev|Next|Confirm|Toggle;
    unsigned held=allKeys;
    void commit(const State& next,const Text& feedback) {
        if(!valid(next) || !persist(next)) {
            error=true;
            message=L"Nelze uložit. Akce se neprovedla. Zkontroluj zápis do složky modu.";
            return;
        }
        s=next; error=false; message=feedback;
    }
    void execute() {
        if(page==Cook) {step=0;elapsed=points=0;if(!error)message.clear();return;}
        State next=s;
        if(!action(next,page)) return;
        Text result;
        switch(page) {
        case Buy: result=L"Dodávka dorazila.  +"+num(next.kits-s.kits)+(next.kits-s.kits==1?L" sada":L" sady")+L"  /  výdaj "+price(s.cash-next.cash);break;
        case Sell: result=L"Prodáno. Na účet přibylo "+price(value(s))+L".";break;
        case Upgrade: result=L"Nové vybavení je na místě. Várka teď dá "+num(units(next))+L" ks.";break;
        case Move: result=L"Přestěhováno. Vybavení i zásoby jsou na novém místě.";break;
        case Hire: result=s.autoOn?L"Posila nastoupila do směny.":L"Posila je tady. Výrobu spustíš v položce Směna.";break;
        case Shift: result=next.autoOn?L"Směna běží i se zavřeným panelem.":L"Směna je pozastavená.";break;
        default: break;
        }
        commit(next,result);
    }
};
}
