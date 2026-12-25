-- Run from repository root with Lua 5.3+. Exercise the shipped code in isolation.
local file = assert(io.open("scripts/outfit_bag.luau"))
local code = file:read("*a"):match("(local ammo = {}.-)local function tick%(dt%)")
file:close()
math.clamp = math.clamp or function(v,a,b) return math.min(b,math.max(a,v)) end
buffer = {create=function() return {} end, readi32=function(b) return b[1] end}
who, me, clock = "jason", "ped", 0
local data, rounds, on, cap, ack, writes = {}, 170, false, 100, nil, 0
local events, calls = 0, 0
local recordAck
local available, delayed, writable = true, false, true
vise = {
    events={on=function(name,fn) if name=="outfit_bag.record" then recordAck=fn else ack=fn end end,emit=function(name,s)
        if name=="outfit_bag.stash" then return end
        events=events+1
        assert(s=="stop" or type(s)=="boolean")
        cap=s==true and 200 or 100
        if available and s~="stop" then ack("0000002A") end
    end},
    storage={get=function(k) return data[k] end}
}
function store(k,v) if not writable then return false end data[k]=v return true end
function log() end
function has_bag() return on end
function call(name,_,ped,a,b)
    calls=calls+1
    if name=="INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED" then return nil end
    if name=="WEAPON::GET_MAX_AMMO_BY_TYPE" then assert(b==42) a[1]=cap return true end
    assert(a==42)
    if name=="WEAPON::GET_PED_AMMO_BY_TYPE" then return rounds end
    assert(name=="WEAPON::SET_PED_AMMO_BY_TYPE")
    writes=writes+1
    if not delayed then rounds=b end
end
local ammo=assert(load(code.." return ammo"))()
local function tick(wear)
    on=wear
    -- Configure, process up to two pools, then confirm delayed writes.
    for frame=1,4 do
        clock=clock+0.025
        ammo.tick()
    end
end
tick(false)
assert(rounds==100 and writes==1)
rounds=60
tick(true)
assert(rounds==130 and cap==200)
rounds=115
tick(false)
assert(rounds==100)
who,rounds="lucia",20
tick(true)
assert(rounds==20)
who,rounds="jason",100
tick(true)
assert(rounds==115)
delayed=true
tick(false)
tick(true)
assert(rounds==115 and cap==100)
rounds,delayed=100,false
tick(true)
assert(rounds==115)
tick(false)
ammo.stop()
available=false
tick(true)
assert(rounds==100)
clock,available=clock+3,true
tick(true)
assert(rounds==115)
writable=false
tick(false)
assert(rounds==115)
writable=true
rounds=80
tick(true)
local before=writes
local function buy(n)
    assert(rounds+n<=cap)
    rounds=rounds+n
    clock=clock+1
    tick(true)
end
buy(20)
buy(60)
buy(40)
assert(rounds==200 and cap==200 and writes==before)
tick(false)
assert(rounds==100 and cap==100)
rounds=75
tick(true)
assert(rounds==175 and cap==200)
for i=1,100 do tick(false) tick(true) end
assert(rounds==175)
for _, wear in ipairs({true,false}) do
    tick(wear)
    local e,c = events,calls
    for i=1,10000 do
        me = "ped"..i
        tick(wear)
    end
    assert(events==e and calls==c, "idle frames must not query ammo or refresh catalog")
end
print("reserve and idle tests passed")

-- The diagnostic compares the equipped type with the weapon limit without
-- sending requests to the plugin or giving the player anything.
local report = ""
function tell(s) report=s end
buffer.readu32=buffer.readi32
function call(name,_,ped,a,b)
    if name=="WEAPON::GET_CURRENT_PED_WEAPON" then a[1]=7 return true end
    if name=="WEAPON::_GET_CURRENT_PED_WEAPON_GUID" then return true end
    if name=="WEAPON::_GET_CURRENT_AMMO_TYPE_FROM_GUID" then return 42 end
    if name=="WEAPON::GET_MAX_AMMO_BY_TYPE" then assert(b==42) a[1]=200 return true end
    if name=="WEAPON::GET_MAX_AMMO" then assert(b==7) a[1]=100 return true end
    if name=="WEAPON::GET_PED_AMMO_BY_TYPE" then return rounds end
    if name=="WEAPON::GET_AMMO_IN_CLIP_BY_INVENTORY_UID" then a[1]=10 return true end
    if name=="WEAPON::_GET_AMMO_COUNT_FOR_PED_WEAPON_GUID" then return 90 end
    if name=="INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED" then return 123 end
    if name=="INVENTORY::_INVENTORY_GET_ITEM_QUANTITY_WITH_ITEMID" then
        assert(ped==123 and a==42 and type(b)=="boolean")
        return rounds
    end
    error(name)
end
local before=events
on=true
ammo.inspect()
ammo.inspect()
assert(report:find("200/100",1,true) and report:find("(+0)",1,true))
rounds=rounds+5
ammo.inspect()
assert(report:find("(+5)",1,true) and events==before)
print("read-only comparison passed")

