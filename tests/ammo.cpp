#include "../native/ammo.cpp"
#include <cassert>
int main() {
    original = [](uintptr_t a, uintptr_t, uintptr_t c, uintptr_t d) -> int64_t {
        assert(c == 42 && d == 7);
        return a;
    };
    assert(configure("\"12345678DEADBEEF\""));
    assert(capacity(100, 0xDEADBEEF, 42, 7) == 200);
    assert(capacity(100, 0x12345678, 42, 7) == 200);
    assert(capacity(100, 1, 42, 7) == 100);
    assert(capacity(0, 0x12345678, 42, 7) == 0);
    assert(configure("\"\""));
    assert(capacity(100, 0xDEADBEEF, 42, 7) == 100);
    assert(!configure("\"bad\""));
    assert(!configure("\"00000000\""));
}
