// Derived from ACDevkit Kerosene 0.14.2-alpha (MIT, see LICENSE.Kerosene).
// Only body proportions. No pose hooks, component rebuild, size edits or inventory access.
#pragma once
#include <algorithm>
#include <charconv>
#include <cmath>
#include <cstdint>
#include <fstream>
#include <filesystem>
#include <map>
#include <string>
#include <vector>
namespace lucia {
constexpr uint32_t kJasonHash = 0x072B3FF4u, kLuciaHash = 0xD058819Fu;
enum Group { G_CHEST, G_BELLY, G_HIPS, G_LEGS, G_ARMS, G_BACK, G_COUNT };
struct Control { const char* key; const char* label; int group; uint32_t more, less; int kind; };
const Control kControls[] = {
    {"chest_fat", "Chest Fat", G_CHEST, 0xFBC18785u, 0x47164EB7u, 1},
    {"chest_muscle", "Chest Muscle", G_CHEST, 0xF8CA1901u, 0, 2},
    {"breast_size", "Breast Size", G_CHEST, 0x377B0101u, 0x48F90678u, 0},
    {"breast_height", "Breast Height", G_CHEST, 0xF9BC636Eu, 0x12B6DD5Fu, 0},
    {"breast_spacing", "Breast Spacing", G_CHEST, 0xB3E7142Fu, 0x36C800C8u, 0},
    {"breast_round", "Breast Roundness", G_CHEST, 0x8A7D0C78u, 0xB2EFCB7Fu, 0},
    {"cleavage", "Cleavage", G_CHEST, 0xF9DC7B4Cu, 0xC7717EDFu, 0},
    {"chest_height", "Chest Height", G_CHEST, 0xA064C82Bu, 0x9B89A2B0u, 0},
    {"belly_fat", "Belly Fat", G_BELLY, 0xEFC858C0u, 0x74A5940Eu, 1},
    {"belly_muscle", "Belly Muscle", G_BELLY, 0x860A629Au, 0, 2},
    {"belly_round", "Belly Roundness", G_BELLY, 0xA1AEDE2Au, 0, 0},
    {"love_handles", "Love Handles", G_BELLY, 0xB0C81E7Fu, 0x9FFEC641u, 1},
    {"love_handles_muscle", "Love Handles Muscle", G_BELLY, 0x3F088CD7u, 0, 2},
    {"hip_fat", "Hip Fat", G_HIPS, 0x0978BF99u, 0x596B89F1u, 1},
    {"hip_muscle", "Hip Muscle", G_HIPS, 0xFC1AAED3u, 0, 2},
    {"hip_width", "Hip Width", G_HIPS, 0x6C83D62Bu, 0, 0},
    {"hip_height", "Hip Height", G_HIPS, 0xA64A2B22u, 0xEE16A69Cu, 0},
    {"butt_fat", "Butt Fat", G_HIPS, 0xB65F7951u, 0x1D70BFC2u, 1},
    {"butt_muscle", "Butt Muscle", G_HIPS, 0x2267FEEBu, 0, 2},
    {"butt_size", "Butt Size", G_HIPS, 0x5A502AE2u, 0, 0},
    {"thigh_fat", "Thigh Fat", G_LEGS, 0x525A6395u, 0x7636CA63u, 1},
    {"thigh_muscle", "Thigh Muscle", G_LEGS, 0x9E37DC2Eu, 0, 2},
    {"calf_fat", "Calf Fat", G_LEGS, 0x4C92B04Au, 0xB3925C52u, 1},
    {"calf_muscle", "Calf Muscle", G_LEGS, 0x798AA11Fu, 0, 2},
    {"shoulder_fat", "Shoulder Fat", G_ARMS, 0x6D8264CAu, 0xFB039566u, 1},
    {"shoulder_muscle", "Shoulder Muscle", G_ARMS, 0xAB82DA7Bu, 0, 2},
    {"upper_arm_fat", "Upper Arm Fat", G_ARMS, 0xC8A41369u, 0x5A7029E5u, 1},
    {"upper_arm_muscle", "Upper Arm Muscle", G_ARMS, 0x37657A6Bu, 0, 2},
    {"biceps", "Biceps", G_ARMS, 0xC0FD5915u, 0, 2},
    {"triceps", "Triceps", G_ARMS, 0xA981E727u, 0, 2},
    {"forearm_fat", "Forearm Fat", G_ARMS, 0x7E5F130Bu, 0x49C5AC98u, 1},
    {"forearm_muscle", "Forearm Muscle", G_ARMS, 0x33C4E1EAu, 0, 2},
    {"back_fat", "Back Fat", G_BACK, 0x722B3991u, 0xE79422CFu, 1},
    {"back_muscle", "Back Muscle", G_BACK, 0x083E8443u, 0, 2},
    {"neck_fat", "Neck Fat", G_BACK, 0x334633C1u, 0xEFC4DBFFu, 1},
    {"neck_muscle", "Neck Muscle", G_BACK, 0x97D111CFu, 0, 2},
};
constexpr int NC = int(sizeof kControls / sizeof kControls[0]);
constexpr float kCtlMin = -0.5f, kCtlMax = 1.5f;    // a control's value is kept inside this

struct Shape {
    float body[NC]{};
    std::map<uint32_t,float> base;
};
bool anyBody(const Shape& s) { for (float v : s.body) if (v != 0) return true; return false; }
void wanted(const Shape& sh, const std::vector<std::pair<uint32_t, bool>>& present, std::map<uint32_t, float>& out) {
    out.clear();
    auto has = [&](uint32_t id) {
        for (auto& p : present) if (p.first == id) return true;
        return false;
    };
    auto baseOf = [&](uint32_t id) { auto it = sh.base.find(id); return it != sh.base.end() ? it->second : 0.f; };
    for (int i = 0; i < NC; ++i) {
        const Control& c = kControls[i];
        if (!has(c.more) || sh.body[i] == 0) continue;
        const float s = sh.body[i] / 100.f;
        const bool pair = c.less && has(c.less);
        out[c.more] = std::min(kCtlMax, std::max(kCtlMin, baseOf(c.more) + (pair ? std::max(s, 0.f) : s)));
        if (pair) out[c.less] = std::min(kCtlMax, std::max(kCtlMin, baseOf(c.less) + std::max(-s, 0.f)));
    }
}

// Only accept fields Kerosene serializes for Lucia. Never use another ped's current
// shape as a baseline, so a reload cannot accumulate previous slider changes.
bool parsePreset(std::istream& in, Shape& sh) {
    Shape fresh;
    std::string line;
    while (std::getline(in, line)) {
        if (line.size() > 1024) return false;
        if (line.compare(0,3,"\xEF\xBB\xBF")==0) line.erase(0,3);
        if (!line.empty() && line.back()=='\r') line.pop_back();
        const bool slider = line.compare(0,11,"lucia.body.")==0;
        if (!slider && line.compare(0,11,"lucia.base.")!=0) continue;
        const auto eq=line.find('=');
        if (eq==std::string::npos || eq<=11) return false;
        auto name=line.substr(11,eq-11);
        const char* end=line.data()+line.size();
        float value=0;
        auto number=std::from_chars(line.data()+eq+1,end,value);
        if (number.ec!=std::errc{} || number.ptr!=end || !std::isfinite(value)) return false;
        if (slider) {
            for (int i=0;i<NC;++i) if(name==kControls[i].key)
                fresh.body[i]=std::clamp(value,-100.f,150.f);
        } else {
            uint32_t id=0;
            auto hash=std::from_chars(name.data(),name.data()+name.size(),id,16);
            if(!id || hash.ec!=std::errc{} || hash.ptr!=name.data()+name.size() || fresh.base.size()>=4096) return false;
            fresh.base[id]=std::clamp(value,kCtlMin,kCtlMax);
        }
    }
    if (!in.eof() || in.bad() || !anyBody(fresh) || fresh.base.empty()) return false;
    sh=std::move(fresh);
    return true;
}
bool isJason(const Ped& player) {
    if(!game::exists(player) || ENTITY::IS_ENTITY_DEAD(player)) return false;
    const auto record=PERSCHAR::VI_GET_PERSISTENT_CHARACTER(kJasonHash);
    return record.valid() && uint32_t(PERSCHAR::VI_GET_PERSCHAR_CHARACTER_HASH(record))==kJasonHash
        && PERSCHAR::_GET_PERSCHAR_PED_INDEX(record)==player;
}
int fitPartner(const Shape& sh) {
    int changed=0;
    if (!anyBody(sh) || sh.base.empty()) return 0;
    if (!isJason(game::me())) return 0;
    const Entity record = PERSCHAR::VI_GET_PERSISTENT_CHARACTER(kLuciaHash);
    if (!record.valid()) return 0;
    const Ped partner = PERSCHAR::_GET_PERSCHAR_PED_INDEX(record);
    if (!game::exists(partner) || partner == game::me() || ENTITY::IS_ENTITY_DEAD(partner)) return 0;
    if (uint32_t(PERSCHAR::VI_GET_PERSCHAR_CHARACTER_HASH(record)) != kLuciaHash) return 0;
    const uintptr_t ped = metaped::pedObject(partner);
    if (!ped) return 0;
    const uintptr_t store = storeOf(ped);
    if (!store) return 0;
    std::vector<Dof> values;
    dofsOf(store, values);
    std::vector<std::pair<uint32_t, bool>> present;
    for (const auto& d : values)
        if (sh.base.count(d.id)) present.emplace_back(d.id, d.has);
    std::map<uint32_t, float> desired;
    wanted(sh, present, desired);
    for (const auto& d : values) {
        const auto w = desired.find(d.id);
        if (w == desired.end() || (d.has && std::fabs(d.value - w->second) <= 1e-4f)) continue;
        if (!guardedSet(store, d.id, w->second)) return -1;
        ++changed;
    }
    return changed;
}
} // namespace lucia
