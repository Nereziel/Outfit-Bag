-- Outfit Bag: carry up to three outfits in a designer bag from your trunk and change into them anywhere.
-- Made for VISE 0.9.1 / 0.9.5, GTA VI 1.0.2.1. Story mode.
--
--   B             : at an owned car's open trunk: take the outfit bag out, or put it back
--   F2            : open the bag (keys: storage "key" and "trunk_key" in scripts\.data\outfit_bag.json)
--   Up / Down     : choose a place in the bag, its style, colour, way to wear it, keychains
--   Enter         : empty place = pack what you're wearing (indoors), full place = put it on
--   Space         : pack what you're wearing over a full place (press twice)
--   Left / Right  : choose the outfit's name, the bag's style, its colour
--   Delete        : take an outfit out (press twice)
--   3             : hair: keep the hair you have now (normal), or bring back the hair you packed the outfit with
--   4             : keep the bag on while you ride a bike: off (normal) or on
--   9             : in gameplay, read equipped ammo and limits (VISE log: ammo-check)
--   5             : route to the nearest clothing store that sells the bags
--   Q / E, 8      : while you choose a bag you wear: turn the camera round it, change how close it is
--
-- Jason and Lucia each have their own outfits and their own bags. The bags themselves are in mods\stream\addon (obag_*)
-- and mods\textures\outfit_bag; without them (or before the game was restarted) you carry a plain backpack of the game's.

local UI = require("ui_kit")
local Draw = require("ui_kit_draw")
local Input = require("ui_kit_input")
local BodyProp = require("body_prop")
local GameUI = require("game_ui")
local WorldNav = require("world_nav")
local NpcDirector = require("npc_director")

local SLOTS = 3
local FADE = 0.35 -- seconds to black and back
local GIVE_UP = 5.0 -- seconds the clothes may take to load
local TROUBLE = 8.0 -- seconds after a shot or a hit before you can change
local RETRY = 15.0 -- seconds between tries to get saved clothes ready
local NAMES = { "Casual", "Smart", "Work", "Suit", "Night Out", "Clubbing", "Beach", "Gym", "Heist", "Robbery", "Bandit", "Stealth", "Disguise", "Biker", "Winter", "Lucky", "Spare" }
local SURE = 3.0 -- seconds the second press may take
local NO_ENTITY = string.rep("\0", 16)
local NO_ITEM = "0x0000000000000000"
local WHO = { [0x072B3FF4] = "jason", [0xD058819F] = "lucia" }

local function log(text)
    vise.log("outfit_bag: " .. text)
end
local function call(name, signature, ...)
    local ok, a = pcall(vise.native.call, name, signature, ...)
    if not ok then
        return nil, tostring(a)
    end
    return a
end
local function tell(text)
    UI.notify(text, { title = "Outfit Bag" })
end
local function load_value(key)
    local ok, v = pcall(vise.storage.get, key)
    if ok then
        return v -- false is an answer too
    end
    return nil
end
local function store(key, v)
    local ok, done = pcall(vise.storage.set, key, v)
    return ok and done ~= false
end
local function key(k)
    return vise.input.just_pressed(k) == true
end

local OPEN_KEY = load_value("key")
if type(OPEN_KEY) ~= "string" or #OPEN_KEY == 0 then
    OPEN_KEY = "F2"
end
local TRUNK_KEY = load_value("trunk_key")
if type(TRUNK_KEY) ~= "string" or #TRUNK_KEY == 0 then
    TRUNK_KEY = "B"
end

local clock = 0.0
local me = nil -- your ped
local who = nil -- "jason" or "lucia"
local bags = { jason = {}, lucia = {} } -- [place] = { name, items, live }; live = the game's own copy, this session
local change = nil -- the change going on: { slot, stage, at, coll, req }
local trouble_at, last_hp = -1e9, nil

-- ---- Outfit collections ----
local function release(coll)
    if coll then
        call("MISC::_RELEASE_OUTFIT_COLLECTION", "i32->", coll)
    end
end
local function new_collection()
    local c = call("MISC::_REQUEST_OUTFIT_COLLECTION", "->i32")
    return type(c) == "number" and c ~= -1 and c or nil
end
local function items_of(coll)
    local out = {}
    for i = 0, 1023 do
        local item, why = call("VISE::_GET_OUTFIT_COLLECTION_ITEM", "i32,i32->u64", coll, i)
        if item == nil then
            return nil, why
        end
        if item == NO_ITEM then
            break
        end
        table.insert(out, item)
    end
    return out
end
-- What you're wearing: the game's copy of it, and its pieces. The caller lets the copy go.
local function copy_worn()
    local c = new_collection()
    if not c then
        return nil, "no collection"
    end
    if call("MISC::_COPY_PED_OUTFIT_TO_COLLECTION", "h,i32->b", me, c) ~= true then
        release(c)
        return nil, "the copy was refused"
    end
    local items, why = items_of(c)
    if not items or #items == 0 then
        release(c)
        return nil, why or "the copy is empty"
    end
    return c, items
