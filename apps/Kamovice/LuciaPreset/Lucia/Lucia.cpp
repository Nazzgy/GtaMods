// Derived from Kerosene src/bodyshape.cpp, src/game.cpp, src/metaped.cpp.
// The SDK entry point registers only a normal ViceHook script fiber.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include "natives.h"
#include <cstdint>
#include <cstring>
#include <cmath>
#include <vector>
namespace game {
Ped me() {return PLAYER::PLAYER_PED_ID();}
bool exists(const Entity& p){return p.valid()&&ENTITY::DOES_ENTITY_EXIST(p);}
}
namespace lucia {
constexpr uint32_t kImageSize = 0x0B06D000u;
constexpr uint32_t kEntityFromId = 0x04D9FA40, kSetParam = 0x04F95310;
constexpr uint32_t kType3 = 0x0ABC3B18, kType1 = 0x099A9FE8, kType2 = 0x0A95DF30;
constexpr uint32_t kBodyDof = 0x2DEEFADD;
constexpr size_t kEcsOff = 0x9C;
struct Sig { uint32_t rva; uint8_t n; uint8_t b[24]; };
const Sig kCoreSigs[] = {
    {kEntityFromId, 16, {0x48, 0x83, 0xEC, 0x28, 0xE8, 0x17, 0x00, 0x00, 0x00, 0x48, 0x85, 0xC0, 0x74, 0x09, 0x48, 0x8B}},
    {kSetParam, 16, {0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53, 0x48, 0x83, 0xEC, 0x58}},
};
constexpr uint64_t kResolveRva = 0x0526E340;
const uint8_t kResolveSig[] = {0x56, 0x48, 0x83, 0xEC, 0x20, 0xE8};
using ResolveFn = uint64_t(__fastcall*)(const void*);
uintptr_t g_base = 0;

bool peek(uintptr_t a, void* out, size_t n) {
    __try {
        memcpy(out, reinterpret_cast<const void*>(a), n);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}
template <class T> bool rd(uintptr_t a, T& v) { return a > 0x10000 && peek(a, &v, sizeof(T)); }
bool sigOk(const Sig& s) {
    uint8_t now[24] = {};
    return g_base && peek(g_base + s.rva, now, s.n) && memcmp(now, s.b, s.n) == 0;
}

constexpr uint32_t requiredBuild = 1794606036u;
bool supported() {
    if (getGameVersion()!=requiredBuild) return false;
    g_base=reinterpret_cast<uintptr_t>(getGameBase());
    uint32_t pe=0,stamp=0,size=0;
    if(!g_base || !rd(g_base+0x3C,pe) || pe<0x40 || pe>0x1000 ||
       !rd(g_base+pe+8,stamp) || stamp!=requiredBuild ||
       !rd(g_base+pe+0x18+0x38,size) || size!=kImageSize) return false;
    for(const auto& sig:kCoreSigs) if(!sigOk(sig)) return false;
    uint8_t actual[sizeof kResolveSig]{};
    return peek(g_base+kResolveRva,actual,sizeof actual) && std::memcmp(actual,kResolveSig,sizeof actual)==0;
}
// Read and written only by this script on the script thread.
bool g_coreFault=false;
uintptr_t guardedEntity(uint32_t id) {
    __try {
        return reinterpret_cast<uintptr_t (*)(uint32_t)>(g_base + kEntityFromId)(id);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        g_coreFault = true;
        return 0;
    }
}
bool guardedSet(uintptr_t store, uint32_t id, float v) {
    __try {
        reinterpret_cast<void (*)(uintptr_t, uint32_t, float)>(g_base + kSetParam)(store, id, v);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        g_coreFault = true;
        return false;
    }
}
// A component of an object by its type: six candidate slots at +0x18 + type * 6, 0x1E meaning none; the slot's
// pointer is at +0xA0 + slot * 8.
uintptr_t component(uintptr_t obj, size_t type) {
    for (int k = 0; k < 6; ++k) {
        uint8_t s = 0;
        if (!rd(obj + 0x18 + type * 6 + k, s)) return 0;
        if (s != 0x1E) {
            uintptr_t v = 0;
            return rd(obj + 0xA0 + size_t(s) * 8, v) ? v : 0;
        }
    }
    return 0;
}
uintptr_t storeOf(uintptr_t ped) {
    uint32_t ecs = 0;
    if (!ped || !rd(ped + kEcsOff, ecs) || !ecs) return 0;
    const uintptr_t ent = guardedEntity(ecs);
    uint8_t t3 = 0, t1 = 0, t2 = 0;
    if (!ent || !rd(g_base + kType3, t3) || !rd(g_base + kType1, t1) || !rd(g_base + kType2, t2)) return 0;
    const uintptr_t x = component(ent, t3);
    uintptr_t obj = 0, c = 0, s = 0;
    if (!x || !rd(x + 8, obj) || !obj) return 0;
    const uintptr_t a = component(obj, t1);
    uint8_t i = 0xFF;
    if (!a || !rd(a + 0x18, c) || !c || !rd(c + 0xC0 + t2, i) || i == 0xFF || !rd(c + 0x10 + size_t(i) * 8, s)) return 0;
    return s;
}
struct Dof { uint32_t id; float value; bool has; };
void dofsOf(uintptr_t s, std::vector<Dof>& out) {
    out.clear();
    uintptr_t list = 0, frame = 0;
    uint32_t n = 0;
    if (!s || !rd(s + 0x20, list) || !rd(s + 0x50, n) || n == 0 || n > 50000) return;
    rd(s + 0x68, frame);
    for (uint32_t k = 0; k < n; ++k) {
        uint32_t id = 0, ty = 0;
        uint16_t slot = 0;
        if (!rd(list + k * 12, id) || !rd(list + k * 12 + 4, ty) || !rd(list + k * 12 + 0xA, slot)) break;
        if (ty != kBodyDof) continue;
        Dof d{id, 0.f, false};
        if (frame) d.has = rd(frame + size_t(slot) * 4, d.value) && std::isfinite(d.value);
        out.push_back(d);
    }
}

namespace metaped {
uint64_t guardedResolve(uint64_t a, uint64_t b) {
    alignas(16) uint64_t ref[2] = {a, b};
    __try {
        return reinterpret_cast<ResolveFn>(g_base + kResolveRva)(ref);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        g_coreFault = true;
        return 0;
    }
}
uint64_t pedObject(const Ped& p) {
    if (g_coreFault || !game::exists(p)) return 0;
    return guardedResolve(p.a, p.b);
}
}
}

#include "Partner.h"
namespace lucia {
HMODULE module = nullptr;
void run(){
    WAIT(1000);
    if(!supported()){logLine("[Lucia] Unsupported build or altered body routines. Disabled.");return;}
    wchar_t file[32768]{};
    const DWORD n=GetModuleFileNameW(module,file,32768);
    if(!n || n>=32768){logLine("[Lucia] No module directory. Disabled.");return;}
    const auto preset=std::filesystem::path(file).parent_path()/L"Kerosene"/L"bodyshape.ini";
    std::filesystem::file_time_type stamp{};
    Shape sh;
    bool valid=false, announced=false,missing=false;
    logLine("[Lucia] Ready for Jason and Lucia, build 1.0.2.1.");
    while(!g_coreFault){
        WAIT(2000);
        if(STREAMING::IS_PLAYER_SWITCH_IN_PROGRESS() || !PLAYER::IS_PLAYER_PLAYING(PLAYER::GET_PLAYER_INDEX())) continue;
        if(!isJason(game::me())) {announced=false;continue;}
        std::error_code ec;
        auto latest=std::filesystem::last_write_time(preset,ec);
        if(ec || !valid || latest!=stamp){
            valid=false;
            if(!ec) {
                std::ifstream in(preset);
                if(in && parsePreset(in,sh)){
                    stamp=latest;valid=true;missing=false;announced=false;
                    logLine("[Lucia] Body preset loaded.");
                }
            }
            if(!valid&&!missing){logLine("[Lucia] Waiting for a saved Lucia body preset in Kerosene/bodyshape.ini.");missing=true;}
        }
        if(!valid)continue;
        int changed=fitPartner(sh);
        if(changed>0 && !announced){logLine("[Lucia] Partner body preset applied.");announced=true;}
    }
    logLine("[Lucia] Body call failed. Disabled until restart.");
}
void script(){
    try {run();} catch(...) {logLine("[Lucia] Unable to load the partner preset. Disabled.");}
    for(;;)WAIT(60000);
}
}
BOOL APIENTRY DllMain(HMODULE instance,DWORD reason,LPVOID) {
    if(reason==DLL_PROCESS_ATTACH){lucia::module=instance;scriptRegister(instance,lucia::script);}
    if(reason==DLL_PROCESS_DETACH)scriptUnregister(instance);
    return TRUE;
}
