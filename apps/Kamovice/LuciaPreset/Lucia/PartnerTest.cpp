// Offline fixture. No ViceHook or game APIs loaded. Based on partner_test.cpp.
#include <cstdint>
#include <vector>
#include <map>
#include <cassert>
#include <iostream>
#include <sstream>
struct Entity {
    int id;
    bool valid()const{return id>0;}
    bool operator==(const Entity& e)const{return id==e.id;}
};
using Ped=Entity;
static int driver=1, live=0, writes=0, playerKind=1;
static bool dead=false, stale=false, blocked=false;
namespace game {
    bool exists(const Entity& p){return p.valid();}
    Ped me(){return {driver};}
}
namespace ENTITY{bool IS_ENTITY_DEAD(const Ped& p){return p.id==2&&dead;}}
namespace PERSCHAR {
    Entity VI_GET_PERSISTENT_CHARACTER(uint32_t h){return {h==0x072B3FF4u?17:18};}
    Entity _GET_PERSCHAR_PED_INDEX(Entity e){return {e.id==17?playerKind:live};}
    uint32_t VI_GET_PERSCHAR_CHARACTER_HASH(Entity e){return e.id==17?0x072B3FF4u:stale?0:0xD058819Fu;}
}
namespace lucia {
namespace metaped {uintptr_t pedObject(Ped p){assert(p.id==2);return 123;}}
uintptr_t storeOf(uintptr_t p){assert(p==123);return 456;}
struct Dof{uint32_t id;float value;bool has;};
std::map<uint32_t,float> mockValues;
void dofsOf(uintptr_t p, std::vector<Dof>& out){assert(p==456);for(auto d:mockValues)out.push_back({d.first,d.second,true});}
bool guardedSet(uintptr_t p, uint32_t id,float x){assert(p==456);if(blocked)return false;mockValues.at(id)=x;++writes;return true;}
}
#include "Partner.h"
int main(int argc,char** argv){
    using namespace lucia;
    Shape sh;
    std::istringstream bad("lucia.body.breast_size=nan\nlucia.base.377B0101=0\n");
    assert(!parsePreset(bad,sh));
    std::istringstream other("jason.body.butt_size=35\njason.base.5A502AE2=0\n");
    assert(!parsePreset(other,sh));
    std::istringstream mixed("jason.body.butt_size=55\r\nlucia.body.butt_size=30\r\nlucia.base.5A502AE2=0\r\n");
    assert(parsePreset(mixed,sh));
    mockValues=sh.base;live=2;
    assert(fitPartner(sh)==1&&std::abs(mockValues.at(0x5A502AE2u)-.3f)<.0001);
    std::cout<<"Preset parsing OK\n";
    if(argc==1)return 0;
    std::ifstream preset(argv[1]);
    assert(preset&&parsePreset(preset,sh));
    mockValues=sh.base;writes=0;live=0;
    assert(fitPartner(sh)==0);
    live=1;assert(fitPartner(sh)==0);
    live=2;dead=true;assert(fitPartner(sh)==0);
    dead=false;driver=2;assert(fitPartner(sh)==0);
    driver=3;assert(fitPartner(sh)==0);
    driver=1;stale=true;assert(fitPartner(sh)==0);
    stale=false;assert(writes==0);
    assert(fitPartner(sh)==9&&writes==9);
    assert(std::abs(mockValues.at(0x377B0101)-1.f)<.0001);
    assert(std::abs(mockValues.at(0x5A502AE2)-.3f)<.0001);
    assert(fitPartner(sh)==0&&writes==9);
    mockValues.at(0x377B0101)=0;
    assert(fitPartner(sh)==1&&writes==10);
    blocked=true;mockValues.at(0x377B0101)=0;
    assert(fitPartner(sh)==-1&&writes==10);
    std::cout<<"PASS Jason + living Lucia only, 9 real preset controls, idempotent and reapply, refused writes\n";
}
