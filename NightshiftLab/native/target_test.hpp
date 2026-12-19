#pragma once
#include "pocket.hpp"
#if defined(_MSC_VER) && defined(_M_X64)
namespace ns::target_test {
using namespace pocket_detail;
constexpr bool verifyTargets() {
    constexpr uint64_t parent[]{0x1122334455667788ULL,0x4433221188776655ULL};
    constexpr uint64_t other[]{1ULL,2ULL};
    Slot slot{};
    slot.owner[0]=parent[0]; slot.owner[1]=parent[1];
    slot.type=0xE2F17C38u; slot.fits=1;
    if (!eligible(slot,Product::brick,parent,1) || eligible(slot,Product::brick,other,1)
        || eligible(slot,Product::brick,nullptr,1) || eligible(slot,Product::brick,parent,2)
        || eligible(slot,Product::bag,parent,1)) return false;
    slot.owner[0]=0x5566778811223344ULL;
    if (eligible(slot,Product::brick,parent,1)) return false;
    slot.owner[1]=0x8877665544332211ULL;
    if (!eligible(slot,Product::brick,parent,1)) return false;
    slot.fits=0;
    if (eligible(slot,Product::brick,parent,1)) return false;
    slot.fits=1;
    slot.type=0x4161789Eu; // SLOTID_TRUNK_SLOT_0
    if (eligible(slot,Product::bag,parent,1) || eligible(slot,Product::brick,parent,1)) return false;
    slot.type=0xD140C7B7u; // SLOTID_SAFEHOUSE_STORAGE
    if (eligible(slot,Product::bag,parent,1)) return false;
    // Unknown slots and the carrier node's own slot are not bag slots.
    slot.type=0x12345678u;
    if (eligible(slot,Product::bag,parent,1)) return false;
    slot.type=0x5E21B84Fu;
    if (eligible(slot,Product::bag,parent,1)) return false;
    slot.type=0x2A0DE6F6u;
    if (!eligible(slot,Product::bag,parent,1) || eligible(slot,Product::bag,other,1)
        || eligible(slot,Product::bag,parent,2) || eligible(slot,Product::bag,nullptr,1)) return false;
    slot.owner[0]=parent[0]; slot.owner[1]=parent[1];
    if (!eligible(slot,Product::bag,parent,1) || eligible(slot,Product::brick,parent,1)) return false;
    slot.fits=0;
    if (eligible(slot,Product::bag,parent,1)) return false;
    slot.fits=1;
    slot.type=pocket;
    return eligible(slot,Product::baggie,nullptr,1) && !eligible(slot,Product::baggie,nullptr,2)
        && !eligible(slot,Product::brick,parent,1) && !eligible(slot,Product::baggie,nullptr,0);
}
static_assert(verifyTargets());
}
#endif