-- Lucia, Wortham W-10. GET_MAX_AMMO_BY_TYPE fails even though the
-- equipped weapon exposes a usable cap. Do not invent rounds at 300.
local pool, gun = 0x6C7D23B8, 0x241C85A2
local withdrawals,refuse=0,false
vise.events.emit=function(event,s)
    if event=="outfit_bag.stash" then
        if s:sub(17)==string.rep("0",16) then return end
        withdrawals=withdrawals+1
        assert(s==string.format("C00000026C7D23B8%08X0000012C",rounds))
        if not refuse then rounds=300 end
        return
    end
    cap=s==true and 600 or 300
    if s~="stop" then ack("6C7D23B8") end
end
who,rounds="lucia",300
function call(name,_,ped,a,b)
    if name=="INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED" then return -1073741822 end
    if name=="INVENTORY::_INVENTORY_GET_ITEM_QUANTITY_WITH_ITEMID" then return rounds end
    if name=="WEAPON::GET_MAX_AMMO_BY_TYPE" then assert(b==pool) return false end
    if name=="WEAPON::GET_CURRENT_PED_WEAPON" then a[1]=gun return true end
    if name=="WEAPON::_GET_CURRENT_PED_WEAPON_GUID" then return true end
    if name=="WEAPON::_GET_CURRENT_AMMO_TYPE_FROM_GUID" then return pool end
    if name=="WEAPON::GET_MAX_AMMO" then assert(b==gun) a[1]=cap return true end
    assert(a==pool)
    if name=="WEAPON::GET_PED_AMMO_BY_TYPE" then return rounds end
    assert(name=="WEAPON::SET_PED_AMMO_BY_TYPE")
    rounds=b
end
tick(true)
assert(rounds==300 and cap==600)
rounds=480
tick(false)
assert(rounds==300 and data.ammo_lucia_6C7D23B8==180)
rounds=250
tick(true)
assert(rounds==430 and data.ammo_lucia_6C7D23B8==0)
print("W-10 fallback passed")

-- Loading the reported save with 600 in inventory and the bag already off.
rounds=600
ammo=assert(load(code.." return ammo"))()
tick(false)
assert(rounds==300 and data.ammo_lucia_6C7D23B8==300)
tick(true)
assert(rounds==600 and data.ammo_lucia_6C7D23B8==0)
refuse=true
tick(false)
clock=clock+3
tick(false)
assert(rounds==600 and data.ammo_lucia_6C7D23B8==0 and withdrawals==3)
print("600 -> 300 -> 600 and rejected withdrawal passed")

-- Direct weapon record is authoritative even when inventory copies lag.
local live=600
vise.events.emit=function(event,s)
    if event=="outfit_bag.stash" then
        local old,target=tonumber(s:sub(17,24),16),tonumber(s:sub(25),16)
        if target~=0 then assert(old==live) live=target end
        recordAck(live)
        return
    end
    cap=s==true and 600 or 300
    if s~="stop" then ack("6C7D23B8") end
end
ammo=assert(load(code.." return ammo"))()
tick(false)
assert(live==300 and rounds==600 and data.ammo_lucia_6C7D23B8==300)
live=250
tick(true)
assert(live==550 and data.ammo_lucia_6C7D23B8==0)
tick(false)
assert(live==300 and data.ammo_lucia_6C7D23B8==250)
print("direct record and stale inventory passed")

-- Two types, distinct caps, one inventory ID and no weapon-catalog
-- fallback. The record query and transfer must share the same batch.
local capsAck, inside, ids = nil,false,0
local livePools={["6C7D23B8"]=600,["743D4F54"]=145}
who="jason"
function call(name,_,ped,kind)
    if name=="WEAPON::GET_PED_AMMO_BY_TYPE" then
        return assert(livePools[string.format("%08X",kind)])
    end
    assert(name=="INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED",name)
    ids=ids+1
    return 123
end
vise.events.on=function(name,fn)
    if name=="outfit_bag.record" then recordAck=fn
    elseif name=="outfit_bag.ammo.caps" then capsAck=fn
    else ack=fn end
end
vise.events.emit=function(name,s)
    if name=="outfit_bag.stash" then
        if s=="begin" then assert(not inside) inside=true return end
        if s=="end" then assert(inside) inside=false return end
        assert(inside)
        local id=s:sub(9,16)
        local old,target=tonumber(s:sub(17,24),16),tonumber(s:sub(25),16)
        if target~=0 then assert(livePools[id]==old) livePools[id]=target end
        recordAck(livePools[id])
    elseif s~="stop" then
        capsAck(s and "025800C8" or "012C0064")
        ack("6C7D23B8743D4F54")
    end
end
ammo=assert(load(code.." return ammo"))()
for i=1,100 do
    tick(false)
    assert(not inside and livePools["6C7D23B8"]==300 and livePools["743D4F54"]==100)
    tick(true)
    assert(not inside and livePools["6C7D23B8"]==600 and livePools["743D4F54"]==145)
end
assert(ids==200)
print("batched caps, two ammo types and 100 round trips passed")