end
-- Makes the game's copy again from the saved pieces. All or nothing: a look with pieces missing could leave you
-- without a head.
local function revive(o)
    if o.live then
        return true
    end
    local c = new_collection()
    if not c then
        return false
    end
    local refused = 0
    for _, item in ipairs(o.items) do
        if call("MISC::_INSERT_OUTFIT_COLLECTION_ITEM", "i32,u64->b", c, item) ~= true then
            refused = refused + 1
        end
    end
    if o.refused ~= refused then
        log(string.format("\"%s\": %d of %d saved pieces ready", o.name, #o.items - refused, #o.items))
    end
    o.refused = refused
    if refused > 0 then
        release(c)
        return false
    end
    o.live = c
    return true
end

-- ---- Saving ----
local function save_slot(person, slot)
    local o = bags[person][slot]
    local at = person .. "_" .. slot
    if not o then
        return store(at, nil)
    end
    return store(at, { name = o.name, items = table.concat(o.items, " ") })
end
for person, bag in pairs(bags) do
    for slot = 1, SLOTS do
        local v = load_value(person .. "_" .. slot)
        if type(v) == "table" and type(v.items) == "string" then
            local items = {}
            for item in string.gmatch(v.items, "0x%x+") do
                if #item == 18 then
                    table.insert(items, item)
                end
            end
            if #items > 0 then
                bag[slot] = { name = type(v.name) == "string" and v.name or "Outfit " .. slot, items = items }
            end
        end
    end
end

-- ---- What you're doing ----
local any_trunk = load_value("any_trunk") == true -- 7 in the panel: a shut trunk will do too
local trunk = { at = false, look = 0.0, seen = -1e9, said = {} } -- at = you stand at an open trunk
local function in_vehicle()
    return call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", me, false, false, false) == true
end
local function handle(h)
    return type(h) == "string" and #h == 16 and h ~= NO_ENTITY
end
local function no_vehicle()
    if in_vehicle() then
        return false
    end
    return trunk.at or not handle(call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", me, false))
end
-- nil when you can change, or why not
local function busy()
    if not me or call("ENTITY::IS_ENTITY_DEAD", "h->b", me) == true then
        return "Not now."
    elseif not no_vehicle() then
        return "Get out of the vehicle first."
    elseif call("PED::IS_PED_SWIMMING", "h->b", me) == true then
        return "Not in the water."
    elseif call("PED::IS_PED_RAGDOLL", "h->b", me) == true or call("PED::IS_PED_FALLING", "h->b", me) == true
        or call("ENTITY::IS_ENTITY_IN_AIR", "h->b", me) == true then
        return "Get your feet on the ground first."
    elseif clock - trouble_at < TROUBLE then
        return "Not in a fight. Give it a few seconds."
    end
    return nil
end
-- Only a clear "outdoors" (0) stops you: if the game gives no answer, packing is allowed.
local function outdoors()
    return call("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", me) == 0
end

-- ---- The bag: yours, in the style and colour you choose. It waits in the trunk until you take it out ----
-- ahead, up = where its middle sits on you (metres); the straps are made for that place, after the game's own worn ones
-- seat = which of the two tried places on the spine it uses; colors = its own colours, if not the first bags'; row = its
-- place in the second picture (or in picture number `sheet`); wears = the ways it can be worn, the usual one first (none:
-- on the back); price = what it costs in the clothing store
local LEATHER, GRAIN, SPORT = { "black", "tan", "navy", "army" }, { "tan", "black", "burgundy", "cream" }, { "black", "red", "navy", "grey" }
local DECO, CROC, QUILT = { "brown", "black", "navy", "cream" }, { "black", "burgundy", "emerald", "tan" }, { "black", "burgundy", "pink", "cream" }
local STYLES = {
    lucia = {
        { id = "backpack", name = "QUILTED BACKPACK", ahead = -0.2125, up = 0.250, wears = { "back", "one" }, price = 2800 },
        { id = "weekender", name = "WEEKEND BAG", ahead = -0.248, up = 0.045, wears = { "back", "hand" }, price = 3200 },
        { id = "satchel", name = "TOP HANDLE SATCHEL", seat = "weekender", colors = GRAIN, row = 1, wears = { "back", "hand" }, price = 12000 },
        { id = "flapbag", name = "QUILTED CHAIN PURSE", seat = "weekender", colors = QUILT, row = 2, price = 6500 },
        { id = "baguette", name = "CROC BAGUETTE", seat = "weekender", colors = CROC, row = 3, price = 3800 },
        { id = "minitop", name = "MINI CROC PURSE", seat = "weekender", colors = CROC, row = 4, wears = { "back", "hand" }, price = 8500 },
        { id = "bucket", name = "BUCKET BAG", seat = "weekender", colors = GRAIN, row = 5, price = 2400 },
        { id = "hobo", name = "CRESCENT HOBO", seat = "weekender", colors = GRAIN, row = 6, price = 2900 },
        { id = "tote", name = "DECO TOTE", seat = "weekender", colors = DECO, row = 7, wears = { "back", "hand" }, price = 3400 },
        { id = "bowler", name = "DECO BOWLER", seat = "weekender", colors = DECO, row = 8, wears = { "back", "hand" }, price = 3100 },
        { id = "gymbag", name = "GYM DUFFEL", seat = "weekender", colors = SPORT, row = 9, wears = { "back", "hand" }, price = 180 },
        { id = "gymsack", name = "DRAWSTRING SACK", seat = "backpack", colors = SPORT, row = 10, wears = { "back", "one" }, price = 45 },
        { id = "sportpack", name = "SPORT BACKPACK", seat = "backpack", colors = SPORT, row = 11, wears = { "back", "one" }, price = 220 },
        { id = "kisslock", name = "KISS LOCK PURSE", seat = "weekender", colors = CROC, row = 1, sheet = 3, wears = { "hand", "back" }, price = 7800 },
        { id = "vanity", name = "VANITY CASE", seat = "weekender", colors = DECO, row = 2, sheet = 3, wears = { "hand", "back" }, price = 5200 },
        { id = "camera", name = "CAMERA BAG", seat = "weekender", colors = QUILT, row = 3, sheet = 3, wears = { "front", "back" }, price = 2300 },
        { id = "saddle", name = "SADDLE BAG", seat = "weekender", colors = GRAIN, row = 4, sheet = 3, wears = { "front", "back" }, price = 2700 },
        { id = "crescent", name = "HALF MOON BAG", seat = "weekender", colors = LEATHER, row = 5, sheet = 3, wears = { "front", "back" }, price = 1900 },
    },
    jason = {
        { id = "backpack", name = "LEATHER BACKPACK", ahead = -0.242, up = 0.310, wears = { "back", "one" }, price = 2600 },
        { id = "holdall", name = "TRAVEL HOLDALL", ahead = -0.286, up = 0.060, wears = { "back", "hand" }, price = 2900 },
        { id = "rucksack", name = "CARGO RUCKSACK", seat = "backpack", colors = LEATHER, row = 1, wears = { "back", "one" }, price = 3300 },
        { id = "daypack", name = "ROUND DAYPACK", seat = "backpack", colors = LEATHER, row = 2, wears = { "back", "one" }, price = 2100 },
        { id = "keep", name = "DECO WEEKENDER", seat = "holdall", colors = DECO, row = 3, wears = { "back", "hand" }, price = 4200 },
        { id = "sling", name = "CAMERA SLING", seat = "holdall", colors = LEATHER, row = 4, price = 1400 },
        { id = "messenger", name = "MESSENGER BAG", seat = "holdall", colors = LEATHER, row = 5, price = 1800 },
        { id = "briefcase", name = "BRIEFCASE", seat = "holdall", colors = LEATHER, row = 6, wears = { "back", "hand" }, price = 2700 },
        { id = "gymbag", name = "GYM DUFFEL", seat = "holdall", colors = SPORT, row = 7, wears = { "back", "hand" }, price = 180 },
        { id = "gymsack", name = "DRAWSTRING SACK", seat = "backpack", colors = SPORT, row = 8, wears = { "back", "one" }, price = 45 },
        { id = "sportpack", name = "SPORT BACKPACK", seat = "backpack", colors = SPORT, row = 9, wears = { "back", "one" }, price = 220 },
        { id = "chest", name = "CHEST PACK", seat = "holdall", colors = SPORT, row = 1, sheet = 3, wears = { "front", "back" }, price = 260 },
        { id = "pouch", name = "LEATHER POUCH", seat = "holdall", colors = LEATHER, row = 2, sheet = 3, wears = { "front", "back" }, price = 1200 },
        { id = "flight", name = "DECO FLIGHT BAG", seat = "holdall", colors = DECO, row = 3, sheet = 3, wears = { "back", "front", "hand" }, price = 2500 },
    },
}
local SHEET_ROWS = { [2] = { lucia = 11, jason = 9 }, [3] = { lucia = 5, jason = 3 }, [4] = { lucia = 2, jason = 2 } } -- rows in the second and third picture, and in the one of the game's own bags
local WEARS = { back = "ON THE BACK", front = "IN FRONT", one = "ON ONE SHOULDER", hand = "IN THE HAND" }
for _, list in pairs(STYLES) do -- the new ones sit where the first two were tried
    for _, s in ipairs(list) do
        for _, first in ipairs({ list[1], list[2] }) do
            if s.seat == first.id then
                s.ahead, s.up = first.ahead, first.up
            end
        end
    end
end
-- The bags' places on the spine itself (made by bags\\seats.py from the resting skeletons): first = the index of the
-- lowest spine bone, steps = metres from each spine bone to the next, bone = which of them carries the bag, and the bag's
-- place and axes in that bone's frame. So it doesn't matter how the person stands when the bag goes on.
local SEATS = {
    lucia = {
        first = 107, steps = { 0.0560, 0.0589, 0.0627, 0.0759, 0.0941, 0.0999 },
        backpack = { bone = 5, off = { -0.0979, -0.1538, -0.0000 }, axes = { { -0.00000, 0.16816, 0.98576 }, { 0.00000, 0.98576, -0.16816 }, { -1.00000, -0.00000, -0.00000 } } },
        weekender = { bone = 4, off = { -0.1491, -0.2414, -0.0000 }, axes = { { -0.00000, -0.14498, 0.98943 }, { -0.00000, 0.98943, 0.14498 }, { -1.00000, -0.00000, -0.00000 } } },
    },
    jason = {
        first = 109, steps = { 0.0594, 0.0622, 0.0678, 0.0806, 0.0992, 0.1110 },
        backpack = { bone = 5, off = { -0.1614, -0.1198, 0.0000 }, axes = { { 0.00000, 0.33861, 0.94093 }, { -0.00000, 0.94093, -0.33861 }, { -1.00000, -0.00000, 0.00000 } } },
        holdall = { bone = 4, off = { -0.2296, -0.2193, 0.0000 }, axes = { { 0.00000, -0.05966, 0.99822 }, { 0.00000, 0.99822, 0.05966 }, { -1.00000, -0.00000, 0.00000 } } },
    },
}
-- In the left hand: hand = that bone counted from the lowest spine bone, arm = metres from it to the elbow (the bone
-- before it); at = where a handle lies in it. Its axes: x along the fingers, y to the thumb, z out of the palm.
local HANDS = { lucia = { hand = 10, arm = 0.2633, at = { 0.060, 0.002, 0.027 } }, jason = { hand = 10, arm = 0.2588, at = { 0.071, 0.002, 0.030 } } }
-- a bag hanging straight down from the hand as the holding animation sets it: front outwards (collection\\tools\\grip.py)
local IN_HAND = { { -0.0499, -0.0200, -0.9986 }, { -0.9943, -0.0936, 0.0516 }, { -0.0945, 0.9954, -0.0152 } }
local PLUMP = { tote = 0.10, weekender = 0.22, holdall = 0.24, bowler = 0.16, keep = 0.24, gymbag = 0.24, satchel = 0.12 } -- hangs a little away from the leg
-- ---- Keychains ----
local CHARMS = { "none", "palm", "star", "dollar", "dice", "eightball", "bullet", "pistol", "pizza", "cassette", "dogtags", "plate", "spraycan" }
local CHARM_NAMES = { none = "NONE", palm = "PALM TREE", star = "VICE STAR", dollar = "DOLLAR", dice = "LUCKY DICE", eightball = "EIGHT BALL", bullet = "BULLET", pistol = "GOLD PISTOL",
    pizza = "PIZZA SLICE", cassette = "MIXTAPE", dogtags = "DOG TAGS", plate = "LICENSE PLATE", spraycan = "SPRAY CAN" }
-- Where they hang on each bag (left, middle, right, seen from its front), for each way to wear it (made by collection\\hooks.py from the models): x, y, z in the bag's
-- own frame, which way it faces (round the upright), how far its foot is pushed out by the bag below
local HOOKS = {
    lucia = {
        schoolbag = { back = { { 0.085, 0.174, -0.12, 3.1416, 0.17 }, { 0, 0.176, -0.12, 3.1416, 0.17 }, { -0.085, 0.174, -0.12, 3.1416, 0.17 } } },
        hiker = { back = { { 0.085, 0.175, -0.12, 3.1416, 0.14 }, { 0, 0.186, -0.12, 3.1416, 0.14 }, { -0.085, 0.184, -0.12, 3.1416, 0.14 } } },
        techpack = { back = { { 0.085, 0.196, -0.12, 3.1416, 0.26 }, { 0, 0.202, -0.12, 3.1416, 0.26 }, { -0.085, 0.187, -0.12, 3.1416, 0.26 } } },
        gympack = { back = { { 0.07, 0.142, -0.12, 3.1416, 0.36 }, { 0, 0.162, -0.12, 3.1416, 0.36 }, { -0.07, 0.144, -0.12, 3.1416, 0.36 } } },
        roundpack = { back = { { 0.085, 0.168, -0.12, 3.1416, 0.31 }, { 0, 0.174, -0.12, 3.1416, 0.31 }, { -0.085, 0.169, -0.12, 3.1416, 0.31 } } },
        boxpack = { back = { { 0.085, 0.173, -0.12, 3.1416, 0.05 }, { 0, 0.179, -0.12, 3.1416, 0.05 }, { -0.085, 0.174, -0.12, 3.1416, 0.05 } } },
        satchel = { back = { { -0.1545, -0.0014, 0.0359, -0.3, 0.08 }, { -0.0636, -0.0363, 0.0597, -0.3, 0.02 }, { 0.0312, -0.0584, 0.0835, -0.3, 0.087 } }, hand = { { -0.1, -0.0594, -0.1085, 0, 0.081 }, { 0, -0.0659, -0.1085, 0, 0.021 }, { 0.1, -0.059, -0.1085, 0, 0.086 } } },
        flapbag = { back = { { -0.1611, 0.0613, 0.0155, -0.3, 0.098 }, { -0.0727, 0.0315, 0.0383, -0.3, 0.32 }, { 0.0171, 0.0061, 0.0612, -0.3, 0.103 } } },
        baguette = { back = { { -0.1561, 0.0718, 0.0054, -0.3, 0.109 }, { -0.0586, 0.0306, 0.0209, -0.3, 0.284 }, { 0.0406, 0.0109, 0.0558, -0.3, 0.114 } } },
        minitop = { back = { { -0.1325, 0.0364, 0.0173, -0.3, 0.073 }, { -0.0763, 0.0076, 0.0325, -0.3, 0 }, { -0.0138, -0.0005, 0.0477, -0.3, 0.064 } }, hand = { { -0.064, -0.0384, -0.093, 0, 0.073 }, { 0, -0.0492, -0.093, 0, 0 }, { 0.064, -0.0385, -0.093, 0, 0.064 } } },
        bucket = { back = { { -0.1166, -0.0427, 0.0288, -0.3, 0.366 }, { -0.0808, -0.0575, 0.0436, -0.3, 0.321 }, { -0.041, -0.0674, 0.0384, -0.3, 0.376 } } },
        hobo = { back = { { -0.1221, 0.0427, -0.0026, -0.3, 0.181 }, { -0.0201, 0.0055, 0.0273, -0.3, 0.232 }, { 0.0882, -0.0234, 0.0375, -0.3, 0.182 } } },
        tote = { back = { { -0.1405, 0.0183, 0.0538, -0.3, 0.045 }, { -0.0262, -0.0165, 0.078, -0.3, 0.098 }, { 0.0885, -0.0505, 0.1023, -0.3, 0.131 } }, hand = { { -0.122, -0.0542, -0.1447, 0, 0.105 }, { 0, -0.0537, -0.1447, 0, 0.09 }, { 0.122, -0.0522, -0.1447, 0, 0.128 } } },
        bowler = { back = { { -0.1503, -0.0224, -0.008, -0.3, 0.329 }, { -0.0567, -0.0683, 0.032, -0.3, 0.083 }, { 0.0517, -0.0849, 0.0528, -0.3, 0.385 } }, hand = { { -0.1, -0.074, -0.1576, 0, 0.363 }, { 0, -0.0874, -0.1476, 0, 0.082 }, { 0.1, -0.074, -0.1576, 0, 0.363 } } },
        gymbag = { back = { { -0.091, -0.1224, -0.0321, 0, 0.066 }, { 0.0428, -0.1348, 0.0093, 0, 0.05 }, { 0.1765, -0.1233, 0.0507, 0, 0.14 } }, hand = { { -0.15, -0.113, -0.2019, 0, 0.065 }, { 0, -0.1238, -0.1919, 0, 0.05 }, { 0.15, -0.113, -0.2019, 0, 0.065 } } },
        gymsack = { back = { { -0.06, -0.0226, 0.02, 0, 0.056 }, { 0, -0.0238, 0.01, 0, 0.032 }, { 0.06, -0.0228, 0.02, 0, 0.042 } }, one = { { -0.1069, -0.0386, -0.0224, 0, 0.052 }, { -0.0487, -0.0398, -0.0401, 0, 0.032 }, { 0.0121, -0.0388, -0.0379, 0, 0.042 } } },
        sportpack = { back = { { -0.078, -0.0586, 0.09, 0, 0.048 }, { 0, -0.0594, 0.09, 0, 0.058 }, { 0.078, -0.0581, 0.09, 0, 0.102 } }, one = { { -0.1157, -0.0746, 0.0494, 0, 0.049 }, { -0.0383, -0.0754, 0.0392, 0, 0.16 }, { 0.039, -0.0741, 0.0291, 0, 0.102 } } },
        kisslock = { hand = { { -0.046, -0.0426, -0.1538, 0, 0.175 }, { 0, -0.0435, -0.1538, 0, 0.228 }, { 0.046, -0.0421, -0.1538, 0, 0.262 } }, back = { { -0.1066, 0.0239, -0.0231, -0.3, 0.175 }, { -0.0642, 0.0099, -0.0122, -0.3, 0.228 }, { -0.0211, -0.002, -0.0012, -0.3, 0.262 } } },
        vanity = { hand = { { -0.066, -0.0565, -0.0941, 0, 0 }, { 0, -0.0606, -0.0941, 0, 0 }, { 0.066, -0.0565, -0.0941, 0, 0 } }, back = { { -0.1352, 0.0102, -0.0026, -0.3, 0 }, { -0.0752, -0.0126, 0.0131, -0.3, 0 }, { -0.0127, -0.0277, 0.0288, -0.3, 0 } } },
        camera = { front = { { 0.0095, 0.4681, 0.0332, -2.758, 0.384 }, { -0.0678, 0.4396, 0.0499, -2.758, 0.354 }, { -0.1433, 0.4066, 0.0666, -2.758, 0.382 } }, back = { { -0.1492, 0.0633, 0.0164, -0.3, 0.384 }, { -0.0721, 0.0367, 0.0364, -0.3, 0.354 }, { 0.0066, 0.0149, 0.0564, -0.3, 0.377 } } },
        saddle = { front = { { -0.0017, 0.4622, 0.0215, -2.758, 0.143 }, { -0.0716, 0.4417, 0.0362, -2.758, 0.349 }, { -0.1363, 0.4082, 0.0509, -2.758, 0.255 } }, back = { { -0.1358, 0.0564, -0.0045, -0.3, 0.113 }, { -0.0713, 0.0299, 0.0228, -0.3, 0.349 }, { 0.0013, 0.0134, 0.0307, -0.3, 0.249 } } },
        crescent = { front = { { 0.039, 0.4542, 0.009, -3.268, 0.151 }, { -0.0475, 0.4521, 0.0294, -2.897, 0.253 }, { -0.1249, 0.4138, 0.0499, -2.565, 0.155 } }, back = { { -0.107, 0.0583, -0.019, -0.3, 0.151 }, { -0.0282, 0.0305, 0.0014, -0.3, 0.253 }, { 0.0525, 0.0085, 0.0219, -0.3, 0.155 } } },
        weekender = { hand = { { -0.15, -0.091, -0.2059, 0, 0.289 }, { 0, -0.1008, -0.1859, 0, 0.103 }, { 0.15, -0.091, -0.2059, 0, 0.289 } }, back = { { -0.1485, -0.0931, 0.0064, 0, 0.228 }, { -0.0207, -0.1008, 0.0669, 0, 0.116 }, { 0.119, -0.102, 0.0891, 0, 0.182 } } },
        backpack = { one = { { -0.1302, -0.0838, 0.0613, 0, 0.111 }, { -0.0383, -0.088, 0.0392, 0, 0.348 }, { 0.0562, -0.0838, 0.037, 0, 0.117 } }, back = { { -0.094, -0.0661, 0.11, 0, 0.154 }, { 0, -0.0708, 0.1, 0, 0.31 }, { 0.094, -0.0661, 0.11, 0, 0.152 } } },
    },
    jason = {
        schoolbag = { back = { { 0.085, 0.174, -0.12, 3.1416, 0.17 }, { 0, 0.176, -0.12, 3.1416, 0.17 }, { -0.085, 0.174, -0.12, 3.1416, 0.17 } } },
        hiker = { back = { { 0.085, 0.175, -0.12, 3.1416, 0.14 }, { 0, 0.186, -0.12, 3.1416, 0.14 }, { -0.085, 0.184, -0.12, 3.1416, 0.14 } } },
        techpack = { back = { { 0.085, 0.196, -0.12, 3.1416, 0.26 }, { 0, 0.202, -0.12, 3.1416, 0.26 }, { -0.085, 0.187, -0.12, 3.1416, 0.26 } } },
        gympack = { back = { { 0.07, 0.142, -0.12, 3.1416, 0.36 }, { 0, 0.162, -0.12, 3.1416, 0.36 }, { -0.07, 0.144, -0.12, 3.1416, 0.36 } } },
        roundpack = { back = { { 0.085, 0.168, -0.12, 3.1416, 0.31 }, { 0, 0.174, -0.12, 3.1416, 0.31 }, { -0.085, 0.169, -0.12, 3.1416, 0.31 } } },
        boxpack = { back = { { 0.085, 0.173, -0.12, 3.1416, 0.05 }, { 0, 0.179, -0.12, 3.1416, 0.05 }, { -0.085, 0.174, -0.12, 3.1416, 0.05 } } },
        rucksack = { back = { { -0.108, -0.0744, 0.12, 0, 0 }, { 0, -0.082, 0.12, 0, 0.175 }, { 0.108, -0.0725, 0.12, 0, 0.034 } }, one = { { -0.1495, -0.0904, 0.078, 0, 0.009 }, { -0.0424, -0.098, 0.064, 0, 0.175 }, { 0.0646, -0.0885, 0.05, 0, 0.031 } } },
        daypack = { back = { { -0.092, -0.0681, 0.1, 0, 0.009 }, { 0, -0.067, 0.1, 0, 0.046 }, { 0.092, -0.067, 0.1, 0, 0.067 } }, one = { { -0.1363, -0.0841, 0.0561, 0, 0.011 }, { -0.045, -0.083, 0.0442, 0, 0.047 }, { 0.0462, -0.083, 0.0322, 0, 0.067 } } },
        keep = { back = { { -0.2554, -0.0535, -0.0847, -0.17, 0.202 }, { -0.1068, -0.086, 0.02, -0.17, 0.082 }, { 0.0692, -0.1092, 0.0703, -0.17, 0.227 } }, hand = { { -0.152, -0.1246, -0.1923, 0, 0 }, { 0, -0.1003, -0.1623, 0, 0.082 }, { 0.152, -0.0985, -0.1923, 0, 0.239 } } },
        sling = { back = { { -0.187, 0.0562, -0.0083, -0.3, 0.42 }, { -0.0871, 0.0064, -0.0056, -0.3, 0.236 }, { 0.0066, -0.0034, 0.0544, -0.3, 0.42 } } },
        messenger = { back = { { -0.2177, 0.051, 0.0141, -0.3, 0.149 }, { -0.0952, 0.013, 0.0455, -0.3, 0.125 }, { 0.0281, -0.0224, 0.0769, -0.3, 0.2 } } },
        briefcase = { back = { { -0.2267, 0.0697, 0.0315, -0.3, 0.164 }, { -0.0942, 0.0291, 0.0625, -0.3, 0.161 }, { 0.0385, -0.011, 0.0935, -0.3, 0.167 } }, hand = { { -0.142, -0.0418, -0.0903, 0, 0.171 }, { 0, -0.0414, -0.0903, 0, 0.162 }, { 0.142, -0.0405, -0.0903, 0, 0.173 } } },
        gymbag = { back = { { -0.2224, -0.1125, -0.1126, -0.17, 0.063 }, { -0.0845, -0.1482, -0.0383, -0.17, 0.05 }, { 0.0654, -0.1631, 0.0179, -0.17, 0.142 } }, hand = { { -0.16, -0.1301, -0.2199, 0, 0.129 }, { 0, -0.142, -0.2099, 0, 0.05 }, { 0.16, -0.1314, -0.2199, 0, 0.103 } } },
        gymsack = { back = { { -0.07, -0.0723, 0.01, 0, 0.063 }, { 0, -0.0743, 0.01, 0, 0.027 }, { 0.07, -0.0731, 0.01, 0, 0.048 } }, one = { { -0.1261, -0.0883, -0.036, 0, 0.063 }, { -0.0567, -0.0903, -0.0451, 0, 0.027 }, { 0.0127, -0.0891, -0.0542, 0, 0.046 } } },
        sportpack = { back = { { -0.098, -0.0684, 0.1, 0, 0.039 }, { 0, -0.0702, 0.09, 0, 0.053 }, { 0.098, -0.0668, 0.1, 0, 0.104 } }, one = { { -0.1422, -0.0844, 0.0569, 0, 0.044 }, { -0.0463, -0.0862, 0.0342, 0, 0.053 }, { 0.0521, -0.0828, 0.0315, 0, 0.104 } } },
        chest = { front = { { 0.0542, 0.5074, 0.2793, -3.089, 0.07 }, { 0.024, 0.5009, 0.2982, -3.089, 0.132 }, { -0.0066, 0.5005, 0.3174, -3.089, 0.077 } }, back = { { 0.0185, 0.0272, 0.331, 0, 0.045 }, { 0.0497, 0.0309, 0.3131, 0, 0.129 }, { 0.081, 0.0285, 0.2952, 0, 0.142 } } },
        pouch = { front = { { -0.0426, 0.5262, 0.0442, -2.688, 0.276 }, { -0.1005, 0.4996, 0.0506, -2.688, 0.234 }, { -0.1569, 0.47, 0.057, -2.688, 0.267 } }, back = { { -0.1503, 0.075, 0.0232, -0.3, 0.275 }, { -0.0923, 0.0556, 0.0422, -0.3, 0.234 }, { -0.0333, 0.0393, 0.0611, -0.3, 0.269 } } },
        flight = { hand = { { -0.108, -0.0459, -0.079, 0, 0.322 }, { 0, -0.0436, -0.069, 0, 0.402 }, { 0.108, -0.0455, -0.079, 0, 0.303 } }, front = { { 0.0041, 0.5803, 0.0213, -2.758, 0.234 }, { -0.0913, 0.5393, 0.0525, -2.758, 0.402 }, { -0.192, 0.5006, 0.0642, -2.758, 0.305 } }, back = { { -0.1902, 0.0502, -0.0108, -0.3, 0.224 }, { -0.0938, 0.0228, 0.0307, -0.3, 0.402 }, { 0.0071, -0.0104, 0.0531, -0.3, 0.305 } } },
        holdall = { hand = { { -0.2, -0.1085, -0.1959, 0, 0.178 }, { 0, -0.1077, -0.1559, 0, 0.42 }, { 0.2, -0.1085, -0.1959, 0, 0.178 } }, back = { { -0.2774, -0.0722, -0.0971, -0.17, 0.206 }, { -0.1118, -0.1015, 0.0152, -0.17, 0.42 }, { 0.0793, -0.1334, 0.0733, -0.17, 0.231 } } },
        backpack = { one = { { -0.127, -0.0976, 0.065, 0, 0.241 }, { -0.0463, -0.0951, 0.0342, 0, 0 }, { 0.0396, -0.0976, 0.0432, 0, 0.241 } }, back = { { -0.084, -0.0816, 0.11, 0, 0.241 }, { 0, -0.0791, 0.09, 0, 0 }, { 0.084, -0.0816, 0.11, 0, 0.241 } } },
    },
}
-- The game's own backpacks swallow them, and off the soft sack they float: there they are left off
local SWALLOWS = { schoolbag = true, hiker = true, techpack = true, gympack = true, roundpack = true, boxpack = true }
-- The thick ones need a little more room than the flat ones: how much further out their foot hangs (a turn)
local THICK = { eightball = 0.19, dice = 0.12, spraycan = 0.13, bullet = 0.03, pizza = 0.02 }
local SPOTS = { "LEFT", "MIDDLE", "RIGHT" }
-- The straps we put on them come in these colours, the one that suits the bag first
local STRAPS = { "black", "grey", "navy", "brown", "tan" }
-- The game's own backpacks, the ones people there wear: made by the game when asked for, so they need no files of ours
for person in pairs(STYLES) do
    for i, b in ipairs({
        { "schoolbag", "STREET BACKPACK", "prop_am_con_bag_player_rucksack_03a", STRAPS, price = 90 },
        { "hiker", "HIKING BACKPACK", "prop_am_con_bag_player_rucksack_01a", STRAPS, price = 240 },
        { "techpack", "GAMING BACKPACK", "prop_am_cs_gamingbackpack_01a", STRAPS, price = 320 },
        { "gympack", "GYM DRAWSTRING", "prop_am_con_bag_player_rucksack_gym_01a", { "yellow" }, price = 35 },
        { "roundpack", "LEATHER DAYPACK", "prop_am_bag_player_rucksack_leather_01a", STRAPS, price = 650 },
        { "boxpack", "LEATHER BOX PACK", "prop_am_bag_player_rucksack_leather_02a", { "brown", "black", "tan", "grey", "navy" }, price = 780 },
    }) do
        table.insert(STYLES[person], { id = b[1], name = b[2], prop = b[3], seat = "game", colors = b[4], straps = true, row = i, sheet = 4, price = b.price })
    end
end
-- Their middle is at the shoulders and they look the other way round: where that is, from the first backpack's place
for person, d in pairs({ lucia = { 0, 0.1075, 0.135 }, jason = { 0, 0.112, 0.180 } }) do
    local b = SEATS[person].backpack
    local off, axes = {}, {}
    for k = 1, 3 do
        local a = b.axes[k]
        off[k] = b.off[k] + a[2] * d[2] + a[3] * d[3]
        axes[k] = { -a[1], -a[2], a[3] }
    end
    SEATS[person].game = { bone = b.bone, off = off, axes = axes }
end
local PLAIN = { model = "prop_am_backpack_01a", ahead = -0.32, up = 0.28 } -- the game's own, when ours isn't there yet
local PAINT = {
    stock = { "AS IN THE GAME", { 118, 120, 126, 1 } },
    white = { "WHITE", { 236, 232, 224, 1 } }, pink = { "PINK", { 236, 130, 165, 1 } }, red = { "RED", { 170, 24, 32, 1 } },
    yellow = { "YELLOW", { 240, 190, 40, 1 } }, army = { "ARMY GREEN", { 92, 102, 62, 1 } }, black = { "BLACK", { 34, 34, 37, 1 } },
    tan = { "TAN", { 184, 122, 72, 1 } }, burgundy = { "BURGUNDY", { 112, 28, 48, 1 } }, cream = { "CREAM", { 226, 214, 190, 1 } }, navy = { "NAVY", { 40, 56, 104, 1 } },
    grey = { "GREY", { 118, 120, 126, 1 } }, brown = { "BROWN", { 92, 62, 42, 1 } }, emerald = { "EMERALD", { 24, 108, 76, 1 } },
}
local COLORS = { lucia = { "white", "pink", "red", "yellow", "army" }, jason = { "white", "black", "red", "army", "yellow" } } -- as in the pictures
local FREE = { lucia = "pink", jason = "black" } -- the bag you start with: the first style in this colour
-- The first two of each are everybody's (they were free in 1.0.1). All others are sold in the clothing stores only: bought
-- once, yours in all its colours. With "store": false in scripts\\.data\\outfit_bag.json there are no stores and all are free.
local stock = { open = load_value("store") ~= false, owned = {}, WALLET = 0x96F2DE61, BANK = 0x545AA73A }
function stock.has(person, style)
    return style <= 2 or not stock.open or stock.owned[person][STYLES[person][style].id] == true
end
function stock.count(person)
    local n = 0
    for i = 1, #STYLES[person] do
        n = n + (stock.has(person, i) and 1 or 0)
    end
    return n
end
function stock.money(n)
    local t, k = string.format("%d", math.floor(n)), 1
    while k > 0 do
        t, k = string.gsub(t, "^(%d+)(%d%d%d)", "%1,%2")
    end
    return "$" .. t
end
function stock.balance(bucket)
    local v = call("VISE::_ADD_CASH", "u32,i64->i64", bucket, 0) -- a change of 0 only reads it
    return type(v) == "number" and v >= 0 and v or nil
end
-- Takes the money: the cash you carry, else the bank. True, or false and why
function stock.pay(price)
    local wallet, bank = stock.balance(stock.WALLET), stock.balance(stock.BANK)
    if not wallet and not bank then
        return false, "The store can't take payments right now."
    end
    local bucket = wallet and wallet >= price and stock.WALLET or bank and bank >= price and stock.BANK or nil
    if not bucket then
        return false, "You can't afford that."
    end
    local before = bucket == stock.WALLET and wallet or bank
    call("VISE::_ADD_CASH", "u32,i64->i64", bucket, -price)
    local after = stock.balance(bucket)
    log(string.format("store: paid %d from the %s: %s -> %s", price, bucket == stock.WALLET and "wallet" or "bank", tostring(before), tostring(after)))
    if after and after >= before then
        return false, "The payment didn't go through."
    end
    return true
end
function stock.keep(person)
    local ids = {}
    for id in pairs(stock.owned[person]) do
        table.insert(ids, id)
    end
    table.sort(ids)
    return store("owned_" .. person, table.concat(ids, " "))
end
-- Written down first: a bag that can't be saved is never charged for
function stock.buy(person, style)
    local s = STYLES[person][style]
    if stock.has(person, style) then
        return true
    end
    stock.owned[person][s.id] = true
    local ok, why = stock.keep(person), "It couldn't be saved, so you weren't charged."
    if ok then
        ok, why = stock.pay(s.price)
    end
    if not ok then
        stock.owned[person][s.id] = nil
        stock.keep(person)
        return false, why
    end
    log("store: " .. person .. " bought " .. s.id)
    return true
end
local mine = {} -- [person] = { on, style, color }: numbers in the lists above
local function colors_of(person, style)
    return STYLES[person][style].colors or COLORS[person]
end
-- The next one from here: what = "style" or "color"; all = also those that aren't yours (in the store)
local function step_bag(person, what, by, all)
    local m = mine[person]
    if what == "color" then
        m.color = (m.color + by - 1) % #colors_of(person, m.style) + 1
        return
    end
    local now = colors_of(person, m.style)[m.color]
    repeat
        m.style = (m.style + by - 1) % #STYLES[person] + 1
    until all or stock.has(person, m.style)
    m.color = not STYLES[person][m.style].straps and table.find(colors_of(person, m.style), now) or 1 -- straps: the ones that suit it
end
for person, first in pairs(FREE) do
    local v = load_value("bag_" .. person)
    v = type(v) == "table" and v or {}
    local m = { on = v.on == true, style = 1, color = 1, wear = WEARS[v.wear] and v.wear or nil, charms = {} }
    for i = 1, #SPOTS do
        local c = type(v.charms) == "table" and v.charms[i] or i == 3 and not v.charms and v.charm or nil
        m.charms[i] = CHARM_NAMES[c] and c or "none"
    end
    for i, s in ipairs(STYLES[person]) do
        m.style = s.id == v.style and i or m.style
    end
    stock.owned[person] = {}
    for id in string.gmatch(tostring(load_value("owned_" .. person) or ""), "%S+") do
        stock.owned[person][id] = true
    end
    if not stock.has(person, m.style) then -- not bought: back to the first one
        m.style, v.color = 1, nil
    end
    local list = colors_of(person, m.style)
    m.color = PAINT[v.color] and table.find(list, v.color) or not STYLES[person][m.style].straps and table.find(list, first) or 1
    mine[person] = m
end
-- How it is worn: as you chose, if this bag can be worn that way, else its usual way
local function wear_of(person)
    local list = STYLES[person][mine[person].style].wears
    if not list then
        return "back"
    end
    return table.find(list, mine[person].wear) and mine[person].wear or list[1]
end
local function keep_bag(person)
    local m = mine[person]
    m.changed = clock
    store("bag_" .. person, { on = m.on, style = STYLES[person][m.style].id, color = colors_of(person, m.style)[m.color], wear = m.wear, charms = { m.charms[1], m.charms[2], m.charms[3] } })
end
local function has_bag()
    return who ~= nil and mine[who].on
end

local carry = { prop = nil, hands = 0.0, name = nil, who = nil, asked = {}, next = 0.0, look = 0.0, wait = nil, tries = 0, sweep = 0.0, known = {}, old = {} }
-- The keychains, and the straps for the game's own backpacks: fetched the same way. up = how far over your head it is made,
-- so that two of the same don't get mixed up
local trinkets = {}
for i = 1, 4 do
    trinkets[i] = { prop = nil, name = nil, who = nil, asked = {}, next = 0.0, look = 0.0, wait = nil, tries = 0, sweep = 0.0, old = {}, up = 1.3 + 0.8 * i }
end
local function in_use(h)
    if carry.prop and carry.prop.obj == h then
        return true
    end
    for _, t in ipairs(trinkets) do
        if t.prop and t.prop.obj == h then
            return true
        end
    end
    return false
end
local function model_known(name)
    if not carry.known[name] then
        carry.known[name] = call("STREAMING::IS_MODEL_VALID", "u64->b", vise.mm3_64(name)) == true
    end
    return carry.known[name]
end
-- The model to wear now, and where it goes
local function bag_model()
    local m = mine[who]
    local s, wear = STYLES[who][m.style], wear_of(who)
    if s.prop then
        if model_known(s.prop) then
            return s.prop, s, "back"
        end
        return PLAIN.model, PLAIN, "back"
    end
    if wear == "hand" and clock < carry.hands then -- the hand is needed: she slings it over for now
        for _, w in ipairs(s.wears) do
            if w ~= "hand" then
                wear = w
                break
            end
        end
    end
    local color = colors_of(who, m.style)[m.color]
    for _, w in ipairs({ wear, "back" }) do
        local name = "obag_" .. who .. "_" .. s.id .. (w == "back" and "" or "_" .. w) .. "_" .. color
        if model_known(name) then
            return name, s, w
        end
    end
    return PLAIN.model, PLAIN, "back"
end
local function coords(h)
    local x, y, z
    pcall(function()
        x, y, z = vise.native.call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
    end)
    if type(x) == "number" and type(y) == "number" and type(z) == "number" then
        return x, y, z
    end
    return nil
end
local function find_bag(name, x, y, z, reach)
    for _, mission in ipairs({ true, false }) do
        local h = call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", x, y, z, reach, vise.mm3_64(name), 0, mission)
        if handle(h) and call("ENTITY::DOES_ENTITY_EXIST", "h->b", h) == true then
            return h
        end
    end
    return nil
end
local function delete_bag(h)
    call("OBJECT::DELETE_OBJECT", "buf->", buffer.fromstring(h))
end
local function drop_bag(why, c)
    local carry = c or carry
    if carry.prop then
        pcall(carry.prop.remove, carry.prop, why)
        table.insert(carry.old, { p = carry.prop, till = clock + 6.0 }) -- it deletes again what the game was slow to delete
    end
    carry.prop, carry.name, carry.who, carry.wait, carry.tries, carry.next, carry.seat = nil, nil, nil, nil, 0, 0.0, nil
end
-- The game makes an object when it likes, sometimes long after it was asked for. So: ask once its model is loaded, take
-- the one that comes, and clear away any that come later (sweep_bags).
local function fetch_bag(name, c)
    local carry = c or carry
    if clock < carry.look then
        return nil
    end
    carry.look = clock + 0.1
    for _, a in ipairs(carry.asked) do
        local h = a.name == name and find_bag(name, a.x, a.y, a.z, carry.up and 0.6 or 1.5)
        if h and not in_use(h) then
            return h
        end
    end
    if clock < carry.next then
        return nil
    end
    pcall(NpcDirector.request_model, name, 0)
    if call("STREAMING::HAS_MODEL_LOADED", "u64->b", vise.mm3_64(name)) ~= true then
        carry.wait = carry.wait or clock + 8.0
        if clock < carry.wait then
            return nil
        end
    end
    local x, y, z = coords(me)
    if x and call("VISE::_CREATE_OBJECT", "u64,v3,b->i32", vise.mm3_64(name), x, y, z + (carry.up or 1.3), false) == 1 then
        carry.tries = carry.tries + 1
        carry.next = clock + (carry.tries < 5 and 4.0 or 20.0)
        table.insert(carry.asked, { name = name, x = x, y = y, z = z + (carry.up or 1.3), t = clock })
        if carry.tries == 1 or carry.tries == 5 then
            log(string.format("bag: asked for %s (%d)", name, carry.tries))
        end
    else
        carry.next = clock + 1.0 -- the game is busy
    end
    return nil
end
local function sweep_bags(want, c)
    local carry = c or carry
    if clock < carry.sweep then
        return
    end
    carry.sweep = clock + 1.0
    local worn = carry.prop and carry.prop.obj
    for i = #carry.asked, 1, -1 do
        local a = carry.asked[i]
        local h = (worn or not want or a.name ~= carry.name) and find_bag(a.name, a.x, a.y, a.z, 0.6) or nil
        if h and h ~= worn and not in_use(h) then
            delete_bag(h)
        end
        if (h and h ~= worn) or clock - a.t > 120.0 then
            table.remove(carry.asked, i)
        end
    end
end
-- The spine bone that carries the bag: by the known index, else the run of bones with the spine's own steps
local function spine_bone(person, n)
    local seat = SEATS[person]
    local at = {}
    local function where(i)
        if at[i] == nil then
            local x, y, z
            pcall(function()
                x, y, z = vise.native.call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", me, i)
            end)
            at[i] = type(x) == "number" and type(y) == "number" and type(z) == "number" and { x, y, z } or false
        end
        return at[i]
    end
    local function off_by(first) -- metres, all steps together
        local sum = 0.0
        for i, step in ipairs(seat.steps) do
            local a, b = where(first + i - 1), where(first + i)
            if not a or not b then
                return math.huge
            end
            sum = sum + math.abs(math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2) - step)
        end
        return sum
    end
    local first, off = seat.first, off_by(seat.first)
    if off > 0.04 then
        for i = 1, 300 do
            local o = off_by(i)
            if o < off then
                first, off = i, o
            end
        end
    end
    log(string.format("bag: spine from bone %d, %.1f cm off the known one", first, off * 100))
    if off >= 0.10 then
        return nil
    end
    if n >= 10 then -- the hand: is the elbow where it should be?
        local a, b = where(first + n - 1), where(first + n)
        local d = a and b and math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2) or 9.0
        if math.abs(d - HANDS[person].arm) > 0.03 then
            log(string.format("bag: bone %d isn't the hand (%.2f m)", first + n, d))
            return nil
        end
    end
    return first + n
end
-- On your back: the library works out how it sits on the spine; the object comes from here
local function wear_bag(h, place)
    local p = carry.prop
    local ok, why = pcall(function()
        if p.model_i == 0 then
            p:choose_model()
        end
        local seat = place.id and SEATS[who][place.seat or place.id]
        if seat and carry.wear == "hand" then
            local out, axes = PLUMP[place.id] or 0.03, {}
            local up = math.sqrt(1 - out * out)
            for i, a in ipairs(IN_HAND) do -- its foot a little away from the leg
                axes[i] = { a[1], up * a[2] - out * a[3], out * a[2] + up * a[3] }
            end
            seat = { bone = HANDS[who].hand, off = HANDS[who].at, axes = axes }
        end
        local bone = seat and spine_bone(who, seat.bone)
        if bone then
            p.bone, p.want_bone = bone, bone
            p.kept_place = function()
                return seat.off, seat.axes
            end
            p.look_from = p.kept_place
            carry.seat = seat
        elseif carry.wear == "hand" then
            carry.no_hand = who -- worn another way from now on
        else -- as the library does it, by how the person stands
            local body = p:frame(me)
            if body then
                p.bone = p:kept_bone() or (p:pick_bone(me, body))
            end
        end
        call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, false)
        p:take(h)
    end)
    carry.tries, carry.wait = 0, nil
    log(ok and "bag: on you, " .. tostring(carry.name) or "bag: " .. tostring(why))
