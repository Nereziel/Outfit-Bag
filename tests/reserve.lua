-- Run from repository root with Lua 5.3+. Exercise the shipped code in isolation.
local file = assert(io.open("scripts/outfit_bag.luau"))
local code = file:read("*a"):match("(local ammo = {}.-)local function tick%(dt%)")
file:close()
math.clamp = math.clamp or function(v,a,b) return math.min(b,math.max(a,v)) end
buffer = {create=function() return {} end, readi32=function(b) return b[1] end}
who, me, clock = "jason", "ped", 0
local data, rounds, on, cap, ack, writes = {}, 170, false, 100, nil, 0
local available, delayed, writable = true, false, true
local gun = {group="GROUP_PISTOL",default_ammo=42}
vise = {
    weapon={catalog=function() return {available=true,weapons={gun,gun,{group="GROUP_THROWN",default_ammo=2}}} end},
    events={on=function(_,fn) ack=fn end,emit=function(_,s)
        assert(s=="" or s=="0000002A")
        cap=s=="" and 100 or 200
        if available then ack(true) end
    end},
    storage={get=function(k) return data[k] end}
}
function store(k,v) if not writable then return false end data[k]=v return true end
function log() end
function has_bag() return on end
function call(name,_,ped,a,b)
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
print("reserve tests passed")
