// Story Mode 1.0.2.1. Limit RVA and byte signature from Rushzel/rushzel-qol
// (src/ammo.rs). VISE owns the hook and restores it on unload.
#include <vise.hpp>
#include <array>
#include <atomic>
#include <string>
#ifdef _WIN32
#define NOMINMAX
#include <windows.h>
#endif
#include <string_view>

namespace {
vise::Host host(nullptr);
vise_handle_t hook{}, subscription{};
// Adapted from Rushzel/rushzel-qol src/guns.rs (see Rushzel-LICENSE.txt).
// The carry check uses the item at WeaponInfo + 0xF0, not necessarily
// the default slot reported by the Luau catalog at +0x110.
constexpr size_t MaxKinds = 100;
struct Catalog {
    std::array<uint32_t, MaxKinds> kinds{};
    size_t size{};
    void add(uint32_t kind) {
        if (!kind || size == MaxKinds) return;
        for (size_t i=0; i<size; ++i) if (kinds[i] == kind) return;
        kinds[size++] = kind;
    }
};

template<class Read>
Catalog collect(uintptr_t game, Read read) {
    constexpr uint32_t groups[] = {
        0x18D5FA97, 0xBE5B8969, 0xC6E9A5C5, 0x39D5C192,
        0xA27A4F9F, 0xB7BBD827, 0x33431399
    };
    Catalog out;
    uintptr_t manager{}, heap{}, table{};
    uint32_t n{};
    if (!read(game + 0xA922FC0, manager) || !manager ||
        !read(game + 0xAB83EC0, heap) || !heap ||
        !read(manager + 0x14, n) || !n || n > 20000 ||
        !read(manager + 0x18, table) || !table) return out;
    for (uint32_t i=0; i<n; ++i) {
        uint32_t offset{}, group{}, kind{};
        uintptr_t info{}, spec{}, ammo{};
        if (!read(table + 4*i, offset) || !offset ||
            !read(heap + offset + 0x28, info) || !info ||
            !read(info + 0x10, spec) || !spec ||
            !read(spec + 0x2C, group)) continue;
        for (auto allowed : groups) {
            if (group != allowed) continue;
            if (read(info + 0xF0, ammo) && ammo && read(ammo + 0x18, kind))
                out.add(kind);
            break;
        }
    }
    return out;
}

uintptr_t gameBase{};
std::array<std::atomic<uint32_t>, MaxKinds> types{};
std::atomic<size_t> count{0};

void publish(const Catalog& catalog) {
    for (size_t i=0; i<catalog.size; ++i) types[i].store(catalog.kinds[i]);
    count.store(catalog.size);
}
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

void receive(void*, vise_str_view_t, vise_str_view_t json) {
    auto request = vise::view(json);
    if (request != "true") count.store(0);
    if (request != "true" && request != "false") return;
#ifdef _WIN32
    auto catalog = collect(gameBase, [](uintptr_t address, auto& value) {
        SIZE_T bytes{};
        return ReadProcessMemory(GetCurrentProcess(), reinterpret_cast<const void*>(address),
                                 &value, sizeof(value), &bytes) && bytes == sizeof(value);
    });
    if (!catalog.size) return;
    if (request == "true") publish(catalog);
    // Return the identical set to Luau for the per-character reserve.
    std::string payload = "\"";
    for (size_t i=0; i<catalog.size; ++i) {
        for (int bit=28; bit>=0; bit-=4)
            payload += "0123456789ABCDEF"[(catalog.kinds[i] >> bit) & 15];
    }
    payload += '"';
    host.emit_event("outfit_bag.ammo.ready", payload);
#endif
}
}

VISE_PLUGIN_ENTRY(const vise_host_api_v1* api, vise_plugin_info_v1* info) {
    host = vise::Host(api);
    if (auto st = host.check(); st != VISE_OK) return st;
    if (!host.has_hooks()) return VISE_ERR_NOT_SUPPORTED;
    vise_target_image_info_v1 image{};
    if (host.target_image(&image) != VISE_OK || vise::view(image.build) != "1.0.2.1")
        return VISE_ERR_NOT_SUPPORTED;
    gameBase = image.base_address;
    if (auto st = vise::fill_info(info, "outfit-bag-ammo", "1.1.0", "Nereziel"); st != VISE_OK) return st;
    constexpr uint8_t expected[] = {0x56,0x57,0x48,0x81,0xec,0x98,0,0,0};
    if (auto st = host.register_hook(0x149E500, &capacity, &original, &hook, expected); st != VISE_OK)
        return st;
    return host.subscribe_event("outfit_bag.ammo", &receive, nullptr, &subscription);
}