end
-- On a bike the bag can stay on (4 in the bag's screen); in anything else it comes off
local on_bike = { keep = load_value("bike") == true, known = {} } -- known[model] = true / false
local function riding_bike()
    local v = call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", me, false)
    local model = handle(v) and call("ENTITY::GET_ENTITY_MODEL", "h->u64", v) or nil
    if model == nil then
        return false
    end
    if on_bike.known[model] == nil then
        local yes = false
        for _, kind in ipairs({ "VEHICLE::IS_THIS_MODEL_A_BIKE", "VEHICLE::IS_THIS_MODEL_A_BICYCLE", "VEHICLE::IS_THIS_MODEL_A_QUADBIKE" }) do
            yes = yes or call(kind, "u64->b", model) == true
        end
        on_bike.known[model] = yes
        log("riding " .. tostring(model) .. (yes and ": a bike" or ": not a bike"))
    end
    return on_bike.known[model]
end
-- ---- Things that hang: the keychains ----
-- They hang straight down and swing like a pendulum, so every frame they are pinned again at the turn they have then.
local function mul(a, b)
    local o = {}
    for r = 1, 3 do
        o[r] = {}
        for c = 1, 3 do
            o[r][c] = a[r][1] * b[1][c] + a[r][2] * b[2][c] + a[r][3] * b[3][c]
        end
    end
    return o
end
local function flip(a)
    return { { a[1][1], a[2][1], a[3][1] }, { a[1][2], a[2][2], a[3][2] }, { a[1][3], a[2][3], a[3][3] } }
end
local function turn(a, v)
    return { a[1][1] * v[1] + a[1][2] * v[2] + a[1][3] * v[3], a[2][1] * v[1] + a[2][2] * v[2] + a[2][3] * v[3], a[3][1] * v[1] + a[3][2] * v[2] + a[3][3] * v[3] }
end
local function plus(a, b, k)
    k = k or 1
    return { a[1] + b[1] * k, a[2] + b[2] * k, a[3] + b[3] * k }
end
local function dot(a, b)
    return a[1] * b[1] + a[2] * b[2] + a[3] * b[3]
end
local function unit(a)
    local l = math.sqrt(dot(a, a))
    return l > 1e-9 and { a[1] / l, a[2] / l, a[3] / l } or { 0, 0, 1 }
end
local function cross(a, b)
    return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] }
end
-- The bone as it is now: its axes and its place, worked out from the thing pinned to it
local function bone_now(p)
    local f = p.loc and p.off_b and p:frame(p.obj)
    if not f then
        return nil
    end
    local m = mul(f.m, flip(p.loc))
    return m, plus(f.o, turn(m, p.off_b), -1)
end
-- One frame of swinging. at = where it hangs, in the bone's frame; across, out = its own right and the way its front looks,
-- in the world; least = how far its foot is kept out; long = metres from there to its middle
local function swing(p, dt, st, m, o, at, across, out, least, long)
    local top = plus(o, turn(m, at))
    if not st.d or dt > 0.12 or not st.top or dot(plus(top, st.top, -1), plus(top, st.top, -1)) > 1.0 then
        st.d, st.w, st.v = unit(plus({ 0, 0, -1 }, out, least)), { 0, 0, 0 }, { 0, 0, 0 }
    else
        local v = { (top[1] - st.top[1]) / dt, (top[2] - st.top[2]) / dt, (top[3] - st.top[3]) / dt }
        local k = dt / (dt + 0.05)
        local new = plus(st.v, plus(v, st.v, -1), k)
        local pull = { 0, 0, -9.81 }
        if dot(v, v) < 81.0 then -- not on a bike at speed
            local a = plus(new, st.v, -1)
            local size = math.sqrt(dot(a, a)) / dt
            pull = plus(pull, a, -(size > 12.0 and 12.0 / size or 1) / dt)
        end
        st.v = new
        local steps = math.max(1, math.ceil(dt * 120))
        local h = dt / steps
        for _ = 1, steps do
            local along = dot(pull, st.d)
            for i = 1, 3 do
                st.w[i] = st.w[i] + ((pull[i] - along * st.d[i]) / long - 3.2 * st.w[i]) * h
            end
            st.d = unit(plus(st.d, st.w, h))
            local by = dot(st.d, out)
            if by < least then -- against the bag
                st.d = unit(plus(st.d, out, least - by))
                local inward = dot(st.w, out)
                if inward < 0 then
                    st.w = plus(st.w, out, -1.2 * inward)
                end
            end
            st.w = plus(st.w, st.d, -dot(st.w, st.d))
        end
    end
    st.top = top
    local z = { -st.d[1], -st.d[2], -st.d[3] }
    local x = unit(plus(across, z, -dot(across, z)))
    local y = cross(z, x)
    local loc = mul(flip(m), { { x[1], y[1], z[1] }, { x[2], y[2], z[2] }, { x[3], y[3], z[3] } })
    local moved = 0
    for r = 1, 3 do
        moved = math.max(moved, math.abs(at[r] - p.off_b[r]) * 20)
        for c = 1, 3 do
            moved = math.max(moved, math.abs(loc[r][c] - p.loc[r][c]))
        end
    end
    if moved > 0.004 then
        p:pin_at(at, loc)
    end
end
-- Where a keychain hangs on the bag you have on (spot 1 to 3): place in the bag's frame, facing, push; nil if there is
-- no bag of ours
local function hook(spot)
    local w = carry.place and carry.place.id and HOOKS[carry.who] and HOOKS[carry.who][carry.place.id]
    local t = w and carry.seat and w[carry.wear]
    return t and t[spot or 2] or nil
end
local function charms_fit()
    return not SWALLOWS[STYLES[who][mine[who].style].id]
end
-- Is it really where it should be on the bag? The game puts a pinned thing a little nearer to the bone than told, the more
-- the further out it is: on the bags in front it was a centimetre, enough to sink in. So the gap is measured and made good.
local function set_right(t, c, p, m, h)
    if clock < (t.check or 0) then
        return
    end
    t.check = clock + 0.1
    local b, k = p:frame(p.obj), c:frame(c.obj)
    if not b or not k then
        return
    end
    local gap = plus(plus(b.o, turn(b.m, { h[1], h[2], h[3] })), k.o, -1)
    local size = math.sqrt(dot(gap, gap))
    if size > 0.08 then -- not in place yet
        return
    end
    t.seen = (t.seen or 0) + 1
    if t.seen == 5 or t.seen == 30 then
        local out = unit(turn(b.m, { math.sin(h[4]), -math.cos(h[4]), 0 }))
        log(string.format("keychain: %.1f mm off its place, %.1f mm of it inwards (%s, %.0f cm from the bone)", size * 1000, dot(gap, out) * 1000, t.seen == 5 and "before" or "after", math.sqrt(dot(c.off_b, c.off_b)) * 100))
    end
    if t.seen >= 5 and size > 0.0004 then
        t.fix = plus(t.fix or { 0, 0, 0 }, turn(flip(m), gap), 0.5)
        local far = math.sqrt(dot(t.fix, t.fix))
        if far > 0.05 then
            t.fix = { t.fix[1] * 0.05 / far, t.fix[2] * 0.05 / far, t.fix[3] * 0.05 / far }
        end
        t.fixes[t.spot] = t.fix
    end
