#include "../native/ammo.cpp"
#include <cassert>
#include <unordered_map>

int main() {
    // A pistol twice, a thrown item, a missing entry and a rifle.
    std::unordered_map<uintptr_t, uintptr_t> memory{
        {0xA922FC0,0x1000},{0xAB83EC0,0x2000},{0x1014,5},{0x1018,0x3000},
        {0x3000,0x100},{0x3004,0x100},{0x3008,0x200},{0x3010,0x300},
        {0x2120,7},{0x2320,0x241C85A2},{0x2128,0x4000},{0x2228,0x5000},{0x2328,0x6000},
        {0x4010,0x7000},{0x5010,0x8000},{0x6010,0x9000},
        {0x702C,0x18D5FA97},{0x802C,0x5C4C5883},{0x902C,0x39D5C192},
        {0x40F0,0xA000},{0x50F0,0xB000},{0x60F0,0xC000},
        {0xA018,42},{0xB018,43},{0xC018,44}
    };
    constexpr uint32_t smg=0x6C7D23B8;
    memory[0xC018]=smg;
    int reads = 0;
    auto read = [&](uintptr_t at, auto& result) {
        ++reads;
        if (!memory.contains(at)) return false;
        result = memory.at(at);
        return true;
    };
    original = [](uintptr_t a, uintptr_t, uintptr_t c, uintptr_t d) -> int64_t {
        assert(c == 42 && d == 7);
        return a;
    };
    assert(prepare(read) && cached.size == 2);
    const int initial = reads;
    for (int i=0; i<10000; ++i) assert(prepare(read));
    assert(reads == initial && initial > 0);
    // Sorted CItemInfoManager rows. Both the item's own hash and its
    // ammo class must match. Another container precedes the ammo slot.
    memory[0xABB75A0]=0x10000;
    memory[0x10058]=0x20000;
    memory[0x10060]=3;
    for (unsigned i=0;i<3;++i) {
        auto row=0x20000+i*0x68;
        auto list=0x30000+i*0x100;
        memory[row]=memory[row+0x10]=i==2 ? smg : 42+i;
        memory[row+0x18]=0x125B4637;
        memory[row+0x48]=list;
        memory[row+0x50]=2;
        memory[list]=50;
        memory[list+8]=0xABCD;
        memory[list+16]=i==2 ? 300 : 100;
        memory[list+24]=0xB0117842;
    }
    auto swap=[&](uintptr_t address,uint64_t old,uint64_t value) {
        if (memory.at(address)!=old) return false;
        memory[address]=value;
        return true;
    };
    auto report=[](auto...){};
    containers(true,read,swap,report);
    containers(true,read,swap,report);
    assert(memory.at(0x30010)==200 && memory.at(0x30110)==100);
    assert(memory.at(0x30210)==600 && memory.at(0x30200)==50);
    enabled.store(true);
    assert(capacity(100,42,42,7)==200);
    assert(capacity(100,43,42,7)==100);
    assert(capacity(300,smg,42,7)==600);
    assert(capacity(600,smg,42,7)==600);
    assert(capacity(0,42,42,7)==0);
    enabled.store(false);
    containers(false,read,swap,report);
    assert(memory.at(0x30010)==100 && memory.at(0x30210)==300);
    assert(capacity(100,42,42,7)==100);
    memory[0x20018]=0;
    memory[0x30218]=0xABCD;
    containers(true,read,swap,report);
    assert(memory.at(0x30010)==100 && memory.at(0x30210)==300);
    memory[0x30218]=0xB0117842;
    containers(true,read,swap,report);
    memory[0x30210]=550;
    containers(false,read,swap,report);
    assert(memory.at(0x30210)==550);
    Withdrawal w{0xC0000002u,smg,600,300};
    assert(allowed(w,300) && !allowed(w,600));
    assert(!allowed({w.inventory,43,600,300},300));
    assert(!allowed({w.inventory,smg,300,300},300));
    enabled.store(true);
    assert(!allowed(w,300));
    enabled.store(false);
    Stacks stacks{};
    stacks.count=1;
    stacks.data=stacks.own;
    stacks.data[0x10]=7;
    int64_t difference=300;
    std::memcpy(stacks.data+0x20,&difference,8);
    Removal op{};
    assert(selectStack(w,stacks,op) && op.amount==300 && op.item==smg);
    stacks.count=2;
    assert(!selectStack(w,stacks,op));
    stacks.count=1;
    w.before=450;
    assert(!selectStack(w,stacks,op));
    memory[0xAB56E38]=0x123456;
    memory[0xABBE940]=0x40000;
    memory[0x40000]=0x50000;
    memory[0x40008]=0x11D0;
    memory[0x4000C]=2;
    constexpr uintptr_t obj=0x50350, rec=0x70010;
    memory[obj]=0x65FB960;
    memory[obj+0x11C8]=0x60070;
    memory[0x60000]=0x123456;
    memory[obj+0xE90]=0x241C85A2;
    memory[obj+0x11A8]=rec-16;
    memory[rec-12]=30;
    memory[rec-4]=50; // extended magazine
    memory[rec]=600;
    memory[obj+0x1198]=(600u<<16)|123;
    assert(!locate(42,read).address);
    auto gun=locate(smg,read);
    assert(gun.total==600 && gun.magazine==50);
    assert(!changeTotal(gun,600,49,read,swap));
    assert(changeTotal(gun,600,300,read,swap));
    assert(!changeTotal(gun,600,300,read,swap));
    assert(memory.at(rec)==300 && memory.at(rec-4)==50);
    assert(memory.at(obj+0x1198)==((300u<<16)|123));
    assert(changeTotal(locate(smg,read),300,600,read,swap));
    // A full pool, one owned gun. Repeated lookups must not visit all
    // 4096 slots for each ammo kind, even if the type is absent.
    memory[0x4000C]=4096;
    reads=0;
    for (int i=0;i<16;++i) locate(i%2 ? smg : 42,read);
    int unbatched=reads;
    reads=0;
    batching=true;
    candidates.valid=false;
    for (int i=0;i<16;++i) {
        auto result=locate(i%2 ? smg : 42,read);
        assert(result.address==(i%2 ? rec : 0));
    }
    assert(reads<unbatched/10);
    std::printf("16 lookups: %d reads individually, %d batched\n",unbatched,reads);
    memory[0x60000]=0x999999;
    assert(!locate(smg,read).address);
    Index collisions;
    collisions.add(42);
    uint32_t other=43;
    while (Index::bucket(other)!=Index::bucket(42)) ++other;
    collisions.add(other);
    assert(collisions.contains(42) && collisions.contains(other));
    assert(!collisions.contains(0));
}
