#pragma once
// Typed, single-unit Stash Bag inventory request for VISE 1.0.2.1.
// API layout and fixed compatibility checks adapted from Kerosene wallet::addItemAt
// by ACDevkit and contributors, including Maxello1. MIT, see KEROSENE-LICENSE.txt.
// https://github.com/ACDevkit/Kerosene/blob/3b33474023b797f431e094f29b78ae6e6cb7239c/src/wallet.cpp
#include "pocket.hpp"

namespace ns::pocket_detail {
struct AddRequestFields {
    uint32_t reason = 0xE4DF46D5u;  // joaat("default")
    uint32_t reserved[6] = {};
    uint32_t item = 0;
    int32_t quantity = 0;
    uint32_t parent[4] = {};
    uint32_t slot = 0;
    uint32_t flags = 0;
    uint32_t options = 0;
    uintptr_t additionalData = 0;  // at 0x40: options ends at 0x40, already 8-aligned (no padding before it)
};
static_assert(offsetof(AddRequestFields, quantity) == 0x20 && offsetof(AddRequestFields, parent) == 0x24 &&
              offsetof(AddRequestFields, slot) == 0x34 && offsetof(AddRequestFields, additionalData) == 0x40, "the add request's layout");
constexpr uint64_t kAddManager = 0x0A922BD8, kAddMutex = 0x0AAD44E0, kAddLock = 0x00004B40, kAddUnlock = 0x04D9DAB0;
constexpr uint64_t kAddFind = 0x00B44D50, kAddConstruct = 0x05A76220, kAddFill = 0x03EA46A0, kAddValidate = 0x03EA4B70;
constexpr uint64_t kAddThread = 0x055DB994, kAddSubmit = 0x0583D700, kAddSubmitImpl = 0x01B111B0, kAddDestroy = 0x00BFE920;
inline constexpr Entry kAddSigs[] = {
    {uint32_t(kAddFind), {0x56, 0x57, 0x53, 0x48, 0x83, 0xEC, 0x20, 0x48, 0x8D, 0xB1, 0x00, 0x78}},
    {uint32_t(kAddConstruct), {0x41, 0x57, 0x41, 0x56, 0x41, 0x54, 0x56, 0x57, 0x53, 0x48, 0x81, 0xEC}},
    {uint32_t(kAddFill), {0x56, 0x57, 0x53, 0x48, 0x83, 0xEC, 0x50, 0x8B, 0x01, 0x48, 0x8D, 0x5C}},
    {uint32_t(kAddValidate), {0x48, 0x83, 0xEC, 0x28, 0x89, 0xCA, 0xB1, 0x01, 0xE8, 0xA3, 0x13, 0x01}},
    {uint32_t(kAddThread), {0x45, 0x33, 0xC0, 0x33, 0xC9, 0x41, 0x8D, 0x50, 0x02, 0xE9, 0x52, 0x1B}},
    {uint32_t(kAddSubmit), {0xE9, 0xAB, 0x3A, 0x2D, 0xFC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC}},
    {uint32_t(kAddSubmitImpl), {0x41, 0x56, 0x56, 0x57, 0x53, 0x48, 0x81, 0xEC, 0x18, 0x02, 0x00, 0x00}},
    {uint32_t(kAddDestroy), {0x41, 0x57, 0x41, 0x56, 0x56, 0x57, 0x53, 0x48, 0x83, 0xEC, 0x20, 0x48}},
    {uint32_t(kAddLock), {0x41, 0x57, 0x41, 0x56, 0x56, 0x57, 0x55, 0x53, 0x48, 0x83, 0xEC, 0x28}},
    {uint32_t(kAddUnlock), {0x48, 0x8B, 0x01, 0xFF, 0x49, 0x10, 0x75, 0x2A, 0x49, 0xB8, 0x00, 0x00}},
};

inline GrantResult requestAt(const vise_target_image_info_v1& image,int invId,
                             const uint64_t parent[2],Product product,bool checkOnly){
    if((product!=Product::bag && product!=Product::brick) || !parent || !parent[0] || !parent[1] ||
       invId==-1 || invId==0 || !supported(image)) return GrantResult::rejected;
    const auto base=image.base_address;
    __try {
        for(const auto& entry:kAddSigs)
            if(std::memcmp(reinterpret_cast<const void*>(base+entry.rva),entry.prefix,sizeof(entry.prefix)))
                return GrantResult::rejected;
        if(checkOnly) return GrantResult::accepted;
        auto* mutex=reinterpret_cast<void*>(base+kAddMutex);
        using Lock=void(*)(void*);
        reinterpret_cast<Lock>(base+kAddLock)(mutex);
        __try {
            void* manager=*reinterpret_cast<void* const*>(base+kAddManager);
            if(!manager) return GrantResult::rejected;
            using Lookup=void*(*)(void*,int);
            void* activeInventory=reinterpret_cast<Lookup>(base+kAddFind)(manager,invId);
            if(!activeInventory) return GrantResult::rejected;
            AddRequestFields request{};
            request.item=product==Product::brick ? brickId : bagId;
            request.quantity=1;
            request.slot=product==Product::brick ? contents : carriedBagSlot;
            std::memcpy(request.parent,parent,16);
            using Validate=bool(*)(uint32_t);
            if(!reinterpret_cast<Validate>(base+kAddValidate)(request.reason)) return GrantResult::rejected;
            alignas(16) uint8_t change[0x200]{};
            reinterpret_cast<Lock>(base+kAddConstruct)(change);
            __try {
                using Build=void(*)(const AddRequestFields*,void*);
                using Queue=void(*)(void*,uint32_t*,const void*,bool);
                reinterpret_cast<Build>(base+kAddFill)(&request,change);
                reinterpret_cast<void(*)()>(base+kAddThread)();
                const uint32_t none=*reinterpret_cast<const uint32_t*>(base+noTransaction);
                uint32_t id=none;
                reinterpret_cast<Queue>(base+kAddSubmit)(activeInventory,&id,change,false);
                return id==none ? GrantResult::rejected : GrantResult::accepted;
            } __finally {
                reinterpret_cast<Lock>(base+kAddDestroy)(change);
            }
        } __finally {
            reinterpret_cast<Lock>(base+kAddUnlock)(mutex);
        }
    } __except(1) {
        disabled=true;
        return GrantResult::uncertain;
    }
}
} // namespace ns::pocket_detail
