local source = assert(io.open("scripts/outfit_bag.luau")):read("*a")
local selectCar = assert(source:match("(function trunk.owned.-)local function at_trunk"))
local interaction = assert(source:match("(%-%- VISE owns a standalone interaction.-)%-%- Keep the keyboard hint"))
local live, caption, y, down, keyboard, worn, failure
local cars = {
    car = { id = 0xC0000002 },
    other = { id = 0xC0000003, reverse = true, swapped = true },
    stolen = { id = 0 },
    npc = { id = 0xC0000004 },
    sold = { id = 0xC0000002, missing = true },
    invalid = { id = 0xC0000003, empty = true },
    wrong = { id = 0xC0000003, mismatch = true },
    broken = { id = 0xC0000003, error = true },
}
local buf = {
    create = function() return {} end,
    readu32 = function(b, offset) return b[offset] or 0 end,
    writeu32 = function(b, offset, v) b[offset] = v end,
}
local last, reads = nil, 0
local function native(name, sig, ...)
    local x, a, b = ...
    if name == "ENTITY::_GET_INFO_FOR_ITEM_ON_ENTITY" then
        assert(sig == "h,buf,buf->")
        last = cars[x]
        if last.error then error("native unavailable") end
        local owner, guid = a, b
        if last.reverse then owner, guid = b, a end
        owner[0] = last.id
        if last.empty then return end
        if last.swapped then
            guid[4], guid[8], guid[12] = 0x80000000, 0x5678, 0x1234
        else
            guid[0], guid[8], guid[12] = 0x80000000, 0x1234, 0x5678
        end
    elseif name == "INVENTORY::INVENTORY_GET_INVENTORY_ITEM" then
        assert(sig == "i32,buf,buf,b->b")
        assert(x == last.id - 4294967296 and a[0] == 0x80000000)
        reads = reads + 1
        if last.missing then return false end
        for i = 0, 12, 4 do b[i] = a[i] end
        b[16] = 123
        if last.mismatch then b[12] = 99 end
        return true
    else
        error(name)
    end
end
local prompt = {
    on = function(car, text, _, offset)
        if failure then return nil, "unavailable" end
        assert(not live)
        live, caption, y = car, text, offset
        return 42
    end,
    exists = function() return live ~= nil end,
    set_text = function(_, text) caption = text return true end,
    pressed = function() return down end,
    remove = function(id) assert(id == 42) live = nil return true end,
}
local trunk = { at = true, said = {} }
local env = setmetatable({
    buffer = buf, vise = { native = { call = native } },
    handle = function(car) return cars[car] ~= nil end,
    call = function(name, sig, car) assert(name == "ENTITY::DOES_ENTITY_EXIST" and sig == "h->b") return cars[car] ~= nil end,
    trunk = trunk, clock = 1, who = "lucia", bag = {}, UI = { busy = function() return false end },
    require = function(name) assert(name == "prompt_helpers") return prompt end,
    key = function() return keyboard end, has_bag = function() return worn end,
    log = function() end,
}, { __index = _G })
assert(load(selectCar .. interaction, "trunk", "t", env))()
assert(trunk.owned("car") and trunk.owned("other"))
local before = reads
assert(not trunk.owned("stolen") and not trunk.owned("npc") and not trunk.owned("invalid"))
assert(reads == before)
assert(not trunk.owned("sold") and not trunk.owned("wrong") and not trunk.owned("broken") and not trunk.owned("missing"))
assert(not trunk.select("stolen", "back", 2.3) and not trunk.car)
assert(trunk.select("car", "back", 2.3))
assert(not trunk.pressed() and live == "car" and math.abs(y + 1.78) < 1e-6 and caption == "TAKE OUTFIT BAG")
down = true
assert(trunk.pressed())
worn, keyboard, down = true, true, false
assert(not trunk.pressed() and caption == "STORE OUTFIT BAG")
keyboard = false
trunk.select("other", "front", 2)
assert(not trunk.pressed() and live == "other" and math.abs(y - 2.52) < 1e-6)
env.bag.is_open = true
assert(not trunk.pressed() and not live and not trunk.native)
env.bag.is_open, env.clock, keyboard, failure = false, 2, true, true
assert(trunk.pressed() and not trunk.native)
keyboard, failure, env.clock = false, false, 4
assert(not trunk.pressed() and trunk.native)
-- A previously allowed vehicle loses its inventory record after the prompt
-- appeared. Neither native activation nor the fallback key may toggle the bag.
cars.other.missing = true
down, env.clock = true, 5
assert(not trunk.pressed() and not live and not trunk.at and not trunk.car)
cars.other.missing, down, trunk.at = false, false, true
assert(trunk.select("other", "front", 2))
assert(not trunk.pressed() and live == "other")
cars.other.missing, keyboard, env.clock = true, true, 6
assert(not trunk.pressed() and not live and not trunk.at)
trunk.at = true
assert(trunk.select("car", "back", 2.3))
cars.car.missing = true
assert(not trunk.select("car", "back", 2.3) and not trunk.at and not trunk.car)
assert(not trunk.pressed() and not live)
print("Trunk interaction tests passed")
