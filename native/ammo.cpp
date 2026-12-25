// Story Mode 1.0.2.1. Limit RVA and byte signature from Rushzel/rushzel-qol
// (src/ammo.rs). VISE owns the hook and restores it on unload.
#include <vise.hpp>
#include <array>
#include <atomic>
#include <charconv>
#include <string_view>

namespace {
vise::Host host(nullptr);
vise_handle_t hook{}, subscription{};
std::array<std::atomic<uint32_t>, 64> types{};
std::atomic<size_t> count{0};

// Forward all four x64 register arguments. The second is the item hash.
using Limit = int64_t(uintptr_t, uintptr_t, uintptr_t, uintptr_t);
Limit* original = nullptr;

int64_t capacity(uintptr_t owner, uintptr_t item, uintptr_t c, uintptr_t d) {
    auto base = original(owner, item, c, d);
    if (base > 0 && base <= 100000) {
        const auto n = count.load();
        for (size_t i = 0; i < n; ++i)
            if (types[i].load() == uint32_t(item)) return base * 2;
    }
    return base;
}

// JSON string containing one eight-digit hex word per distinct ammo pool.
bool configure(std::string_view payload) {
    count.store(0);
    if (payload.size() < 2 || payload.front() != '"' || payload.back() != '"') return false;
    payload.remove_prefix(1);
    payload.remove_suffix(1);
    if (payload.size() % 8 || payload.size() / 8 > types.size()) return false;
    size_t n = 0;
    while (!payload.empty()) {
        uint32_t hash{};
        auto end = payload.data() + 8;
        auto result = std::from_chars(payload.data(), end, hash, 16);
        if (result.ec != std::errc{} || result.ptr != end || !hash) return false;
        types[n++].store(hash);
        payload.remove_prefix(8);
    }
    count.store(n);
    return true;
}

void receive(void*, vise_str_view_t, vise_str_view_t json) {
    if (json.data && configure({json.data, json.len}))
        host.emit_event("outfit_bag.ammo.ready", "true");
}
}

VISE_PLUGIN_ENTRY(const vise_host_api_v1* api, vise_plugin_info_v1* info) {
    host = vise::Host(api);
    if (auto st = host.check(); st != VISE_OK) return st;
    if (!host.has_hooks()) return VISE_ERR_NOT_SUPPORTED;
    vise_target_image_info_v1 image{};
    if (host.target_image(&image) != VISE_OK || vise::view(image.build) != "1.0.2.1")
        return VISE_ERR_NOT_SUPPORTED;
    if (auto st = vise::fill_info(info, "outfit-bag-ammo", "1.0.0", "Nereziel"); st != VISE_OK) return st;
    constexpr uint8_t expected[] = {0x56,0x57,0x48,0x81,0xec,0x98,0,0,0};
    if (auto st = host.register_hook(0x149E500, &capacity, &original, &hook, expected); st != VISE_OK)
        return st;
    return host.subscribe_event("outfit_bag.ammo", &receive, nullptr, &subscription);
}
