-- Run from repository root with Lua 5.3+. Exercise the shipped code in isolation.
local file = assert(io.open("scripts/outfit_bag.luau"))
local code = file:read("*a"):match("(%-%- Ammo reserve%..-)local function tick%(dt%)")
file:close()
math.clamp = math.clamp or function(v,a,b) return math.min(b,math.max(a,v)) end
buffer = {create=function() return {} end, readi32=function(b) return b[1] end}
who, me, clock = "jason", "ped", 0
local data, rounds, on, cap, writes = {}, 100, false, 100, 0
local delayed, writable = false, true
local gun = {group="GROUP_PISTOL",default_ammo=42}
vise = {
    weapon={catalog=function() return {available=true,weapons={gun,gun,{group="GROUP_THROWN",default_ammo=2}}} end},
    events={emit=function(_,s) assert(s=="") end},
    storage={get=function(k) return data[k] end}
}
function store(k,v) if not writable then return false end data[k]=v return true end
function log() end
function tell() end
TROUBLE, trouble_at = 8, -100
function has_bag() return on end
function call(name,_,ped,a,b)
    if name=="WEAPON::GET_MAX_AMMO_BY_TYPE" then assert(b==42) a[1]=cap return true end
    assert(a==42)
    if name=="WEAPON::GET_PED_AMMO_BY_TYPE" then return rounds end
    assert(name=="WEAPON::SET_PED_AMMO_BY_TYPE")
    writes=writes+1
    if not delayed then rounds=b end
end
local function reload() return assert(load("local ammo = {total=0} "..code.." return ammo"))() end
local ammo=reload()
local function tick(wear)
    on=wear
    clock=clock+0.1
    ammo.tick()
    ammo.tick()
end
local function buy(n)
    assert(rounds+n<=100 and cap==100, "shop cannot credit above stock")
    rounds=rounds+n
    clock=clock+1
    tick(true)
end
tick(false)
assert(rounds==100 and writes==0)
tick(true)
assert(rounds==50 and ammo.total==50 and writes==1)
buy(50)
buy(20)
assert(rounds+ammo.total==170)
tick(false)
assert(rounds==100 and ammo.total==70)
rounds=60
tick(false)
assert(rounds==60 and ammo.total==70)
tick(true)
assert(rounds+ammo.total==130)
buy(50)
buy(20)
assert(rounds==100 and ammo.total==100)
rounds=20
trouble_at=clock
clock=clock+1
tick(true)
assert(rounds==100 and ammo.total==20)
tick(false)
who,rounds="lucia",20
tick(true)
assert(rounds==20 and ammo.total==0)
who,rounds="jason",100
trouble_at=-100
tick(true)
assert(rounds+ammo.total==120)
for i=1,100 do tick(false) tick(true) end
assert(rounds+ammo.total==120)
tick(false)
delayed=true
tick(true)
assert(rounds==100 and ammo.total==20)
rounds,delayed=50,false
ammo=reload()
tick(true)
assert(ammo.total==70 and rounds==50)
tick(false)
assert(rounds==100 and ammo.total==20)
writable=false
tick(true)
assert(rounds==100 and ammo.total==20)
writable=true
tick(false)
delayed=true
local before=writes
tick(true)
clock=clock+3
tick(true)
clock=clock+3
tick(true)
assert(writes==before+1 and rounds==100 and ammo.total==20)
print("automatic reserve tests passed")
