// Story Mode 1.0.2.1. Limit RVA and byte signature from Rushzel/rushzel-qol
// (src/ammo.rs). VISE owns the hook and restores it on unload.
#include <vise.hpp>
#include <array>
#include <atomic>
#include <string>
#include <cstring>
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
// The weapon definitions belong to the loaded game build. Publish once,
// then only switch the multiplier. Hook readers never mutate the index.
struct Index {
    std::array<uint32_t, 256> slots{};
    static size_t bucket(uint32_t hash) { return (hash * 2654435761u) >> 24; }
    void add(uint32_t hash) {
        size_t i = bucket(hash);
        while (slots[i]) i = (i+1) & 255;
        slots[i] = hash;
    }
    bool contains(uint32_t hash) const {
        for (size_t i=bucket(hash); slots[i]; i=(i+1)&255)
            if (slots[i] == hash) return true;
        return false;
    }
};
Index indexByHash;
Catalog cached;
std::atomic<bool> enabled{false};

template<class Read>
bool prepare(Read read) {
    if (cached.size) return true;
    cached = collect(gameBase, read);
    if (!cached.size) return false;
    for (size_t i=0; i<cached.size; ++i) indexByHash.add(cached.kinds[i]);
    return true;
}

#ifdef _WIN32
// In-process reads only, on the VISE script thread. Guard stale game pointers
// without making a Windows system call for every field in the weapon catalog.
template<class T>
bool readField(uintptr_t address, T& value) {
    if (address < 0x10000 || address > 0x00007FFFFFFEFFFFULL) return false;
    __try {
        std::memcpy(&value, reinterpret_cast<const void*>(address), sizeof(T));
        return true;
    } __except(GetExceptionCode() == EXCEPTION_ACCESS_VIOLATION ?
               EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) {
        return false;
    }
}
#endif

// Forward all four x64 register arguments. The second is the item hash.
using Limit = int64_t(uintptr_t, uintptr_t, uintptr_t, uintptr_t);
Limit* original = nullptr;

int64_t capacity(uintptr_t owner, uintptr_t item, uintptr_t c, uintptr_t d) {
    auto base = original(owner, item, c, d);
    if (enabled.load(std::memory_order_acquire) && base > 0 && base <= 100000 &&
        indexByHash.contains(uint32_t(item))) return base * 2;
    return base;
}

void receive(void*, vise_str_view_t, vise_str_view_t json) {
    auto request = vise::view(json);
    if (request != "true") enabled.store(false);
    if (request != "true" && request != "false") return;
#ifdef _WIN32
    if (!prepare([](uintptr_t at, auto& value) { return readField(at, value); })) return;
    enabled.store(request == "true", std::memory_order_release);
    const auto& catalog = cached;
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
    if (auto st = vise::fill_info(info, "outfit-bag-ammo", "1.1.1", "Nereziel"); st != VISE_OK) return st;
    constexpr uint8_t expected[] = {0x56,0x57,0x48,0x81,0xec,0x98,0,0,0};
    if (auto st = host.register_hook(0x149E500, &capacity, &original, &hook, expected); st != VISE_OK)
        return st;
    return host.subscribe_event("outfit_bag.ammo", &receive, nullptr, &subscription);
}
