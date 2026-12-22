-- Better Status Screen: shows what is in the warehouse on the game's objective screens.
local cfg = require("config")
local Stock = require("stock")
local Panel = require("panel")

local PLAYER_TICK = "/Game/Core/Player/Character/BP_PlayerCharacter.BP_PlayerCharacter_C:ReceiveTick"
local function log(s) print("[BetterStatusScreen] " .. s .. "\n") end
Stock.setup(cfg, log)
Panel.setup(cfg, log, Stock)

local turns = 0                 -- page turns asked for by the keys, which run on another thread
local setNorth = false
local player, failures, off = nil, 0, false

local function tick(context)
    local pawn = context:get()
    local address = pawn:GetAddress()
    if address ~= player then   -- a save was loaded
        player = address
        Stock.reset()
        Panel.reset()
    end
    if turns ~= 0 then
        local by = turns
        turns = 0
        if Panel.lookedAt(pawn) then Panel.turn(by) end
    end
    if setNorth then setNorth = false; Panel.setNorth(pawn) end
    Stock.step(pawn)
    Panel.step(pawn)
end

local hooked = false
local function hook()
    if hooked then return end
    hooked = pcall(RegisterHook, PLAYER_TICK, function(context)
        if off then return end
        local ok, err = pcall(tick, context)
        if not ok then
            failures = failures + 1
            log("error: " .. tostring(err))
            if failures >= 5 then off = true; log("stopped after 5 errors") end
        end
    end)
end
hook()
if not hooked then RegisterHook("/Script/Engine.PlayerController:ClientRestart", hook) end

local key = Key[cfg.nextKey]
if key then
    RegisterKeyBind(key, function() turns = turns + 1 end)
    RegisterKeyBind(key, { ModifierKey.SHIFT }, function() turns = turns - 1 end)
else log("unknown key in config.lua: " .. tostring(cfg.nextKey)) end

-- in the console: "statusscreen" writes the current totals and warnings to the log, "statusscreen north" makes the wall
-- the player faces north
RegisterConsoleCommandHandler("statusscreen", function(_, words, ar)
    if words and words[1] and words[1]:lower() == "north" then
        setNorth = true
        ar:Log("Better Status Screen: north is now the wall you are facing")
        return true
    end
    local t = Stock.totals
    ar:Log(t and "Better Status Screen: totals written to UE4SS.log" or "Better Status Screen: nothing counted yet (is there an objective screen?)")
    if t then
        for _, c in ipairs(t.list) do log(("%s total %s, in stock %s"):format(c.code, Panel.number(c.value), Panel.number(c.stock))) end
        for class, n in pairs(t.items) do log(("item %s (%s) %d"):format(Stock.nameOf(class), class, n)) end
        for class, n in pairs(t.spools) do log(("spools %s %d"):format(class, n)) end
        for class, n in pairs(t.pallets) do log(("empty %s %d"):format(class, n)) end
        for _, w in ipairs(Stock.warnings) do
            log(("warning %s: %s at %.0f, %.0f, %.0f"):format(w.text, w.place, w.x or 0, w.y or 0, w.z or 0))
        end
    end
    return true
end)
log("loaded, version 0.1.14")
