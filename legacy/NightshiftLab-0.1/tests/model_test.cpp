#include "model.hpp"
#include <iostream>
using namespace lab;
#define CHECK(x) do { if(!(x)) {std::cerr << __LINE__ << " " #x "\n";return 1;} } while(false)

int main(){
    State s;
    CHECK(s.cash==360 && s.kits==2 && !s.stock && capacity(s)==8 && maxKits(s)==4);
    CHECK(allowed(s,Hire)!=Ok && allowed(s,Sell)!=Ok && allowed(s,Shift)!=Ok);
    CHECK(allowed(s,Move)!=Ok && allowed(s,Upgrade)!=Ok);
    CHECK(action(s,Buy) && s.cash==200 && s.kits==4);
    CHECK(!action(s,Buy) && s.cash==200);
    CHECK(make(s,100) && s.stock==2 && s.kits==3 && quality(s)==100);
    CHECK(value(s)==322);
    CHECK(make(s,40) && quality(s)==70 && value(s)==440);
    CHECK(make(s,40) && make(s,40) && !make(s,40));
    CHECK(s.kits==0 && s.stock==8 && action(s,Sell) && !s.stock && !s.totalQuality);
    CHECK(allowed(s,Cook)!=Ok && action(s,Buy));
    s.cash=10000;
    CHECK(action(s,Upgrade) && !action(s,Upgrade) && units(s)==3);
    CHECK(allowed(s,Hire)!=Ok && action(s,Move) && s.kits==2 && s.site==1);
    CHECK(action(s,Hire) && !action(s,Hire) && s.workers==1 && !s.autoOn);
    CHECK(action(s,Shift) && s.autoOn);
    int before=s.cash;
    CHECK(workerReady(s) && work(s) && s.cash==before-wage && s.kits==1 && s.stock==3);
    CHECK(work(s) && !work(s) && s.cash==before-2*wage);
    CHECK(action(s,Shift) && !s.autoOn && action(s,Buy) && !work(s));
    CHECK(action(s,Move) && !action(s,Move) && s.site==2);
    CHECK(action(s,Hire) && !action(s,Hire) && s.workers==2);
    CHECK(action(s,Upgrade) && !action(s,Upgrade) && units(s)==4);
    CHECK(action(s,Shift) && period(s)==30000);
    s.cash=0;
    CHECK(!work(s) && make(s,100));
    s.cash=1000; s.stock=capacity(s); s.totalQuality=60*s.stock;
    CHECK(!work(s) && !make(s,100));
    State t;
    std::string snap=encode(s);
    CHECK(decode(snap,t) && encode(t)==snap);
    CHECK(!decode(snap+"x",t) && encode(t)==snap);
    snap[2]='X';
    CHECK(!decode(snap,t) && !decode("",t));
    State bad=s; bad.workers=4;
    CHECK(!decode(encode(bad),t) && encode(t)==encode(s));
    State start;
    start.kits=0; start.cash=movePrice(start);
    CHECK(!action(start,Move) && start.site==0);
    start.cash=80;
    CHECK(action(start,Buy) && start.cash==0 && start.kits==1);
    CHECK(make(start,40) && action(start,Sell) && start.cash>=160);
    for(int round=0;round<3;++round) {
        int at=target(0,round);
        CHECK(at>=150 && at<=850 && score(at,at)==100 && score(0,850)==40);
        CHECK(marker(0,round)==0 && marker(1200,round)>=0 && marker(98000,round)<=1000);
    }
    // A real early-game run with worst possible timing still reaches the final site.
    State run;
    for(int i=0;i<180 && (run.site<2 || run.workers<2 || run.level<2);++i){
        if(action(run,Upgrade) || action(run,Move) || action(run,Hire)) continue;
        if(!run.kits) CHECK(action(run,Buy));
        CHECK(make(run,40) && action(run,Sell));
        CHECK(valid(run));
    }
    CHECK(run.site==2 && run.workers==2 && run.level==2);
    return 0;
}
