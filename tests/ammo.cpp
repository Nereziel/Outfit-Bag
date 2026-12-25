#include "../native/ammo.cpp"
#include <cassert>
#include <unordered_map>

int main() {
    // A pistol twice, a thrown item, a missing entry and a rifle.
    std::unordered_map<uintptr_t, uintptr_t> memory{
        {0xA922FC0,0x1000},{0xAB83EC0,0x2000},{0x1014,5},{0x1018,0x3000},
        {0x3000,0x100},{0x3004,0x100},{0x3008,0x200},{0x3010,0x300},
        {0x2128,0x4000},{0x2228,0x5000},{0x2328,0x6000},
        {0x4010,0x7000},{0x5010,0x8000},{0x6010,0x9000},
        {0x702C,0x18D5FA97},{0x802C,0x5C4C5883},{0x902C,0x39D5C192},
        {0x40F0,0xA000},{0x50F0,0xB000},{0x60F0,0xC000},
        {0xA018,42},{0xB018,43},{0xC018,44}
    };
    auto read = [&](uintptr_t at, auto& result) {
        if (!memory.contains(at)) return false;
        result = memory.at(at);
        return true;
    };
    original = [](uintptr_t a, uintptr_t, uintptr_t c, uintptr_t d) -> int64_t {
        assert(c == 42 && d == 7);
        return a;
    };
    auto catalog = collect(0,read);
    assert(catalog.size==2);
    publish(catalog);
    assert(capacity(100,42,42,7)==200);
    assert(capacity(100,43,42,7)==100);
    assert(capacity(100,44,42,7)==200);
    assert(capacity(0,42,42,7)==0);
    memory[0xA018]=45;
    publish(collect(0,read));
    assert(capacity(100,42,42,7)==100);
    assert(capacity(100,45,42,7)==200);
    publish({});
    assert(capacity(100,45,42,7)==100);
}