end
-- One thing on the bag: name = its model or nil; at, loc = its place on the bone; h = its hook, if it swings
local function hang(t, dt, name, at, loc, h)
    local p = carry.prop
    if t.prop and (not name or not at or t.name ~= name or t.on ~= p or t.prop.stage == "given_up") then
        drop_bag("another one", t)
    end
    if not name or not at then
        return
    end
    if not t.prop then
        t.name, t.who, t.on, t.swing = name, who, p, nil
        t.spot = carry.place.id .. carry.wear -- the gap is the same each time on the same bag
        t.fixes = t.fixes or {}
        t.fix, t.seen, t.check = t.fixes[t.spot], nil, nil
        t.prop = BodyProp.new({ models = { name }, storage_key = "bag_fit", place_key = "bag_place_charm", log = function(x) log("on the bag: " .. x) end })
        t.prop.next_spawn = math.huge
    end
    local c = t.prop
    c:update(dt, true, me)
    if not c.obj then
        local got = fetch_bag(name, t)
        if got then
            local ok, why = pcall(function()
                if c.model_i == 0 then
                    c:choose_model()
                end
                c.bone, c.want_bone = p.bone, p.bone
                c.kept_place = function()
                    return at, loc
                end
                c.look_from = c.kept_place
                call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", got, false)
                c:take(got)
            end)
            t.tries, t.wait = 0, nil
            log(ok and "on the bag: " .. name or "on the bag: " .. tostring(why))
        end
        return
    end
    if h and c.stage == "worn" then
        pcall(function()
            local m, o = bone_now(p)
            if m then
                t.swing = t.swing or {}
                local cy, sy = math.cos(h[4]), math.sin(h[4])
                local b = mul(m, p.loc)
                set_right(t, c, p, m, h)
                at = t.fix and plus(at, t.fix) or at
                swing(c, dt, t.swing, m, o, at, turn(b, { cy, sy, 0 }), unit(turn(b, { sy, -cy, 0 })), math.sin(math.min(0.45, h[5] + (THICK[string.sub(name, 12)] or 0))), 0.065)
            end
        end)
    end
end
local function charm_tick(dt)
    local p = carry.prop
    local on = p and p.stage == "worn" and p.loc and p.off_b
    for i = 1, #SPOTS do
        local want, h = mine[who].charms[i], on and hook(i)
        local name = want ~= "none" and "obag_charm_" .. want or nil
        if name and (not charms_fit() or not model_known(name)) then
            name = nil
        end
        if h and name then
            local cy, sy = math.cos(h[4]), math.sin(h[4])
            hang(trinkets[i], dt, name, plus(p.off_b, turn(p.loc, { h[1], h[2], h[3] })), mul(p.loc, { { cy, -sy, 0 }, { sy, cy, 0 }, { 0, 0, 1 } }), h)
        elseif on or not name then
            hang(trinkets[i], dt, nil)
        end
    end
    -- the straps of the game's own backpacks don't show when you wear one, so they get a pair of ours
    -- (the sack: yellow cords)
    local seat = SEATS[who].backpack
    local style = STYLES[who][mine[who].style]
    local straps = nil
    if on and carry.seat and style.prop and style.prop == carry.name then
        local all = "obag_" .. who .. (carry.place.id == "gympack" and "_cords_" or "_harness_")
        straps = all .. style.colors[mine[who].color]
        if not model_known(straps) then -- new files need a restart of the game
            straps = all .. "black"
        end
    end
    hang(trinkets[4], dt, straps and model_known(straps) and straps or nil, seat.off, seat.axes)
end
-- ---- The hand that holds the bag ----
-- A left arm that hangs still with a closed fist, as with a briefcase (obag_grip.zcd), laid over whatever the body does.
-- Only the arm may follow it. The game has several masks for that; which one it honours can only be seen in the game. So each
-- is first played at a tenth of its strength while you stand still, and the OTHER arm is watched: if that goes anywhere, the
-- way is no good. Only a way that leaves it alone closes the hand for real, and it stays watched. What was found is kept
-- The game has two places for an animation: one takes the walk's place, the other lies over it. secondary_flags = 1 picks
-- the second one (the "secondary" option alone does not: up to 4.6 the walk was replaced, hence the frozen body).
-- If the game goes down during a try, that way is out. "None is any good" only counts until the next start (up to 4.13 it was
-- kept as 0, and a paused game was enough to get there).
local ARM = "grip_l_hand_and_arm_no-clavicle_wh_only_filter"
local HOLD = { dict = "obag_grip", lucia = "hold_lucia", jason = "hold_jason", ways = {
    { filter = ARM }, { filter = "bonemask_armonly_l" }, { filter = ARM, flags = 16 }, { filter = "lefthand_fingers_filter" } } }
local grip = { ped = nil, person = nil, clip = nil, way = 1, stage = "open", look = 0.0, wait = 0.0, bad = {}, seen = {}, tries = 0, off = false, known = false, left = nil, right = {} }
grip.kept = load_value("grip_47")
if HOLD.ways[grip.kept] then
    grip.way, grip.known = grip.kept, true
end
-- Which way is in use is written down until it has gone well. One that has (kept) is not written down any more: the game
-- also ends without a word when you close it with the bag in hand, and that is no reason to give it up
function grip.mark(way)
    if grip.marked ~= way then
        grip.marked = way
        store("grip_try", way)
    end
end
grip.marked = load_value("grip_try") or 0
if HOLD.ways[grip.marked] and grip.marked == grip.kept then
    grip.mark(0)
elseif HOLD.ways[grip.marked] then
    local fell = grip.marked
    log("grip: the game stopped while way " .. fell .. " was in use, so it is not used again")
    grip.fell = load_value("grip_fell") or {}
    grip.fell[tostring(fell)] = true
    store("grip_fell", grip.fell)
    grip.mark(0)
end
for i = #HOLD.ways, 1, -1 do
    if (grip.fell or load_value("grip_fell") or {})[tostring(i)] then
        grip.bad[i], grip.seen[i] = true, true
    elseif not grip.known then
        grip.way = i
    end
end
if not grip.known and not grip.seen[2] then
    grip.way = 2 -- the one that works in the game as it is now
end
if grip.seen[grip.way] then
    grip.off = true
end
function grip.let_go()
    if grip.ped then
        if call("ENTITY::DOES_ENTITY_EXIST", "h->b", grip.ped) == true then
            pcall(vise.anim.stop, grip.ped, HOLD.dict, grip.clip, 4.0)
            grip.left = { ped = grip.ped, clip = grip.clip, t = clock + 1.0, n = 3 }
        end
        grip.ped, grip.person, grip.clip = nil, nil, nil
    end
    grip.stage, grip.log = "open", nil
    grip.mark(0)
end
-- Things the arm is needed for, or that move the whole body
local function arm_busy()
    for _, name in ipairs({ "IS_PED_RAGDOLL", "IS_PED_FALLING", "IS_PED_JUMPING", "IS_PED_CLIMBING", "IS_PED_VAULTING", "_IS_PED_CLIMBING_LADDER", "IS_PED_SWIMMING", "IS_PED_IN_MELEE_COMBAT", "IS_PED_GETTING_INTO_A_VEHICLE" }) do
        if call("PED::" .. name, "h->b", me) == true then
            return true
        end
    end
    return false
end
local function bone_place(i)
    local x, y, z
    pcall(function()
        x, y, z = vise.native.call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", me, i)
    end)
    return type(x) == "number" and type(y) == "number" and type(z) == "number" and { x, y, z } or nil
end
local function apart(a, b)
    return math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2)
end
-- Places are only so exact, far out on the map
function grip.noise(a)
    return 0.0003 + 2 * 2 ^ (math.floor(math.log(math.max(math.abs(a[1]), math.abs(a[2]), 1), 2)) - 23)
end
-- The right hand: its number changes with the hair, so it is found by the arm's lengths, the same as the left one's
function grip.other(bone)
    local up, low, hand = bone_place(bone - 2), bone_place(bone - 1), bone_place(bone)
    if not up or not low or not hand then
        return nil
    end
    local l1, l2, ok = apart(up, low), apart(low, hand), 0.0015 + 2 * grip.noise(hand)
    local function fits(a, b, c)
        return a and b and c and math.abs(apart(a, b) - l1) < ok and math.abs(apart(b, c) - l2) < ok
    end
    local r = grip.right[who]
    if r and fits(bone_place(r - 2), bone_place(r - 1), bone_place(r)) then
        return r
    end
    grip.right[who] = nil
    if l1 < 0.1 or l2 < 0.1 or clock < (grip.again or 0) then
        return nil
    end
    grip.again = clock + 5.0
    local a, b = bone_place(bone + 188), bone_place(bone + 189)
    for i = bone + 190, bone + 250 do
        local c = bone_place(i)
        if fits(a, b, c) and apart(a, up) > 0.15 then
            grip.right[who] = i
            log("grip: the right hand is bone " .. i)
            return i
        end
        a, b = b, c
    end
    return nil
end
-- One look at the body: fingertip to wrist, then the other hand to hip and to spine, then foot to hip
function grip.pose(bone)
    local r = grip.other(bone)
    local hand, tip, hip, spine, foot, other = bone_place(bone), bone_place(bone + 17), bone_place(1), bone_place(bone - 4), bone_place(4), r and bone_place(r)
    if not (hand and tip and hip and spine and foot and other) then
        return nil
    end
    return { apart(hand, tip), apart(other, hip), apart(other, spine), apart(foot, hip), t = clock, noise = grip.noise(hand) }
