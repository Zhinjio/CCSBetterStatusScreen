-- Better Status Screen: shows what is in the warehouse on the game's objective screens.
local cfg = require("config")
local Stock = require("stock")
local Panel = require("panel")
local Quests = require("quests")

local PLAYER_TICK = "/Game/Core/Player/Character/BP_PlayerCharacter.BP_PlayerCharacter_C:ReceiveTick"
local function log(s) print("[BetterStatusScreen] " .. s .. "\n") end
Stock.setup(cfg, log)
Quests.setup(log, Stock, Panel.number)
Panel.setup(cfg, log, Stock, Quests)

local turns = 0                 -- page turns asked for by the keys, which run on another thread
local setNorth, hide = false, false
local questsRead = 0            -- the count the quests were last compared with
local player, failures, off = nil, 0, false

-- messages at the top left of the game, through the Messenger mod; without that mod there are none
local notice = nil              -- what to say, how often that was tried, and when to try again
local announced = nil           -- the last message of this save: nothing, "running" or "done"
local MESSAGES = { running = "BetterStatusScreen: Initial Count running...", done = "BetterStatusScreen: Initial Count completed" }

local function show(pawn, text)
    local world = pawn:GetWorld():GetAddress()
    for _, actor in ipairs(FindAllOf("ModActor_C") or {}) do        -- every Blueprint mod has an actor of this name
        if actor:IsValid() and actor:GetClass():GetFullName():find("/Game/Mods/Messenger/", 1, true)
            and actor:GetWorld():GetAddress() == world then         -- one can be left over from the main menu
            actor:ShowMessage(text)
            return true
        end
    end
end

local function announce(pawn)
    if cfg.countMessages == false then return end
    local now = Stock.totals and "done" or #Stock.screens > 0 and "running" or nil
    if now and now ~= announced then
        announced = now
        notice = { text = MESSAGES[now], tries = 0, at = 0 }
    end
    if not notice or os.clock() < notice.at then return end
    notice.tries, notice.at = notice.tries + 1, os.clock() + 1
    local ok, shown = pcall(show, pawn, notice.text)
    if ok and shown then notice = nil
    elseif notice.tries >= 10 then
        log(("message not shown (%s): %s"):format(notice.text, ok and "the Messenger mod was not found" or tostring(shown)))
        notice = nil
    end
end

local function tick(context)
    local pawn = context:get()
    local address = pawn:GetAddress()
    if address ~= player then   -- a save was loaded
        player = address
        Stock.reset()
        Panel.reset()
        Quests.reset()
        notice, announced = nil, nil
    end
    if turns ~= 0 then
        local by = turns
        turns = 0
        if Panel.lookedAt(pawn) then Panel.turn(by) end
    end
    if hide then
        hide = false
        if Panel.lookedAt(pawn) then Panel.hide() end
    end
    if setNorth then setNorth = false; Panel.setNorth(pawn) end
    Stock.step(pawn)
    if (cfg.activeQuestsPage ~= false or cfg.questOffersPage ~= false) and Stock.version ~= questsRead then
        questsRead = Stock.version
        Quests.refresh(pawn)
    end
    Quests.countdown(pawn)
    Panel.step(pawn)
    announce(pawn)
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

-- "F8" or "Ctrl+Shift+F8"; an empty name is no key
local MODIFIERS = { shift = "SHIFT", ctrl = "CONTROL", control = "CONTROL", alt = "ALT" }
local taken = {}
local function bind(setting, action)
    local wanted = tostring(cfg[setting] or "")
    if wanted == "" then return end
    local key, modifiers, id = nil, {}, {}
    for part in wanted:gmatch("[^+%s]+") do
        local modifier = MODIFIERS[part:lower()]
        if modifier then
            modifiers[#modifiers + 1] = ModifierKey[modifier]
            id[#id + 1] = modifier
        elseif key then key = nil; break
        else key = Key[part:upper()]; if not key then break end; id[#id + 1] = part:upper() end
    end
    if not key then log(("unknown key in config.lua: %s = %s"):format(setting, wanted)); return end
    table.sort(id)
    id = table.concat(id, "+")
    if taken[id] then log(("%s and %s in config.lua are the same key: %s"):format(taken[id], setting, wanted)); return end
    taken[id] = setting
    if #modifiers > 0 then RegisterKeyBind(key, modifiers, action) else RegisterKeyBind(key, action) end
end
bind("nextKey", function() turns = turns + 1 end)
bind("previousKey", function() turns = turns - 1 end)
bind("showHideKey", function() hide = true end)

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
        for _, c in ipairs(t.list) do if c.held then log(("%s total %s, queued %s, in stock %s, marked bills %d"):format(c.code, Panel.number(c.value), Panel.number(c.queued), Panel.number(c.stock), c.marked)) end end
        log(("marked and counterfeit bills left out: %d"):format(t.special))
        for class, n in pairs(t.items) do log(("item %s (%s) %d"):format(Stock.nameOf(class), class, n)) end
        for class, n in pairs(t.spools) do log(("spools %s %d"):format(class, n)) end
        for class, n in pairs(t.empties) do log(("empty %s %d"):format(class, n)) end
        for _, w in ipairs(Stock.warnings) do
            log(("warning %s: %s at %.0f, %.0f, %.0f"):format(w.text, w.place, w.x or 0, w.y or 0, w.z or 0))
        end
    end
    return true
end)
log("loaded, version 1.1.3")
