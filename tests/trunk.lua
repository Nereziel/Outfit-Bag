local source = assert(io.open("scripts/outfit_bag.luau")):read("*a")
local selectCar = assert(source:match("(function trunk.select.-)local function at_trunk"))
local interaction = assert(source:match("(%-%- VISE owns a standalone interaction.-)%-%- Keep the keyboard hint"))
local live, caption, y, down, keyboard, worn, failure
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
    trunk = trunk, clock = 1, who = "lucia", bag = {}, UI = { busy = function() return false end },
    require = function(name) assert(name == "prompt_helpers") return prompt end,
    key = function() return keyboard end, has_bag = function() return worn end,
    log = function() end,
}, { __index = _G })
assert(load(selectCar .. interaction, "trunk", "t", env))()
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
trunk.at = false
assert(not trunk.pressed() and not live)
print("Trunk interaction tests passed")