end
-- The middle and the spread of what was seen since then
function grip.sum(list, since)
    local mid, wide, n = { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, 0
    local low, high = { 9, 9, 9, 9 }, { -9, -9, -9, -9 }
    for _, p in ipairs(list) do
        if p.t >= since then
            n = n + 1
            for i = 1, 4 do
                mid[i], low[i], high[i] = mid[i] + p[i], math.min(low[i], p[i]), math.max(high[i], p[i])
            end
        end
    end
    for i = 1, 4 do
        mid[i], wide[i] = mid[i] / math.max(1, n), high[i] - low[i]
    end
    return mid, wide, n
end
function grip.play(weight)
    local w = HOLD.ways[grip.way]
    local clip = HOLD[who]
    if grip.kept ~= grip.way then
        grip.mark(grip.way)
    end
    local ok, got = pcall(vise.anim.play, me, HOLD.dict, clip, { loop = true, secondary = true, movable = true, duration_ms = -1, weight = weight, secondary_flags = 1,
        flags = w.flags, filter = w.filter, blend_in = 0.25, blend_out = 0.25 })
    local status = ok and type(got) == "table" and got.status or tostring(got)
    grip.ped, grip.person, grip.clip, grip.sent, grip.status = me, who, clip, clock, status
    if status ~= grip.said then
        grip.said = status
        log("grip: " .. status .. ", way " .. grip.way)
    end
end
-- This way is done with (bad: it moves the body; else it does nothing). On to the next one; after the last one it is over
function grip.next(bad, why)
    log(string.format("grip: way %d %s", grip.way, why))
    if bad then
        grip.bad[grip.way] = true
    end
    grip.seen[grip.way] = true
    grip.let_go()
    grip.known, grip.strikes, grip.look = false, 0, clock + 0.8
    for i = 1, #HOLD.ways do
        if not grip.seen[i] then
            grip.way = i
            return
        end
    end
    local any = next(grip.bad) ~= nil
    grip.tries = grip.tries + 1
    if any or grip.tries >= 3 then
        grip.off = true
        log("grip: no way is any good, so the hand stays open and the body free")
        return
    end
    log("grip: the hand did not move at all. A new animation needs a restart of the game")
    for i = #HOLD.ways, 1, -1 do
        grip.seen[i] = grip.bad[i]
        grip.way = grip.seen[i] and grip.way or i
    end
    grip.look = clock + 30.0
end
-- Did it stop when it was told to?
function grip.gone()
    local l = grip.left
    if l and l.ped == grip.ped and l.clip == grip.clip then
        grip.left = nil
    elseif l and clock >= l.t then
        l.n, l.t = l.n - 1, clock + 1.0
        if l.n < 0 or call("ENTITY::DOES_ENTITY_EXIST", "h->b", l.ped) ~= true
            or call("ENTITY::IS_ENTITY_PLAYING_ANIM", "h,u32,u32,i32->b", l.ped, vise.joaat(HOLD.dict), vise.joaat(l.clip), 1) ~= true then
            grip.left = nil
        else
            pcall(vise.anim.stop, l.ped, HOLD.dict, l.clip, 4.0)
        end
    end
end
-- Trying a way: how the body is without it, then with a tenth of it
function grip.try(p, x, y, z)
    local at = grip.at
    if grip.stage == "open" or not at or apart(at, { x, y, z }) > 0.03 then -- only while you stand still
        local again = grip.ped ~= nil
        grip.let_go()
        grip.stage, grip.at, grip.log, grip.from = "before", { x, y, z }, {}, clock + (again and 0.8 or 0.2)
        return
    end
    if clock >= grip.from then
        table.insert(grip.log, p)
    end
    if grip.stage == "before" then
        if clock < grip.from + 0.7 then
            return
        end
        local mid, wide = grip.sum(grip.log, grip.from)
        if math.max(wide[1], wide[2], wide[3], wide[4]) > 0.012 then -- in the middle of a gesture
            grip.log, grip.from = {}, clock
            return
        end
        grip.was, grip.wide = mid, wide
        grip.stage = "faint"
        grip.play(0.1)
        return
    end
    if grip.stage == "faint" then
        if math.abs(p[1] - grip.was[1]) > 0.0025 or math.abs(p[2] - grip.was[2]) > 0.03 then -- it does something
            grip.stage, grip.acts = "look", clock
        elseif clock - grip.sent > (grip.status == "queued" and 5.0 or 2.5) then
            grip.next(false, "does nothing")
        end
        return
    end
    if clock < grip.acts + 0.9 then
        return
    end
    local mid = grip.sum(grip.log, grip.acts + 0.5)
    local off = 0
    for i = 2, 4 do
        off = math.max(off, math.abs(mid[i] - grip.was[i]))
    end
    if off > 0.015 then
        grip.strikes = (grip.strikes or 0) + 1
        if grip.strikes >= 2 then
            grip.next(true, string.format("pulls at the body (%.1f cm at a tenth)", off * 100))
        else -- a gesture can look like that: once more
            grip.let_go()
        end
        return
    end
    if math.abs(mid[1] - grip.was[1]) < 0.0015 then
        grip.next(false, "leaves the hand open")
        return
    end
    log(string.format("grip: way %d leaves the body alone (%.1f mm at a tenth), closing the hand", grip.way, off * 1000))
    grip.known, grip.first = true, true
    grip.play(1.0)
    grip.stage, grip.log, grip.held, grip.checked = "held", {}, clock, false
end
-- Holding: the other arm and the legs must go on living
function grip.watch(p, x, y, z)
    table.insert(grip.log, p)
    while grip.log[1].t < clock - 1.6 do
        table.remove(grip.log, 1)
    end
    if clock < grip.held + 0.5 then
        return
    end
    local mid, wide, n = grip.sum(grip.log, math.max(clock - 1.5, grip.held + 0.5))
    if n >= 12 and wide[2] <= p.noise and wide[3] <= p.noise and wide[4] <= p.noise then
        -- the hold, or the game itself (paused, a camera, a scene)? Let go and see whether the body moves again
        local way = string.format("(%.2f mm)", wide[2] * 1000)
        grip.let_go()
        grip.thaw = { p = p, t = clock, way = way }
        return
    end
    if grip.first and grip.was and clock < grip.held + 1.5 and apart(grip.at, { x, y, z }) < 0.03 then
        local off = math.max(math.abs(mid[2] - grip.was[2]), math.abs(mid[3] - grip.was[3]))
        if n >= 5 and off > 0.08 then
            grip.next(true, string.format("moves the other arm (%.0f cm)", off * 100))
            return
        end
    end
    if not grip.checked and clock > grip.held + 3.0 then
        grip.checked, grip.first = true, false
        if grip.kept ~= grip.way then
            grip.kept = grip.way
            store("grip_47", grip.way)
        end
        grip.mark(0)
        log(string.format("grip: the hand is closed (fingertip %.1f cm from the wrist) and the body moves, way %d", mid[1] * 100, grip.way))
    end
end
-- The body stood still while the hand was closed, and now the hand is open: does it move?
function grip.thawing(p)
    local th = grip.thaw
    if apart({ p[2], p[3], p[4] }, { th.p[2], th.p[3], th.p[4] }) <= 2 * p.noise then
        th.long = th.long or clock > th.t + 1.0
        return true
    end
    grip.thaw = nil
    if th.long then -- it stayed still without the hold too: not the hold's doing
        log("grip: the body stood still by itself " .. th.way .. ", the hand closes again")
        return false
    end
    if grip.kept ~= grip.way then
        grip.next(true, "freezes the body " .. th.way)
        return true
    end
    grip.frozen = (grip.frozen or 0) + 1
    log(string.format("grip: the body stood still while way %d was held %s, time %d", grip.way, th.way, grip.frozen))
    if grip.frozen >= 3 then
        grip.off = true
        log("grip: the hand stays open until the next start")
        return true
    end
    return false
end
function grip.tick()
    grip.gone()
    if type(vise.anim) ~= "table" or not vise.anim.play or not vise.anim.stop then
        return
    end
    if grip.ped and (not me or grip.ped ~= me or grip.person ~= who) then
        grip.let_go()
    end
    if clock < grip.look then
        return
    end
    grip.look = clock + 0.1
    local p = carry.prop
    local want = who ~= nil and me ~= nil and carry.wear == "hand" and carry.who == who and carry.seat ~= nil and p ~= nil and p.stage == "worn" and p.bone ~= nil
    if grip.off then
        return
    end
    local x, y, z = nil, nil, nil
    if want and not arm_busy() then
        x, y, z = coords(me)
    end
    if not x or grip.at_car(x, y, z) then
        grip.let_go()
        return
    end
    local pose = grip.pose(p.bone)
    if not pose then -- the other arm can't be watched: then rather an open hand
        grip.let_go()
        if not grip.blind then
            grip.blind = true
            log("grip: the other arm can't be found, the hand stays open")
        end
        return
    end
    if grip.thaw and grip.thawing(pose) then
        return
    end
    if not grip.known then
        grip.try(pose, x, y, z)
        return
    end
    if grip.stage ~= "held" then
        grip.play(1.0)
        grip.stage, grip.log, grip.held, grip.checked = "held", {}, clock, false
        return
    end
    -- did something stop it?
    if clock - grip.sent > 1.0 and clock >= grip.wait and call("ENTITY::IS_ENTITY_PLAYING_ANIM", "h,u32,u32,i32->b", me, vise.joaat(HOLD.dict), vise.joaat(grip.clip), 1) == false then
        grip.again_n = (grip.again_n or 0) + 1
        grip.wait = clock + (grip.again_n > 5 and 10.0 or 1.0)
        grip.play(1.0)
        grip.log, grip.held, grip.first = {}, clock, false
        return
    end
    grip.watch(pose, x, y, z)
end
-- The bag in the closed hand hangs straight down, its length the way you face. How the arm really hangs is looked at for two
-- seconds, then the bag is set once (every frame made it shake). Later only if it is clearly off, as after another walk.
local level = {}
local function level_tick()
    local p, seat = carry.prop, carry.seat
    if carry.wear ~= "hand" or not seat or not p or p.stage ~= "worn" or grip.stage ~= "held" or clock < (grip.held or 0) + 0.6 then
        level.n = nil
        return
    end
    if level.prop ~= p then
        level.prop, level.done, level.n, level.go = p, false, nil, nil
    end
    if level.go then -- on its way to the new place: gently, not in one jump
        local g = level.go
        local t = math.min(1, (clock - g.at) / 0.6)
        t = t * t * (3 - 2 * t)
        local a, b = {}, {}
        for i = 1, 3 do
            a[i], b[i] = g.from[i][1] + (g.to[i][1] - g.from[i][1]) * t, g.from[i][3] + (g.to[i][3] - g.from[i][3]) * t
        end
        b = unit(b)
        a = unit(plus(a, b, -dot(a, b)))
        local c = cross(b, a)
        seat.axes = { { a[1], c[1], b[1] }, { a[2], c[2], b[2] }, { a[3], c[3], b[3] } }
        p:pin_at(seat.off, seat.axes)
        if t >= 1 then
            level.go = nil
        end
        return
    end
    local m, body = bone_now(p), p:frame(me)
    local f = body and { body.m[1][2], body.m[2][2], 0 }
    if not m or not f or dot(f, f) < 0.25 then
        return
    end
    if not level.n then
        level.n, level.from, level.x, level.z = 0, clock, { 0, 0, 0 }, { 0, 0, 0 }
    end
    f = unit(f)
    local to = flip(m)
    level.n, level.x, level.z = level.n + 1, plus(level.x, turn(to, { -f[1], -f[2], 0 })), plus(level.z, turn(to, { 0, 0, 1 }))
    if clock - level.from < 2.0 or level.n < 20 then
        return
    end
    local z = unit(level.z)
    local x = unit(plus(level.x, z, -dot(level.x, z)))
    local y = cross(z, x)
    level.n = nil
    local out = PLUMP[carry.place.id] or 0.03
    local up = math.sqrt(1 - out * out)
    local loc, off, far = {}, 0, 0
    for i = 1, 3 do
        loc[i] = { x[i], up * y[i] - out * z[i], out * y[i] + up * z[i] }
        off = off + dot(loc[i], p.loc[i])
        far = far + x[i] * IN_HAND[i][1] + y[i] * IN_HAND[i][2] + z[i] * IN_HAND[i][3]
    end
    local function degrees(t)
        return math.deg(math.acos(math.max(-1, math.min(1, (t - 1) / 2))))
    end
    off, far = degrees(off), degrees(far)
    if far > 40 then -- not an arm that hangs
        if not level.said then
            level.said = true
            log(string.format("hand: the arm is %.0f degrees from where it should hang, the bag stays as it is", far))
        end
        return
    end
    if off > (level.done and 6 or 1.5) then
        level.go = { from = p.loc, to = loc, at = clock }
        log(string.format("hand: the bag was %.1f degrees off, now it hangs straight", off))
    end
    level.done = true
end
local function carry_tick(dt)
    local want = who ~= nil and me ~= nil and mine[who].on and (not in_vehicle() or (on_bike.keep and riding_bike())) and call("ENTITY::IS_ENTITY_DEAD", "h->b", me) ~= true
    sweep_bags(want)
    for _, t in ipairs(trinkets) do
        sweep_bags(want and t.name ~= nil, t)
    end
    for _, c in ipairs({ carry, table.unpack(trinkets) }) do
        for i = #c.old, 1, -1 do
            local o = c.old[i]
            pcall(o.p.update, o.p, dt, false, me)
            if clock > o.till then
                table.remove(c.old, i)
            end
        end
    end
    if not want then
        for _, t in ipairs(trinkets) do
            if t.prop then
                drop_bag("not now", t)
            end
        end
        if carry.prop then
            drop_bag("not now")
        end
        return
    end
    if wear_of(who) == "hand" and (carry.no_hand == who or in_vehicle() or call("WEAPON::IS_PED_ARMED", "h,i32->b", me, 7) == true) then
        carry.hands = clock + 2.0
    end
    local name, place, wear = bag_model()
    if carry.prop and carry.name ~= name and carry.who == who and clock - (mine[who].changed or -1e9) < 0.35 then
        name, place, wear = carry.name, carry.place or place, carry.wear or wear -- still choosing: the one you have stays on
    end
    if carry.prop and (carry.name ~= name or carry.who ~= who or carry.prop.stage == "given_up") then
        drop_bag("another one")
    end
    if not carry.prop then
        carry.name, carry.who, carry.place, carry.wear = name, who, place, wear
        carry.prop = BodyProp.new({ models = { name }, forward = place.ahead, height = place.up, storage_key = "bag_fit",
            place_key = "bag_place_" .. who .. "_" .. (place.id or "plain"), log = function(t) log("bag: " .. t) end })
        carry.prop.next_spawn = math.huge -- it never asks for one itself
        if place == PLAIN and not carry.told then
            carry.told = true
            log("bag: our own models aren't loaded: a plain backpack until the game is restarted")
            tell("Bags missing? Restart the game once, or run Install.cmd again.")
        end
    end
    carry.prop:update(dt, true, me)
    if not carry.prop.obj then
        local h = fetch_bag(name)
        if h then
            wear_bag(h, place)
        end
    end
    local ok, why = pcall(level_tick)
    if not ok and not level.broken then
        level.broken = true
        log("hand: " .. tostring(why))
    end
    charm_tick(dt)
end

-- ---- The trunk ----
local TRUNK = 5 -- its door number
local REACH, BESIDE = 1.4, 1.25 -- metres past the car's end, and to either side of its middle, that you may stand
-- How far from its middle a car ends, behind and in front: its outermost parts (lights, bumper, plate). Read once for
-- each model.
local sizes = {}
local function ends_of(car, cx, cy, fx, fy)
    local model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", car)
    if model ~= nil and sizes[model] then
        return sizes[model]
    end
    local far, nose, missing = 0.0, 0.0, 0
    for i = 0, 399 do
        local x, y, z
        pcall(function()
            x, y, z = vise.native.call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", car, i)
        end)
        if type(x) ~= "number" or type(y) ~= "number" or (x == 0 and y == 0 and z == 0) then
            missing = missing + 1
            if missing >= 8 then
                break
            end
        else
            missing = 0
            local back = -((x - cx) * fx + (y - cy) * fy)
            if back < 8.0 then
                far = math.max(far, back)
            end
            if back > -8.0 then
                nose = math.max(nose, -back)
            end
        end
    end
    local size = { back = far >= 1.2 and far or 2.3, front = nose >= 1.2 and nose or 2.3 } -- no answer: an ordinary car
    log(string.format("trunk: this car ends %.2f m behind its middle and %.2f m in front%s", size.back, size.front, far >= 1.2 and nose >= 1.2 and "" or " (a guess)"))
    if model ~= nil then
        sizes[model] = size
    end
    return size
end
-- Some cars have the trunk in front, with the engine behind you. It has the same door number there (a bonnet has
-- another), but the game doesn't say at which end it is. So: the end you stand at when it opens is the trunk's, for
-- every car of that model. Until one was seen opening, an open trunk counts from both ends.
local other_end = { car = nil, at = -1e9, seen = -1e9 } -- how long you have stood at the end that shouldn't have it
local trunk_end = {} -- [model] = "back" / "front"
local shut_at = { car = nil, side = nil, at = -1e9 } -- the last time you stood at a shut one
-- The native getter reads the same vehicle-extension inventory ID and GUID as
-- INVENTORY::_SET_ITEM_FOR_ENTITY writes (VISE 1.0.2.1 ECS notes, +0x1030..+0x1040).
-- Neither the last driven vehicle nor a mission entity proves ownership.
function trunk.owned(car)
    if not handle(car) or call("ENTITY::DOES_ENTITY_EXIST", "h->b", car) ~= true then
        return false
    end
    local ok, owned = pcall(function()
        local a, b = buffer.create(64), buffer.create(64)
        vise.native.call("ENTITY::_GET_INFO_FOR_ITEM_ON_ENTITY", "h,buf,buf->", car, a, b)
        -- The getter's pointer order is not documented. Identify the owner output
        -- by its exact story inventory ID, never by the active character.
        local function owner(out)
            local id = buffer.readu32(out, 0)
            if (id == 0xC0000002 or id == 0xC0000003)
                and buffer.readu32(out, 4) == 0 and buffer.readu32(out, 8) == 0
                and buffer.readu32(out, 12) == 0 then return id end
        end
        local first, second = owner(a), owner(b)
        if (first == nil) == (second == nil) then return false end
        local id, guid = first or second, first and b or a
        local function verify(swapped)
            -- Script GUIDs and the extension's two packed qwords use different
            -- word orders. Accept only a live, matching inventory record.
            local key, record = buffer.create(64), buffer.create(256)
            for i = 0, 3 do
                local word = swapped and (i % 2 == 0 and i + 1 or i - 1) or i
                buffer.writeu32(key, i * 4, buffer.readu32(guid, word * 4))
            end
            if buffer.readu32(key, 0) ~= 0x80000000 then return false end
            if buffer.readu32(key, 8) == 0 and buffer.readu32(key, 12) == 0 then return false end
            if vise.native.call("INVENTORY::INVENTORY_GET_INVENTORY_ITEM",
                "i32,buf,buf,b->b", id - 4294967296, key, record, false) ~= true then return false end
            for i = 0, 3 do
                if buffer.readu32(key, i * 4) ~= buffer.readu32(record, i * 4) then return false end
            end
            return buffer.readu32(record, 16) ~= 0
        end
        return verify(false) or verify(true)
    end)
    if not ok and not trunk.said.ownership then
        trunk.said.ownership = true
        log("trunk: ownership check unavailable; refusing unverified vehicles: " .. tostring(owned))
    end
    return ok and owned == true
end
function trunk.select(car, place, rim)
    if not trunk.owned(car) then
        if trunk.car == car then
            trunk.at, trunk.car, trunk.seen = false, nil, -1e9
        end
        return false
    end
    trunk.car, trunk.offset = car, place == "back" and -rim or rim
    return true
end
local function at_trunk(car)
    if not handle(car) or call("ENTITY::DOES_ENTITY_EXIST", "h->b", car) ~= true then
        return false
    end
    local fx, fy
    pcall(function()
        fx, fy = vise.native.call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", car)
    end)
    local cx, cy, cz = coords(car)
    local mx, my, mz = coords(me)
    if type(fx) ~= "number" or type(fy) ~= "number" or not cx or not mx then
        return false
    end
    local dx, dy = mx - cx, my - cy
    local flat = math.sqrt(fx * fx + fy * fy) -- shorter on a slope
    if flat < 0.3 or dx * dx + dy * dy > 100 or math.abs(cz - mz) > 2.5 then
        return false
    end
    fx, fy = fx / flat, fy / flat
    local back, side = -(dx * fx + dy * fy), math.abs(dx * fy - dy * fx)
    local place = back > 0 and "back" or "front"
    back = math.abs(back)
    if back < 0.6 or side > BESIDE then
        return false
    end
    local rim = ends_of(car, cx, cy, fx, fy)[place]
    if back < rim - 0.7 or back > rim + REACH then
        return false
    end
    local open, why = call("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO", "h,i32->f32", car, TRUNK)
    local text = type(open) == "number" and (open > 0.15 and "open" or "shut") or "no answer: " .. tostring(why)
    if not trunk.said[text] then
        trunk.said[text] = true
        log("trunk: " .. text .. (type(open) == "number" and string.format(" (%.2f)", open) or ""))
    end
    if any_trunk then
        return trunk.select(car, place, rim)
    elseif type(open) ~= "number" then
        return place == "back" and trunk.select(car, place, rim) -- no answer: standing behind it is enough
    end
    local model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", car)
    if open <= 0.15 then
        shut_at.car, shut_at.side, shut_at.at = car, place, clock
        return false
    end
    if model == nil then
        return trunk.select(car, place, rim)
    end
    if shut_at.car == car and shut_at.side == place and clock - shut_at.at < 1.0 and trunk_end[model] ~= place then
        trunk_end[model] = place
        log("trunk: this car has it at the " .. place)
    end
    if trunk_end[model] == nil or trunk_end[model] == place then
        return trunk.select(car, place, rim)
    end
    -- What was learned may be wrong (the lid moved while you walked past, say). Wait there with it open, and it is believed.
    if other_end.car ~= car or clock - other_end.seen > 0.6 then
        other_end.car, other_end.at = car, clock
    end
    other_end.seen = clock
    if clock - other_end.at < 1.5 then
        return false
    end
    trunk_end[model] = nil
    log("trunk: not sure any more at which end this car has it")
    return trunk.select(car, place, rim)
end
-- The car next to you, for when you haven't driven since the game started. GET_CLOSEST_VEHICLE crashed inside the game
-- while a save was loading, and the loading hung. So: only in play (tick sees to that), on foot, nearly still, twice a
-- second, and never again until the next start once it has failed.
local near = { car = nil, cars = {}, next = 0.0, off = false }
-- The game's own list of the cars around you (up to 32). It has the parked cars of other people too, which
-- GET_CLOSEST_VEHICLE leaves out. The list lives until the next frame, so it is copied at once.
-- As laid out in VISE's docs: +8 how many, +16 the size of one (16), from +40 the cars.
function near.all(x, y, z)
    if near.no_list then
        return nil
    end
    local ok, cars, why = pcall(function()
        local out = buffer.create(64)
        vise.native.call("PED::GET_PED_NEARBY_VEHICLES", "h,buf->", me, out)
        local at = buffer.readu32(out, 0) + buffer.readu32(out, 4) * 4294967296
        if at < 65536 then
            return {} -- no list now
        end
        local head = vise.memory.read(at, 40)
        if not head then
            return nil, "it can't be read"
        end
        local n, size = buffer.readu32(head, 8), buffer.readu32(head, 16)
        if n > 32 or size ~= 16 then
            return nil, string.format("it looks different (%d, %d)", n, size)
        elseif n == 0 then
            return {}
        end
        local body = vise.memory.read(at + 40, n * 16)
        if not body then
            return nil, "its cars can't be read"
        end
        local found = {}
        for i = 0, n - 1 do
            local car = buffer.readstring(body, i * 16, 16)
            if handle(car) and call("ENTITY::DOES_ENTITY_EXIST", "h->b", car) == true then
                local cx, cy, cz = coords(car)
                local d = cx and math.sqrt((cx - x) ^ 2 + (cy - y) ^ 2 + (cz - z) ^ 2)
                if d and d < 9.0 then
                    table.insert(found, { car = car, d = d })
                end
            end
        end
        table.sort(found, function(a, b) return a.d < b.d end)
        if not near.said then
            near.said = true
            log(string.format("trunk: the game lists %d cars around you, %d of them close", n, #found))
        end
        return found
    end)
    if not ok or not cars then
        near.no_list = true
        log("trunk: no list of the cars around you, only the nearest known one: " .. tostring(not ok and cars or why))
        return nil
    end
    return cars
end
-- Gives the nearest car, and all close ones (nearest first)
local function near_car()
    if near.off then
        return nil, {}
    elseif clock < near.next then
        return near.car, near.cars
    end
    near.next, near.car, near.cars = clock + 0.5, nil, {}
    local speed = call("ENTITY::GET_ENTITY_SPEED", "h->f32", me)
    local x, y, z = coords(me)
    if type(speed) ~= "number" or speed > 2.5 or not x then
        return nil, near.cars
    end
    for _, one in ipairs(near.all(x, y, z) or {}) do
        if #near.cars < 4 then
            table.insert(near.cars, one.car)
        end
    end
    if near.cars[1] then
        near.car = near.cars[1]
        return near.car, near.cars
    end
    local car, why = call("VEHICLE::GET_CLOSEST_VEHICLE", "v3,f32,u64,i32->h", x, y, z, 6.0, 0, 70)
    if why then
        near.off = true
        log("trunk: looking for the car next to you failed, not tried again: " .. why)
        return nil, near.cars
    end
    near.car = handle(car) and car or nil
    near.cars[1] = near.car
    return near.car, near.cars
end
-- Do you stand at a car, at either end or at its doors? The game shows none of its own prompts (break in, open the trunk)
-- while the arm is held, so the hand lets go there. Walking past doesn't count.
function grip.at_car(x, y, z)
    if clock < (grip.car_look or 0) then
        return grip.car
    end
    grip.car_look = clock + 0.15
    local was, speed = grip.car, call("ENTITY::GET_ENTITY_SPEED", "h->f32", me)
    grip.car = false
    if type(speed) ~= "number" or speed > (was and 1.8 or 0.8) then
        grip.car_seen = nil
        return false
    end
    local at, more = false, was and 0.4 or 0
    local _, cars = near_car()
    for _, car in ipairs(cars) do
        local cx, cy, cz = coords(car)
        local fx, fy
        pcall(function()
            fx, fy = vise.native.call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", car)
        end)
        local flat = type(fx) == "number" and type(fy) == "number" and math.sqrt(fx * fx + fy * fy) or 0
        if cx and flat >= 0.3 and math.abs(cz - z) <= 2.5 then
            fx, fy = fx / flat, fy / flat
            local along, side = (x - cx) * fx + (y - cy) * fy, math.abs((x - cx) * fy - (y - cy) * fx)
            local size = ends_of(car, cx, cy, fx, fy)
            if along < size.front + 1.4 + more and along > -(size.back + 1.4 + more) and side < 1.9 + more then
                at = true
                break
            end
        end
    end
    if at then
        grip.car_seen = grip.car_seen or clock
        grip.car = was or clock - grip.car_seen >= 0.14
    else
        grip.car_seen = nil
    end
    if grip.car and not grip.car_said then
        grip.car_said = true
        log("grip: at a car the hand lets go, for the game's own prompts")
    end
    return grip.car
end
local function trunk_tick()
    if not who or not me or in_vehicle() then
        trunk.at, trunk.car, trunk.seen = false, nil, -1e9
        return
    elseif clock < trunk.look then
        return
    end
    trunk.look = clock + 0.15
    local yes = at_trunk(call("VEHICLE::GET_LAST_DRIVEN_VEHICLE", "->h"))
    if not yes then
        yes = at_trunk(call("PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h"))
    end
    if not yes then
        local car, cars = near_car()
        for _, one in ipairs(cars) do
            yes = yes or at_trunk(one)
        end
        if car and not trunk.said.car then -- for reports: the car was found, so it is the place or the lid
            trunk.said.car = true
            log("trunk: there is a car next to you")
        end
    end
    if yes then
        trunk.seen = clock
    elseif trunk.car and not trunk.owned(trunk.car) then
        trunk.seen = -1e9 -- no grace period when ownership was lost
    end
    trunk.at = clock - trunk.seen < 0.4
    if not trunk.at then trunk.car = nil end
end

-- ---- Hair: yours stays as it is now, unless you switch that off (3) ----
local packed_hair = load_value("packed_hair") == true
local HAIR = { "hair", "hairstyles", "stubble" }
local NOT_HAIR = { "hats", "hat", "headwear", "accessories", "tops", "tshirts", "bottoms", "shoes", "footwear", "eyewear", "necklaces" }
local hair_known = {} -- [piece] = true / false
local function is_hair(item)
    if hair_known[item] ~= nil then
        return hair_known[item]
    end
    local c = new_collection()
    if not c then
        return false
    end
    local yes = false
    if call("MISC::_INSERT_OUTFIT_COLLECTION_ITEM", "i32,u64->b", c, item) == true then
        local function tagged(tags) -- the game takes a piece out when it has the tag
            for _, tag in ipairs(tags) do
                if call("MISC::_REMOVE_OUTFIT_COLLECTION_ITEMS_WITH_TAG", "i32,u32->b", c, vise.joaat(tag)) == true then
                    return true
                end
            end
            return false
        end
        yes = not tagged(NOT_HAIR) and tagged(HAIR)
        hair_known[item] = yes
    end
    release(c)
    return yes
end
-- The outfit with the hair you have now. Asked for once the outfit itself has loaded, so that the game takes its pieces.
-- nil when a piece is refused.
local function with_my_hair(o)
    local worn, now = copy_worn()
    if not worn then
        return nil, now
    end
    release(worn)
    local list, has = {}, {}
    local function add(item)
        if not has[item] then
            has[item] = true
            table.insert(list, item)
        end
    end
    local out, kept = 0, 0
    for _, item in ipairs(o.items) do
        if is_hair(item) then
            out = out + 1
        else
            add(item)
        end
    end
    for _, item in ipairs(now) do
        if is_hair(item) then
            kept = kept + 1
            add(item)
        end
    end
    local c = new_collection()
    if not c then
        return nil, "no collection"
    end
    for _, item in ipairs(list) do
        if call("MISC::_INSERT_OUTFIT_COLLECTION_ITEM", "i32,u64->b", c, item) ~= true then
            release(c)
            return nil, "piece " .. item .. " was refused"
        end
    end
    log(string.format("hair: %d packed pieces left out, %d of yours kept", out, kept))
    return c
end

-- ---- Packing ----
local function pack(slot)
    local why = busy()
    if why then
        tell(why)
        return false
    elseif not has_bag() then
        tell("Take the bag out of your trunk first.")
        return false
    elseif outdoors() then
        tell("Go indoors to pack an outfit.")
        return false
    end
    local c, items = copy_worn()
    if not c then
        log("packing failed: " .. tostring(items))
        tell("Couldn't pack that outfit.")
        return false
    end
    local old = bags[who][slot]
    bags[who][slot] = { name = old and old.name or "Outfit " .. slot, items = items, live = c }
    if not save_slot(who, slot) then
        bags[who][slot] = old
        release(c)
        log("packing failed: could not be saved")
        tell("Couldn't save that outfit.")
        return false
    end
    if old then
        release(old.live)
    end
    log(string.format("packed %s %d: %d pieces", who, slot, #items))
    tell("Packed: " .. bags[who][slot].name .. ".")
    return true
end
local function take_out(slot)
    local o = bags[who][slot]
    if not o then
        return
    end
    bags[who][slot] = nil
    if not save_slot(who, slot) then
        bags[who][slot] = o
        tell("Couldn't take it out.")
        return
    end
    release(o.live)
    tell("Taken out: " .. o.name .. ".")
end

-- ---- Changing: to black, load, dress, back ----
local function start_change(slot)
    local o = bags[who][slot]
    local why = busy()
    if why then
        tell(why)
        return false
    elseif change or not o then
        return false
    elseif not has_bag() then
        tell("Take the bag out of your trunk first.")
        return false
    elseif not revive(o) then
        tell(string.format("%d pieces aren't loaded yet. Visit a wardrobe, then try again.", o.refused or #o.items))
        return false
    end
    change = { o = o, person = who, ped = me, stage = "out", at = clock }
    return true
end
local function end_change(text)
    if text then
        log("changing failed: " .. text)
        if not change.quiet then
            tell("Couldn't change. You keep what you're wearing.")
        end
    end
    release(change.mix) -- after you're dressed: letting it go drops its request
    change.mix = nil
    change.stage, change.at = "in", clock
end
local function change_tick()
    local c = change
    if not c then
        return
    end
    local t = clock - c.at
    if c.stage == "in" then
        if t >= FADE then
            change = nil
        end
        return
    end
    if c.ped ~= me or c.person ~= who then
        end_change("you became someone else")
    elseif c.stage == "out" then
        if t < FADE then
            return
        end
        if busy() then
            end_change("something happened on the way")
            return
        end
        local taken, why = call("VISE::_LOAD_OUTFIT_COLLECTION", "i32->b", c.o.live)
        if taken ~= true and not c.again then -- the game let its copy go (a loaded save, say): make it again
            c.again = true
            release(c.o.live)
            c.o.live = nil
            if revive(c.o) then
                taken, why = call("VISE::_LOAD_OUTFIT_COLLECTION", "i32->b", c.o.live)
            end
        end
        if taken ~= true then
            end_change("the load was refused " .. tostring(why or ""))
            return
        end
        c.stage, c.at, c.coll = "load", clock, c.o.live
    elseif c.stage == "load" then
        c.req = c.req or call("MISC::_GET_APPEARANCE_OF_OUTFIT_COLLECTION", "i32->h", c.coll)
        if c.req and call("MISC::_HAS_OUTFIT_REQUEST_LOADED", "h->b", c.req) == true then
            if not c.mixed and not packed_hair then -- the outfit has loaded: now the look with your hair
                c.mixed = true
                local mix, no = with_my_hair(c.o)
                if mix and call("VISE::_LOAD_OUTFIT_COLLECTION", "i32->b", mix) == true then
                    c.mix = mix
                    c.coll, c.req, c.at = mix, nil, clock
                    return
                end
                release(mix)
                log("hair: yours could not be kept: " .. tostring(no or "the load was refused"))
                c.hair_came = true
            end
            local done, why = call("INVENTORY::_APPLY_INVENTORY_ITEM_TO_PED", "h,h,b->b", me, c.req, false)
            if done == nil then
                end_change("it could not be put on: " .. tostring(why))
                return
            end
            log(string.format("changed into \"%s\" after %.2f s (game said %s)", c.o.name, t, tostring(done)))
            if not c.quiet then
                tell("Changed into " .. c.o.name .. (c.hair_came and ", with its packed hair." or "."))
            end
            end_change(nil)
        elseif t > GIVE_UP then
            end_change("the clothes did not load in time")
        end
    end
end

-- ---- The close-up: while you choose a bag you wear, or its keychain, the camera comes to it ----
local closeup = { cam = nil, turn = 0.0, zoom = 1, at = nil, out = nil, ending = nil }
local FAR = { near = { 0.50, 0.85, 1.60 }, far = { 1.35, 2.00, 0.80 } } -- metres, for each step of 8: at the keychain, at the bag
-- Nearer than about half a metre the game hides the bag. So the camera stays this far off and zooms in instead.
local OFF, LENS = 1.10, math.tan(math.rad(19))
function closeup.finish()
    if closeup.ending then
        call("CAMERA::SET_CAM_ACTIVE", "i32,b->", closeup.ending.cam, false)
        call("CAMERA::DESTROY_CAM", "i32,b->", closeup.ending.cam, false)
        closeup.ending = nil
    end
end
function closeup.stop(now)
    if closeup.cam then
        call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, not now, now and 0 or 300, true, false, 0)
        closeup.finish()
        closeup.ending = { cam = closeup.cam, t = clock + 0.5 }
        closeup.cam, closeup.at, closeup.out, closeup.turn = nil, nil, nil, 0.0
    end
    if now then
        closeup.finish()
    end
end
function closeup.tick(dt, spot, on) -- spot = the keychain you are choosing, nil = the bag
    if closeup.ending and clock > closeup.ending.t then
        closeup.finish()
    end
    if not on or not who or not mine[who].on or in_vehicle() or closeup.broken then
        closeup.stop()
        return
    end
    -- where it looks: the keychain's place on the bag, and the way the bag's front looks
    local p, h = carry.prop, hook(spot)
    if p and h and p.stage == "worn" and p.obj and p.loc then
        local ok, f = pcall(p.frame, p, p.obj)
        if ok and f then
            local at = plus(f.o, turn(f.m, { h[1], h[2], h[3] - 0.045 }))
            if not spot then -- the middle of the bag
                at = plus(f.o, turn(f.m, { h[1], h[2], h[3] - 0.03 }))
            end
            local d = turn(f.m, { math.sin(h[4]), -math.cos(h[4]), 0 })
            local out = unit({ d[1], d[2], 0 })
            local far = closeup.at and dot(plus(at, closeup.at, -1), plus(at, closeup.at, -1)) > 9.0
            local k = closeup.at and not far and dt / (dt + 0.18) or 1
            closeup.at = closeup.at and not far and plus(closeup.at, plus(at, closeup.at, -1), k) or at
            closeup.out = closeup.out and unit(plus(closeup.out, plus(out, closeup.out, -1), k)) or out
        end
    end
    if not closeup.at then
        return
    end
    for action, by in pairs({ tab_left = -1.9, tab_right = 1.9 }) do
        if Input.held(action) then
            closeup.turn = closeup.turn + by * dt
        end
    end
    local want = FAR[spot and "near" or "far"][closeup.zoom]
    local stand = math.max(OFF, want)
    local lens = LENS * want / stand
    closeup.dist = closeup.cam and closeup.dist + (stand - closeup.dist) * dt / (dt + 0.15) or stand
    closeup.lens = closeup.cam and closeup.lens + (lens - closeup.lens) * dt / (dt + 0.15) or lens
    local c, s = math.cos(closeup.turn + 0.25), math.sin(closeup.turn + 0.25)
    local o = closeup.out
    local from = plus(closeup.at, { (o[1] * c - o[2] * s) * 0.985, (o[1] * s + o[2] * c) * 0.985, 0.17 }, closeup.dist)
    local look = unit(plus(closeup.at, from, -1))
    -- the list covers the left of the screen: what you look at goes to the middle of the rest
    local fov = 2 * math.deg(math.atan(closeup.lens))
    local aside = math.atan(0.42 * closeup.lens * Draw.width() / 1080)
    local pitch, yaw = math.asin(math.max(-1, math.min(1, look[3]))), math.atan2(-look[1], look[2]) + aside
    if not closeup.cam then
        local cam = call("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32", vise.joaat("DEFAULT_SCRIPTED_CAMERA"), from[1], from[2], from[3], pitch, 0.0, yaw, fov, true, 2)
        if type(cam) ~= "number" or cam == 0 then
            closeup.broken = true
            log("close-up: the game gave no camera")
            return
        end
        closeup.finish()
        closeup.cam = cam
        call("CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, true)
        call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 350, true, false, 0)
        log("close-up on")
        return
    end
    call("CAMERA::SET_CAM_FOV", "i32,f32->", closeup.cam, fov)
    call("CAMERA::SET_CAM_COORD", "i32,v3,b->", closeup.cam, from[1], from[2], from[3], false)
    call("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", closeup.cam, pitch, 0.0, yaw, 2, false)
end

-- ---- The clothing stores: marked on the map ----
-- here = the name of the one you are in
-- Places from VISE's own list of the map. 
local SHOPS = {
    { "Suburban", -548.4, -45.0, 5.8 },
    { "Aline's Thrift Store", -1018.6, 1429.4, 4.6 }, { "Hamlet Thrift", -2612.8, -3591.5, 9.8 },
    { "Thrift Store", -6355.8, 2777.3, 13.1 }, { "Thrift Store", -382.9, 1809.5, 3.6 }, { "Thrift Store", -366.3, 1723.0, 3.0 },
    { "Clothes Store", -1013.3, 1492.0, 4.7 }, { "Clothes Store", -891.2, -1032.5, 7.8 }, { "Clothes Store", 1672.7, 1344.1, 3.4 },
    { "Formal Clothes Store", 1510.8, 2053.2, 5.9 },
}
local shops = { open = stock.open, marks = {}, look = 0.0, near = 0.0, here = nil, last = -1e9, card = nil, marked = load_value("marks") ~= false, routed = false }
-- Is one of the game's own menus open (then its camera or its hold on you says so)? Only believed once it has said no
function shops.menu()
    local cam = call("CAMERA::IS_GAMEPLAY_CAM_RENDERING", "->b")
    local free = call("PLAYER::IS_PLAYER_CONTROL_ON", "i32->b", 0)
    shops.cam, shops.free = shops.cam or cam == true, shops.free or free == true
    return shops.cam and cam == false or shops.free and free == false
end
function shops.clear()
    for _, id in ipairs(shops.marks) do
        pcall(GameUI.remove_blip, id)
    end
    shops.marks = {}
end
function shops.route()
    if shops.routed then
        shops.routed = false
        pcall(WorldNav.clear_waypoint)
        tell("Route removed.")
        return
    end
    local x, y = coords(me)
    local best, far = nil, math.huge
    for _, s in ipairs(x and SHOPS or {}) do
        local d = math.sqrt((s[2] - x) ^ 2 + (s[3] - y) ^ 2)
        if d < far then
            best, far = s, d
        end
    end
    local ok, done = pcall(WorldNav.set_waypoint, best and best[2] or 0, best and best[3] or 0, best and best[4] or 0)
    if best and ok and done ~= false then
        shops.routed = true
        tell(string.format("Route set: %s, %.1f km. Press %s inside for the bags.", best[1], far / 1000, TRUNK_KEY))
    else
        tell("The map took no route.")
    end
end
function shops.tick()
    if shops.open and clock >= shops.near then
        shops.near = clock + 0.25
        local x, y, z = nil, nil, nil
        if who and me then
            x, y, z = coords(me)
        end
        local room = x and call("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", me)
        local inside = type(room) == "number" and room ~= 0
        local found, front = nil, nil
        for _, s in ipairs(x and SHOPS or {}) do
            local d = math.sqrt((s[2] - x) ^ 2 + (s[3] - y) ^ 2)
            if d < 16.0 and math.abs(s[4] - z) < 5.0 then
                found, front = inside and s[1] or nil, s[1]
            end
        end
        if found then
            if not shops.here then
                log(string.format("store: in %s, %.1f %.1f %.1f", found, x, y, z))
                if clock - shops.last > 5.0 then
                    shops.card = clock
                end
            end
            shops.last = clock
        elseif front and shops.here == front and clock - shops.last < 1.0 then -- the game loses the room for a moment
            found = front
        elseif front and shops.front ~= front then
            log(string.format("store: in front of %s, %.1f %.1f %.1f", front, x, y, z))
        end
        shops.front, shops.here = front, found
        local menu = found and shops.menu() and not UI.busy()
        if menu and not shops.in_menu then
            log(string.format("store: the game's menu at %.1f %.1f %.1f", x, y, z))
        end
        shops.in_menu = menu
        if found then
            shops.routed = false -- there: the game takes the route off itself
        end
    end
    if not shops.open or not shops.marked or clock < shops.look then
        return
    end
    shops.look = clock + 10.0
    if #shops.marks > 0 and call("MAP::DOES_BLIP_EXIST", "i32->b", shops.marks[1]) ~= false then
        return
    end
    shops.clear() -- a loaded save drops them
    for _, s in ipairs(SHOPS) do
        local ok, id, why = pcall(GameUI.blip, { coords = { x = s[2], y = s[3], z = s[4] }, text = "Outfit Bags: " .. s[1], color = WorldNav.COLORS.YELLOW })
        if ok and id then
            table.insert(shops.marks, id)
        elseif not shops.said then
            shops.said = true
            log("store: no mark on the map: " .. tostring(ok and why or id))
        end
    end
end

-- ---- The screen ----
local PINK, WHITE, GREY, GOLD = { 255, 92, 158, 1 }, { 240, 240, 240, 1 }, { 150, 150, 158, 1 }, { 255, 210, 80, 1 }
local function words(text, x, y, cap, color, face, align)
    face = face or "condensed"
    return Draw.text(text, x, y, { size = Draw.cap_size(cap, face), face = face, color = color or WHITE, capline = true, align = align, tracking = 1.5 })
end

local ROWS = SLOTS + 6 -- the outfits, the bag's style, its colour, how it is worn, its three keychains
local WEAR_ROW, CHARM_ROW = SLOTS + 3, SLOTS + 4
local bag = { is_open = false, at = 1, opened = 0, sure = nil }
function bag:_opened()
    self.is_open, self.opened, self.sure = true, clock, nil
    if self.at <= SLOTS and not has_bag() then -- the outfits are in the trunk: style and colour can be chosen
        self.at = SLOTS + 1
    elseif self.at > SLOTS and has_bag() then
        self.at = 1
    end
    for slot = 1, SLOTS do
        local o = who and bags[who][slot]
        if o then
            revive(o)
        end
    end
end
function bag:_closed()
    self.is_open, self.sure = false, nil
    closeup.stop()
end
-- True on the second press of the same thing on the same place
function bag:twice(what)
    local s = self.sure
    if s and s.what == what and s.slot == self.at and clock - s.t < SURE then
        self.sure = nil
        return true
    end
    self.sure = { what = what, slot = self.at, t = clock }
    return false
end
-- Names come from a list: typing one would set off the other mods' keys (U opens Ransom)
function bag:rename(step)
    local o = bags[who][self.at]
    local i = 0
    for n, name in ipairs(NAMES) do
        if name == o.name then
            i = n
        end
    end
    if i == 0 and step < 0 then
        i = 1
    end
    o.name = NAMES[(i + step - 1) % #NAMES + 1]
    save_slot(who, self.at)
end
function bag:update()
    if not who or not me then
        return false
    end
    if clock - self.opened < 0.2 then -- the key that opened it
        return true
    end
    if Input.pressed("back") or key("ESCAPE") or key(OPEN_KEY) then
        return false
    end
    local o = bags[who][self.at]
    local step = (Input.pressed("right") and 1) or (Input.pressed("left") and -1) or nil
    if Input.pressed("up") then
        self.at, self.sure = (self.at - 2) % ROWS + 1, nil
    elseif Input.pressed("down") then
        self.at, self.sure = self.at % ROWS + 1, nil
    elseif key("3") then
        packed_hair = not packed_hair
        store("packed_hair", packed_hair)
    elseif key("7") then
        any_trunk = not any_trunk
        store("any_trunk", any_trunk)
    elseif key("4") then
        on_bike.keep = not on_bike.keep
        store("bike", on_bike.keep)
    elseif key("5") and shops.open then
        shops.route()
    elseif key("6") and shops.open then
        shops.marked, shops.look = not shops.marked, 0.0
        store("marks", shops.marked)
        if not shops.marked then
            shops.clear()
            if shops.routed then
                shops.route()
            end
        end
    elseif key("8") then
        closeup.zoom = closeup.zoom % 3 + 1
    elseif self.at > SLOTS then
        step = step or (Input.pressed("accept") and 1) or nil
        if step then
            if self.at == WEAR_ROW then
                local list = STYLES[who][mine[who].style].wears
                if list then
                    mine[who].wear = list[(table.find(list, wear_of(who)) + step - 1) % #list + 1]
                end
            elseif self.at >= CHARM_ROW then
                if charms_fit() then
                    local spot = self.at - CHARM_ROW + 1
                    mine[who].charms[spot] = CHARMS[(table.find(CHARMS, mine[who].charms[spot]) + step - 1) % #CHARMS + 1]
                end
            else
                step_bag(who, self.at == SLOTS + 1 and "style" or "color", step)
            end
            keep_bag(who)
        end
    elseif not has_bag() then
        if Input.pressed("accept") then
            tell("Take the bag out of your trunk first.")
        end
    elseif Input.pressed("accept") then
        if not o then
            pack(self.at)
        elseif start_change(self.at) then
            return false
        end
    elseif Input.pressed("alt") and o then
        if self:twice("replace") then
            pack(self.at)
        end
    elseif key("DELETE") and o then
        if self:twice("remove") then
            take_out(self.at)
        end
    elseif step and o then
        self:rename(step)
    end
    return true
end
-- A bag's picture: the first two styles are five colours across, the new ones four, in a picture of their own
local function draw_bag(person, style, color, x, y, side, tint)
    local row = STYLES[person][style].row
    local sheet = STYLES[person][style].sheet or 2
    local rows, part = row and SHEET_ROWS[sheet][person] or 2, ""
    if row and sheet == 2 then -- VISE takes no picture over 2048 high: this one is in two, six rows in the first
        part = row > 6 and "b" or "a"
        row, rows = row > 6 and row - 6 or row, row > 6 and rows - 6 or 6
    end
    local pic = Draw.picture(sheet == 4 and "outfit_bag/game.png" or "outfit_bag/" .. person .. (row and "_" .. sheet .. part or "") .. ".png")
    if pic then
        local across, down = row and 4 or 5, rows
        local r = row or style
        if sheet == 4 then -- one tile for each bag
            color, r = (r - 1) % 4 + 1, (r - 1) // 4 + 1
        end
        Draw.image(pic, x, y, side, side, tint, { (color - 1) / across + 0.002, (r - 1) / down + 0.01 / down, color / across - 0.002, r / down - 0.01 / down })
    end
end
function bag:draw()
    if not self.is_open or not who then
        return
    end
    local W = Draw.width()
    local a = math.min(1, (clock - self.opened) / 0.18)
    local show = closeup.cam ~= nil -- the bag itself is in the picture: keep the right side clear
    if show then
        Draw.rect(0, 0, 930, 1080, { 5, 5, 9, 0.84 * a })
        for i = 0, 5 do
            Draw.rect(930 + i * 14, 0, 14, 1080, { 5, 5, 9, (0.70 - i * 0.12) * a })
        end
    else
        Draw.rect(0, 0, W, 1080, { 5, 5, 9, 0.88 * a })
    end
    Draw.rect(0, 0, W, 4, PINK)
    words("OUTFIT BAG", 120, 70, 44, WHITE, "heavy")
    words(string.upper(who), 900, 84, 22, PINK, "heavy", "right")
    Draw.rect(120, 140, 780, 2, { 255, 255, 255, 0.12 })
    local out, m = has_bag(), mine[who]
    local wide = 780 -- the rows; the bag is on the right
    for slot = 1, SLOTS do
        local o, on = bags[who][slot], self.at == slot
        local y = 166 + (slot - 1) * 108
        Draw.rect(120, y, wide, 96, on and { 255, 92, 158, 0.22 } or { 255, 255, 255, 0.05 })
        if on then
            Draw.rect(120, y, 6, 96, PINK)
        end
        words(tostring(slot), 160, y + 32, 32, on and PINK or GREY, "heavy")
        if not out then
            words(o and string.upper(o.name) or "EMPTY", 230, y + 22, 22, GREY, "heavy")
            words("THE BAG IS IN YOUR TRUNK", 230, y + 60, 14, on and GOLD or GREY)
        elseif not o then
            words("EMPTY", 230, y + 22, 22, GREY, "heavy")
            words("ENTER: PACK WHAT YOU'RE WEARING", 230, y + 60, 14, on and WHITE or GREY)
        else
            words(string.upper(o.name), 230, y + 22, 22, WHITE, "heavy")
            local line = "ENTER: PUT IT ON"
            if on and self.sure and clock - self.sure.t < SURE then
                line = self.sure.what == "remove" and "DELETE AGAIN: TAKE IT OUT" or "SPACE AGAIN: REPLACE WITH WHAT YOU'RE WEARING"
            end
            words(line, 230, y + 60, 14, on and WHITE or GREY)
            words(o.live and "READY" or "NOT LOADED YET", 120 + wide - 24, y + 24, 15, o.live and { 120, 230, 150, 1 } or GOLD, "heavy", "right")
        end
    end
    local style, list = STYLES[who][m.style], colors_of(who, m.style)
    local color, fit = list[m.color], charms_fit()
    local rows = { { "STYLE", style.name }, { style.straps and "STRAPS" or "COLOR", PAINT[color][1] }, { "WORN", WEARS[wear_of(who)], not style.wears } }
    for i, spot in ipairs(SPOTS) do
        table.insert(rows, { i == 1 and "KEYCHAIN LEFT" or spot, fit and CHARM_NAMES[m.charms[i]] or i == 1 and "NOT ON THIS BAG" or "-", not fit })
    end
    for i, row in ipairs(rows) do
        local on, y = self.at == SLOTS + i, 500 + (i - 1) * 52
        Draw.rect(120, y, wide, 46, on and { 255, 92, 158, 0.22 } or { 255, 255, 255, 0.05 })
        if on then
            Draw.rect(120, y, 6, 46, PINK)
        end
        words(row[1], 160, y + 15, 16, on and PINK or GREY, "heavy")
        words(on and not row[3] and "<   " .. row[2] .. "   >" or row[2], 400, y + 14, 18, row[3] and GREY or WHITE, "heavy")
    end
    words(stock.count(who) .. " OF " .. #STYLES[who], 120 + wide - 24, 516, 14, GREY, "heavy", "right")
    for i, c in ipairs(list) do -- every colour, the chosen one with a line under it
        local x = 120 + wide - 24 - (#list - i + 1) * 42
        Draw.rect(x, 552 + 8, 34, 24, PAINT[c][2])
        if i == m.color then
            Draw.rect(x, 552 + 36, 34, 4, WHITE)
        end
    end
    if not show then
        local side = 450
        local x = W - 120 - side
        draw_bag(who, m.style, m.color, x, 175, side)
        for i, charm in ipairs(m.charms) do
            local pic = fit and charm ~= "none" and Draw.picture("outfit_bag/charms.png")
            if pic then
                local n = table.find(CHARMS, charm) - 2
                local u, v = n % 4 / 4, math.floor(n / 4) / 3
                Draw.image(pic, x + (i - 1) * 150, 175 + side - 150, 150, 150, nil, { u, v, u + 0.25, v + 1 / 3 })
            end
        end
        words(style.name, x, 655, 20, WHITE, "heavy")
        words(out and "ON YOU" or "IN YOUR TRUNK", x, 696, 16, out and { 120, 230, 150, 1 } or GOLD)
        if not out then
            words(TRUNK_KEY .. (any_trunk and " AT AN OWNED CAR TAKES IT OUT" or " AT AN OWNED OPEN TRUNK TAKES IT OUT"), x, 726, 13, GREY)
        end
    end
    if self.at > SLOTS then
        words("LEFT / RIGHT: CHANGE" .. (show and "    Q / E: TURN    8: ZOOM" or "") .. "    BACKSPACE: CLOSE", 120, 822, 15, WHITE)
    else
        words("SPACE: REPLACE    LEFT / RIGHT: NAME    DELETE: TAKE OUT    BACKSPACE: CLOSE", 120, 822, 15, WHITE)
    end
    words("3    HAIR: " .. (packed_hair and "SAVED" or "NOT SAVED"), 120, 858, 16, packed_hair and GOLD or { 120, 230, 150, 1 })
    words("4    BAG ON BIKES: " .. (on_bike.keep and "ON" or "OFF"), 120, 890, 16, on_bike.keep and { 120, 230, 150, 1 } or GREY)
    words("7    TRUNK: " .. (any_trunk and "OWNED (EVEN SHUT)" or "OWNED (OPEN ONLY)"), 120, 986, 16, any_trunk and { 120, 230, 150, 1 } or GREY)
    words(not shops.open and "5    BAGS IN THE STORES: OFF" or shops.routed and "5    REMOVE ROUTE" or "5    STORE ROUTE", 120, 922, 16, shops.routed and GOLD or GREY)
    if shops.open then
        words("6    MARKERS: " .. (shops.marked and "ON" or "OFF"), 120, 954, 16, shops.marked and { 120, 230, 150, 1 } or GREY)
    end
end

-- VISE owns a standalone interaction attached to the detected vehicle.
-- Never guess a stock group ID or replace the game's Storage action.
do
    local ok, prompt = pcall(require, "prompt_helpers")
    local id, vehicle, offset, owner, label
    local retry, cooldown = 0, 0
    function trunk.clear()
        if id then
            local removed, done = pcall(prompt.remove, id)
            if not removed or not done then return false end
        end
        id, vehicle, offset, owner, label = nil, nil, nil, nil, nil
        trunk.native = false
        return true
    end

    local function interaction()
        if not ok or not trunk.car then return false end
        if id and (vehicle ~= trunk.car or not offset or math.abs(offset - trunk.offset) > 0.15 or owner ~= who or not prompt.exists(id)) then
            if not trunk.clear() then return false end
        end
        local text = has_bag() and "STORE OUTFIT BAG" or "TAKE OUTFIT BAG"
        if not id and clock >= retry then
            retry = clock + 1
            local why
            id, why = prompt.on(trunk.car, text, 0.4, trunk.offset + 0.52, 0.01)
            if id and not why then retry = 0 end
            if not id or why then
                trunk.clear()
                if not trunk.said.prompt then
                    log("trunk interaction unavailable: " .. tostring(why))
                    trunk.said.prompt = true
                end
                return false
            end
            vehicle, offset, owner, label = trunk.car, trunk.offset, who, text
            trunk.native = true
        end
        if not id then return false end
        if label ~= text then
            if not prompt.set_text(id, text) then
                trunk.clear()
                return false
            end
            label = text
        end
        return prompt.pressed(id)
    end

    function trunk.pressed()
        if not trunk.at or not who or bag.is_open or UI.busy() or change then
            trunk.clear()
            return false
        end
        local success, pressed = pcall(interaction)
        if not success then
            trunk.clear()
            retry = clock + 2
        end
        local shortcut = key(TRUNK_KEY)
        if clock < cooldown or not (shortcut or (success and pressed)) then return false end
        -- Prompts and the keyboard share this final, uncached check. A vehicle
        -- can have been sold, despawned or unregistered since the last scan.
        if not trunk.owned(trunk.car) then
            trunk.at, trunk.car, trunk.seen = false, nil, -1e9
            trunk.clear()
            return false
        end
        cooldown = clock + 0.35
        return true
    end
end

-- Keep the keyboard hint only when the game cannot make a labelled prompt.
UI.hud(function()
    if trunk.native or not trunk.at or not who or UI.busy() or change then
        return
    end
    local w, h = 380, 62
    local x, y = Draw.width() - 48 - w, 930
    Draw.rect(x, y, w, h, { 5, 5, 9, 0.78 })
    Draw.rect(x, y, w, 3, PINK)
    Draw.rect(x + 16, y + 14, 38, 36, { 240, 240, 240, 1 })
    words(TRUNK_KEY, x + 35, y + 23, 18, { 10, 10, 14, 1 }, "heavy", "center")
    words(has_bag() and "PUT OUTFIT BAG BACK" or "TAKE OUTFIT BAG", x + 72, y + 23, 18, WHITE, "heavy")
end)

-- The card that slides in when you take the bag out or put it back: which bag it is, what's in it, and the key that opens
-- it. At the bottom right, clear of the messages (they stack up from the top right).
local card = { at = nil, out = false, time = 8.0 }
local function show_card()
    card.at, card.out = clock, has_bag()
    card.time = card.out and 8.0 or 4.0
end
local function faded(c, a)
    return { c[1], c[2], c[3], (c[4] or 1) * a }
end
UI.hud(function()
    if not card.at then
        return
    end
    local t = clock - card.at
    if t >= card.time or not who or has_bag() ~= card.out or bag.is_open or change then
        card.at = nil
        return
    end
    local a = math.min(1, t / 0.35, (card.time - t) / 0.35)
    a = 1 - (1 - a) ^ 3
    local m = mine[who]
    local style, list = STYLES[who][m.style], colors_of(who, m.style)
    local color = list[m.color]
    local paint = PAINT[color][2]
    local w, h = 452, 250
    local x, y = Draw.width() - 48 - w + (1 - a) * 90, 1080 - 48 - h
    local gold = { 212, 175, 106, 1 }
    Draw.rect(x, y, w, h, { 12, 10, 14, 0.92 * a })
    Draw.rect(x, y, 6, h, faded(color == "black" and gold or paint, a))
    for i = 0, 26 do -- the seam
        Draw.rect(x + 20 + i * 15.6, y + 11, 9, 2, faded(gold, 0.55 * a))
        Draw.rect(x + 20 + i * 15.6, y + h - 13, 9, 2, faded(gold, 0.55 * a))
    end
    words("CASA VICE", x + 24, y + 28, 13, faded(gold, a), "heavy")
    words(string.upper(who), x + w - 22, y + 28, 13, faded(PINK, a), "heavy", "right")
    Draw.rect(x + 24, y + 54, 128, 128, faded(gold, 0.8 * a))
    draw_bag(who, m.style, m.color, x + 26, y + 56, 124, { 255, 255, 255, a })
    local tx = x + 172
    words(style.name, tx, y + 62, 19, faded(WHITE, a), "heavy")
    Draw.rect(tx, y + 98, 18, 18, faded(paint, a))
    words(PAINT[color][1], tx + 28, y + 100, 14, faded(GREY, a))
    local full = 0
    for slot = 1, SLOTS do
        local on = bags[who][slot] ~= nil
        full = full + (on and 1 or 0)
        Draw.rect(tx + (slot - 1) * 34, y + 134, 28, 5, faded(on and gold or { 255, 255, 255, 0.18 }, a))
    end
    words(full .. " OF " .. SLOTS .. " OUTFITS PACKED", tx, y + 154, 14, faded(WHITE, a))
    if not card.out then
        words("BACK IN YOUR TRUNK", x + 24, y + 204, 16, faded(gold, a), "heavy")
        return
    end
    Draw.rect(x + 24, y + 196, 44, 32, faded({ 240, 240, 240, 1 }, a))
    words(OPEN_KEY, x + 46, y + 204, 15, { 10, 10, 14, a }, "heavy", "center")
    words("OPEN OUTFIT BAG", x + 82, y + 204, 16, faded(WHITE, a), "heavy")
end)

-- ---- The bags in the clothing stores ----
-- The store's own menu can only show the game's clothes, so ours have a stand of their own there: the bag is on you while
-- you look, with the camera at it. Nothing is kept until you take it. Switch it off with "store": false in
-- scripts\\.data\\outfit_bag.json.
local counter = { is_open = false, opened = 0, person = nil, was = nil }
function counter:_opened()
    local m = mine[who]
    self.is_open, self.opened, self.person, self.sure = true, clock, who, nil
    self.cash, self.bank = stock.balance(stock.WALLET), stock.balance(stock.BANK)
    self.was = { on = m.on, style = m.style, color = m.color, wear = m.wear }
    m.on, m.changed = true, clock
end
function counter:_closed()
    self.is_open = false
    local m, w = self.person and mine[self.person], self.was
    if m and w then -- not taken: your own again
        m.on, m.style, m.color, m.wear, m.changed = w.on, w.style, w.color, w.wear, clock
    end
    self.was = nil
    closeup.stop()
end
function counter:update()
    if not who or not me or who ~= self.person or not shops.here or in_vehicle() then
        return false
    end
    if clock - self.opened < 0.2 then -- the key that opened it
        return true
    end
    if Input.pressed("back") or key("ESCAPE") then
        return false
    end
    local m = mine[who]
    local step = (Input.pressed("right") and 1) or (Input.pressed("left") and -1) or nil
    local shade = (Input.pressed("down") and 1) or (Input.pressed("up") and -1) or nil
    if step then
        step_bag(who, "style", step, true)
        m.changed, self.sure = clock, nil
    elseif shade then
        step_bag(who, "color", shade)
        m.changed = clock
    elseif Input.pressed("alt") then
        local list = STYLES[who][m.style].wears
        if list then
            m.wear, m.changed = list[table.find(list, wear_of(who)) % #list + 1], clock
        end
    elseif key("8") then
        closeup.zoom = closeup.zoom % 3 + 1
    elseif Input.pressed("accept") then
        if not stock.has(who, m.style) then
            if not self.sure or clock - self.sure > SURE then
                self.sure = clock
                return true
            end
            self.sure = nil
            local ok, why = stock.buy(who, m.style)
            self.cash, self.bank = stock.balance(stock.WALLET), stock.balance(stock.BANK)
            if not ok then
                log("store: not sold: " .. why)
                tell(why)
                return true
            end
            tell("Yours in every color.")
        end
        self.was = nil
        keep_bag(who)
        log("store: took " .. STYLES[who][m.style].id .. " at " .. shops.here)
        show_card()
        return false
    end
    return true
end
function counter:draw()
    if not self.is_open or not who or who ~= self.person then
        return
    end
    local m, a = mine[who], math.min(1, (clock - self.opened) / 0.18)
    local style, list = STYLES[who][m.style], colors_of(who, m.style)
    Draw.rect(0, 0, 930, 1080, { 5, 5, 9, 0.84 * a })
    for i = 0, 5 do
        Draw.rect(930 + i * 14, 0, 14, 1080, { 5, 5, 9, (0.70 - i * 0.12) * a })
    end
    Draw.rect(0, 0, Draw.width(), 4, PINK)
    words("OUTFIT BAGS", 120, 70, 44, WHITE, "heavy")
    words(string.upper(shops.here or ""), 900, 84, 18, PINK, "heavy", "right")
    Draw.rect(120, 140, 780, 2, { 255, 255, 255, 0.12 })
    draw_bag(who, m.style, m.color, 120, 172, 430)
    words(m.style .. " OF " .. #STYLES[who], 590, 190, 16, GREY)
    words("<   " .. style.name .. "   >", 120, 636, 26, WHITE, "heavy")
    for i, c in ipairs(list) do
        Draw.rect(120 + (i - 1) * 54, 694, 42, 32, PAINT[c][2])
        if i == m.color then
            Draw.rect(120 + (i - 1) * 54, 732, 42, 5, WHITE)
        end
    end
    words(PAINT[list[m.color]][1], 134 + #list * 54, 701, 16, GREY)
    words("WORN   " .. WEARS[wear_of(who)], 120, 768, 18, style.wears and WHITE or GREY, "heavy")
    local yours, sure = stock.has(who, m.style), self.sure and clock - self.sure < SURE
    local money = math.max(self.cash or 0, self.bank or 0)
    words(yours and "YOURS" or stock.money(style.price), 120, 802, 26, yours and { 120, 230, 150, 1 } or money >= style.price and GOLD or { 255, 96, 96, 1 }, "heavy")
    if self.cash or self.bank then
        words("CASH " .. stock.money(self.cash or 0) .. "    BANK " .. stock.money(self.bank or 0), 900, 806, 16, GREY, nil, "right")
    end
    words((yours and "ENTER: TAKE IT" or sure and "ENTER AGAIN: BUY IT" or "ENTER: BUY IT, ALL COLORS") .. "    BACKSPACE: LEAVE IT", 120, 858, 18, sure and GOLD or WHITE, "heavy")
    words("LEFT / RIGHT: BAG    UP / DOWN: COLOR    SPACE: HOW IT'S WORN", 120, 894, 15, GREY)
    words("Q / E: TURN    8: ZOOM", 120, 922, 15, GREY)
end
UI.hud(function()
    local t = shops.card and clock - shops.card
    if not t or t >= 12.0 or not shops.here or shops.in_menu or trunk.at or not who or UI.busy() or change or in_vehicle() then
        return
    end
    local a = 1 - (1 - math.max(0, math.min(1, t / 0.35, (12.0 - t) / 0.35))) ^ 3
    local w, h = 330, 132
    local x, y = Draw.width() - 48 - w + (1 - a) * 60, 430
    Draw.rect(x, y, w, h, { 5, 5, 9, 0.72 * a })
    Draw.rect(x, y, 4, h, faded(PINK, a))
    words("OUTFIT BAGS", x + 24, y + 18, 18, faded(WHITE, a), "heavy")
    words("THIS STORE HAS THEM TOO", x + 24, y + 48, 13, faded(GREY, a))
    Draw.rect(x + 24, y + 82, 30, 30, faded({ 240, 240, 240, 1 }, a))
    words(TRUNK_KEY, x + 39, y + 88, 15, { 10, 10, 14, a }, "heavy", "center")
    words("PRESS TO SEE THE BAGS", x + 68, y + 89, 14, faded(WHITE, a), "heavy")
end)

-- The black while you change
UI.hud(function()
    if not change or change.quiet then
        return
    end
    local t = math.min(1, (clock - change.at) / FADE)
    local a = change.stage == "out" and t or (change.stage == "in" and 1 - t or 1)
    Draw.rect(0, 0, Draw.width(), 1080, { 0, 0, 0, a })
end)

-- ---- Every frame ----
local retry_at = 0.0
-- Nothing is done until the game has really started: no loading screen, the picture is there, you are playing, and all
-- that for SETTLED seconds on end. Calls into a world that is still loading can hang the game.
local SETTLED = 5.0
local playing_for, told_ready = 0.0, false
local function in_play(dt)
    local yes = call("DLC::GET_IS_LOADING_SCREEN_ACTIVE", "->b") ~= true
        and call("DLC::GET_IS_INITIAL_LOADING_SCREEN_ACTIVE", "->b") ~= true
        and call("CAMERA::IS_SCREEN_FADED_IN", "->b") == true
        and call("PLAYER::IS_PLAYER_PLAYING", "i32->b", 0) == true
    playing_for = yes and playing_for + math.min(dt, 0.1) or 0.0
    if playing_for >= SETTLED and not told_ready then
        told_ready = true
        log("the game is running: ready")
    end
    return playing_for >= SETTLED
end

-- Ammo reserve. Keep the optional plugin isolated from the outfit controls.
local ammo = {}
do
    local listening, active, nextCheck, warned = false, nil, 0, false
    local caps, inBatch, batchInventory
    local reply, equipped, pending = nil, nil, {}
    local queue, queueIndex = nil, 1

    local function finishBatch()
        if not inBatch then return end
        inBatch, batchInventory = false, nil
        vise.events.emit("outfit_bag.stash", "end")
    end

    local function configure(on)
        reply, caps = nil, nil
        vise.events.emit("outfit_bag.ammo", on)
        return reply
    end

    function ammo.stop()
        finishBatch()
        queue, queueIndex = nil, 1
        if listening and active then vise.events.emit("outfit_bag.ammo", "stop") end
        active, nextCheck, equipped, pending = nil, 0, nil, {}
    end

    function ammo.loading()
        if active and call("DLC::GET_IS_LOADING_SCREEN_ACTIVE", "->b") == true then ammo.stop() end
    end

    local function quantity(kind)
        return call("WEAPON::GET_PED_AMMO_BY_TYPE", "h,u32->i32", me, kind)
    end

    local function limit(name, hash)
        local out = buffer.create(4)
        local ok, err = call("WEAPON::"..name, "h,buf,u32->b", me, out, hash)
        local n = buffer.readi32(out, 0)
        if ok and n > 0 and n <= 200000 then return n end
        return nil, err or ("result=" .. tostring(ok) .. " out=" .. tostring(n))
    end

    -- Match VISE Menu's fallback when the ammo-type native returns false.
    -- Build the mapping lazily and only on a bag/character transition.
    local function weaponLimits()
        local result = {}
        local function add(kind, weapon)
            if not kind or kind == 0 or result[kind] then return end
            result[kind] = limit("GET_MAX_AMMO", weapon)
        end
        local current, guid = buffer.create(4), buffer.create(16)
        if call("WEAPON::GET_CURRENT_PED_WEAPON", "h,buf,i32,b->b", me, current, 0, false) then
            local weapon = buffer.readu32(current, 0)
            local kind
            if call("WEAPON::_GET_CURRENT_PED_WEAPON_GUID", "h,buf->b", me, guid) then
                kind = call("WEAPON::_GET_CURRENT_AMMO_TYPE_FROM_GUID", "h,buf->u32", me, guid)
            end
            if not kind or kind == 0 then
                kind = call("WEAPON::GET_PED_AMMO_TYPE_FROM_WEAPON", "h,u32->u32", me, weapon)
            end
            add(kind, weapon)
        end
        return result
    end

    -- Synchronous response from the plugin. Never poll the pool on idle ticks.
    local recordReply
    local function record(inv, kind, before, target)
        recordReply = nil
        vise.events.emit("outfit_bag.stash", string.format("%08X%08X%08X%08X",
            inv % 4294967296, kind, before or 0, target or 0))
        return recordReply
    end

    -- One read-only sample on demand. Match VISE Menu's equipped GUID first:
    -- the weapon's default slot can point at a different ammo type.
    local previous
    function ammo.inspect()
        if not who or not me then return end
        local current, guid = buffer.create(4), buffer.create(16)
        if not call("WEAPON::GET_CURRENT_PED_WEAPON", "h,buf,i32,b->b", me, current, 0, false) then
            tell("Equip a firearm and press 9 again.")
            return
        end
        local weapon = buffer.readu32(current, 0)
        local hasGuid = call("WEAPON::_GET_CURRENT_PED_WEAPON_GUID", "h,buf->b", me, guid)
        local kind = hasGuid and call("WEAPON::_GET_CURRENT_AMMO_TYPE_FROM_GUID", "h,buf->u32", me, guid)
        if not kind or kind == 0 then
            kind = call("WEAPON::GET_PED_AMMO_TYPE_FROM_WEAPON", "h,u32->u32", me, weapon)
        end
        if not kind or kind == 0 then
            kind = call("WEAPON::_GET_DEFAULT_AMMO_TYPE_FOR_WEAPON", "u32->u32", weapon)
        end
        if not kind or kind == 0 then
            tell("No ammo type. Equip a firearm.")
            return
        end
        local typeMax, typeError = limit("GET_MAX_AMMO_BY_TYPE", kind)
        local weaponMax = limit("GET_MAX_AMMO", weapon)
        local amount = quantity(kind)
        local clip, reserve = "?", "?"
        if hasGuid then
            local loaded = buffer.create(4)
            if call("WEAPON::GET_AMMO_IN_CLIP_BY_INVENTORY_UID", "h,buf,buf->b", me, loaded, guid) then
                clip = buffer.readi32(loaded, 0)
            end
            reserve = call("WEAPON::_GET_AMMO_COUNT_FOR_PED_WEAPON_GUID", "h,buf->i32", me, guid) or "?"
        end
        local inv = call("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED", "h->i32", me)
        local function items(includeDisabled)
            if not inv or inv == -1 then return "?" end
            return tostring(call("INVENTORY::_INVENTORY_GET_ITEM_QUANTITY_WITH_ITEMID",
                "i32,u32,b->i32", inv, kind, includeDisabled) or "?")
        end
        local id = string.format("%s/%08X/%08X", who, weapon, kind)
        local bagState = has_bag() and "ON" or "OFF"
        local delta = ""
        if amount and previous and previous.id == id and previous.bag == bagState and previous.amount then
            delta = string.format(" (%+d)", amount - previous.amount)
        end
        previous = {id=id, bag=bagState, amount=amount}
        local summary = string.format("Bag %s | ammo %s%s | max type/weapon %s/%s | clip %s | reserve %s",
            bagState, tostring(amount or "?"), delta, tostring(typeMax or "?"), tostring(weaponMax or "?"), tostring(clip), tostring(reserve))
        log("ammo-check " .. id .. " " .. summary .. " inventory=" .. items(false) ..
            " incl_disabled=" .. items(true) .. " record=" .. tostring(inv and inv ~= -1 and record(inv, kind) or "?") .. " typeQuery=" .. tostring(typeError or "ok") .. " active=" .. tostring(active) ..
            " multiplier=" .. (equipped and "2" or "1") .. " pending=" .. tostring(next(pending) ~= nil))
        tell(summary)
    end

    local function inventoryId()
        if inBatch then return batchInventory end
        return call("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED", "h->i32", me)
    end

    local function inventoryCount(kind)
        local id = inventoryId()
        if not id or id == -1 then return nil end
        local n = call("INVENTORY::_INVENTORY_GET_ITEM_QUANTITY_WITH_ITEMID", "i32,u32,b->i32", id, kind, false)
        return n, id
    end

    -- Journal before submitting an inventory transaction. A reload can finish
    -- an interrupted transfer by comparing its endpoints with live inventory.
    local function reconcile(kind, cap, on)
        local k = "ammo_" .. who .. "_" .. string.format("%08X", kind)
        local saved = vise.storage.get(k)
        if on and (not saved or saved == 0) then return end
        -- When storing the bag without a pending journal entry, skip pools
        -- already at or below the stock cap before touching the weapon pool.
        if not on and type(saved) ~= "table" then
            local q = quantity(kind)
            if type(q) == "number" and q <= cap then return end
        end
        local inventory = inventoryId()
        if inventory == -1 then inventory = nil end
        local direct
        if inventory and not pending[k] then direct = record(inventory, kind) end
        local current = direct or (not on and inventoryCount(kind)) or quantity(kind)
        if not current or current < 0 then return end
        if type(saved) == "table" then
            local job = pending[k]
            if current ~= saved.target and job and clock < job.untilTime then return end
            if current ~= saved.target and current ~= saved.start then
                -- Only credit the part actually moved, never unrelated purchases or shots.
                current = math.clamp(current, math.min(saved.start, saved.target), math.max(saved.start, saved.target))
            end
            -- A partial decrease may be gunfire while a request was refused.
            -- Credit only the exact requested withdrawal, never spent rounds.
            local left = saved.reserve + saved.start - current
            if saved.target < saved.start and current ~= saved.target then left = saved.reserve end
            if not store(k, left) then return end
            pending[k] = nil
            if job then
                log(string.format("ammo-transfer %s %d -> %d target=%d stored=%d", k, saved.start, current, saved.target, left))
                if current ~= saved.target then log("incomplete ammo transfer " .. k) end
                return
            end
            saved = left
            current = direct or (not on and inventoryCount(kind)) or quantity(kind)
            if not current or current < 0 then return end
        end
        local reserve = saved or 0
        local target = on and math.min(cap, current + reserve) or math.min(cap, current)
        if target == current or (on and target < current) then return end
        if not store(k, {start=current, target=target, reserve=reserve}) then
            log("cannot save ammo reserve " .. k)
            return
        end
        pending[k] = {kind=kind, cap=cap, on=on, untilTime=clock+2}
        if inventory and (direct or not on) then
            local confirmed = record(inventory, kind, current, target)
            if confirmed == target then
                -- HUD and inventory copies can lag the actual weapon record.
                local left = reserve + current - target
                if store(k, left) then pending[k] = nil end
                log(string.format("ammo-transfer %s direct %d -> %d stored=%d", k, current, target, left))
            end
        else
            call("WEAPON::SET_PED_AMMO_BY_TYPE", "h,u32,i32,u32->", me, kind, target, 0xE5191663)
        end
    end

    function ammo.tick()
        if not vise.events or not who or not me then return end
        if not listening then
            vise.events.on("outfit_bag.record", function(n)
                if type(n) == "number" and n >= 0 and n <= 100000 then recordReply = n end
            end)
            vise.events.on("outfit_bag.ammo.caps", function(values)
                if type(values) == "string" then caps = values end
            end)
            vise.events.on("outfit_bag.ammo.ready", function(words)
                if type(words) == "string" and #words > 0 and #words % 8 == 0 then reply = words end
            end)
            listening = true
        end
        local on = has_bag()
        -- The ped handle can change during wardrobe and shop transitions.
        -- The reserve belongs to the protagonist, not the current handle.
        if active == who then
            if queue and equipped == on then
                local job = queue[queueIndex]
                queueIndex = queueIndex + 1
                if job then
                    local cap = job.cap
                    if not cap or cap == 0 then cap = limit("GET_MAX_AMMO_BY_TYPE", job.kind) end
                    if not cap then
                        local fallback = weaponLimits()
                        cap = fallback[job.kind]
                        if not cap and vise.weapon then
                            local catalog = vise.weapon.catalog()
                            if catalog.available then
                                for _, gun in ipairs(catalog.weapons) do
                                    if gun.default_ammo == job.kind then
                                        cap = limit("GET_MAX_AMMO", gun.hash)
                                        if cap then break end
                                    end
                                end
                            end
                        end
                    end
                    if cap then reconcile(job.kind, cap, on) end
                end
                if queueIndex > #queue then
                    queue, queueIndex = nil, 1
                    finishBatch()
                end
                return
            end
            -- Confirm the previous transfer before changing the cap, even on a rapid toggle.
            if next(pending) then
                for _, job in pairs(pending) do
                    if not job.retry or clock >= job.retry then
                        job.retry = clock + (clock >= job.untilTime and 1 or 0.05)
                        reconcile(job.kind, job.cap, job.on)
                    end
                end
                if next(pending) then return end
            end
            if equipped == on then return end
        end
        finishBatch()
        queue, queueIndex = nil, 1
        local same_who = active == who
        if active and not same_who then ammo.stop() end
        if not same_who and clock < nextCheck then return end
        if not same_who then
            nextCheck = clock + 3 -- back off when the plugin or catalog is unavailable
        end
        local words = configure(on)
        if not words then
            if same_who then
                active, equipped = nil, nil
                nextCheck = clock + 3
            end
            if not warned then
                warned = true
                log("ammo: no supported ammo pools or missing outfit-bag-ammo.asi 1.2.3")
            end
            return
        end
        active, equipped = who, on
        log("ammo: " .. who .. (on and " x2 " or " x1 ") .. words)
        -- 1.2.3 supplies capacities alongside the hashes. Older plugins
        -- still use the per-weapon lookup, including the W-10 fallback.
        local hasCaps = caps and #caps * 2 == #words
        local nextQueue = {}
        for i = 1, #words, 8 do
            local kind = tonumber(words:sub(i, i+7), 16)
            if kind then
                local skip = false
                if on then
                    local k = "ammo_" .. who .. "_" .. string.format("%08X", kind)
                    local saved = vise.storage.get(k)
                    if not saved or saved == 0 then skip = true end
                end
                if not skip then
                    local at = (i-1)/2 + 1
                    local cap = hasCaps and tonumber(caps:sub(at, at+3), 16) or nil
                    table.insert(nextQueue, { kind = kind, cap = cap })
                end
            end
        end
        if #nextQueue > 0 then
            queue, queueIndex = nextQueue, 1
            if hasCaps then
                batchInventory = inventoryId()
                inBatch = true
                vise.events.emit("outfit_bag.stash", "begin")
            end
        end
    end

    local retryAfter = 0
    function ammo.update()
        if clock < retryAfter then return end
        local ok, err = pcall(ammo.tick)
        if not ok then
            pcall(finishBatch)
            retryAfter = clock + 5
            log("ammo: " .. tostring(err))
        end
    end
end

local function tick(dt)
    clock = clock + dt
    if not vise.native.available() then
        return
    end
    if not in_play(dt) and not change then
        -- A shop camera can suspend normal gameplay. Keep the multiplier
        -- through menus and fades, but clear it on an actual save load.
        pcall(ammo.loading)
        trunk.at, trunk.car, trunk.seen = false, nil, -1e9
        trunk.clear()
        closeup.stop(true)
        grip.let_go()
        return
    end
    local ped = call("PLAYER::PLAYER_PED_ID", "->h")
    local fresh = type(ped) == "string" and #ped == 16 and ped ~= NO_ENTITY and call("ENTITY::DOES_ENTITY_EXIST", "h->b", ped) == true
    if not fresh then
        ped = nil
    end
    if ped ~= me then
        me, last_hp = ped, nil
    end
    who = me and WHO[call("PLAYER::_GET_PLAYER_CHARACTER_HASH", "i32->u32", 0) or 0] or nil
    if me then
        local hp = call("ENTITY::GET_ENTITY_HEALTH", "h->i32", me)
        if type(hp) == "number" then
            if (last_hp and hp < last_hp) or call("PED::IS_PED_SHOOTING", "h->b", me) == true then
                trouble_at = clock
            end
            last_hp = hp
        end
    end
    ammo.update()
    if who and not change and not UI.busy() and key("9") then
        local ok, err = pcall(ammo.inspect)
        if not ok then log("ammo-check error: " .. tostring(err)) end
    end
    trunk_tick()
    shops.tick()
    change_tick()
    carry_tick(dt)
    grip.tick()
    closeup.tick(dt, bag.is_open and bag.at >= CHARM_ROW and charms_fit() and bag.at - CHARM_ROW + 1 or nil, bag.is_open and bag.at > SLOTS or counter.is_open)
    if who and not change and clock >= retry_at then -- saved clothes: get them ready when the game has them
        retry_at = clock + RETRY
        for slot = 1, SLOTS do
            if bags[who][slot] then
                revive(bags[who][slot])
            end
        end
    end
    if trunk.pressed() then
        local m = mine[who]
        m.on = not m.on
        keep_bag(who)
        log(m.on and "taken out of the trunk" or "put back in the trunk")
        if m.on then
            bag.at = 1
        end
        show_card()
        return
    end
    if shops.here and not shops.in_menu and not trunk.at and who and key(TRUNK_KEY) and not UI.busy() and not change and not in_vehicle() then
        UI.focus(counter)
        return
    end
    if key(OPEN_KEY) and not bag.is_open and not UI.busy() and not change then
        if who then
            UI.focus(bag)
        else
            tell("Only Jason and Lucia carry an outfit bag.")
        end
    end
end

local said = {}
vise.on_tick(function(dt)
    local ok, why = pcall(tick, dt)
    if not ok and not said[tostring(why)] then
        said[tostring(why)] = true
        log("error: " .. tostring(why))
    end
    UI.tick(dt)
end)
vise.on_unload(function(reason)
    pcall(ammo.stop)
    trunk.clear()
    if reason == "shutdown" then
        return
    end
    closeup.stop(true)
    grip.let_go()
    shops.clear()
    for _, t in ipairs(trinkets) do
        drop_bag("the script stops", t)
        t.sweep = 0.0
        sweep_bags(false, t)
    end
    drop_bag("the script stops")
    carry.sweep = 0.0
    sweep_bags(false)
    release(change and change.mix)
    for _, b in pairs(bags) do
        for _, o in pairs(b) do
            release(o.live)
            o.live = nil
        end
    end
end)

log("Outfit-Bag 2.0.0 loaded. " .. OPEN_KEY .. " opens the bag, " .. TRUNK_KEY .. " takes it out at an open trunk")
