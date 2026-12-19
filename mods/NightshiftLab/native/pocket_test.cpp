#include <vise.hpp>
#include "pocket.hpp"
#include "target_test.hpp"
#include "stash_request.hpp"
#include <iostream>
#include <string>
#include <string_view>
VISE_PLUGIN_ENTRY(const vise_host_api_v1*,vise_plugin_info_v1*);
VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1*);
#define CHECK(v) do { if(!(v)) { std::cerr << __LINE__ << " " #v;return 1; } } while(false)

static vise_event_fn subscriber{};
static std::string result;
static bool removed=false;

int main(){
    vise_target_image_info_v1 image{};
    const uint64_t noPlayer[2]={};
    CHECK(!ns::supported(image));
    CHECK(ns::grant(image,noPlayer,0)==ns::GrantResult::rejected);
    CHECK(ns::grant(image,noPlayer,2)==ns::GrantResult::rejected);
    CHECK(ns::grant(image,noPlayer,5)==ns::GrantResult::rejected);
    CHECK(ns::grantBrick(image,noPlayer,noPlayer,true)==ns::GrantResult::rejected);
    CHECK(ns::grantBag(image,noPlayer,noPlayer,true)==ns::GrantResult::rejected);
    CHECK(ns::pocket_detail::requestAt(image,-1,noPlayer,ns::pocket_detail::Product::bag,true)==ns::GrantResult::rejected);
    CHECK(ns::pocket_detail::requestAt(image,1,noPlayer,ns::pocket_detail::Product::baggie,true)==ns::GrantResult::rejected);
    vise_host_api_v1 api{};
    api.size=sizeof(api);
    api.abi_major=VISE_ABI_MAJOR;api.abi_minor=VISE_ABI_MINOR;
    api.log=[](void*,vise_log_level_t,vise_str_view_t){};
    api.subscribe_event=[](void*,vise_str_view_t n,vise_event_fn fn,void*,vise_handle_t* h){
        if(std::string_view(n.data,n.len)!="nightshift.pocket.v1")return VISE_ERR_INVALID_ARG;
        subscriber=fn;h->id=1;return VISE_OK;
    };
    api.emit_event=[](void*,vise_str_view_t n,vise_str_view_t json,uint32_t){
        if(std::string_view(n.data,n.len)!="nightshift.pocket.reply.v1")return VISE_ERR_INVALID_ARG;
        result.assign(json.data,json.len);return VISE_OK;
    };
    api.unsubscribe_event=[](void*,vise_handle_t){removed=true;return VISE_OK;};
    api.target_image=[](void*,vise_target_image_info_v1*){return VISE_ERR_UNAVAILABLE;};
    vise_plugin_info_v1 info{};
    info.size=sizeof(info);
    CHECK(vise_plugin_init(&api,&info)==VISE_OK);
    CHECK(subscriber);
    for(auto invalid:{"0","-1","99999","x","{}","12","invalid","51","5","71","72","73","74","75"}){
        result.clear();
        subscriber(nullptr,vise::view("nightshift.pocket.v1"),vise::view(invalid));
        CHECK(result=="-1");
    }
    vise_plugin_shutdown(&api);
    CHECK(removed);
    return 0;
}
