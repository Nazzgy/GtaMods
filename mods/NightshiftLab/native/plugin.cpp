// One VISE event bridge for the story-mode pocket and Stash Bag. No background
// worker, address scanning, input binding, UI, executable patching or network.
#include <vise.hpp>
#include <charconv>
#include <cstring>
#include <string_view>
#include "pocket.hpp"
#include "stash_request.hpp"
namespace {
vise::Host host{};
vise_handle_t listener{};
constexpr uint32_t item=0x86C4F67Du;

bool invoke(std::string_view name, vise::NativeCall& args) noexcept {
    uint64_t hash{};
    return host.resolve_native_name(name,&hash)==VISE_OK && hash &&
        host.invoke_native(hash,args)==VISE_OK;
}
struct alignas(16) Record {
    uint8_t bytes[160]{};
    uint32_t word(unsigned at) const {uint32_t x=0;std::memcpy(&x,bytes+at,4);return x;}
    uint64_t address() {return reinterpret_cast<uint64_t>(bytes);}
};
bool fetch(int32_t inv, Record& guid, Record& row) {
    vise::NativeCall r;
    r.push_i32(inv); r.push_u64(guid.address()); r.push_u64(row.address()); r.push_bool(false);
    return invoke("INVENTORY::INVENTORY_GET_INVENTORY_ITEM",r) && r.ctx.returns[0]
        && !std::memcmp(row.bytes,guid.bytes,16);
}
bool findCharacter(int32_t inv, Record& owner) {
    Record zero{},guid{},row{},parent{};
    vise::NativeCall key;
    key.push_i32(inv);key.push_u64(zero.address());key.push_u32(0x350BCC77);
    key.push_u32(0x3DABBFA7);key.push_u64(guid.address());
    if(!invoke("INVENTORY::INVENTORY_GET_GUID_FROM_ITEMID",key) || !key.ctx.returns[0] ||
       !fetch(inv,guid,row) || row.word(16)!=0x350BCC77) return false;
    std::memcpy(parent.bytes,row.bytes+20,16);
    return fetch(inv,parent,owner) && owner.word(16)==0x4F31C2D3;
}
int response(ns::GrantResult result) {
    if(result==ns::GrantResult::accepted) return 1;
    return result==ns::GrantResult::rejected ? -1 : -2;
}
// The bag belongs to the character's carried-bags node, never directly to
// the character. Resolve it on every request and exclude parked/stored bags.
int stash(const vise_target_image_info_v1& image,const uint64_t ped[2],int32_t inv,int action) {
    Record actor{},parent{},guid{},carrier{};
    if(!findCharacter(inv,actor) || actor.bytes[60]) return -1;
    std::memcpy(parent.bytes,actor.bytes,16);
    vise::NativeCall key;
    key.push_i32(inv);key.push_u64(parent.address());key.push_u32(0xADD53A2D);
    key.push_u32(0x5E21B84F);key.push_u64(guid.address());
    if(!invoke("INVENTORY::INVENTORY_GET_GUID_FROM_ITEMID",key) || !key.ctx.returns[0] ||
        !fetch(inv,guid,carrier) || carrier.word(16)!=0xADD53A2D || carrier.word(36)!=0x5E21B84F ||
        std::memcmp(carrier.bytes+20,actor.bytes,16) || carrier.bytes[60]) return -1;
    uint64_t owner[2]{};
    std::memcpy(owner,guid.bytes,16);
    if(action==71 || action==72) {
        if(carrier.word(56)!=0) return -1;
        // Select the transaction form before submitting anything. A direct
        // request still goes through the game's own item and slot checks.
        if(ns::grantBag(image,ped,owner,true)==ns::GrantResult::accepted)
            return response(ns::grantBag(image,ped,owner,action==71));
        return response(ns::pocket_detail::requestAt(image,inv,owner,ns::pocket_detail::Product::bag,action==71));
    }
    if(carrier.word(56)!=1 || (action!=73 && action!=74)) return -1;
    Record child{};
    vise::NativeCall r;
    r.push_i32(inv);r.push_u64(guid.address());r.push_i32(0);r.push_u64(child.address());
    if(!invoke("INVENTORY::_INVENTORY_GET_INVENTORY_ITEM_CHILD",r) || !r.ctx.returns[0] ||
        std::memcmp(child.bytes+20,guid.bytes,16) || child.word(16)!=ns::pocket_detail::bagId ||
        child.word(36)!=ns::pocket_detail::carriedBagSlot || child.bytes[60] ||
        child.word(48)!=1 || child.word(52)!=0 || child.word(56)>64) return -1;
    std::memcpy(owner,child.bytes,16);
    if(ns::grantBrick(image,ped,owner,true)==ns::GrantResult::accepted)
        return response(ns::grantBrick(image,ped,owner,action==73));
    return response(ns::pocket_detail::requestAt(image,inv,owner,ns::pocket_detail::Product::brick,action==73));
}
int run(std::string_view msg) noexcept {
    // Decimal (expected previous count * 10 + units). Zero is a read-only ping.
    int n=-1;
    auto parsed=std::from_chars(msg.data(),msg.data()+msg.size(),n);
    if(parsed.ec!=std::errc{} || parsed.ptr!=msg.data()+msg.size() || n<0 || n>74) return -1;
    const bool loot=n>=71 && n<=74;
    const int old=n/10,units=n%10;
    if(!loot && n && (units<1 || units>4 || old+units>5)) return -1;
    vise_target_image_info_v1 image{};
    if(host.target_image(&image)!=VISE_OK || !ns::supported(image)) return -1;
    if(!n) return 1;
    vise::NativeCall me;
    if(!invoke("PLAYER::PLAYER_PED_ID",me) || !(me.ctx.returns[0] || me.ctx.returns[1])) return -1;
    const uint64_t ped[]{me.ctx.returns[0],me.ctx.returns[1]};
    vise::NativeCall lookup;
    lookup.push_u64(ped[0]);lookup.push_u64(ped[1]);
    if(!invoke("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED",lookup)) return -1;
    const auto inv=static_cast<int32_t>(lookup.ctx.returns[0]);
    if(!inv || inv==-1) return -1;
    if(loot) return stash(image,ped,inv,n);
    vise::NativeCall count;
    count.push_i32(inv);count.push_u32(item);count.push_bool(false);
    if(!invoke("INVENTORY::_INVENTORY_GET_ITEM_QUANTITY_WITH_ITEMID",count)
        || count.ctx.returns[0]!=static_cast<uint64_t>(old)) return -1;
    return response(ns::grant(image,ped,units));
}

void VISE_CALL onRequest(void*,vise_str_view_t,vise_str_view_t json) {
    const auto result=json.data && json.len ? run({json.data,json.len}) : -1;
    const auto reply=result==1 ? "1" : result==-1 ? "-1" : "-2";
    host.emit_event("nightshift.pocket.reply.v1",reply);
}
}
VISE_PLUGIN_ENTRY(const vise_host_api_v1* api,vise_plugin_info_v1* info) {
    const vise::Host h(api);
    if(auto code=h.check();code!=VISE_OK)return code;
    if(host)return VISE_ERR_ALREADY_REGISTERED;
    if(auto code=vise::fill_info(info,"Nightshift Pocket","0.4.1","Nightshift");code!=VISE_OK)return code;
    if(auto code=h.subscribe_event("nightshift.pocket.v1",onRequest,nullptr,&listener);code!=VISE_OK)return code;
    host=h;
    host.log(VISE_LOG_INFO,"Nightshift Pocket 0.4.1 ready");
    return VISE_OK;
}
VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1* api) {
    if(host.get()!=api) return;
    host.unsubscribe_event(listener);
    host=vise::Host{};
}
