// Story Mode 1.0.2.1. Limit RVA and byte signature from Rushzel/rushzel-qol
// (src/ammo.rs). VISE owns the hook and restores it on unload.
#include <vise.hpp>
#include <array>
#include <charconv>
#include <cstdio>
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
vise_handle_t hook{}, subscription{}, stashSubscription{};
// Adapted from Rushzel/rushzel-qol src/guns.rs (see Rushzel-LICENSE.txt).
// The carry check uses the item at WeaponInfo + 0xF0, not necessarily
// the default slot reported by the Luau catalog at +0x110.
constexpr size_t MaxKinds = 100;
struct Catalog {
    std::array<uint32_t, MaxKinds> kinds{};
    size_t size{};
    struct Link { uint32_t gun, kind; };
    std::array<Link,512> links{};
    size_t used{};
    bool matches(uint32_t gun,uint32_t kind) const {
        for (size_t i=0; i<used; ++i)
            if (links[i].gun==gun && links[i].kind==kind) return true;
        return false;
    }
    void add(uint32_t kind,uint32_t gun) {
        if (gun && kind && used<links.size()) links[used++]={gun,kind};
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
            {
                uint32_t gun{};
                if (read(heap+offset+0x20,gun)) out.add(kind,gun);
            }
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

// Runtime table: VISE clothing_inventory.hpp (1.0.2.1). Catalog schema:
// ACDevkit/Kerosene tools/re/cat.py and tools/re/weapon_data/build.py.
// The compatibility array is at info+64, info starts eight bytes into a row.
struct Cell { uintptr_t address{}; uint64_t value{}; };
template<class Read>
Cell findContainer(uint32_t hash, Read read) {
    uintptr_t manager{}, rows{};
    uint16_t n{};
    if (!hash || !read(gameBase+0xABB75A0,manager) || !manager ||
        !read(manager+0x58,rows) || !rows || !read(manager+0x60,n)) return {};
    size_t lo=0, hi=n;
    while (lo<hi) {
        size_t mid=(lo+hi)/2;
        uintptr_t row=rows+mid*0x68;
        uint32_t key{}, id{}, cls{};
        if (!read(row,key)) return {};
        if (key<hash) { lo=mid+1; continue; }
        if (key>hash) { hi=mid; continue; }
        uintptr_t entries{};
        uint16_t count{};
        if (!read(row+0x10,id) || id!=hash ||
            !read(row+0x18,cls) || cls!=0x125B4637 ||
            !read(row+0x48,entries) || !entries || entries%8 ||
            !read(row+0x50,count) || !count || count>128) return {};
        Cell found;
        for (size_t j=0; j<count; ++j) {
            uintptr_t at=entries+j*16;
            uint32_t slot{};
            if (!read(at+8,slot)) return {};
            if (slot!=0xB0117842) continue;
            if (found.address || !read(at,found.value)) return {};
            found.address=at;
        }
        return found;
    }
    return {};
}

// Remember only cells we changed. Never reuse an address after a reload
// without looking up the item, class and slot again.
std::array<Cell,MaxKinds> owned{};
std::array<std::atomic<uint32_t>,256> stock{};
template<class Read, class Swap, class Report>
void containers(bool on, Read read, Swap swap, Report report) {
    for (size_t i=0; i<cached.size; ++i) {
        auto hash=cached.kinds[i];
        auto& old=owned[i];
        if (!on && !old.address) continue;
        auto cell=findContainer(hash,read);
        auto bucket=Index::bucket(hash);
        while (indexByHash.slots[bucket]!=hash) bucket=(bucket+1)&255;
        if (old.address) {
            if (!cell.address) { report(hash,0,0,"unavailable"); continue; }
            if (cell.address==old.address && cell.value!=old.value && cell.value!=old.value*2) {
                stock[bucket].store(0);
                old={};
                report(hash,cell.value,cell.value,"external change");
                continue;
            }
            if (cell.address==old.address && cell.value==old.value*2) {
                if (on) continue;
                if (!swap(cell.address,cell.value,old.value)) {
                    report(hash,cell.value,old.value,"restore failed");
                    continue;
                }
                report(hash,cell.value,old.value,"restored");
            }
            stock[bucket].store(0);
            old={};
            if (!on) continue;
        }
        // Accept only documented stock capacities and check the W-10 explicitly.
        auto v=cell.value;
        if (!cell.address || (v!=80 && v!=100 && v!=200 && v!=300) ||
            (hash==0x6C7D23B8 && v!=300)) {
            report(hash,v,v,"unsupported");
            continue;
        }
        if (swap(cell.address,v,v*2)) {
            old=cell;
            stock[bucket].store(static_cast<uint32_t>(v));
            report(hash,v,v*2,"applied");
        } else report(hash,v,v*2,"write failed");
    }
}

#ifdef _WIN32
bool swapCount(uintptr_t at, uint64_t from, uint64_t to) {
    if (at<0x10000 || at>0x00007FFFFFFEFFFFULL || at%8) return false;
    __try {
        return InterlockedCompareExchange64(reinterpret_cast<volatile LONG64*>(at),
                                             LONG64(to),LONG64(from))==LONG64(from);
    } __except(GetExceptionCode()==EXCEPTION_ACCESS_VIOLATION ?
               EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) {
        return false;
    }
}
void applyContainers(bool on) {
    containers(on, [](uintptr_t a, auto& v){ return readField(a,v); }, swapCount,
        [](uint32_t hash,uint64_t from,uint64_t to,const char* status) {
            if (std::strcmp(status,"applied")==0 || std::strcmp(status,"restored")==0) return;
            char line[160];
            std::snprintf(line,sizeof(line),"outfit_bag: ammo-container %08X %llu -> %llu %s",
                hash,static_cast<unsigned long long>(from),static_cast<unsigned long long>(to),status);
            host.log(VISE_LOG_INFO,line);
        });
}
#endif

// Forward all four x64 register arguments. The second is the item hash.
using Limit = int64_t(uintptr_t, uintptr_t, uintptr_t, uintptr_t);
Limit* original = nullptr;

int64_t capacity(uintptr_t owner, uintptr_t item, uintptr_t c, uintptr_t d) {
    auto base = original(owner, item, c, d);
    if (!enabled.load(std::memory_order_acquire) || base<=0) return base;
    auto hash=uint32_t(item);
    for (size_t i=Index::bucket(hash); indexByHash.slots[i]; i=(i+1)&255) {
        if (indexByHash.slots[i]!=hash) continue;
        // The game can already be reading the new container maximum.
        // Only double the original count, never an updated value.
        auto normal=stock[i].load(std::memory_order_relaxed);
        return base==normal ? base*2 : base;
    }
    return base;
}

// Adapted from the VISE 1.0.2.1 item-removal transaction layout in
// core/src/cash.cpp and core/include/vise/cash.hpp (VISE-LICENSE.txt).
// Only an identified firearm pool above its restored stock cap is eligible.
struct Withdrawal { uint32_t inventory{}, kind{}, before{}, cap{}; };
bool allowed(const Withdrawal& w, uint64_t liveCap) {
    return !enabled.load() && w.inventory!=0xffffffffu &&
           indexByHash.contains(w.kind) && liveCap==w.cap &&
           (w.cap==80 || w.cap==100 || w.cap==200 || w.cap==300) &&
           w.before>w.cap && w.before<=2*w.cap;
}

struct alignas(16) Stacks {
    uint32_t capacity=4, count=0;
    uint8_t* data=nullptr;
    uint8_t own[4*0x38]{};
};
struct Removal {
    uint64_t unused[2]{};
    uint32_t reason=0x3B8F078A, flags=0;
    uint8_t instance[16]{};
    int64_t amount=0;
    uint32_t item=0, pad=0;
};
static_assert(offsetof(Removal,amount)==0x28 && offsetof(Removal,item)==0x30);

bool selectStack(const Withdrawal& w, const Stacks& stacks, Removal& op) {
    // Refuse ambiguous/split stacks. Never delete a weapon or a whole stack.
    if (stacks.count!=1 || !stacks.data) return false;
    int64_t selected{};
    std::memcpy(&selected,stacks.data+0x20,8);
    if (selected!=int64_t(w.before)-w.cap || selected<=0) return false;
    op.amount=selected;
    op.item=w.kind;
    std::memcpy(op.instance,stacks.data+0x10,16);
    for (auto byte:op.instance) if (byte) return true;
    return false;
}

#ifdef _WIN32
// Match the exact build's function prefixes before calling the inventory API.
bool removalAPI() {
    struct Check { uintptr_t rva; uint8_t bytes[8]; };
    constexpr Check checks[] = {
        {0x02EDE700,{0x48,0x8B,0x05,0x31,0x87,0xC7,0x07,0x48}},
        {0x00B44D50,{0x56,0x57,0x53,0x48,0x83,0xEC,0x20,0x48}},
        {0x00129270,{0x48,0x89,0xD0,0x48,0x85,0xD2,0x74,0x0A}},
        {0x02EC22C0,{0x41,0x57,0x41,0x56,0x41,0x54,0x56,0x57}},
        {0x02EC2410,{0x48,0x83,0xEC,0x28,0x89,0xD0,0x48,0x8D}},
        {0x05B66D00,{0xE9,0x8B,0xBC,0x21,0xFC,0xCC,0xCC,0xCC}},
        {0x00DAABA0,{0x56,0x57,0x53,0x48,0x83,0xEC,0x20,0x48}},
        {0x04D9C130,{0xE9,0x1B,0x00,0x00,0x00,0xCC,0xCC,0xCC}}
    };
    for (auto& check: checks) {
        uint64_t actual{};
        if (!readField(gameBase+check.rva,actual) || std::memcmp(&actual,check.bytes,8)) return false;
    }
    return true;
}

template<class Fn> Fn* gameFn(uintptr_t rva) { return reinterpret_cast<Fn*>(gameBase+rva); }

const char* submit(const Withdrawal& w) {
    if (!removalAPI()) return "unsupported build";
    uintptr_t manager{}, storage{}, query{};
    uint32_t id{}, none{};
    if (!readField(gameBase+0x0A922BD8,manager) || !manager ||
        !readField(gameBase+0x0AB3CD80,none)) return "inventory unavailable";
    auto inv=gameFn<uintptr_t()>(0x02EDE700)();
    if (!inv) return "inactive inventory";
    uint32_t owner{};
    if (!readField(inv+8,owner)) return "missing owner";
    if (owner!=w.inventory && gameFn<uintptr_t(uintptr_t,uint32_t)>(0x00B44D50)(manager,w.inventory)!=inv)
        return "inventory mismatch";
    if (!readField(inv+0x0C,id) ||
        !readField(inv+0x10,storage) || !readField(inv+0x198,query) || query<0x10000 ||
        !gameFn<uint32_t(uint32_t,uintptr_t)>(0x00129270)(id,storage)) return "inventory not ready";

    Stacks stacks{};
    stacks.data=stacks.own;
    auto find=gameFn<uint8_t(uintptr_t,uint32_t,int64_t,Stacks*,void*,void*)>(0x02EC22C0);
    Removal op{};
    bool ok=find(query,w.kind,w.before-w.cap,&stacks,nullptr,nullptr) && selectStack(w,stacks,op);
    if (stacks.data && stacks.data!=stacks.own) gameFn<void(void*)>(0x04D9C130)(stacks.data);
    if (!ok) return "no exact stack";

    auto tx=gameFn<uint64_t(uintptr_t,uint32_t,uint8_t,uint32_t)>(0x02EC2410)(query,op.reason,0,0);
    if (tx<0x10000) return "no transaction";
    if (!gameFn<uint8_t(uint64_t,Removal*,uint8_t)>(0x05B66D00)(tx,&op,0)) {
        auto vt=*reinterpret_cast<uintptr_t**>(tx);
        if (vt && vt[9]) reinterpret_cast<void(*)(uint64_t)>(vt[9])(tx);
        if (vt && vt[3]) reinterpret_cast<void(*)(uint64_t,uint32_t)>(vt[3])(tx,1);
        return "refused";
    }
    auto result=none;
    gameFn<void(uintptr_t,uint32_t*,uint64_t*)>(0x00DAABA0)(query,&result,&tx);
    return result!=none ? "submitted" : "not committed";
}

const char* guardedSubmit(const Withdrawal& w) {
    __try { return submit(w); }
    __except(GetExceptionCode()==EXCEPTION_ACCESS_VIOLATION ?
             EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) { return "inventory fault"; }
}
#endif

// Adapted from ACDevkit/Kerosene src/ammo.cpp (PR #120, then 0.15.0
// eachOf/setHeld). Resolve only the fixed pool on 1.0.2.1, never scan RAM.
struct AmmoRecord {
    uintptr_t address{};
    uint32_t total{}, magazine{};
    std::array<uintptr_t,16> copies{};
    size_t count{};
};

#ifdef _WIN32
// Skip uncommitted or non-readable pages once per region instead of faulting per slot.
struct ReadableSpan {
    uintptr_t start{}, end{};
    bool ok = false;
    bool covers(uintptr_t addr, size_t bytes) {
        if (addr < 0x10000 || addr > 0x00007FFFFFFEFFFFULL - bytes) return false;
        if (addr >= start && addr + bytes <= end) return ok;
        MEMORY_BASIC_INFORMATION mbi{};
        if (!VirtualQuery(reinterpret_cast<LPCVOID>(addr), &mbi, sizeof(mbi))) {
            start = addr;
            end = addr + bytes;
            ok = false;
            return false;
        }
        start = reinterpret_cast<uintptr_t>(mbi.BaseAddress);
        end = start + mbi.RegionSize;
        const DWORD p = mbi.Protect;
        ok = mbi.State == MEM_COMMIT && (p & PAGE_GUARD) == 0 && (p & PAGE_NOACCESS) == 0 &&
             (p & (PAGE_READONLY | PAGE_READWRITE | PAGE_WRITECOPY |
                   PAGE_EXECUTE_READ | PAGE_EXECUTE_READWRITE | PAGE_EXECUTE_WRITECOPY)) != 0;
        return ok && addr + bytes <= end;
    }
};
#endif

// A batch lasts only for the synchronous Luau bag transition. Cache slot
// candidates, never the record pointers or counts used for a write.
struct OwnedSlots {
    uintptr_t block{}, player{};
    uint32_t slots{};
    std::array<uint16_t,4096> indices{};
    size_t count{};
    bool valid=false;

    template<class Read>
    bool load(Read read, bool guardRegions = false) {
        uintptr_t pool{}, base{}, who{};
        uint32_t stride{}, n{};
        if (!read(gameBase+0xAB56E38,who) || !who ||
            !read(gameBase+0xABBE940,pool) || !pool || !read(pool,base) || !base ||
            !read(pool+8,stride) || stride!=0x11D0 ||
            !read(pool+12,n) || !n || n>indices.size()) return false;
        if (valid && base==block && player==who && n==slots) return true;
        block=base;
        player=who;
        slots=n;
        count=0;
#ifdef _WIN32
        ReadableSpan poolSpan, ownerSpan;
#endif
        for (uint32_t i=0; i<n; ++i) {
            uintptr_t obj=base+i*stride+0x350, vt{}, owner{}, entity{};
#ifdef _WIN32
            if (guardRegions && (!poolSpan.covers(obj, sizeof(vt)) || !poolSpan.covers(obj+0x11C8, sizeof(owner)))) continue;
#else
            (void)guardRegions;
#endif
            // Empty slots often contain stale owner pointers. Check the
            // object's vtable and pointer alignment before following any of them.
            if (!read(obj,vt) || vt<gameBase || vt-gameBase>=0xB06D000) continue;
            if (!read(obj+0x11C8,owner) || owner<0x10070 || (owner%8)!=0) continue;
#ifdef _WIN32
            if (guardRegions && !ownerSpan.covers(owner-0x70, sizeof(entity))) continue;
#endif
            if (read(owner-0x70,entity) && entity==who)
                indices[count++]=static_cast<uint16_t>(i);
        }
        valid=true;
        return true;
    }
};
OwnedSlots candidates;
bool batching=false;

template<class Read>
AmmoRecord locate(uint32_t kind, Read read, bool guardRegions = false) {
    if (!batching) candidates.valid=false;
    if (!candidates.load(read, guardRegions)) return {};
    AmmoRecord found;
    for (size_t i=0; i<candidates.count; ++i) {
        auto object=candidates.block+candidates.indices[i]*0x11D0u+0x350;
        auto player=candidates.player;
        uintptr_t owner{}, entity{}, vt{}, ptr{};
        uint32_t gun{}, mag{}, total{}, size{};
        if (!read(object+0x11C8,owner) || owner<0x10000 ||
            !read(owner-0x70,entity) || entity!=player ||
            !read(object,vt) || vt<gameBase || vt-gameBase>=0xB06D000 ||
            !read(object+0xE90,gun) || !cached.matches(gun,kind) ||
            !read(object+0x11A8,ptr) || ptr<0x10000 || ptr%4 ||
            !read(ptr+4,size) || size>10000 || !read(ptr+12,mag) ||
            !read(ptr+16,total) || total>100000 || mag>total) continue;
        // A shared record can have several mirror counts. Distinct records
        // for the same kind are ambiguous, so leave those to the inventory.
        if ((found.address && found.address!=ptr+16) || found.count>=found.copies.size()) return {};
        found.address=ptr+16;
        found.magazine=mag;
        found.total=total;
        found.copies[found.count++]=object+0x1198;
    }
    return found;
}

template<class Read,class Swap>
bool changeTotal(const AmmoRecord& rec,uint32_t before,uint32_t target,Read read,Swap swap) {
    if (!rec.address || before!=rec.total || target<rec.magazine || target>65535 ||
        !swap(rec.address,before,target)) return false;
    for (size_t i=0; i<rec.count; ++i) {
        uint32_t old{};
        auto copy=rec.copies[i];
        if (read(copy,old) && (old>>16)==before)
            swap(copy,old,(old&0xffffu)|(target<<16));
    }
    return true;
}

#ifdef _WIN32
bool swapRounds(uintptr_t address,uint32_t old,uint32_t value) {
    if (address<0x10000 || address>0x00007FFFFFFEFFFFULL || address%4) return false;
    __try {
        return uint32_t(InterlockedCompareExchange(reinterpret_cast<volatile LONG*>(address),
                                                  LONG(value),LONG(old)))==old;
    } __except(GetExceptionCode()==EXCEPTION_ACCESS_VIOLATION ?
               EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) { return false; }
}
#endif

void stash(void*, vise_str_view_t, vise_str_view_t json) {
    auto message=vise::view(json);
    if (message=="\"begin\"" || message=="\"end\"") {
        batching=message=="\"begin\"";
        return;
    }
    if (message.size()!=34 || message.front()!='"' || message.back()!='"') return;
    Withdrawal w;
    const char* p=message.data()+1;
    for (auto field : {&w.inventory,&w.kind,&w.before,&w.cap}) {
        auto r=std::from_chars(p,p+8,*field,16);
        if (r.ec!=std::errc{} || r.ptr!=p+8) return;
        p+=8;
    }
#ifdef _WIN32
    auto read=[](uintptr_t at,auto& value){ return readField(at,value); };
    if (!indexByHash.contains(w.kind)) return;
    auto rec=locate(w.kind,read,true);
    if (!w.before && !w.cap) {
        if (rec.address) host.emit_event("outfit_bag.record",std::to_string(rec.total));
        return;
    }
    auto cell=findContainer(w.kind,read);
    if (!cell.address) return;
    const bool down=allowed(w,cell.value);
    const bool up=enabled.load() && w.before<w.cap && w.cap<=cell.value && w.cap<=600;
    const char* status="invalid stock cap";
    if ((down || up) && rec.address) {
        if (changeTotal(rec,w.before,w.cap,read,swapRounds)) {
            status="direct";
            host.emit_event("outfit_bag.record",std::to_string(w.cap));
        } else status="record changed";
    } else if (down) status=guardedSubmit(w);
    else if (up) status="no record";
    char line[160];
    std::snprintf(line,sizeof(line),"outfit_bag: ammo-stash %08X %u -> %u %s",w.kind,w.before,w.cap,status);
    host.log(VISE_LOG_INFO,line);
#endif
}

void receive(void*, vise_str_view_t, vise_str_view_t json) {
    batching=false;
    auto request = vise::view(json);
    if (request == "\"stop\"") {
        candidates.valid=false;
    }
    if (request != "true") {
        enabled.store(false);
#ifdef _WIN32
        applyContainers(false);
#endif
    }
    if (request != "true" && request != "false") return;
#ifdef _WIN32
    if (!prepare([](uintptr_t at, auto& value) { return readField(at, value); })) return;
    if (request == "true") applyContainers(true);
    enabled.store(request == "true", std::memory_order_release);
    const auto& catalog = cached;
    // Restore reserves only into confirmed expanded pools. On removal,
    // check every pool so prior saves and previous builds can be reconciled.
    std::string caps = "\"";
    std::string payload = "\"";
    for (size_t i=0; i<catalog.size; ++i) {
        if (request=="true" && !owned[i].address) continue;
        const auto limit = request=="true" ? owned[i].value*2 :
            findContainer(catalog.kinds[i],[](uintptr_t at,auto& v){return readField(at,v);}).value;
        const auto cap = limit<=600 ? limit : 0;
        for (int bit=12; bit>=0; bit-=4) caps += "0123456789ABCDEF"[(cap >> bit) & 15];
        for (int bit=28; bit>=0; bit-=4)
            payload += "0123456789ABCDEF"[(catalog.kinds[i] >> bit) & 15];
    }
    payload += '"';
    caps += '"';
    host.emit_event("outfit_bag.ammo.caps", caps);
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
    if (auto st = vise::fill_info(info, "outfit-bag-ammo", "1.2.3", "Nereziel"); st != VISE_OK) return st;
    constexpr uint8_t expected[] = {0x56,0x57,0x48,0x81,0xec,0x98,0,0,0};
    if (auto st = host.register_hook(0x149E500, &capacity, &original, &hook, expected); st != VISE_OK)
        return st;
    if (auto st=host.subscribe_event("outfit_bag.stash",&stash,nullptr,&stashSubscription); st!=VISE_OK) return st;
    return host.subscribe_event("outfit_bag.ammo", &receive, nullptr, &subscription);
}

VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1*) {
    enabled.store(false);
#ifdef _WIN32
    applyContainers(false);
#endif
}
