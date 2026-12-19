#pragma once
// Single-player, game-thread only. The caller verifies the current player,
// capacity and story generation, and confirms the result on a subsequent tick.
// For bricks, pass the GUID of the carried bag. For empty bags, first ensure
// the current character's carried-bags node (0xADD53A2D, slot 0x5E21B84F)
// has no children, then pass that carrier's GUID, not the character's GUID.
// Inventory hierarchy verified by Maxello1, ACDevkit/Kerosene PR #122. Never accept
// owner GUIDs from clients. Re-resolve both the actor and owner on each call.
// Adapted from ACDevkit/Kerosene src/wallet.cpp (guardedPurse, addItems, addItemTo and
// the quantity-aware slot handling), MIT, see KEROSENE-LICENSE.txt.
// https://github.com/ACDevkit/Kerosene/blob/3b33474023b797f431e094f29b78ae6e6cb7239c/src/wallet.cpp
#include <vise.h>
#include <cstddef>
#include <cstdint>
#include <cstring>

namespace ns {
enum class GrantResult { accepted, rejected, uncertain };

#if defined(_MSC_VER) && defined(_M_X64)
namespace pocket_detail {
inline bool disabled = false;
enum class Product { baggie, brick, bag };
constexpr uint32_t baggieId = 0x86C4F67Du;
constexpr uint32_t brickId = 0xE60D02F5u;
constexpr uint32_t bagId = 0x8C703474u;
constexpr uint32_t carriedBagSlot = 0x2A0DE6F6u;
constexpr uint32_t contents = 0xE2F17C38u;
constexpr uint32_t pocket = 0xDFB35A06u; // SLOTID_POCKET
constexpr uint32_t reason = 0xBC9403C8u;
constexpr uint32_t noTransaction = 0x0AB3CD80;
constexpr uint32_t noItem = 0x0ABB6900;

// Exact entry points from Kerosene for 1.0.2.1. Reject a mismatch at any
// one of these fixed positions. Never search for an alternative location.
struct Entry {
    uint32_t rva;
    uint8_t prefix[12];
};
constexpr Entry entity{0x0526E340,{0x56,0x48,0x83,0xEC,0x20,0xE8,0x86,0x8F,0x1C,0xFB,0x48,0x85}};
constexpr Entry inventory{0x050AB0D0,{0x48,0x83,0xEC,0x28,0xE8,0x17,0x00,0x00,0x00,0x48,0x85,0xC0}};
constexpr Entry ready{0x00129270,{0x48,0x89,0xD0,0x48,0x85,0xD2,0x74,0x0A,0x89,0xCA,0x48,0x89}};
constexpr Entry beginTx{0x02EC2410,{0x48,0x83,0xEC,0x28,0x89,0xD0,0x48,0x8D,0x54,0x24,0x27,0x44}};
constexpr Entry findSlots{0x008F8C70,{0x41,0x57,0x41,0x56,0x41,0x54,0x56,0x57,0x55,0x53,0x48,0x81}};
constexpr Entry makeChange{0x02EBA520,{0x41,0x57,0x41,0x56,0x56,0x57,0x55,0x53,0x48,0x81,0xEC,0x48}};
constexpr Entry addChange{0x015A4F20,{0x41,0x56,0x56,0x57,0x53,0x48,0x81,0xEC,0x18,0x02,0x00,0x00}};
constexpr Entry freeChange{0x00BFE920,{0x41,0x57,0x41,0x56,0x56,0x57,0x53,0x48,0x83,0xEC,0x20,0x48}};
constexpr Entry commit{0x00DAABA0,{0x56,0x57,0x53,0x48,0x83,0xEC,0x20,0x48,0x89,0xD6,0x49,0x8B}};
constexpr Entry release{0x04D9C130,{0xE9,0x1B,0x00,0x00,0x00,0xCC,0xCC,0xCC,0xCC,0xCC,0xCC,0xCC}};
constexpr Entry required[]{entity,inventory,ready,beginTx,findSlots,makeChange,addChange,freeChange,commit,release};

struct Slot {
    uint64_t owner[2];
    uint8_t reserved[16];
    int64_t fits;
    uint8_t unused[8];
    uint32_t type;
    uint32_t tail;
};
struct alignas(16) Slots {
    uint32_t capacity, count;
    Slot* data;
    Slot own[4];
};
static_assert(sizeof(Slot)==0x38 && offsetof(Slot,fits)==0x20 && offsetof(Slot,type)==0x30);
static_assert(offsetof(Slots,data)==8 && offsetof(Slots,own)==16);
constexpr uint64_t swapWords(uint64_t half) { return (half<<32) | (half>>32); }
constexpr bool eligible(const Slot& slot, Product product, const uint64_t* owner, int count) {
    if (!slot.owner[0] || !slot.owner[1] || count<1 || slot.fits<count) return false;
    if (product==Product::baggie) return count<=4 && slot.type==pocket;
    if (count!=1 || !owner || !owner[0] || !owner[1]) return false;
    // Kerosene addItemTo: inventory GUIDs and planner GUIDs may use opposite
    // 32-bit word order inside each 64-bit half. Match the entire pair.
    const bool direct=slot.owner[0]==owner[0] && slot.owner[1]==owner[1];
    const bool swapped=slot.owner[0]==swapWords(owner[0]) && slot.owner[1]==swapWords(owner[1]);
    if (!direct && !swapped) return false;
    if (product==Product::brick) return slot.type==contents;
    return product==Product::bag && slot.type==carriedBagSlot;
}
using GetEntity = uint64_t(*)(const uint64_t*);
using GetInventory = uint64_t(*)(uint32_t);
using IsReady = uint32_t(*)(uint32_t,uint64_t);
using FindSlots = uint8_t(*)(uint64_t,uint32_t,int64_t,Slots*,void*,void*);
using Release = void(*)(void*);
using Begin = uint64_t(*)(uint64_t,uint32_t,uint8_t,uint32_t);
using Make = void(*)(void*,uint32_t,int64_t,const uint8_t*,uint32_t,uint8_t,uint32_t,const uint8_t*,uint64_t,uint8_t);
using Add = void(*)(uint64_t,void*,uint8_t);
using Submit = void(*)(uint64_t,uint32_t*,uint64_t*);
using Cancel = void(*)(uint64_t,uint32_t);
} // namespace pocket_detail

inline bool supported(const vise_target_image_info_v1& image) {
    using namespace pocket_detail;
    if (disabled || image.size != sizeof(image) || image.coff_timestamp != 0x6AF783D4u ||
        image.image_size != 0x0B06D000u || !image.base_address ||
        image.base_address > UINT64_MAX - image.image_size ||
        !image.build.data || image.build.len != 7) return false;
    __try {
        if (std::memcmp(image.build.data,"1.0.2.1",7) != 0) return false;
        for (const auto& entry : required) {
            const auto code = reinterpret_cast<const void*>(image.base_address + entry.rva);
            if (std::memcmp(code,entry.prefix,sizeof(entry.prefix)) != 0) return false;
        }
        return true;
    } __except (1) {
        disabled = true;
        return false;
    }
}

namespace pocket_detail {
inline GrantResult place(const vise_target_image_info_v1& image, const uint64_t ped[2], Product product,
                         const uint64_t* owner, int count, bool dryRun) {
    constexpr auto reject = GrantResult::rejected;
    if (!ped || count < 1 || count > 4) return reject;
    if (product!=Product::baggie && (!owner || count!=1)) return reject;
    if (!supported(image)) return reject;
    const uint32_t item=product==Product::brick ? brickId : product==Product::bag ? bagId : baggieId;
    const uint64_t base = image.base_address;
    __try {
        if (owner && (!owner[0] || !owner[1])) return reject;
        alignas(16) const uint64_t ref[]{ped[0],ped[1]};
        if (!(ref[0] | ref[1])) return reject;
        const auto actor = reinterpret_cast<GetEntity>(base+entity.rva)(ref);
        if (!actor) return reject;
        const auto handle = *reinterpret_cast<const uint32_t*>(actor+0x9C);
        if (!handle) return reject;
        const auto inv = reinterpret_cast<GetInventory>(base+inventory.rva)(handle);
        if (!inv) return reject;
        const auto id = *reinterpret_cast<const uint32_t*>(inv+0x0C);
        const auto storage = *reinterpret_cast<const uint64_t*>(inv+0x10);
        const auto query = *reinterpret_cast<const uint64_t*>(inv+0x198);
        if (!id || id == UINT32_MAX || !storage || !query ||
            !reinterpret_cast<IsReady>(base+ready.rva)(id,storage)) return reject;

        // Select a single destination that can take the whole batch. No partial
        // transactions, alternate containers, or fallback weapon tasks.
        Slots slots{};
        slots.capacity = 4;
        slots.data = slots.own;
        const bool found = reinterpret_cast<FindSlots>(base+findSlots.rva)(
            query,item,count,&slots,nullptr,nullptr) != 0;
        alignas(16) Slot target{};
        if (found && slots.data && slots.count <= slots.capacity && slots.count <= 256 &&
            (slots.data != slots.own || slots.count <= 4)) {
            for (uint32_t i=0; i<slots.count; ++i) {
                const auto& slot = slots.data[i];
                if (!eligible(slot,product,owner,count)) continue;
                if (target.type) {
                    target.type=0; // Ambiguous destination, never guess.
                    break;
                }
                target=slot;
                if (product==Product::baggie) break;
            }
        }
        if (slots.data && slots.data != slots.own) reinterpret_cast<Release>(base+release.rva)(slots.data);
        // A direct addItemAt submission cannot prove eligibility in a dry run.
        // No known safe empty-bag fallback if the planner offers no matching slot.
        if (!target.type) return reject;
        if (dryRun) return GrantResult::accepted;

        const uint32_t none = *reinterpret_cast<const uint32_t*>(base+noTransaction);
        uint32_t receipt = none;
        uint64_t tx = reinterpret_cast<Begin>(base+beginTx.rva)(query,reason,0,0);
        if (!tx) return reject;
        alignas(16) uint8_t change[0x200]{};
        alignas(16) uint8_t itemId[16];
        std::memcpy(itemId,reinterpret_cast<const void*>(base+noItem),sizeof(itemId));
        reinterpret_cast<Make>(base+makeChange.rva)(change,item,count,
            reinterpret_cast<const uint8_t*>(&target),target.type,0,reason,itemId,0,1);
        reinterpret_cast<Add>(base+addChange.rva)(tx,change,0);
        reinterpret_cast<Release>(base+freeChange.rva)(change);
        if (*reinterpret_cast<const uint32_t*>(tx+0x16C) != 1) {
            (*reinterpret_cast<Cancel**>(tx))[3](tx,1);
            return reject;
        }
        reinterpret_cast<Submit>(base+commit.rva)(query,&receipt,&tx);
        return receipt == none ? GrantResult::uncertain : GrantResult::accepted;
    } __except (1) {
        disabled = true;
        return GrantResult::uncertain;
    }
}
} // namespace pocket_detail

inline GrantResult grant(const vise_target_image_info_v1& image, const uint64_t ped[2], int count) {
    return pocket_detail::place(image,ped,pocket_detail::Product::baggie,nullptr,count,false);
}
inline GrantResult grantBrick(const vise_target_image_info_v1& image, const uint64_t ped[2],
                              const uint64_t bagGuid[2], bool dryRun=false) {
    return pocket_detail::place(image,ped,pocket_detail::Product::brick,bagGuid,1,dryRun);
}
inline GrantResult grantBag(const vise_target_image_info_v1& image, const uint64_t ped[2],
                            const uint64_t carrierGuid[2], bool dryRun=false) {
    return pocket_detail::place(image,ped,pocket_detail::Product::bag,carrierGuid,1,dryRun);
}
#else
inline bool supported(const vise_target_image_info_v1&) { return false; }
inline GrantResult grant(const vise_target_image_info_v1&, const uint64_t[2], int) { return GrantResult::rejected; }
inline GrantResult grantBrick(const vise_target_image_info_v1&,const uint64_t[2],const uint64_t[2],bool=false) { return GrantResult::rejected; }
inline GrantResult grantBag(const vise_target_image_info_v1&,const uint64_t[2],const uint64_t[2],bool=false) { return GrantResult::rejected; }
#endif
} // namespace ns
