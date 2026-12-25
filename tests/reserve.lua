-- Run from repository root with Lua 5.3+. Exercise the shipped code in isolation.
local file = assert(io.open("scripts/outfit_bag.luau"))
local code = file:read("*a"):match("(local ammo = {}.-)local function tick%(dt%)")
file:close()
math.clamp = math.clamp or function(v,a,b) return math.min(b,math.max(a,v)) end
buffer = {create=function() return {} end, readi32=function(b) return b[1] end}
who, me, clock = "jason", "ped", 0
local data, rounds, on, cap, ack, writes = {}, 170, false, 100, nil, 0
local events, calls = 0, 0
local available, delayed, writable = true, false, true
vise = {
    events={on=function(_,fn) ack=fn end,emit=function(_,s)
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
    clock=clock+0.1
    ammo.tick()
    ammo.tick()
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
